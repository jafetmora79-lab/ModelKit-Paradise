class_name PetData
extends RefCounted
## The workshop cat's little save, one per game mode, beside that mode's other files. Nothing in it touches the economy.

const FILE := "pet.json"
const MAX_NAME := 16
const DEFAULT_NAME := "Biscuit"


static func load_pet() -> Dictionary:
	var d := {"decided": false, "adopted": false, "enabled": true, "name": DEFAULT_NAME}
	if SafeSave.exists(Profile.path(FILE)):
		var saved := SafeSave.read(Profile.path(FILE))
		for k in d:
			if saved.has(k):
				d[k] = saved[k]
	return d


static func save_pet(d: Dictionary) -> void:
	SafeSave.write(Profile.path(FILE), d)


## ASCII only (the web font has nothing else), trimmed, never empty.
static func clean_name(text: String) -> String:
	var out := ""
	for i in text.length():
		var c := text.unicode_at(i)
		if c >= 32 and c < 127:
			out += char(c)
	out = out.strip_edges().left(MAX_NAME).strip_edges()
	return out if out != "" else DEFAULT_NAME
