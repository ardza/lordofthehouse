class_name SigilBadge
extends Control
## Heraldic shield (or hanging banner) in primary/secondary colours with an
## emblem silhouette. All drawn in code so it scales crisply on a TV.
##   emblem ids: stag wolf tower crown raven sun boar rose key tree

const EMBLEMS: Array[String] = ["stag", "wolf", "tower", "crown", "raven", "sun", "boar", "rose", "key", "tree"]
const EMBLEM_NAMES: Dictionary = {
	"stag": "Stag", "wolf": "Wolf", "tower": "Tower", "crown": "Crown", "raven": "Raven",
	"sun": "Sun", "boar": "Boar", "rose": "Rose", "key": "Key", "tree": "Oak",
}

@export var emblem: String = "stag":
	set(v):
		emblem = v
		queue_redraw()
@export var primary: Color = Color(0.62, 0.08, 0.10):
	set(v):
		primary = v
		queue_redraw()
@export var secondary: Color = Color(0.85, 0.65, 0.18):
	set(v):
		secondary = v
		queue_redraw()
## &"shield", &"banner", or &"emblem" (the charge alone on a clear ground,
## for painting onto 3D cloth)
@export var shape: StringName = &"shield":
	set(v):
		shape = v
		queue_redraw()

# emblem-space mapping (0..100 -> pixels)
var _eo: Vector2 = Vector2.ZERO
var _es: float = 1.0
var _rot: float = 0.0

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if custom_minimum_size == Vector2.ZERO:
		custom_minimum_size = Vector2(120, 140)

func set_sigil(sigil: Dictionary) -> void:
	emblem = UiStyle.s(sigil, "emblem", emblem)
	primary = UiStyle.col(sigil, "primary", primary)
	secondary = UiStyle.col(sigil, "secondary", secondary)

static func emblem_name(id: String) -> String:
	return str(EMBLEM_NAMES.get(id, UiStyle.humanize(id)))

func _draw() -> void:
	if shape == &"banner":
		_draw_banner()
	elif shape == &"emblem":
		var side: float = minf(size.x, size.y)
		_eo = (size - Vector2(side, side)) * 0.5
		_es = side / 100.0
		_draw_emblem()
	else:
		_draw_shield()

# ----------------------------------------------------------------- shapes
func _shield_points(rect: Rect2) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var x0: float = rect.position.x
	var y0: float = rect.position.y
	var w: float = rect.size.x
	var h: float = rect.size.y
	pts.append(Vector2(x0, y0))
	pts.append(Vector2(x0 + w, y0))
	pts.append(Vector2(x0 + w, y0 + h * 0.48))
	var steps: int = 16
	for i: int in range(1, steps + 1):
		var t: float = float(i) / float(steps)
		pts.append(_qbez(Vector2(x0 + w, y0 + h * 0.48), Vector2(x0 + w, y0 + h * 0.82), Vector2(x0 + w * 0.5, y0 + h), t))
	for i: int in range(1, steps + 1):
		var t: float = float(i) / float(steps)
		pts.append(_qbez(Vector2(x0 + w * 0.5, y0 + h), Vector2(x0, y0 + h * 0.82), Vector2(x0, y0 + h * 0.48), t))
	return pts

func _qbez(a: Vector2, b: Vector2, c: Vector2, t: float) -> Vector2:
	return a.lerp(b, t).lerp(b.lerp(c, t), t)

func _shaded(pts: PackedVector2Array, base: Color, top: float, bottom: float) -> void:
	var miny: float = INF
	var maxy: float = -INF
	for p: Vector2 in pts:
		miny = minf(miny, p.y)
		maxy = maxf(maxy, p.y)
	var cols := PackedColorArray()
	for p: Vector2 in pts:
		var t: float = (p.y - miny) / maxf(1.0, maxy - miny)
		cols.append(base.lightened(top * (1.0 - t)).darkened(bottom * t))
	draw_polygon(pts, cols)

func _draw_shield() -> void:
	var s: Vector2 = size
	var w: float = minf(s.x, s.y * 0.86)
	var h: float = w / 0.86
	var rect := Rect2((s.x - w) * 0.5, (s.y - h) * 0.5, w, h)
	var outer: PackedVector2Array = _shield_points(rect.grow(-1.0))
	var edge_w: float = maxf(2.0, w * 0.055)
	draw_colored_polygon(_shield_points(rect.grow(-1.0)), Color(0.05, 0.04, 0.03))
	_shaded(_shield_points(rect.grow(-edge_w * 0.5)), secondary, 0.25, 0.25)
	_shaded(_shield_points(rect.grow(-edge_w * 1.6)), primary, 0.18, 0.35)
	var closed: PackedVector2Array = outer.duplicate()
	closed.append(outer[0])
	draw_polyline(closed, Color(0.05, 0.04, 0.03), maxf(1.5, w * 0.02), true)
	_eo = rect.position + Vector2(w * 0.19, h * 0.18)
	_es = w * 0.62 / 100.0
	_draw_emblem()

