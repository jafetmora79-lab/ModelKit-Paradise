class_name Supplies
extends RefCounted
## Everything HobbySupply sells besides paint, and what each thing does. A permanent item is owned once; a consumable
## counts its remaining uses. Physical bench tools (PaintShop.TOOLS) also go in col.tools so the room can show them.

const CATEGORIES := ["Cutters", "Sanding", "Painting", "Photography", "Display"]
## id -> {name, group, price, uses (0 = permanent), text}
const ITEMS := {
	"spare_nippers": {"name": "Precision nippers", "group": "Cutters", "price": 180, "uses": 0,
		"text": "Cleaner gate cuts. Models finished from now on are graded one step higher."},
	"sanding_sticks": {"name": "Sanding sheets", "group": "Sanding", "price": 25, "uses": 5,
		"text": "Pack of 5. Sand a finished model's gate marks at the spray booth: one grade higher."},
	"file_set": {"name": "Needle file set", "group": "Sanding", "price": 160, "uses": 0,
		"text": "Sand any number of models without using sheets."},
	"tweezers": {"name": "Fine tweezers", "group": "Sanding", "price": 60, "uses": 0,
		"text": "Careful detail fitting: +3 finish points on your photographs."},
	"topcoat_matte": {"name": "Matte topcoat", "group": "Painting", "price": 30, "uses": 3,
		"text": "Three coats. A flat finish some customers ask for; +3 finish points in photographs."},
	"topcoat_gloss": {"name": "Gloss topcoat", "group": "Painting", "price": 30, "uses": 3,
		"text": "Three coats. A shining finish some customers ask for; +3 finish points in photographs."},
	"diffuser": {"name": "Softbox diffusers", "group": "Photography", "price": 140, "uses": 0,
		"text": "Soft, even light: +5 points on every photograph."},
	"display_base": {"name": "Display base", "group": "Display", "price": 35, "uses": 1,
		"text": "One base. Orders that ask for a base use it up on delivery."},
}
const GRADES := ["", "Standard", "Clean", "Showcase"]


static func count(col: Collection, id: String) -> int:
	if Profile.sandbox():
		return 99                      # consumables never run out
	return int(col.supplies.get(id, 0))


static func owns(col: Collection, id: String) -> bool:
	return col.tools.has(id) or count(col, id) > 0


static func buy(col: Collection, eco: Economy, id: String) -> String:
	var it: Dictionary = ITEMS[id]
	var permanent := int(it["uses"]) == 0
	if permanent and owns(col, id):
		return "Already yours"
	if not eco.afford(int(it["price"])):
		return "Needs $%d" % it["price"]
	eco.spend(int(it["price"]))
	eco.save()
	if PaintShop.TOOLS.has(id) and not col.tools.has(id):
		col.tools.append(id)
	if not permanent or not PaintShop.TOOLS.has(id):
		col.supplies[id] = count(col, id) + maxi(int(it["uses"]), 1)
	col.save()
	return ""


## The sanding tool in hand: "file" (needle files, unlimited), "sheets" (a pack, one sheet per cleaned piece) or "" (none).
static func sander(col: Collection) -> String:
	if col.tools.has("file_set"):
		return "file"
	return "sheets" if count(col, "sanding_sticks") > 0 else ""


## The gate-cutting quality of the cutter in hand: 1 the kit nippers, 2 precision nippers.
static func cutter_tier(col: Collection) -> int:
	return 2 if col.tools.has("spare_nippers") else 1


## Assembly grade of a finished model, 1 - 3: the cutter it was built with, plus sanding.
static func grade(m: Dictionary) -> int:
	return clampi(int(m.get("cut", 1)) + (1 if bool(m.get("sanded", false)) else 0), 1, 3)


static func sand(col: Collection, uid: String) -> String:
	var m := col.model(uid)
	if m.is_empty():
		return "No model"
	if bool(m.get("sanded", false)):
		return "Already sanded"
	if not col.tools.has("file_set"):
		if count(col, "sanding_sticks") <= 0:
			return "Needs sanding sheets or a needle file set (HobbySupply)"
		col.supplies["sanding_sticks"] = count(col, "sanding_sticks") - 1
	m["sanded"] = true
	col.save()
	return ""


## `kind` is "matte" or "gloss".
static func topcoat(col: Collection, uid: String, kind: String) -> String:
	var m := col.model(uid)
	if m.is_empty():
		return "No model"
	if String(m.get("topcoat", "")) == kind:
		return "It already has that topcoat"
	var id := "topcoat_" + kind
	if count(col, id) <= 0:
		return "No %s topcoat left (HobbySupply)" % kind
	col.supplies[id] = count(col, id) - 1
	m["topcoat"] = kind
	col.save()
	return ""
