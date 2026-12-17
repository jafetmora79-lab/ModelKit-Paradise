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
## id -> [name, price, organizer anchor kind]. Only the nippers do anything yet; the rest are equipment for later.
const TOOLS := {
	"spare_nippers": ["Spare nippers", 60, "nipper"], "file_set": ["Needle file set", 40, "file"],
	"tweezers": ["Fine tweezers", 30, "tweezer"], "sanding_sticks": ["Sanding sticks", 25, "sanding"],
}


static func finish_of(id: String) -> String:
	if float(PAINTS[id][2]) > 0.0:
		return "Metallic"
	return "Matte" if id in ["black", "grey", "green"] else "Gloss"


static func colour(id: String) -> Color:
	return PAINTS[id][1]


static func buy_paint(col: Collection, eco: Economy, id: String) -> String:
	if col.paints.has(id):
		return "Already yours"
	var price: int = PAINTS[id][3]
	if eco.money < price:
		return "Needs $%d" % price
	eco.money -= price
	eco.save()
	col.paints.append(id)
	col.save()
	return ""


static func buy_tool(col: Collection, eco: Economy, id: String) -> String:
	if col.tools.has(id):
		return "Already yours"
	var price: int = TOOLS[id][1]
	if eco.money < price:
		return "Needs $%d" % price
	eco.money -= price
	eco.save()
	col.tools.append(id)
	col.save()
	return ""
