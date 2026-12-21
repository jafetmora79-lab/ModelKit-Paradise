class_name Profile
extends RefCounted
## Which game is being played. Career keeps its files where they have always been (no migration, nothing to lose);
## Sandbox has its own folder, so nothing done there can reach a Career save.

const CAREER := "career"
const SANDBOX := "sandbox"

static var mode := CAREER


static func sandbox() -> bool:
	return mode == SANDBOX


static func path(file: String, which := "") -> String:
	var m := mode if which == "" else which
	if m != SANDBOX:
		return "user://" + file
	if not DirAccess.dir_exists_absolute("user://sandbox"):
		DirAccess.make_dir_recursive_absolute("user://sandbox")
	return "user://sandbox/" + file


static func build(kit: String) -> String:
	return path("build_%s.json" % kit)


static func has_save(which: String) -> bool:
	return FileAccess.file_exists(path("save.json", which))


static func label() -> String:
	return "Sandbox" if sandbox() else "Career"
