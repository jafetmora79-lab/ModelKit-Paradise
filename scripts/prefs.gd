class_name Prefs
extends RefCounted
## Device preferences that are not part of either game's save (shared by Career and Sandbox).

const PATH := "user://options.cfg"


static func get_value(key: String, fallback: Variant) -> Variant:
	var c := ConfigFile.new()
	if c.load(PATH) != OK:
		return fallback
	return c.get_value("options", key, fallback)


static func set_value(key: String, value: Variant) -> void:
	var c := ConfigFile.new()
	c.load(PATH)
	c.set_value("options", key, value)
	c.save(PATH)
