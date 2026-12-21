extends OverlayBase
## The Royal Council: seats, generals, court, dungeon and faction moods,
## with the King's Actions for whoever is selected.

const TABS: PackedStringArray = ["Council", "Generals", "Court", "Dungeon", "Factions"]
const SEATS: Array[String] = ["marshal", "coin", "spymaster", "steward"]
const SEAT_NAMES: Dictionary = {"marshal": "Marshal", "coin": "Master of Coin", "spymaster": "Spymaster", "steward": "Steward"}
const CONFIRM_TEXT: Dictionary = {
	&"execute": "Execute %s? The nobles will remember.",
	&"imprison": "Throw %s in the dungeon? Their friends will notice.",
	&"exile": "Exile %s from the realm? They may not go quietly.",
}

var _tab: int = 0
var _strip: TabStrip
var _list: VBoxContainer
var _detail: VBoxContainer
var _result_panel: PanelContainer
var _result: VBoxContainer
var _cards: Array[Control] = []
var _card_ids: Array[String] = []
var _actions: Array[Control] = []
var _selected: String = ""
var _selected_card: Control

func build() -> void:
	max_size = Vector2(1760, 980)
	_tab = clampi(int(args.get("tab", 0)), 0, TABS.size() - 1)
	set_title("The Royal Council")
	header.add_child(UiStyle.spacer(0, 0, true))
	_strip = TabStrip.new(TABS)
	_strip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(_strip)
	var main := UiStyle.hbox(24)
	main.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(main)
	var left := UiStyle.scroller()
	left.size_flags_stretch_ratio = 0.85
	left.custom_minimum_size.x = 520
	main.add_child(left)
	_list = UiStyle.vbox(10)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_child(_list)
	var right := PanelContainer.new()
	right.theme_type_variation = &"PanelLight"
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_stretch_ratio = 1.15
	main.add_child(right)
	var rs := UiStyle.scroller()
	right.add_child(rs)
	_detail = UiStyle.vbox(16)
	_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rs.add_child(_detail)
	_result_panel = PanelContainer.new()
	_result_panel.add_theme_stylebox_override(&"panel", UiStyle.box(Color(0.12, 0.09, 0.06, 0.95), UiStyle.GOLD, 2, 10, 24, 12))
	_result_panel.visible = false
	body.add_child(_result_panel)
	_result = UiStyle.vbox(8)
	_result_panel.add_child(_result)
	set_footer([[&"dpad", "Choose"], [&"cross", "Select"], [&"l1+r1", "Tabs"], [&"square", "Codex"], [&"triangle", "War Council"], [&"circle", "Back"]])
	_rebuild()

func default_focus() -> Control:
	if _selected_card != null and is_instance_valid(_selected_card):
		return _selected_card
	return _cards[0] if not _cards.is_empty() else null

func on_tab(dir: int) -> bool:
	_tab = wrapi(_tab + dir, 0, TABS.size())
	_selected = ""
	_result_panel.visible = false
	AudioDirector.ui(&"page")
	_rebuild()
	focus_default()
	return true

## Square: open the Royal Codex on whoever is selected.
func on_square() -> bool:
	AudioDirector.ui(&"confirm")
	var a: Dictionary = {}
	if _selected != "" and not _selected.begins_with("seat:") and not _selected.begins_with("faction:"):
		a = {"person_id": _selected}
	Overlays.open(&"codex", a)
	return true

func on_triangle() -> bool:
	AudioDirector.ui(&"confirm")
	Overlays.open(&"army")
	return true

func handle_back() -> bool:
	var fo: Control = FocusUtil.remember(self)
	if fo != null and fo in _actions and _selected_card != null:
		AudioDirector.ui(&"back")
		_selected_card.grab_focus()
		return true
	return false

