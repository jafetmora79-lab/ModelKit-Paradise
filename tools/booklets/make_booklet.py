"""Draws one kit's printed assembly booklet from the game's own files, in the look of the owner's supplied booklets
(Seraph, Ronin, ...): cream paper, numbered steps, the part to fit in orange.

  python -I tools/booklets/make_booklet.py <kit> [--series "NEURAL FRAME"] [--out DIR]     (run from the repo root)

Needs numpy, Pillow and PyMuPDF. Reads assets/kits/<kit>/<kit>_blockout.glb, <kit>_albedo.png, scripts/<kit>_kitdata.gd and
scripts/kit_defs.gd; writes pages.zip, links.json, manifest.json (default booklet/<kit>/) and the catalog entry.
Afterwards: python -I tools/booklets/to_webp.py booklet/<kit>/pages.zip, then tests/booklet_test.gd -- <kit>.
The drawing rule (light, outline, colours) is the one of the supplied manual kit (render.py), without its compiler.
"""
import argparse, hashlib, io, json, re, struct, sys, zipfile
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path
import numpy as np
from PIL import Image

PAPER, INK, ORANGE, MUTED, RULE, WHITE = "#fffdf4", "#0f1f33", "#e44f13", "#466079", "#c6c3b8", "#ffffff"
GREY, HOT = (0xE2, 0xED, 0xF4), (0xFF, 0x86, 0x2B)
W, H, SCALE = 500, 640, 1.75
FRONT = (0.45, 0.45, -1.0)            # camera direction in GLB axes; every kit's three-quarter view (humanoids look to -z)
BEHIND = (-0.45, 0.45, 1.0)
PIN, BORE = (0x8E, 0x9E, 0xAC), (0x1B, 0x2C, 0x3E)      # moulded pins and drilled holes, so that a joint can be read at a glance
root = Path.cwd()
PARTS = {}                             # part name -> (points, normals, triangles, uv, kind of triangle: 0 skin, 1 pin, 2 hole), filled once per process
TEX = None


def look(front):
    global FRONT, BEHIND
    FRONT = front; BEHIND = (-front[0], front[1], -front[2])


def load(kit, front=FRONT):
    global TEX
    look(front)
    raw = (root / f"assets/kits/{kit}/{kit}_blockout.glb").read_bytes()
    n = struct.unpack("<I", raw[12:16])[0]
    g = json.loads(raw[20:20 + n]); data = memoryview(raw)[20 + n + 8:]

    def arr(i):
        a = g["accessors"][i]; v = g["bufferViews"][a["bufferView"]]
        kind = {5126: "<f4", 5123: "<u2", 5125: "<u4"}[a["componentType"]]
        k = {"SCALAR": 1, "VEC2": 2, "VEC3": 3}[a["type"]]
        assert "byteStride" not in v, "interleaved GLB"
        return np.frombuffer(data, kind, a["count"] * k, v.get("byteOffset", 0) + a.get("byteOffset", 0)).reshape(-1, k)
    for o in g["nodes"]:
        if "mesh" not in o:
            continue
        assert not {"translation", "rotation", "scale", "matrix"} & set(o), "part %s is not flattened" % o["name"]
        got = []; at0 = 0
        for pr in g["meshes"][o["mesh"]]["primitives"]:
            at = pr["attributes"]; mat = g["materials"][pr["material"]]["name"] if "material" in pr else ""; pts = arr(at["POSITION"]).astype("f8"); tri = arr(pr["indices"]).reshape(-1, 3).astype("i8")
            uv = arr(at["TEXCOORD_0"]).astype("f8") if "TEXCOORD_0" in at else np.zeros((len(pts), 2))
            got.append((pts, arr(at["NORMAL"]).astype("f8"), tri + at0, uv, np.full(len(tri), 1 if mat.startswith("INT_pin") else 2 if mat.startswith("INT_hole") else 0)))
            at0 += len(pts)
        PARTS[o["name"]] = tuple(np.concatenate(x) for x in zip(*got))
    TEX = np.asarray(Image.open(root / f"assets/kits/{kit}/{kit}_albedo.png").convert("RGB"))


