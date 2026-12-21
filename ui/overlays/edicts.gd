extends OverlayBase
## Edicts of the Realm: standing laws with an on/off toggle each.

var _cards: Array[Control] = []
var _ids: Array[String] = []
var _result_panel: PanelContainer
var _result: VBoxContainer
var _list: VBoxContainer
var _focus_index: int = 0

func build() -> void:
	max_size = Vector2(1400, 960)
	set_title("Edicts of the Realm", "Standing laws. Each has a price.")
	var sc := UiStyle.scroller()
	body.add_child(sc)
	_list = UiStyle.vbox(12)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(_list)
	_result_panel = PanelContainer.new()
	_result_panel.add_theme_stylebox_override(&"panel", UiStyle.box(Color(0.12, 0.09, 0.06, 0.95), UiStyle.GOLD, 2, 10, 24, 12))
	_result_panel.visible = false
	body.add_child(_result_panel)
	_result = UiStyle.vbox(6)
	_result_panel.add_child(_result)
	set_footer([[&"dpad_ud", "Choose"], [&"cross", "Enact / Repeal"], [&"circle", "Close"]])
	_rebuild()

func default_focus() -> Control:
	if _cards.is_empty():
		return null
	return _cards[clampi(_focus_index, 0, _cards.size() - 1)]

func _rebuild() -> void:
	UiStyle.clear(_list)
	_cards.clear()
	_ids.clear()
	for e: Dictionary in Game.get_edicts():
		var active: bool = bool(e.get("active", false))
		var card := CardButton.new()
		card.selected = active
		var row := UiStyle.hbox(24)
		card.content.add_child(row)
		var v := UiStyle.vbox(4)
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(v)
		v.add_child(UiStyle.bold(UiStyle.s(e, "name", "Edict"), UiStyle.GOLD_BRIGHT if active else UiStyle.INK, 34))
		var desc: String = UiStyle.s(e, "desc")
		if desc != "":
			v.add_child(UiStyle.para(desc, UiStyle.INK, 30))
		var eff: String = UiStyle.s(e, "effects_text")
		if eff != "":
			v.add_child(UiStyle.para(eff, UiStyle.INK_DIM, 28))
		var side := UiStyle.vbox(4)
		side.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		side.custom_minimum_size.x = 150
		row.add_child(side)
		var pill := TogglePill.new()
		pill.on = active
		pill.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		side.add_child(pill)
		var st := UiStyle.label("In force" if active else "Not enacted", &"", UiStyle.GOOD if active else UiStyle.INK_FAINT, 28)
		st.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		side.add_child(st)
		var idx: int = _cards.size()
		card.pressed.connect(_toggle.bind(UiStyle.s(e, "id"), not active, idx))
		_list.add_child(card)
		_cards.append(card)
		_ids.append(UiStyle.s(e, "id"))
	if _cards.is_empty():
		var empty := empty_card("No edicts have been drafted yet.")
		_list.add_child(empty)
		_cards.append(empty)
	FocusUtil.wire_vertical(_cards)

func _toggle(id: String, active: bool, idx: int) -> void:
	var msg: String = Game.set_edict_active(id, active)
	Haptics.pulse(&"decree")
	AudioDirector.ui(&"decree")
	_focus_index = idx
	_rebuild()
	_result_panel.visible = true
	if msg == "":
		msg = "The edict is proclaimed." if active else "The edict is repealed."
	result_lines(_result, msg, [])
	focus_default()