# ------------------------------------------------------------- list
func _rebuild() -> void:
	_strip.current = _tab
	UiStyle.clear(_list)
	_cards.clear()
	_card_ids.clear()
	_selected_card = null
	match TABS[_tab]:
		"Council":
			_section("Seats of the Council")
			var council: Dictionary = Game.get_council()
			for seat: String in SEATS:
				var cid: String = UiStyle.s(council, seat)
				var ch: Dictionary = Game.get_character(cid) if cid != "" else {}
				_add_seat_card(seat, ch)
			var gens: Array[Dictionary] = Game.get_characters("generals")
			if not gens.is_empty():
				_section("Generals")
				for g: Dictionary in gens:
					_add_char_card(g)
			var dun: Array[Dictionary] = Game.get_characters("dungeon")
			if not dun.is_empty():
				_section("In the Dungeon")
				for d: Dictionary in dun:
					_add_char_card(d)
		"Generals":
			for g2: Dictionary in Game.get_characters("generals"):
				_add_char_card(g2)
		"Court":
			for c: Dictionary in Game.get_characters("court"):
				_add_char_card(c)
		"Dungeon":
			for d2: Dictionary in Game.get_characters("dungeon"):
				_add_char_card(d2)
		"Factions":
			var facs: Dictionary = Game.get_factions()
			for fid: Variant in facs.keys():
				var fd: Variant = facs[fid]
				if fd is Dictionary:
					_add_faction_card(str(fid), fd as Dictionary)
	if _cards.is_empty():
		var e := empty_card(_empty_text())
		_list.add_child(e)
		_cards.append(e)
		_card_ids.append("")
		e.focus_entered.connect(_select.bind("", e))
	FocusUtil.wire_vertical(_cards)
	var idx: int = _card_ids.find(_selected)
	if idx < 0:
		idx = 0
	_select(_card_ids[idx], _cards[idx])

func _empty_text() -> String:
	match TABS[_tab]:
		"Generals":
			return "No generals serve you yet."
		"Dungeon":
			return "The dungeon is empty. For now."
		"Factions":
			return "The factions have not yet formed opinions."
	return "Nothing here yet."

func _section(text: String) -> void:
	var l := UiStyle.label(text.to_upper(), &"", UiStyle.GOLD, 28)
	l.add_theme_font_override(&"font", UiStyle.FONT_HEAD)
	if _list.get_child_count() > 0:
		_list.add_child(UiStyle.spacer(6))
	_list.add_child(l)

func _card_shell(sel_id: String) -> CardButton:
	var card := CardButton.new()
	_list.add_child(card)
	_cards.append(card)
	_card_ids.append(sel_id)
	card.focus_entered.connect(_select.bind(sel_id, card))
	card.pressed.connect(_enter_actions)
	return card

func _person_row(card: CardButton, ch: Dictionary, sub: String, chip_text: String, chip_color: Color) -> void:
	var row := UiStyle.hbox(18)
	card.content.add_child(row)
	row.add_child(PortraitBadge.new(UiStyle.s(ch, "name", "?"), 64.0, PortraitBadge.role_color(UiStyle.s(ch, "role"))))
	var v := UiStyle.vbox(0)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(v)
	var nm := UiStyle.bold(UiStyle.s(ch, "name", "Unknown"), UiStyle.INK, 32)
	nm.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	v.add_child(nm)
	if sub != "":
		var sl := UiStyle.label(sub, &"", UiStyle.INK_DIM, 28)
		sl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		v.add_child(sl)
	if chip_text != "":
		var chip := UiStyle.chip(chip_text, chip_color)
		chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(chip)

func _add_seat_card(seat: String, ch: Dictionary) -> void:
	var cid: String = UiStyle.s(ch, "id")
	var card := _card_shell(cid if cid != "" else "seat:" + seat)
	var seat_name: String = str(SEAT_NAMES.get(seat, UiStyle.humanize(seat)))
	if ch.is_empty():
		var row := UiStyle.hbox(18)
		card.content.add_child(row)
		var pb := PortraitBadge.new("", 64.0, UiStyle.INK_FAINT)
		pb.initials = "–"
		row.add_child(pb)
		var v := UiStyle.vbox(0)
		row.add_child(v)
		v.add_child(UiStyle.bold("Empty seat", UiStyle.INK_DIM, 32))
		v.add_child(UiStyle.label(seat_name, &"", UiStyle.GOLD, 28))
	else:
		var loy: float = UiStyle.f(ch, "loyalty", 50.0)
		_person_row(card, ch, seat_name, "Loyal %d" % roundi(loy), UiBar.grade(loy))

