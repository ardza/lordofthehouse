extends OverlayBase
## The Hall: a hearing staged in the throne hall.
##   1 The petitioner speaks (typed out, up to 3 lines).
##   2 Council whispers: each councillor steps forward with one line of advice
##     and the verdict they back (and a motive tag when the data has one).
##   3 Judgement: verdicts on the left, Gambits (paid in Royal Wit) on the
##     right; the crowd meter shows which factions lean for or against the
##     verdict under the cursor, and the crowd at the back shuffles to match.
##   4 The hall reacts: duel (trial by combat), cheers or jeers, results.
## args: {"letter_id": String}

enum Phase { SPEAK, WHISPER, DECIDE, DUEL, RESULT, EMPTY }

var _phase: int = Phase.SPEAK
var _hearing: Dictionary = {}
var _stage: HallStage
var _vpc: SubViewportContainer
var _vp: SubViewport
var _bubbles: Control
var _bubble: SpeechBubble
var _bubble_target: Node3D
var _meter: CrowdMeter
var _panel: PanelContainer
var _pbody: VBoxContainer
var _title_box: VBoxContainer
var _wit_box: HBoxContainer
var _whisper: int = -1
var _typing: Tween
var _type_label: Label
var _focusables: Array[Control] = []
var _verdict_btns: Array[Control] = []
var _gambit_btns: Array[Control] = []
var _note: String = ""
var _pending_result: Dictionary = {}

func build() -> void:
	max_size = Vector2(4096, 4096)
	title_rule.visible = false
	# A light vignette only: the hall itself should read behind the panels.
	_backdrop.modulate.a = 1.0
	var vig: ShaderMaterial = _backdrop.material as ShaderMaterial
	if vig != null:
		vig.set_shader_parameter(&"dim", 0.1)
		vig.set_shader_parameter(&"edge", 0.6)
	_build_stage()
	_title_box = UiStyle.vbox(0)
	header.add_child(_title_box)
	header.add_child(UiStyle.spacer(0, 0, true))
	_wit_box = UiStyle.hbox(10)
	_wit_box.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	header.add_child(_wit_box)
	_meter = CrowdMeter.new()
	_meter.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_meter.visible = false
	body.add_child(_meter)
	body.add_child(UiStyle.spacer(0, 0, true))
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override(&"panel", UiStyle.box(Color(0.05, 0.04, 0.03, 0.88), Color(UiStyle.GOLD, 0.7), 2, 14, 30, 20))
	body.add_child(_panel)
	_pbody = UiStyle.vbox(12)
	_panel.add_child(_pbody)
	_hearing = CourtApi.hearing(str(args.get("letter_id", "")))
	if not _hearing.is_empty():
		CourtApi.hear(UiStyle.s(_hearing, "id"))
	_stage.set_cast(_hearing, CourtApi.people_models())
	_refresh_header()
	if _hearing.is_empty():
		_show_empty()
	else:
		_show_speak()

func frame_style() -> StyleBox:
	var sb := StyleBoxEmpty.new()
	sb.content_margin_left = 16
	sb.content_margin_right = 16
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	return sb

func _build_stage() -> void:
	_vpc = SubViewportContainer.new()
	_vpc.stretch = true
	_vpc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_vpc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_vpc)
	move_child(_vpc, 0)
	_vp = SubViewport.new()
	_vp.own_world_3d = true
	_vp.msaa_3d = Viewport.MSAA_4X
	_vp.size = Vector2i(get_viewport_rect().size)
	_vpc.add_child(_vp)
	_stage = HallStage.new()
	_vp.add_child(_stage)
	_stage.duel_finished.connect(_on_duel_finished)
	_bubbles = Control.new()
	_bubbles.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bubbles.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_bubbles)

func _process(_delta: float) -> void:
	if _bubble != null and is_instance_valid(_bubble) and _bubble_target != null and is_instance_valid(_bubble_target):
		var p: Vector2 = _stage.screen_pos(_stage.head_position(_bubble_target))
		var vs: Vector2 = Vector2(_vp.size)
		var sc: Vector2 = size / vs if vs.x > 0.0 and vs.y > 0.0 else Vector2.ONE
		_bubble.place(p * sc, size)

func default_focus() -> Control:
	if _phase == Phase.DECIDE and not _verdict_btns.is_empty():
		return _verdict_btns[0]
	return _focusables[0] if not _focusables.is_empty() else null