func _draw_banner() -> void:
	var s: Vector2 = size
	var w: float = minf(s.x, s.y * 0.55)
	var h: float = w / 0.55
	var x0: float = (s.x - w) * 0.5
	var y0: float = (s.y - h) * 0.5
	# pole
	var pole_y: float = y0 + h * 0.03
	draw_line(Vector2(x0 - w * 0.12, pole_y), Vector2(x0 + w * 1.12, pole_y), Color(0.36, 0.24, 0.13), maxf(4.0, w * 0.06), true)
	draw_circle(Vector2(x0 - w * 0.12, pole_y), maxf(4.0, w * 0.05), UiStyle.GOLD)
	draw_circle(Vector2(x0 + w * 1.12, pole_y), maxf(4.0, w * 0.05), UiStyle.GOLD)
	var top: float = pole_y + w * 0.03
	var cloth := PackedVector2Array([
		Vector2(x0, top), Vector2(x0 + w, top), Vector2(x0 + w, y0 + h),
		Vector2(x0 + w * 0.5, y0 + h * 0.86), Vector2(x0, y0 + h)])
	_shaded(cloth, primary, 0.15, 0.4)
	# secondary bands along the edges and a chief stripe
	var band: float = w * 0.07
	draw_rect(Rect2(x0, top, band, h * 0.8), Color(secondary, 0.9))
	draw_rect(Rect2(x0 + w - band, top, band, h * 0.8), Color(secondary, 0.9))
	draw_rect(Rect2(x0, top, w, band * 1.4), Color(secondary, 0.95))
	# cloth folds
	for i: int in 3:
		var fx: float = x0 + w * (0.3 + 0.2 * float(i))
		draw_line(Vector2(fx, top + band * 1.6), Vector2(fx, y0 + h * 0.84), Color(0, 0, 0, 0.07), w * 0.05)
	var outline: PackedVector2Array = cloth.duplicate()
	outline.append(cloth[0])
	draw_polyline(outline, Color(0.05, 0.04, 0.03, 0.9), maxf(1.5, w * 0.02), true)
	_eo = Vector2(x0 + w * 0.16, top + h * 0.22)
	_es = w * 0.68 / 100.0
	_draw_emblem()

# ----------------------------------------------------------------- emblems
func _p(x: float, y: float) -> Vector2:
	var v := Vector2(x, y)
	if _rot != 0.0:
		v = (v - Vector2(50, 50)).rotated(_rot) + Vector2(50, 50)
	return _eo + v * _es

func _poly(coords: Array[float], c: Color) -> void:
	var pts := PackedVector2Array()
	for i: int in range(0, coords.size() - 1, 2):
		pts.append(_p(coords[i], coords[i + 1]))
	draw_colored_polygon(pts, c)

func _circ(x: float, y: float, r: float, c: Color) -> void:
	draw_circle(_p(x, y), r * _es, c)

func _rect(x: float, y: float, w: float, h: float, c: Color) -> void:
	_poly([x, y, x + w, y, x + w, y + h, x, y + h], c)

func _line(coords: Array[float], width: float, c: Color) -> void:
	var pts := PackedVector2Array()
	for i: int in range(0, coords.size() - 1, 2):
		pts.append(_p(coords[i], coords[i + 1]))
	draw_polyline(pts, c, width * _es, true)
	for p: Vector2 in pts:
		draw_circle(p, width * _es * 0.5, c)

