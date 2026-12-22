class_name ButtonGlyph
extends Control
## Draws a DualSense button glyph in code (no images, no emoji).
## glyph: &"cross" &"circle" &"square" &"triangle" &"l1" &"r1" &"l2" &"r2"
##        &"options" &"create" &"lstick" &"rstick" &"l3" &"r3" &"touchpad"
##        &"dpad" &"dpad_lr" &"dpad_ud" &"dpad_up" &"dpad_down" &"dpad_left" &"dpad_right"

const C_CROSS := Color(0.55, 0.72, 1.0)
const C_CIRCLE := Color(1.0, 0.45, 0.45)
const C_SQUARE := Color(0.98, 0.58, 0.85)
const C_TRIANGLE := Color(0.38, 0.88, 0.74)
const C_BODY := Color(0.10, 0.09, 0.09, 0.95)
const C_RIM := Color(0.85, 0.82, 0.76)

var glyph: StringName = &"cross":
	set(v):
		glyph = v
		_resize()
		queue_redraw()
## Height in px; width follows the glyph shape.
var glyph_size: float = 40.0:
	set(v):
		glyph_size = v
		_resize()
		queue_redraw()

func _init(g: StringName = &"cross", px: float = 40.0) -> void:
	glyph = g
	glyph_size = px
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_vertical = Control.SIZE_SHRINK_CENTER

func _resize() -> void:
	var w: float = glyph_size
	if glyph in [&"l1", &"r1", &"l2", &"r2"]:
		w = glyph_size * 1.45
	elif glyph in [&"options", &"create"]:
		w = glyph_size * 1.1
	elif glyph == &"touchpad":
		w = glyph_size * 1.7
	custom_minimum_size = Vector2(w, glyph_size)

