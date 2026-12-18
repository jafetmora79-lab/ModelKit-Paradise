class_name AppSettings
extends OsApp


func title() -> String:
	return "Settings"


func build(root: VBoxContainer) -> void:
	var head := OsUi.hbox(root)
	head.add_child(OsIcon.make("gear", 30, HobbyOs.APPS["settings"][3]))
	OsUi.label(head, "Settings", "Heading")
	var body := OsUi.scroll(root)
	var c := OsUi.card(body, OsUi.SURFACE, 14)
	OsUi.label(c, "Profile name", "Muted")
	var name := LineEdit.new()
	name.name = "ProfileName"
	name.text = col().social["name"]
	name.max_length = 18
	c.add_child(name)
	OsUi.label(c, "Profile bio", "Muted")
	var bio := LineEdit.new()
	bio.text = col().social["bio"]
	bio.max_length = 90
	c.add_child(bio)
	OsUi.button(c, "Save profile", func():
		if name.text.strip_edges() != "":
			col().social["name"] = name.text.strip_edges()
		col().social["bio"] = bio.text.strip_edges()
		col().save()
		os.notify("Profile saved", false)
		os.refresh(), "Primary")
	var t := OsUi.card(body, OsUi.SURFACE, 14)
	OsUi.label(t, "Text size", "Muted")
	var sizes := OsUi.flow(t)
	for spec in [["Small", 1.0], ["Medium", 1.15], ["Large", 1.35]]:
		OsUi.chip(sizes, spec[0], is_equal_approx(os.pc.text_scale(), spec[1]), os.pc.set_text_scale.bind(spec[1])).name = "Text" + spec[0]
	var w := OsUi.card(body, OsUi.SURFACE, 14)
	OsUi.label(w, "Desktop picture", "Muted")
	OsUi.label(w, "Use any picture from this computer as the background of HobbyOS.", "", true)
	var wr := OsUi.flow(w)
	OsUi.button(wr, "Choose picture", os.choose_wallpaper, "Primary").name = "ChoosePicture"
	OsUi.button(wr, "Default background", os.clear_wallpaper).name = "DefaultPicture"
	var s := OsUi.card(body, OsUi.SURFACE, 14)
	OsUi.label(s, "Sound", "Muted")
	OsUi.label(s, "Volumes are in the pause menu at the workbench (Esc).", "", true)
