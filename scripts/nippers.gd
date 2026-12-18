class_name Nippers
extends Node3D
## Hobby sprue nippers, after a real single-blade model-kit nipper (slim head with a flat-faced blade jaw and a flat anvil jaw,
## long crossed handles with dark soft grips, a V return spring, a pivot screw). Two halves turn about a shared pivot.
## The cutting point is at the node's origin, the tool extends toward -z, and the jaws close along x.
## Everything is generated here from lofted sections (no textures); graphite grips with a cyan band match the game's palette.

const PIVOT := Vector3(0, 0, -0.75)

var _halves: Array[Node3D] = []
var opening := 1.0:
	set(v):
		opening = v
		for i in _halves.size():
			_halves[i].rotation.y = (1.0 if i == 0 else -1.0) * 0.20 * v


static func _steel(polished: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.78, 0.80, 0.84) if polished else Color(0.60, 0.62, 0.66)
	m.metallic = 0.8
	m.roughness = 0.22 if polished else 0.38
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


static func _plain(c: Color, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


## A rounded-rectangle section (w across x, h across y), `n` points per corner.
static func _section(w: float, h: float, r: float, n := 3) -> Array:
	r = minf(r, minf(w, h) * 0.49)
	var pts := []
	var corners := [Vector2(w / 2 - r, h / 2 - r), Vector2(-w / 2 + r, h / 2 - r), Vector2(-w / 2 + r, -h / 2 + r), Vector2(w / 2 - r, -h / 2 + r)]
	for ci in 4:
		for k in n + 1:
			var a := (float(ci) + float(k) / float(n)) * PI / 2.0
			pts.append(corners[ci] + Vector2(cos(a), sin(a)) * r)
	return pts


## Sweep a rounded section along a path in the xz plane. `path` is [[Vector3 centre, w, h], ...]; the section's y stays vertical.
static func _sweep(path: Array, r: float, mat: Material, caps := true) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings := []
	for i in path.size():
		var c: Vector3 = path[i][0]
		var a: Vector3 = path[maxi(i - 1, 0)][0]
		var b: Vector3 = path[mini(i + 1, path.size() - 1)][0]
		var t := (b - a).normalized()
		var side := Vector3.UP.cross(t).normalized()
		var ring := []
		for p in _section(float(path[i][1]), float(path[i][2]), r):
			ring.append(c + side * p.x + Vector3.UP * p.y)
		rings.append(ring)
	var n: int = rings[0].size()
	for i in rings.size() - 1:
		for k in n:
			var k2 := (k + 1) % n
			var v00: Vector3 = rings[i][k]
			var v01: Vector3 = rings[i][k2]
			var v10: Vector3 = rings[i + 1][k]
			var v11: Vector3 = rings[i + 1][k2]
			for v in [v00, v10, v01, v01, v10, v11]:
				st.add_vertex(v)
	if caps:
		for end in [0, rings.size() - 1]:
			var ctr: Vector3 = path[end][0]
			for k in n:
				var p0: Vector3 = rings[end][k]
				var p1: Vector3 = rings[end][(k + 1) % n]
				for v in ([ctr, p1, p0] if end == 0 else [ctr, p0, p1]):
					st.add_vertex(v)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	return mi


static func _cyl(parent: Node3D, r_top: float, r_bot: float, h: float, pos: Vector3, mat: Material, seg := 16) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = r_top
	c.bottom_radius = r_bot
	c.height = h
	c.radial_segments = seg
	c.rings = 1
	m.mesh = c
	m.material_override = mat
	m.position = pos
	parent.add_child(m)
	return m


func _init() -> void:
	var steel := _steel(false)
	var blade_steel := _steel(true)
	var grip := _plain(Color(0.10, 0.11, 0.13), 0.85)
	var band := _plain(Color(0.20, 0.82, 0.98), 0.45)
	var spring := _steel(true)
	for idx in 2:
		var s := 1.0 if idx == 0 else -1.0
		var half := Node3D.new()
		half.position = PIVOT
		add_child(half)
		_halves.append(half)
		# the jaw: the inner face lies on the centre line; the head tapers from the pivot boss to a slim tip.
		# half 0 carries the flat-ground blade (bevel on its outer face), half 1 the flat anvil
		var jaw := [
			[Vector3(s * 0.12, 0, -0.18), 0.24, 0.18],
			[Vector3(s * 0.09, 0, 0.20), 0.17, 0.15],
			[Vector3(s * 0.065, 0, 0.50), 0.12, 0.10],
			[Vector3(s * 0.05, 0, 0.745), 0.09, 0.06],
		]
		half.add_child(_sweep(jaw, 0.03, blade_steel if idx == 0 else steel))
		# the cutting edge: a thin brighter strip on the blade jaw's inner face
		if idx == 0:
			var edge := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(0.012, 0.075, 0.32)
			edge.mesh = bm
			edge.material_override = _plain(Color(0.95, 0.96, 1.0), 0.15)
			edge.position = Vector3(0.012, 0.0, 0.58)
			half.add_child(edge)
		# the neck crosses the pivot: each handle lies on the opposite side from its jaw
		var neck := [
			[Vector3(s * 0.04, 0, -0.18), 0.22, 0.16],
			[Vector3(-s * 0.06, 0, -0.42), 0.15, 0.15],
			[Vector3(-s * 0.14, 0, -0.80), 0.11, 0.14],
		]
		half.add_child(_sweep(neck, 0.03, steel, false))
		# the soft grip: a long sleeve that curves outward then in, flat across its height, with a cyan band and a flared end
		var handle := [
			[Vector3(-s * 0.14, 0, -0.80), 0.15, 0.20],
			[Vector3(-s * 0.19, 0, -1.10), 0.17, 0.26],
			[Vector3(-s * 0.26, 0, -1.55), 0.19, 0.28],
			[Vector3(-s * 0.31, 0, -1.95), 0.19, 0.27],
			[Vector3(-s * 0.32, 0, -2.30), 0.19, 0.25],
			[Vector3(-s * 0.30, 0, -2.52), 0.17, 0.22],
		]
		half.add_child(_sweep(handle, 0.07, grip))
		var ring := [
			[Vector3(-s * 0.19, 0, -1.10), 0.175, 0.27],
			[Vector3(-s * 0.21, 0, -1.20), 0.18, 0.275],
		]
		half.add_child(_sweep(ring, 0.07, band))
		for z in [-2.05, -2.17, -2.29]:                                  # grip ribs
			var rib := _sweep([[Vector3(-s * 0.31, 0, z), 0.20, 0.285], [Vector3(-s * 0.31, 0, z - 0.035), 0.20, 0.285]], 0.07, grip)
			half.add_child(rib)
	# pivot screw: domed head with a slot on top, a nut below
	var pin := Node3D.new()
	pin.position = PIVOT
	add_child(pin)
	var steel2 := _steel(true)
	_cyl(pin, 0.12, 0.13, 0.05, Vector3(0, 0.125, 0), steel2, 18)
	_cyl(pin, 0.09, 0.12, 0.03, Vector3(0, 0.15, 0), steel2, 18)
	var slot := MeshInstance3D.new()
	var sm := BoxMesh.new()
	sm.size = Vector3(0.20, 0.012, 0.025)
	slot.mesh = sm
	slot.material_override = _plain(Color(0.2, 0.2, 0.22), 0.6)
	slot.position = Vector3(0, 0.168, 0)
	pin.add_child(slot)
	_cyl(pin, 0.115, 0.115, 0.06, Vector3(0, -0.125, 0), steel2, 6)
	_cyl(pin, 0.05, 0.05, 0.25, Vector3(0, 0, 0), steel2, 10)
	# the stopper pin that keeps the jaws from over-opening
	_cyl(self, 0.03, 0.03, 0.16, PIVOT + Vector3(0, 0, -1.35), steel2, 8)
	opening = 1.0
