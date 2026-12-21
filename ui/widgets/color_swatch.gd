class_name ColorSwatch
extends Control
## Focusable heraldic colour chip. Focus = preview; `selected` draws a ring.

signal chosen(index: int)

var color: Color = Color.WHITE
var index: int = 0
var selected: bool = false:
	set(v):
		selected = v
		queue_redraw()

func _init(c: Color = Color.WHITE, i: int = 0) -> void:
	color = c
	index = i
	custom_minimum_size = Vector2(72, 72)
	focus_mode = Control.FOCUS_ALL
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_entered.connect(queue_redraw)
	focus_exited.connect(queue_redraw)

func _gui_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_accept", false, true):
		accept_event()
		chosen.emit(index)
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		accept_event()
		grab_focus()
		chosen.emit(index)

func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size).grow(-8.0)
	var sb := UiStyle.box(color, Color(0.02, 0.02, 0.02), 3, 10, 0)
	draw_style_box(sb, r)
	draw_rect(Rect2(r.position + Vector2(6, 6), Vector2(r.size.x - 12, r.size.y * 0.25)), Color(1, 1, 1, 0.12))
	if selected:
		var mark: Color = Color.WHITE if color.get_luminance() < 0.6 else Color(0.08, 0.06, 0.05)
		var c: Vector2 = r.get_center()
		draw_polyline(PackedVector2Array([c + Vector2(-12, 0), c + Vector2(-3, 10), c + Vector2(13, -10)]), mark, 5.0, true)
	if has_focus():
		var f := StyleBoxFlat.new()
		f.draw_center = false
		f.border_color = UiStyle.GOLD_BRIGHT
		f.set_border_width_all(4)
		f.set_corner_radius_all(14)
		f.anti_aliasing = true
		draw_style_box(f, Rect2(Vector2.ZERO, size).grow(-1.0))
