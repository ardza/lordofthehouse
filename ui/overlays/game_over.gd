extends OverlayBase
## The end (game_over) or the triumph (victory: key &"victory" or args.victory).
## args: reason, text, title. Circle does nothing on defeat; closes a victory.

var _load: Button
var _menu: Button
var _victory: bool = false

func build() -> void:
	max_size = Vector2(1180, 720)
	_victory = key == &"victory" or bool(args.get("victory", false))
	if _victory:
		_build_victory()
		return
	header.alignment = BoxContainer.ALIGNMENT_CENTER
	var title := UiStyle.label(UiStyle.s(args, "title", "Your House Has Fallen"), &"HeadingXL")
	title.add_theme_color_override(&"font_color", Color(0.90, 0.30, 0.26))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	header.add_child(title)
	var reason: String = UiStyle.s(args, "reason")
	if reason != "":
		var r := UiStyle.label(UiStyle.humanize(reason).to_upper(), &"", UiStyle.GOLD, 30)
		r.add_theme_font_override(&"font", UiStyle.FONT_HEAD)
		r.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		body.add_child(r)
	var t := UiStyle.para(UiStyle.s(args, "text", "The banners are lowered. Another name will be carved over your gate."), UiStyle.INK, 34)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.size_flags_vertical = Control.SIZE_EXPAND_FILL
	t.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	body.add_child(t)
	var row := UiStyle.hbox(30)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	body.add_child(row)
	_load = Button.new()
	_load.text = "Load last save"
	_load.custom_minimum_size = Vector2(380, 80)
	_load.disabled = _latest_slot() == ""
	_load.pressed.connect(_on_load)
	row.add_child(_load)
	_menu = Button.new()
	_menu.text = "Main menu"
	_menu.custom_minimum_size = Vector2(380, 80)
	_menu.pressed.connect(_on_menu)
	row.add_child(_menu)
	if _load.disabled:
		_load.focus_mode = Control.FOCUS_NONE
		FocusUtil.wire_horizontal([_menu] as Array[Control])
	else:
		FocusUtil.wire_horizontal([_load, _menu] as Array[Control])
	set_footer([[&"cross", "Select"]])
	Haptics.pulse(&"bad")
	AudioDirector.play_music(&"defeat")

func _build_victory() -> void:
	header.alignment = BoxContainer.ALIGNMENT_CENTER
	var title := UiStyle.label(UiStyle.s(args, "title", "The Realm Is Yours"), &"HeadingXL")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	header.add_child(title)
	var house: Dictionary = Game.get_player_house()
	var row := UiStyle.hbox(30)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	body.add_child(row)
	var badge := SigilBadge.new()
	badge.custom_minimum_size = Vector2(150, 175)
	badge.set_sigil(UiStyle.dict(house, "sigil"))
	row.add_child(badge)
	var rival: String = UiStyle.s(Game.get_rival(), "house_name", "your rival")
	var t := UiStyle.para(UiStyle.s(args, "text", "%s has fallen. Their banners hang in your hall, upside down. %s rules unchallenged." % [rival, UiStyle.house_title(UiStyle.s(house, "name", "Your house"))]), UiStyle.INK, 34)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t.custom_minimum_size.x = 600
	row.add_child(t)
	body.add_child(UiStyle.spacer(0, 0, true))
	var brow := UiStyle.hbox(30)
	brow.alignment = BoxContainer.ALIGNMENT_CENTER
	body.add_child(brow)
	_load = Button.new()
	_load.text = "Keep ruling"
	_load.custom_minimum_size = Vector2(380, 80)
	_load.pressed.connect(close)
	brow.add_child(_load)
	_menu = Button.new()
	_menu.text = "Main menu"
	_menu.custom_minimum_size = Vector2(380, 80)
	_menu.pressed.connect(func() -> void: confirm("Return to the main menu? Unsaved progress will be lost.", _on_menu, "Main menu"))
	brow.add_child(_menu)
	FocusUtil.wire_horizontal([_load, _menu] as Array[Control])
	set_footer([[&"cross", "Select"], [&"circle", "Keep ruling"]])
	Haptics.pulse(&"horn")
	AudioDirector.play_music(&"victory")

func frame_style() -> StyleBox:
	var s := UiStyle.panel_style()
	if key == &"victory" or bool(args.get("victory", false)):
		s.border_color = UiStyle.GOLD_BRIGHT
		s.set_border_width_all(3)
		return s
	s.border_color = Color(0.62, 0.14, 0.12)
	s.set_border_width_all(3)
	s.bg_color = Color(0.06, 0.03, 0.03, 0.95)
	return s

func default_focus() -> Control:
	return _menu if _load.disabled else _load

func handle_back() -> bool:
	return not _victory

static func _latest_slot() -> String:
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
	return best

func _on_load() -> void:
	var slot: String = _latest_slot()
	if slot == "" or not SaveSystem.load_from(slot):
		Overlays.toast("No save could be loaded.", &"bad")

func _on_menu() -> void:
	SceneRouter.goto(&"main_menu")
	Game.clear_campaign()
