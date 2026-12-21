class_name BagDrape
extends Resource
## How the front sheet of each bag lies over its runners: a height grid per bag, baked offline by tools/bake_bags.gd
## (assets/bags/<kit>.res). The film is relaxed as a tensioned sheet that cannot pass through the runner geometry, has a
## little trapped air, and carries long creases running from raised parts towards the corners and seals.

const NX := 44                 # columns across the bag (multiple of BagPack.SEGMENTS is not required)
const CELL := 0.11             # target spacing along the bag
const FLOOR := -0.28           # back sheet
const SEAM := -0.23            # where the two sheets are welded
const PPU := 24.0              # streak map pixels per unit

@export var bags: Array = []   # per bag: {"w", "h" half length, "nz" rows, "y" film height, "n" height used for reflections}


## `meshes`: [[Mesh, Transform3D in bag space], ...] of everything inside the bag.
static func compute(meshes: Array, w: float, half: float, seed_: int) -> Dictionary:
	var nz := int(ceil(2.0 * half / CELL))
	var cols := NX + 1
	var rows := nz + 1
	var obstacle := PackedFloat32Array()
	obstacle.resize(cols * rows)
	obstacle.fill(SEAM)
	var dx := w / NX
	var dz := 2.0 * half / nz
	for m in meshes:
		var faces: PackedVector3Array = m[0] if m[0] is PackedVector3Array else (m[0] as Mesh).get_faces()
		var xf: Transform3D = m[1]
		for t in range(0, faces.size(), 3):
			var a := xf * faces[t]
			var b := xf * faces[t + 1]
			var c := xf * faces[t + 2]
			var n := int(maxf(a.distance_to(b), maxf(a.distance_to(c), b.distance_to(c))) / (CELL * 0.6)) + 1
			for i in n + 1:
				for j in n + 1 - i:
					var p := a + (b - a) * (float(i) / n) + (c - a) * (float(j) / n)
					var ix := roundi((p.x / w + 0.5) * NX)
					var iz := roundi((p.z + half) / dz)
					if ix > 0 and ix < NX and iz > 0 and iz < nz:
						var k := iz * cols + ix
						obstacle[k] = maxf(obstacle[k], p.y + 0.05)
	# film is stiff at this scale: it bridges small gaps instead of following every stud
	var hard := obstacle.duplicate()
	for iz in range(2, nz - 1):
		for ix in range(2, NX - 1):
			var k := iz * cols + ix
			for dzz in [-2, -1, 0, 1, 2]:
				for dxx in [-2, -1, 0, 1, 2]:
					var reach := 0.025 * (absi(dxx) + absi(dzz))
					obstacle[k] = maxf(obstacle[k], hard[k + dzz * cols + dxx] - reach)
	var noise := FastNoiseLite.new()
	noise.seed = seed_
	noise.frequency = 0.55
	# trapped air: loose pockets, so the bag is not shrink-wrapped
	var floor_of := obstacle.duplicate()
	for iz in range(1, nz):
		var vz := sin(PI * float(iz) / nz)
		for ix in range(1, NX):
			var ux := sin(PI * float(ix) / NX)
			var puff := 0.30 * sqrt(ux * vz) * clampf(0.55 + noise.get_noise_2d(ix * dx, iz * dz) * 1.6, 0.0, 1.3)
			var k := iz * cols + ix
			floor_of[k] = maxf(obstacle[k], SEAM + puff)
	var y := floor_of.duplicate()
	for it in 90:
		for iz in range(1, nz):
			for ix in range(1, NX):
				var k := iz * cols + ix
				var avg := (y[k - 1] + y[k + 1] + y[k - cols] + y[k + cols]) * 0.25 - 0.0025
				y[k] = maxf(floor_of[k], y[k] + (avg - y[k]) * 1.6)
	for it in 6:
		for iz in range(1, nz):
			for ix in range(1, NX):
				var k := iz * cols + ix
				y[k] = maxf(hard[k], (y[k - 1] + y[k + 1] + y[k - cols] + y[k + cols] + 4.0 * y[k]) / 8.0)
	# Reflections read a calmer surface: the big shape without every stud under it, carrying the long folds in full.
	# Otherwise the highlights break into blotches instead of running in long streaks.
	var shine := y.duplicate()
	for it in 14:
		for iz in range(1, nz):
			for ix in range(1, NX):
				var k := iz * cols + ix
				shine[k] = (shine[k - 1] + shine[k + 1] + shine[k - cols] + shine[k + cols] + 2.0 * shine[k]) / 6.0
	_crease(y, hard, w, half, nz, seed_, 0.8)
	_crease(shine, hard, w, half, nz, seed_, 1.5, false)
	var sw := int(ceil(w * PPU))
	var sh := int(ceil(2.0 * half * PPU))
	return {"w": w, "h": half, "nz": nz, "y": y, "n": shine, "sw": sw, "sh": sh,
		"s": _streaks(shine, obstacle, w, half, nz, sw, sh, seed_)}


