extends OverlayBase
## War Council: pick the field General, raise and dismiss troops.
##   Cross = raise a batch, Square = dismiss a batch, L1/R1 = batch size.

const BATCHES: Array[int] = [5, 10, 25]

var _batch_i: int = 1
var _cards: Array[Control] = []
var _ids: Array[String] = []
var _content: VBoxContainer
var _stock: HBoxContainer
var _batch_label: Label
var _result_panel: PanelContainer
var _result: VBoxContainer
var _focus_index: int = 0

func build() -> void:
	max_size = Vector2(1500, 980)
	set_title("War Council", "Raise your host. Choose who leads it.")
	header.add_child(UiStyle.spacer(0, 0, true))
	var bh := UiStyle.hbox(12)
	bh.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bh.add_child(ButtonGlyph.new(&"l1", 36.0))
	_batch_label = UiStyle.bold("", UiStyle.GOLD_BRIGHT, 32)
	bh.add_child(_batch_label)
	bh.add_child(ButtonGlyph.new(&"r1", 36.0))
	header.add_child(bh)
	_stock = UiStyle.hbox(26)
	body.add_child(_stock)
	var sc := UiStyle.scroller()
	body.add_child(sc)
	_content = UiStyle.vbox(12)
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(_content)
	_result_panel = PanelContainer.new()
	_result_panel.add_theme_stylebox_override(&"panel", UiStyle.box(Color(0.12, 0.09, 0.06, 0.95), UiStyle.GOLD, 2, 10, 24, 12))
	_result_panel.visible = false
	body.add_child(_result_panel)
	_result = UiStyle.vbox(6)
	_result_panel.add_child(_result)
	_rebuild()

func default_focus() -> Control:
	if _cards.is_empty():
		return null
	return _cards[clampi(_focus_index, 0, _cards.size() - 1)]

func _batch() -> int:
	return BATCHES[_batch_i]

func on_tab(dir: int) -> bool:
	_batch_i = clampi(_batch_i + dir, 0, BATCHES.size() - 1)
	AudioDirector.ui(&"move")
	_refresh_labels()
	return true

func _refresh_labels() -> void:
	_batch_label.text = "%d at a time" % _batch()
	set_footer([[&"cross", "Raise %d" % _batch()], [&"square", "Dismiss %d" % _batch()], [&"l1+r1", "Batch size"], [&"circle", "Close"]])

