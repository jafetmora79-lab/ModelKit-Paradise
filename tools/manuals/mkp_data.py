"""Kit data model for the manual generator: everything comes from the exporter's manifest (the game's own data)."""
import hashlib, json, os, re
import numpy as np
from mkp_render import Scene

HERE = os.path.dirname(os.path.abspath(__file__))
SIDE_RE = re.compile(r"(?:^|[_ ])([LR])(?:$|[_ ])")


def sha(*objs):
    h = hashlib.sha1()
    for o in objs:
        h.update(o if isinstance(o, bytes) else json.dumps(o, sort_keys=True).encode())
    return h.hexdigest()[:16]


class Kit:
    def __init__(self, export_dir, kit_id, overrides=None):
        self.dir = os.path.join(export_dir, kit_id)
        self.man = json.load(open(os.path.join(self.dir, "manifest.json")))
        self.bin = open(os.path.join(self.dir, "geom.bin"), "rb").read()
        self.id = kit_id
        self.ov = (overrides or {}).get(kit_id, {})
        self.scene = Scene(self.man, self.bin)
        m = self.man
        self.parts = m["parts"]
        self.number = {k: v["number"] for k, v in self.parts.items()}
        self.name_of = {n: k for k, n in self.number.items()}
        self.title = m["title"]
        meta = m.get("meta", {})
        self.collection = m.get("collection") or meta.get("collection", "")
        self.designation = m.get("designation") or meta.get("designation", "")
        self.mods = [s["module"] for s in m["steps"]]
        self.mod_parts = {s["module"]: list(s["parts"]) for s in m["steps"]}
        self.mod_of = {p: s["module"] for s in m["steps"] for p in s["parts"]}
        self.letters = sorted({v["number"][0] for v in self.parts.values()})
        self.fwd = {"+x": (1, 0, 0), "-x": (-1, 0, 0), "+z": (0, 0, 1), "-z": (0, 0, -1)}[self.ov.get("forward", m.get("forward", "+x"))]
        f = np.array(self.fwd, float)
        self.right = np.cross(f, (0, 1, 0))          # the model's own right
        self.joints = [j for j in m["joints"] if j["a"] in self.parts and j["b"] in self.parts]
        self.adj = {}
        for j in self.joints:
            self.adj.setdefault(j["a"], []).append((j["b"], j))
            self.adj.setdefault(j["b"], []).append((j["a"], j))
        self.hashes = self._hashes()
        self.flags = []

    # ---- hashes: geometry, runners, connectors, assembly, template -------------------------------------------------------
    def _hashes(self):
        m = self.man
        tpl = sha(*[open(os.path.join(HERE, f), "rb").read() for f in ("mkp_book.py", "mkp_render.py", "mkp_data.py")],
                  *[open(os.path.join(HERE, "fonts", f), "rb").read() for f in sorted(os.listdir(os.path.join(HERE, "fonts"))) if f.endswith(".ttf")])
        return {
            "geometry": sha(self.bin, {k: v["bbox"] for k, v in self.parts.items()}),
            "runners": sha(m["runners"], m["def_runners"], self.number, m["bags"]),
            "connectors": sha(m["joints"], m["markers"]),
            "assembly": sha(m["steps"], m["step_text"], m["paint_zones"], m["factory_colors"], self.ov),
            "template": tpl}

    # ---- names ---------------------------------------------------------------------------------------------------------
    def pretty(self, k):
        return k.replace("_", " ")

    def side_of(self, k):
        """'L', 'R' or '' from the part's own name (the model's own left / right)."""
        mm = SIDE_RE.search(k)
        if mm:
            return mm.group(1)
        mm = SIDE_RE.search(self.mod_of.get(k, ""))
        return mm.group(1) if mm else ""

    def cam_for(self, side, yaw=0.0, elev=.45, front=.44):
        """Camera direction (toward the viewer) relative to the model's own frame: from its left (side L) or right (R)."""
        f = np.array(self.fwd, float); r = self.right
        s = -r if side != "R" else r
        c = front * f + elev * np.array([0, 1, 0]) + 1.0 * s
        if yaw:
            a = np.radians(yaw); ca, sa = np.cos(a), np.sin(a)
            c = np.array([c[0] * ca + c[2] * sa, c[1], -c[0] * sa + c[2] * ca])
        return tuple(c)

    # ---- assembly order inside a module ---------------------------------------------------------------------------------
    def module_order(self, mod):
        """Parts of a module in a valid build order, from the verified joint graph (never from part numbers):
        root = the part that connects to an earlier module (or the best connected part), then breadth first. Each entry:
        (part, parent_or_None, joint_or_None)."""
        parts = set(self.mod_parts[mod])
        idx = self.mods.index(mod)
        earlier = {p for m in self.mods[:idx] for p in self.mod_parts[m]}
        ext = {}
        for p in parts:
            for q, j in self.adj.get(p, []):
                if q in earlier:
                    ext.setdefault(p, []).append((q, j))
        def rank(p):
            return (-len(ext.get(p, [])), -sum(1 for q, _ in self.adj.get(p, []) if q in parts), self.number[p])
        if idx > 0 and ext:
            root = sorted(ext, key=rank)[0]
        else:
            root = sorted(parts, key=lambda p: (-sum(1 for q, _ in self.adj.get(p, []) if q in parts), self.number[p]))[0]
        seq = [(root, None, None)]; seen = {root}
        while len(seen) < len(parts):
            cand = []
            for p in seen:
                for q, j in self.adj.get(p, []):
                    if q in parts and q not in seen:
                        cand.append((self.number[q], q, p, j))
            if not cand:
                rest = sorted(parts - seen, key=lambda p: self.number[p])
                self.flags.append("module %s: %s have no verified connection to the rest of the module" % (mod, rest))
                for q in rest:
                    seq.append((q, None, None)); seen.add(q)
                break
            _, q, p, j = sorted(cand)[0]
            seq.append((q, p, j)); seen.add(q)
        return seq

    def module_root_joint(self, mod):
        """(module part, earlier part, joint) the finished module is fitted by, or None (first module)."""
        idx = self.mods.index(mod)
        earlier = {p for m in self.mods[:idx] for p in self.mod_parts[m]}
        best = None
        for p in self.mod_parts[mod]:
            for q, j in self.adj.get(p, []):
                if q in earlier and (best is None or (self.number[p], self.number[q]) < (self.number[best[0]], self.number[best[1]])):
                    best = (p, q, j)
        return best

    def check_text_against_joints(self):
        """The game's own step text names which part goes into which; every named pair must be a verified joint."""
        bad = []
        pat = re.compile(r"(?:Plug|Seat) ([A-Z]\d+) (?:into|on) ([A-Z]\d+)")
        for st in self.man["step_text"]:
            for line in st.get("text", []):
                for a, b in pat.findall(line):
                    pa, pb = self.name_of.get(a), self.name_of.get(b)
                    if pa is None or pb is None or not any(q == pb for q, _ in self.adj.get(pa, [])):
                        bad.append("%s -> %s" % (a, b))
        return bad

    def moves(self, k, other, j):
        """Displacement direction of part k when it is pushed onto `other` at joint j: unit vector from `other` to k's seat,
        pointing from the other part toward k along the joint axis."""
        d = np.array(j["dir"], float); d /= max(np.linalg.norm(d), 1e-9)
        ck = self.center(k); co = self.center(other)
        s = np.sign((ck - co) @ d) or 1.0
        return d * s                                  # exploded position = seated position + (this) * offset

    def center(self, k):
        b = self.parts[k]["bbox"]
        return np.array([b[0] + b[3] / 2, b[1] + b[4] / 2, b[2] + b[5] / 2])

    def extent_along(self, k, d):
        v = self.scene.mesh[k][0] @ d
        return float(v.max() - v.min())
