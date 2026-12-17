class_name OsIcon
extends Control
## One consistent set of line icons (and the paint bottle / tool illustrations), drawn in code: no font glyphs, no files.

var kind := "box"
var tile := Color(0, 0, 0, 0)        # rounded app tile behind the icon
var ink := Color.WHITE

static var _textures := {}


static func make(kind_: String, size_px: float, tile_ := Color(0, 0, 0, 0), ink_ := Color.WHITE) -> OsIcon:
	var i := OsIcon.new()
	i.kind = kind_
	i.tile = tile_
	i.ink = ink_
	i.custom_minimum_size = Vector2(size_px, size_px)
	i.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	i.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	i.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return i


func _draw() -> void:
	var s := minf(size.x, size.y)
	var o := (size - Vector2(s, s)) / 2.0
	if tile.a > 0.0:
		var sb := OsUi.sb(tile, int(s * 0.24), 0, Color(1, 1, 1, 0.12), 1, int(s * 0.08))
		draw_style_box(sb, Rect2(o, Vector2(s, s)))
	var k := s / 24.0 * (0.62 if tile.a > 0.0 else 1.0)
	var off := o + Vector2(s, s) / 2.0 - Vector2(12, 12) * k
	draw_set_transform(off, 0.0, Vector2(k, k))
	for path in _paths(kind):
		if path.size() == 2 and path[0] is Vector2 and path[1] is float:
			draw_arc(path[0], path[1], 0, TAU, 24, ink, 1.8, true)
		else:
			draw_polyline(PackedVector2Array(path), ink, 1.8, true)
	draw_set_transform(Vector2.ZERO)


static func _v(a: Array) -> Array:
	var out := []
	for i in range(0, a.size(), 2):
		out.append(Vector2(a[i], a[i + 1]))
	return out


static func _paths(k: String) -> Array:
	match k:
		"box": return [_v([12, 3, 20, 7.5, 20, 16.5, 12, 21, 4, 16.5, 4, 7.5, 12, 3]), _v([4, 7.5, 12, 12, 20, 7.5]), _v([12, 12, 12, 21])]
		"brush": return [_v([14, 4, 20, 10, 16, 14, 10, 8, 14, 4]), _v([10, 8, 5, 13, 8, 16]), _v([8, 16, 5, 19, 7, 21, 11, 18, 11, 17]), _v([11, 17, 13, 17, 16, 14])]
		"camera": return [_v([3, 7, 8, 7, 9.5, 4.5, 14.5, 4.5, 16, 7, 21, 7, 21, 19, 3, 19, 3, 7]), [Vector2(12, 13), 3.6]]
		"grid": return [[Vector2(7, 7), 3.2], [Vector2(17, 7), 3.2], [Vector2(7, 17), 3.2], [Vector2(17, 17), 3.2]]
		"briefcase": return [_v([3, 8, 21, 8, 21, 20, 3, 20, 3, 8]), _v([8.5, 8, 8.5, 4.5, 15.5, 4.5, 15.5, 8]), _v([3, 13, 21, 13])]
		"gear": return [[Vector2(12, 12), 3.2], _v([10.3, 3, 13.7, 3, 14.3, 5.6, 16.6, 6.6, 18.9, 5.2, 21, 8.6, 18.9, 10.6, 18.9, 13.4, 21, 15.4, 18.9, 18.8, 16.6, 17.4, 14.3, 18.4, 13.7, 21, 10.3, 21, 9.7, 18.4, 7.4, 17.4, 5.1, 18.8, 3, 15.4, 5.1, 13.4, 5.1, 10.6, 3, 8.6, 5.1, 5.2, 7.4, 6.6, 9.7, 5.6, 10.3, 3])]
		"monitor": return [_v([3, 4, 21, 4, 21, 16, 3, 16, 3, 4]), _v([12, 16, 12, 20]), _v([8, 20, 16, 20])]
		"bell": return [_v([5, 17, 7, 15, 7, 10, 9, 6, 12, 5, 15, 6, 17, 10, 17, 15, 19, 17, 5, 17]), _v([10, 20, 14, 20])]
		"heart": return [_v([12, 20, 4, 12, 3.5, 8, 6, 5, 9.5, 5, 12, 8, 14.5, 5, 18, 5, 20.5, 8, 20, 12, 12, 20])]
		"comment": return [_v([4, 5, 20, 5, 20, 16, 10, 16, 5, 20, 6, 16, 4, 16, 4, 5])]
		"bookmark": return [_v([6, 4, 18, 4, 18, 20, 12, 15, 6, 20, 6, 4])]
		"home": return [_v([3, 11, 12, 4, 21, 11]), _v([6, 10, 6, 20, 18, 20, 18, 10]), _v([10, 20, 10, 14, 14, 14, 14, 20])]
		"search": return [[Vector2(10, 10), 6.0], _v([14.5, 14.5, 21, 21])]
		"plus": return [_v([4, 4, 20, 4, 20, 20, 4, 20, 4, 4]), _v([12, 8, 12, 16]), _v([8, 12, 16, 12])]
		"user": return [[Vector2(12, 8.5), 4.0], _v([4, 21, 5.5, 16, 9, 14.5, 15, 14.5, 18.5, 16, 20, 21])]
		"power": return [_v([8, 6, 5, 9, 4.5, 14, 7, 18, 12, 20, 17, 18, 19.5, 14, 19, 9, 16, 6]), _v([12, 3, 12, 12])]
		"back": return [_v([15, 5, 8, 12, 15, 19])]
		"bench": return [_v([2, 9, 22, 9]), _v([4, 9, 4, 20]), _v([20, 9, 20, 20]), _v([8, 9, 10, 4, 14, 4, 16, 9])]
		"cabinet": return [_v([5, 3, 19, 3, 19, 21, 5, 21, 5, 3]), _v([5, 9, 19, 9]), _v([5, 15, 19, 15]), _v([12, 3, 12, 21])]
		"shelves": return [_v([4, 3, 4, 21]), _v([20, 3, 20, 21]), _v([4, 10, 20, 10]), _v([4, 18, 20, 18]), _v([7, 10, 7, 5, 13, 5, 13, 10]), _v([11, 18, 11, 13, 17, 13, 17, 18])]
		"nippers": return [_v([7, 21, 9, 13, 14, 4]), _v([17, 21, 15, 13, 10, 4]), [Vector2(12, 11), 1.2]]
		"tools": return [_v([4, 20, 13, 11]), _v([12, 8, 16, 4, 20, 8, 16, 12, 12, 8]), _v([4, 4, 8, 4, 20, 16, 20, 20, 16, 20, 4, 8, 4, 4])]
	return [[Vector2(12, 12), 8.0]]


