class_name AppSupply
extends OsApp
## HobbySupply: paints as bottles, equipment as product cards. Purchases appear on the rack and in the tool storage.

const CATEGORIES := ["All", "Standard colors", "Metallic paints", "Matte finishes", "Gloss finishes", "Hobby tools", "Accessories"]
const TOOL_ICONS := {"spare_nippers": "nippers", "file_set": "tools", "tweezers": "nippers", "sanding_sticks": "shelves"}

var category := "All"


func title() -> String:
	return "HobbySupply"


func _paint_in(id: String) -> bool:
	var finish := PaintShop.finish_of(id)
	match category:
		"All": return true
		"Standard colors": return int(PaintShop.PAINTS[id][3]) == 0
		"Metallic paints": return finish == "Metallic"
		"Matte finishes": return finish == "Matte"
		"Gloss finishes": return finish == "Gloss"
	return false


func build(root: VBoxContainer) -> void:
	var head := OsUi.hbox(root)
	head.add_child(OsIcon.make("brush", 30, HobbyOs.APPS["supply"][3]))
	OsUi.label(head, "HobbySupply", "Heading")
	OsUi.label(head, "Paints and bench equipment", "Muted")
	var chips := OsUi.flow(root)
	for c in CATEGORIES:
		OsUi.chip(chips, c, c == category, func():
			category = c
			os.refresh())
	var body := OsUi.scroll(root)
	var cols := clampi(int((os.size.x - 90.0) / 170.0), 4, 7)
	var paints := PaintShop.PAINTS.keys().filter(_paint_in)
	if not paints.is_empty():
		var g := OsUi.grid(body, cols)
		for id in paints:
			var spec: Array = PaintShop.PAINTS[id]
			var have := col().paints.has(id)
			var c := OsUi.card(g, OsUi.SURFACE, 9)
			c.add_child(OsIcon.Bottle.make(spec[1], float(spec[2]) > 0.0, PaintShop.finish_of(id) == "Matte", Vector2(90, 92)))
			var row := OsUi.hbox(c, 6)
			var sw := ColorRect.new()
			sw.color = spec[1]
			sw.custom_minimum_size = Vector2(12, 12)
			sw.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			row.add_child(sw)
			OsUi.label(row, spec[0]).add_theme_font_override("font", OsUi.bold())
			OsUi.label(c, PaintShop.finish_of(id) + " finish", "Muted")
			OsUi.button(c, "Owned" if have else "Buy  $%d" % spec[3], func():
				var why := PaintShop.buy_paint(col(), eco(), id)
				os.notify(why if why != "" else "%s added to your paint rack" % spec[0])
				hub().refresh_world()
				os.refresh(), "" if have else "Primary", not have and eco().money >= int(spec[3])).name = "Paint_" + id
	if category in ["All", "Hobby tools"]:
		OsUi.label(body, "Hobby tools", "Heading")
		OsUi.label(body, "Equipment for your workshop. These are decorative for now: filing, sanding and tweezer work are not in the game yet.", "Muted", true)
		var t := OsUi.grid(body, mini(cols, 4))
		for id in PaintShop.TOOLS:
			var spec: Array = PaintShop.TOOLS[id]
			var have := col().tools.has(id)
			var c := OsUi.card(t, OsUi.SURFACE, 9)
			c.add_child(OsIcon.make(TOOL_ICONS[id], 62, OsUi.SURFACE_3, OsUi.ACCENT))
			OsUi.label(c, spec[0]).add_theme_font_override("font", OsUi.bold())
			OsUi.label(c, "Decorative - no gameplay use yet", "Muted", true)
			OsUi.button(c, "Owned" if have else "Buy  $%d" % spec[1], func():
				var why := PaintShop.buy_tool(col(), eco(), id)
				os.notify(why if why != "" else "%s delivered to your tool storage" % spec[0])
				hub().refresh_world()
				os.refresh(), "" if have else "Primary", not have and eco().money >= int(spec[1])).name = "Tool_" + id
	if category == "Accessories":
		var c := OsUi.card(body)
		OsUi.label(c, "Accessories are coming soon.", "Heading")
		OsUi.label(c, "Display bases and masking supplies will be listed here once they work in the workshop.", "Muted", true)
