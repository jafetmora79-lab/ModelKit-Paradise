class_name SolidInside
extends RefCounted
## Cut parts from a Meshy skin are hollow. Two cheap fixes, applied per kit (see Kit.SOLID_INSIDE):
## 1. back faces (the inside of the skin) draw as flat plastic instead of the outside texture;
## 2. every open cut gets a flat cap (vertex alpha 0 = plastic colour), so a cut looks like a moulded solid face.

const SHADER := """
shader_type spatial;
render_mode cull_disabled;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 plastic : source_color = vec3(0.62, 0.60, 0.56);
void fragment() {
	if (FRONT_FACING && COLOR.a > 0.5) {
		ALBEDO = texture(albedo_tex, UV).rgb;
	} else {
		ALBEDO = plastic;
	}
	ROUGHNESS = 0.85;
}
"""

static var _shader: Shader

static func make_material(tex: Texture2D, plastic: Color = Color(0.62, 0.60, 0.56)) -> ShaderMaterial:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = SHADER
	var m := ShaderMaterial.new()
	m.shader = _shader
	m.set_shader_parameter("albedo_tex", tex)
	m.set_shader_parameter("plastic", plastic)
	return m


static func _wkey(v: Vector3) -> Vector3i:
	return Vector3i(roundi(v.x * 20000.0), roundi(v.y * 20000.0), roundi(v.z * 20000.0))


## Returns a copy of `mesh` with every open boundary loop capped. Same surface count and materials.
static func cap_mesh(mesh: Mesh) -> ArrayMesh:
	var out := ArrayMesh.new()
	for s in mesh.get_surface_count():
		var a: Array = mesh.surface_get_arrays(s)
		var r: Array = _cap_arrays(a)
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, r[0])
		out.surface_set_material(s, mesh.surface_get_material(s))
	return out


static func _cap_arrays(a: Array) -> Array:
	var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var n: PackedVector3Array = a[Mesh.ARRAY_NORMAL] if a[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
	var uv: PackedVector2Array = a[Mesh.ARRAY_TEX_UV] if a[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
	var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX] if a[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	if idx.is_empty():
		idx = PackedInt32Array(range(v.size()))
	if n.size() != v.size():
		n.resize(v.size())
	if uv.size() != v.size():
		uv.resize(v.size())
	var col := PackedColorArray()
	col.resize(v.size())
	col.fill(Color.WHITE)
	# weld vertices by position, find edges used by exactly one triangle
	var wid := {}
	var rep: Array[int] = []
	var w := PackedInt32Array()
	w.resize(v.size())
	for i in v.size():
		var k := _wkey(v[i])
		if not wid.has(k):
			wid[k] = rep.size()
			rep.append(i)
		w[i] = wid[k]
	var cnt := {}
	var dir := {}
	for t in range(0, idx.size(), 3):
		for e in 3:
			var x := w[idx[t + e]]
			var y := w[idx[t + (e + 1) % 3]]
			if x == y:
				continue
			var key := Vector2i(mini(x, y), maxi(x, y))
			cnt[key] = cnt.get(key, 0) + 1
			dir[key] = Vector2i(x, y)
	var nxt := {}
	var any := false
	for key in cnt:
		if cnt[key] == 1:
			nxt[dir[key].x] = dir[key].y
			any = true
	if any:
		var used := {}
		for start in nxt.keys():
			if used.has(start):
				continue
			var loop: Array[int] = []
			var cur: int = start
			while not used.has(cur) and nxt.has(cur) and loop.size() < 20000:
				used[cur] = true
				loop.append(cur)
				cur = nxt[cur]
			if cur != start or loop.size() < 3:
				continue
			var c := Vector3.ZERO
			for q in loop:
				c += v[rep[q]]
			c /= loop.size()
			# one plane normal for the whole cap (Newell), so the cap shades flat like a moulded face
			var pn := Vector3.ZERO
			for i in loop.size():
				var qa: Vector3 = v[rep[loop[i]]]
				var qb: Vector3 = v[rep[loop[(i + 1) % loop.size()]]]
				pn += (qa - c).cross(qb - c)
			# the existing boundary edges run a->b; the cap must face away from the part: opposite to the loop's own winding
			pn = -pn.normalized()
			for i in loop.size():
				var pa: Vector3 = v[rep[loop[i]]]
				var pb: Vector3 = v[rep[loop[(i + 1) % loop.size()]]]
				var nn: Vector3 = pn
				if (pa - pb).cross(c - pb).dot(pn) <= 0.0:
					continue
				var base := v.size()
				v.append(pb); v.append(pa); v.append(c)
				n.append(nn); n.append(nn); n.append(nn)
				uv.append(Vector2.ZERO); uv.append(Vector2.ZERO); uv.append(Vector2.ZERO)
				col.append(Color(1, 1, 1, 0)); col.append(Color(1, 1, 1, 0)); col.append(Color(1, 1, 1, 0))
				idx.append(base); idx.append(base + 1); idx.append(base + 2)
	var o := a.duplicate()
	o[Mesh.ARRAY_VERTEX] = v
	o[Mesh.ARRAY_NORMAL] = n
	o[Mesh.ARRAY_TEX_UV] = uv
	o[Mesh.ARRAY_COLOR] = col
	o[Mesh.ARRAY_INDEX] = idx
	for k in [Mesh.ARRAY_TANGENT, Mesh.ARRAY_TEX_UV2, Mesh.ARRAY_BONES, Mesh.ARRAY_WEIGHTS]:
		o[k] = null
	return [o]
