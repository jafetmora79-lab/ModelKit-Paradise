class_name Nippers
extends Node3D
## Hobby side cutters with two jaws that turn about a shared pivot. The cutting point is at the node's origin, the tool
## extends toward -z, and the jaws close along x.

const PIVOT := Vector3(0, 0, -0.75)

var _halves: Array[Node3D] = []
var opening := 1.0:
	set(v):
		opening = v
		for i in _halves.size():
			_halves[i].rotation.y = (1.0 if i == 0 else -1.0) * 0.20 * v


func _init() -> void:
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.55, 0.57, 0.62)
	steel.metallic = 0.85
	steel.roughness = 0.32
	var grip := StandardMaterial3D.new()
	grip.albedo_color = Color(0.78, 0.12, 0.10)
	grip.roughness = 0.55
	for s in [-1.0, 1.0]:
		var half := Node3D.new()
		half.position = PIVOT
		add_child(half)
		_halves.append(half)
		# blade: flat on the cutting side, tapering to the tip
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var tip := Vector3(s * 0.02, 0.0, 0.78)
		var a := Vector3(s * 0.01, 0.09, 0.0)
		var b := Vector3(s * 0.30, 0.09, -0.05)
		var c := Vector3(s * 0.30, -0.09, -0.05)
		var d := Vector3(s * 0.01, -0.09, 0.0)
		var tris := [[a, b, tip], [b, c, tip], [c, d, tip], [d, a, tip], [a, d, c], [a, c, b]]
		for t in tris:
			var tri: Array = t if s > 0 else [t[0], t[2], t[1]]
			for v in tri:
				st.add_vertex(v)
		st.generate_normals()
		var blade := MeshInstance3D.new()
		blade.mesh = st.commit()
		blade.material_override = steel
		half.add_child(blade)
		# neck crosses the pivot, so each handle sits on the opposite side from its blade
		_bar(half, steel, Vector3(s * 0.15, 0, 0), Vector3(-s * 0.28, 0, -0.75), 0.11)
		_bar(half, grip, Vector3(-s * 0.28, 0, -0.75), Vector3(-s * 0.55, 0, -1.7), 0.17)
		_bar(half, grip, Vector3(-s * 0.55, 0, -1.7), Vector3(-s * 0.48, 0, -2.5), 0.17)
	var pin := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.13
	cm.bottom_radius = 0.13
	cm.height = 0.3
	pin.mesh = cm
	pin.material_override = steel
	pin.position = PIVOT
	add_child(pin)
	opening = 1.0


func _bar(parent: Node3D, mat: Material, a: Vector3, b: Vector3, r: float) -> void:
	var m := MeshInstance3D.new()
	var c := CapsuleMesh.new()
	c.radius = r
	c.height = a.distance_to(b) + r * 2.0
	m.mesh = c
	m.material_override = mat
	var up := (b - a).normalized()
	var x := up.cross(Vector3.UP).normalized()
	m.transform = Transform3D(Basis(x, up, x.cross(up).normalized()), (a + b) * 0.5)
	parent.add_child(m)
