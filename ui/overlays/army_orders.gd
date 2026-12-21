extends OverlayBase
## Army Orders: your hosts in the field and the garrison at home.
## Cross on a host opens its orders: Dispatch (from home), Redirect or Recall.
## Destinations show the march in days.
## args: {army_id} focus that host; {dest_id} preset target for a dispatch
##       (e.g. the realm map's selected province).

var _armies: Array[Dictionary] = []
var _cards: Array[Control] = []
var _list: VBoxContainer
var _result_panel: PanelContainer
var _result: VBoxContainer
var _focus_id: String = ""
var _pending: Dictionary = {}   # dispatch being built: {general_id}

func build() -> void:
	max_size = Vector2(1400, 900)
	set_title("Army Orders", "Your hosts, and where they march")
	_result_panel = PanelContainer.new()
	_result_panel.add_theme_stylebox_override(&"panel", UiStyle.box(Color(0.10, 0.08, 0.06, 0.95), UiStyle.GOLD, 2, 10, 22, 12))
	_result_panel.visible = false
	_result = UiStyle.vbox(6)
	_result_panel.add_child(_result)
	body.add_child(_result_panel)
	var sc := UiStyle.scroller()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(sc)
	_list = UiStyle.vbox(12)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(_list)
	_focus_id = UiStyle.s(args, "army_id")
	_refresh()
	set_footer([[&"dpad", "Choose"], [&"cross", "Give orders"], [&"circle", "Back"]])

func _refresh() -> void:
	UiStyle.clear(_list)
	_cards.clear()
	_armies.clear()
	for a: Dictionary in LandApi.armies():
		if UiStyle.s(a, "owner") == "player":
			_armies.append(a)
	for a2: Dictionary in _armies:
		var b := CardButton.new()
		var row := UiStyle.hbox(18)
		b.content.add_child(row)
		var v := UiStyle.vbox(2)
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(v)
		v.add_child(UiStyle.bold(UiStyle.s(a2, "name", "A host"), UiStyle.INK, 32))
		var gen: String = UiStyle.s(Game.get_character(UiStyle.s(a2, "general_id")), "name") if UiStyle.s(a2, "general_id") != "" else ""
		var sub: String = "%d men" % int(UiStyle.f(a2, "size"))
		if gen != "":
			sub += "  ·  led by " + gen
		v.add_child(UiStyle.para(sub, UiStyle.INK_DIM, 28))
		var tt: String = LandApi.troops_text(UiStyle.dict(a2, "troops"))
		if tt != "":
			var tl := UiStyle.para(tt, UiStyle.INK_FAINT, 28)
			tl.max_lines_visible = 2
			v.add_child(tl)
		var side := UiStyle.vbox(4)
		side.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(side)
		side.add_child(UiStyle.chip(_state_text(a2), _state_color(UiStyle.s(a2, "state"))))
		if UiStyle.f(a2, "eta_days") > 0.0 and UiStyle.s(a2, "state") != "garrison":
			var eta := UiStyle.label("%s in %s days" % [UiStyle.s(a2, "dest_name", "Arrives"), _days(UiStyle.f(a2, "eta_days"))], &"", UiStyle.GOLD_BRIGHT, 28)
			eta.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			side.add_child(eta)
		b.pressed.connect(_orders.bind(a2))
		b.focus_entered.connect(func() -> void: _focus_id = UiStyle.s(a2, "id"))
		_list.add_child(b)
		_cards.append(b)
	if _cards.is_empty():
		var e := empty_card("No host answers to you. Raise troops in the War Council.")
		_list.add_child(e)
		_cards.append(e)
	FocusUtil.wire_vertical(_cards)

static func _days(d: float) -> String:
	return str(maxi(1, ceili(d)))

static func _state_text(a: Dictionary) -> String:
	match UiStyle.s(a, "state"):
		"garrison":
			return "At home"
		"marching":
			return "Marching"
		"besieging":
			return "Besieging"
		"visiting":
			return "Encamped"
		"returning":
			return "Coming home"
		"retreating":
			return "Retreating"
	return UiStyle.humanize(UiStyle.s(a, "state", "?"))

