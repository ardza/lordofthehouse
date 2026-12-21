class_name SpeechBubble
extends PanelContainer
## Parchment speech bubble with a tail, pinned above a speaker's head.

var anchor: Vector2 = Vector2.ZERO   # screen point of the speaker's head
var content: VBoxContainer

func _init(speaker: String, line: String, chips: Array[Control] = []) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(480, 0)
	add_theme_stylebox_override(&"panel", UiStyle.box(Color(0.93, 0.88, 0.74, 0.97), Color(0.45, 0.32, 0.18), 3, 14, 22, 14))
	content = UiStyle.vbox(6)
	add_child(content)
	var n := UiStyle.label(speaker, &"", UiStyle.PARCH_RED, 28)
	n.add_theme_font_override(&"font", UiStyle.FONT_BOLD)
	n.add_theme_color_override(&"font_shadow_color", Color(0, 0, 0, 0))
	content.add_child(n)
	var l := UiStyle.para("\u201c" + line + "\u201d", UiStyle.PARCH_INK, 30)
	l.add_theme_color_override(&"font_shadow_color", Color(0, 0, 0, 0))
	l.max_lines_visible = 3
	content.add_child(l)
	if not chips.is_empty():
		var row := UiStyle.hbox(10)
		content.add_child(row)
		for c: Control in chips:
			row.add_child(c)

## Place the bubble so its tail points at `head` and it stays on screen.
func place(head: Vector2, bounds: Vector2) -> void:
	anchor = head
	var s: Vector2 = get_combined_minimum_size()
	size = s
	var p := Vector2(head.x - s.x * 0.5, head.y - s.y - 34.0)
	p.x = clampf(p.x, 24.0, bounds.x - s.x - 24.0)
	p.y = clampf(p.y, 120.0, bounds.y - s.y - 24.0)
	position = p
	queue_redraw()

func _draw() -> void:
	# Tail from the bubble's bottom edge toward the speaker.
	var local: Vector2 = anchor - position
	var base_x: float = clampf(local.x, 40.0, size.x - 40.0)
	var tip := Vector2(local.x, minf(local.y, size.y + 30.0))
	if tip.y <= size.y:
		return
	var pts := PackedVector2Array([Vector2(base_x - 18, size.y - 3), Vector2(base_x + 18, size.y - 3), tip])
	draw_colored_polygon(pts, Color(0.93, 0.88, 0.74, 0.97))
	draw_polyline(PackedVector2Array([pts[0], tip, pts[1]]), Color(0.45, 0.32, 0.18), 3.0, true)