func _refresh_header() -> void:
	UiStyle.clear(_title_box)
	UiStyle.clear(_wit_box)
	var plate := PanelContainer.new()
	plate.add_theme_stylebox_override(&"panel", UiStyle.box(Color(0.05, 0.04, 0.03, 0.82), Color(UiStyle.GOLD, 0.6), 2, 10, 26, 10))
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title_box.add_child(plate)
	var v := UiStyle.vbox(0)
	plate.add_child(v)
	v.add_child(UiStyle.label(UiStyle.s(_hearing, "title", "The Hall"), &"Heading"))
	var who: String = UiStyle.s(_hearing, "petitioner")
	if who != "":
		v.add_child(UiStyle.label("Before the throne: " + who, &"", UiStyle.INK_DIM, 28))
	if _hearing.has("wit"):
		var wp := PanelContainer.new()
		wp.add_theme_stylebox_override(&"panel", UiStyle.box(Color(0.05, 0.04, 0.03, 0.82), Color(UiStyle.GOLD, 0.6), 2, 10, 20, 10))
		wp.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var h := UiStyle.hbox(12)
		wp.add_child(h)
		h.add_child(UiStyle.label("Royal Wit", &"", UiStyle.INK_DIM, 28))
		h.add_child(WitPips.new(int(UiStyle.f(_hearing, "wit")), int(UiStyle.f(_hearing, "wit_max", 3.0))))
		_wit_box.add_child(wp)

func _clear_panel() -> void:
	UiStyle.clear(_pbody)
	_focusables.clear()
	_verdict_btns.clear()
	_gambit_btns.clear()
	_type_label = null

func _continue_row(text: String, cb: Callable) -> Button:
	var row := UiStyle.hbox(16)
	row.add_child(UiStyle.spacer(0, 0, true))
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(340, 68)
	b.pressed.connect(cb)
	row.add_child(b)
	_pbody.add_child(row)
	_focusables.append(b)
	FocusUtil.wire_vertical(_focusables)
	return b

# ------------------------------------------------------------- 1 speak
func _show_speak() -> void:
	_phase = Phase.SPEAK
	_clear_panel()
	_set_bubble(null)
	_pbody.add_child(UiStyle.bold(UiStyle.s(_hearing, "petitioner", "The petitioner"), UiStyle.GOLD_BRIGHT, 32))
	var lines: Array = UiStyle.arr(_hearing, "lines")
	var parts: PackedStringArray = []
	for i: int in mini(lines.size(), 3):
		parts.append(str(lines[i]))
	_type_label = UiStyle.para("\n".join(parts), UiStyle.INK, 32)
	_type_label.visible_ratio = 0.0
	_pbody.add_child(_type_label)
	_typing = create_tween()
	_typing.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_typing.tween_property(_type_label, "visible_ratio", 1.0, clampf(float(_type_label.text.length()) * 0.028, 0.6, 5.0))
	_continue_row("Continue", _after_speak)
	set_footer([[&"cross", "Continue"], [&"triangle", "Skip to judgement"], [&"circle", "Leave the hall"]])
	if _stage.petitioner != null:
		_stage.look_at_point(_stage.petitioner.position)
	FocusUtil.focus_deferred(default_focus())

func _after_speak() -> void:
	if _type_label != null and _type_label.visible_ratio < 1.0:
		if _typing != null:
			_typing.kill()
		_type_label.visible_ratio = 1.0
		return
	AudioDirector.ui(&"page")
	if UiStyle.arr(_hearing, "council").is_empty():
		_show_decide()
	else:
		_whisper = -1
		_next_whisper()

func on_triangle() -> bool:
	if _phase == Phase.SPEAK or _phase == Phase.WHISPER:
		if _whisper >= 0:
			_stage.step_forward(_whisper, false)
			_whisper = -1
		AudioDirector.ui(&"page")
		_show_decide()
		return true
	return false

