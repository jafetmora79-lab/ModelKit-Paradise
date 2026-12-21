class_name AppAwards
extends OsApp
## Awards: hobbyist rank, reputation and every achievement with its progress.


func title() -> String:
	return "Awards"


func build(root: VBoxContainer) -> void:
	var head := OsUi.flow(root)
	head.add_child(OsIcon.make("grid", 31, Color(HobbyOs.APPS["awards"][3], 0.15), HobbyOs.APPS["awards"][3]))
	OsUi.label(head, "Awards", "Heading")
	var body := OsUi.scroll(root)
	if Profile.sandbox():
		OsUi.label(body, "Sandbox has no ranks or achievements. Everything is already yours.", "Muted", true)
		return
	var have := Achievements.earned(col())
	var top := OsUi.card(body, OsUi.SURFACE_2, 10)
	var rep := eco().reputation()
	OsUi.label(top, "%s  -  reputation %d" % [eco().rank_name(), rep], "Heading")
	var next := ""
	for r in Economy.RANKS:
		if int(r[0]) > rep:
			next = "Next rank: %s at %d" % [r[1], r[0]]
			break
	OsUi.label(top, "%d of %d achievements%s" % [have.size(), Achievements.LIST.size(), "  -  " + next if next != "" else ""], "Muted", true)
	var g := OsUi.grid(body, clampi(int((os.size.x - 100.0) / 300.0), 1, 3))
	for a in Achievements.LIST:
		var done := have.has(a[0])
		var c := OsUi.card(g, OsUi.SURFACE, 10)
		c.name = "Award_" + String(a[0])
		OsUi.label(c, a[1], "Heading" if done else "", true).add_theme_font_override("font", OsUi.bold())
		OsUi.label(c, a[2], "Muted", true)
		var want := Achievements.target(a)
		var got := want if done else mini(Achievements.count(col(), eco(), a[3]), want)
		var reward := Achievements.reward_text(a)
		OsUi.label(c, ("EARNED " + String(have[a[0]])) if done else "%d / %d%s" % [got, want, "   " + reward if reward != "" else ""], "Money" if done else "Accent", true)
