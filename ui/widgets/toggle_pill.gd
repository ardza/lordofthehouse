class_name TogglePill
extends Control
## Drawn on/off switch with a word underneath-free design: knob + label.

var on: bool = false:
	set(v):
		on = v
		queue_redraw()

func _init() -> void:
	custom_minimum_size = Vector2(92, 46)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_vertical = Control.SIZE_SHRINK_CENTER

func _draw() -> void:
	var r: Rect2 = Rect2(Vector2.ZERO, size).grow(-2.0)
	var rad: int = int(r.size.y * 0.5)
	var bg: Color = Color(0.30, 0.55, 0.24) if on else Color(0.18, 0.15, 0.13)
	draw_style_box(UiStyle.box(bg, UiStyle.GOLD if on else UiStyle.PANEL_EDGE, 2, rad, 0), r)
	var kx: float = r.end.x - r.size.y * 0.5 if on else r.position.x + r.size.y * 0.5
	draw_circle(Vector2(kx, r.get_center().y), r.size.y * 0.38, UiStyle.INK if on else UiStyle.INK_FAINT)
