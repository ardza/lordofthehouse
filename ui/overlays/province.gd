extends OverlayBase
## A province: owner, loyalty tug-of-war (you vs the rival), specialty,
## benefits and the actions you can take here.

var _pid: String = ""
var _actions: Array[Control] = []
var _result_panel: PanelContainer
var _result: VBoxContainer
var _content: VBoxContainer
var _focus_index: int = 0

func build() -> void:
	max_size = Vector2(1400, 960)
	_pid = UiStyle.s(args, "province_id")
	var sc := UiStyle.scroller()
	body.add_child(sc)
	_content = UiStyle.vbox(16)
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(_content)
	_result_panel = PanelContainer.new()
	_result_panel.add_theme_stylebox_override(&"panel", UiStyle.box(Color(0.12, 0.09, 0.06, 0.95), UiStyle.GOLD, 2, 10, 24, 12))
	_result_panel.visible = false
	body.add_child(_result_panel)
	_result = UiStyle.vbox(6)
	_result_panel.add_child(_result)
	set_footer([[&"dpad_ud", "Choose"], [&"cross", "Act"], [&"circle", "Close"]])
	_rebuild()

func default_focus() -> Control:
	if _actions.is_empty():
		return null
	return _actions[clampi(_focus_index, 0, _actions.size() - 1)]

func _rebuild() -> void:
	UiStyle.clear(header)
	UiStyle.clear(_content)
	_actions.clear()
	var p: Dictionary = Game.get_province(_pid) if _pid != "" else {}
	if p.is_empty():
		set_title("Unknown Lands")
		_content.add_child(UiStyle.para("No reports have come back from this province yet.", UiStyle.INK_DIM, 30))
		var e := empty_card("Close")
		e.pressed.connect(close)
		_content.add_child(e)
		_actions.append(e)
		FocusUtil.wire_vertical(_actions)
		return
	var owner: String = UiStyle.s(p, "owner", "independent")
	var colors: Dictionary = Game.get_house_colors(owner)
	var badge := SigilBadge.new()
	badge.custom_minimum_size = Vector2(92, 106)
	badge.primary = UiStyle.col(colors, "primary", Color(0.4, 0.4, 0.4))
	badge.secondary = UiStyle.col(colors, "secondary", Color(0.85, 0.85, 0.8))
	badge.emblem = _owner_emblem(owner)
	header.add_child(badge)
	var hv := UiStyle.vbox(0)
	hv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(hv)
	hv.add_child(UiStyle.label(UiStyle.s(p, "name", UiStyle.humanize(_pid)), &"Heading"))
	hv.add_child(UiStyle.label(_owner_text(owner, bool(p.get("absorbed", false))), &"", UiStyle.INK_DIM, 30))
	# loyalty tug of war
	var you_c: Color = UiStyle.col(Game.get_house_colors("player"), "primary", UiStyle.GOLD).lightened(0.2)
	var riv_c: Color = UiStyle.col(Game.get_house_colors("rival"), "primary", UiStyle.BAD).lightened(0.2)
	if _cdist(you_c, riv_c) < 0.35:
		riv_c = Color(0.45, 0.62, 0.90) if _cdist(you_c, Color(0.45, 0.62, 0.90)) > 0.35 else Color(0.80, 0.80, 0.76)
	if you_c.get_luminance() < 0.18:
		you_c = UiStyle.GOLD
	if riv_c.get_luminance() < 0.18:
		riv_c = Color(0.80, 0.80, 0.76)
	var loy: float = UiStyle.f(p, "loyalty", 0.0)
	var rl: float = UiStyle.f(p, "rival_loyalty", 0.0)
	var lrow := UiStyle.hbox(16)
	_content.add_child(lrow)
	var you := UiStyle.bold("You %d" % roundi(loy), you_c.lightened(0.2), 30)
	you.custom_minimum_size.x = 130
	lrow.add_child(you)
	var bar := UiBar.new(30.0)
	bar.fill = you_c
	bar.versus_fill = riv_c
	bar.value = loy
	bar.versus = rl
	lrow.add_child(bar)
	var them := UiStyle.bold("%d Rival" % roundi(rl), riv_c.lightened(0.2), 30)
	them.custom_minimum_size.x = 130
	them.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	lrow.add_child(them)
	_content.add_child(UiStyle.label("Loyalty of the people", &"", UiStyle.INK_FAINT, 28))
	# facts
	var facts := HFlowContainer.new()
	facts.add_theme_constant_override(&"h_separation", 12)
	facts.add_theme_constant_override(&"v_separation", 8)
	facts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_content.add_child(facts)
	var spec: String = UiStyle.s(p, "specialty")
	if spec != "":
		facts.add_child(UiStyle.chip("Specialty: " + UiStyle.humanize(spec), UiStyle.GOLD))
	if p.has("garrison"):
		facts.add_child(UiStyle.chip("Garrison %d" % int(UiStyle.f(p, "garrison")), Color(0.85, 0.55, 0.45)))
	if p.has("unrest"):
		var un: float = UiStyle.f(p, "unrest")
		facts.add_child(UiStyle.chip("Unrest %d" % roundi(un), UiStyle.BAD if un >= 50.0 else UiStyle.INK_DIM))
	var warden: String = UiStyle.s(p, "warden")
	if warden != "":
		var wch: Dictionary = Game.get_character(warden)
		facts.add_child(UiStyle.chip("Warden: " + UiStyle.s(p, "warden_name", UiStyle.s(wch, "name", UiStyle.humanize(warden))), Color(0.55, 0.66, 0.90)))
	if bool(p.get("protected", false)):
		facts.add_child(UiStyle.chip("Under your protection", UiStyle.GOOD))
	if bool(p.get("bandits", false)):
		facts.add_child(UiStyle.chip("Bandits", UiStyle.BAD))
	var status: String = UiStyle.s(p, "status_text")
	if status != "":
		_content.add_child(UiStyle.para(status, UiStyle.GOLD, 30))
	var benefits: String = UiStyle.s(p, "benefits_text", UiStyle.s(p, "specialty_text"))
	if benefits != "":
		_content.add_child(UiStyle.para(benefits, UiStyle.INK, 30))
	_content.add_child(UiStyle.spacer(4))
	_content.add_child(UiStyle.label("Your Options", &"SubHeading"))
	var acts: Array[Dictionary] = Game.get_province_actions(_pid)
	for a: Dictionary in acts:
		var card := CardButton.new()
		var enabled: bool = bool(a.get("enabled", true))
		card.disabled = not enabled
		var row := UiStyle.hbox(18)
		card.content.add_child(row)
		var act: StringName = StringName(UiStyle.s(a, "action"))
		var nm := UiStyle.bold(UiStyle.s(a, "label", UiStyle.humanize(String(act))), UiStyle.BAD.lightened(0.2) if act == &"attack" else UiStyle.INK, 32)
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(nm)
		var cost: String = UiStyle.s(a, "cost_text")
		if cost != "":
			row.add_child(UiStyle.label(cost, &"", UiStyle.GOLD, 28))
		if not enabled and UiStyle.s(a, "reason") != "":
			card.content.add_child(UiStyle.para(UiStyle.s(a, "reason"), Color(0.95, 0.6, 0.5), 28))
		card.pressed.connect(_on_action.bind(act, UiStyle.s(p, "name", "this province"), _actions.size()))
		_content.add_child(card)
		_actions.append(card)
	if _actions.is_empty():
		var e2 := empty_card("There is nothing to be done here for now.")
		e2.pressed.connect(close)
		_content.add_child(e2)
		_actions.append(e2)
	FocusUtil.wire_vertical(_actions)