def norm(a):
    a = np.asarray(a, "f8")
    return a / np.linalg.norm(a)


def axes(cam):
    z = norm(cam)
    up = np.array([0.0, 1.0, 0.0]) if abs(z[1]) < 0.97 else np.array([0.0, 0.0, 1.0])
    x = norm(np.cross(up, z)); y = np.cross(x, z)
    return np.array([x, y, z]).T


def render(keys, hot=(), cam=FRONT, shift=None, box=(400, 400), colour=False, near=None):
    """Picture of the parts fitted into `box` pixels, and the function that maps a 3D point to its pixel.
    near = (point, radius): a detail; the parts that are not hot are cut off at that distance."""
    shift = shift or {}
    R = axes(cam); P = {k: (PARTS[k][0] + shift.get(k, 0)) @ R for k in keys}
    pts = np.concatenate([v if near is None or k in hot else np.clip(v, near[0] @ R - near[1], near[0] @ R + near[1]) for k, v in P.items()]); mn = pts.min(0); span = np.ptp(pts, axis=0)
    ss = 1                                                   # pictures are placed at half size: that smooths them, as in the supplied kit
    sc = min((box[0] * ss - 12) / span[0], (box[1] * ss - 12) / span[1])
    w, h = (span[:2] * sc + 12).astype(int) + 1
    Z = np.full(w * h, -1e9); ident = np.zeros(w * h, "i4"); img = np.zeros((w * h, 3), "f4")
    light = R @ norm([-0.42, -0.75, 0.55])
    for i, k in enumerate(keys):
        _, ns, tri, uv, sort = PARTS[k]
        q = (P[k] - mn) * sc + 6; lit = 0.73 + 0.27 * (ns @ light)
        a, b, c = q[tri[:, 0]], q[tri[:, 1]], q[tri[:, 2]]
        D = (b[:, 0] - a[:, 0]) * (c[:, 1] - a[:, 1]) - (b[:, 1] - a[:, 1]) * (c[:, 0] - a[:, 0])
        lo = np.clip(np.ceil(np.minimum(np.minimum(a, b), c)[:, :2]), 0, [w - 1, h - 1]).astype(int)
        hi = np.clip(np.floor(np.maximum(np.maximum(a, b), c)[:, :2]), 0, [w - 1, h - 1]).astype(int)
        wh = hi - lo + 1; ok = (np.abs(D) > 1e-5) & (wh > 0).all(1)
        idx = np.where(ok)[0]; cnt = wh[idx, 0] * wh[idx, 1]
        cut = np.searchsorted(np.cumsum(cnt), np.arange(400_000, cnt.sum() + 400_000, 400_000), "right")
        for part in np.split(np.arange(len(idx)), np.unique(np.clip(cut + 1, 0, len(idx)))):
            if not len(part):
                continue
            t = idx[part]; m = cnt[part]
            f = np.repeat(t, m); o = np.arange(m.sum()) - np.repeat(np.cumsum(m) - m, m)
            x = lo[f, 0] + o % wh[f, 0]; y = lo[f, 1] + o // wh[f, 0]
            s = ((x - a[f, 0]) * (c[f, 1] - a[f, 1]) - (y - a[f, 1]) * (c[f, 0] - a[f, 0])) / D[f]
            u = ((y - a[f, 1]) * (b[f, 0] - a[f, 0]) - (x - a[f, 0]) * (b[f, 1] - a[f, 1])) / D[f]
            r = 1 - s - u; ins = np.minimum(np.minimum(s, u), r) > -1e-5
            f, s, u, r, at = f[ins], s[ins], u[ins], r[ins], (y * w + x)[ins]
            d = s * b[f, 2] + u * c[f, 2] + r * a[f, 2]
            front = d >= Z[at]
            f, s, u, r, at, d = f[front], s[front], u[front], r[front], at[front], d[front]
            order = np.lexsort((d, at)); last = np.r_[at[order][1:] != at[order][:-1], True][:len(order)]
            q1 = order[last]; f, s, u, r, at = f[q1], s[q1], u[q1], r[q1], at[q1]
            Z[at] = d[q1]; ident[at] = i + 1
            l = s * lit[tri[f, 1]] + u * lit[tri[f, 2]] + r * lit[tri[f, 0]]
            if colour:
                t2 = s[:, None] * uv[tri[f, 1]] + u[:, None] * uv[tri[f, 2]] + r[:, None] * uv[tri[f, 0]]
                px = (np.mod(t2, 1.0) * [TEX.shape[1], TEX.shape[0]]).astype(int)
                base = TEX[np.clip(px[:, 1], 0, TEX.shape[0] - 1), np.clip(px[:, 0], 0, TEX.shape[1] - 1)]
                img[at] = np.clip(base * (l * 1.05)[:, None] + 8, 0, 255)
            else:
                img[at] = np.clip(np.array([HOT if k in hot else GREY, HOT if k in hot else PIN, BORE])[sort[f]] * l[:, None], 0, 255)
            if colour and sort.any():
                img[at[sort[f] > 0]] = 44
    Z = Z.reshape(h, w); A = ident.reshape(h, w); im = img.reshape(h, w, 3).astype("u1").copy()
    size = max(w, h); edge = np.zeros_like(A, bool)
    for ax in (0, 1):
        e = (np.roll(A, 1, ax) != A) | (np.abs(Z - np.roll(Z, 1, ax)) > size * 0.033)
        edge |= e | np.roll(e, -1, ax)
    im[edge] = (27, 44, 62)
    solid = (A > 0) | edge
    if near is not None:                                      # a detail sits in a thin frame
        for x in (im[:2], im[-2:], im[:, :2], im[:, -2:]):
            x[:] = (150, 160, 170)
        for x in (solid[:2], solid[-2:], solid[:, :2], solid[:, -2:]):
            x[:] = True
    out = Image.fromarray(np.dstack([im, 255 * solid.astype("u1")]), "RGBA")
    return out, lambda p: ((np.asarray(p) @ R - mn) * sc + 6)[:2] / ss


