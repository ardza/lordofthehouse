extends OverlayBase
## Grant a Fief: choose crown land, a lord and the terms, then invest him.
## args: {fief_id}      an existing fief (unheld: grant it; held: change the terms)
##       {parcel_ids}   land picked elsewhere (e.g. the realm map's Divide Lands)
##       {province_id}  start with the parcel list filtered to one province
##   on_done: Callable(fief_id) (optional)
## Cross on a parcel toggles it; the lord card opens a picker of candidates;
## Tax and Levy are d-pad steppers; Cross on "Grant" invests the lord.

var _fid: String = ""
var _fief: Dictionary = {}
var _parcels: Array[Dictionary] = []
var _picked: Dictionary = {}           # parcel id -> true
var _parcel_btns: Array[Control] = []
var _cand: Dictionary = {}
var _lord_btn: CardButton
var _lord_box: VBoxContainer
var _tax: Stepper
var _levy: Stepper
var _proj: VBoxContainer
var _note: Label
var _grant_btn: Button
var _land_sum: Label
var _ceremony: bool = false
var _ceremony_btn: Button

func build() -> void:
	max_size = Vector2(1720, 960)
	_fid = UiStyle.s(args, "fief_id")
	if _fid != "":
		_fief = LandApi.fief(_fid)
	var held: bool = UiStyle.s(_fief, "lord_id") != ""
	if held:
		set_title("Terms of Fealty", UiStyle.s(_fief, "name"))
	else:
		set_title("Grant a Fief", UiStyle.s(_fief, "name", "Carve crown land for a lord"))
	var cols := UiStyle.hbox(26)
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(cols)
	cols.add_child(_build_land())
	cols.add_child(_build_lord(held))
	cols.add_child(_build_terms(held))
	_note = UiStyle.para("", UiStyle.BAD, 28)
	_note.visible = false
	body.add_child(_note)
	_wire()
	_refresh()
	set_footer([[&"dpad", "Choose"], [&"cross", "Select"], [&"circle", "Back"]])

func _column(title: String, w: float) -> VBoxContainer:
	var v := UiStyle.vbox(12)
	v.custom_minimum_size = Vector2(w, 0)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(UiStyle.label(title, &"SubHeading"))
	return v

# ------------------------------------------------------------- land
func _build_land() -> Control:
	var col := _column("The Land", 520)
	_land_sum = UiStyle.para("", UiStyle.INK_DIM, 28)
	if _fid != "":
		var all: Array[Dictionary] = LandApi.parcels()
		for pid: Variant in UiStyle.arr(_fief, "parcels"):
			for p: Dictionary in all:
				if UiStyle.s(p, "id") == str(pid):
					_parcels.append(p)
					_picked[str(pid)] = true
		var flow := HFlowContainer.new()
		flow.add_theme_constant_override(&"h_separation", 10)
		flow.add_theme_constant_override(&"v_separation", 8)
		for p2: Dictionary in _parcels:
			flow.add_child(UiStyle.chip(UiStyle.s(p2, "name"), Color(0.80, 0.70, 0.50), 28))
		col.add_child(flow)
		col.add_child(_land_sum)
		var cs: Dictionary = UiStyle.dict(_fief, "castle")
		if not cs.is_empty():
			col.add_child(UiStyle.label("Castle", &"SubHeading"))
			col.add_child(LandApi.stage_row(cs))
		return col
	var prov: String = UiStyle.s(args, "province_id")
	var pre: Array = UiStyle.arr(args, "parcel_ids")
	for p3: Dictionary in LandApi.free_crown_parcels():
		if prov == "" or UiStyle.s(p3, "province_id") == prov or pre.has(UiStyle.s(p3, "id")):
			_parcels.append(p3)
	for pid2: Variant in pre:
		_picked[str(pid2)] = true
	col.add_child(UiStyle.para("Choose neighbouring parcels of crown land. The King's own seat cannot be given away.", UiStyle.INK_DIM, 28))
	var sc := UiStyle.scroller()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(sc)
	var list := UiStyle.vbox(10)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(list)
	for p4: Dictionary in _parcels:
		var b := CardButton.new()
		var row := UiStyle.hbox(14)
		b.content.add_child(row)
		var mark := UiStyle.label("", &"", UiStyle.GOLD_BRIGHT, 32)
		mark.custom_minimum_size = Vector2(34, 0)
		mark.name = "Mark"
		row.add_child(mark)
		var v := UiStyle.vbox(0)
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(v)
		v.add_child(UiStyle.bold(UiStyle.s(p4, "name", "?"), UiStyle.INK, 30))
		var sub: String = "%s  ·  %s souls  ·  %s" % [UiStyle.humanize(UiStyle.s(p4, "terrain", "land")),
			UiStyle.fmt_num(UiStyle.f(p4, "population")), LandApi.yields_text(UiStyle.dict(p4, "yields"))]
		var sl := UiStyle.para(sub, UiStyle.INK_DIM, 28)
		v.add_child(sl)
		b.set_meta(&"pid", UiStyle.s(p4, "id"))
		b.pressed.connect(_toggle.bind(UiStyle.s(p4, "id")))
		list.add_child(b)
		_parcel_btns.append(b)
	if _parcel_btns.is_empty():
		col.add_child(UiStyle.para("No crown land is free to give. Absorb a province, or take land back from a lord.", UiStyle.INK, 30))
	col.add_child(_land_sum)
	return col

