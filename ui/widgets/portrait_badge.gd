class_name PortraitBadge
extends Control
## Round medallion with a character's initials, ringed by a role colour.

var initials: String = "?":
	set(v):
		initials = v
		queue_redraw()
var ring: Color = UiStyle.GOLD:
	set(v):
		ring = v
		queue_redraw()
var fill: Color = Color(0.20, 0.15, 0.11):
	set(v):
		fill = v
		queue_redraw()
var ink: Color = UiStyle.INK

func _init(full_name: String = "", px: float = 72.0, ring_color: Color = UiStyle.GOLD) -> void:
	initials = UiStyle.initials(full_name)
	ring = ring_color
	custom_minimum_size = Vector2(px, px)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_vertical = Control.SIZE_SHRINK_CENTER

static func role_color(role: String) -> Color:
	match role:
		"general":
			return Color(0.80, 0.36, 0.30)
		"councillor":
			return UiStyle.GOLD
		"heir", "ruler":
			return Color(0.95, 0.85, 0.55)
		"noble":
			return Color(0.55, 0.66, 0.90)
	return Color(0.6, 0.56, 0.5)

func _draw() -> void:
	var r: float = minf(size.x, size.y) * 0.5
	var c: Vector2 = size * 0.5
	draw_circle(c, r, Color(0.03, 0.02, 0.02))
	draw_circle(c, r * 0.9, fill)
	draw_circle(c + Vector2(0, -r * 0.2), r * 0.6, Color(fill.lightened(0.08), 0.6))
	draw_arc(c, r * 0.9, 0.0, TAU, 48, ring, maxf(2.0, r * 0.1), true)
	var font: Font = UiStyle.FONT_HEAD
	var fs: int = int(r * 0.78)
	var w: float = font.get_string_size(initials, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var asc: float = font.get_ascent(fs)
	var desc: float = font.get_descent(fs)
	draw_string(font, Vector2(c.x - w * 0.5, c.y + (asc - desc) * 0.5), initials, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, ink)
