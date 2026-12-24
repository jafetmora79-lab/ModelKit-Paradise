class_name PaintData
extends RefCounted
## Generated painting data of one kit (assets/paint/<kit>/): the factory palette map, per-module visibility and the camera
## angles used by "find". It is kept apart from the manufacturing sources and is versioned by a revision of the kit's
## geometry (part names, module membership, vertex counts, UVs, texture size). Data whose revision or mask version does not
## match the loaded kit is refused (the kit then keeps its classic paint flow) and must be regenerated with tools/paint.
##
## Nothing here knows how many modules a kit has, how many colours a module uses or what its parts are called.

const MASK_VERSION := 1
const SIZE := 512
const N := SIZE * SIZE
const COLORS := 6
const ANGLES := 12

var kit_id := ""
var info: Dictionary = {}
var labels := PackedByteArray()
var names: Array = []
var colors: Array = []
var modules: Array = []                 # [{name, parts}] in the order the visibility maps were baked
var error := ""
var _vis := {}                          # module index -> PackedByteArray (1 = an eligible exterior texel)
var _angles := {}                       # module index -> Array of PackedInt32Array (12 viewpoints)
var _total := {}                        # module index -> PackedInt32Array(6)


static func dir_of(id: String) -> String:
	return "res://assets/paint/%s/" % id


static func has_data(id: String) -> bool:
	return FileAccess.file_exists(dir_of(id) + "paint.json")


## Loads and checks the data of a kit. `meshes`: part name -> Mesh as the game displays it. Null when the kit has none or it is
## stale; `why` then says so (the result of `last_error`).
static var last_error := ""


static func load_for(id: String, kit_modules: Array, meshes: Dictionary, tex: Texture2D) -> PaintData:
	last_error = ""
	if not has_data(id):
		last_error = "no painting data for this kit"
		return null
	var d := PaintData.new()
	d.kit_id = id
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(dir_of(id) + "paint.json"))
	if not (parsed is Dictionary):
		last_error = "paint.json unreadable"
		return null
	d.info = parsed
	if int(d.info.get("mask_version", 0)) != MASK_VERSION:
		last_error = "mask version %s is not %d" % [str(d.info.get("mask_version", "?")), MASK_VERSION]
		return null
	d.modules = d.info.get("modules", [])
	d.names = d.info.get("names", [])
	d.colors = d.info.get("colors", [])
	if d.names.size() != COLORS or d.colors.size() != COLORS:
		last_error = "palette is not %d colours" % COLORS
		return null
	# the kit's modules must be exactly the baked ones
	var want := {}
	for m in kit_modules:
		want[String(m["name"])] = (m["parts"] as Array).duplicate()
		(want[String(m["name"])] as Array).sort()
	if want.size() != d.modules.size():
		last_error = "module count differs"
		return null
	for m in d.modules:
		var p: Array = (m["parts"] as Array).duplicate()
		p.sort()
		if not want.has(String(m["name"])) or want[String(m["name"])] != p:
			last_error = "module %s differs from the baked data" % String(m["name"])
			return null
	if signature(id, kit_modules, meshes, tex) != String(d.info.get("revision", "")):
		last_error = "kit geometry revision differs from the baked data"
		return null
	d.labels = FileAccess.get_file_as_bytes(dir_of(id) + "factory.bin")
	if d.labels.size() != N:
		last_error = "factory map missing"
		return null
	for i in d.modules.size():
		if not FileAccess.file_exists(dir_of(id) + "v%d.bin" % i):
			last_error = "visibility map %d missing" % i
			return null
	return d


