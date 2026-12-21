extends OverlayBase
## Save / Load: Autosave (load only) + 3 slots. Cross saves or loads,
## Square deletes (with a confirm).

const SLOT_NAMES: Dictionary = {"auto": "Autosave", "slot_1": "Slot 1", "slot_2": "Slot 2", "slot_3": "Slot 3"}

var _mode: String = "load"
var _cards: Array[Control] = []
var _slots: Array[Dictionary] = []
var _list: VBoxContainer
var _focus_index: int = 0

func build() -> void:
	max_size = Vector2(1240, 940)
	_mode = UiStyle.s(args, "mode", "load")
	set_title("Save Game" if _mode == "save" else "Load Game")
	var sc := UiStyle.scroller()
	body.add_child(sc)
	_list = UiStyle.vbox(12)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(_list)
	set_footer([[&"cross", "Save" if _mode == "save" else "Load"], [&"square", "Delete"], [&"circle", "Back"]])
	_rebuild()

func default_focus() -> Control:
	if _cards.is_empty():
		return null
	return _cards[clampi(_focus_index, 0, _cards.size() - 1)]

func _slot_list() -> Array[Dictionary]:
	var got: Array[Dictionary] = SaveSystem.list_slots()
	var out: Array[Dictionary] = []
	for slot: String in SaveSystem.SLOTS:
		var found: Dictionary = {"slot": slot, "exists": false}
		for d: Dictionary in got:
			if UiStyle.s(d, "slot") == slot:
				found = d
		out.append(found)
	return out

func _rebuild() -> void:
	UiStyle.clear(_list)
	_cards.clear()
	_slots = _slot_list()
	for d: Dictionary in _slots:
		var slot: String = UiStyle.s(d, "slot")
		var exists: bool = bool(d.get("exists", false))
		var card := CardButton.new()
		var row := UiStyle.hbox(24)
		card.content.add_child(row)
		var name_l := UiStyle.bold(str(SLOT_NAMES.get(slot, UiStyle.humanize(slot))), UiStyle.GOLD_BRIGHT, 34)
		name_l.custom_minimum_size.x = 220
		row.add_child(name_l)
		var v := UiStyle.vbox(2)
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(v)
		if exists:
			var house: String = UiStyle.s(d, "house_name", "Unknown house")
			house = UiStyle.house_title(house)
			v.add_child(UiStyle.bold(house, UiStyle.INK, 32))
			var meta: PackedStringArray = []
			if UiStyle.s(d, "date_text") != "":
				meta.append(UiStyle.s(d, "date_text"))
			var when: String = _when(d.get("saved_at", null))
			if when != "":
				meta.append("saved " + when)
			if UiStyle.s(d, "label") != "" and slot == "auto":
				meta.append(UiStyle.s(d, "label"))
			v.add_child(UiStyle.para("  ·  ".join(meta), UiStyle.INK_DIM, 28))
		else:
			v.add_child(UiStyle.label("Empty", &"", UiStyle.INK_FAINT, 32))
		if slot == "auto" and _mode == "save":
			v.add_child(UiStyle.label("Load only. The game writes this one itself.", &"", UiStyle.INK_FAINT, 28))
			card.disabled = true
		elif _mode == "load" and not exists:
			card.disabled = true
		card.pressed.connect(_activate.bind(slot, exists, _cards.size()))
		_list.add_child(card)
		_cards.append(card)
	FocusUtil.wire_vertical(_cards)
	if _mode == "save" and _focus_index == 0 and _cards.size() > 1:
		_focus_index = 1

func _when(v: Variant) -> String:
	if v is int or v is float:
		var unix: int = int(v)
		if unix <= 0:
			return ""
		var dt: Dictionary = Time.get_datetime_dict_from_unix_time(unix + int(Time.get_time_zone_from_system().get("bias", 0)) * 60)
		const MONTHS: PackedStringArray = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
		return "%d %s, %02d:%02d" % [int(dt["day"]), MONTHS[clampi(int(dt["month"]) - 1, 0, 11)], int(dt["hour"]), int(dt["minute"])]
	if v is String:
		return (v as String).replace("T", " ").substr(0, 16)
	return ""

func _focused_index() -> int:
	var fo: Control = FocusUtil.remember(self)
	return _cards.find(fo)

func _activate(slot: String, exists: bool, idx: int) -> void:
	_focus_index = idx
	if _mode == "save":
		if exists:
			confirm("Overwrite %s?" % str(SLOT_NAMES.get(slot, slot)), _save.bind(slot), "Overwrite")
		else:
			_save(slot)
	else:
		AudioDirector.ui(&"confirm")
		if not SaveSystem.load_from(slot):
			Overlays.toast("That save could not be loaded.", &"bad")
			AudioDirector.ui(&"error")

func _save(slot: String) -> void:
	if SaveSystem.save_to(slot):
		Overlays.toast("Game saved to %s." % str(SLOT_NAMES.get(slot, slot)), &"good")
		Haptics.pulse(&"confirm")
	else:
		Overlays.toast("The scribes could not write the save.", &"bad")
		AudioDirector.ui(&"error")
	if is_inside_tree() and not closing:
		_rebuild()
		focus_default()

func on_square() -> bool:
	var idx: int = _focused_index()
	if idx < 0 or idx >= _slots.size():
		return true
	var d: Dictionary = _slots[idx]
	if not bool(d.get("exists", false)):
		AudioDirector.ui(&"error")
		return true
	_focus_index = idx
	var slot: String = UiStyle.s(d, "slot")
	confirm("Delete %s? This cannot be undone." % str(SLOT_NAMES.get(slot, slot)), _delete.bind(slot), "Delete", true)
	return true

func _delete(slot: String) -> void:
	SaveSystem.delete_slot(slot)
	Overlays.toast("Save deleted.", &"info")
	if is_inside_tree() and not closing:
		_rebuild()
		focus_default()