func _draw() -> void:
	var sz: Vector2 = size
	var h: float = minf(sz.y, glyph_size)
	var c: Vector2 = sz * 0.5
	var r: float = h * 0.5
	var lw: float = maxf(2.0, h * 0.075)
	match glyph:
		&"cross", &"circle", &"square", &"triangle":
			draw_circle(c, r, C_BODY)
			draw_arc(c, r - 1.0, 0.0, TAU, 40, C_RIM, maxf(1.5, h * 0.05), true)
			var k: float = r * 0.42
			match glyph:
				&"cross":
					draw_line(c + Vector2(-k, -k), c + Vector2(k, k), C_CROSS, lw * 1.2, true)
					draw_line(c + Vector2(-k, k), c + Vector2(k, -k), C_CROSS, lw * 1.2, true)
				&"circle":
					draw_arc(c, k * 1.05, 0.0, TAU, 32, C_CIRCLE, lw * 1.1, true)
				&"square":
					draw_rect(Rect2(c - Vector2(k, k) * 0.9, Vector2(k, k) * 1.8), C_SQUARE, false, lw * 1.05)
				&"triangle":
					var t: float = k * 1.15
					var pts := PackedVector2Array([c + Vector2(0, -t), c + Vector2(t * 0.95, t * 0.62), c + Vector2(-t * 0.95, t * 0.62), c + Vector2(0, -t)])
					draw_polyline(pts, C_TRIANGLE, lw * 1.05, true)
		&"l1", &"r1", &"l2", &"r2":
			var rect := Rect2(Vector2(1, 1), sz - Vector2(2, 2))
			var sb := StyleBoxFlat.new()
			sb.bg_color = C_BODY
			sb.border_color = C_RIM
			sb.set_border_width_all(2)
			sb.anti_aliasing = true
			if glyph in [&"l2", &"r2"]:
				sb.corner_radius_top_left = int(h * 0.45)
				sb.corner_radius_top_right = int(h * 0.45)
				sb.corner_radius_bottom_left = int(h * 0.15)
				sb.corner_radius_bottom_right = int(h * 0.15)
			else:
				sb.set_corner_radius_all(int(h * 0.22))
			draw_style_box(sb, rect)
			_text(String(glyph).to_upper(), c, h * 0.52, C_RIM)
		&"options", &"create":
			var rect2 := Rect2(Vector2(2, h * 0.14), Vector2(sz.x - 4, h * 0.72))
			var sb2 := StyleBoxFlat.new()
			sb2.bg_color = C_BODY
			sb2.border_color = C_RIM
			sb2.set_border_width_all(2)
			sb2.set_corner_radius_all(int(h * 0.36))
			sb2.anti_aliasing = true
			draw_style_box(sb2, rect2)
			if glyph == &"options":
				for i: int in 3:
					var y: float = c.y + (float(i) - 1.0) * h * 0.14
					draw_line(Vector2(c.x - h * 0.2, y), Vector2(c.x + h * 0.2, y), C_RIM, maxf(2.0, h * 0.06), true)
			else:
				for i: int in 3:
					var x: float = c.x + (float(i) - 1.0) * h * 0.13
					draw_line(Vector2(x, c.y - h * 0.18), Vector2(x - h * 0.06, c.y + h * 0.18), C_RIM, maxf(2.0, h * 0.06), true)
		&"lstick", &"rstick", &"l3", &"r3":
			draw_circle(c, r, C_BODY)
			draw_arc(c, r - 1.0, 0.0, TAU, 40, C_RIM, maxf(1.5, h * 0.05), true)
			draw_arc(c, r * 0.62, 0.0, TAU, 32, Color(C_RIM, 0.6), maxf(1.5, h * 0.04), true)
			var stick_txt: String = "L" if glyph == &"lstick" else ("R" if glyph == &"rstick" else String(glyph).to_upper())
			_text(stick_txt, c, h * (0.5 if stick_txt.length() == 1 else 0.4), C_RIM)
		&"touchpad":
			var rect3 := Rect2(Vector2(2, h * 0.12), Vector2(sz.x - 4, h * 0.76))
			var sb3 := StyleBoxFlat.new()
			sb3.bg_color = C_BODY
			sb3.border_color = C_RIM
			sb3.set_border_width_all(2)
			sb3.corner_radius_top_left = int(h * 0.12)
			sb3.corner_radius_top_right = int(h * 0.12)
			sb3.corner_radius_bottom_left = int(h * 0.34)
			sb3.corner_radius_bottom_right = int(h * 0.34)
			sb3.anti_aliasing = true
			draw_style_box(sb3, rect3)
			draw_circle(c, h * 0.08, C_RIM)
		&"dpad", &"dpad_lr", &"dpad_ud", &"dpad_up", &"dpad_down", &"dpad_left", &"dpad_right":
			var a: float = r * 0.36
			var hot_lr: bool = glyph in [&"dpad", &"dpad_lr"]
			var hot_ud: bool = glyph in [&"dpad", &"dpad_ud"]
			var arm_v := Rect2(c + Vector2(-a, -r), Vector2(a * 2.0, r * 2.0))
			var arm_h := Rect2(c + Vector2(-r, -a), Vector2(r * 2.0, a * 2.0))
			draw_rect(arm_v.grow(1.5), C_RIM)
			draw_rect(arm_h.grow(1.5), C_RIM)
			draw_rect(arm_v, C_BODY)
			draw_rect(arm_h, C_BODY)
			var hot := Color(1.0, 0.86, 0.5)
			if hot_lr:
				_tri(c + Vector2(-r * 0.72, 0), Vector2(-1, 0), a * 0.8, hot)
				_tri(c + Vector2(r * 0.72, 0), Vector2(1, 0), a * 0.8, hot)
			if hot_ud:
				_tri(c + Vector2(0, -r * 0.72), Vector2(0, -1), a * 0.8, hot)
				_tri(c + Vector2(0, r * 0.72), Vector2(0, 1), a * 0.8, hot)
			var one: Dictionary = {&"dpad_up": Vector2(0, -1), &"dpad_down": Vector2(0, 1), &"dpad_left": Vector2(-1, 0), &"dpad_right": Vector2(1, 0)}
			if one.has(glyph):
				var dv: Vector2 = one[glyph]
				_tri(c + dv * r * 0.72, dv, a * 0.95, hot)

func _tri(tip: Vector2, dir: Vector2, s: float, color: Color) -> void:
	var side := Vector2(-dir.y, dir.x)
	var base: Vector2 = tip - dir * s
	draw_colored_polygon(PackedVector2Array([tip, base + side * s * 0.8, base - side * s * 0.8]), color)

func _text(t: String, center: Vector2, px: float, color: Color) -> void:
	var font: Font = UiStyle.FONT_BOLD
	var fs: int = int(px)
	var w: float = font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var asc: float = font.get_ascent(fs)
	var desc: float = font.get_descent(fs)
	draw_string(font, Vector2(center.x - w * 0.5, center.y + (asc - desc) * 0.5), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, color)
