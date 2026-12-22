extends Control
## Title screen: Continue, New Campaign, Tutorial, Load, Settings, Quit.

var _buttons: Array[Control] = []
var _menu: VBoxContainer
var _title: Label

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(MenuBackdrop.new())
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override(&"margin_left", 150)
	margin.add_theme_constant_override(&"margin_top", 120)
	margin.add_theme_constant_override(&"margin_bottom", 64)
	margin.add_theme_constant_override(&"margin_right", 80)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(margin)
	var col := UiStyle.vbox(8)
	margin.add_child(col)
	_title = UiStyle.label("Lord of the House", &"HeadingXL")
	_title.add_theme_font_size_override(&"font_size", 100)
	_title.add_theme_constant_override(&"outline_size", 10)
	_title.add_theme_color_override(&"font_color", Color(0.93, 0.76, 0.40))
	col.add_child(_title)
	var tag := UiStyle.label("Rule the realm. Mind the court. Keep your head.", &"", UiStyle.INK_DIM, 32)
	col.add_child(tag)
	col.add_child(UiStyle.spacer(70))
	_menu = UiStyle.vbox(10)
	_menu.custom_minimum_size.x = 560
	_menu.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	col.add_child(_menu)
	if SaveSystem.has_any_save():
		_add("Continue", _on_continue)
	_add("New Campaign", _on_new)
	_add("Play the Tutorial", _on_tutorial)
	_add("Load Game", _on_load)
	_add("Settings", _on_settings)
	_add("Quit", _on_quit)
	FocusUtil.wire_vertical(_buttons, true)
	col.add_child(UiStyle.spacer(0, 0, true))
	var foot := ButtonPrompt.footer([[&"dpad_ud", "Choose"], [&"cross", "Select"]], BoxContainer.ALIGNMENT_BEGIN)
	col.add_child(foot)
	AudioDirector.play_music(&"menu")
	AudioDirector.set_ambience(&"wind")
	UiStyle.fade_in(col, 0.6, Vector2(0, 0))
	FocusUtil.focus_deferred(_buttons[0])

func _add(text: String, cb: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(560, 78)
	b.add_theme_font_size_override(&"font_size", 38)
	b.add_theme_stylebox_override(&"normal", UiStyle.box(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, 8, 28, 10))
	var hov := UiStyle.box(Color(0.30, 0.20, 0.10, 0.55), Color(0, 0, 0, 0), 0, 8, 28, 10)
	hov.border_width_left = 6
	hov.border_color = UiStyle.GOLD_BRIGHT
	b.add_theme_stylebox_override(&"hover", hov)
	b.add_theme_stylebox_override(&"pressed", hov)
	b.add_theme_stylebox_override(&"focus", _menu_focus())
	b.add_theme_color_override(&"font_focus_color", UiStyle.GOLD_BRIGHT)
	b.add_theme_color_override(&"font_hover_color", UiStyle.GOLD_BRIGHT)
	b.pressed.connect(cb)
	_menu.add_child(b)
	_buttons.append(b)

func _menu_focus() -> StyleBoxFlat:
	var s := UiStyle.box(Color(0.32, 0.21, 0.10, 0.6), UiStyle.GOLD_BRIGHT, 0, 8, 28, 10)
	s.border_width_left = 8
	s.draw_center = true
	return s

func _process(_d: float) -> void:
	if Overlays.is_open():
		return
	var fo: Control = get_viewport().gui_get_focus_owner()
	if fo == null or not is_ancestor_of(fo):
		_buttons[0].grab_focus()

func _on_continue() -> void:
	AudioDirector.ui(&"confirm")
	var best: String = ""
	var best_t: float = -1.0
	for d: Dictionary in SaveSystem.list_slots():
		if not bool(d.get("exists", false)):
			continue
		var t: Variant = d.get("saved_at", 0)
		var tv: float = float(t) if (t is int or t is float) else 0.0
		if best == "" or tv > best_t:
			best = UiStyle.s(d, "slot")
			best_t = tv
	if best == "" or not SaveSystem.load_from(best):
		Overlays.toast("That save could not be loaded.", &"bad")

func _on_new() -> void:
	AudioDirector.ui(&"confirm")
	if TutorialDirector.should_offer():
		# First campaign: offer the guided tutorial once.
		TutorialDirector.mark_offered()
		Overlays.open(&"confirm", {"title": "Would you like to be guided?",
			"text": "Your Steward can walk you through the map, your city, the court and war, in a practice realm. You can leave at any time.",
			"confirm_label": "Guide Me", "cancel_label": "No, Found My House",
			"on_confirm": TutorialDirector.start.bind(""),
			"on_cancel": SceneRouter.goto.bind(&"campaign_start")})
		return
	SceneRouter.goto(&"campaign_start")

func _on_tutorial() -> void:
	AudioDirector.ui(&"confirm")
	if TutorialDirector.resume_chapter == "" and TutorialDirector.completed.is_empty():
		TutorialDirector.start("")
	else:
		TutorialDirector.open_menu()

func _on_load() -> void:
	AudioDirector.ui(&"confirm")
	Overlays.open(&"save_load", {"mode": "load"})

func _on_settings() -> void:
	AudioDirector.ui(&"confirm")
	Overlays.open(&"settings")

func _on_quit() -> void:
	Overlays.open(&"confirm", {"title": "Leave the realm?", "text": "Quit to the desktop?", "confirm_label": "Quit",
		"on_confirm": func() -> void: get_tree().quit()})
