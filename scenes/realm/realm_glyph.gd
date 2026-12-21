class_name RealmGlyph
extends Control
## Draws a DualSense button glyph (no icon font needed, crisp at any scale).
## kind: &"cross", &"circle", &"square", &"triangle", &"up", &"down",
## &"left", &"right", &"leftright", or any other StringName is drawn as a
## rounded pill with that text (e.g. &"R3", &"Create", &"Options").

const SHAPE_COLORS: Dictionary = {
	&"cross": Color(0.62, 0.72, 0.95), &"circle": Color(0.95, 0.52, 0.50),
	&"square": Color(0.92, 0.62, 0.85), &"triangle": Color(0.50, 0.88, 0.75),
}

var kind: StringName = &"cross"
var _font: Font = preload("res://assets/fonts/AlegreyaSans_800ExtraBold.ttf")

func _init(k: StringName = &"cross", size_px: float = 40.0) -> void:
	kind = k
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _is_shape() or _is_dpad():
		custom_minimum_size = Vector2(size_px, size_px)
	else:
		var w: float = _font.get_string_size(String(kind), HORIZONTAL_ALIGNMENT_LEFT, -1, int(size_px * 0.52)).x
		custom_minimum_size = Vector2(maxf(size_px, w + size_px * 0.6), size_px)

func _is_shape() -> bool:
	return SHAPE_COLORS.has(kind)

func _is_dpad() -> bool:
	return kind in [&"up", &"down", &"left", &"right", &"leftright"]

func _draw() -> void:
	var sz: Vector2 = size
	var c: Vector2 = sz * 0.5
	var r: float = minf(sz.x, sz.y) * 0.5
	var bg: Color = Color(0.05, 0.045, 0.04, 0.95)
	var rim: Color = Color(0.86, 0.68, 0.30, 0.9)
	if _is_shape():
		draw_circle(c, r, bg)
		draw_arc(c, r - 1.0, 0, TAU, 32, rim, 2.0, true)
		var col: Color = SHAPE_COLORS[kind]
		var s: float = r * 0.45
		match kind:
			&"cross":
				draw_line(c + Vector2(-s, -s), c + Vector2(s, s), col, 3.5, true)
				draw_line(c + Vector2(-s, s), c + Vector2(s, -s), col, 3.5, true)
			&"circle":
				draw_arc(c, s, 0, TAU, 24, col, 3.0, true)
			&"square":
				draw_rect(Rect2(c - Vector2(s, s) * 0.9, Vector2(s, s) * 1.8), col, false, 3.0)
			&"triangle":
				var pts: PackedVector2Array = PackedVector2Array([c + Vector2(0, -s * 1.05), c + Vector2(s, s * 0.75), c + Vector2(-s, s * 0.75), c + Vector2(0, -s * 1.05)])
				draw_polyline(pts, col, 3.0, true)
	elif _is_dpad():
		draw_rect(Rect2(Vector2.ZERO, sz), bg)
		draw_rect(Rect2(Vector2.ZERO, sz), rim, false, 2.0)
		var ink: Color = Color(0.94, 0.90, 0.80)
		var a: float = r * 0.55
		match kind:
			&"up":
				draw_colored_polygon(PackedVector2Array([c + Vector2(0, -a), c + Vector2(a, a * 0.6), c + Vector2(-a, a * 0.6)]), ink)
			&"down":
				draw_colored_polygon(PackedVector2Array([c + Vector2(0, a), c + Vector2(a, -a * 0.6), c + Vector2(-a, -a * 0.6)]), ink)
			&"left":
				draw_colored_polygon(PackedVector2Array([c + Vector2(-a, 0), c + Vector2(a * 0.6, a), c + Vector2(a * 0.6, -a)]), ink)
			&"right":
				draw_colored_polygon(PackedVector2Array([c + Vector2(a, 0), c + Vector2(-a * 0.6, a), c + Vector2(-a * 0.6, -a)]), ink)
			&"leftright":
				var b: float = a * 0.8
				draw_colored_polygon(PackedVector2Array([c + Vector2(-a * 1.1, 0), c + Vector2(-a * 0.15, b), c + Vector2(-a * 0.15, -b)]), ink)
				draw_colored_polygon(PackedVector2Array([c + Vector2(a * 1.1, 0), c + Vector2(a * 0.15, b), c + Vector2(a * 0.15, -b)]), ink)
	else:
		var box: StyleBoxFlat = StyleBoxFlat.new()
		box.bg_color = bg
		box.border_color = rim
		box.set_border_width_all(2)
		box.set_corner_radius_all(int(r))
		draw_style_box(box, Rect2(Vector2.ZERO, sz))
		var fs: int = int(sz.y * 0.52)
		var txt: String = String(kind)
		var tw: float = _font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		draw_string(_font, Vector2((sz.x - tw) * 0.5, sz.y * 0.5 + fs * 0.36), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.94, 0.90, 0.80))
