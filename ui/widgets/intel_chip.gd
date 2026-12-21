class_name IntelChip
extends PanelContainer
## "How well do we know them?" pill with a drawn eye:
## 0 Unknown (eye shut, struck through), 1 Rumoured, 2 Known, 3 Well known.

const NAMES: Array[String] = ["Unknown", "Rumoured", "Known", "Well known"]

var level: int = 0

static func level_color(lv: int) -> Color:
	match lv:
		1:
			return Color(0.95, 0.70, 0.30)
		2:
			return UiStyle.INFO
		3:
			return UiStyle.GOOD
	return UiStyle.INK_FAINT

func _init(lv: int = 0, text: String = "") -> void:
	level = clampi(lv, 0, 3)
	var c: Color = level_color(level)
	add_theme_stylebox_override(&"panel", UiStyle.box(Color(c.r * 0.2, c.g * 0.2, c.b * 0.2, 0.95), Color(c, 0.75), 2, 18, 14, 4))
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var h := UiStyle.hbox(8)
	add_child(h)
	var eye := EyeGlyph.new()
	eye.level = level
	eye.tint = c.lerp(Color.WHITE, 0.2)
	h.add_child(eye)
	var l := UiStyle.label(text if text != "" else NAMES[level], &"", c.lerp(Color.WHITE, 0.25), UiStyle.SIZE_SMALL)
	l.add_theme_font_override(&"font", UiStyle.FONT_BOLD)
	h.add_child(l)

class EyeGlyph:
	extends Control
	var level: int = 0
	var tint: Color = Color.WHITE

	func _init() -> void:
		custom_minimum_size = Vector2(34, 26)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		size_flags_vertical = Control.SIZE_SHRINK_CENTER

	func _draw() -> void:
		var c: Vector2 = size * 0.5
		var w: float = size.x * 0.46
		var h: float = size.y * 0.36 if level > 0 else size.y * 0.08
		var top := PackedVector2Array()
		var bot := PackedVector2Array()
		for i: int in 17:
			var t: float = float(i) / 16.0
			var x: float = lerpf(-w, w, t)
			var y: float = h * sin(PI * t)
			top.append(c + Vector2(x, -y))
			bot.append(c + Vector2(x, y))
		draw_polyline(top, tint, 2.5, true)
		draw_polyline(bot, tint, 2.5, true)
		if level > 0:
			draw_circle(c, h * 0.78, tint)
			draw_circle(c, h * 0.36, Color(0.05, 0.04, 0.04))
		else:
			for i2: int in 3:
				var x2: float = lerpf(-w * 0.6, w * 0.6, float(i2) / 2.0)
				draw_line(c + Vector2(x2, 2), c + Vector2(x2 - 2, 7), tint, 2.0, true)
			draw_line(c + Vector2(-w, h + 8), c + Vector2(w, -h - 8), Color(tint, 0.9), 2.5, true)