def job(spec):
    """One drawing, in a worker process: PNG bytes, size and the arrow's two ends in pixels (or None)."""
    kind = spec["kind"]; box = spec["box"]
    if kind != "fit":
        cam, arrow = FRONT, None
        if spec.get("hot"):                                  # a module hidden from the front (a wing on the back) is shown from behind
            seen = []
            for c in (FRONT, BEHIND):
                px = np.asarray(render(spec["keys"], spec["hot"], c, box=(160, 160))[0]).astype(int)
                seen.append(int(((px[..., 0] > px[..., 2] + 60) & (px[..., 3] > 0)).sum()))
            if seen[0] < 0.45 * seen[1]:
                cam, arrow = BEHIND, "behind"
        im, _ = render(spec["keys"], spec.get("hot", ()), cam, box=box, colour=spec.get("colour", False))
    else:
        a, b = spec["part"], spec["onto"]
        if spec["dir"] is None:                             # no peg geometry: the seated pair, from the side that shows the part best
            best = None
            for cam in ((0.45, 0.45, -1), (-0.45, 0.45, -1), (1, 0.4, 0.2), (-1, 0.4, 0.2), (0.45, 0.45, 1), (-0.45, 0.45, 1)):
                small, _ = render([a, b], [a], cam, box=(120, 120))
                px = np.asarray(small).astype(int); seen = int(((px[..., 0] > px[..., 2] + 60) & (px[..., 3] > 0)).sum())
                if best is None or seen > best[0] * 1.15:
                    best = (seen, cam)
            im, _ = render([a, b], [a], best[1], box=box); arrow = None
        else:
            d = norm(spec["dir"]); p = np.array(spec["at"])
            view = np.array(FRONT); side = view - d * (view @ d)
            if np.linalg.norm(side) < 0.35:                  # the peg points at the reader: look from the side instead
                side = np.array([1.0, 0.45, -0.25]); side = side - d * (side @ d)
            cam = norm(norm(side) - 0.18 * d)
            A = PARTS[a][0] @ d; B = PARTS[b][0] @ d
            sa, sb = (np.ptp(PARTS[x][0], axis=0).max() for x in (a, b)); near = None; low = B.min()
            size = max(sa, sb); gap = max(0.42 * size, 0.12)
            if sa < 0.45 * sb:                               # a small part on a big one: show the place, not the whole big part
                near = (p, 1.25 * sa); gap = max(0.6 * sa, 0.12); low = max(low, p @ d - 0.45 * sa)
            off = A.max() - low + gap
            im, fn = render([a, b], [a], cam, {a: -d * off}, box, near=near)
            tip = p + d * (low - p @ d)
            arrow = [list(map(float, fn(tip - d * gap * 0.84))), list(map(float, fn(tip - d * gap * 0.12)))]
    buf = io.BytesIO(); im.save(buf, "PNG")
    return buf.getvalue(), im.size, arrow


