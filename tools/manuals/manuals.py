"""Premium illustrated assembly manuals: one generator for every kit.

  python tools/manuals/manuals.py build --kit rex            one kit
  python tools/manuals/manuals.py build --changed            only kits whose geometry/runner/connector/assembly/template hash differs
  python tools/manuals/manuals.py build --all                every kit of KitDefs.IDS
  python tools/manuals/manuals.py status                     which shipped manuals are out of date

Pipeline per kit: Godot exports the kit exactly as the game loads it (manifest + assembled geometry) -> deterministic offline
render (numba) -> reportlab PDF per route (printable, kept outside the game) -> PyMuPDF rasterises the pages -> lossy WebP page
files + manifest.json in assets/manuals/<kit>/ (shipped, loaded page by page). See tools/manuals/README.md."""
import argparse, io, json, os, subprocess, sys, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
REPO = os.path.abspath(os.path.join(HERE, '..', '..'))
GODOT = os.environ.get('GODOT', r'C:\Users\Themo\Downloads\godot45\editor\Godot_v4.5-stable_win64_console.exe')
GODOT_WIN = os.environ.get('GODOT_WINDOWED', GODOT.replace('_console', ''))
FORMAT = 1
SCALE = float(os.environ.get('MKP_SCALE', '1.5'))
QUALITY = int(os.environ.get('MKP_QUALITY', '82'))


def all_ids():
    src = open(os.path.join(REPO, 'scripts', 'kit_defs.gd'), encoding='utf-8').read()
    line = next(l for l in src.splitlines() if l.startswith('const IDS'))
    return [x.strip().strip('"') for x in line[line.index('[') + 1:line.index(']')].split(',')]


def run_godot(args, windowed=False, timeout=900):
    exe = GODOT_WIN if windowed and os.path.exists(GODOT_WIN) else GODOT
    cmd = [exe] + (['--rendering-method', 'gl_compatibility'] if windowed else ['--headless']) + ['--path', REPO] + args
    p = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
    return p.returncode, p.stdout + p.stderr


def export_kit(kid, cache):
    out = os.path.join(cache, 'export')
    rc, log = run_godot(['-s', 'tools/manuals/export_kit.gd', '--', kid, out])
    if 'EXPORTED' not in log:
        raise RuntimeError('export of %s failed:\n%s' % (kid, log[-1500:]))
    return out


def make_hero(kid, cache, force=False):
    """Cover image: real Godot render. Tall models (humanoids) get a second view from behind on the other side, side by side."""
    from PIL import Image
    f = os.path.join(cache, 'hero', kid + '.png')
    if os.path.exists(f) and not force:
        return f
    os.makedirs(os.path.dirname(f), exist_ok=True)
    a = f[:-4] + '_a.png'; b = f[:-4] + '_b.png'
    run_godot(['-s', 'tools/manuals/render_hero.gd', '--', kid, a, '58'], windowed=True, timeout=300)
    if not os.path.exists(a):
        return None
    ia = Image.open(a).convert('RGBA')
    if ia.width / ia.height < 0.75:
        run_godot(['-s', 'tools/manuals/render_hero.gd', '--', kid, b, '-125'], windowed=True, timeout=300)
        if os.path.exists(b):
            ib = Image.open(b).convert('RGBA'); h = ia.height
            ib = ib.resize((int(ib.width * h / ib.height), h), Image.LANCZOS)
            out = Image.new('RGBA', (ia.width + ib.width + int(h * .12), h), (0, 0, 0, 0))
            out.paste(ib, (0, 0), ib); out.paste(ia, (ib.width + int(h * .12), 0), ia)
            out.save(f); return f
    ia.save(f)
    return f


def stale(kid, hashes, out_dir):
    f = os.path.join(out_dir, kid, 'manifest.json')
    if not os.path.exists(f):
        return ['missing']
    old = json.load(open(f)).get('hashes', {})
    return [k for k in hashes if old.get(k) != hashes[k]]


