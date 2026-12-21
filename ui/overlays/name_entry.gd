extends OverlayBase
## Name something with the controller letter wheel (castles, fiefs...).
## args: {title, subtitle, prefix ("" none), text (start), suggestions: [String],
##        confirm_label, on_confirm: Callable(text)}
## Cross types, Circle deletes (closes when empty), Triangle suggests a name,
## L1/R1 jump rows, Options confirms. Keyboard letters type directly.

var _wheel: LetterWheel
var _sugg: Array[String] = []
var _si: int = -1

func build() -> void:
	max_size = Vector2(1320, 820)
	set_title(UiStyle.s(args, "title", "Choose a Name"), UiStyle.s(args, "subtitle"))
	for s: Variant in UiStyle.arr(args, "suggestions"):
		if str(s) != "":
			_sugg.append(str(s))
	_wheel = (load("res://ui/widgets/letter_wheel.tscn") as PackedScene).instantiate() as LetterWheel
	_wheel.prefix = UiStyle.s(args, "prefix")
	_wheel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	body.add_child(_wheel)
	_wheel.set_text(UiStyle.s(args, "text"))
	_wheel.name_confirmed.connect(_confirmed)
	set_footer([[&"cross", "Type"], [&"circle", "Delete"], [&"triangle", "Suggest"], [&"options", UiStyle.s(args, "confirm_label", "Done")]])

func default_focus() -> Control:
	return _wheel._keys[0] if _wheel != null and not _wheel._keys.is_empty() else null

func text() -> String:
	return _wheel.text

func handle_back() -> bool:
	if _wheel.text == "":
		return false
	_wheel.backspace()
	return true

func on_triangle() -> bool:
	if _sugg.is_empty():
		_wheel.randomize_name()
	else:
		_si = (_si + 1) % _sugg.size()
		_wheel.set_text(_sugg[_si])
		AudioDirector.ui(&"page")
	return true

func on_menu() -> bool:
	_wheel.confirm_name()
	return true

func on_tab(dir: int) -> bool:
	_wheel.call(&"_jump_row", dir)
	return true

func _unhandled_input(event: InputEvent) -> void:
	if closing or not (event is InputEventKey):
		return
	var ke: InputEventKey = event
	if not ke.pressed or ke.echo:
		return
	var u: int = ke.unicode
	if (u >= 65 and u <= 90) or (u >= 97 and u <= 122) or u == 39 or u == 45:
		_wheel.add_char(char(u))
		get_viewport().set_input_as_handled()
	elif u == 32:
		_wheel.add_char(" ")
		get_viewport().set_input_as_handled()

func _confirmed(t: String) -> void:
	var cb: Variant = args.get("on_confirm", null)
	close()
	if cb is Callable and (cb as Callable).is_valid():
		(cb as Callable).call(t)
