"""Booklet layout (1000 x 640, navy / ivory / orange) driven by the kit manifest. The look is the approved Wolf manual
(supplied book.py): same fonts, colours, tags, panels, arrows, header, footer. Everything that was hand-authored for the
Wolf (part names, step texts, cameras, joint axes) now comes from the game data."""
import os
import numpy as np
from PIL import Image
from reportlab.pdfgen.canvas import Canvas
from reportlab.lib.colors import HexColor as C
from reportlab.pdfbase import pdfmetrics as pm
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.lib.utils import ImageReader
import mkp_render as R
from mkp_data import HERE, sha

for _n, _p in [('H', 'Rajdhani-Bold.ttf'), ('M', 'IBMPlexMono-Medium.ttf'), ('R', 'DejaVuSans.ttf'), ('B', 'DejaVuSans-Bold.ttf')]:
    pm.registerFont(TTFont(_n, os.path.join(HERE, 'fonts', _p)))

W, H = 1000, 640
ink = '#101f33'; orange = '#fa6a22'; paper = '#f7f7f1'; light = '#e6edf1'; muted = '#476079'; white = '#ffffff'; teal = '#66e5db'
ZONE_PAL = ['F58C40', '59A6F2', '80CC73', 'D973BF', 'F2D94D']
MAX_PANELS = 4
norm = R.norm