## Where the film can catch a light: a few long curved tapered bands, each sharp on one side and feathered on the other,
## hair-thin creases off the seals and corners, and wrinkles round the raised parts. R = brightness, G = which view angle
## lights it (so different folds flash as the bag or camera moves). No two bags are alike.
static func _streaks(y: PackedFloat32Array, obstacle: PackedFloat32Array, w: float, half: float, nz: int,
		sw: int, sh: int, seed_: int) -> PackedByteArray:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_ * 13 + 1
	var out := PackedByteArray()
	out.resize(sw * sh * 2)
	var strokes: Array = []       # [start, direction angle, length, width, brightness, phase]
	for n in 6:                   # the long bright folds
		var x := (float(n) + rng.randf_range(0.15, 0.85)) / 6.0 - 0.5
		var z := rng.randf_range(-half * 0.95, half * 0.1)
		strokes.append([Vector2(x * w, z), PI / 2.0 + rng.randfn(0.0, 0.4), rng.randf_range(1.8, half * 1.5),
			rng.randf_range(0.10, 0.34), rng.randf_range(0.75, 1.0), rng.randf()])
	for n in 16:                  # secondary folds
		strokes.append([Vector2(rng.randf_range(-0.5, 0.5) * w, rng.randf_range(-half, half)), PI / 2.0 + rng.randfn(0.0, 0.9),
			rng.randf_range(0.7, 2.4), rng.randf_range(0.035, 0.10), rng.randf_range(0.4, 0.8), rng.randf()])
	for n in 42:                  # crinkles at the sealed ends and corners
		var end := half * (1.0 if n % 2 == 0 else -1.0)
		var x := rng.randf_range(-0.5, 0.5) * w
		if n % 3 == 0:
			x = w * 0.46 * (1.0 if rng.randf() < 0.5 else -1.0)
		var inward := Vector2(-x * 0.35, -end).angle() + rng.randfn(0.0, 0.5)
		strokes.append([Vector2(x, end - signf(end) * rng.randf_range(0.1, 0.5)), inward, rng.randf_range(0.25, 1.1),
			rng.randf_range(0.018, 0.04), rng.randf_range(0.3, 0.75), rng.randf()])
	var c := NX + 1
	var found := 0
	for attempt in 600:           # short wrinkles running off raised components
		var ix := rng.randi_range(3, NX - 3)
		var iz := rng.randi_range(3, nz - 3)
		if obstacle[iz * c + ix] < SEAM + 0.2:
			continue
		strokes.append([Vector2((float(ix) / NX - 0.5) * w, -half + 2.0 * half * iz / nz), rng.randf() * TAU,
			rng.randf_range(0.2, 0.8), rng.randf_range(0.016, 0.04), rng.randf_range(0.3, 0.7), rng.randf()])
		found += 1
		if found >= 34:
			break
	for stroke in strokes:
		var p: Vector2 = stroke[0]
		var angle: float = stroke[1]
		var length: float = stroke[2]
		var width: float = stroke[3]
		var bright: float = stroke[4]
		var soft := 1.0 if rng.randf() < 0.5 else -1.0      # which side feathers out
		var parts := maxi(3, int(length / 0.35))
		var kink := rng.randfn(0.0, 0.16)
		for part in parts:
			angle += rng.randfn(kink * 0.4, 0.13 if width > 0.09 else 0.3)
			var q := p + Vector2.from_angle(angle) * (length / parts)
			var ab := q - p
			var reach := width * 1.3 + 0.06
			var lo := ((p.min(q) - Vector2.ONE * reach + Vector2(w / 2.0, half)) * PPU).floor()
			var hi := ((p.max(q) + Vector2.ONE * reach + Vector2(w / 2.0, half)) * PPU).ceil()
			for py in range(maxi(int(lo.y), 0), mini(int(hi.y), sh)):
				for px in range(maxi(int(lo.x), 0), mini(int(hi.x), sw)):
					var at := Vector2(px + 0.5, py + 0.5) / PPU - Vector2(w / 2.0, half)
					var t := clampf((at - p).dot(ab) / ab.length_squared(), 0.0, 1.0)
					var off := at - (p + ab * t)
					var whole := (part + t) / parts
					var taper := pow(sin(PI * clampf(whole * 0.94 + 0.03, 0.0, 1.0)), 0.8)
					var wide := maxf(width * taper * (0.7 + 0.3 * sin(whole * 9.0 + float(stroke[5]) * 6.0)), 0.012)
					var d := off.length()
					var v := 0.0
					if off.dot(ab.orthogonal()) * soft >= 0.0:
						v = pow(clampf(1.0 - d / wide, 0.0, 1.0), 1.4)          # feathered side
					else:
						v = clampf((wide * 0.35 - d) * PPU + 0.5, 0.0, 1.0)     # hard edge
					v *= bright * clampf(taper * 2.5, 0.0, 1.0)
					var k := (py * sw + px) * 2
					if int(v * 255.0) > out[k]:
						out[k] = int(v * 255.0)
						out[k + 1] = int(float(stroke[5]) * 255.0)
			p = q
	return out