static func _state_color(state: String) -> Color:
	match state:
		"marching", "besieging":
			return UiStyle.GOLD
		"retreating":
			return UiStyle.BAD
		"returning":
			return UiStyle.INFO
	return UiStyle.INK_DIM

func default_focus() -> Control:
	for i: int in _armies.size():
		if UiStyle.s(_armies[i], "id") == _focus_id and i < _cards.size():
			return _cards[i]
	return _cards[0] if not _cards.is_empty() else null

# ------------------------------------------------------------- orders
func _orders(a: Dictionary) -> void:
	var opts: Array = []
	var id: String = UiStyle.s(a, "id")
	if id == "home":
		var n: int = int(UiStyle.f(a, "size"))
		opts.append({"label": "Dispatch", "hint": "March out with every man at home (%d)." % n, "value": "dispatch",
			"disabled": n < 10, "reason": "You need at least 10 men to march."})
	else:
		opts.append({"label": "Redirect", "hint": "Send them somewhere else.", "value": "redirect"})
		opts.append({"label": "Recall", "hint": "Bring them home to the capital.", "value": "recall",
			"disabled": UiStyle.s(a, "state") == "returning", "reason": "They are already coming home."})
	AudioDirector.ui(&"confirm")
	Overlays.open(&"picker", {"title": UiStyle.s(a, "name", "Orders"), "subtitle": _state_text(a), "options": opts,
		"on_pick": _on_order.bind(a)})

func _on_order(order: Variant, a: Dictionary) -> void:
	match str(order):
		"dispatch":
			_pick_general()
		"redirect":
			var from: String = UiStyle.s(a, "parcel_id")
			_pick_dest(from if from != "" else "capital", _redirect.bind(UiStyle.s(a, "id")))
		"recall":
			_show(LandApi._call(&"recall_army", [UiStyle.s(a, "id")]))

func _pick_general() -> void:
	var opts: Array = [{"label": "Your field general", "hint": "Whoever commands the garrison today.", "value": ""}]
	for g: Dictionary in Game.get_characters("generals"):
		opts.append({"label": UiStyle.s(g, "name", "?"), "hint": UiStyle.s(g, "title", "General"), "value": UiStyle.s(g, "id")})
	if opts.size() == 1:
		_after_general("")
		return
	Overlays.open(&"picker", {"title": "Who Leads Them?", "options": opts, "on_pick": _after_general})

func _after_general(gid: Variant) -> void:
	_pending = {"general_id": str(gid)}
	var preset: String = UiStyle.s(args, "dest_id")
	if preset != "":
		_dispatch(preset)
	else:
		_pick_dest("capital", _dispatch)

func _pick_dest(from_id: String, cb: Callable) -> void:
	var opts: Array = []
	for d: Dictionary in LandApi.destinations(from_id):
		opts.append({"label": UiStyle.s(d, "name"), "hint": UiStyle.s(d, "hint"), "value": UiStyle.s(d, "id")})
	Overlays.open(&"picker", {"title": "Where?", "subtitle": "Days on the march, by the roads you have", "options": opts, "on_pick": cb})

func _dispatch(dest: Variant) -> void:
	_show(LandApi._call(&"dispatch_army", [UiStyle.s(_pending, "general_id"), {}, str(dest)]))

func _redirect(dest: Variant, army_id: String) -> void:
	_show(LandApi._call(&"redirect_army", [army_id, str(dest)]))

func _show(r: Dictionary) -> void:
	var ok: bool = bool(r.get("ok", false))
	AudioDirector.ui(&"decree" if ok else &"error")
	if ok:
		Haptics.pulse(&"horn")
		if UiStyle.s(r, "army_id") != "":
			_focus_id = UiStyle.s(r, "army_id")
	var msg: String = UiStyle.s(r, "message", "The order is given." if ok else "That cannot be done.")
	if ok and UiStyle.f(r, "eta_days") > 0.0:
		msg += "\nThey will arrive in %s days." % _days(UiStyle.f(r, "eta_days"))
	_result_panel.visible = true
	result_lines(_result, msg, [])
	_refresh()
	FocusUtil.focus_deferred(default_focus())
