class_name BoxArt
extends RefCounted
## The kit box as it stands in storage: the same two-piece box, size and printed art as the one unpacked on the bench.

## BoxScene's inner box per kit, bench units (x long side, y height, z short side). stations_test checks these.
const SIZES := {
	"wolf": Vector3(17.6, 6.39, 12.1), "rhino": Vector3(28.8, 7.02, 19.8), "lion": Vector3(27.2, 7.2, 18.7),
	"scorpion": Vector3(33.6, 5.0, 23.1), "cheetah": Vector3(22.4, 6.07, 15.4), "hyena": Vector3(25.6, 6.68, 17.6),
	"panther": Vector3(24.0, 5.14, 16.5), "bull": Vector3(25.6, 6.51, 17.6), "lobster": Vector3(19.2, 6.56, 13.2),
	"ironjaw": Vector3(28.8, 5.42, 19.8), "rex": Vector3(30.4, 5.0, 20.9), "ironcrest": Vector3(30.4, 7.05, 20.9),
	"riftspine": Vector3(24.0, 5.75, 16.5), "shatterback": Vector3(25.6, 7.28, 17.6), "hellhorn": Vector3(27.2, 6.65, 18.7),
}

static var _art := {}


static func inner(id: String) -> Vector3:
	return SIZES.get(id, Vector3(24.0, 6.0, 16.5))


## Outside of the closed box (cover on), bench units.
static func outer(id: String) -> Vector3:
	var s := inner(id)
	var grow := 2.0 * (BoxScene.CLEAR + BoxScene.WALL)
	return Vector3(s.x + grow, s.y + BoxScene.WALL, s.z + grow)


static func art(host: Node, id: String) -> Dictionary:
	if not _art.has(id) or not is_instance_valid(_art[id][0]):
		var holder := Node.new()
		holder.name = "BoxArt_" + id
		host.get_tree().root.add_child(holder)
		var n := 27 if id == "wolf" else (KitDefs.pipeline_data(id)["numbers"] as Dictionary).size()
		_art[id] = [holder, RetailPackage.make_art(holder, [], KitPlan.meta(KitDefs.get_def(id), n), id, outer(id))]
	return _art[id][1]


## Closed box, bottom centre on the origin, bench units, long side along x, front panel facing -z.
static func build(host: Node, id: String) -> Node3D:
	var root := Node3D.new()
	root.name = "Box_" + id
	var o := outer(id)
	var t := BoxScene.WALL
	var card := StandardMaterial3D.new()
	card.albedo_color = Color(0.91, 0.90, 0.86)
	card.roughness = 0.8
	var low := 0.05
	var h := o.y - t - low
	for slab in [[Vector3(0, o.y - t / 2.0, 0), Vector3(o.x, t, o.z)], [Vector3(0, low + h / 2.0, -o.z / 2.0 + t / 2.0), Vector3(o.x, h, t)],
			[Vector3(0, low + h / 2.0, o.z / 2.0 - t / 2.0), Vector3(o.x, h, t)], [Vector3(-o.x / 2.0 + t / 2.0, low + h / 2.0, 0), Vector3(t, h, o.z - 2 * t)],
			[Vector3(o.x / 2.0 - t / 2.0, low + h / 2.0, 0), Vector3(t, h, o.z - 2 * t)], [Vector3(0, t / 2.0, 0), Vector3(o.x - 2.0 * (t + BoxScene.CLEAR), t, o.z - 2.0 * (t + BoxScene.CLEAR))]]:
		var mi := MeshInstance3D.new()
		var b := BoxMesh.new()
		b.size = slab[1]
		mi.mesh = b
		mi.position = slab[0]
		mi.material_override = card
		root.add_child(mi)
	var pictures := art(host, id)
	var x := o.x / 2.0
	var z := o.z / 2.0
	var y := o.y
	var e := 0.012
	var faces := {"cover": [[Vector3(x, y + e, z), Vector3(-x, y + e, z), Vector3(-x, y + e, -z), Vector3(x, y + e, -z), Vector3.UP]],
		"side": [[Vector3(x, y, -z - e), Vector3(-x, y, -z - e), Vector3(-x, low, -z - e), Vector3(x, low, -z - e), Vector3.FORWARD],
			[Vector3(-x, y, z + e), Vector3(x, y, z + e), Vector3(x, low, z + e), Vector3(-x, low, z + e), Vector3.BACK]],
		"end": [[Vector3(x + e, y, z), Vector3(x + e, y, -z), Vector3(x + e, low, -z), Vector3(x + e, low, z), Vector3.RIGHT],
			[Vector3(-x - e, y, -z), Vector3(-x - e, y, z), Vector3(-x - e, low, z), Vector3(-x - e, low, -z), Vector3.LEFT]]}
	for key in faces:
		var m := StandardMaterial3D.new()
		m.albedo_texture = pictures[key]
		m.albedo_color = Color(0.92, 0.92, 0.92)
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		m.roughness = 0.5
		m.emission_enabled = true
		m.emission_texture = pictures[key]
		m.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
		m.emission = Color.WHITE
		m.emission_energy_multiplier = 0.12
		for f in faces[key]:
			root.add_child(_quad(f.slice(0, 4), f[4], m))
	return root


## Corners as seen from outside: top left, top right, bottom right, bottom left.
static func _quad(c: Array, out: Vector3, m: Material) -> MeshInstance3D:
	var uv := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for tri in [[0, 1, 2], [0, 2, 3]]:
		var order: Array = tri
		if ((c[tri[1]] - c[tri[0]]) as Vector3).cross(c[tri[2]] - c[tri[0]]).dot(out) > 0.0:
			order = [tri[0], tri[2], tri[1]]
		for i in order:
			st.set_normal(out)
			st.set_uv(uv[i])
			st.add_vertex(c[i])
	st.generate_tangents()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = m
	return mi