func _add_char_card(ch: Dictionary) -> void:
	var card := _card_shell(UiStyle.s(ch, "id"))
	var status: String = UiStyle.s(ch, "status", "free")
	var sub: String = UiStyle.s(ch, "title")
	var chip_text: String = ""
	var chip_col: Color = UiStyle.GOLD
	if status == "dungeon":
		chip_text = "In chains"
		chip_col = UiStyle.BAD
	elif UiStyle.s(ch, "role") == "general" and UiStyle.s(ch, "doctrine") != "":
		chip_text = UiStyle.humanize(UiStyle.s(ch, "doctrine"))
		chip_col = Color(0.85, 0.55, 0.40)
	else:
		var loy: float = UiStyle.f(ch, "loyalty", 50.0)
		chip_text = "Loyal %d" % roundi(loy)
		chip_col = UiBar.grade(loy)
	_person_row(card, ch, sub, chip_text, chip_col)

func _add_faction_card(fid: String, fd: Dictionary) -> void:
	var card := _card_shell("faction:" + fid)
	var row := UiStyle.hbox(18)
	card.content.add_child(row)
	var nm := UiStyle.bold(UiStyle.s(fd, "name", UiStyle.humanize(fid)), UiStyle.INK, 32)
	nm.custom_minimum_size.x = 200
	row.add_child(nm)
	var bar := UiBar.new(24.0)
	bar.graded = true
	bar.value = UiStyle.f(fd, "approval", 50.0)
	row.add_child(bar)
	var n := UiStyle.bold(str(roundi(bar.value)), UiStyle.INK, 30)
	n.custom_minimum_size.x = 50
	n.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(n)

# ------------------------------------------------------------- detail
func _select(sel_id: String, card: Control) -> void:
	if _selected_card == card and _selected == sel_id and _detail.get_child_count() > 0:
		return
	for c: Control in _cards:
		if c is CardButton:
			(c as CardButton).selected = c == card
	_selected = sel_id
	_selected_card = card
	UiStyle.clear(_detail)
	_actions.clear()
	if sel_id == "":
		_detail.add_child(UiStyle.para("Select someone on the left to see their standing and your options.", UiStyle.INK_DIM, 30))
	elif sel_id.begins_with("seat:"):
		_detail_empty_seat(sel_id.substr(5))
	elif sel_id.begins_with("faction:"):
		_detail_faction(sel_id.substr(8))
	else:
		_detail_character(sel_id)
	_wire_actions()

