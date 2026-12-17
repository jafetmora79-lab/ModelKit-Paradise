class_name AppCommissions
extends OsApp
## CommissionDesk: commissions are not in the game yet.


func title() -> String:
	return "CommissionDesk"


func build(root: VBoxContainer) -> void:
	var head := OsUi.hbox(root)
	head.add_child(OsIcon.make("briefcase", 30, HobbyOs.APPS["commissions"][3]))
	OsUi.label(head, "CommissionDesk", "Heading")
	var body := OsUi.scroll(root)
	var row := OsUi.hbox(body, 14)
	var a := OsUi.card(row, OsUi.SURFACE, 16)
	OsUi.label(a, "COMING SOON", "Accent")
	OsUi.label(a, "Build to order", "Display")
	OsUi.label(a, "Customers will ask for a particular kit in particular colours. Accept the order, build and paint it, photograph it and get paid.", "", true)
	OsUi.label(a, "Nothing can be ordered or earned here yet.", "Muted", true)
	var b := OsUi.card(row, OsUi.SURFACE, 16)
	b.modulate = Color(1, 1, 1, 0.55)
	OsUi.label(b, "Preview of an order card", "Muted")
	var who := OsUi.hbox(b)
	who.add_child(OsIcon.make("user", 34, OsUi.SURFACE_3))
	var v := OsUi.vbox(who, 0)
	OsUi.label(v, "A collector")
	OsUi.label(v, "Requested kit, colours and payment", "Muted")
	var actions := OsUi.hbox(b)
	OsUi.button(actions, "Accept", func(): pass, "Primary", false)
	OsUi.button(actions, "Decline", func(): pass, "", false)