def plan(kit):
    """Steps, joints and texts from the kit data. Joint order is the game's own step text, then the joints it leaves out."""
    d = json.loads((root / f"scripts/{kit}_kitdata.gd").read_text(encoding="utf8").split('"""')[1])
    num = d["numbers"]; back = {v: k for k, v in num.items()}
    order = [p for s in d["steps"] for p in s["parts"]]; mod = d["modules"]
    left = {frozenset((m["a"], m["b"])): m for m in d["markers"]}
    steps = []
    built = set()
    for s in d["steps"]:
        built |= set(s["parts"]); fits = []

        def add(part, onto):
            m = left.pop(frozenset((part, onto)), None)
            if m is None:
                return
            v = None
            if m["valid"] and m["geometry"]:                 # peg on m["a"], pointing along d (kit axes: z up)
                v = np.array([m["d"][0], m["d"][2], -m["d"][1]]) * (1 if m["a"] == part else -1)
            fits.append({"part": part, "onto": onto, "dir": None if v is None else v.tolist(), "at": [m["p"][0], m["p"][2], -m["p"][1]]})
        for line in s["text"]:
            hit = re.match(r"Plug (\w+) into (\w+)", line)
            if hit:
                add(back[hit[1]], back[hit[2]])
        for m in sorted((m for k, m in left.items() if k <= built), key=lambda m: sorted(order.index(x) for x in (m["a"], m["b"]))[::-1]):
            onto, part = sorted((m["a"], m["b"]), key=order.index)
            add(part, onto)
        steps.append({"name": s["module"], "letter": s["runner"], "parts": s["parts"], "fits": fits})
    assert not left, "joints without a page: %s" % list(left)
    return d, num, steps


