extends OverlayBase
## The Docket: sealed letters laid out on the King's table.
##   Cross     Hear it in the Hall (opens &"hall")
##   Square    Delegate to a councillor (each says how they would likely rule)
##   Triangle  Set it aside (it rots if left; the sender will remember)
## Also opened by the old &"throne_room" key.

var _grid: GridContainer
var _letters: Array[Dictionary] = []
var _cards: Array[Control] = []
var _focus_id: String = ""
var _result_panel: PanelContainer
var _result: VBoxContainer
var _wit_holder: HBoxContainer

func build() -> void:
	max_size = Vector2(1640, 960)
	set_title("The Docket", "Letters awaiting the royal seal")
	header.add_child(UiStyle.spacer(0, 0, true))
	_wit_holder = UiStyle.hbox(10)
	_wit_holder.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(_wit_holder)
	var sc := UiStyle.scroller()
	body.add_child(sc)
	var pad := MarginContainer.new()
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side: String in ["left", "right", "top", "bottom"]:
		pad.add_theme_constant_override("margin_" + side, 10)
	sc.add_child(pad)
	_grid = GridContainer.new()
	_grid.columns = 2
	_grid.add_theme_constant_override(&"h_separation", 26)
	_grid.add_theme_constant_override(&"v_separation", 22)
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pad.add_child(_grid)
	_result_panel = PanelContainer.new()
	_result_panel.add_theme_stylebox_override(&"panel", UiStyle.box(Color(0.12, 0.09, 0.06, 0.95), UiStyle.GOLD, 2, 10, 24, 12))
	_result_panel.visible = false
	body.add_child(_result_panel)
	_result = UiStyle.vbox(8)
	_result_panel.add_child(_result)
	Overlays.overlay_closed.connect(_on_overlay_closed)
	_refresh()

func frame_style() -> StyleBox:
	# Dark walnut table with a brass edge.
	var sb := UiStyle.box(Color(0.16, 0.10, 0.06, 0.97), Color(0.55, 0.40, 0.20), 3, 14, 36, 28)
	sb.shadow_color = Color(0, 0, 0, 0.6)
	sb.shadow_size = 24
	return sb

func default_focus() -> Control:
	for i: int in _letters.size():
		if UiStyle.s(_letters[i], "id") == _focus_id and i < _cards.size():
			return _cards[i]
	return _cards[0] if not _cards.is_empty() else null

func _refresh() -> void:
	UiStyle.clear(_grid)
	_cards.clear()
	_letters = CourtApi.docket()
	UiStyle.clear(_wit_holder)
	if CourtApi.has_sim():
		_wit_holder.add_child(UiStyle.label("Royal Wit", &"", UiStyle.INK_DIM, 28))
		_wit_holder.add_child(WitPips.new(int(CourtApi.wit()), CourtApi.WIT_MAX))
	for l: Dictionary in _letters:
		var card := LetterCard.new(l)
		card.pressed.connect(_hear.bind(l))
		card.focus_entered.connect(func() -> void: _focus_id = UiStyle.s(l, "id"))
		_grid.add_child(card)
		_cards.append(card)
	if _cards.is_empty():
		_grid.columns = 1
		var e := empty_card("The docket is clear. No letter awaits your seal.")
		e.variant = &"parchment"
		_grid.add_child(e)
		_cards.append(e)
		set_footer([[&"circle", "Back"]])
	else:
		_grid.columns = 2 if _cards.size() > 1 else 1
		set_footer([[&"cross", "Hear in the Hall"], [&"square", "Delegate"], [&"triangle", "Set aside"], [&"circle", "Back"]])
	FocusUtil.wire_grid(_cards, _grid.columns, false)

func _focused_letter() -> Dictionary:
	var fo: Control = FocusUtil.remember(self)
	var i: int = _cards.find(fo)
	return _letters[i] if i >= 0 and i < _letters.size() else {}

func _hear(l: Dictionary) -> void:
	AudioDirector.ui(&"confirm")
	Overlays.open(&"hall", {"letter_id": UiStyle.s(l, "id")})

func on_square() -> bool:
	var l: Dictionary = _focused_letter()
	if l.is_empty():
		return false
	var opts: Array = []
	for d: Dictionary in CourtApi.delegates(l):
		opts.append({"label": UiStyle.s(d, "name", "?"), "hint": UiStyle.s(d, "hint"), "value": UiStyle.s(d, "char_id"),
			"disabled": not bool(d.get("enabled", true))})
	if opts.is_empty():
		AudioDirector.ui(&"error")
		Overlays.toast("Your council chamber stands empty.", &"bad")
		return true
	AudioDirector.ui(&"confirm")
	var lid: String = UiStyle.s(l, "id")
	Overlays.open(&"picker", {"title": "Delegate the Matter", "subtitle": UiStyle.s(l, "title"), "options": opts,
		"on_pick": func(v: Variant) -> void: _show_result(CourtApi.delegate(lid, str(v)))})
	return true

func on_triangle() -> bool:
	var l: Dictionary = _focused_letter()
	if l.is_empty():
		return false
	if UiStyle.s(l, "status") == "ignored":
		AudioDirector.ui(&"error")
		Overlays.toast("That letter is already set aside.", &"bad")
		return true
	var lid: String = UiStyle.s(l, "id")
	var who: String = UiStyle.s(l, "sender", "The sender")
	confirm("Set this letter aside unanswered? If it rots, %s will remember the silence." % who,
		func() -> void: _show_result(CourtApi.ignore(lid)), "Set aside", true)
	return true

func _show_result(r: Dictionary) -> void:
	var ok: bool = bool(r.get("ok", false))
	AudioDirector.ui(&"decree" if ok else &"error")
	if ok:
		Haptics.pulse(&"decree")
	var msg: String = UiStyle.s(r, "message")
	var lines: Array = UiStyle.arr(r, "lines")
	if not lines.is_empty():
		var parts: PackedStringArray = [msg] if msg != "" else []
		for i: int in mini(lines.size(), 2):
			parts.append(str(lines[i]))
		msg = "\n".join(parts)
	var fx: Array = UiStyle.arr(r, "effects")
	_result_panel.visible = msg != "" or not fx.is_empty()
	result_lines(_result, msg, [])
	if not fx.is_empty():
		_result.add_child(CourtApi.effect_flow(fx))
	_refresh()
	focus_default()

func _on_overlay_closed(k: StringName) -> void:
	if k == &"hall" and is_inside_tree() and not closing:
		_result_panel.visible = false
		_refresh()
		FocusUtil.focus_deferred(default_focus())