## Long irregular folds: from high points of the contents out towards corners and edges, and short fans off the end seals.
static func _crease(y: PackedFloat32Array, obstacle: PackedFloat32Array, w: float, half: float, nz: int, seed_: int,
		gain: float, rest_on_contents := true) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_ * 7 + 3
	var cols := NX + 1
	var peaks: Array[Vector2] = []
	var order: Array = []
	for iz in range(3, nz - 2):
		for ix in range(3, NX - 2):
			var k := iz * cols + ix
			if obstacle[k] > SEAM + 0.15:
				order.append([obstacle[k] + rng.randf() * 0.2, Vector2((float(ix) / NX - 0.5) * w, -half + 2.0 * half * iz / nz)])
	order.sort_custom(func(a, b): return a[0] > b[0])
	for o in order:
		if peaks.size() >= 9:
			break
		if peaks.all(func(p: Vector2): return p.distance_to(o[1]) > 1.1):
			peaks.append(o[1])
	var lines: Array = []       # [from, to, amplitude, width]
	for p in peaks:
		for n in 2:
			var goal := Vector2(w * 0.5 * (1.0 if rng.randf() < 0.5 else -1.0), p.y + rng.randf_range(-2.6, 2.6))
			if rng.randf() < 0.3:
				goal = Vector2(rng.randf_range(-0.5, 0.5) * w, half * (1.0 if p.y > 0 else -1.0))
			lines.append([p, p.lerp(goal, rng.randf_range(0.7, 1.0)), rng.randf_range(0.07, 0.15), rng.randf_range(0.14, 0.34)])
	for n in 12:
		var end := half * (1.0 if n % 2 == 0 else -1.0)
		var from := Vector2(rng.randf_range(-0.48, 0.48) * w, end * 0.97)
		lines.append([from, from + Vector2(rng.randf_range(-1.0, 1.0), -signf(end) * rng.randf_range(0.5, 2.2)), rng.randf_range(0.03, 0.07), 0.09])
	for n in 8:      # long loose folds running down the film
		var from := Vector2(rng.randf_range(-0.5, 0.5) * w, rng.randf_range(-half, half * 0.4))
		lines.append([from, from + Vector2(rng.randf_range(-1.0, 1.0), rng.randf_range(2.0, 5.5)), rng.randf_range(0.09, 0.18) * (1.0 if n % 3 else -0.6), rng.randf_range(0.2, 0.42)])
	for iz in range(1, nz):
		for ix in range(1, NX):
			var p := Vector2((float(ix) / NX - 0.5) * w, -half + 2.0 * half * iz / nz)
			var add := 0.0
			for line in lines:
				var a: Vector2 = line[0]
				var ab: Vector2 = line[1] - a
				var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.001), 0.0, 1.0)
				var side := ab.orthogonal().normalized()
				var bend := side * sin(t * PI * 2.3 + a.x * 3.0) * 0.13
				var d := p.distance_to(a + ab * t + bend)
				add += float(line[2]) * exp(-d / float(line[3])) * sin(PI * clampf(t * 0.9 + 0.05, 0.0, 1.0))
			var k := iz * cols + ix
			var edge := clampf(minf(minf(ix, NX - ix) / 3.0, minf(iz, nz - iz) / 3.0), 0.0, 1.0)
			y[k] += add * edge * gain
			if rest_on_contents:
				y[k] = maxf(y[k], obstacle[k])
