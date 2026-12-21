class_name TabStrip
extends HBoxContainer
## [L1]  Council   Generals   Court   ...  [R1]  - not focusable; the screen
## switches tabs on L1/R1 (tab_prev / tab_next).

var tabs: PackedStringArray = []
var current: int = 0:
	set(v):
		current = v
		_refresh()
var _labels: Array[Label] = []

func _init(names: PackedStringArray = []) -> void:
	add_theme_constant_override(&"separation", 26)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	tabs = names
	add_child(ButtonGlyph.new(&"l1", 36.0))
	for n: String in tabs:
		var l := UiStyle.label(n, &"", UiStyle.INK_DIM, 30)
		l.add_theme_font_override(&"font", UiStyle.FONT_BOLD)
		add_child(l)
		_labels.append(l)
	add_child(ButtonGlyph.new(&"r1", 36.0))
	_refresh()

func _refresh() -> void:
	for i: int in _labels.size():
		var on: bool = i == current
		var l: Label = _labels[i]
		l.add_theme_color_override(&"font_color", UiStyle.GOLD_BRIGHT if on else UiStyle.INK_FAINT)
		l.add_theme_font_size_override(&"font_size", 34 if on else 30)
	queue_redraw()

func _draw() -> void:
	if current < 0 or current >= _labels.size():
		return
	var l: Label = _labels[current]
	var r: Rect2 = l.get_rect()
	draw_rect(Rect2(r.position.x, r.end.y + 2, r.size.x, 4), UiStyle.GOLD_BRIGHT)

func _notification(what: int) -> void:
	if what == NOTIFICATION_SORT_CHILDREN:
		queue_redraw()
