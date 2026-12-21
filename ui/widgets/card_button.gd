class_name CardButton
extends PanelContainer
## A focusable card that can hold any layout (name + lines + chips) and acts
## like a Button: Cross / Enter / click emits `pressed`. Focus shows a warm
## highlight and a bright gold border. Add content to `content`.

signal pressed

var content: VBoxContainer
var disabled: bool = false:
	set(v):
		disabled = v
		_restyle()
## Visual variant: &"dark" (default) or &"parchment".
var variant: StringName = &"dark":
	set(v):
		variant = v
		_restyle()
var selected: bool = false:
	set(v):
		selected = v
		_restyle()

var _accent: Color = Color(0, 0, 0, 0)

func _init() -> void:
	focus_mode = Control.FOCUS_ALL
	mouse_filter = Control.MOUSE_FILTER_STOP
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content = VBoxContainer.new()
	content.add_theme_constant_override(&"separation", 6)
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(content)
	focus_entered.connect(_restyle)
	focus_exited.connect(_restyle)
	mouse_entered.connect(_on_mouse_entered)
	_restyle()

## Coloured stripe on the left edge (e.g. faction / kind colour).
func set_accent(c: Color) -> void:
	_accent = c
	_restyle()

func _on_mouse_entered() -> void:
	if not has_focus():
		grab_focus()

func _gui_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_accept", false, true):
		accept_event()
		_activate()
	elif event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			accept_event()
			_activate()

func _activate() -> void:
	if disabled:
		AudioDirector.ui(&"error")
		return
	pressed.emit()

func _restyle() -> void:
	var focused: bool = has_focus()
	var parch: bool = variant == &"parchment"
	var bg: Color
	var edge: Color
	var border: int = 2
	if parch:
		bg = Color(0.83, 0.75, 0.58) if not focused else Color(0.97, 0.91, 0.76)
		edge = Color(0.50, 0.36, 0.20) if not focused else UiStyle.PARCH_RED
		border = 2 if not focused else 4
	else:
		bg = UiStyle.CARD_FOCUS if focused else UiStyle.CARD
		edge = UiStyle.GOLD_BRIGHT if focused else (UiStyle.GOLD if selected else UiStyle.PANEL_EDGE)
		border = 4 if focused else (3 if selected else 1)
	if disabled:
		bg = Color(bg.r * 0.75, bg.g * 0.75, bg.b * 0.75, bg.a)
	var sb := UiStyle.box(bg, edge, border, 10, 22, 14)
	if _accent.a > 0.0:
		sb.border_width_left = 10
		sb.border_color = edge
		sb.content_margin_left = 30
	if focused:
		sb.shadow_color = Color(UiStyle.GOLD, 0.25) if not parch else Color(0, 0, 0, 0.25)
		sb.shadow_size = 10
	add_theme_stylebox_override(&"panel", sb)
	if _accent.a > 0.0 and not focused:
		sb.border_color = _accent
	modulate = Color(1, 1, 1, 0.72) if disabled else Color.WHITE
