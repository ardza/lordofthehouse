class_name UiBar
extends Control
## Chunky value bar (0..100). With `versus` set it draws a two-sided bar:
## `value` fills from the left in `fill`, `versus` from the right in `versus_fill`.

var value: float = 50.0:
	set(v):
		value = clampf(v, 0.0, 100.0)
		queue_redraw()
var fill: Color = UiStyle.GOLD:
	set(v):
		fill = v
		queue_redraw()
var versus: float = -1.0:
	set(v):
		versus = v
		queue_redraw()
var versus_fill: Color = UiStyle.BAD
## Colour the fill by value (red low, gold mid, green high).
var graded: bool = false:
	set(v):
		graded = v
		queue_redraw()

func _init(px_height: float = 26.0) -> void:
	custom_minimum_size = Vector2(160, px_height)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mouse_filter = Control.MOUSE_FILTER_IGNORE

static func grade(v: float) -> Color:
	if v < 30.0:
		return UiStyle.BAD
	if v < 60.0:
		return UiStyle.GOLD
	return UiStyle.GOOD

func _draw() -> void:
	var rect := Rect2(Vector2.ZERO, size)
	var rad: int = int(size.y * 0.5)
	var bg := UiStyle.box(Color(0.05, 0.04, 0.04, 0.95), UiStyle.PANEL_EDGE, 2, rad, 0)
	draw_style_box(bg, rect)
	var inner: Rect2 = rect.grow(-3.0)
	var c: Color = UiBar.grade(value) if graded else fill
	if value > 0.5:
		var w: float = inner.size.x * value / 100.0
		var sb := UiStyle.box(c, Color(0, 0, 0, 0), 0, maxi(rad - 3, 2), 0)
		draw_style_box(sb, Rect2(inner.position, Vector2(maxf(w, inner.size.y), inner.size.y)))
		draw_rect(Rect2(inner.position + Vector2(inner.size.y * 0.4, 1), Vector2(maxf(w - inner.size.y * 0.8, 0.0), inner.size.y * 0.3)), Color(1, 1, 1, 0.16))
	if versus > 0.5:
		var vw: float = inner.size.x * clampf(versus, 0.0, 100.0) / 100.0
		var sb2 := UiStyle.box(versus_fill, Color(0, 0, 0, 0), 0, maxi(rad - 3, 2), 0)
		draw_style_box(sb2, Rect2(Vector2(inner.end.x - maxf(vw, inner.size.y), inner.position.y), Vector2(maxf(vw, inner.size.y), inner.size.y)))
	# quarter ticks
	for i: int in [1, 2, 3]:
		var x: float = inner.position.x + inner.size.x * float(i) / 4.0
		draw_line(Vector2(x, inner.position.y + 2), Vector2(x, inner.end.y - 2), Color(0, 0, 0, 0.35), 2.0)

## Label + bar + number in one row.
static func row(caption: String, v: float, color: Color = UiStyle.GOLD, graded_fill: bool = false, caption_w: float = 170.0) -> HBoxContainer:
	var h := UiStyle.hbox(18)
	var l := UiStyle.label(caption, &"", UiStyle.INK_DIM, UiStyle.SIZE_SMALL)
	l.custom_minimum_size.x = caption_w
	h.add_child(l)
	var b := UiBar.new(26.0)
	b.fill = color
	b.graded = graded_fill
	b.value = v
	h.add_child(b)
	var n := UiStyle.bold(str(roundi(v)), UiStyle.INK, 30)
	n.custom_minimum_size.x = 56
	n.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	h.add_child(n)
	return h
