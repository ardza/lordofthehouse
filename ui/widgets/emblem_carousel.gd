class_name EmblemCarousel
extends PanelContainer
## Focusable row of all emblems; d-pad left/right picks one.

signal changed(emblem: String)

var index: int = 0
var _badges: Array[SigilBadge] = []
var _name: Label
var _row: HBoxContainer

func _init() -> void:
	focus_mode = Control.FOCUS_ALL
	mouse_filter = Control.MOUSE_FILTER_STOP
	var v := UiStyle.vbox(6)
	add_child(v)
	_row = UiStyle.hbox(6)
	v.add_child(_row)
	_row.add_child(ButtonGlyph.new(&"dpad_lr", 40.0))
	for e: String in SigilBadge.EMBLEMS:
		var b := SigilBadge.new()
		b.emblem = e
		b.custom_minimum_size = Vector2(92, 106)
		_row.add_child(b)
		_badges.append(b)
	focus_entered.connect(_restyle)
	focus_exited.connect(_restyle)
	_restyle()

func set_compact(on: bool) -> void:
	for b: SigilBadge in _badges:
		b.custom_minimum_size = Vector2(66, 76) if on else Vector2(92, 106)

func set_colors(p: Color, s: Color) -> void:
	for b: SigilBadge in _badges:
		b.primary = p
		b.secondary = s

func set_emblem(e: String) -> void:
	index = maxi(0, SigilBadge.EMBLEMS.find(e))
	_restyle()

func emblem() -> String:
	return SigilBadge.EMBLEMS[index]

func _gui_input(event: InputEvent) -> void:
	var d: int = 0
	if event.is_action_pressed(&"ui_left", true, true):
		d = -1
	elif event.is_action_pressed(&"ui_right", true, true):
		d = 1
	if d != 0:
		accept_event()
		index = wrapi(index + d, 0, SigilBadge.EMBLEMS.size())
		AudioDirector.ui(&"move")
		Haptics.pulse(&"tick")
		_restyle()
		changed.emit(emblem())

func _restyle() -> void:
	var f: bool = has_focus()
	add_theme_stylebox_override(&"panel", UiStyle.box(UiStyle.CARD_FOCUS if f else UiStyle.CARD, UiStyle.GOLD_BRIGHT if f else UiStyle.PANEL_EDGE, 4 if f else 1, 12, 16, 10))
	for i: int in _badges.size():
		var b: SigilBadge = _badges[i]
		var on: bool = i == index
		b.modulate = Color.WHITE if on else Color(1, 1, 1, 0.55)
		b.scale = Vector2.ONE
	queue_redraw()

func _draw() -> void:
	if index < 0 or index >= _badges.size():
		return
	var b: SigilBadge = _badges[index]
	var r := Rect2(b.global_position - global_position, b.size).grow(4.0)
	draw_rect(Rect2(r.position.x, r.end.y + 2, r.size.x, 5), UiStyle.GOLD_BRIGHT)

func _notification(what: int) -> void:
	if what == NOTIFICATION_SORT_CHILDREN:
		queue_redraw()