# ------------------------------------------------------------- 2 whispers
func _next_whisper() -> void:
	var council: Array = UiStyle.arr(_hearing, "council")
	if _whisper >= 0:
		_stage.step_forward(_whisper, false)
	_whisper += 1
	var count: int = mini(council.size(), _stage.councillors.size())
	if _whisper >= count:
		_whisper = -1
		_show_decide()
		return
	_phase = Phase.WHISPER
	_clear_panel()
	var cd: Dictionary = council[_whisper]
	_stage.step_forward(_whisper, true)
	var chips: Array[Control] = []
	var backs: int = int(cd.get("backs", -1))
	var verdicts: Array = UiStyle.arr(_hearing, "verdicts")
	if backs >= 0 and backs < verdicts.size():
		chips.append(UiStyle.chip("Backs: " + _short(UiStyle.s(verdicts[backs] as Dictionary, "label")), Color(0.55, 0.35, 0.10)))
	if UiStyle.s(cd, "motive") != "":
		chips.append(UiStyle.chip(UiStyle.s(cd, "motive"), Color(0.45, 0.25, 0.60)))
	var seat: String = str(CourtApi.SEAT_NAMES.get(UiStyle.s(cd, "seat"), UiStyle.humanize(UiStyle.s(cd, "seat"))))
	var title: String = UiStyle.s(cd, "name", "A councillor") + ("  ·  " + seat if seat != "" else "")
	_set_bubble(SpeechBubble.new(title, UiStyle.s(cd, "line", "..."), chips), _stage.councillors[_whisper])
	var hdr := UiStyle.hbox(16)
	_pbody.add_child(hdr)
	hdr.add_child(UiStyle.label("The Council Whispers", &"SubHeading"))
	var n := UiStyle.label("%d of %d" % [_whisper + 1, count], &"", UiStyle.INK_DIM, 28)
	n.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hdr.add_child(n)
	_pbody.add_child(UiStyle.para("Your councillors lean in, each with a word for your ear alone.", UiStyle.INK_DIM, 28))
	_continue_row("Next counsel" if _whisper + 1 < count else "To judgement", _on_whisper_next)
	set_footer([[&"cross", "Continue"], [&"triangle", "Skip to judgement"], [&"circle", "Leave the hall"]])
	FocusUtil.focus_deferred(default_focus())

func _on_whisper_next() -> void:
	AudioDirector.ui(&"page")
	_next_whisper()

func _short(t: String) -> String:
	return t if t.length() <= 34 else t.substr(0, 32).strip_edges() + "…"

func _set_bubble(b: SpeechBubble, target: Node3D = null) -> void:
	if _bubble != null and is_instance_valid(_bubble):
		_bubble.queue_free()
	_bubble = b
	_bubble_target = target
	if b != null:
		_bubbles.add_child(b)
		b.modulate.a = 0.0
		var tw: Tween = b.create_tween()
		tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		tw.tween_property(b, "modulate:a", 1.0, 0.25)

# ------------------------------------------------------------- 3 decide
func _show_decide() -> void:
	_phase = Phase.DECIDE
	_clear_panel()
	_set_bubble(null)
	_stage.look_home()
	_meter.set_crowd(UiStyle.arr(_hearing, "crowd"))
	_meter.visible = _meter.has_entries() and not _is_castle_letter()
	var cols := UiStyle.hbox(30)
	_pbody.add_child(cols)
	var left := UiStyle.vbox(10)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.4
	cols.add_child(left)
	left.add_child(UiStyle.label("Your Judgement", &"SubHeading"))
	if _note != "":
		left.add_child(UiStyle.italic_label(_note, UiStyle.GOLD_BRIGHT, 28))
	var verdicts: Array = _options()
	var council: Array = UiStyle.arr(_hearing, "council")
	for k: int in verdicts.size():
		var vd: Dictionary = verdicts[k]
		var i: int = int(vd.get("verdict", k))
		var b := CardButton.new()
		var row := UiStyle.hbox(14)
		b.content.add_child(row)
		var vv := UiStyle.vbox(0)
		vv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(vv)
		var lab := UiStyle.bold(UiStyle.s(vd, "label", "Verdict"), UiStyle.INK, 32)
		lab.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		vv.add_child(lab)
		if UiStyle.s(vd, "hint") != "":
			vv.add_child(UiStyle.para(UiStyle.s(vd, "hint"), UiStyle.INK_DIM, 28))
		var backers := UiStyle.hbox(4)
		backers.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(backers)
		for c: Variant in council:
			if int((c as Dictionary).get("backs", -1)) == i:
				backers.add_child(PortraitBadge.new(UiStyle.s(c as Dictionary, "name"), 46.0, UiStyle.GOLD))
		if UiStyle.s(vd, "action") == "rename":
			b.pressed.connect(_rename_castle)
		else:
			b.pressed.connect(_choose.bind(i))
		b.focus_entered.connect(_preview.bind(i))
		left.add_child(b)
		_verdict_btns.append(b)
	var gambits: Array = UiStyle.arr(_hearing, "gambits") if not _is_castle_letter() else []
	if not gambits.is_empty():
		var right := UiStyle.vbox(10)
		right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cols.add_child(right)
		right.add_child(UiStyle.label("Gambits", &"SubHeading"))
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override(&"h_separation", 12)
		grid.add_theme_constant_override(&"v_separation", 10)
		grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		right.add_child(grid)
		var wit: int = int(UiStyle.f(_hearing, "wit", 0.0))
		for g: Variant in gambits:
			var gd: Dictionary = g
			var gb := CardButton.new()
			var gh := UiStyle.hbox(10)
			gb.content.add_child(gh)
			var gl := UiStyle.bold(UiStyle.s(gd, "label", UiStyle.humanize(UiStyle.s(gd, "id"))), UiStyle.INK, 28)
			gl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			gl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			gh.add_child(gl)
			var cost: int = int(UiStyle.f(gd, "cost", 1.0))
			if cost > 0:
				gh.add_child(WitPips.new(cost, cost, 24.0))
			elif UiStyle.s(gd, "cost_text") != "":
				gh.add_child(UiStyle.label(UiStyle.s(gd, "cost_text"), &"", UiStyle.INK_DIM, 26))
			gb.disabled = not bool(gd.get("enabled", true)) or (_hearing.has("wit") and wit < cost)
			gb.pressed.connect(_gambit.bind(gd))
			gb.focus_entered.connect(_preview_gambit.bind(gd))
			grid.add_child(gb)
			_gambit_btns.append(gb)
		FocusUtil.wire_grid(_gambit_btns, 2, false)
	FocusUtil.wire_vertical(_verdict_btns)
	if not _gambit_btns.is_empty() and not _verdict_btns.is_empty():
		for k: int in _verdict_btns.size():
			FocusUtil.link(_verdict_btns[k], SIDE_RIGHT, _gambit_btns[mini(k * 2, _gambit_btns.size() - 1)])
		for k2: int in range(0, _gambit_btns.size(), 2):
			FocusUtil.link(_gambit_btns[k2], SIDE_LEFT, _verdict_btns[mini(int(k2 / 2.0), _verdict_btns.size() - 1)])
	_focusables.append_array(_verdict_btns)
	_focusables.append_array(_gambit_btns)
	if _focusables.is_empty():
		_continue_row("Leave the hall", close)
	set_footer([[&"dpad", "Weigh"], [&"cross", "Pronounce"], [&"circle", "Leave the hall"]])
	FocusUtil.focus_deferred(default_focus())