func _detail_character(cid: String) -> void:
	var ch: Dictionary = Game.get_character(cid)
	if ch.is_empty():
		_detail.add_child(UiStyle.para("No word of this person reaches the court.", UiStyle.INK_DIM, 30))
		return
	var top := UiStyle.hbox(22)
	_detail.add_child(top)
	top.add_child(PortraitBadge.new(UiStyle.s(ch, "name"), 104.0, PortraitBadge.role_color(UiStyle.s(ch, "role"))))
	var nv := UiStyle.vbox(2)
	nv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(nv)
	var nm := UiStyle.label(UiStyle.s(ch, "name", "Unknown"), &"Heading")
	nm.add_theme_font_size_override(&"font_size", 40)
	nm.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	nv.add_child(nm)
	var sub_parts: PackedStringArray = []
	if UiStyle.s(ch, "title") != "":
		sub_parts.append(UiStyle.s(ch, "title"))
	var seat: String = UiStyle.s(ch, "seat")
	if seat != "":
		var sn: String = str(SEAT_NAMES.get(seat, UiStyle.humanize(seat)))
		if sub_parts.is_empty() or sub_parts[0].to_lower() != sn.to_lower():
			sub_parts.append(sn)
	if UiStyle.s(ch, "status") == "dungeon":
		sub_parts.append("In the dungeon")
	nv.add_child(UiStyle.label("  ·  ".join(sub_parts), &"", UiStyle.INK_DIM, 30))
	var traits: Array = UiStyle.arr(ch, "trait_names")
	var named: bool = not traits.is_empty()
	if not named:
		traits = UiStyle.arr(ch, "traits")
	if not traits.is_empty():
		var flow := HFlowContainer.new()
		flow.add_theme_constant_override(&"h_separation", 10)
		flow.add_theme_constant_override(&"v_separation", 8)
		flow.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_detail.add_child(flow)
		for i: int in mini(traits.size(), 3):
			flow.add_child(UiStyle.chip(str(traits[i]) if named else _trait_name(str(traits[i])), Color(0.80, 0.70, 0.50)))
	_detail.add_child(UiBar.row("Loyalty", UiStyle.f(ch, "loyalty", 50.0), UiStyle.GOLD, true))
	var amb := UiBar.row("Ambition", UiStyle.f(ch, "ambition", 50.0), Color(0.80, 0.45, 0.85))
	_detail.add_child(amb)
	if UiStyle.s(ch, "role") == "general":
		_detail.add_child(UiBar.row("Skill", UiStyle.f(ch, "skill", 0.5) * (100.0 if UiStyle.f(ch, "skill", 0.5) <= 1.0 else 1.0), Color(0.55, 0.75, 0.95)))
	if bool(ch.get("secret_known", false)) and UiStyle.s(ch, "secret_text") != "":
		var sec := UiStyle.hbox(12)
		sec.add_child(UiStyle.chip("SECRET", UiStyle.OMEN))
		var st := UiStyle.para(UiStyle.s(ch, "secret_text"), UiStyle.OMEN.lerp(Color.WHITE, 0.3), 30)
		st.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sec.add_child(st)
		_detail.add_child(sec)
	if UiStyle.s(ch, "ambition_text") != "":
		_detail.add_child(UiStyle.para("Wants: " + UiStyle.s(ch, "ambition_text"), UiStyle.INK_DIM, 28))
	if bool(ch.get("plotting", false)):
		_detail.add_child(UiStyle.chip("PLOTTING AGAINST YOU", UiStyle.BAD))
	_detail.add_child(UiStyle.spacer(4))
	_detail.add_child(UiStyle.label("King's Actions", &"SubHeading"))
	var acts: Array[Dictionary] = Game.get_available_actions(cid)
	if acts.is_empty():
		_detail.add_child(UiStyle.para("There is nothing you can do for or to them right now.", UiStyle.INK_DIM, 28))
	var name_text: String = UiStyle.s(ch, "name", "them")
	for a: Dictionary in acts:
		var b := Button.new()
		b.text = UiStyle.s(a, "label", UiStyle.humanize(UiStyle.s(a, "action")))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size.y = 64
		var act: StringName = StringName(UiStyle.s(a, "action"))
		if act in [&"execute", &"imprison", &"exile"]:
			b.add_theme_color_override(&"font_color", Color(1.0, 0.62, 0.55))
		b.pressed.connect(_on_action.bind(cid, name_text, a))
		_detail.add_child(b)
		_actions.append(b)

func _trait_name(t: String) -> String:
	var def: Dictionary = Data.get_def("traits", t)
	return UiStyle.s(def, "name", UiStyle.humanize(t))

func _detail_empty_seat(seat: String) -> void:
	var seat_name: String = str(SEAT_NAMES.get(seat, UiStyle.humanize(seat)))
	_detail.add_child(UiStyle.label(seat_name, &"Heading"))
	_detail.add_child(UiStyle.para("The seat of %s stands empty. Someone will want it." % seat_name, UiStyle.INK, 30))
	_detail.add_child(UiStyle.spacer(4))
	_detail.add_child(UiStyle.label("King's Actions", &"SubHeading"))
	var b := Button.new()
	b.text = "Appoint a %s" % seat_name
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size.y = 64
	b.pressed.connect(_pick_for_seat.bind(seat))
	_detail.add_child(b)
	_actions.append(b)

