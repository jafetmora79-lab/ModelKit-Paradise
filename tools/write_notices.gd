extends SceneTree
## Writes the licence notices that have to travel with a build (engine, engine third parties, fonts, sounds).
##   godot --headless --path . -s tools/write_notices.gd -- build/windows-standalone/THIRD_PARTY_NOTICES.txt


func _initialize() -> void:
	var out := PackedStringArray()
	out.append("ModelKit Paradise - third party notices\n")
	out.append("== Godot Engine ==\n" + Engine.get_license_text())
	out.append("== Components used by Godot Engine ==")
	for part in Engine.get_copyright_info():
		var lines := PackedStringArray(["\n" + String(part["name"])])
		for p in part["parts"]:
			for c in p["copyright"]:
				lines.append("  (c) " + String(c))
			lines.append("  licence: " + String(p["license"]))
		out.append("\n".join(lines))
	out.append("\n== Licence texts ==")
	var texts := Engine.get_license_info()
	for name_ in texts:
		out.append("\n--- %s ---\n%s" % [name_, texts[name_]])
	for font in ["Rajdhani", "Inter", "IBMPlexMono"]:
		out.append("\n== %s font (SIL Open Font License 1.1) ==\n%s" % [font, FileAccess.get_file_as_string("res://assets/ui/fonts/OFL-%s.txt" % font)])
	out.append("\n== Handling sounds ==\nKenney (kenney.nl) 'RPG Audio', 'Impact Sounds', 'Interface Sounds', CC0 1.0.")
	out.append("\n== Workshop cat sounds ==\n\"Cat Meow 2\" by Cat Stevens, SoundBible (https://soundbible.com/1954-Cat-Meow-2.html), CC BY 3.0 (https://creativecommons.org/licenses/by/3.0/), edited.\n\"Whiskers' purr edit\" by Adam Cuerden, edited by X! (Wikimedia Commons), public domain, edited.")
	var f := FileAccess.open(OS.get_cmdline_user_args()[0], FileAccess.WRITE)
	f.store_string("\n".join(out))
	f.close()
	quit()