func _toggle(pid: String) -> void:
	if _picked.has(pid):
		_picked.erase(pid)
	else:
		_picked[pid] = true
	AudioDirector.ui(&"snap")
	_refresh()

func _picked_parcels() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for p: Dictionary in _parcels:
		if _picked.has(UiStyle.s(p, "id")):
			out.append(p)
	return out

# ------------------------------------------------------------- lord
func _build_lord(held: bool) -> Control:
	var col := _column("The Lord", 460)
	_lord_btn = CardButton.new()
	_lord_box = UiStyle.vbox(6)
	_lord_btn.content.add_child(_lord_box)
	col.add_child(_lord_btn)
	if held:
		_cand = {"char_id": UiStyle.s(_fief, "lord_id"), "name": UiStyle.s(_fief, "lord_name"), "kind": "lord",
			"loyalty": UiStyle.f(_fief, "loyalty", 50.0), "ambition": UiStyle.f(_fief, "ambition", 30.0)}
		_lord_btn.pressed.connect(func() -> void: AudioDirector.ui(&"error"))
		col.add_child(UiStyle.para("To give this land to another, revoke the fief first (Royal Codex, the lord's house).", UiStyle.INK_DIM, 28))
	else:
		_lord_btn.pressed.connect(_pick_lord)
		col.add_child(UiStyle.para("A lord holds the land in your name, pays a share of its yield and sends levies. In time he raises a castle, and names it.", UiStyle.INK_DIM, 28))
	return col

func _pick_lord() -> void:
	var opts: Array = []
	for c: Dictionary in LandApi.candidates(_fid):
		var kind: String = UiStyle.s(c, "kind")
		var label: String = "%s  (%s)" % [UiStyle.s(c, "name", "?"), str(LandApi.KIND_NAMES.get(kind, UiStyle.humanize(kind)))]
		var hint: String = "%s %s" % [LandApi.take_text(c), UiStyle.s(c, "hint")]
		opts.append({"label": label, "hint": hint.strip_edges(), "value": c})
	if opts.is_empty():
		AudioDirector.ui(&"error")
		Overlays.toast("No one at court can hold land for you.", &"bad")
		return
	AudioDirector.ui(&"confirm")
	Overlays.open(&"picker", {"title": "Choose a Lord", "subtitle": "Who will hold this land in your name?", "options": opts,
		"on_pick": _on_lord})

func _on_lord(v: Variant) -> void:
	if v is Dictionary:
		_cand = v
	_refresh()
	FocusUtil.focus_deferred(_tax)

# ------------------------------------------------------------- terms
func _build_terms(held: bool) -> Control:
	var col := _column("The Terms", 520)
	var ct: Dictionary = UiStyle.dict(_fief, "contract")
	var labs: PackedStringArray = []
	for s: Variant in LandApi.TAX_STEPS:
		labs.append("%d%%" % roundi(float(s) * 100.0))
	_tax = Stepper.new("Tax share", LandApi.TAX_STEPS, labs, LandApi.TAX_STEPS.find(snappedf(UiStyle.f(ct, "tax_share", 0.25), 0.05)))
	_levy = Stepper.new("Levy share", LandApi.TAX_STEPS, labs, LandApi.TAX_STEPS.find(snappedf(UiStyle.f(ct, "levy_share", 0.25), 0.05)))
	if _tax.index < 0:
		_tax.index = 5
	if _levy.index < 0:
		_levy.index = 5
	_tax.changed.connect(func(_i: int) -> void: _refresh())
	_levy.changed.connect(func(_i: int) -> void: _refresh())
	col.add_child(_tax)
	col.add_child(_levy)
	_proj = UiStyle.vbox(6)
	col.add_child(_proj)
	col.add_child(UiStyle.spacer(0, 0, true))
	_grant_btn = Button.new()
	_grant_btn.text = "Seal the New Terms" if held else "Grant the Fief"
	_grant_btn.custom_minimum_size = Vector2(0, 84)
	_grant_btn.pressed.connect(_seal)
	col.add_child(_grant_btn)
	return col