## A small raster version of an icon for Button.icon.
static func texture(kind_: String, col: Color, px: int) -> Texture2D:
	var key := "%s|%s|%d" % [kind_, col.to_html(), px]
	if _textures.has(key):
		return _textures[key]
	var img := Image.create(px, px, false, Image.FORMAT_RGBA8)
	var k := px / 24.0
	var segs := []
	for path in _paths(kind_):
		if path.size() == 2 and path[1] is float:
			for i in 24:
				segs.append([(path[0] + Vector2.from_angle(TAU * i / 24.0) * path[1]) * k, (path[0] + Vector2.from_angle(TAU * (i + 1) / 24.0) * path[1]) * k])
		else:
			for i in path.size() - 1:
				segs.append([path[i] * k, path[i + 1] * k])
	for y in px:
		for x in px:
			var p := Vector2(x + 0.5, y + 0.5)
			var d := 1e9
			for s in segs:
				d = minf(d, Geometry2D.get_closest_point_to_segment(p, s[0], s[1]).distance_to(p))
			var a := clampf(1.4 - d, 0.0, 1.0)
			if a > 0.0:
				img.set_pixel(x, y, Color(col, col.a * a))
	var tex := ImageTexture.create_from_image(img)
	_textures[key] = tex
	return tex


## The shop's paint bottle: one drawing, any colour and finish.
class Bottle extends Control:
	var paint := Color.RED
	var metallic := false
	var matte := false

	static func make(c: Color, metal: bool, flat: bool, size_px: Vector2) -> Bottle:
		var b := Bottle.new()
		b.paint = c
		b.metallic = metal
		b.matte = flat
		b.custom_minimum_size = size_px
		b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		b.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return b

	func _draw() -> void:
		var h := size.y
		var w := h * 0.62
		var x := (size.x - w) / 2.0
		draw_style_box(OsUi.sb(Color("#cfd6df"), 4, 0), Rect2(x + w * 0.26, h * 0.02, w * 0.48, h * 0.2))       # cap
		draw_rect(Rect2(x + w * 0.34, h * 0.2, w * 0.32, h * 0.1), Color("#8d97a6"))
		draw_style_box(OsUi.sb(Color(0.75, 0.84, 0.92, 0.30), int(w * 0.18), 0, Color(1, 1, 1, 0.45), 1), Rect2(x, h * 0.28, w, h * 0.71))
		draw_style_box(OsUi.sb(paint, int(w * 0.13), 0), Rect2(x + w * 0.07, h * 0.36, w * 0.86, h * 0.59))
		draw_rect(Rect2(x + w * 0.07, h * 0.55, w * 0.86, h * 0.24), Color("#eef1f4"))                           # label
		draw_rect(Rect2(x + w * 0.14, h * 0.60, w * 0.72, h * 0.07), paint)
		draw_rect(Rect2(x + w * 0.14, h * 0.71, w * 0.45, h * 0.025), Color("#64708a"))
		if not matte:
			draw_line(Vector2(x + w * 0.17, h * 0.34), Vector2(x + w * 0.17, h * 0.92), Color(1, 1, 1, 0.75 if metallic else 0.45), w * 0.07)
