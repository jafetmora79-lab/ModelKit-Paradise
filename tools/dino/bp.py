"""Shared blueprint helpers. Blender coordinates of the source GLB: +z up, head at -y, body centre x = 0.  A cell is a prism;
cells are cut in the order given, each taking its share of what is left, so neighbours share the very same mating face.
The last part keeps whatever remains (it is the root)."""
FAR = 2.0
def side(pts, x0=-FAR, x1=FAR): return ("x", pts, x0, x1)          # polygon in (y, z), extruded across x
def rect(y0, y1, z0, z1, x0=-FAR, x1=FAR): return side([(y0, z0), (y1, z0), (y1, z1), (y0, z1)], x0, x1)
class Blueprint:
    def __init__(s): s.parts = []
    def part(s, name, module, parent, *cells): s.parts.append((name, module, parent, list(cells)))
    def pair(s, name, module, parent, cell, x0, x1=FAR):
        """The same cut on the left (_L, +x) and the right (_R): x0..x1 is distance from the centre line.
        `{}` in name / module / parent becomes L or R."""
        for sg, tag in ((1, "L"), (-1, "R")):
            pts = cell[1]; a, b = sorted((sg * x0, sg * x1))
            s.part(name.format(tag), module.format(tag), parent.format(tag) if parent else None, side(pts, a, b))
def poly(*p): return side(list(p))
def box(y0, y1, z0, z1): return rect(y0, y1, z0, z1)