func _detail_faction(fid: String) -> void:
	var facs: Dictionary = Game.get_factions()
	var fd: Dictionary = UiStyle.dict(facs, fid)
	_detail.add_child(UiStyle.label(UiStyle.s(fd, "name", UiStyle.humanize(fid)), &"Heading"))
	_detail.add_child(UiBar.row("Approval", UiStyle.f(fd, "approval", 50.0), UiStyle.GOLD, true))
	var mood: String = UiStyle.s(fd, "mood_text")
	if mood != "":
		_detail.add_child(UiStyle.para(mood, UiStyle.INK, 30))

func _wire_actions() -> void:
	var first: Control = _actions[0] if not _actions.is_empty() else null
	for c: Control in _cards:
		FocusUtil.link(c, SIDE_RIGHT, first if first != null else c)
		FocusUtil.link(c, SIDE_LEFT, c)
	if not _actions.is_empty():
		FocusUtil.wire_vertical(_actions, false, _selected_card, null)

func _enter_actions() -> void:
	if _actions.is_empty():
		AudioDirector.ui(&"error")
		return
	AudioDirector.ui(&"confirm")
	_actions[0].grab_focus()

# ------------------------------------------------------------- actions
func _on_action(cid: String, who: String, a: Dictionary) -> void:
	var act: StringName = StringName(UiStyle.s(a, "action"))
	var opts: Array = UiStyle.arr(a, "args")
	AudioDirector.ui(&"confirm")
	if act in CONFIRM_TEXT:
		confirm(str(CONFIRM_TEXT[act]) % who, _execute.bind(act, cid, ""), UiStyle.s(a, "label", "Confirm"), true)
		return
	if opts.size() > 1:
		var options: Array = []
		for o: Variant in opts:
			options.append({"label": _arg_label(act, str(o)), "value": str(o)})
		Overlays.open(&"picker", {"title": UiStyle.s(a, "label", "Choose"), "subtitle": who, "options": options,
			"on_pick": func(v: Variant) -> void: _execute(act, cid, str(v))})
		return
	_execute(act, cid, str(opts[0]) if opts.size() == 1 else "")

func _arg_label(act: StringName, arg: String) -> String:
	match act:
		&"appoint":
			return str(SEAT_NAMES.get(arg, UiStyle.humanize(arg)))
		&"grant_land":
			var p: Dictionary = Game.get_province(arg)
			return UiStyle.s(p, "name", UiStyle.humanize(arg))
	return arg

func _pick_for_seat(seat: String) -> void:
	var options: Array = []
	for ch: Dictionary in Game.get_characters("available"):
		options.append({"label": UiStyle.s(ch, "name", "?"), "hint": UiStyle.s(ch, "title"), "value": UiStyle.s(ch, "id")})
	AudioDirector.ui(&"confirm")
	Overlays.open(&"picker", {"title": "Appoint a %s" % str(SEAT_NAMES.get(seat, seat)), "options": options,
		"on_pick": func(v: Variant) -> void: _execute(&"appoint", str(v), seat)})

func _execute(act: StringName, cid: String, arg: String) -> void:
	var res: Dictionary = Game.king_action(act, cid, arg)
	var ok: bool = bool(res.get("ok", false))
	if ok:
		Haptics.pulse(&"decree")
		AudioDirector.ui(&"decree")
	else:
		AudioDirector.ui(&"error")
	var msg: String = UiStyle.s(res, "message", "The court waits." if ok else "That cannot be done.")
	_result_panel.visible = true
	result_lines(_result, msg, UiStyle.arr(res, "reactions"))
	var keep: String = cid if not _selected.begins_with("seat:") else _selected
	_selected = keep
	_rebuild()
	if _card_ids.find(keep) < 0 and act == &"appoint":
		var idx: int = _card_ids.find(cid)
		if idx >= 0:
			_select(cid, _cards[idx])
	focus_default()
