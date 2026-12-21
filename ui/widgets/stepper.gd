class_name Stepper
extends Button
## A focusable "‹ value ›" selector. D-pad left/right cycles values; Cross
## also steps forward. Emits `changed(index)`.

signal changed(index: int)

var caption: String = ""
var values: Array = []
var labels: PackedStringArray = []
var index: int = 0:
	set(v):
		index = v
		_refresh()

func _init(cap: String = "", vals: Array = [], labs: PackedStringArray = [], start: int = 0) -> void:
	caption = cap
	values = vals
	labels = labs
	index = start
	alignment = HORIZONTAL_ALIGNMENT_LEFT
	custom_minimum_size = Vector2(0, 72)
	pressed.connect(_step.bind(1))

func value() -> Variant:
	return values[index] if index >= 0 and index < values.size() else null

func _refresh() -> void:
	var lab: String = labels[index] if index < labels.size() else str(value())
	text = "%s     \u2039  %s  \u203a" % [caption, lab]

func _gui_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_left", true, true):
		accept_event()
		_step(-1)
	elif event.is_action_pressed(&"ui_right", true, true):
		accept_event()
		_step(1)

func _step(d: int) -> void:
	if values.is_empty():
		return
	index = wrapi(index + d, 0, values.size())
	AudioDirector.ui(&"move")
	changed.emit(index)
