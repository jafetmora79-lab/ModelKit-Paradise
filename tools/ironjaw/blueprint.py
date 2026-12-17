"""Ironjaw component blueprint (32 parts), written before cutting.  Blender coordinates of the source GLB: +z up, head at -y,
body centre line x = CX.  Each cell is a prism; cells are cut IN THIS ORDER, each taking its share from what is left, so two
neighbours always get the very same mating face.  The last part is whatever remains."""
CX = 0.035                                     # the model sits slightly off the x origin
FAR = 2.0
def box(x0, x1, y0, y1, z0=-FAR, z1=FAR):      # x relative to the centre line
    return ("z", [(CX + x0, y0), (CX + x1, y0), (CX + x1, y1), (CX + x0, y1)], z0, z1)
def side(s, x0, x1, y0, y1, z0=-FAR, z1=FAR):  # s = +1 / -1, x0..x1 is distance out from the centre line
    return box(min(s*x0, s*x1), max(s*x0, s*x1), y0, y1, z0, z1)
def half(point, normal, y0, y1, z0=-FAR, z1=FAR):
    """Plan-view half space beyond `point` along `normal`, limited to y0..y1 (used for the curved tail)."""
    px, py = point; nx, ny = normal; L = (nx*nx + ny*ny) ** 0.5; nx /= L; ny /= L; tx, ty = -ny, nx
    q = [(px + tx*FAR, py + ty*FAR), (px - tx*FAR, py - ty*FAR), (px - tx*FAR + nx*FAR, py - ty*FAR + ny*FAR), (px + tx*FAR + nx*FAR, py + ty*FAR + ny*FAR)]
    for axis, lim, keep in ((1, y0, 1), (1, y1, -1)):
        out = []
        for i, a in enumerate(q):
            b = q[(i + 1) % len(q)]; ia = (a[axis] - lim)*keep >= 0; ib = (b[axis] - lim)*keep >= 0
            if ia: out.append(a)
            if ia != ib:
                t = (lim - a[axis]) / (b[axis] - a[axis]); out.append((a[0] + (b[0] - a[0])*t, a[1] + (b[1] - a[1])*t))
        q = out
    return ("z", q, z0, z1)
def side_profile(points, x0, x1):              # polygon in (y, z), extruded across x
    return ("x", points, CX + x0, CX + x1)
def front_profile(points, y0, y1):             # polygon in (x, z), extruded along y
    return ("y", points, y0, y1)
def knee(s, y0, y1):                           # front knee: everything outward and below the plane 0.6*(x'-0.40) - 0.8*z = 0
    pts = [(0.30, -0.075), (0.55, 0.1125), (1.2, 0.1125), (1.2, -FAR), (0.30, -FAR)]
    return front_profile([(CX + s*x, z) for x, z in pts], y0, y1)

FRONT_Y, REAR_Y = (-0.72, -0.17), (-0.06, 0.335)
FRONT_HIP_Y, REAR_HIP_Y = (-0.43, -0.17), (-0.04, 0.28)   # the hip blocks are short: a longer cell shaves strips off the neck and tail
PARTS = []                                     # (name, group, parent, cells)
def part(name, group, parent, *cells): PARTS.append((name, group, parent, list(cells)))

# tail, from the tip inwards (cuts sit in the dark gaps between the armour rings; the blade stays on segment 6)
part("Tail_6", "tail", "Tail_5", half((-0.278, 0.855), (-1, -0.1), 0.6, FAR))
part("Tail_5", "tail", "Tail_4", half((-0.171, 0.858), (-1, 0.05), 0.6, FAR))
part("Tail_4", "tail", "Tail_3", half((-0.008, 0.793), (-0.6, 0.8), 0.6, FAR))
part("Tail_3", "tail", "Tail_2", half((0.06, 0.65), (-0.1, 1), 0.55, FAR))
part("Tail_2", "tail", "Tail_1", box(-FAR, FAR, 0.475, FAR))
part("Tail_1", "tail", "Chassis_Rear", box(-0.2, 0.2, 0.285, 0.475))
# head group
MOUTH = [(-1.1, 0.012), (-0.917, 0.012), (-0.835, 0.020), (-0.745, 0.025), (-0.690, 0.036), (-0.660, 0.050), (-0.640, 0.044), (-0.608, 0.024), (-0.600, -0.3), (-1.1, -0.3)]
part("Jaw", "head", "Head", side_profile(MOUTH, -0.17, 0.17))
part("Head", "head", "Neck", box(-0.17, 0.17, -1.2, -0.50))
part("Cockpit", "head", "Armour_Front", ("z", [(0.094, -0.406), (0.078, -0.431), (-0.025, -0.431), (-0.038, -0.406), (-0.054, -0.275), (-0.035, -0.138), (-0.019, -0.129), (0.075, -0.129), (0.090, -0.140), (0.110, -0.275)], 0.155, 0.4))
part("Neck", "head", "Chassis_Front", box(-0.14, 0.14, -0.50, -0.435))
# legs: foot, lower, upper, hip - the same numbers on the left and the right
for s, tag in ((1, "L"), (-1, "R")):
    part(f"Front_{tag}_Foot", "leg", f"Front_{tag}_Lower", side(s, 0.14, FAR, *FRONT_Y, z1=-0.175))
    part(f"Front_{tag}_Lower", "leg", f"Front_{tag}_Upper", knee(s, *FRONT_Y))
    part(f"Front_{tag}_Upper", "leg", f"Front_{tag}_Hip", side(s, 0.215, FAR, *FRONT_Y))
    part(f"Front_{tag}_Hip", "leg", "Chassis_Front", side(s, 0.14, 0.215, *FRONT_HIP_Y))
    part(f"Rear_{tag}_Foot", "leg", f"Rear_{tag}_Lower", side(s, 0.14, FAR, *REAR_Y, z1=-0.175))
    # lower leg: below and behind the line y - z = 0.22
    part(f"Rear_{tag}_Lower", "leg", f"Rear_{tag}_Upper", ("x", [(0.02, -0.2), (0.27, 0.05), (0.5, 0.05), (0.5, -0.2)], min(CX + s*0.24, CX + s*FAR), max(CX + s*0.24, CX + s*FAR)))
    part(f"Rear_{tag}_Upper", "leg", f"Rear_{tag}_Hip", side(s, 0.235, FAR, *REAR_Y))
    part(f"Rear_{tag}_Hip", "leg", "Chassis_Rear", side(s, 0.14, 0.235, *REAR_HIP_Y))
# body armour and chassis
part("Flank_L", "armour", "Chassis_Front", box(0.10, 0.3, -0.20, -0.005, -0.1, 0.12))
part("Flank_R", "armour", "Chassis_Front", box(-0.3, -0.10, -0.20, -0.005, -0.1, 0.12))
part("Armour_Front", "armour", "Chassis_Front", box(-0.3, 0.3, -0.435, -0.06, 0.12, 0.4))
part("Armour_Rear", "armour", "Chassis_Rear", box(-0.3, 0.3, -0.06, 0.285, 0.12, 0.4))
part("Chassis_Front", "chassis", None, box(-0.5, 0.5, -0.8, -0.06))
part("Chassis_Rear", "chassis", "Chassis_Front")