func _rebuild() -> void:
	_refresh_labels()
	UiStyle.clear(_stock)
	var res: Dictionary = Game.get_resources()
	for id: StringName in [&"gold", &"iron", &"manpower"]:
		var h := UiStyle.hbox(8)
		h.add_child(ResourceIcon.new(id, 40.0))
		var v: Variant = res.get(id, 0.0)
		h.add_child(UiStyle.bold(UiStyle.fmt_num(float(v) if (v is float or v is int) else 0.0), UiStyle.INK, 32))
		h.add_child(UiStyle.label(str(ResourceIcon.NAMES.get(id, "")), &"", UiStyle.INK_DIM, 28))
		_stock.add_child(h)
	var pop: Dictionary = Game.get_population()
	if pop.has("soldiers"):
		_stock.add_child(UiStyle.chip("Under arms: %d" % int(UiStyle.f(pop, "soldiers")), Color(0.85, 0.55, 0.45)))
	UiStyle.clear(_content)
	_cards.clear()
	_ids.clear()
	# field general
	_content.add_child(UiStyle.label("Field General", &"SubHeading"))
	var gen: Dictionary = Game.get_field_general()
	var gcard := CardButton.new()
	var grow := UiStyle.hbox(18)
	gcard.content.add_child(grow)
	grow.add_child(PortraitBadge.new(UiStyle.s(gen, "name", "?"), 64.0, PortraitBadge.role_color("general")))
	var gv := UiStyle.vbox(0)
	gv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grow.add_child(gv)
	gv.add_child(UiStyle.bold(UiStyle.s(gen, "name", "No one fit to lead"), UiStyle.INK, 32))
	var doc: String = UiStyle.s(gen, "doctrine")
	gv.add_child(UiStyle.label(("Doctrine: " + _doctrine_name(doc)) if doc != "" else "Leads the next battle", &"", UiStyle.INK_DIM, 28))
	grow.add_child(UiStyle.chip("Change", UiStyle.GOLD))
	gcard.pressed.connect(_pick_general)
	_content.add_child(gcard)
	_cards.append(gcard)
	_ids.append("")
	# troops
	_content.add_child(UiStyle.spacer(4))
	_content.add_child(UiStyle.label("Your Host", &"SubHeading"))
	var counts: Dictionary = {}
	for a: Dictionary in Game.get_army():
		counts[UiStyle.s(a, "troop_id")] = int(UiStyle.f(a, "count"))
	for o: Dictionary in Game.get_recruit_options():
		var tid: String = UiStyle.s(o, "troop_id")
		var unlocked: bool = bool(o.get("unlocked", true))
		var card := CardButton.new()
		var row := UiStyle.hbox(20)
		card.content.add_child(row)
		var nv := UiStyle.vbox(0)
		nv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(nv)
		nv.add_child(UiStyle.bold(UiStyle.s(o, "name", UiStyle.humanize(tid)), UiStyle.INK if unlocked else UiStyle.INK_FAINT, 32))
		var desc: String = UiStyle.s(Data.get_def("troops", tid), "desc")
		if desc != "":
			nv.add_child(UiStyle.para(desc, UiStyle.INK_DIM, 28))
		if not unlocked:
			nv.add_child(UiStyle.para(UiStyle.s(o, "reason", "Not yet available."), Color(0.95, 0.6, 0.5), 28))
		var cv := UiStyle.vbox(0)
		cv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(cv)
		var n := UiStyle.bold(str(int(counts.get(tid, 0))), UiStyle.GOLD_BRIGHT, 40)
		n.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		cv.add_child(n)
		var ct := UiStyle.label("each: " + UiStyle.s(o, "cost_text", "-"), &"", UiStyle.INK_DIM, 28)
		ct.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		cv.add_child(ct)
		card.disabled = not unlocked
		card.pressed.connect(_raise.bind(tid, _cards.size()))
		_content.add_child(card)
		_cards.append(card)
		_ids.append(tid)
	if _cards.size() == 1:
		_content.add_child(UiStyle.para("No troops can be raised yet.", UiStyle.INK_DIM, 30))
	FocusUtil.wire_vertical(_cards)

func _doctrine_name(id: String) -> String:
	return UiStyle.s(Data.get_def("doctrines", id), "name", UiStyle.humanize(id))

func _pick_general() -> void:
	var options: Array = [{"label": "The Marshal", "hint": "Whoever holds the Marshal's seat leads.", "value": ""}]
	for g: Dictionary in Game.get_characters("generals"):
		if UiStyle.s(g, "status", "free") != "free":
			continue
		var d: String = UiStyle.s(g, "doctrine")
		options.append({"label": UiStyle.s(g, "name", "?"), "hint": _doctrine_name(d) if d != "" else UiStyle.s(g, "title"), "value": UiStyle.s(g, "id")})
	AudioDirector.ui(&"confirm")
	Overlays.open(&"picker", {"title": "Who leads the host?", "options": options,
		"on_pick": func(v: Variant) -> void:
			if Game.set_field_general(str(v)):
				Haptics.pulse(&"decree")
				_after(true, "%s will lead the next battle." % UiStyle.s(Game.get_field_general(), "name", "Your general"), 0)
			else:
				_after(false, "They cannot lead right now.", 0)})

func _raise(tid: String, idx: int) -> void:
	var r: Dictionary = Game.recruit(tid, _batch())
	_after(bool(r.get("ok", false)), UiStyle.s(r, "message"), idx)

func on_square() -> bool:
	var fo: Control = FocusUtil.remember(self)
	var idx: int = _cards.find(fo)
	if idx <= 0:
		AudioDirector.ui(&"error")
		return true
	var r: Dictionary = Game.dismiss_troops(_ids[idx], _batch())
	_after(bool(r.get("ok", false)), UiStyle.s(r, "message"), idx)
	return true

func _after(ok: bool, msg: String, idx: int) -> void:
	if ok:
		Haptics.pulse(&"confirm")
		AudioDirector.ui(&"confirm")
	else:
		AudioDirector.ui(&"error")
	_focus_index = idx
	if not is_inside_tree() or closing:
		return
	_rebuild()
	_result_panel.visible = msg != ""
	result_lines(_result, msg, [])
	focus_default()