# ------------------------------------------------------------- castle names
func _is_castle_letter() -> bool:
	return not UiStyle.dict(_hearing, "castle_name").is_empty()

## The verdict cards. A lord asking leave to name his castle gets Approve /
## Rename (letter wheel) / Refuse instead of the letter's own verdicts.
func _options() -> Array:
	var verdicts: Array = UiStyle.arr(_hearing, "verdicts")
	if not _is_castle_letter():
		return verdicts
	var cn: Dictionary = UiStyle.dict(_hearing, "castle_name")
	var prop: String = UiStyle.s(cn, "proposed", "his name")
	return [
		{"label": "Approve: %s" % prop, "hint": "The lord is pleased, and carves it over the gate.", "verdict": 0},
		{"label": "Rename it yourself", "hint": "Choose the name on the letter wheel. The lord is stung.", "verdict": 1, "action": "rename"},
		{"label": "Refuse: the crown will name it", "hint": "Your herald picks a royal name. The lord is stung.", "verdict": 1},
	]

func _rename_castle() -> void:
	var cn: Dictionary = UiStyle.dict(_hearing, "castle_name")
	AudioDirector.ui(&"confirm")
	Overlays.open(&"name_entry", {"title": "Name the Castle", "subtitle": "The lord proposed %s" % UiStyle.s(cn, "proposed"),
		"prefix": "", "text": "", "suggestions": [UiStyle.s(cn, "proposed")], "confirm_label": "Carve it",
		"on_confirm": _on_castle_named})

func _on_castle_named(nm: String) -> void:
	var fid: String = UiStyle.s(UiStyle.dict(_hearing, "castle_name"), "fief_id")
	var r: Dictionary = LandApi._call(&"approve_castle_name", [fid, false, nm])
	if not r.has("ok"):
		r["ok"] = false
	_apply(CourtApi._result(r))

func _preview(i: int) -> void:
	var verdicts: Array = UiStyle.arr(_hearing, "verdicts")
	var label: String = UiStyle.s(verdicts[i] as Dictionary, "label") if i < verdicts.size() else ""
	_meter.show_verdict(i, "If you rule: " + _short(label))
	var leans: Dictionary = {}
	for c: Variant in UiStyle.arr(_hearing, "crowd"):
		var f: String = UiStyle.s(c as Dictionary, "faction")
		leans[f] = _meter.lean_of(f)
	_stage.crowd_lean(leans)

func _preview_gambit(gd: Dictionary) -> void:
	_meter.show_verdict(-1, UiStyle.s(gd, "desc", UiStyle.s(gd, "label")) if bool(gd.get("enabled", true)) else UiStyle.s(gd, "reason", UiStyle.s(gd, "label")))
	_stage.crowd_lean({})

