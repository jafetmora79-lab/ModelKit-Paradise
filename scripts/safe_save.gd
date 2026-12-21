class_name SafeSave
extends RefCounted
## Every piece of progress is written here. A new save goes to <file>.tmp first and is read back, the previous good save
## becomes <file>.bak, and only then does the new one take its place. A file that cannot be read is set aside as
## <file>.corrupt-<time>, never overwritten, and the newest good copy is used.

## Things the player should be told (a recovery happened, a save failed). Read and cleared by the room.
static var notes: Array = []


static func write(path: String, data: Dictionary) -> bool:
	var text := JSON.stringify(data)
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return _failed(path)
	f.store_string(text)
	f.flush()
	var err := f.get_error()
	f.close()
	if err != OK or FileAccess.get_file_as_string(tmp) != text:
		return _failed(path)
	var abs_ := ProjectSettings.globalize_path(path)
	if FileAccess.file_exists(path):
		if _whole(FileAccess.get_file_as_string(path)):
			DirAccess.remove_absolute(abs_ + ".bak")
			DirAccess.rename_absolute(abs_, abs_ + ".bak")
		else:
			_set_aside(path)                     # damaged since it was read: keep it, and keep the older backup
	if DirAccess.rename_absolute(abs_ + ".tmp", abs_) != OK:
		return _failed(path)
	return true


## The saved dictionary, or {} when there is none. `keys` are fields a genuine file of this kind must have.
static func read(path: String, keys: Array = []) -> Dictionary:
	var d := _parse(path, keys)
	if not d.is_empty():
		return d
	var damaged := FileAccess.file_exists(path)
	if damaged:
		_set_aside(path)
	for alt in [path + ".tmp", path + ".bak"]:       # .tmp is newer: it was complete if it parses
		d = _parse(alt, keys)
		if d.is_empty():
			continue
		DirAccess.copy_absolute(ProjectSettings.globalize_path(alt), ProjectSettings.globalize_path(path))
		notes.append("%s was recovered from its backup" % _name(path))
		return d
	if damaged:
		notes.append("%s could not be read. The damaged file has been kept" % _name(path))
	return {}


static func exists(path: String) -> bool:
	return FileAccess.file_exists(path) or FileAccess.file_exists(path + ".bak") or FileAccess.file_exists(path + ".tmp")


## A deliberate delete (new game, start over, a second copy): backups go too, or the old game would come back.
static func remove(path: String) -> void:
	var abs_ := ProjectSettings.globalize_path(path)
	for suffix in ["", ".tmp", ".bak"]:
		DirAccess.remove_absolute(abs_ + suffix)


static func _parse(path: String, keys: Array) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var text := FileAccess.get_file_as_string(path)
	if not _whole(text):
		return {}
	var json := JSON.new()                           # parse() reports a bad file without printing an engine error
	if json.parse(text) != OK or not (json.data is Dictionary):
		return {}
	var d: Dictionary = json.data
	for k in keys:
		if not d.has(k):
			return {}
	return d


static func _whole(text: String) -> bool:
	var t := text.strip_edges()
	return t.begins_with("{") and t.ends_with("}")


static func _set_aside(path: String) -> void:
	var abs_ := ProjectSettings.globalize_path(path)
	DirAccess.rename_absolute(abs_, "%s.corrupt-%d" % [abs_, int(Time.get_unix_time_from_system())])


static func _name(path: String) -> String:
	var file := path.get_file()
	if file.begins_with("build_"):
		return "The unfinished %s build" % file.trim_prefix("build_").trim_suffix(".json").capitalize()
	return {"save.json": "Your progress file", "collection.json": "Your model collection", "room.json": "The room settings"}.get(file, file)


static func _failed(path: String) -> bool:
	var text := "%s could not be saved. Check free disk space" % _name(path)
	if not notes.has(text):
		notes.append(text)
	push_warning(text)
	return false
