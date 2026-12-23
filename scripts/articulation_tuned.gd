class_name ArticulationTuned
extends RefCounted
## Hand-checked joints, one kit at a time. A kit listed here uses these joints instead of the generated ones in ArticulationData, and
## can be played with in StationPlay. Pivots sit on the real joint discs of the model (rest space, bench units; forward +x, up +y).
## A joint: [id, kind, parent, pivot, axes, parts], an axis: [axis, min, max, label, mirror]. `SOLO` joints exist on one side only,
## because the two sides were cut differently: presets and mirroring leave them alone.

const Y := Vector3(0, 1, 0)
const Z := Vector3(0, 0, 1)

const SOLO := ["lion/Hind Leg R:knee"]

const KITS := {
	# The jaw, fangs and most of the mane are one piece (Head_Block_01), so the jaw cannot open. The tail chain is one piece plus the
	# blade. The left hind leg is one piece from thigh to shin, so only the right one has a knee.
	"lion": [
		["Top Mount:turn", "turret", "", Vector3(-0.6, 3.68, 0.02), [[Y, -150, 150, "turn left / right", -1], [Z, -2, 14, "tilt down / up", 1]], ["Top_Mount_Block_01"]],
		["Head:neck", "neck", "", Vector3(2.35, 2.95, 0.02), [[Y, -24, 24, "look left / right", -1], [Z, -14, 16, "look down / up", 1]],
			["Head_Block_01", "Head_Block_02", "Head_Block_03", "Head_Block_04", "Head_Block_05", "Head_Block_06", "Head_Block_07", "Head_Block_08", "Head_Block_09", "Head_Block_10"]],
		["Tail:1", "tail", "", Vector3(-1.95, 2.78, 0.0), [[Y, -32, 32, "sway left / right", -1], [Z, -16, 12, "lift up / down", 1]], ["Tail_Block_01"]],
		["Tail:2", "tail", "Tail:1", Vector3(-4.5, 3.28, 0.0), [[Y, -40, 40, "sway left / right", -1], [Z, -30, 30, "lift up / down", 1]], ["Tail_Block_02"]],
		["Front Leg L:hip", "hip", "", Vector3(1.81, 2.24, -0.8), [[Z, -28, 32, "swing back / forward", 1]], ["Front_Leg_L_Block_01", "Front_Leg_L_Block_03", "Front_Leg_L_Block_06"]],
		["Front Leg L:knee", "knee", "Front Leg L:hip", Vector3(1.8, 1.69, -1.2), [[Z, -35, 45, "bend", 1]], ["Front_Leg_L_Block_05"]],
		["Front Leg L:ankle", "ankle", "Front Leg L:knee", Vector3(2.665, 0.55, -1.2), [[Z, -35, 35, "paw down / up", 1]], ["Front_Leg_L_Block_02", "Front_Leg_L_Block_04", "Front_Leg_L_Block_07"]],
		["Front Leg R:hip", "hip", "", Vector3(1.81, 2.24, 0.8), [[Z, -28, 32, "swing back / forward", 1]], ["Front_Leg_R_Block_01", "Front_Leg_R_Block_04", "Front_Leg_R_Block_06"]],
		["Front Leg R:knee", "knee", "Front Leg R:hip", Vector3(1.8, 1.69, 1.2), [[Z, -35, 45, "bend", 1]], ["Front_Leg_R_Block_05"]],
		["Front Leg R:ankle", "ankle", "Front Leg R:knee", Vector3(2.665, 0.55, 1.2), [[Z, -35, 35, "paw down / up", 1]], ["Front_Leg_R_Block_02", "Front_Leg_R_Block_03"]],
		["Hind Leg L:hip", "hip", "", Vector3(-0.925, 2.77, -0.75), [[Z, -28, 32, "swing back / forward", 1]], ["Hind_Leg_L_Block_01", "Hind_Leg_L_Block_04"]],
		["Hind Leg L:ankle", "ankle", "Hind Leg L:hip", Vector3(-1.97, 0.62, -1.3), [[Z, -35, 35, "paw down / up", 1]], ["Hind_Leg_L_Block_02", "Hind_Leg_L_Block_03", "Hind_Leg_L_Block_05"]],
		["Hind Leg R:hip", "hip", "", Vector3(-0.93, 2.77, 0.75), [[Z, -28, 32, "swing back / forward", 1]], ["Hind_Leg_R_Block_01", "Hind_Leg_R_Block_05"]],
		["Hind Leg R:knee", "knee", "Hind Leg R:hip", Vector3(-2.0, 1.5, 1.25), [[Z, -40, 30, "bend", 1]], ["Hind_Leg_R_Block_04"]],
		["Hind Leg R:ankle", "ankle", "Hind Leg R:knee", Vector3(-2.0, 0.54, 1.3), [[Z, -35, 35, "paw down / up", 1]], ["Hind_Leg_R_Block_02", "Hind_Leg_R_Block_03"]],
	],
}


static func has(kit: String) -> bool:
	return KITS.has(kit)


## The kit's joints in the form Articulation uses.
static func joints(kit: String) -> Array:
	var out := []
	for t in KITS[kit]:
		var id := String(t[0])
		var module := id.get_slice(":", 0)
		var p: Vector3 = t[3]
		var axes := []
		for a in t[4]:
			var d: Vector3 = a[0]
			axes.append({"axis": [d.x, d.y, d.z], "min": a[1], "max": a[2], "label": a[3], "mirror": a[4]})
		out.append({"id": id, "module": module, "kind": t[1], "parent": t[2], "side": module.right(1) if module.right(2) in [" L", " R"] else "",
			"pivot": [p.x, p.y, p.z], "axes": axes, "parts": t[5], "solo": SOLO.has(kit + "/" + id)})
	return out
