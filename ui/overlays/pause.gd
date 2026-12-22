extends OverlayBase
## Pause menu: Resume, Save, Load, Royal Codex, Settings, Tutorial tips, Guided Tutorial, Quit to menu.

var _buttons: Array[Control] = []
var _tips: Button

func build() -> void:
	max_size = Vector2(820, 960)
	var house: String = UiStyle.s(Game.get_player_house(), "name")
	var styled: String = CourtApi.styled_ruler_name()
	set_title("Paused")
	if house != "" or styled != "":
		var hl := UiStyle.label(styled if styled != "" else UiStyle.house_title(house), &"", UiStyle.GOLD_BRIGHT if styled != "" else UiStyle.INK_DIM, 30)
		hl.size_flags_vertical = Control.SIZE_SHRINK_END
		header.add_child(hl)
	var date: String = Game.get_date_text()
	if date != "":
		body.add_child(UiStyle.label(date, &"", UiStyle.INK_DIM, 28))
	_add("Resume", close)
	_add("Save Game", _open.bind(&"save_load", {"mode": "save"}))
	_add("Load Game", _open.bind(&"save_load", {"mode": "load"}))
	_add("Royal Codex", _open.bind(&"codex", {}))
	_add("Settings", _open.bind(&"settings", {}))
	_tips = _add("", _toggle_tips)
	_refresh_tips()
	# Skip a step, jump to a chapter or leave (the menu lists them all).
	_add("Tutorial: Skip / Chapters / Leave" if TutorialDirector.active else "Guided Tutorial", _tutorial)
	_add("Quit to Main Menu", _quit)
	FocusUtil.wire_vertical(_buttons, true)
	set_footer([[&"cross", "Select"], [&"circle", "Resume"]])

func _add(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 76)
	b.pressed.connect(cb)
	body.add_child(b)
	_buttons.append(b)
	return b

func default_focus() -> Control:
	return _buttons[0]

func _open(k: StringName, a: Dictionary) -> void:
	AudioDirector.ui(&"confirm")
	Overlays.open(k, a)

func _refresh_tips() -> void:
	_tips.text = "Tutorial Tips: %s" % ("On" if Settings.tutorials_enabled else "Off")

func _toggle_tips() -> void:
	Settings.tutorials_enabled = not Settings.tutorials_enabled
	Settings.save_settings()
	AudioDirector.ui(&"confirm")
	_refresh_tips()

func _tutorial() -> void:
	AudioDirector.ui(&"confirm")
	close()
	TutorialDirector.open_menu.call_deferred()

func _quit() -> void:
	confirm("Return to the main menu? Unsaved progress will be lost.", _do_quit, "Quit", true)

func _do_quit() -> void:
	SceneRouter.goto(&"main_menu")
	Game.clear_campaign()