func _refresh() -> void:
	if _ceremony:
		return
	for b: Control in _parcel_btns:
		var on: bool = _picked.has(str(b.get_meta(&"pid")))
		(b as CardButton).selected = on
		var mark: Label = b.find_child("Mark", true, false) as Label
		if mark != null:
			mark.text = "\u2713" if on else "\u25cb"
	var picked: Array[Dictionary] = _picked_parcels()
	var y: Dictionary = UiStyle.dict(_fief, "yields") if _fid != "" else LandApi.sum_yields(picked)
	var popn: float = UiStyle.f(_fief, "population") if _fid != "" else 0.0
	if _fid == "":
		for p: Dictionary in picked:
			popn += UiStyle.f(p, "population")
	_land_sum.text = "%d parcels  ·  %s souls\nA month: %s" % [picked.size(), UiStyle.fmt_num(popn), LandApi.yields_text(y)]
	# Lord card
	UiStyle.clear(_lord_box)
	if _cand.is_empty():
		_lord_box.add_child(UiStyle.bold("Choose a lord", UiStyle.GOLD_BRIGHT, 32))
		_lord_box.add_child(UiStyle.para("Council, generals, nobles, or raise a commoner.", UiStyle.INK_DIM, 28))
	else:
		var row := UiStyle.hbox(14)
		_lord_box.add_child(row)
		row.add_child(PortraitBadge.new(UiStyle.s(_cand, "name"), 64.0))
		var nv := UiStyle.vbox(0)
		nv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(nv)
		var nl := UiStyle.bold(UiStyle.s(_cand, "name"), UiStyle.INK, 32)
		nl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		nv.add_child(nl)
		var kind: String = UiStyle.s(_cand, "kind")
		nv.add_child(UiStyle.label(str(LandApi.KIND_NAMES.get(kind, UiStyle.humanize(kind))), &"", UiStyle.INK_DIM, 28))
		_lord_box.add_child(UiBar.row("Loyalty", UiStyle.f(_cand, "loyalty", 50.0), UiStyle.GOLD, true, 150.0))
		_lord_box.add_child(UiBar.row("Ambition", UiStyle.f(_cand, "ambition", 30.0), UiStyle.BAD.lerp(UiStyle.GOLD, 0.4), false, 150.0))
		if kind != "lord":
			_lord_box.add_child(UiStyle.para(LandApi.take_text(_cand), UiStyle.INK, 28))
	# Projection
	UiStyle.clear(_proj)
	var tax: float = float(_tax.value())
	var levy: float = float(_levy.value())
	var pr: Dictionary = LandApi.project(y, tax, levy, UiStyle.f(_cand, "loyalty", 50.0), UiStyle.s(_cand, "kind"))
	_proj.add_child(_proj_row("To your treasury", "%s gold a month" % UiStyle.fmt_num(UiStyle.f(pr, "tax")), UiStyle.GOLD_BRIGHT))
	_proj.add_child(_proj_row("Levies", "%s men a month" % _one_dp(UiStyle.f(pr, "levy")), UiStyle.INK))
	if not _cand.is_empty():
		if UiStyle.s(_cand, "kind") != "lord":
			var now: float = UiStyle.f(pr, "loyalty_now")
			_proj.add_child(_proj_row("On the day", LandApi.loyalty_word(now).capitalize(), LandApi.loyalty_color(now)))
		var later: float = UiStyle.f(pr, "loyalty_settles")
		_proj.add_child(_proj_row("In a year", LandApi.loyalty_word(later).capitalize(), LandApi.loyalty_color(later)))
	var hint: String = "Generous terms buy loyalty. Hard terms fill the treasury, and breed rebels." if tax + levy >= 0.5 else "Light terms: a grateful lord, a thin purse."
	_proj.add_child(UiStyle.para(hint, UiStyle.INK_DIM, 28))
	_grant_btn.disabled = _cand.is_empty() or (_fid == "" and picked.is_empty())

static func _one_dp(v: float) -> String:
	return str(snappedf(v, 0.1))

func _proj_row(caption: String, value: String, color: Color) -> HBoxContainer:
	var h := UiStyle.hbox(12)
	var c := UiStyle.label(caption, &"", UiStyle.INK_DIM, 28)
	c.custom_minimum_size = Vector2(230, 0)
	h.add_child(c)
	h.add_child(UiStyle.bold(value, color, 30))
	return h

func _wire() -> void:
	var right: Array[Control] = [_lord_btn, _tax, _levy, _grant_btn]
	var first: Control = _parcel_btns[0] if not _parcel_btns.is_empty() else null
	FocusUtil.wire_vertical(_parcel_btns, false, null, _lord_btn)
	FocusUtil.wire_vertical(right, false, first, null)
	for c: Control in right:
		if c is Stepper:
			FocusUtil.link(c, SIDE_LEFT, c)   # d-pad left/right steps the value
			FocusUtil.link(c, SIDE_RIGHT, c)