## The module list, meshes and texture size of a kit straight from its data and blockout GLB (for tools and tests).
static func inputs_for(id: String) -> Dictionary:
	if id == "wolf":                                     # the starter kit has no pipeline data: its own module function
		return _inputs_by_module_fn(id, KitDefs.get_def(id))
	var kd := KitDefs.pipeline_data(id)
	var mods := {}
	for p in kd["modules"]:
		var mn: String = kd["modules"][p]
		mn = "Body" if mn == "Chassis" else mn          # the kit's own module name (KitDefs._pipeline_module)
		if not mods.has(mn):
			mods[mn] = []
		(mods[mn] as Array).append(String(p))
	var kit_modules: Array = []
	for mn0 in kd.get("assembly_order", mods.keys()):
		var mn: String = "Body" if mn0 == "Chassis" else mn0
		kit_modules.append({"name": mn, "parts": mods[mn]})
	var scene := (load("res://assets/kits/%s/%s_blockout.glb" % [id, id]) as PackedScene).instantiate() as Node3D
	var meshes := {}
	for n in scene.find_children("*", "MeshInstance3D", true, false):
		meshes[String(n.name)] = (n as MeshInstance3D).mesh
	var tex := load("res://assets/kits/%s/%s_albedo.png" % [id, id]) as Texture2D
	return {"modules": kit_modules, "meshes": meshes, "tex": tex, "scene": scene}


## Fingerprint of the albedo's pixels (a 64 x 64 grid of exact samples): a repaint or re-bake of the texture changes it.
static func texture_hash(tex: Texture2D) -> String:
	var im := tex.get_image()
	if im == null:
		return "none"
	if im.is_compressed():
		im.decompress()
	im.convert(Image.FORMAT_RGB8)
	var g := PackedByteArray()
	for y in 64:
		for x in 64:
			var c := im.get_pixel(x * im.get_width() / 64, y * im.get_height() / 64)
			g.append(int(c.r * 255.0) >> 2)
			g.append(int(c.g * 255.0) >> 2)
			g.append(int(c.b * 255.0) >> 2)
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA1)
	ctx.update(g)
	return ctx.finish().hex_encode().substr(0, 12)


## Kits that name their modules with a function instead of pipeline data (the Wolf): parts are grouped by it, Body first.
static func _inputs_by_module_fn(id: String, gdef: Dictionary) -> Dictionary:
	var scene := (load(String(gdef["assembled"])) as PackedScene).instantiate() as Node3D
	var meshes := {}
	var mods := {}
	var order: Array = ["Body"]
	for n in scene.find_children("*", "MeshInstance3D", true, false):
		var k := String(n.name)
		meshes[k] = (n as MeshInstance3D).mesh
		var mn := String((gdef["module_fn"] as Callable).call(k))
		if not mods.has(mn):
			mods[mn] = []
			if not order.has(mn):
				order.append(mn)
		(mods[mn] as Array).append(k)
	var kit_modules: Array = []
	for mn in order:
		if mods.has(mn):
			kit_modules.append({"name": mn, "parts": mods[mn]})
	var tex := load(String(gdef["albedo"])) as Texture2D
	return {"modules": kit_modules, "meshes": meshes, "tex": tex, "scene": scene}


## A short fingerprint of everything the masks depend on (parts, UVs, module split, texture).
static func signature(id: String, kit_modules: Array, meshes: Dictionary, tex: Texture2D) -> String:
	var s := "%s|%d|%dx%d|%s|" % [id, MASK_VERSION, tex.get_width(), tex.get_height(), texture_hash(tex)]
	var by_name := {}
	for m in kit_modules:
		for p in m["parts"]:
			by_name[String(p)] = String(m["name"])
	var keys: Array = meshes.keys()
	keys.sort()
	for k in keys:
		var mesh := meshes[k] as Mesh
		var verts := 0
		var uvsum := 0.0
		for si in mesh.get_surface_count():
			var arr := mesh.surface_get_arrays(si)
			verts += (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
			var uv = arr[Mesh.ARRAY_TEX_UV]
			if uv is PackedVector2Array:
				for v in (uv as PackedVector2Array):
					uvsum += v.x * 7.0 + v.y * 13.0
		s += "%s:%s:%d:%.3f;" % [k, by_name.get(k, "?"), verts, uvsum]
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA1)
	ctx.update(s.to_utf8_buffer())
	return ctx.finish().hex_encode().substr(0, 16)