func _choose(i: int) -> void:
	_apply(CourtApi.resolve(UiStyle.s(_hearing, "id"), i, ""))

func _gambit(gd: Dictionary) -> void:
	AudioDirector.ui(&"confirm")
	_apply(CourtApi.resolve(UiStyle.s(_hearing, "id"), -1, UiStyle.s(gd, "id")))

func _apply(r: Dictionary) -> void:
	if r.is_empty():
		AudioDirector.ui(&"error")
		return
	if not bool(r.get("ok", true)):
		AudioDirector.ui(&"error")
		var why: Array = UiStyle.arr(r, "lines")
		_note = str(why[0]) if not why.is_empty() else "That cannot be done."
		_show_decide()
		return
	_pending_result = r
	var duel: Dictionary = UiStyle.dict(r, "duel")
	if duel.is_empty():
		_show_result(r)
		return
	_phase = Phase.DUEL
	_clear_panel()
	_meter.visible = false
	var a: Dictionary = UiStyle.dict(duel, "a")
	var b: Dictionary = UiStyle.dict(duel, "b")
	_pbody.add_child(UiStyle.label("Trial by Combat", &"SubHeading"))
	_pbody.add_child(UiStyle.bold("%s  against  %s" % [UiStyle.s(a, "name", "A champion"), UiStyle.s(b, "name", "A champion")], UiStyle.INK, 32))
	_pbody.add_child(UiStyle.para("Steel will decide what words could not.", UiStyle.INK_DIM, 28))
	var hold := _continue_row("Watch the duel", func() -> void: pass)
	set_footer([[&"dpad", "Watch"]])
	FocusUtil.focus_deferred(hold)
	AudioDirector.sfx_2d(&"horn")
	Haptics.pulse(&"horn")
	_stage.play_duel(UiStyle.s(a, "model"), UiStyle.s(b, "model"), UiStyle.s(duel, "winner", "a") == "a")

func _on_duel_finished() -> void:
	if _phase == Phase.DUEL:
		_show_result(_pending_result)

# ------------------------------------------------------------- 4 result
func _show_result(r: Dictionary) -> void:
	_phase = Phase.RESULT
	_clear_panel()
	_meter.visible = false
	_stage.crowd_lean({})
	Haptics.pulse(&"decree")
	AudioDirector.ui(&"decree")
	var kinds: Dictionary = {}
	var reactions: Array = UiStyle.arr(r, "reactions")
	for re: Variant in reactions:
		var rd: Dictionary = re
		var d: float = UiStyle.f(rd, "delta")
		kinds[UiStyle.s(rd, "faction")] = "cheer" if d > 0.0 else ("jeer" if d < -2.0 else "murmur")
	var overall: String = UiStyle.s(r, "crowd", "murmur")
	_stage.crowd_react(kinds, overall)
	if overall == "cheer" or kinds.values().has("cheer"):
		AudioDirector.sfx_2d(&"cheer")
	_pbody.add_child(UiStyle.label("The Crown Has Spoken", &"SubHeading"))
	var parts: PackedStringArray = []
	if UiStyle.s(r, "message") != "":
		parts.append(UiStyle.s(r, "message"))
	for l: Variant in UiStyle.arr(r, "lines"):
		if parts.size() >= 3:
			break
		if str(l).strip_edges() != "":
			parts.append(str(l))
	var res := UiStyle.vbox(8)
	_pbody.add_child(res)
	result_lines(res, "\n".join(parts), [])
	var fx: Array = UiStyle.arr(r, "effects")
	if not fx.is_empty():
		_pbody.add_child(CourtApi.effect_flow(fx))
	_continue_row("Return to the docket", close)
	set_footer([[&"cross", "Return to the docket"]])
	FocusUtil.focus_deferred(default_focus())

func _show_empty() -> void:
	_phase = Phase.EMPTY
	_clear_panel()
	_pbody.add_child(UiStyle.para("The hall is empty. No one waits to be heard today.", UiStyle.INK, 30))
	_continue_row("Leave the hall", close)
	set_footer([[&"cross", "Leave"], [&"circle", "Back"]])
	FocusUtil.focus_deferred(default_focus())

## Circle leaves the hall (the letter stays on the docket), except mid-duel.
func handle_back() -> bool:
	return _phase == Phase.DUEL

## For tests: which step of the hearing is showing.
func phase_name() -> String:
	return ["speak", "whisper", "decide", "duel", "result", "empty"][_phase]