func default_focus() -> Control:
	if _ceremony:
		return _ceremony_btn
	if not _parcel_btns.is_empty() and _picked.is_empty():
		return _parcel_btns[0]
	if _cand.is_empty():
		return _lord_btn
	return _grant_btn if not _grant_btn.disabled else _tax

# ------------------------------------------------------------- sealing
func _say(text: String) -> void:
	_note.text = text
	_note.visible = text != ""
	if text != "":
		AudioDirector.ui(&"error")

func _seal() -> void:
	var ct: Dictionary = {"tax_share": float(_tax.value()), "levy_share": float(_levy.value())}
	if UiStyle.s(_fief, "lord_id") != "":
		var r0: Dictionary = LandApi._call(&"set_fief_contract", [_fid, ct])
		if not bool(r0.get("ok", false)):
			_say(UiStyle.s(r0, "message", "The lord will not sign."))
			return
		AudioDirector.ui(&"decree")
		Haptics.pulse(&"decree")
		Overlays.toast(UiStyle.s(r0, "message", "The new terms are sealed."), &"good")
		_done()
		return
	if _fid == "":
		var ids: Array = []
		for p: Dictionary in _picked_parcels():
			ids.append(UiStyle.s(p, "id"))
		var r1: Dictionary = LandApi._call(&"create_fief", [ids])
		if not bool(r1.get("ok", false)):
			_say(UiStyle.s(r1, "message", "That land cannot be made a fief."))
			return
		_fid = UiStyle.s(r1, "fief_id")
	var r2: Dictionary = LandApi._call(&"grant_fief", [_fid, UiStyle.s(_cand, "char_id"), ct])
	if not bool(r2.get("ok", false)):
		_say(UiStyle.s(r2, "message", "The grant fails."))
		return
	_investiture(r2)

## A short ceremony: the new banner drops, the lord kneels, the hall reacts.
func _investiture(r: Dictionary) -> void:
	_ceremony = true
	_fief = LandApi.fief(_fid)
	UiStyle.clear(body)
	set_title("Investiture", UiStyle.s(_fief, "name"))
	var col := UiStyle.vbox(16)
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(col)
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(200, 260)
	holder.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	holder.clip_contents = true
	col.add_child(holder)
	var sig := SigilBadge.new()
	sig.size = Vector2(190, 220)
	sig.position = Vector2(5, -240)
	sig.set_sigil(UiStyle.dict(_fief, "house"))
	holder.add_child(sig)
	var lord_row := UiStyle.hbox(18)
	lord_row.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_child(lord_row)
	lord_row.add_child(PortraitBadge.new(UiStyle.s(_fief, "lord_name"), 76.0))
	var kneel := UiStyle.italic_label("kneels before the throne", UiStyle.INK_DIM, 30)
	kneel.autowrap_mode = TextServer.AUTOWRAP_OFF
	kneel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	lord_row.add_child(kneel)
	var rise := UiStyle.label("Rise, %s" % UiStyle.s(_fief, "lord_name"), &"", UiStyle.GOLD_BRIGHT, 56)
	rise.add_theme_font_override(&"font", UiStyle.FONT_HEAD)
	rise.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rise.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rise.modulate.a = 0.0
	col.add_child(rise)
	var house: String = UiStyle.s(UiStyle.dict(_fief, "house"), "name")
	var sub := UiStyle.para("Lord of %s%s." % [UiStyle.s(_fief, "name"), (", first of " + house) if house != "" else ""], UiStyle.INK, 32)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(sub)
	var msg: String = UiStyle.s(r, "message")
	if msg != "":
		var ml := UiStyle.para(msg, UiStyle.INK_DIM, 28)
		ml.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(ml)
	var res := UiStyle.vbox(6)
	col.add_child(res)
	result_lines(res, "", UiStyle.arr(r, "reactions"))
	_ceremony_btn = Button.new()
	_ceremony_btn.text = "So it is sworn"
	_ceremony_btn.custom_minimum_size = Vector2(420, 80)
	_ceremony_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_ceremony_btn.pressed.connect(_done)
	col.add_child(_ceremony_btn)
	set_footer([[&"cross", "So it is sworn"]])
	AudioDirector.ui(&"decree")
	AudioDirector.sfx_2d(&"horn")
	Haptics.pulse(&"decree")
	var tw: Tween = create_tween()
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(sig, "position:y", 20.0, 0.7)
	tw.tween_property(rise, "modulate:a", 1.0, 0.4)
	FocusUtil.focus_deferred(_ceremony_btn)

func is_ceremony() -> bool:
	return _ceremony

func fief_id() -> String:
	return _fid

func handle_back() -> bool:
	if _ceremony:
		_done()
		return true
	return false

func _done() -> void:
	var cb: Variant = args.get("on_done", null)
	var fid: String = _fid
	close()
	if cb is Callable and (cb as Callable).is_valid():
		(cb as Callable).call(fid)