def build_kit(kid, args, overrides):
    import fitz
    from PIL import Image
    from mkp_data import Kit
    from mkp_book import Book
    cache = os.path.abspath(args.cache); out_dir = os.path.abspath(args.out); pdf_dir = os.path.abspath(args.pdf_dir)
    t0 = time.time()
    exp = os.path.join(cache, 'export')
    if not args.skip_export or not os.path.exists(os.path.join(exp, kid, 'manifest.json')):
        export_kit(kid, cache)
    kit = Kit(exp, kid, overrides)
    why = stale(kid, kit.hashes, out_dir)
    if args.changed and not why:
        print('%-12s up to date' % kid); return None
    hero = None if args.no_hero else make_hero(kid, cache, args.redo_hero)
    os.makedirs(pdf_dir, exist_ok=True)
    dest = os.path.join(out_dir, kid); os.makedirs(dest, exist_ok=True)
    for f in os.listdir(dest):
        if f.endswith('.mkp') or f.endswith('.json'):
            os.remove(os.path.join(dest, f))
    routes = {}; qa = {'kit': kid, 'routes': {}}
    bad = kit.check_text_against_joints()
    for route in ('pre', 'paint'):
        pdf = os.path.join(pdf_dir, '%s-%s.pdf' % (kid, 'pre-painted' if route == 'pre' else 'paint-it-myself'))
        book = Book(kit, route, pdf, os.path.join(cache, kid), hero)
        recs = book.build()
        doc = fitz.open(pdf)
        assert len(doc) == len(recs), 'page count mismatch'
        for rec, page in zip(recs, doc):
            pix = page.get_pixmap(matrix=fitz.Matrix(SCALE, SCALE), alpha=False)
            im = Image.frombytes('RGB', (pix.width, pix.height), pix.samples)
            buf = io.BytesIO(); im.save(buf, 'WEBP', quality=QUALITY, method=6)
            rec['file'] = '%s_%s.mkp' % (route, rec['id'])
            open(os.path.join(dest, rec['file']), 'wb').write(buf.getvalue())
            rec['bytes'] = len(buf.getvalue())
        routes[route] = {'studio': bool(book.studio), 'pages': recs}
        qa['routes'][route] = checks(kit, book, recs)
        qa['routes'][route]['flags'] = book.qa
    qa['text_vs_joints_mismatch'] = bad
    qa['module_flags'] = kit.flags
    qa['joints_without_peg'] = ['%s-%s' % (kit.number[j['a']], kit.number[j['b']]) for j in kit.joints if not j['physical']]
    man = {'format': FORMAT, 'kit': kid, 'title': kit.title, 'page': [1000, 640], 'scale': SCALE, 'hashes': kit.hashes,
           'generated': time.strftime('%Y-%m-%d'), 'paint_route': 'studio' if routes['paint']['studio'] else 'classic',
           'routes': routes}
    json.dump(man, open(os.path.join(dest, 'manifest.json'), 'w'), separators=(',', ':'))
    json.dump(qa, open(os.path.join(dest, 'qa.json'), 'w'), indent=1)
    size = sum(os.path.getsize(os.path.join(dest, f)) for f in os.listdir(dest))
    print('%-12s %2d+%2d pages  %5.1f MB  %.0fs  stale=%s  flags: clipped=%d joins=%d occl=%d' % (
        kid, len(routes['pre']['pages']), len(routes['paint']['pages']), size / 1e6, time.time() - t0, why or 'none',
        sum(len(qa['routes'][r]['flags']['clipped_labels']) for r in qa['routes']), len(qa['joints_without_peg']),
        sum(len(qa['routes'][r]['flags']['occluded']) for r in qa['routes'])))
    return qa


def checks(kit, book, recs):
    """Automated QA of one route: every part is shown, every step is a valid build order, links resolve."""
    res = {'ok': True, 'problems': []}
    shown = set()
    for p in book.pages:
        if p['kind'] == 'step':
            if p['sub'] == 0:
                shown.add(book.orders[p['module']][0][0])
            shown |= {x[0] for x in p['panels']}
    inv = {c[1] for rows in book.inv for row in rows for c in row if c[0] == 'part'}
    for name, got in (('step pages', shown), ('inventory', inv)):
        if got != set(kit.parts):
            res['ok'] = False; res['problems'].append('%s miss %s' % (name, sorted(set(kit.parts) - got)))
    for m in kit.mods:
        have = set()
        for i, (part, parent, joint) in enumerate(book.orders[m]):
            if i and (parent not in have or joint is None or not (joint['a'] in (part, parent) and joint['b'] in (part, parent))):
                res['ok'] = False; res['problems'].append('%s: %s placed before its parent' % (m, kit.number[part]))
            have.add(part)
    ids = {r['id'] for r in recs}
    for r in recs:
        for l in r['links']:
            if l['page'] not in ids:
                res['ok'] = False; res['problems'].append('dead link %s on %s' % (l['page'], r['id']))
    res['pages'] = len(recs); res['links'] = sum(len(r['links']) for r in recs)
    return res


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('cmd', choices=['build', 'status'])
    ap.add_argument('--kit', action='append'); ap.add_argument('--all', action='store_true'); ap.add_argument('--changed', action='store_true')
    ap.add_argument('--out', default=os.path.join(REPO, 'assets', 'manuals'))
    ap.add_argument('--pdf-dir', default=os.path.join(REPO, 'build', 'manuals', 'pdf'))
    ap.add_argument('--cache', default=os.path.join(REPO, 'build', 'manuals', 'cache'))
    ap.add_argument('--skip-export', action='store_true'); ap.add_argument('--no-hero', action='store_true'); ap.add_argument('--redo-hero', action='store_true')
    args = ap.parse_args()
    ov = json.load(open(os.path.join(HERE, 'overrides.json'))) if os.path.exists(os.path.join(HERE, 'overrides.json')) else {}
    ids = args.kit or (all_ids() if (args.all or args.changed or args.cmd == 'status') else [])
    if not ids:
        ap.error('give --kit ID, --changed or --all')
    for kid in ids:
        try:
            if args.cmd == 'status':
                from mkp_data import Kit
                export_kit(kid, os.path.abspath(args.cache)) if not args.skip_export else None
                kit = Kit(os.path.join(os.path.abspath(args.cache), 'export'), kid, ov)
                print('%-12s %s' % (kid, ', '.join(stale(kid, kit.hashes, os.path.abspath(args.out))) or 'up to date'))
            else:
                build_kit(kid, args, ov)
        except Exception as e:
            print('%-12s SKIPPED: %s' % (kid, str(e).splitlines()[0][:200])); import traceback; traceback.print_exc()


if __name__ == '__main__':
    main()
