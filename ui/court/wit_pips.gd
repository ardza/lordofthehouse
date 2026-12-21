class_name WitPips
extends HBoxContainer
## Royal Wit as a row of little crowns: filled = available.

var _pips: Array[Control] = []

func _init(have: int = 0, cap: int = 3, px: float = 34.0) -> void:
	add_theme_constant_override(&"separation", 6)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	for i: int in maxi(cap, 1):
		var p := Pip.new()
		p.filled = i < have
		p.custom_minimum_size = Vector2(px, px * 0.8)
		add_child(p)
		_pips.append(p)

class Pip:
	extends Control
	var filled: bool = false

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y
		var pts := PackedVector2Array([
			Vector2(w * 0.08, h * 0.9), Vector2(w * 0.08, h * 0.3), Vector2(w * 0.3, h * 0.6),
			Vector2(w * 0.5, h * 0.12), Vector2(w * 0.7, h * 0.6), Vector2(w * 0.92, h * 0.3),
			Vector2(w * 0.92, h * 0.9)])
		if filled:
			draw_colored_polygon(pts, UiStyle.GOLD_BRIGHT)
			draw_rect(Rect2(w * 0.08, h * 0.74, w * 0.84, h * 0.16), UiStyle.GOLD.darkened(0.2))
		var outline := pts.duplicate()
		outline.append(pts[0])
		draw_polyline(outline, UiStyle.GOLD if filled else UiStyle.INK_FAINT, 2.0, true)
