class_name PaintCoat
extends RefCounted
## The paint on ONE module: a 512 x 512 RG8 mask in the module's texture space. Red = the factory colour (palette index) of the
## texel, green = how much of it has been sprayed. The coat shader shows the original textured finish where green is up.
## A colour is finished when 60% of its eligible area is covered (the rest fills in); colours with almost no area fill at once.
## Logic only (no scene, no rendering) so it can be tested headless.

const FILL := 0.60

var data: PaintData
var index := 0                           # module index in data.modules
var state := PackedByteArray()           # 2 bytes per texel
var ref := PackedByteArray()             # eligible texels
var total := PackedInt32Array()
var amount := PackedInt32Array()
var complete: Array = []
var history: Array = []
var changed := false
var _stamp := PackedInt32Array()
var _serial := 0
var _tex: ImageTexture
var _cache := {}
var _clean := false


func _init(d: PaintData, i: int) -> void:
	data = d
	index = i
	state.resize(2 * PaintData.N)
	for k in PaintData.N:
		state[2 * k] = d.labels[k]
	ref = d.visibility(i)
	total = d.totals(i)
	amount.resize(PaintData.COLORS)
	complete.resize(PaintData.COLORS)
	complete.fill(false)
	_stamp.resize(PaintData.N)
	refresh()


## Restore from `save()`; a bad record leaves a fresh coat.
func load_saved(rec: Dictionary) -> bool:
	if bool(rec.get("done", false)):
		fill_all()
		return true
	var b64 := String(rec.get("g", ""))
	if b64 == "":
		return true
	var packed := Marshalls.base64_to_raw(b64)
	var g := packed.decompress(PaintData.N, FileAccess.COMPRESSION_ZSTD)
	if g.size() != PaintData.N:
		return false
	for k in PaintData.N:
		state[2 * k + 1] = g[k]
	refresh()
	return true


## Only the coverage plane is stored (the colour plane is the factory map), compressed. A finished module is a flag.
func save() -> Dictionary:
	if is_finished():
		return {"done": true}
	if _clean:
		return _cache
	var g := PackedByteArray()
	g.resize(PaintData.N)
	var any := false
	for k in PaintData.N:
		g[k] = state[2 * k + 1]
		if g[k] != 0:
			any = true
	_cache = {} if not any else {"g": Marshalls.raw_to_base64(g.compress(FileAccess.COMPRESSION_ZSTD))}
	_clean = true
	return _cache


func is_finished() -> bool:
	for j in PaintData.COLORS:
		if not complete[j]:
			return false
	return true


func fill_all() -> void:
	for k in PaintData.N:
		state[2 * k + 1] = 255
	refresh()


## Colours that need painting on this module (the others are filled in by themselves).
func required() -> Array:
	var out: Array = []
	for j in PaintData.COLORS:
		if total[j] > 0:
			out.append(j)
	return out


func percent(j: int) -> float:
	if total[j] == 0:
		return 1.0
	return clampf(float(amount[j]) / (float(total[j]) * 255.0 * FILL), 0.0, 1.0)


## Overall progress 0..1 over the required colours.
func progress() -> float:
	var req := required()
	if req.is_empty():
		return 1.0
	var s := 0.0
	for j in req:
		s += 1.0 if complete[j] else percent(j)
	return s / req.size()


func snapshot() -> void:
	history.append(state.duplicate())
	if history.size() > 12:
		history.pop_front()


func undo() -> bool:
	if history.is_empty():
		return false
	state = history.pop_back()
	refresh()
	return true


## Remove all paint of one colour.
func reset_color(j: int) -> void:
	if total[j] == 0:
		return
	snapshot()
	for k in PaintData.N:
		if data.labels[k] == j:
			state[2 * k + 1] = 0
	refresh()


func refresh() -> void:
	amount.fill(0)
	for k in PaintData.N:
		if ref[k] != 0:
			amount[data.labels[k]] += state[2 * k + 1]
	for j in PaintData.COLORS:
		complete[j] = float(amount[j]) >= float(total[j]) * 255.0 * FILL
	for k in PaintData.N:
		if complete[data.labels[k]]:
			state[2 * k + 1] = 255
	_upload()


func texture() -> ImageTexture:
	if _tex == null:
		_upload()
	return _tex