func _draw_emblem() -> void:
	var c: Color = secondary
	var hole: Color = primary.darkened(0.2)
	_rot = 0.0
	match emblem:
		"tower":
			_rect(28, 30, 44, 12, c)
			for mx: float in [28.0, 45.0, 62.0]:
				_rect(mx, 18, 10, 13, c)
			_rect(33, 40, 34, 52, c)
			_poly([43, 92, 43, 76, 46, 71, 50, 69, 54, 71, 57, 76, 57, 92], hole)
			_rect(47.5, 50, 5, 11, hole)
		"crown":
			_poly([18, 66, 18, 34, 34, 52, 50, 26, 66, 52, 82, 34, 82, 66], c)
			_rect(16, 64, 68, 16, c)
			_circ(18, 30, 6, c)
			_circ(50, 21, 6, c)
			_circ(82, 30, 6, c)
			for gx: float in [30.0, 50.0, 70.0]:
				_circ(gx, 72, 3.6, hole)
		"sun":
			for i: int in 16:
				var a: float = TAU * float(i) / 16.0
				var outer: float = 44.0 if i % 2 == 0 else 36.0
				var half: float = 0.17
				var p1 := Vector2(50, 52) + Vector2.from_angle(a - half) * 22.0
				var p2 := Vector2(50, 52) + Vector2.from_angle(a) * outer
				var p3 := Vector2(50, 52) + Vector2.from_angle(a + half) * 22.0
				_poly([p1.x, p1.y, p2.x, p2.y, p3.x, p3.y], c)
			_circ(50, 52, 24, c)
			_circ(50, 52, 17, hole)
			_circ(50, 52, 13, c)
		"key":
			_rot = -PI / 4.0
			_circ(26, 50, 17, c)
			_circ(26, 50, 8, hole)
			_rect(40, 45, 50, 10, c)
			_rect(70, 55, 7, 13, c)
			_rect(82, 55, 8, 17, c)
			_rot = 0.0
		"tree":
			_poly([45, 60, 55, 60, 58, 88, 66, 94, 34, 94, 42, 88], c)
			_circ(50, 30, 19, c)
			_circ(32, 44, 16, c)
			_circ(68, 44, 16, c)
			_circ(50, 50, 17, c)
			_circ(38, 26, 11, c)
			_circ(62, 26, 11, c)
		"rose":
			for i: int in 5:
				var a: float = TAU * float(i) / 5.0 - PI / 2.0
				var bp := Vector2(50, 52) + Vector2.from_angle(a + TAU / 10.0) * 30.0
				var b1 := Vector2(50, 52) + Vector2.from_angle(a + TAU / 10.0 - 0.18) * 18.0
				var b2 := Vector2(50, 52) + Vector2.from_angle(a + TAU / 10.0 + 0.18) * 18.0
				_poly([b1.x, b1.y, bp.x, bp.y, b2.x, b2.y], Color(0.25, 0.45, 0.2) if c.get_luminance() > 0.3 else c.darkened(0.3))
			for i: int in 5:
				var a2: float = TAU * float(i) / 5.0 - PI / 2.0
				var pp := Vector2(50, 52) + Vector2.from_angle(a2) * 17.0
				_circ(pp.x, pp.y, 15, c)
			_circ(50, 52, 13, hole)
			_circ(50, 52, 8, Color(0.92, 0.75, 0.3))
		"raven":
			# a raven standing, head raised, heavy hooked beak, fanned tail
			_poly([10, 34, 22, 27, 28, 20, 36, 16, 44, 18, 50, 26, 54, 34, 66, 42, 80, 54, 92, 70, 98, 82, 86, 78, 90, 88, 76, 80, 62, 74, 50, 70, 40, 60, 34, 48, 30, 40, 22, 38], c)
			_poly([10, 34, 22, 27, 24, 34, 18, 37], c.darkened(0.2))
			_poly([50, 38, 68, 48, 84, 66, 70, 66, 56, 56], c.darkened(0.25))
			_line([48, 70, 44, 90, 36, 94], 3.5, c)
			_line([58, 73, 58, 90, 50, 94], 3.5, c)
			_circ(36, 24, 2.8, hole)
		"wolf":
			_poly([6, 54, 12, 47, 30, 42, 38, 30, 42, 8, 52, 24, 58, 12, 64, 30, 76, 38, 88, 60, 92, 94, 58, 94, 50, 76, 36, 68, 22, 64, 10, 60], c)
			_poly([10, 60, 22, 64, 30, 66, 20, 58], c.darkened(0.3))
			_circ(36, 38, 3, hole)
		"stag":
			# antlers
			_line([44, 46, 36, 30, 30, 10], 5.0, c)
			_line([36, 30, 20, 26, 12, 14], 4.5, c)
			_line([33, 20, 40, 8], 4.0, c)
			_line([56, 46, 64, 30, 70, 10], 5.0, c)
			_line([64, 30, 80, 26, 88, 14], 4.5, c)
			_line([67, 20, 60, 8], 4.0, c)
			# ears
			_poly([42, 50, 24, 44, 30, 54, 40, 58], c)
			_poly([58, 50, 76, 44, 70, 54, 60, 58], c)
			# head
			_poly([38, 46, 62, 46, 64, 58, 58, 78, 54, 92, 46, 92, 42, 78, 36, 58], c)
			_circ(43, 60, 2.6, hole)
			_circ(57, 60, 2.6, hole)
			_circ(50, 89, 3.5, hole)
		"boar":
			_poly([4, 60, 10, 50, 24, 44, 34, 34, 42, 30, 46, 16, 54, 30, 70, 28, 84, 34, 94, 46, 94, 64, 88, 70, 88, 88, 78, 88, 76, 72, 50, 72, 46, 88, 36, 88, 34, 70, 22, 66, 10, 66], c)
			for i: int in 6:
				var bx: float = 52.0 + float(i) * 6.5
				var by: float = 29.0 + float(i) * 1.4
				_poly([bx - 3.5, by + 2, bx + 1, by - 8, bx + 4, by + 3], c)
			_poly([14, 62, 24, 54, 20, 63], UiStyle.INK if c.get_luminance() < 0.6 else hole)
			_circ(28, 47, 2.8, hole)
		_:
			_circ(50, 50, 22, c)
