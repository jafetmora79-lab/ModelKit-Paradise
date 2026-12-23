class_name PaintShop
extends RefCounted
## The paints and tools that can be owned. Paint is a recolour of the moulded texture (shading and panel detail stay).

## id -> [name, colour, metallic, price]
const PAINTS := {
	"white": ["Gloss white", Color(0.93, 0.93, 0.92), 0.0, 0], "black": ["Matte black", Color(0.07, 0.07, 0.08), 0.0, 0],
	"red": ["Signal red", Color(0.80, 0.10, 0.09), 0.0, 0], "blue": ["Cobalt blue", Color(0.10, 0.24, 0.72), 0.0, 0],
	"yellow": ["Safety yellow", Color(0.96, 0.76, 0.08), 0.0, 0], "grey": ["Frame grey", Color(0.42, 0.44, 0.47), 0.0, 0],
	"orange": ["Burnt orange", Color(0.92, 0.42, 0.06), 0.0, 20], "green": ["Field green", Color(0.18, 0.42, 0.20), 0.0, 20],
	"purple": ["Royal purple", Color(0.40, 0.16, 0.66), 0.0, 25], "cyan": ["Ice cyan", Color(0.08, 0.72, 0.85), 0.0, 25],
	"silver": ["Metallic silver", Color(0.74, 0.76, 0.80), 0.85, 45], "gunmetal": ["Gunmetal", Color(0.26, 0.28, 0.33), 0.8, 45],
	"gold": ["Metallic gold", Color(0.92, 0.70, 0.26), 0.9, 60], "copper": ["Metallic copper", Color(0.80, 0.42, 0.25), 0.9, 60],
}
const FREE := ["white", "black", "red", "blue", "yellow", "grey"]
## Bench tools the room can show: id -> [name, price, organizer anchor kind]. What they do is in Supplies.ITEMS.
const TOOLS := {
	"spare_nippers": ["Precision nippers", 180, "nipper"], "file_set": ["Needle file set", 160, "file"],
	"tweezers": ["Fine tweezers", 60, "tweezer"], "sanding_sticks": ["Sanding sheets", 25, "sanding"],
}


static func finish_of(id: String) -> String:
	if float(PAINTS[id][2]) > 0.0:
		return "Metallic"
	return "Matte" if id in ["black", "grey", "green"] else "Gloss"


## The shop paint a free colour counts as ("" when it is not close to any). Metallic paints only match a metal finish.
static func nearest(c: Color, metal := false) -> String:
	var best := ""
	var near := 0.189
	var a := _lab(c)
	for id in PAINTS:
		if (float(PAINTS[id][2]) > 0.0) != metal:
			continue
		var d := a.distance_to(_lab(PAINTS[id][1]))
		if d < near:
			near = d
			best = id
	return best


## Perceptual colour space (OKLab), hue weighed over lightness: a light and a dark grey are both grey, never a pale blue.
static func _lab(c: Color) -> Vector3:
	var l := c.srgb_to_linear()
	var x := pow(0.4122214708 * l.r + 0.5363325363 * l.g + 0.0514459929 * l.b, 1.0 / 3.0)
	var y := pow(0.2119034982 * l.r + 0.6806995451 * l.g + 0.1073969566 * l.b, 1.0 / 3.0)
	var z := pow(0.0883024619 * l.r + 0.2817188376 * l.g + 0.6299787005 * l.b, 1.0 / 3.0)
	return Vector3(0.55 * (0.2104542553 * x + 0.7936177850 * y - 0.0040720468 * z),
		1.6 * (1.9779984951 * x - 2.4285922050 * y + 0.4505937099 * z), 1.6 * (0.0259040371 * x + 0.7827717662 * y - 0.8086757660 * z))


static func has_metallic(col: Collection) -> bool:
	return col.paints.any(func(id): return PAINTS.has(id) and float(PAINTS[id][2]) > 0.0)


static func colour(id: String) -> Color:
	return PAINTS[id][1]


static func buy_paint(col: Collection, eco: Economy, id: String) -> String:
	if col.paints.has(id):
		return "Already yours"
	var price: int = PAINTS[id][3]
	if not eco.afford(price):
		return "Needs $%d" % price
	eco.spend(price)
	eco.save()
	col.paints.append(id)
	col.save()
	return ""


static func buy_tool(col: Collection, eco: Economy, id: String) -> String:
	return Supplies.buy(col, eco, id)