func _upload() -> void:
	_clean = false
	var im := Image.create_from_data(PaintData.SIZE, PaintData.SIZE, false, Image.FORMAT_RG8, state)
	if _tex == null:
		_tex = ImageTexture.create_from_image(im)
	else:
		_tex.update(im)


func _dab(k: int, strength: int) -> void:
	if _stamp[k] == _serial:
		return
	_stamp[k] = _serial
	var q := k * 2 + 1
	var add := mini(255 - state[q], strength)
	if add <= 0:
		return
	state[q] += add
	if ref[k] != 0:
		amount[data.labels[k]] += add
	changed = true


## Spray at pixel `p` of a pick map `lookup` (width `w`, height `h`, texel index per pixel or -1) with brush radius `r` pixels.
## `colour`: the bottle in use. `all`: touch up every colour under the brush (Shift).
## Returns true when the mask changed.
func spray(lookup: PackedInt32Array, w: int, h: int, p: Vector2, r: int, force: int, colour: int, all := false) -> bool:
	if complete[colour] and not all:
		return false
	_serial += 1
	changed = false
	var labels := data.labels
	var y0 := maxi(0, int(p.y) - r)
	var y1 := mini(h, int(p.y) + r)
	var x0 := maxi(0, int(p.x) - r)
	var x1 := mini(w, int(p.x) + r)
	var rr := float(r * r)
	for y in range(y0, y1):
		for x in range(x0, x1):
			var k := lookup[w * y + x]
			if k < 0 or _stamp[k] == _serial:
				continue
			var j := labels[k]
			if (not all and j != colour) or complete[j]:
				continue
			var d := ((p.x - x) * (p.x - x) + (p.y - y) * (p.y - y)) / rr
			if d >= 1.0:
				continue
			var strength := ceili(force * (1.0 - 0.55 * d * d * d))
			_dab(k, strength)
			# interpolate towards the right and lower pixel: where a step on screen jumps several texels (foreshortened or
			# magnified surface) the texels in between are painted along the line, so the coat is continuous, not dotted
			if x + 1 < w:
				_link(k, lookup[w * y + x + 1], j, strength)
			if y + 1 < h:
				_link(k, lookup[w * (y + 1) + x], j, strength)
			# bridge the gaps between sparse samples (a pixel can cover several texels): the 8 neighbours of the same colour that are
			# part of the eligible surface, never across a colour boundary
			var kx := k % PaintData.SIZE
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					if dx == 0 and dy == 0:
						continue
					var nx := kx + dx
					var ny := k / PaintData.SIZE + dy
					if nx < 0 or ny < 0 or nx >= PaintData.SIZE or ny >= PaintData.SIZE:
						continue
					var k2 := ny * PaintData.SIZE + nx
					if labels[k2] == j and ref[k2] != 0:
						_dab(k2, strength)
	if not changed:
		return false
	for j in PaintData.COLORS:
		if not complete[j] and float(amount[j]) >= float(total[j]) * 255.0 * FILL:
			for k in PaintData.N:
				if labels[k] == j:
					state[2 * k + 1] = 255
			complete[j] = true
	_upload()
	return true


## Paint the texels on the line between two neighbouring samples when they are a few texels apart and of the same colour.
func _link(a: int, b: int, j: int, strength: int) -> void:
	if b < 0 or b == a or data.labels[b] != j:
		return
	var ax := a % PaintData.SIZE
	var ay := a / PaintData.SIZE
	var dx := b % PaintData.SIZE - ax
	var dy := b / PaintData.SIZE - ay
	var n := maxi(absi(dx), absi(dy))
	if n < 2 or n > 8:                       # touching, or a jump across a UV seam: leave alone
		return
	for s in range(1, n):
		var k2 := (ay + dy * s / n) * PaintData.SIZE + ax + dx * s / n
		if data.labels[k2] == j and ref[k2] != 0:
			_dab(k2, strength)


## Which candidate viewpoint (0..11) shows the most unpainted area of colour `colour`; -1 if there is none.
func best_angle(colour: int, skip := {}) -> int:
	var best := -1
	var best_score := 0
	var views := data.angle_texels(index)
	for j in views.size():
		if skip.has(j):
			continue
		var score := 0
		for k in (views[j] as PackedInt32Array):
			if data.labels[k] == colour:
				score += 255 - state[k * 2 + 1]
		if score > best_score:
			best_score = score
			best = j
	return best
