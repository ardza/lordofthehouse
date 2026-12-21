extends OverlayBase
## Short yes/no question. args: text, title, confirm_label, cancel_label,
## on_confirm: Callable, on_cancel: Callable, danger: bool.
## Cross confirms (Confirm is focused), Circle cancels.

var _yes: Button
var _no: Button

func build() -> void:
	max_size = Vector2(1000, 440)
	var danger: bool = bool(args.get("danger", false))
	set_title(UiStyle.s(args, "title", "Are you sure?"))
	var text := UiStyle.para(UiStyle.s(args, "text", "Are you sure?"), UiStyle.INK, 32)
	text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	body.add_child(text)
	var row := UiStyle.hbox(30)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	body.add_child(row)
	_yes = Button.new()
	_yes.text = UiStyle.s(args, "confirm_label", "Confirm")
	_yes.custom_minimum_size = Vector2(300, 76)
	if danger:
		_yes.add_theme_color_override(&"font_color", UiStyle.BAD)
		_yes.add_theme_color_override(&"font_focus_color", Color(1, 0.7, 0.65))
	row.add_child(_yes)
	_no = Button.new()
	_no.text = UiStyle.s(args, "cancel_label", "Cancel")
	_no.custom_minimum_size = Vector2(300, 76)
	row.add_child(_no)
	FocusUtil.wire_horizontal([_yes, _no] as Array[Control])
	_yes.pressed.connect(_on_yes)
	_no.pressed.connect(_on_no)
	set_footer([[&"cross", "Select"], [&"circle", "Cancel"]])

func default_focus() -> Control:
	return _yes

func handle_back() -> bool:
	_on_no()
	return true

func _on_yes() -> void:
	AudioDirector.ui(&"confirm")
	var cb: Variant = args.get("on_confirm", null)
	close()
	if cb is Callable and (cb as Callable).is_valid():
		(cb as Callable).call()

func _on_no() -> void:
	AudioDirector.ui(&"back")
	var cb: Variant = args.get("on_cancel", null)
	close()
	if cb is Callable and (cb as Callable).is_valid():
		(cb as Callable).call()