func _cdist(a: Color, b: Color) -> float:
	return Vector3(a.r - b.r, a.g - b.g, a.b - b.b).length()

func _owner_emblem(owner: String) -> String:
	if owner == "player":
		var sig: Dictionary = UiStyle.dict(Game.get_player_house(), "sigil")
		return UiStyle.s(sig, "emblem", "crown")
	if owner == "rival":
		var rv: Dictionary = Game.get_rival()
		return UiStyle.s(UiStyle.dict(rv, "sigil"), "emblem", UiStyle.s(rv, "emblem", "wolf"))
	return "tree"

func _owner_text(owner: String, absorbed: bool) -> String:
	match owner:
		"player":
			if absorbed:
				return "Part of your realm"
			var n: String = UiStyle.s(Game.get_player_house(), "name")
			return "Held by " + UiStyle.house_title(n) if n != "" else "Held by you"
		"rival":
			return "Held by %s" % UiStyle.s(Game.get_rival(), "house_name", "your rival")
	return "Independent. For now."

func _on_action(act: StringName, pname: String, idx: int) -> void:
	_focus_index = idx
	if act == &"attack":
		confirm("March on %s? This means open war." % pname, _do.bind(act), "To war", true)
		return
	_do(act)

func _do(act: StringName) -> void:
	var res: Dictionary = Game.province_action(_pid, act)
	var ok: bool = bool(res.get("ok", false))
	if ok:
		Haptics.pulse(&"horn" if act == &"attack" else &"decree")
		AudioDirector.ui(&"decree")
	else:
		AudioDirector.ui(&"error")
	if not is_inside_tree() or closing:
		return
	_rebuild()
	_result_panel.visible = true
	result_lines(_result, UiStyle.s(res, "message", "Done." if ok else "That cannot be done."), [])
	focus_default()
