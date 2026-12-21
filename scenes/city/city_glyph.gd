class_name CityGlyph
extends Control
## Vector-drawn DualSense button glyph (no font/icon dependency).
## kind: cross, circle, square, triangle, l1, r1, l2, r2, l3, r3, options,
##       create, dpad_up, dpad_down, dpad_left, dpad_right, dpad_lr, lstick, rstick

const COL_BG: Color = Color(0.09, 0.08, 0.08, 0.92)
const COL_EDGE: Color = Color(0.86, 0.80, 0.68, 0.9)
const COL_CROSS: Color = Color(0.55, 0.70, 0.95)
const COL_CIRCLE: Color = Color(0.93, 0.45, 0.45)
const COL_SQUARE: Color = Color(0.88, 0.55, 0.82)
const COL_TRIANGLE: Color = Color(0.40, 0.82, 0.66)
const COL_TEXT: Color = Color(0.94, 0.90, 0.80)

var kind: StringName = &"cross"
var _font: Font

func _init(k: StringName = &"cross", px: float = 40.0) -> void:
	kind = k
	var wide: bool = String(k) in ["l1", "r1", "l2", "r2", "l3", "r3", "options", "create"]
	custom_minimum_size = Vector2(px * (1.7 if wide else 1.0), px)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = load("res://assets/fonts/AlegreyaSans_800ExtraBold.ttf") as Font

func set_kind(k: StringName) -> void:
	kind = k
	queue_redraw()

func _draw() -> void:
	var s: Vector2 = size
	var c: Vector2 = s * 0.5
	var r: float = minf(s.x, s.y) * 0.5 - 1.0
	var k: String = String(kind)
	match k:
		"cross", "circle", "square", "triangle":
			draw_circle(c, r, COL_BG)
			draw_arc(c, r, 0.0, TAU, 40, COL_EDGE, 2.0, true)
			var g: float = r * 0.45
			match k:
				"cross":
					draw_line(c + Vector2(-g, -g), c + Vector2(g, g), COL_CROSS, 3.5, true)
					draw_line(c + Vector2(-g, g), c + Vector2(g, -g), COL_CROSS, 3.5, true)
				"circle":
					draw_arc(c, g, 0.0, TAU, 32, COL_CIRCLE, 3.5, true)
				"square":
					draw_rect(Rect2(c - Vector2(g, g) * 0.9, Vector2(g, g) * 1.8), COL_SQUARE, false, 3.5)
				"triangle":
					var pts: PackedVector2Array = PackedVector2Array([c + Vector2(0, -g * 1.05), c + Vector2(g, g * 0.75), c + Vector2(-g, g * 0.75), c + Vector2(0, -g * 1.05)])
					draw_polyline(pts, COL_TRIANGLE, 3.5, true)
		"dpad_up", "dpad_down", "dpad_left", "dpad_right", "dpad_lr":
			draw_circle(c, r, COL_BG)
			draw_arc(c, r, 0.0, TAU, 40, COL_EDGE, 2.0, true)
			var a: float = r * 0.28
			var l: float = r * 0.72
			var dim: Color = Color(COL_TEXT, 0.3)
			var arms: Dictionary = {"dpad_up": Vector2(0, -1), "dpad_down": Vector2(0, 1), "dpad_left": Vector2(-1, 0), "dpad_right": Vector2(1, 0)}
			for key: String in arms:
				var d: Vector2 = arms[key]
				var on: bool = key == k or (k == "dpad_lr" and (key == "dpad_left" or key == "dpad_right"))
				var rect_c: Vector2 = c + d * (l * 0.5 + a * 0.3)
				var ext: Vector2 = Vector2(a, l * 0.5) if d.x == 0.0 else Vector2(l * 0.5, a)
				draw_rect(Rect2(rect_c - ext, ext * 2.0), COL_TEXT if on else dim)
		"lstick", "rstick":
			draw_circle(c, r, COL_BG)
			draw_arc(c, r, 0.0, TAU, 40, COL_EDGE, 2.0, true)
			draw_arc(c, r * 0.55, 0.0, TAU, 32, COL_TEXT, 2.5, true)
			_text(c + Vector2(0, r * 0.05), "L" if k == "lstick" else "R", r * 0.8)
		_:
			var rect: Rect2 = Rect2(Vector2(1, 1), s - Vector2(2, 2))
			var sb: StyleBoxFlat = StyleBoxFlat.new()
			sb.bg_color = COL_BG
			sb.border_color = COL_EDGE
			sb.set_border_width_all(2)
			sb.set_corner_radius_all(int(s.y * 0.3))
			sb.anti_aliasing = true
			draw_style_box(sb, rect)
			var label: String = k.to_upper()
			if k == "options":
				label = "OPT"
			elif k == "create":
				label = "CRT"
			_text(c, label, s.y * 0.48)

func _text(center: Vector2, t: String, px: float) -> void:
	var fs: int = int(px)
	var w: float = _font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var asc: float = _font.get_ascent(fs)
	var desc: float = _font.get_descent(fs)
	draw_string(_font, center + Vector2(-w * 0.5, (asc - desc) * 0.5), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, COL_TEXT)
