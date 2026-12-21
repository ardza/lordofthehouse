class_name ResourceIcon
extends Control
## Crisp vector icons for the eight realm resources plus speed glyphs.
## ids: food fun lumber stone gold iron manpower order
##      speed_0 speed_1 speed_2 speed_4  (pause bars / play triangles)

const NAMES: Dictionary = {
	&"food": "Food", &"fun": "Fun", &"lumber": "Lumber", &"stone": "Stone",
	&"gold": "Gold", &"iron": "Iron", &"manpower": "Manpower", &"order": "Order",
}
const TINT: Dictionary = {
	&"food": Color(0.93, 0.78, 0.36), &"fun": Color(0.95, 0.55, 0.30),
	&"lumber": Color(0.72, 0.50, 0.30), &"stone": Color(0.72, 0.72, 0.70),
	&"gold": Color(1.0, 0.80, 0.25), &"iron": Color(0.60, 0.70, 0.82),
	&"manpower": Color(0.90, 0.50, 0.45), &"order": Color(0.78, 0.72, 0.95),
}

var id: StringName = &"gold":
	set(v):
		id = v
		queue_redraw()

var _s: float = 1.0
var _o: Vector2 = Vector2.ZERO

func _init(icon_id: StringName = &"gold", px: float = 40.0) -> void:
	id = icon_id
	custom_minimum_size = Vector2(px, px)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_vertical = Control.SIZE_SHRINK_CENTER

func _p(x: float, y: float) -> Vector2:
	return _o + Vector2(x, y) * _s

func _poly(coords: Array[float], c: Color) -> void:
	var pts := PackedVector2Array()
	for i: int in range(0, coords.size() - 1, 2):
		pts.append(_p(coords[i], coords[i + 1]))
	draw_colored_polygon(pts, c)

func _circ(x: float, y: float, r: float, c: Color) -> void:
	draw_circle(_p(x, y), r * _s, c)

func _ring(x: float, y: float, r: float, w: float, c: Color) -> void:
	draw_arc(_p(x, y), r * _s, 0.0, TAU, 32, c, w * _s, true)

func _ln(x1: float, y1: float, x2: float, y2: float, w: float, c: Color) -> void:
	draw_line(_p(x1, y1), _p(x2, y2), c, w * _s, true)

func _ell(x: float, y: float, rx: float, ry: float, rot: float, c: Color) -> void:
	var pts := PackedVector2Array()
	for i: int in 18:
		var a: float = TAU * float(i) / 18.0
		var v := Vector2(cos(a) * rx, sin(a) * ry).rotated(rot)
		pts.append(_p(x + v.x, y + v.y))
	draw_colored_polygon(pts, c)

func _draw() -> void:
	var side: float = minf(size.x, size.y)
	_s = side / 100.0
	_o = (size - Vector2(side, side)) * 0.5
	var t: Color = TINT.get(id, UiStyle.INK)
	var dark: Color = t.darkened(0.45)
	var ol := Color(0.03, 0.02, 0.02, 0.9)
	match id:
		&"food":
			_ln(50, 92, 50, 22, 7, dark)
			for i: int in 4:
				var y: float = 28.0 + float(i) * 15.0
				_ell(39, y, 8, 14, -0.55, t)
				_ell(61, y, 8, 14, 0.55, t)
			_ell(50, 16, 7, 13, 0.0, t)
		&"fun":
			# tankard with foam
			_poly([22, 30, 70, 30, 66, 92, 26, 92], ol)
			_poly([26, 34, 66, 34, 62, 88, 30, 88], t)
			_ring(76, 58, 14, 7, t)
			_ln(34, 44, 34, 80, 4, t.lightened(0.3))
			_circ(30, 26, 11, UiStyle.INK)
			_circ(46, 22, 13, UiStyle.INK)
			_circ(62, 26, 11, UiStyle.INK)
		&"lumber":
			for p: Vector2 in [Vector2(30, 70), Vector2(70, 70), Vector2(50, 36)]:
				_circ(p.x, p.y, 21, ol)
				_circ(p.x, p.y, 18, t)
				_ring(p.x, p.y, 11, 3, dark)
				_circ(p.x, p.y, 3.5, dark)
		&"stone":
			_poly([8, 92, 52, 92, 52, 62, 8, 62], ol)
			_poly([11, 89, 49, 89, 49, 65, 11, 65], t)
			_poly([54, 92, 94, 92, 94, 62, 54, 62], ol)
			_poly([57, 89, 91, 89, 91, 65, 57, 65], t.darkened(0.12))
			_poly([28, 58, 74, 58, 74, 26, 28, 26], ol)
			_poly([31, 55, 71, 55, 71, 29, 31, 29], t.lightened(0.1))
		&"gold":
			for i: int in 3:
				var y2: float = 80.0 - float(i) * 13.0
				_ell(50, y2 + 4, 38, 13, 0.0, dark)
				_ell(50, y2, 38, 13, 0.0, t)
				_ell(50, y2, 28, 8, 0.0, t.lightened(0.25))
			_circ(50, 28, 22, ol)
			_circ(50, 28, 19, t)
			_ring(50, 28, 12, 3, dark)
		&"iron":
			_poly([10, 80, 90, 80, 76, 44, 24, 44], ol)
			_poly([15, 77, 85, 77, 73, 47, 27, 47], t)
			_poly([27, 47, 73, 47, 68, 56, 32, 56], t.lightened(0.3))
			_ln(30, 30, 70, 30, 5, t.lightened(0.15))
		&"manpower":
			_circ(50, 28, 18, ol)
			_circ(50, 28, 15, t)
			_poly([16, 94, 20, 62, 34, 50, 66, 50, 80, 62, 84, 94], ol)
			_poly([20, 91, 23, 64, 36, 54, 64, 54, 77, 64, 80, 91], t)
			# helmet brim
			_poly([30, 24, 70, 24, 74, 30, 26, 30], dark)
		&"order":
			_ln(50, 14, 50, 86, 6, t)
			_ln(18, 28, 82, 28, 6, t)
			_poly([34, 90, 66, 90, 60, 82, 40, 82], t)
			for sx: float in [22.0, 78.0]:
				_ln(sx, 30, sx - 12, 58, 2.5, t)
				_ln(sx, 30, sx + 12, 58, 2.5, t)
				_poly([sx - 16, 58, sx + 16, 58, sx + 10, 68, sx - 10, 68], t)
			_circ(50, 12, 6, t)
		&"speed_0":
			_poly([24, 18, 42, 18, 42, 82, 24, 82], UiStyle.INK)
			_poly([58, 18, 76, 18, 76, 82, 58, 82], UiStyle.INK)
		&"speed_1", &"speed_2", &"speed_4":
			var n: int = 1 if id == &"speed_1" else (2 if id == &"speed_2" else 3)
			var w: float = 70.0 / float(n)
			for i: int in n:
				var x0: float = 15.0 + float(i) * w
				_poly([x0, 18, x0 + w * 0.95, 50, x0, 82], UiStyle.GOLD_BRIGHT)
		_:
			_circ(50, 50, 30, t)