class Book:
    def __init__(self, kit, route, out_pdf, cache_dir, hero=None):
        self.k = kit; self.route = route; self.pdf = out_pdf; self.hero = hero
        self.cache = os.path.join(cache_dir, 'views'); os.makedirs(self.cache, exist_ok=True)
        # the circular booth route exists only for kits with real painting data (the game's PaintStudio needs it)
        self.studio = route == 'paint' and kit.man['has_paint_data'] and not kit.man.get('legacy_kit', False)
        self.edition = 'PRE-PAINTED EDITION' if route == 'pre' else 'PAINT IT MYSELF EDITION'
        self.qa = {'clipped_labels': [], 'flagged_joins': [], 'occluded': [], 'notes': []}

    # ---------------------------------------------------------------- plan
    def plan(self):
        k = self.k
        self.orders = {m: k.module_order(m) for m in k.mods}
        pages = [{'kind': 'cover'}]
        self.inv = self._inventory_plan()
        for rows in self.inv:
            pages.append({'kind': 'inventory', 'rows': rows})
        for si, m in enumerate(k.mods):
            seq = self.orders[m]
            panels = seq[1:]
            per = self.panels_per_page(m)
            chunks = [panels[i:i + per] for i in range(0, len(panels), per)] or [[]]
            for ci, ch in enumerate(chunks):
                done = [p for p, _, _ in seq[:1 + ci * per]]
                pages.append({'kind': 'step', 'step': si, 'module': m, 'sub': ci, 'subs': len(chunks), 'panels': ch, 'before': done})
        if self.route == 'paint':
            if self.studio:
                pages.append({'kind': 'station'})
                joins = [(i, m) for i, m in enumerate(k.mods) if k.module_root_joint(m)]
                for ci in range(0, len(joins), MAX_PANELS):
                    pages.append({'kind': 'final', 'items': joins[ci:ci + MAX_PANELS]})
            else:
                pages.append({'kind': 'paint'})
        pages.append({'kind': 'inspect'})
        for i, p in enumerate(pages):
            p['num'] = i + 1; p['id'] = 'p%02d' % (i + 1)
        self.pages = pages
        self.total = len(pages)
        self.first_page_of = {}
        for p in pages:
            if p['kind'] == 'step':
                lead = [self.orders[p['module']][0][0]] if p['sub'] == 0 else []
                for part in lead + [x[0] for x in p['panels']]:
                    self.first_page_of.setdefault(part, p['id'])

    def panels_per_page(self, m):
        """Wide modules (a body, a tail) need big pictures: 2 or 3 panels per page; tall ones (legs, arms) take 4."""
        k = self.k
        parts = k.mod_parts[m]
        cam = np.array(k.cam_for(k.side_of(parts[0]) or 'L'), float)
        z = norm(cam); x = norm(np.cross([0, 1, 0], z)); y = np.cross(x, z)
        pts = np.concatenate([k.scene.mesh[q][0][::8] for q in parts])
        w = np.ptp(pts @ x); h = np.ptp(pts @ y)
        asp = w / max(h, 1e-6)
        return 4 if asp <= 1.15 else (3 if asp <= 1.7 else 2)

    def _inventory_plan(self):
        """Rows of cells grouped by runner: a navy runner tile, then that runner's parts; 7 cells per row; a runner starts a new row."""
        k = self.k
        rows = []
        for L in k.letters:
            parts = sorted([p for p in k.parts if k.number[p][0] == L], key=lambda p: k.number[p])
            bag = next((b['name'] for b in k.man['bags'] if L in b.get('runners', [])), '')
            cells = [('runner', L, bag, len(parts))] + [('part', p) for p in parts]
            for i in range(0, len(cells), 7):
                rows.append(cells[i:i + 7])
        return [rows[i:i + 4] for i in range(0, len(rows), 4)]

    # ---------------------------------------------------------------- drawing primitives
    def _setup(self):
        self.c = Canvas(self.pdf, pagesize=(W, H))
        self.c.setTitle('MKP %03d   /   %s   -   Assembly manual' % (self.k.man['kit_index'], self.k.title))
        self.c.setAuthor('Model Kit Paradise'); self.c.setCreator('tools/manuals')

    def rect(self, x, y, w, h, col):
        self.c.setFillColor(C(col)); self.c.rect(x, H - y - h, w, h, stroke=0, fill=1)

    def t(self, x, y, a, size=14, font='R', color=ink, align='l', limit=980, what=''):
        a = str(a)
        sz = min(size, size * limit / max(1, pm.stringWidth(a, font, size)))
        if sz < size * 0.72 and sz < 9.5:
            self.qa['clipped_labels'].append('%s: "%s" shrunk to %.1fpt' % (what or 'text', a[:40], sz))
        self.c.setFillColor(C(color)); self.c.setFont(font, sz)
        {'l': self.c.drawString, 'r': self.c.drawRightString, 'm': self.c.drawCentredString}[align](x, H - y, a)

    def pic(self, im, x, y, w, h):
        if isinstance(im, str):
            im = Image.open(im)
        ratio = min(w / im.width, h / im.height); a = x + (w - im.width * ratio) / 2; b = y + (h - im.height * ratio) / 2
        self.c.drawImage(ImageReader(im), a, H - b - im.height * ratio, im.width * ratio, im.height * ratio, mask='auto')
        return lambda p: np.array([a, b]) + ratio * np.array(p)

    def line(self, p, q, col, width=2):
        self.c.setLineWidth(width); self.c.setStrokeColor(C(col)); self.c.line(p[0], H - p[1], q[0], H - q[1])

    def arrw(self, p, q):
        v = norm(q - p); n = np.array([-v[1], v[0]])
        for col, w in [(white, 7), (ink, 3)]:
            self.line(p, q, col, w)
            for r in (1, -1):
                self.line(q, q - 9 * v + 5 * r * n, col, w)

    def tag(self, x, y, code, col=ink):
        self.rect(x, y, 51, 23, col); self.t(x + 25.5, y + 16, code, 14, 'M', white, 'm')

    def link(self, x, y, w, h, target):
        self.c.linkRect('', target, (x, H - y - h, x + w, H - y), thickness=0)
        self.links.append({'rect': [x, y, w, h], 'page': target})

    # ---------------------------------------------------------------- cached diagram
    def view(self, keys, hi=(), cam=(.44, .45, -1), shift=None, res=820, colors=None, focus=None):
        keys = list(keys)
        key = sha(self.k.hashes['geometry'], keys, sorted(hi), [round(float(x), 4) for x in cam],
                  {a: [round(float(x), 4) for x in b] for a, b in (shift or {}).items()}, res, colors or {}, focus or [], 'v4')
        f = os.path.join(self.cache, key + '.npz')
        if os.path.exists(f):
            d = np.load(f)
            return R.View(Image.fromarray(d['img']), d['R'], d['mn'], float(d['sc']))
        v = R.render(self.k.scene, keys, hi, cam, shift, res, colors=colors, focus=focus)
        np.savez_compressed(f, img=np.array(v.img), R=v.R, mn=v.mn, sc=v.sc)
        return v

    def draw(self, keys, hi, x, y, w, h, cam, shift=None, res=820, colors=None, focus=None):
        v = self.view(keys, hi, cam, shift, res, colors, focus)
        z = self.pic(v.img, x, y, w, h)
        return lambda p: z(v.pt(p))

    # ---------------------------------------------------------------- page chrome
    def page(self, p, title, meta):
        k = self.k; c = self.c
        c.bookmarkPage(p['id']); c.addOutlineEntry(title.strip(), p['id'])
        self.rect(0, 0, W, H, paper); self.rect(0, 0, W, 41, ink); self.rect(0, 0, 10, 41, orange)
        self.t(28, 28, 'MKP    /    %s     %03d' % (k.title.upper(), k.man['kit_index']), 17, 'H', white, limit=560, what='header')
        self.t(969, 26, '%s     /     ASSEMBLY GUIDE' % (k.collection or 'MODEL KIT').upper(), 11, 'M', teal, 'r', limit=380, what='series')
        self.t(28, 94, title, 48, 'H', limit=640, what='title'); self.t(969, 88, meta, 14, 'M', muted, 'r', limit=300, what='meta')
        self.rect(28, 606, 944, 1, ink)
        self.t(28, 628, 'MKP   /   %s     +     %s' % ((k.designation or k.title).upper(), self.edition), 11, 'M', muted, limit=420, what='footer')
        if p['num'] > 2:
            self.t(500, 628, 'PART INDEX', 11, 'M', muted, 'm'); self.link(427, 0, 146, 32, self.pages[1]['id'])
        self.t(969, 628, '%02d    /    %02d' % (p['num'], self.total), 13, 'M', ink, 'r')

    # ---------------------------------------------------------------- build
    def build(self):
        self.plan(); self._setup()
        self.page_links = {}
        for p in self.pages:
            self.links = []
            getattr(self, 'p_' + p['kind'])(p)
            self.c.showPage()
            self.page_links[p['id']] = self.links
        self.c.save()
        return self.records()

    def records(self):
        out = []
        for p in self.pages:
            r = {'id': p['id'], 'num': p['num'], 'kind': p['kind'], 'links': self.page_links[p['id']]}
            if p['kind'] == 'step':
                lead = [self.orders[p['module']][0][0]] if p['sub'] == 0 else []
                r.update({'step': p['step'], 'module': p['module'], 'sub': p['sub'], 'subs': p['subs'],
                          'parts': lead + [x[0] for x in p['panels']], 'before': p['before'] if p['sub'] else []})
            if p['kind'] == 'final':
                r['steps'] = [i for i, _ in p['items']]
            out.append(r)
        return out

    # ---------------------------------------------------------------- cover
    def p_cover(self, p):
        k = self.k; c = self.c; m = k.man
        c.bookmarkPage(p['id']); c.addOutlineEntry(k.title, p['id'])
        self.rect(0, 0, W, H, ink)
        for i in range(0, 1000, 40):
            self.rect(i, 0, .5, 510, '#1a3048')
        for i in range(0, 511, 40):
            self.rect(0, i, 1000, .5, '#1a3048')
        self.rect(30, 28, 92, 42, orange); self.t(76, 59, 'MKP', 34, 'H', ink, 'm')
        self.t(141, 55, 'MODEL KIT PARADISE     /     %s' % (k.collection or 'ASSEMBLY GUIDE').upper(), 13, 'M', white, limit=560)
        self.t(964, 57, 'KIT  %03d' % m['kit_index'], 25, 'H', teal, 'r')
        words = k.title.upper().split()
        ghost = k.ov.get('ghost') or (words[-1] if len(words) > 1 else words[0])
        self.t(38, 212, ghost, 131, 'H', '#254661', limit=620)
        self.t(960, 446, '%02d' % m['kit_index'], 205, 'H', '#254661', 'r')
        if self.hero and os.path.exists(self.hero):
            self.pic(self.hero, -8, 58, 1016, 438)
        else:
            self.qa['notes'].append('cover: no hero render, the model is drawn by the manual renderer')
            self.draw(list(k.parts), [], 40, 80, 920, 400, k.cam_for('L'), res=1200)
        self.rect(0, 502, 1000, 138, paper); self.rect(0, 502, 1000, 7, orange)
        self.t(33, 539, 'ASSEMBLY MANUAL     /     %s' % ('PRE-PAINTED' if self.route == 'pre' else 'PAINT IT MYSELF'), 13, 'M', muted)
        self.t(29, 615, k.title.upper(), 86, 'H', limit=560, what='cover title')
        for i, (a, b) in enumerate([('%02d' % len(k.parts), 'PARTS'), ('%02d' % len(k.letters), 'RUNNERS'), ('%02d' % len(k.mods), 'MODULES')]):
            x = 606 + 130 * i; self.rect(x, 539, 1, 73, '#b8c5ce'); self.t(x + 61, 582, a, 51, 'H', ink, 'm'); self.t(x + 61, 607, b, 13, 'M', muted, 'm')
        self.link(30, 28, 92, 42, self.pages[1]['id'])

    # ---------------------------------------------------------------- inventory
    def p_inventory(self, p):
        k = self.k
        idx = self.pages.index(p) - 1
        n_inv = len(self.inv)
        self.page(p, ('Check the %s runners' % _words(len(k.letters))) if idx == 0 else 'Runners, continued',
                  'PART INDEX    /    %d PIECES' % len(k.parts) + ('' if n_inv == 1 else '    /    %d OF %d' % (idx + 1, n_inv)))
        y = 115
        for row in p['rows']:
            for ci, cell in enumerate(row):
                x = 28 + ci * 136
                if cell[0] == 'runner':
                    self.rect(x, y, 128, 102, ink); self.rect(x, y, 128, 5, orange)
                    self.t(x + 64, y + 62, cell[1], 56, 'H', white, 'm')
                    self.t(x + 64, y + 82, 'RUNNER   /   %d PARTS' % cell[3], 10, 'M', teal, 'm', limit=118)
                    if cell[2]:
                        self.t(x + 64, y + 96, cell[2].upper(), 9, 'M', '#8fb0c6', 'm', limit=118)
                else:
                    part = cell[1]
                    target = self.first_page_of.get(part)
                    if target:
                        self.link(x, y, 128, 102, target)
                    self.rect(x, y, 128, 102, white); self.tag(x, y, k.number[part])
                    self.draw([part], [], x + 12, y + 18, 105, 61, k.cam_for(k.side_of(part) or 'L'), res=275)
                    self.t(x + 64, y + 94, k.pretty(part), 12, 'B', align='m', limit=122, what='part name')
            y += 109
        self.t(28, 590, 'Select a part to open its step. Clip and smooth each gate. Orange marks the new piece.', 14, 'R', limit=700)
        if any(k.side_of(q) for q in k.parts):
            self.t(969, 590, "L / R = the model's own left and right", 11, 'M', muted, 'r', limit=250)

    # ---------------------------------------------------------------- view choice for one connection
    def choose_view(self, keys, part, other, joint):
        """Camera + exploded shift for `part` pushed onto `other`. Takes the first camera near the preferred side in which the new
        part is not hidden by the rest and the insertion axis does not point at the viewer."""
        K = self.k
        side = K.side_of(part) or K.side_of(other) or 'L'
        d = K.moves(part, other, joint)
        ext = K.extent_along(part, d)
        off = max(ext * 1.15, 0.045 * K.scene.diag) + 0.05 * K.scene.diag
        shift = {part: tuple(d * off)}
        best = None
        for yaw in (0, 25, -25, 50, -50, 80, -80, 180):
            for elev in (.45, .9):
                cam = K.cam_for(side, yaw, elev)
                ang = abs(float(norm(np.array(cam)) @ d))
                if ang > .86:
                    continue
                frac, _ = R.visible_fraction(K.scene, keys, part, cam, shift, 200)
                score = frac * (1.0 - .5 * ang) - (0.03 if yaw else 0) - (.02 if elev > .5 else 0)
                if frac >= .62 and ang <= .78 and abs(yaw) <= 25 and elev < .5:
                    return cam, shift, (d, off)
                if best is None or score > best[0]:
                    best = (score, cam, frac)
        if best is None:
            self.qa['occluded'].append('%s onto %s: insertion axis points at every camera' % (K.number[part], K.number[other]))
            return K.cam_for(side), shift, (d, off)
        if best[2] < .35:
            self.qa['occluded'].append('%s onto %s: new part only %.0f%% visible in the best view' % (K.number[part], K.number[other], best[2] * 100))
        return best[1], shift, (d, off)

    # ---------------------------------------------------------------- module step page
    def p_step(self, p):
        k = self.k; si = p['step']; m = p['module']; seq = self.orders[m]
        root = seq[0][0]; nparts = len(seq)
        letter = k.number[root][0]
        title = '%02d    %s' % (si + 1, m)
        if p['subs'] > 1:
            title += '   %d/%d' % (p['sub'] + 1, p['subs'])
        self.page(p, title, 'RUNNER   %s     /     %d %s' % (letter, nparts, 'PARTS' if nparts > 1 else 'PART'))
        bag = next((b['name'] for b in k.man['bags'] if letter in b.get('runners', [])), '')
        self.rect(28, 113, 620, 58, light)
        if p['sub'] == 0:
            self.tag(41, 130, k.number[root]); self.t(106, 150, 'Start with ' + k.pretty(root), 19, 'B', limit=420, what='start band')
        else:
            self.tag(41, 130, k.number[p['panels'][0][0]]); self.t(106, 150, 'Continue building', 19, 'B', limit=330, what='continue band')
        self.t(635, 149, '%s     /     BUILD PAD' % bag.upper() if bag else 'BUILD PAD', 12, 'M', muted, 'r', limit=200)
        panels = p['panels']
        if panels:
            n = len(panels); w = (620 - 10 * (n - 1)) / n
            built = list(p['before'])
            for i, (part, parent, joint) in enumerate(panels):
                self.panel(built, part, parent, joint, 28 + i * (w + 10), 182, w, 355)
                built.append(part)
        else:
            self.rect(28, 182, 620, 355, white)
            self.draw([x[0] for x in seq], [root], 67, 216, 533, 256, k.cam_for(k.side_of(root) or 'L'))
            self.t(47, 511, 'Single piece   /   No subassembly required', 17, 'B', limit=560)
        self.right_column(p, si, m)
        txt = ''
        for st in k.man['step_text']:
            if st.get('module') == m or (not st.get('parts') and st.get('runner') == letter):
                lines = st.get('text', [])
                txt = lines[0] if lines else ''
                break
        if txt:
            self.t(29, 571, txt, 14, 'R', limit=615, what='caption')

    def focus_for(self, keys, part, parent):
        """Parts that frame a close-up: the new part, its parent and whatever lies near them (a big build is shown cropped to
        the joint instead of shrunk to fit)."""
        K = self.k
        if len(keys) <= 4 or parent is None:
            return None
        c = (K.center(part) + K.center(parent)) / 2
        r = max(np.linalg.norm(np.array(K.parts[part]['bbox'][3:])), np.linalg.norm(np.array(K.parts[parent]['bbox'][3:]))) * 0.9
        near = [q for q in keys if np.linalg.norm(K.center(q) - c) < r * 1.6]
        return sorted(set(near + [part, parent]))

    def panel(self, built, part, parent, joint, x, y, w, h):
        k = self.k
        self.rect(x, y, w, h, white); self.tag(x + 12, y + 14, k.number[part], orange)
        narrow = w < 230
        if narrow:
            self.t(x + 12, y + 56, k.pretty(part), 17, 'H', limit=w - 22, what='panel title'); top = 66
        else:
            self.t(x + 74, y + 31, k.pretty(part), 20, 'H', limit=w - 80, what='panel title'); top = 51
        keys = built + [part]
        focus = self.focus_for(keys, part, parent)
        if joint is not None and joint['physical']:
            cam, shift, (d, off) = self.choose_view(keys, part, parent, joint)
            if focus is not None:
                focus = sorted(set(focus))
            fn = self.draw(keys, [part], x + 11, y + top, w - 22, h - top - 69, cam, shift, 650, None, focus)
            point = np.array(joint['point'], float)
            self.arrw(fn(point + d * off * .80), fn(point + d * off * .21))
            self.t(x + 13, y + h - 35, 'Fit to %s' % k.number[parent], 15, 'B', limit=w - 20)
            self.t(x + 13, y + h - 14, '%s joint' % (joint.get('kind') or 'peg').capitalize(), 11, 'M', muted, limit=w - 20)
        else:
            if joint is not None:
                self.qa['flagged_joins'].append('%s onto %s: no verified peg or socket, seated alignment only' % (k.number[part], k.number[parent]))
            self.draw(keys, [part], x + 12, y + top - 3, w - 24, h - top - 59, k.cam_for(k.side_of(part) or 'L'), None, 600, None, focus)
            self.t(x + 13, y + h - 35, ('Align with %s' % k.number[parent]) if parent else 'Place', 15, 'B', limit=w - 20)
            self.t(x + 13, y + h - 14, 'Seated view', 11, 'M', muted, limit=w - 20)

    def right_column(self, p, si, m):
        k = self.k
        self.rect(662, 113, 310, 472, ink)
        mods_built = [q for mm in k.mods[:si + 1] for q in k.mod_parts[mm]]
        rj = k.module_root_joint(m)
        sep = self.studio
        self.t(680, 146, 'CHECK    /    ' + ('FRAME' if si == 0 else ('MODULE COMPLETE' if sep else 'INSTALLED')), 15, 'M', teal)
        mod_parts = k.mod_parts[m]
        side = k.side_of(mod_parts[0]) or 'L'
        if sep:
            self.draw(mod_parts, mod_parts, 675, 173, 284, 242, k.cam_for(side), None, 700)
        else:
            self.draw(mods_built, mod_parts if si else [], 675, 173, 284, 242, k.cam_for(side), None, 800)
        self.rect(680, 439, 272, 1, '#547188')
        if sep:
            self.t(680, 469, 'KEEP SEPARATE', 21, 'H', white)
            lines = ['Do not fit it to the model yet.', 'It is painted first, then joined.']
        elif rj is None:
            self.t(680, 469, 'BODY', 21, 'H', white)
            lines = ['Keep it in the assembly area.', '%d parts form the frame.' % len(mod_parts)]
        else:
            self.t(680, 469, 'TO   %s' % k.number[rj[1]], 21, 'H', white)
            lines = ['Fit %s to %s.' % (k.number[rj[0]], k.number[rj[1]]),
                     ('%s joint.' % (rj[2].get('kind') or 'peg').capitalize()) if rj[2]['physical'] else 'Seat flush; no peg on this join.']
            if not rj[2]['physical']:
                self.qa['flagged_joins'].append('module %s onto %s: seated alignment only' % (m, k.number[rj[1]]))
        for i, s in enumerate(lines):
            self.t(680, 496 + 21 * i, s, 14, 'R', white, limit=265)
        self.t(680, 562, 'ORANGE    /    CURRENT MODULE' if si else 'KEEP IN THE ASSEMBLY AREA', 11, 'M', teal)

    # ---------------------------------------------------------------- painting pages
    def p_station(self, p):
        k = self.k
        self.page(p, 'Painting station', 'PAINT IT MYSELF    /    %02d MODULES' % len(k.mods))
        self.rect(28, 113, 620, 472, light)
        n = len(k.mods); cols = 3 if n > 4 else 2
        rows = (n + cols - 1) // cols
        cw = (620 - 20 - 10 * (cols - 1)) / cols; ch = (472 - 20 - 10 * (rows - 1)) / rows
        for i, m in enumerate(k.mods):
            x = 38 + (i % cols) * (cw + 10); y = 123 + (i // cols) * (ch + 10)
            self.rect(x, y, cw, ch, white); self.tag(x + 8, y + 8, '%02d' % (i + 1), ink)
            self.t(x + 66, y + 25, m, 16, 'H', limit=cw - 76, what='module name')
            parts = k.mod_parts[m]
            self.draw(parts, parts, x + 8, y + 36, cw - 16, ch - 44, k.cam_for(k.side_of(parts[0]) or 'L'), None, 420)
        self.rect(662, 113, 310, 472, ink)
        self.t(680, 146, 'STATION    /    BOOTH', 15, 'M', teal)
        steps = ['Build every module on the mat.', 'Move to painting station. The whole tray goes together.',
                 'Spray each module at the booth. Right-drag turns it, F finds an unpainted angle, Z undoes.',
                 'When every module is painted, press Return to workbench.']
        y = 178
        for i, s in enumerate(steps):
            self.rect(680, y - 15, 20, 20, orange); self.t(690, y, str(i + 1), 14, 'H', ink, 'm')
            lines = _wrap(s, 30)
            for j, ln in enumerate(lines):
                self.t(710, y + j * 18, ln, 13, 'R', white, limit=250)
            y += 18 * len(lines) + 18
        cols_hex = k.man['factory_colors']
        if cols_hex:
            self.t(680, 470, 'FACTORY COLOURS', 12, 'M', teal)
            for i, hx in enumerate(cols_hex[:6]):
                hx = hx.lstrip('#')
                self.rect(680 + i * 46, 482, 40, 40, '#' + hx)
                self.t(680 + i * 46 + 20, 540, '#' + hx.upper(), 8, 'M', '#8fb0c6', 'm', limit=44)
            self.t(680, 565, 'Original colours of this model', 11, 'M', teal)
        else:
            self.t(680, 520, 'The factory palette is free.', 13, 'R', white, limit=265)

    def p_final(self, p):
        k = self.k
        self.page(p, 'Final assembly', 'JOIN THE PAINTED MODULES')
        self.rect(28, 113, 620, 58, light); self.t(46, 149, 'Return to the workbench. Join each painted module in order.', 19, 'B', limit=590)
        items = p['items']; n = len(items); w = (620 - 10 * (n - 1)) / n
        for i, (si, m) in enumerate(items):
            x = 28 + i * (w + 10); y = 182; h = 395
            self.rect(x, y, w, h, white); self.tag(x + 12, y + 14, '%02d' % (si + 1), orange)
            self.t(x + 74, y + 31, m, 20, 'H', limit=w - 80, what='module name')
            part, other, joint = k.module_root_joint(m)
            built = [q for mm in k.mods[:si] for q in k.mod_parts[mm]]
            keys = built + k.mod_parts[m]
            if joint['physical']:
                d = k.moves(part, other, joint)
                ext = float(np.ptp(np.concatenate([k.scene.mesh[q][0] for q in k.mod_parts[m]]) @ d))
                off = max(ext * .55, .06 * k.scene.diag)
                shift = {q: tuple(d * off) for q in k.mod_parts[m]}
                fn = self.draw(keys, k.mod_parts[m], x + 11, y + 51, w - 22, h - 120, k.cam_for(k.side_of(part) or 'L'), shift, 650)
                pt = np.array(joint['point'], float)
                self.arrw(fn(pt + d * off * .85), fn(pt + d * off * .25))
                self.t(x + 13, y + h - 35, 'Fit %s to %s' % (k.number[part], k.number[other]), 15, 'B', limit=w - 20)
                self.t(x + 13, y + h - 14, '%s joint' % (joint.get('kind') or 'peg').capitalize(), 11, 'M', muted)
            else:
                self.qa['flagged_joins'].append('final: module %s onto %s: seated alignment only' % (m, k.number[other]))
                self.draw(keys, k.mod_parts[m], x + 12, y + 48, w - 24, h - 110, k.cam_for(k.side_of(part) or 'L'), None, 600)
                self.t(x + 13, y + h - 35, 'Align %s with %s' % (k.number[part], k.number[other]), 15, 'B', limit=w - 20)
                self.t(x + 13, y + h - 14, 'Seated view', 11, 'M', muted)
        self.rect(662, 113, 310, 472, ink)
        self.t(680, 146, 'CHECK    /    ORDER', 15, 'M', teal)
        y = 178
        for si2, m in enumerate(k.mods):
            self.rect(680, y - 15, 20, 20, orange if si2 else '#547188'); self.t(690, y, str(si2 + 1), 14, 'H', ink, 'm')
            self.t(710, y, m + ('   (frame)' if si2 == 0 else ''), 14, 'R', white, limit=240)
            y += 30
        self.t(680, 562, 'EACH MODULE KEEPS ITS PAINT', 11, 'M', teal)

    def p_paint(self, p):
        k = self.k
        self.page(p, 'Paint it yourself', 'PAINT ZONES    /    %02d' % len(k.man['paint_zones']))
        self.rect(28, 113, 620, 472, light)
        zone_of = {}
        for zi, z in enumerate(k.man['paint_zones']):
            for part in k.parts:
                if part not in zone_of and any(part.startswith(pf) for pf in z['prefix'] if pf):
                    zone_of[part] = zi
        colors = {part: int(ZONE_PAL[zone_of.get(part, 0) % 5], 16) for part in k.parts}
        self.draw(list(k.parts), [], 47, 135, 582, 430, k.cam_for('L'), None, 1100, colors)
        self.rect(662, 113, 310, 472, ink)
        self.t(680, 146, 'PAINT ZONES', 15, 'M', teal)
        y = 182
        for zi, z in enumerate(k.man['paint_zones']):
            self.rect(680, y - 17, 22, 22, '#' + ZONE_PAL[zi % 5]); self.t(712, y, '%d. %s' % (zi + 1, z['name']), 15, 'R', white, limit=240)
            y += 34
        for j, ln in enumerate(_wrap('Sweep the airbrush over the glowing parts until they take their real colours.', 32)):
            self.t(680, 440 + j * 20, ln, 14, 'R', white, limit=270)
        self.t(680, 562, 'THE KIT IS FINISHED WHEN THE LAST COAT IS DRY', 10, 'M', teal, limit=285)

    # ---------------------------------------------------------------- final inspection
    def p_inspect(self, p):
        k = self.k
        self.page(p, 'Final inspection', '%02d MODULES    /    %02d PARTS' % (len(k.mods), len(k.parts)))
        self.rect(28, 114, 620, 468, light)
        self.draw(list(k.parts), [], 47, 141, 580, 381, k.cam_for('L', 20, .37, .49), None, 1380)
        self.t(51, 554, 'ASSEMBLED    /    LEFT SIDE', 13, 'M', muted)
        mods = k.mods; n = len(mods)
        pitch = 99 if n <= 5 else min(80, 410 / max(n, 1))
        for i, m in enumerate(mods):
            y = 128 + i * pitch
            self.rect(675, y, 20, 20, ink); self.rect(678, y + 3, 14, 14, paper)
            nm = len(k.mod_parts[m])
            self.t(709, y + 17, m, 25 if n <= 5 else 19, 'H', limit=250, what='inspection')
            if n <= 6:
                self.t(675, y + 49, '%d %s seated, no gaps at the joints.' % (nm, 'parts' if nm > 1 else 'part'), 15, limit=285, what='inspection')
        self.t(675, 570, 'MKP     /     BUILD  COMPLETE', 16, 'M', muted)


def _words(n):
    return {1: 'one', 2: 'two', 3: 'three', 4: 'four', 5: 'five', 6: 'six', 7: 'seven', 8: 'eight', 9: 'nine', 10: 'ten'}.get(n, str(n))


def _wrap(s, width):
    out = []; cur = ''
    for w in s.split():
        if len(cur) + len(w) + 1 > width and cur:
            out.append(cur); cur = w
        else:
            cur = (cur + ' ' + w).strip()
    return out + ([cur] if cur else [])
