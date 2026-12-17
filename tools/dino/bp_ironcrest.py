"""PX-02 Ironcrest (Triceratops)."""
from bp import *
B = Blueprint(); P, pair = B.part, B.pair
# tail
P("Tail_5", "Tail", "Tail_4", rect(0.815, FAR, -0.2, 0.15, -0.14, 0.14))
P("Tail_4", "Tail", "Tail_3", rect(0.745, 0.815, -0.2, 0.15, -0.14, 0.14))
P("Tail_3", "Tail", "Tail_2", rect(0.665, 0.745, -0.2, 0.15, -0.14, 0.14))
P("Tail_2", "Tail", "Tail_1", rect(0.585, 0.665, -0.2, 0.15, -0.14, 0.14))
P("Tail_1", "Tail", "Pelvis", rect(0.485, 0.585, -0.2, 0.18, -0.14, 0.14))
# head: three horns, canopy, jaw
pair("Head_BrowHorn_{}", "Head", "Head_Skull", poly((-0.95, 0.27), (-0.72, 0.23), (-0.655, 0.145), (-0.672, 0.10), (-0.745, 0.115)), 0.025, 0.17)
P("Head_NoseHorn", "Head", "Head_Skull", side([(-0.96, 0.08), (-0.895, 0.062), (-0.852, -0.028), (-0.885, -0.062), (-0.955, 0.02)], -0.05, 0.05))
P("Head_Canopy", "Head", "Head_Skull", side([(-0.825, -0.005), (-0.755, 0.082), (-0.715, 0.085), (-0.715, 0.025), (-0.77, -0.012)], -0.065, 0.065))
P("Head_Jaw", "Head", "Head_Skull", side([(-1.0, -0.128), (-0.85, -0.12), (-0.73, -0.09), (-0.665, -0.082), (-0.62, -0.14), (-0.645, -0.30), (-1.0, -0.30)], -0.13, 0.13))
# frill: centre spine, then two panels a side
FRILL = [(-0.588, 0.06), (-0.505, 0.30), (-0.40, 0.56), (-0.28, 0.56), (-0.36, 0.25), (-0.40, 0.075), (-0.47, 0.045)]
P("Frill_Crest", "Frill", "Torso_Front", side(FRILL, -0.085, 0.085))
for sg, tag in ((1, "L"), (-1, "R")):
    P("Frill_Lower_%s" % tag, "Frill", "Frill_Crest", side([(-0.60, 0.0), (-0.50, 0.215), (-0.385, 0.215), (-0.40, 0.02), (-0.47, -0.01)], *sorted((sg * 0.085, sg * 0.45))))
    P("Frill_Upper_%s" % tag, "Frill", "Frill_Crest", side([(-0.57, 0.215), (-0.40, 0.56), (-0.28, 0.56), (-0.36, 0.215)], *sorted((sg * 0.085, sg * 0.45))))
P("Head_Skull", "Head", "Torso_Front", side([(-1.0, -0.30), (-0.625, -0.30), (-0.60, 0.20), (-1.0, 0.30)], -0.15, 0.15))
# body armour
P("Armour_Spine", "Chassis", "Torso_Front", side([(-0.165, 0.245), (-0.125, 0.33), (0.045, 0.345), (0.06, 0.255), (-0.02, 0.24)], -0.10, 0.10))
P("Armour_BackFront", "Chassis", "Torso_Front", side([(-0.335, 0.18), (-0.30, 0.245), (-0.04, 0.245), (-0.02, 0.185), (-0.12, 0.155), (-0.30, 0.16)], -0.14, 0.14))
P("Armour_BackRear", "Chassis", "Torso_Rear", side([(0.062, 0.235), (0.11, 0.36), (0.18, 0.345), (0.205, 0.26), (0.13, 0.215)], -0.115, 0.115))
P("Armour_Rump", "Chassis", "Pelvis", side([(0.215, 0.245), (0.27, 0.29), (0.40, 0.245), (0.50, 0.135), (0.465, 0.09), (0.36, 0.19), (0.235, 0.215)], -0.14, 0.14))
pair("Armour_RearShell_{}", "Chassis", "Pelvis", poly((0.11, 0.128), (0.14, 0.215), (0.30, 0.225), (0.36, 0.165), (0.33, 0.128), (0.22, 0.168)), 0.05, 0.24)
P("Armour_Belly", "Chassis", "Torso_Front", rect(-0.17, 0.08, -0.30, -0.145, -0.13, 0.13))
# legs: armour, then skeleton
pair("Leg_Front_{}_Shoulder", "Front Leg {}", "Leg_Front_{}_Hip", poly((-0.44, -0.065), (-0.40, 0.07), (-0.22, 0.15), (-0.165, 0.05), (-0.22, -0.045), (-0.30, -0.145), (-0.385, -0.125)), 0.262)
pair("Leg_Rear_{}_HipPlate", "Rear Leg {}", "Leg_Rear_{}_Hip", poly((0.088, 0.0), (0.17, 0.125), (0.30, 0.155), (0.35, 0.07), (0.315, -0.025), (0.272, -0.125), (0.20, -0.132), (0.188, -0.052), (0.13, -0.072)), 0.262)
pair("Leg_Front_{}_Guard", "Front Leg {}", "Leg_Front_{}_Lower", poly((-0.418, -0.34), (-0.34, -0.245), (-0.238, -0.29), (-0.328, -0.415), (-0.382, -0.415)), 0.30)
pair("Leg_Rear_{}_Guard", "Rear Leg {}", "Leg_Rear_{}_Lower", poly((0.278, -0.272), (0.36, -0.215), (0.44, -0.262), (0.42, -0.362), (0.36, -0.41), (0.29, -0.378)), 0.30)
pair("Leg_Front_{}_Foot", "Front Leg {}", "Leg_Front_{}_Lower", box(-0.62, -0.12, -FAR, -0.405), 0.15)
pair("Leg_Rear_{}_Foot", "Rear Leg {}", "Leg_Rear_{}_Lower", box(0.14, 0.52, -FAR, -0.405), 0.15)
pair("Leg_Front_{}_Lower", "Front Leg {}", "Leg_Front_{}_Upper", box(-0.50, -0.15, -0.405, -0.232), 0.17)
pair("Leg_Rear_{}_Lower", "Rear Leg {}", "Leg_Rear_{}_Upper", box(0.19, 0.50, -0.405, -0.222), 0.17)
pair("Leg_Front_{}_Upper", "Front Leg {}", "Leg_Front_{}_Hip", box(-0.46, -0.15, -0.232, -0.11), 0.18)
pair("Leg_Rear_{}_Upper", "Rear Leg {}", "Leg_Rear_{}_Hip", box(0.14, 0.42, -0.222, -0.11), 0.18)
pair("Leg_Front_{}_Hip", "Front Leg {}", "Torso_Front", poly((-0.47, -0.11), (-0.165, -0.11), (-0.16, 0.14), (-0.45, 0.12)), 0.19)
pair("Leg_Rear_{}_Hip", "Rear Leg {}", "Torso_Rear", poly((0.08, -0.11), (0.37, -0.11), (0.37, 0.14), (0.09, 0.14)), 0.19)
# chassis
P("Pelvis", "Chassis", "Torso_Rear", box(0.20, 0.52, -0.3, 0.45))
P("Torso_Rear", "Chassis", "Torso_Front", box(-0.02, 0.20, -0.35, 0.45))
P("Torso_Front", "Chassis", None)
PARTS = B.parts
