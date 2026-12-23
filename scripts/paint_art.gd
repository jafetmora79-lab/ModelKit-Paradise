extends RefCounted
## Free paint of ONE finished model: any colour on every texel, laid over the kit's own texture (which is never changed).
## The paint is one RGBA picture per page in the kit's texture space, colour premultiplied by coverage (alpha 0 = bare). It
## lives in its own file next to the save, because it is far too big for the collection file. The model's record keeps:
##   rec["art"] = {file, rev, base: "factory" | "primer", finish: {part: "matte" | "gloss" | "metal"}, swatches: [hex]}

## Parts that share texture space with another part of their kit (the wolf's pods are one picture used twice) would be painted
## together: they get a page of their own. Every other kit was measured and needs one page only (see HANDOFF.md).
const PAGES := {
	"wolf": {"Pod_R": 1},
	"lobster": {"Chassis_Block_17": 1, "Chassis_Block_21": 1, "Leg_1_R_Block_01": 1, "Leg_1_R_Block_02": 1},
	"ronin": {"Arm_R_Elbow": 1, "Arm_R_Forearm": 1, "Arm_R_Guard": 1, "Arm_R_Hand": 1, "Arm_R_Upper": 1, "Skirt_Front_R": 1,
		"Skirt_Rear_R": 1, "Skirt_Side_R": 1, "Sode_R_Low": 1},
	"seraph": {"Abdomen": 1, "Arm_L_Elbow": 1, "Arm_L_Upper": 1, "Chest_Front": 1, "Face": 2, "Head_Crest": 1, "Leg_L_Calf": 1,
		"Leg_L_Knee": 1, "Leg_L_Shin": 1, "Leg_L_Thigh": 1, "Leg_R_Foot": 1, "Leg_R_Thigh": 1, "Shoulder_L_Gold": 2, "Shoulder_L_Pad": 1,
		"Skirt_Rear_L": 2, "Waist": 3, "Wing_L_F6": 2, "Wing_L_Root": 1, "Wing_R_F1": 1, "Wing_R_F3": 1, "Wing_R_F4": 1, "Wing_R_F5": 1,
		"Wing_R_F6": 2, "Wing_R_F7": 2, "Wing_R_Root": 2},
}
## Plain surfaces (inner rods, sword blades, cut faces) have no picture of their own: every one of them takes its colour from one
## single point of the texture, in 2048ths. A brush cannot draw there, so each plain area of a part takes one colour as a whole.
const PLAIN := {
	"wolf": [[322.5, 1925.5]], "ironjaw": [[1096, 8], [2040, 8]], "rex": [[360, 8]], "ironcrest": [[280, 712]], "riftspine": [[264, 1976]],
	"shatterback": [[2040, 568]], "hellhorn": [[2040, 600]], "azure_emperor": [[2040, 8]], "seraph": [[1096, 1608]],
	"ronin": [[1416, 1544], [344, 1416], [2040, 360], [8, 8], [1688, 1480], [1384, 1000], [1304, 856], [1320, 1960]],
	"chibi_phantom": [[1464, 8]], "chibi_eclipse": [[2040, 584]], "reaper": [[1192, 552]],
}
const PLAIN_MAX := 9                     # the ninth is the texture's corner, used by every kit for parts without a picture
const FINISHES := {"matte": [0.92, 0.0], "": [0.5, 0.0], "gloss": [0.16, 0.0], "metal": [0.28, 0.45]}      # roughness, metallic

static var _cache := {}                  # file|rev|size -> WeakRef of an Array holder


static func supports(kit: String) -> bool:
	return KitDefs.IDS.has(kit)


static func page_of(kit: String, part: String) -> int:
	return int((PAGES.get(kit, {}) as Dictionary).get(part, 0))


static func plain_points(kit: String) -> Array:
	return (PLAIN.get(kit, []) as Array).map(func(p): return Vector2(p[0], p[1]) / 2048.0) + [Vector2(0, 1)]


static func pages(kit: String) -> int:
	var n := 0
	for p in PAGES.get(kit, {}):
		n = maxi(n, int(PAGES[kit][p]))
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


## Which paint each part wears, for orders and sponsors: part -> shop paint id. Free paint counts as the shop colour it is close to
## (rec["art"]["tones"], worked out when it is saved; "" = covered in something else); bare parts keep their shop paint.
static func part_colours(rec: Dictionary) -> Dictionary:
	var out: Dictionary = (rec.get("colors", {}) as Dictionary).duplicate()
	var art: Dictionary = rec.get("art", {})
	if String(art.get("base", "")) == "primer":
		out.clear()
	var tones: Dictionary = art.get("tones", {})
	for part in tones:
		if String(tones[part]) == "":
			out.erase(part)
		else:
			out[part] = tones[part]
	return out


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
	var points := PackedVector2Array(plain_points(kit))
	points.resize(PLAIN_MAX)
	for i in range(plain_points(kit).size(), PLAIN_MAX):
		points[i] = Vector2(-1, -1)
	for mi in ModelView.parts(model):
		var part := String((mi as Node).name)
		var m := (mi as MeshInstance3D).material_override as ShaderMaterial
		var page := page_of(kit, part)
		m.set_shader_parameter("art_on", 1.0)
		m.set_shader_parameter("plain_uv", points)
		m.set_shader_parameter("plain_ink", plain_inks((art.get("plain", {}) as Dictionary).get(part, {})))
		m.set_shader_parameter("art_tex", tex[page] if page < tex.size() else null)
		m.set_shader_parameter("primer", 1.0 if String(art.get("base", "")) == "primer" else 0.0)
		var f: Array = FINISHES.get(String((art.get("finish", {}) as Dictionary).get(part, "")), FINISHES[""])
		m.set_shader_parameter("art_rough", f[0])
		m.set_shader_parameter("art_metal", f[1])


## {point number: colour} of one part -> what the shader wants (alpha 0 = bare).
static func plain_inks(d: Dictionary) -> PackedVector4Array:
	var out := PackedVector4Array()
	out.resize(PLAIN_MAX)
	for k in d:
		var c := Color(String(d[k]))
		if int(k) < PLAIN_MAX:
			out[int(k)] = Vector4(c.r, c.g, c.b, 1.0)
	return out


## A new game: the paint of the old one goes with it.
static func remove_all() -> void:
	var dir := Profile.path("")
	for f in DirAccess.get_files_at(dir):
		if f.begins_with("art_") and f.ends_with(".paint"):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(dir + f))
