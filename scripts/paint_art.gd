extends RefCounted
## Free paint of ONE finished model: any colour on every texel, laid over the kit's own texture (which is never changed).
## The paint is one RGBA picture per page in the kit's texture space, colour premultiplied by coverage (alpha 0 = bare). It
## lives in its own file next to the save, because it is far too big for the collection file. The model's record keeps:
##   rec["art"] = {file, rev, base: "factory" | "primer", finish: {part: "matte" | "gloss" | "metal"}, swatches: [hex]}

## Kits that can be painted freely, with the parts that need a page of their own: parts that share texture space with another
## part (the wolf's pods are one picture used twice) would otherwise be painted together.
const KITS := {"wolf": {"Pod_R": 1}}
const FINISHES := {"matte": [0.92, 0.0], "": [0.5, 0.0], "gloss": [0.16, 0.0], "metal": [0.28, 0.45]}      # roughness, metallic

static var _cache := {}                  # file|rev|size -> WeakRef of an Array holder


static func supports(kit: String) -> bool:
	return KITS.has(kit)


static func page_of(kit: String, part: String) -> int:
	return int((KITS.get(kit, {}) as Dictionary).get(part, 0))


static func pages(kit: String) -> int:
	var n := 0
	for p in KITS.get(kit, {}):
		n = maxi(n, int(KITS[kit][p]))
	return n + 1


## Texels along one side. The web build keeps a quarter of the memory.
static func size() -> int:
	return 1024 if OS.has_feature("web") else 2048


static func has_paint(rec: Dictionary) -> bool:
	return int((rec.get("art", {}) as Dictionary).get("rev", 0)) > 0


## Something the player made: painted, or left in bare primer.
static func is_custom(rec: Dictionary) -> bool:
	return has_paint(rec) or String((rec.get("art", {}) as Dictionary).get("base", "")) == "primer"


static func signature(rec: Dictionary) -> String:
	return JSON.stringify(rec["art"]) if rec.has("art") else ""


static func _path(file: String, rev: int) -> String:
	return Profile.path("%s_%d.paint" % [file, rev])


## Writes the pages as the next revision and updates the record (the caller saves the collection). The revision before it stays
## on disk, so a collection recovered from its backup still finds its paint.
static func store(rec: Dictionary, images: Array) -> bool:
	var art: Dictionary = rec.get("art", {})
	var file := String(art.get("file", ""))
	if file == "":
		file = "art_%s_%d" % [rec["uid"], int(Time.get_unix_time_from_system())]
	var rev := int(art.get("rev", 0)) + 1
	var out := []
	for im in images:
		var raw := (im as Image).get_data()
		out.append({"raw": raw.size(), "z": raw.compress(FileAccess.COMPRESSION_ZSTD)})
	var f := FileAccess.open(_path(file, rev), FileAccess.WRITE)
	if f == null:
		return false
	f.store_var({"v": 1, "size": (images[0] as Image).get_width(), "pages": out})
	f.flush()
	var err := f.get_error()
	f.close()
	if err != OK:
		return false
	art["file"] = file
	art["rev"] = rev
	rec["art"] = art
	DirAccess.remove_absolute(ProjectSettings.globalize_path(_path(file, rev - 2)))
	return true


## The pages of a record as pictures of `side` texels, or [] when it has no paint (or its file is gone or damaged).
static func images(rec: Dictionary, side: int) -> Array:
	if not has_paint(rec):
		return []
	var art: Dictionary = rec["art"]
	var d := {}
	for rev in [int(art["rev"]), int(art["rev"]) - 1]:
		var f := FileAccess.open(_path(String(art["file"]), rev), FileAccess.READ)
		if f == null:
			continue
		var v: Variant = f.get_var()
		if v is Dictionary and int(v.get("v", 0)) == 1:
			d = v
			break
	var out := []
	for p in d.get("pages", []):
		var s := int(d["size"])
		var raw: PackedByteArray = (p["z"] as PackedByteArray).decompress(int(p["raw"]), FileAccess.COMPRESSION_ZSTD)
		if raw.size() != s * s * 4:
			return []
		var im := Image.create_from_data(s, s, false, Image.FORMAT_RGBA8, raw)
		if s != side:
			im.resize(side, side, Image.INTERPOLATE_BILINEAR)
		out.append(im)
	return out


## Textures for showing the model, shared by every copy of it on screen.
static func textures(rec: Dictionary, small: bool) -> Array:
	if not has_paint(rec):
		return []
	var side := size() / (2 if small else 1)
	var key := "%s|%d|%d" % [rec["art"]["file"], int(rec["art"]["rev"]), side]
	var held: Array = _cache.get(key, [])
	var out := []
	for w in held:
		var t: Variant = (w as WeakRef).get_ref()
		if t != null:
			out.append(t)
	if not held.is_empty() and out.size() == held.size():
		return out
	out.clear()
	for im in images(rec, side):
		(im as Image).generate_mipmaps()
		out.append(ImageTexture.create_from_image(im))
	_cache[key] = out.map(func(t): return weakref(t))
	return out


## Puts the paint of a record on a model built by ModelView.
static func show(model: Node3D, rec: Dictionary, small := false) -> void:
	var kit := String(model.get_meta("kit"))
	if not rec.has("art") or not supports(kit):
		return
	apply(model, rec["art"], textures(rec, small))


static func apply(model: Node3D, art: Dictionary, tex: Array) -> void:
	var kit := String(model.get_meta("kit"))
	for mi in ModelView.parts(model):
		var part := String((mi as Node).name)
		var m := (mi as MeshInstance3D).material_override as ShaderMaterial
		var page := page_of(kit, part)
		m.set_shader_parameter("art_on", 1.0)
		m.set_shader_parameter("art_tex", tex[page] if page < tex.size() else null)
		m.set_shader_parameter("primer", 1.0 if String(art.get("base", "")) == "primer" else 0.0)
		var f: Array = FINISHES.get(String((art.get("finish", {}) as Dictionary).get(part, "")), FINISHES[""])
		m.set_shader_parameter("art_rough", f[0])
		m.set_shader_parameter("art_metal", f[1])


## A new game: the paint of the old one goes with it.
static func remove_all() -> void:
	var dir := Profile.path("")
	for f in DirAccess.get_files_at(dir):
		if f.begins_with("art_") and f.ends_with(".paint"):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(dir + f))