func module_index(name: String) -> int:
	for i in modules.size():
		if String(modules[i]["name"]) == name:
			return i
	return -1


## 1 for every texel of module `i` that counts towards its coverage (exterior, reachable).
func visibility(i: int) -> PackedByteArray:
	if not _vis.has(i):
		_vis[i] = _drop_specks(FileAccess.get_file_as_bytes(dir_of(kit_id) + "v%d.bin" % i))
	return _vis[i]


## Tiny disconnected specks of one colour (fewer than SPECK texels, 8-connected) are not required: a few stray texels left
## by the visibility bake can never be the reason a colour will not finish. They are still filled in with their colour.
const SPECK := 24
const SPECK_REACH := 4

func _drop_specks(v: PackedByteArray) -> PackedByteArray:
	if v.size() != N:
		return v
	var seen := PackedByteArray()
	seen.resize(N)
	for s in N:
		if v[s] == 0 or seen[s] != 0:
			continue
		var lab := labels[s]
		var comp := PackedInt32Array([s])
		seen[s] = 1
		var h := 0
		while h < comp.size():
			var k := comp[h]
			h += 1
			var kx := k % SIZE
			var ky := k / SIZE
			# the bake is a sample (one texel per screen pixel, 12 views): connect samples up to SPECK_REACH texels apart, otherwise
			# every real surface falls apart into "specks"
			for dy in range(-SPECK_REACH, SPECK_REACH + 1):
				for dx in range(-SPECK_REACH, SPECK_REACH + 1):
					var nx := kx + dx
					var ny := ky + dy
					if nx < 0 or ny < 0 or nx >= SIZE or ny >= SIZE:
						continue
					var k2 := ny * SIZE + nx
					if seen[k2] == 0 and v[k2] != 0 and labels[k2] == lab:
						seen[k2] = 1
						comp.append(k2)
		if comp.size() < SPECK:
			for k in comp:
				v[k] = 0
	return v


## Eligible texels per colour of module `i`. Colours with too little area are zeroed (they are filled automatically).
func totals(i: int) -> PackedInt32Array:
	if not _total.has(i):
		var ref := visibility(i)
		var t := PackedInt32Array()
		t.resize(COLORS)
		var seen := 0
		for k in N:
			if ref[k] != 0:
				t[labels[k]] += 1
				seen += 1
		for j in COLORS:
			if t[j] < maxi(70, int(seen * 0.018)):
				t[j] = 0
		_total[i] = t
	return _total[i]


## The 12 candidate viewpoints of module `i`: arrays of texel indices (sampled) per angle.
func angle_texels(i: int) -> Array:
	if not _angles.has(i):
		var out: Array = []
		var f := FileAccess.open(dir_of(kit_id) + "a%d.bin" % i, FileAccess.READ)
		var cur := PackedInt32Array()
		var listed := PackedByteArray()
		listed.resize(N)
		if f != null:
			while f.get_position() + 4 <= f.get_length() and out.size() < ANGLES:
				var k := int(f.get_32())
				if k >= N:
					out.append(cur)
					cur = PackedInt32Array()
				elif listed[k] == 0:           # the baked lists also hold everything from the views before them: each texel
					listed[k] = 1              # counts for the first view that shows it, or "find" would always pick the last one
					cur.append(k)
		while out.size() < ANGLES:
			out.append(PackedInt32Array())
		_angles[i] = out
	return _angles[i]


## yaw, tilt of viewpoint `j` (the same 12 poses the data was baked with)
static func angle_pose(j: int) -> Vector2:
	return Vector2(float(j % 6) * PI / 3.0 + 0.15, 0.22 if j < 6 else -1.0)