def main():
    ap = argparse.ArgumentParser(); ap.add_argument("kit"); ap.add_argument("--series", default="NEURAL FRAME"); ap.add_argument("--out"); ap.add_argument("--beast", type=int, choices=(1, -1), help="animals: 1 if the kit looks to +x, -1 if it looks to -x (rhino)")
    a = ap.parse_args(); kit = a.kit; look((0.6 * a.beast, 0.45, a.beast) if a.beast else FRONT)
    try:
        import pymupdf as fitz
    except ImportError:
        import fitz
    d, num, steps = plan(kit)
    title = re.search(r'"%s": \["([^"]+)"' % kit, (root / "scripts/kit_defs.gd").read_text(encoding="utf8"))[1]
    names = sorted(num, key=num.get)
    fonts = {"H": root / "assets/ui/fonts/Rajdhani-Bold.ttf", "M": root / "assets/ui/fonts/IBMPlexMono-Medium.ttf",
             "R": root / "tools/booklets/fonts/DejaVuSans.ttf", "B": root / "tools/booklets/fonts/DejaVuSans-Bold.ttf"}
    fobj = {k: fitz.Font(fontfile=str(v)) for k, v in fonts.items()}
    rgb = lambda c: tuple(int(c[i:i + 2], 16) / 255 for i in (1, 3, 5))
    jobs = []; pages = []; links = {}

    # ---- a page is a list of drawing calls, so that all pictures can be made first, in parallel
    def new():
        pages.append([]); return len(pages)

    def t(x, y, s, size, f="R", col=INK, align="l", limit=None):
        w = fobj[f].text_length(s, size)
        if limit and w > limit:
            size *= limit / w; w = limit
        pages[-1].append(("t", x - (w if align == "r" else w / 2 if align == "m" else 0), y, s, size, f, col))

    def rect(x, y, w, h, col):
        pages[-1].append(("r", x, y, w, h, col))

    def pic(x, y, w, h, **spec):
        spec["box"] = (round(w * SCALE * 2), round(h * SCALE * 2)); jobs.append(spec)
        pages[-1].append(("p", x, y, w, h, len(jobs) - 1))

    def link(code, x, y, w, h, to=0):
        links.setdefault(str(len(pages)), []).append([code, x / W, y / H, w / W, h / H, to])

    def frame(right):
        n = new(); rect(0, 0, W, H, PAPER)
        t(32, 35, "MKP    /    " + title.upper(), 12, "M", limit=230); t(468, 35, right, 12, "M", MUTED, "r")
        rect(32, 45.6, 436, 1.2, INK); rect(32, 594.6, 436, 1.2, INK)
        t(250, 618.5, a.series + " SERIES", 11, "M", MUTED, "m")
        t(468 if n % 2 else 32, 619, "%02d" % n, 16, "M", align="r" if n % 2 else "l")
        return n

    def fit(f, x, y, w, ih):
        rect(x, y, 51.5, 23.5, ORANGE); t(x + 25.7, y + 16.4, num[f["part"]], 14, "M", WHITE, "m")
        t(x + 61, y + 17, "to " + num[f["onto"]], 20, "H")
        link(num[f["part"]], x, y, 53, 26); link(num[f["onto"]], x + 60, y, 84, 26)
        pic(x, y + 38, w, ih, kind="fit", **f)
        t(x, y + 72 + ih, "Fit %s to %s" % (num[f["part"]], num[f["onto"]]), 15, "B")
        t(x + w, y + 72 + ih, "PEG" if f["dir"] else "SNAP", 11, "M", MUTED, "r")

    def fits(fs, y, ih):
        if len(fs) == 1:
            fit(fs[0], 32, y, 436, ih)
        for i, f in enumerate(fs if len(fs) > 1 else []):
            fit(f, 32 + 228 * i, y, 208, ih)

    frame("ASSEMBLY GUIDE")
    t(31, 132, title.upper(), 75, "H", limit=436); t(34, 163, a.series + "    /    ASSEMBLY EDITION", 13, "M", ORANGE)
    pic(32, 185, 436, 290, kind="view", keys=names, colour=True)
    rect(32, 504.3, 436, 4, ORANGE)
    for x, n, l in ((32, len(names), "PARTS"), (182, len(d["runners"]), "RUNNERS"), (332, len(steps), "MODULES")):
        t(x, 554.5, "%02d" % n, 39, "H"); t(x, 579, l, 12, "M")

    first = {}                                                # module page numbers: every step begins on a left page
    n_list = (len(names) + 15) // 16; at = 2 + n_list + n_list % 2 * 0
    at += at % 2
    for s in steps:
        first[s["name"]] = at; at += 2 * max(1, -(-len(s["fits"]) // 4))
    page_of = {p: first[s["name"]] for s in steps for p in s["parts"]}
    for k in range(n_list):
        some = names[k * 16:k * 16 + 16]; frame("PARTS LIST")
        t(32, 98.5, "Parts", 36.5, "H"); t(137, 98.5, "%s \u2013 %s" % (num[some[0]], num[some[-1]]), 37, "H")
        for i, p in enumerate(some):
            x = 32 + 109.5 * (i % 4); y = 121 + 92 * (i // 4)
            rect(x, y - 0.3, 101.7, 1.1, RULE); t(x - 0.5, y + 19, num[p], 15.5, "M", ORANGE)
            pic(x + 4, y + 23, 94, 62, kind="view", keys=[p]); link(num[p], x, y, 109.5, 90, page_of[p])
        if k == 0:
            t(32, 529, "Select a part code to jump to its module.", 14, "B")
            t(32, 552, "Read the diagrams from left to right. Orange marks the part to fit.", 13)
            t(32, 575, "Arrows show insertion. Pairs without arrows show the final fit.", 13)
    if len(pages) % 2 == 0:                                    # keep steps on left pages
        frame("READING GUIDE"); t(32, 104, "Before you begin", 38, "H")
        for i, s in enumerate(("Open one runner at a time and keep its letter with it.", "Cut each part close to the frame, then trim the mark.",
                               "Try every joint before pressing it home.", "Left and right are the model's own.")):
            rect(32, 137.6 + 38 * i, 14.3, 14.3, INK); rect(33.8, 139.4 + 38 * i, 10.7, 10.7, PAPER); t(59.5, 150 + 38 * i, s, 14)
    built = []
    for i, s in enumerate(steps):
        chunks = [s["fits"][k:k + 4] for k in range(0, len(s["fits"]), 4)] or [[]]
        built += s["parts"]
        for c, fs in enumerate(chunks):
            n = frame("STEP %02d    /    %d OF %d" % (i + 1, c + 1, len(chunks)))
            assert c or n == first[s["name"]], (s["name"], n)
            rect(32, 64.8, 61, 49.5, ORANGE); t(62.5, 101.5, "%02d" % (i + 1), 35, "H", WHITE, "m"); t(107, 104, s["name"], 42, "H")
            t(32, 147.5, "RUNNER %s    /    PARTS FOR THIS SPREAD" % s["letter"], 13, "M", ORANGE, limit=436)
            strip = []
            for f in fs:
                strip += [p for p in (f["onto"], f["part"]) if p not in strip]
            strip = strip or s["parts"][:5]
            cell = 436 / len(strip)
            for k, p in enumerate(strip):
                x = 32 + cell * k
                pic(x + 3, 162, cell - 6, 67, kind="view", keys=[p]); t(x + cell / 2, 252, num[p], 16 if len(strip) < 8 else 13, "M", align="m")
                link(num[p], x, 150, cell, 118)
            rect(32, 274.8, 436, 1.1, RULE); t(32, 304.5, "ORANGE   /   PART TO FIT", 13, "M", ORANGE)
            fits(fs[:2], 328, 174)
            frame("STEP %02d    /    FIT" % (i + 1)); last = c == len(chunks) - 1
            if fs[2:]:
                fits(fs[2:], 68, 145)
            else:
                t(32, 86, "MODULE CHECK", 13, "M", ORANGE); pic(32, 106, 436, 178, kind="view", keys=s["parts"])
            rect(32, 305.2, 436, 1.1, RULE)
            t(32, 333.5, "ASSEMBLY CHECK" if last else "FINISHED MODULE   /   REFERENCE", 13, "M", ORANGE)
            pic(32, 348, 436, 168, kind="view", keys=list(built) if last else s["parts"], hot=s["parts"] if last and i else ())
            if not last:
                x = ("Continue on the next spread.", "The picture above shows the complete module.")
            elif i == 0:
                x = ("Check the %s against the drawing." % s["name"].lower(), "Keep the %s on the mat." % s["name"].lower())
            else:
                x = ("Check the highlighted module against the drawing.", "Check the joint from the opposite side before continuing.")
            t(32, 551, x[0], 14, "B"); t(32, 574, x[1], 14)
    frame("MOUNTING GUIDE"); t(32, 98, "Runner guide", 38, "H")
    t(32, 133, "Use the runner letter to find each part in the inventory.", 15)
    t(32, 157.5, "For hand painting, wait for the booth prompt before final mounting.", 13, limit=434)
    for i, s in enumerate(steps):
        y = 201.5 + 38 * i
        t(32, y, s["name"], 16, "B"); t(468, y, "Runner %s   /   %d parts" % (s["letter"], len(s["parts"])), 14, "M", MUTED, "r")
        rect(32, y + 10.2, 436, 1.1, RULE); link("", 32, y - 23.5, 436, 35, first[s["name"]])
    frame("FINAL INSPECTION"); t(32, 99, "Complete assembly", 39.5, "H")
    pic(32, 122, 436, 334, kind="view", keys=names)
    for i, s in enumerate(("Check both sides against the drawing.", "Verify each module is seated.", "Check that all %d pieces are in place." % len(names))):
        rect(32, 473 + 38 * i, 14.3, 14.3, INK); rect(33.8, 474.8 + 38 * i, 10.7, 10.7, PAPER); t(59.5, 485.5 + 38 * i, s, 16)
    frame("REFERENCE"); t(32, 101.5, "Assembly index", 41.5, "H")
    for i, s in enumerate(steps):
        y = 146 + 43 * i
        t(32, y, "%02d" % (i + 1), 13, "M", ORANGE); t(84, y, s["name"], 19, "B"); t(468, y, "%02d" % first[s["name"]], 16, "M", align="r")
        rect(32, y + 13.6, 436, 1.1, RULE); link("", 32, y - 25, 436, 39, first[s["name"]])
    if len(pages) % 2:
        frame("NOTES")

    with ProcessPoolExecutor(3, initializer=load, initargs=(kit, FRONT)) as pool:
        art = list(pool.map(job, jobs, chunksize=2))
    doc = fitz.open()
    for calls in pages:
        pg = doc.new_page(width=W, height=H)
        for k, v in fonts.items():
            pg.insert_font(fontname=k, fontfile=str(v))
        for c in calls:
            if c[0] == "r":
                pg.draw_rect(fitz.Rect(c[1], c[2], c[1] + c[3], c[2] + c[4]), color=None, fill=rgb(c[5]), width=0)
            elif c[0] == "t":
                pg.insert_text((c[1], c[2]), c[3], fontsize=c[4], fontname=c[5], color=rgb(c[6]))
            else:
                _, x, y, w, h, j = c; png, (iw, ih), arrow = art[j]; y0 = y
                z = min(w / iw, h / ih); x += (w - iw * z) / 2; y += (h - ih * z) / 2
                pg.insert_image(fitz.Rect(x, y, x + iw * z, y + ih * z), stream=png)
                if arrow == "behind":
                    pg.insert_text((468 - fobj["M"].text_length("SEEN FROM BEHIND", 11), y0 - 14.5), "SEEN FROM BEHIND", fontsize=11, fontname="M", color=rgb(MUTED))
                elif arrow:
                    p, q = (np.array(v) * z + [x, y] for v in arrow); v = q - p; ln = np.linalg.norm(v)
                    if ln > 2:
                        v /= ln; nn = np.array([-v[1], v[0]]); head = min(10.0, ln * 0.6)
                        for col, wd in ((PAPER, 6.5), (INK, 3.0)):
                            pg.draw_line(tuple(p), tuple(q), color=rgb(col), width=wd)
                            pg.draw_polyline([tuple(q - v * head + nn * head * 0.55), tuple(q), tuple(q - v * head - nn * head * 0.55)], color=rgb(col), width=wd)
    out = Path(a.out) if a.out else root / "booklet" / kit
    out.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(out / "pages.zip", "w", zipfile.ZIP_STORED) as z:
        for i, pg in enumerate(doc):
            z.writestr("%02d.png" % (i + 1), pg.get_pixmap(matrix=fitz.Matrix(SCALE, SCALE)).tobytes("png"))
    (out / "links.json").write_text(json.dumps(links), encoding="utf8")
    sha = lambda p: hashlib.sha256(p.read_bytes().replace(b"\r\n", b"\n") if p.suffix == ".gd" else p.read_bytes()).hexdigest()
    mf = {"title": title, "parts": len(names), "pages": len(doc),
          "modules": [{"name": s["name"], "page": first[s["name"]], "parts": [num[p] for p in s["parts"]],
                       "joins": [[num[f["part"]], num[f["onto"]]] for f in s["fits"] if not {f["part"], f["onto"]} <= set(s["parts"])]} for s in steps],
          "ids": num, "hashes": {kit + ".glb": sha(root / f"assets/kits/{kit}/{kit}_blockout.glb"), kit + "_kitdata.gd": sha(root / f"scripts/{kit}_kitdata.gd")}}
    (out / "manifest.json").write_text(json.dumps(mf), encoding="utf8")
    if not a.out:
        cat = json.loads((root / "booklet/catalog.json").read_text(encoding="utf8"))
        cat[kit] = {"title": title, "pages": len(doc), "parts": len(names)}
        (root / "booklet/catalog.json").write_text(json.dumps(cat, indent=2), encoding="utf8")
    print(kit, len(doc), "pages,", len(jobs), "drawings,", sum(len(s["fits"]) for s in steps), "joints")


if __name__ == "__main__":
    main()
