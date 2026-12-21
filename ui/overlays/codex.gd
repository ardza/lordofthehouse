extends OverlayBase
## The Royal Codex: Houses, People, Provinces and Legends of the realm.
## Reads Game.get_codex(). Anything the player's spies have not learned is
## blanked by the simulation and drawn here as smudged ink, never guessed.
## Cross on a member / relation jumps to that entry; Circle walks back.
##
## args: {"tab": "houses"|"people"|"provinces"|"legends"|"chronicle"|"names & deeds",
##        "house_id": String, "person_id": String, "province_id": String}

const TABS: PackedStringArray = ["Houses", "People", "Provinces", "Legends", "Chronicle", "Names & Deeds"]
const T_HOUSES: int = 0
const T_PEOPLE: int = 1
const T_PROVS: int = 2
const T_LEGENDS: int = 3
const T_CHRON: int = 4
const T_NAMES: int = 5

const STANCE_NAMES: Dictionary = {
	"self": "Your House", "ally": "Ally", "friendly": "Friendly", "neutral": "Neutral",
	"wary": "Wary", "hostile": "Hostile", "at_war": "At War",
	"vassal": "Your Vassal", "restless": "Restless Vassal", "rebel": "In Revolt", "liege": "Liege",
}
const UNKNOWN_TEXT: String = "Unknown — your spies know nothing of this"

var _tab: int = T_HOUSES
var _filter: int = 0
var _strip: TabStrip
var _filter_row: HBoxContainer
var _list: VBoxContainer
var _detail: VBoxContainer
var _detail_scroll: ScrollContainer
var _result_panel: PanelContainer
var _result: VBoxContainer
var _cards: Array[Control] = []
var _card_ids: Array[String] = []
var _actions: Array[Control] = []
var _selected: String = ""
var _selected_card: Control
## Back-stack of {tab, sel, filter, focus} for Cross-jumps.
var _history: Array[Dictionary] = []

var _codex: Dictionary = {}
var _houses: Dictionary = {}
var _people: Dictionary = {}
var _provs: Dictionary = {}
var _house_order: Array[String] = []

func build() -> void:
	max_size = Vector2(1760, 980)
	_load_codex()
	set_title("The Royal Codex")
	header.add_child(UiStyle.spacer(0, 0, true))
	_strip = TabStrip.new(TABS)
	_strip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(_strip)
	var main := UiStyle.hbox(24)
	main.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(main)
	var left_col := UiStyle.vbox(10)
	left_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_col.size_flags_stretch_ratio = 0.85
	left_col.custom_minimum_size.x = 540
	main.add_child(left_col)
	_filter_row = UiStyle.hbox(12)
	left_col.add_child(_filter_row)
	var left := UiStyle.scroller()
	left_col.add_child(left)
	_list = UiStyle.vbox(10)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_child(_list)
	var right := PanelContainer.new()
	right.theme_type_variation = &"PanelLight"
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_stretch_ratio = 1.15
	main.add_child(right)
	_detail_scroll = UiStyle.scroller()
	right.add_child(_detail_scroll)
	_detail = UiStyle.vbox(16)
	_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail_scroll.add_child(_detail)
	_result_panel = PanelContainer.new()
	_result_panel.add_theme_stylebox_override(&"panel", UiStyle.box(Color(0.12, 0.09, 0.06, 0.95), UiStyle.GOLD, 2, 10, 24, 12))
	_result_panel.visible = false
	body.add_child(_result_panel)
	_result = UiStyle.vbox(8)
	_result_panel.add_child(_result)
	_apply_args()
	_rebuild()

func _apply_args() -> void:
	var t: String = str(args.get("tab", "")).to_lower()
	var idx: int = Array(TABS).map(func(x: String) -> String: return x.to_lower()).find(t)
	if t == "names":
		idx = T_NAMES
	if idx >= 0:
		_tab = idx
	if str(args.get("person_id", "")) != "":
		_tab = T_PEOPLE
		_selected = str(args["person_id"])
	elif str(args.get("house_id", "")) != "":
		_tab = T_HOUSES
		_selected = str(args["house_id"])
	elif str(args.get("province_id", "")) != "":
		_tab = T_PROVS
		_selected = str(args["province_id"])

func default_focus() -> Control:
	if _selected_card != null and is_instance_valid(_selected_card):
		return _selected_card
	return _cards[0] if not _cards.is_empty() else null

func on_tab(dir: int) -> bool:
	_tab = wrapi(_tab + dir, 0, TABS.size())
	_selected = ""
	_history.clear()
	_result_panel.visible = false
	AudioDirector.ui(&"page")
	_rebuild()
	focus_default()
	return true

func on_square() -> bool:
	if _tab != T_PEOPLE:
		return false
	_filter = wrapi(_filter + 1, 0, _house_order.size() + 1)
	AudioDirector.ui(&"move")
	_selected = ""
	_rebuild()
	focus_default()
	return true

func handle_back() -> bool:
	if not _history.is_empty():
		AudioDirector.ui(&"back")
		var st: Dictionary = _history.pop_back()
		_tab = int(st["tab"])
		_filter = int(st["filter"])
		_selected = str(st["sel"])
		_rebuild()
		var fi: int = int(st["focus"])
		if fi >= 0 and fi < _actions.size():
			_actions[fi].grab_focus()
		else:
			focus_default()
		return true
	var fo: Control = FocusUtil.remember(self)
	if fo != null and fo in _actions and _selected_card != null:
		AudioDirector.ui(&"back")
		_selected_card.grab_focus()
		return true
	return false

# ------------------------------------------------------------- data
func _load_codex() -> void:
	if Game.has_method(&"get_codex"):
		var v: Variant = Game.call(&"get_codex")
		_codex = v if v is Dictionary else {}
	else:
		_codex = _fallback_codex()
	_houses.clear()
	_people.clear()
	_provs.clear()
	_house_order.clear()
	for h: Variant in UiStyle.arr(_codex, "houses"):
		if h is Dictionary and UiStyle.s(h as Dictionary, "id") != "":
			_houses[UiStyle.s(h as Dictionary, "id")] = h
			_house_order.append(UiStyle.s(h as Dictionary, "id"))
	for p: Variant in UiStyle.arr(_codex, "people"):
		if p is Dictionary and UiStyle.s(p as Dictionary, "id") != "":
			_people[UiStyle.s(p as Dictionary, "id")] = p
	for pr: Variant in UiStyle.arr(_codex, "provinces"):
		if pr is Dictionary and UiStyle.s(pr as Dictionary, "id") != "":
			_provs[UiStyle.s(pr as Dictionary, "id")] = pr

## Until the simulation provides get_codex(): a cautious view built from the
## public getters. Rival people get only what any court would know.
func _fallback_codex() -> Dictionary:
	var out: Dictionary = {"houses": [], "people": [], "provinces": [], "lore": []}
	if not Game.has_campaign():
		return out
	var ph: Dictionary = Game.get_player_house()
	var rv: Dictionary = Game.get_rival()
	var rid: String = UiStyle.s(rv, "id", "rival")
	var mine: Array = []
	var theirs: Array = []
	for ch: Dictionary in Game.get_characters("all"):
		var own: bool = UiStyle.s(ch, "side", "player") == "player"
		var p: Dictionary = {"id": UiStyle.s(ch, "id"), "name": UiStyle.s(ch, "name"), "title": UiStyle.s(ch, "title"),
			"house_id": "player" if own else rid, "role": UiStyle.s(ch, "role"), "status": UiStyle.s(ch, "status", "free"),
			"portrait": UiStyle.s(ch, "portrait"), "intel": 3 if own else 1, "relations": [], "notes": []}
		if own:
			p["traits"] = UiStyle.arr(ch, "trait_names")
			p["loyalty"] = UiStyle.f(ch, "loyalty", -1.0)
			p["ambition_text"] = UiStyle.s(ch, "ambition_text")
			p["known_secret_text"] = UiStyle.s(ch, "secret_text")
			p["liege"] = UiStyle.s(ph, "ruler_id") if UiStyle.s(ch, "role") != "ruler" else ""
			var rels: Array = []
			for fid: Variant in UiStyle.arr(ch, "friends"):
				rels.append({"char_id": str(fid), "kind": "friend", "text": ""})
			for rid2: Variant in UiStyle.arr(ch, "rivals"):
				rels.append({"char_id": str(rid2), "kind": "rival", "text": ""})
			p["relations"] = rels
			mine.append(p["id"])
		else:
			p["traits"] = []
			p["loyalty"] = -1.0
			p["ambition_text"] = ""
			p["known_secret_text"] = UiStyle.s(ch, "secret_text")
			theirs.append(p["id"])
		(out["people"] as Array).append(p)
	var my_provs: Array = []
	var rival_provs: Array = []
	for pv: Dictionary in Game.get_provinces():
		var owner: String = UiStyle.s(pv, "owner")
		var hid: String = "player" if owner == "player" else (rid if owner == "rival" else owner)
		(out["provinces"] as Array).append({"id": UiStyle.s(pv, "id"), "name": UiStyle.s(pv, "name"), "owner": hid,
			"loyalty": UiStyle.f(pv, "loyalty"), "rival_loyalty": UiStyle.f(pv, "rival_loyalty"),
			"specialty_text": UiStyle.s(pv, "specialty_text"), "warden_name": UiStyle.s(pv, "warden_name"), "lore": UiStyle.s(pv, "lore")})
		if owner == "player":
			my_provs.append(UiStyle.s(pv, "id"))
		elif owner == "rival":
			rival_provs.append(UiStyle.s(pv, "id"))
	if not ph.is_empty():
		(out["houses"] as Array).append({"id": "player", "name": UiStyle.house_title(UiStyle.s(ph, "name")), "seat": "",
			"sigil": UiStyle.dict(ph, "sigil"), "lore": [], "active": true, "head_id": UiStyle.s(ph, "ruler_id"),
			"people": mine, "provinces": my_provs, "stance_to_player": "self", "intel": 3,
			"relations": [{"house_id": rid, "stance": "hostile", "text": UiStyle.s(rv, "stance_text")}] if not rv.is_empty() else []})
	if not rv.is_empty():
		var colors: Dictionary = UiStyle.dict(rv, "colors")
		var lore_text: String = UiStyle.s(rv, "lore")
		(out["houses"] as Array).append({"id": rid, "name": UiStyle.house_title(UiStyle.s(rv, "name")), "seat": UiStyle.s(rv, "seat"),
			"sigil": {"emblem": UiStyle.s(rv, "sigil", "raven"), "primary": colors.get("primary", Color(0.5, 0.1, 0.1)), "secondary": colors.get("secondary", Color(0.1, 0.1, 0.1))},
			"lore": Array(lore_text.split("\n", false)), "active": not bool(rv.get("defeated", false)), "claimant": bool(rv.get("claimant", false)),
			"head_id": "", "people": theirs, "provinces": rival_provs, "stance_to_player": "hostile", "stance_text": UiStyle.s(rv, "stance_text"),
			"intel": 2, "relations": [], "strength_text": ""})
	return out

func _house(id: String) -> Dictionary:
	var v: Variant = _houses.get(id, {})
	return v if v is Dictionary else {}

func _person(id: String) -> Dictionary:
	var v: Variant = _people.get(id, {})
	return v if v is Dictionary else {}

func _house_name(id: String) -> String:
	var h: Dictionary = _house(id)
	if not h.is_empty():
		return UiStyle.s(h, "name", UiStyle.humanize(id))
	match id:
		"", "independent", "none":
			return "Independent"
	return UiStyle.humanize(id)

static func stance_color(stance: String) -> Color:
	match stance:
		"self":
			return UiStyle.GOLD
		"ally", "vassal":
			return UiStyle.GOOD
		"liege":
			return UiStyle.GOLD
		"restless":
			return Color(0.95, 0.70, 0.30)
		"rebel":
			return UiStyle.BAD
		"friendly":
			return Color(0.36, 0.80, 0.74)
		"wary":
			return Color(0.95, 0.70, 0.30)
		"hostile", "at_war":
			return UiStyle.BAD
	return UiStyle.INK_DIM

static func stance_chip(stance: String) -> PanelContainer:
	var t: String = str(STANCE_NAMES.get(stance, UiStyle.humanize(stance)))
	var c := UiStyle.chip(t, stance_color(stance))
	c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return c

func _intel_of(d: Dictionary) -> int:
	return int(d.get("intel", -1)) if d.has("intel") else -1

## Shows the intel chip only when the data says how well we know them.
func _intel_chip(d: Dictionary) -> Control:
	var lv: int = _intel_of(d)
	if lv < 0:
		return null
	return IntelChip.new(lv, UiStyle.s(d, "intel_text") if UiStyle.s(d, "intel_text").length() <= 14 else "")

func _hidden(d: Dictionary) -> bool:
	var lv: int = _intel_of(d)
	return lv >= 0 and lv < 3

# ------------------------------------------------------------- list
func _rebuild() -> void:
	_strip.current = _tab
	UiStyle.clear(_list)
	UiStyle.clear(_filter_row)
	_filter_row.visible = false
	_cards.clear()
	_card_ids.clear()
	_selected_card = null
	match _tab:
		T_HOUSES:
			for hid: String in _house_order:
				_add_house_card(_house(hid))
			set_footer([[&"dpad", "Choose"], [&"cross", "Open"], [&"l1+r1", "Tabs"], [&"circle", "Back"]])
		T_PEOPLE:
			_filter_row.visible = true
			var fh: String = _filter_house()
			_filter_row.add_child(ButtonGlyph.new(&"square", 34.0))
			_filter_row.add_child(UiStyle.label("Showing:", &"", UiStyle.INK_DIM, 28))
			_filter_row.add_child(UiStyle.bold("All houses" if fh == "" else _house_name(fh), UiStyle.GOLD_BRIGHT, 30))
			for p: Variant in UiStyle.arr(_codex, "people"):
				if p is Dictionary and (fh == "" or UiStyle.s(p as Dictionary, "house_id") == fh):
					_add_person_card(p as Dictionary)
			set_footer([[&"dpad", "Choose"], [&"cross", "Open"], [&"square", "Filter"], [&"l1+r1", "Tabs"], [&"circle", "Back"]])
		T_PROVS:
			for pr: Variant in UiStyle.arr(_codex, "provinces"):
				if pr is Dictionary:
					_add_province_card(pr as Dictionary)
			set_footer([[&"dpad", "Choose"], [&"l1+r1", "Tabs"], [&"circle", "Back"]])
		T_LEGENDS:
			for lg: Variant in UiStyle.arr(_codex, "lore"):
				if lg is Dictionary:
					_add_legend_card(lg as Dictionary)
			set_footer([[&"dpad", "Choose"], [&"l1+r1", "Tabs"], [&"circle", "Back"]])
		T_CHRON:
			var styled: String = CourtApi.styled_ruler_name()
			if styled != "":
				_filter_row.visible = true
				_filter_row.add_child(UiStyle.label("Your people call you", &"", UiStyle.INK_DIM, 28))
				var sl := UiStyle.label(styled, &"", UiStyle.GOLD_BRIGHT, 30)
				sl.add_theme_font_override(&"font", UiStyle.FONT_HEAD)
				_filter_row.add_child(sl)
			var chron: Array[Dictionary] = CourtApi.chronicle()
			for i: int in chron.size():
				_add_chronicle_card(chron[chron.size() - 1 - i], chron.size() - 1 - i)
			set_footer([[&"dpad", "Choose"], [&"l1+r1", "Tabs"], [&"circle", "Back"]])
		T_NAMES:
			_add_name_card()
			if CourtApi.epithet_info().is_empty():
				var ws: Array[Dictionary] = CourtApi.epithet_whispers()
				for wi: int in mini(ws.size(), 3):
					_add_whisper_card(ws[wi], wi)
			set_footer([[&"dpad", "Choose"], [&"l1+r1", "Tabs"], [&"circle", "Back"]])
	if _cards.is_empty():
		var e := empty_card(_empty_text())
		_list.add_child(e)
		_cards.append(e)
		_card_ids.append("")
		e.focus_entered.connect(_select.bind("", e))
	FocusUtil.wire_vertical(_cards)
	var idx: int = maxi(_card_ids.find(_selected), 0)
	_select(_card_ids[idx], _cards[idx])

func _filter_house() -> String:
	return _house_order[_filter - 1] if _filter > 0 and _filter <= _house_order.size() else ""

func _empty_text() -> String:
	match _tab:
		T_PEOPLE:
			return "No one of note is known to you." if _filter == 0 else "You know no one of this house."
		T_PROVS:
			return "No provinces are charted yet."
		T_LEGENDS:
			return "No legends have reached your ears."
		T_CHRON:
			return "No verdict of yours has yet been worth remembering."
	return "No great houses are known to you yet."

func _card_shell(sel_id: String, parchment: bool = false) -> CardButton:
	var card := CardButton.new()
	if parchment:
		card.variant = &"parchment"
	_list.add_child(card)
	_cards.append(card)
	_card_ids.append(sel_id)
	card.focus_entered.connect(_select.bind(sel_id, card))
	card.pressed.connect(_enter_actions)
	return card

func _sigil(h: Dictionary, px: float) -> SigilBadge:
	var sb := SigilBadge.new()
	sb.custom_minimum_size = Vector2(px, px * 1.16)
	sb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sb.set_sigil(UiStyle.dict(h, "sigil"))
	return sb

func _add_house_card(h: Dictionary) -> void:
	var card := _card_shell(UiStyle.s(h, "id"))
	var row := UiStyle.hbox(18)
	card.content.add_child(row)
	row.add_child(_sigil(h, 62.0))
	var v := UiStyle.vbox(4)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(v)
	var nm := UiStyle.bold(UiStyle.s(h, "name", "Unknown House"), UiStyle.INK if bool(h.get("active", true)) else UiStyle.INK_FAINT, 32)
	nm.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	v.add_child(nm)
	var chips := UiStyle.hbox(10)
	v.add_child(chips)
	var stance: String = UiStyle.s(h, "stance_to_player")
	if stance != "":
		chips.add_child(stance_chip(stance))
	if stance != "self":
		var ic: Control = _intel_chip(h)
		if ic != null:
			chips.add_child(ic)

## "Hagen Morcant" + epithet "the Hound" -> "Hagen Morcant the Hound".
func _pname(p: Dictionary) -> String:
	var n: String = UiStyle.s(p, "name", "A stranger")
	var ep: String = UiStyle.s(p, "epithet")
	if ep != "" and not n.contains(ep):
		n += " " + ep
	return n

func _person_badge(p: Dictionary, px: float) -> PortraitBadge:
	var pb := PortraitBadge.new(UiStyle.s(p, "name", "?"), px, PortraitBadge.role_color(UiStyle.s(p, "role")))
	if UiStyle.s(p, "name") == "":
		pb.initials = "?"
	var h: Dictionary = _house(UiStyle.s(p, "house_id"))
	if not h.is_empty():
		pb.fill = UiStyle.col(UiStyle.dict(h, "sigil"), "primary", pb.fill).darkened(0.45)
	return pb

func _add_person_card(p: Dictionary) -> void:
	var card := _card_shell(UiStyle.s(p, "id"))
	var row := UiStyle.hbox(18)
	card.content.add_child(row)
	row.add_child(_person_badge(p, 64.0))
	var v := UiStyle.vbox(0)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(v)
	var nm := UiStyle.bold(_pname(p), UiStyle.INK, 32)
	nm.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	v.add_child(nm)
	var sub: String = UiStyle.s(p, "title")
	var hn: String = _house_name(UiStyle.s(p, "house_id")) if UiStyle.s(p, "house_id") != "" else ""
	if hn != "" and _filter == 0:
		sub = hn if sub == "" else "%s  ·  %s" % [sub, hn]
	if sub != "":
		var sl := UiStyle.label(sub, &"", UiStyle.INK_DIM, 28)
		sl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		v.add_child(sl)
	var status: String = UiStyle.s(p, "status", "free")
	var chip: Control = null
	if status == "dead":
		chip = UiStyle.chip("Dead", UiStyle.INK_FAINT)
	elif status == "dungeon":
		chip = UiStyle.chip("In chains", UiStyle.BAD)
	elif status == "exiled":
		chip = UiStyle.chip("Exiled", UiStyle.INK_FAINT)
	elif UiStyle.f(p, "loyalty", -1.0) >= 0.0:
		var loy: float = UiStyle.f(p, "loyalty")
		chip = UiStyle.chip("Loyal %d" % roundi(loy), UiBar.grade(loy))
	else:
		chip = _intel_chip(p)
	if chip != null:
		chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(chip)

func _add_province_card(pr: Dictionary) -> void:
	var card := _card_shell(UiStyle.s(pr, "id"))
	var row := UiStyle.hbox(18)
	card.content.add_child(row)
	var owner: String = UiStyle.s(pr, "owner")
	var h: Dictionary = _house(owner)
	if not h.is_empty():
		row.add_child(_sigil(h, 50.0))
	var v := UiStyle.vbox(0)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(v)
	v.add_child(UiStyle.bold(UiStyle.s(pr, "name", UiStyle.humanize(UiStyle.s(pr, "id"))), UiStyle.INK, 32))
	v.add_child(UiStyle.label(_house_name(owner), &"", UiStyle.INK_DIM, 28))

func _add_legend_card(lg: Dictionary) -> void:
	var known: bool = bool(lg.get("known", true))
	var card := _card_shell(UiStyle.s(lg, "id"), true)
	var l: Label
	if known:
		l = UiStyle.bold(UiStyle.s(lg, "title", "A legend"), UiStyle.PARCH_INK, 32)
	else:
		l = UiStyle.italic_label("???  (not yet heard)", Color(UiStyle.PARCH_INK, 0.55), 30)
	card.content.add_child(l)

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
	_detail_scroll.scroll_vertical = 0
	if sel_id == "":
		_detail.add_child(UiStyle.para("Choose an entry on the left to read what is known.", UiStyle.INK_DIM, 30))
	else:
		match _tab:
			T_HOUSES:
				_detail_house(_house(sel_id))
			T_PEOPLE:
				_detail_person(_person(sel_id))
			T_PROVS:
				_detail_province(UiStyle.dict(_provs, sel_id))
			T_LEGENDS:
				_detail_legend(sel_id)
			T_CHRON:
				_detail_chronicle(sel_id)
			T_NAMES:
				_detail_names(sel_id)
	_wire_actions()

func _section(text: String) -> void:
	_detail.add_child(UiStyle.spacer(2))
	_detail.add_child(UiStyle.label(text, &"SubHeading"))

func _lines(arr_v: Array, color: Color = UiStyle.INK, limit: int = 3) -> void:
	var n: int = 0
	for line: Variant in arr_v:
		if n >= limit:
			break
		var t: String = str(line).strip_edges()
		if t != "":
			_detail.add_child(UiStyle.para(t, color, 30))
			n += 1

## A focusable row that jumps somewhere when pressed.
func _jump_button(text: String, sub: String, cb: Callable, chip: Control = null, badge: Control = null) -> CardButton:
	var b := CardButton.new()
	var row := UiStyle.hbox(16)
	b.content.add_child(row)
	if badge != null:
		row.add_child(badge)
	var v := UiStyle.vbox(0)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(v)
	var nl := UiStyle.bold(text, UiStyle.INK, 30)
	nl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	v.add_child(nl)
	if sub != "":
		var sl := UiStyle.para(sub, UiStyle.INK_DIM, 28)
		sl.max_lines_visible = 3
		v.add_child(sl)
	if chip != null:
		chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(chip)
	b.pressed.connect(cb)
	_detail.add_child(b)
	_actions.append(b)
	return b

func _detail_house(h: Dictionary) -> void:
	if h.is_empty():
		_detail.add_child(UiStyle.para("Nothing is written of this house.", UiStyle.INK_DIM, 30))
		return
	var hid: String = UiStyle.s(h, "id")
	var stance: String = UiStyle.s(h, "stance_to_player")
	var top := UiStyle.hbox(22)
	_detail.add_child(top)
	top.add_child(_sigil(h, 104.0))
	var nv := UiStyle.vbox(6)
	nv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(nv)
	var nm := UiStyle.label(UiStyle.s(h, "name", "Unknown House"), &"Heading")
	nm.add_theme_font_size_override(&"font_size", 40)
	nm.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	nv.add_child(nm)
	if UiStyle.s(h, "seat") != "":
		nv.add_child(UiStyle.label("Seat: " + UiStyle.s(h, "seat"), &"", UiStyle.INK_DIM, 30))
	var chips := UiStyle.hbox(10)
	nv.add_child(chips)
	if stance != "":
		chips.add_child(stance_chip(stance))
	if stance != "self":
		var ic: Control = _intel_chip(h)
		if ic != null:
			chips.add_child(ic)
	if bool(h.get("claimant", false)):
		chips.add_child(UiStyle.chip("Claims your crown", UiStyle.BAD))
	if not bool(h.get("active", true)):
		chips.add_child(UiStyle.chip("Fallen", UiStyle.INK_FAINT))
	if UiStyle.s(h, "stance_text") != "" and stance != "self":
		_detail.add_child(UiStyle.para(UiStyle.s(h, "stance_text"), stance_color(stance).lerp(UiStyle.INK, 0.5), 30))
	var lore: Array = UiStyle.arr(h, "lore")
	if not lore.is_empty():
		_lines(lore, UiStyle.INK_DIM)
	elif _hidden(h):
		_detail.add_child(InkSmudge.new("Their history is unknown to you."))
	if UiStyle.s(h, "strength_text") != "":
		_detail.add_child(UiStyle.para(UiStyle.s(h, "strength_text"), UiStyle.INK, 30))
	elif _hidden(h) and stance != "self":
		_detail.add_child(InkSmudge.new(UNKNOWN_TEXT, "Strength"))
	if UiStyle.s(h, "kind") == "vassal" and UiStyle.s(h, "fief_id") != "":
		_fief_section(UiStyle.s(h, "fief_id"))
	# Head of house and members
	var head: String = UiStyle.s(h, "head_id")
	var members: Array = UiStyle.arr(h, "people")
	_section("Head of House")
	var hp: Dictionary = _person(head)
	if not hp.is_empty():
		_jump_button(UiStyle.s(hp, "name", "?"), UiStyle.s(hp, "title"), _jump_person.bind(head), null, _person_badge(hp, 56.0))
	else:
		_detail.add_child(InkSmudge.new("Who truly rules them is not known to you." if _hidden(h) else "The seat of this house stands empty."))
	_section("Members")
	var shown: int = 0
	for m: Variant in members:
		var mid: String = str(m)
		if mid == head:
			continue
		var mp: Dictionary = _person(mid)
		if mp.is_empty():
			continue
		_jump_button(UiStyle.s(mp, "name", "?"), UiStyle.s(mp, "title"), _jump_person.bind(mid), null, _person_badge(mp, 56.0))
		shown += 1
	if shown == 0:
		_detail.add_child(InkSmudge.new("Who serves them is unknown to you.") if _hidden(h) else UiStyle.para("No other members of note.", UiStyle.INK_DIM, 28))
	# Relations
	var rels: Array = UiStyle.arr(h, "relations")
	_section("Relations")
	if rels.is_empty():
		_detail.add_child(InkSmudge.new("Their friends and enemies are unknown to you.") if _hidden(h) else UiStyle.para("They keep to themselves.", UiStyle.INK_DIM, 28))
	for r: Variant in rels:
		if not (r is Dictionary):
			continue
		var rd: Dictionary = r
		var other: String = UiStyle.s(rd, "house_id")
		var oh: Dictionary = _house(other)
		var badge: Control = _sigil(oh, 44.0) if not oh.is_empty() else null
		var cb: Callable = _jump_house.bind(other) if not oh.is_empty() else _nothing
		_jump_button(_house_name(other), UiStyle.s(rd, "text"), cb, stance_chip(UiStyle.s(rd, "stance", "neutral")), badge)
	# Lands
	var provs: Array = UiStyle.arr(h, "provinces")
	_section("Lands Held")
	if provs.is_empty():
		_detail.add_child(InkSmudge.new("Their holdings are unknown to you.") if _hidden(h) else UiStyle.para("No lands beyond their seat.", UiStyle.INK_DIM, 28))
	else:
		var flow := HFlowContainer.new()
		flow.add_theme_constant_override(&"h_separation", 10)
		flow.add_theme_constant_override(&"v_separation", 8)
		flow.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_detail.add_child(flow)
		for pid: Variant in provs:
			var pd: Dictionary = UiStyle.dict(_provs, str(pid))
			flow.add_child(UiStyle.chip(UiStyle.s(pd, "name", UiStyle.humanize(str(pid))), Color(0.80, 0.70, 0.50)))
	# Spies and envoys
	if stance != "self" and Game.has_method(&"get_intel_actions"):
		var acts_v: Variant = Game.call(&"get_intel_actions", hid)
		var acts: Array = acts_v if acts_v is Array else []
		if not acts.is_empty():
			_section("Spies & Envoys")
			for a: Variant in acts:
				if a is Dictionary:
					_add_intel_action(hid, a as Dictionary)

func _add_intel_action(hid: String, a: Dictionary) -> void:
	var b := CardButton.new()
	var row := UiStyle.hbox(16)
	b.content.add_child(row)
	var v := UiStyle.vbox(0)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(v)
	v.add_child(UiStyle.bold(UiStyle.s(a, "label", UiStyle.humanize(UiStyle.s(a, "action"))), UiStyle.INK, 30))
	var enabled: bool = bool(a.get("enabled", true))
	var sub: String = UiStyle.s(a, "cost_text") if enabled else UiStyle.s(a, "reason", UiStyle.s(a, "cost_text"))
	if sub != "":
		v.add_child(UiStyle.para(sub, UiStyle.INK_DIM if enabled else UiStyle.BAD.lerp(UiStyle.INK, 0.4), 28))
	b.disabled = not enabled
	b.pressed.connect(_do_intel.bind(hid, UiStyle.s(a, "action")))
	_detail.add_child(b)
	_actions.append(b)

func _do_intel(hid: String, action: String) -> void:
	if not Game.has_method(&"intel_action"):
		AudioDirector.ui(&"error")
		return
	var idx: int = _actions.find(FocusUtil.remember(self))
	var res_v: Variant = Game.call(&"intel_action", hid, action)
	var res: Dictionary = res_v if res_v is Dictionary else {}
	var ok: bool = bool(res.get("ok", false))
	AudioDirector.ui(&"decree" if ok else &"error")
	if ok:
		Haptics.pulse(&"decree")
	_result_panel.visible = true
	result_lines(_result, UiStyle.s(res, "message", "Your agents set out." if ok else "That cannot be done now."), UiStyle.arr(res, "reactions"))
	_load_codex()
	_selected = hid
	_rebuild()
	if idx >= 0 and idx < _actions.size():
		_actions[idx].grab_focus()
	else:
		focus_default()

func _detail_person(p: Dictionary) -> void:
	if p.is_empty():
		_detail.add_child(UiStyle.para("No word of this person reaches your court.", UiStyle.INK_DIM, 30))
		return
	var top := UiStyle.hbox(22)
	_detail.add_child(top)
	top.add_child(_person_badge(p, 104.0))
	var nv := UiStyle.vbox(6)
	nv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(nv)
	var nm := UiStyle.label(_pname(p), &"Heading")
	nm.add_theme_font_size_override(&"font_size", 40)
	nm.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	nv.add_child(nm)
	var sub: PackedStringArray = []
	if UiStyle.s(p, "title") != "":
		sub.append(UiStyle.s(p, "title"))
	if UiStyle.s(p, "house_id") != "":
		sub.append(_house_name(UiStyle.s(p, "house_id")))
	if not sub.is_empty():
		var sl := UiStyle.para("  ·  ".join(sub), UiStyle.INK_DIM, 30)
		nv.add_child(sl)
	var chips := UiStyle.hbox(10)
	nv.add_child(chips)
	var ic: Control = _intel_chip(p)
	var own: bool = _intel_of(p) >= 3
	if ic != null and not own:
		chips.add_child(ic)
	match UiStyle.s(p, "status", "free"):
		"dead":
			chips.add_child(UiStyle.chip("Dead", UiStyle.INK_FAINT))
		"dungeon":
			chips.add_child(UiStyle.chip("In your dungeon", UiStyle.BAD))
		"exiled":
			chips.add_child(UiStyle.chip("Exiled", UiStyle.INK_FAINT))
	# Traits: rumoured ones in italics with a question mark.
	var traits: Array = UiStyle.arr(p, "traits")
	var rumoured: bool = _intel_of(p) == 1
	if not traits.is_empty():
		var flow := HFlowContainer.new()
		flow.add_theme_constant_override(&"h_separation", 10)
		flow.add_theme_constant_override(&"v_separation", 8)
		flow.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_detail.add_child(flow)
		for i: int in mini(traits.size(), 4):
			var t: Variant = traits[i]
			var tname: String = str(t)
			var is_rumour: bool = rumoured
			if t is Dictionary:
				tname = UiStyle.s(t as Dictionary, "name", UiStyle.s(t as Dictionary, "id"))
				is_rumour = bool((t as Dictionary).get("rumoured", rumoured))
			var chip := UiStyle.chip(tname + ("?" if is_rumour else ""), Color(0.80, 0.70, 0.50) if not is_rumour else Color(0.72, 0.64, 0.50))
			if is_rumour:
				(chip.get_child(0) as Label).add_theme_font_override(&"font", UiStyle.italic())
			flow.add_child(chip)
	elif _hidden(p):
		_detail.add_child(InkSmudge.new(UNKNOWN_TEXT, "Nature"))
	# Loyalty
	var loy: float = UiStyle.f(p, "loyalty", -1.0)
	if loy >= 0.0:
		_detail.add_child(UiBar.row("Loyalty", loy, UiStyle.GOLD, true))
		if UiStyle.s(p, "loyalty_text") != "":
			_detail.add_child(UiStyle.para(UiStyle.s(p, "loyalty_text"), UiStyle.INK_DIM, 28))
	else:
		var lt: String = UiStyle.s(p, "loyalty_text")
		_detail.add_child(InkSmudge.new(lt if lt != "" else UNKNOWN_TEXT, "Loyalty"))
	# Ambition
	if UiStyle.s(p, "ambition_text") != "":
		_detail.add_child(UiStyle.para("Wants: " + UiStyle.s(p, "ambition_text"), UiStyle.INK, 30))
	elif _hidden(p):
		_detail.add_child(InkSmudge.new(UNKNOWN_TEXT, "Wants"))
	# Secret
	if UiStyle.s(p, "known_secret_text") != "":
		var sp := PanelContainer.new()
		sp.add_theme_stylebox_override(&"panel", UiStyle.box(Color(0.20, 0.05, 0.05, 0.9), UiStyle.BAD, 3, 10, 22, 12))
		var sv := UiStyle.vbox(6)
		sp.add_child(sv)
		sv.add_child(UiStyle.chip("SECRET", UiStyle.BAD))
		sv.add_child(UiStyle.para(UiStyle.s(p, "known_secret_text"), Color(1.0, 0.80, 0.75), 30))
		_detail.add_child(sp)
	# Liege
	var liege: String = UiStyle.s(p, "liege")
	var lp: Dictionary = _person(liege)
	if not lp.is_empty():
		_section("Sworn To")
		_jump_button(UiStyle.s(lp, "name", "?"), UiStyle.s(lp, "title"), _jump_person.bind(liege), null, _person_badge(lp, 56.0))
	# Relationships
	var rels: Array = UiStyle.arr(p, "relations")
	var rel_shown: int = 0
	for r: Variant in rels:
		if not (r is Dictionary):
			continue
		var rd: Dictionary = r
		var oid: String = UiStyle.s(rd, "char_id")
		var op: Dictionary = _person(oid)
		if op.is_empty():
			continue
		if rel_shown == 0:
			_section("Ties")
		var kind: String = UiStyle.s(rd, "kind")
		var txt: String = UiStyle.s(rd, "text")
		_jump_button(UiStyle.s(op, "name", "?"), txt, _jump_person.bind(oid), _kind_chip(kind), _person_badge(op, 56.0))
		rel_shown += 1
	if rel_shown == 0 and _hidden(p):
		_section("Ties")
		_detail.add_child(InkSmudge.new("Their friends and enemies are unknown to you."))
	var notes: Array = UiStyle.arr(p, "notes")
	if not notes.is_empty():
		_section("Notes")
		_lines(notes, UiStyle.INK_DIM)

func _kind_chip(kind: String) -> Control:
	if kind == "":
		return null
	var c: Color = UiStyle.INK_DIM
	match kind:
		"friend", "ally", "lover", "spouse", "kin", "parent", "child", "sibling":
			c = UiStyle.GOOD
		"rival", "enemy", "feud":
			c = UiStyle.BAD
		"liege", "vassal", "sworn":
			c = UiStyle.GOLD
	return UiStyle.chip(UiStyle.humanize(kind), c)

func _detail_province(pr: Dictionary) -> void:
	if pr.is_empty():
		_detail.add_child(UiStyle.para("This land is not on your maps.", UiStyle.INK_DIM, 30))
		return
	var nm := UiStyle.label(UiStyle.s(pr, "name", "?"), &"Heading")
	nm.add_theme_font_size_override(&"font_size", 40)
	_detail.add_child(nm)
	var owner: String = UiStyle.s(pr, "owner")
	var orow := UiStyle.hbox(14)
	_detail.add_child(orow)
	var oh: Dictionary = _house(owner)
	if not oh.is_empty():
		orow.add_child(_sigil(oh, 44.0))
	orow.add_child(UiStyle.label("Held by", &"", UiStyle.INK_DIM, 30))
	orow.add_child(UiStyle.bold(_house_name(owner), UiStyle.INK, 32))
	if not oh.is_empty():
		orow.add_child(stance_chip(UiStyle.s(oh, "stance_to_player", "neutral")))
	if UiStyle.s(pr, "lore") != "":
		_detail.add_child(UiStyle.italic_label(UiStyle.s(pr, "lore"), UiStyle.INK_DIM, 30))
	_section("Loyalty of the People")
	_loyalty_row("To you", UiStyle.f(pr, "loyalty", -1.0), UiStyle.GOLD)
	_loyalty_row("To the rival", UiStyle.f(pr, "rival_loyalty", -1.0), UiStyle.BAD)
	if UiStyle.s(pr, "specialty_text") != "":
		_section("Known For")
		_detail.add_child(UiStyle.para(UiStyle.s(pr, "specialty_text"), UiStyle.INK, 30))
	_province_fiefs(UiStyle.s(pr, "id"))
	_section("Warden")
	if UiStyle.s(pr, "warden_name") != "":
		_detail.add_child(UiStyle.bold(UiStyle.s(pr, "warden_name"), UiStyle.INK, 30))
	else:
		_detail.add_child(UiStyle.para("No warden holds it for you.", UiStyle.INK_DIM, 28))

# ------------------------------------------------------------- fiefs
## The land a vassal holds: castle, terms, mood, and the crown's levers.
func _fief_section(fid: String) -> void:
	var f: Dictionary = LandApi.fief(fid)
	if f.is_empty():
		return
	var cs: Dictionary = UiStyle.dict(f, "castle")
	_section("The Fief of " + UiStyle.s(f, "name"))
	_detail.add_child(UiStyle.para("%d parcels  ·  %s souls  ·  a month: %s" % [UiStyle.arr(f, "parcels").size(),
		UiStyle.fmt_num(UiStyle.f(f, "population")), LandApi.yields_text(UiStyle.dict(f, "yields"))], UiStyle.INK_DIM, 28))
	_section("Castle")
	var ct := UiStyle.bold(LandApi.castle_title(cs, UiStyle.s(f, "name")), UiStyle.GOLD_BRIGHT, 32)
	ct.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail.add_child(ct)
	_detail.add_child(LandApi.stage_row(cs))
	if int(UiStyle.f(cs, "garrison")) > 0:
		_detail.add_child(UiStyle.para("%d men hold the walls." % int(UiStyle.f(cs, "garrison")), UiStyle.INK_DIM, 28))
	_section("Terms of Fealty")
	var con: Dictionary = UiStyle.dict(f, "contract")
	_detail.add_child(UiStyle.para("Tax %d%%  ·  Levy %d%%" % [roundi(UiStyle.f(con, "tax_share") * 100.0), roundi(UiStyle.f(con, "levy_share") * 100.0)], UiStyle.INK, 30))
	_detail.add_child(UiStyle.para("Pays %s gold and sends %s men a month." % [UiStyle.fmt_num(UiStyle.f(f, "tax")), str(snappedf(UiStyle.f(f, "levy"), 0.1))], UiStyle.INK_DIM, 28))
	_detail.add_child(UiBar.row("Loyalty", UiStyle.f(f, "loyalty"), UiStyle.GOLD, true, 200.0))
	_detail.add_child(UiBar.row("Ambition", UiStyle.f(f, "ambition"), UiStyle.BAD.lerp(UiStyle.GOLD, 0.4), false, 200.0))
	_detail.add_child(UiBar.row("Unrest", UiStyle.f(f, "unrest"), UiStyle.BAD, false, 200.0))
	if bool(f.get("rebel", false)):
		_detail.add_child(UiStyle.chip("In open revolt", UiStyle.BAD))
	_section("The Crown's Hand")
	if UiStyle.s(f, "lord_id") != "" and not bool(f.get("rebel", false)):
		_jump_button("Change the terms", "Tax and levy shares. Harder terms, harder hearts.", _open_grant.bind({"fief_id": fid}))
	if LandApi.stage_index(UiStyle.s(cs, "stage")) >= 2:
		_jump_button("Name the castle" if UiStyle.s(cs, "name") == "" else "Rename the castle", "The crown's name, carved over the gate.",
			_name_castle.bind(fid, UiStyle.s(cs, "name")))
	if UiStyle.s(f, "lord_id") != "":
		var rb := _jump_button("Revoke the fief", "Take the land back. Every lord in the realm will hear of it.", _revoke.bind(fid, f))
		rb.set_accent(UiStyle.BAD)

func _name_castle(fid: String, current: String) -> void:
	AudioDirector.ui(&"confirm")
	Overlays.open(&"name_entry", {"title": "Name the Castle", "prefix": "", "text": current, "confirm_label": "Carve it",
		"on_confirm": func(nm: String) -> void: _land_result(LandApi._call(&"name_castle", [fid, nm]))})

func _revoke(fid: String, f: Dictionary) -> void:
	var walls: String = UiStyle.s(UiStyle.dict(f, "castle"), "stage")
	var warn: String = "Revoke %s from %s?\nHe loses the land and his loyalty with it. Every other lord will wonder if he is next." % [
		UiStyle.s(f, "name"), UiStyle.s(f, "lord_name", "his lord")]
	if walls in ["keep", "castle"]:
		warn += "\nHe holds a %s. If he refuses, it means rebellion." % walls
	confirm(warn, func() -> void: _land_result(LandApi._call(&"revoke_fief", [fid])), "Revoke the fief", true)

func _after_fief(_fid: String) -> void:
	_land_result({})

func _land_result(r: Dictionary) -> void:
	if not r.is_empty():
		var ok: bool = bool(r.get("ok", false))
		AudioDirector.ui(&"decree" if ok else &"error")
		if ok:
			Haptics.pulse(&"decree")
		var msg: String = UiStyle.s(r, "message", "It is done." if ok else "That cannot be done now.")
		if bool(r.get("rebellion", false)):
			msg += "\nHe refuses. His banners are raised against you."
		_result_panel.visible = true
		result_lines(_result, msg, UiStyle.arr(r, "reactions"))
	var keep: String = _selected
	_load_codex()
	_selected = keep
	_rebuild()
	focus_default()

## Fiefs carved from a province, and the crown land still free to give.
func _province_fiefs(pid: String) -> void:
	if not LandApi.has_land():
		return
	var fs: Array[Dictionary] = LandApi.fiefs_in(pid)
	var free: int = 0
	for p: Dictionary in LandApi.free_crown_parcels():
		if UiStyle.s(p, "province_id") == pid:
			free += 1
	if fs.is_empty() and free == 0:
		return
	_section("Fiefs")
	for f: Dictionary in fs:
		var cs: Dictionary = UiStyle.dict(f, "castle")
		var sub: String = "%s  ·  %s" % [UiStyle.s(f, "lord_name", "No lord"), str(LandApi.STAGE_NAMES.get(UiStyle.s(cs, "stage", "none"), ""))]
		if UiStyle.s(cs, "name") != "":
			sub += " of " + UiStyle.s(cs, "name")
		var fid: String = UiStyle.s(f, "id")
		var cb: Callable = _jump_house.bind("vassal:" + fid) if UiStyle.s(f, "lord_id") != "" else _open_grant.bind({"fief_id": fid})
		var chip: Control = UiStyle.chip("Loyalty %d" % roundi(UiStyle.f(f, "loyalty")), LandApi.loyalty_color(UiStyle.f(f, "loyalty"))) if UiStyle.s(f, "lord_id") != "" else UiStyle.chip("Unheld", UiStyle.INK_DIM)
		_jump_button(UiStyle.s(f, "name"), sub, cb, chip)
	if free > 0:
		_jump_button("Grant a fief here", "%d parcels of crown land are free to give." % free, _open_grant.bind({"province_id": pid}))

func _open_grant(a: Dictionary) -> void:
	var a2: Dictionary = a.duplicate()
	a2["on_done"] = _after_fief
	AudioDirector.ui(&"confirm")
	Overlays.open(&"grant_fief", a2)

func _loyalty_row(caption: String, v: float, color: Color) -> void:
	if v < 0.0:
		_detail.add_child(InkSmudge.new(UNKNOWN_TEXT, caption))
	else:
		_detail.add_child(UiBar.row(caption, v, color, false, 200.0))

## Ink on parchment: no glow, no outline.
static func _ink(l: Label) -> Label:
	l.add_theme_color_override(&"font_shadow_color", Color(0, 0, 0, 0))
	l.add_theme_constant_override(&"outline_size", 0)
	l.add_theme_constant_override(&"shadow_outline_size", 0)
	return l

func _detail_legend(lid: String) -> void:
	var lg: Dictionary = {}
	for x: Variant in UiStyle.arr(_codex, "lore"):
		if x is Dictionary and UiStyle.s(x as Dictionary, "id") == lid:
			lg = x
	var known: bool = bool(lg.get("known", true))
	var pc := PanelContainer.new()
	pc.add_theme_stylebox_override(&"panel", UiStyle.parchment_style())
	_detail.add_child(pc)
	var v := UiStyle.vbox(12)
	pc.add_child(v)
	if not known:
		v.add_child(_ink(UiStyle.bold("???", UiStyle.PARCH_INK, 40)))
		v.add_child(_ink(UiStyle.italic_label("This tale has not yet been heard at your court. Listen to petitioners, and send envoys abroad.", Color(UiStyle.PARCH_INK, 0.7), 30)))
		return
	var t := _ink(UiStyle.label(UiStyle.s(lg, "title", "A legend"), &"Heading", UiStyle.PARCH_RED, 38))
	t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(t)
	var n: int = 0
	for line: Variant in UiStyle.arr(lg, "lines"):
		if n >= 3:
			break
		v.add_child(_ink(UiStyle.para(str(line), UiStyle.PARCH_INK, 30)))
		n += 1

# ------------------------------------------------------------- chronicle & names
func _chron_entry(cid: String) -> Dictionary:
	var chron: Array[Dictionary] = CourtApi.chronicle()
	for i: int in chron.size():
		if UiStyle.s(chron[i], "id", "chron:%d" % i) == cid:
			return chron[i]
	return {}

func _add_chronicle_card(e: Dictionary, i: int) -> void:
	var card := _card_shell(UiStyle.s(e, "id", "chron:%d" % i), true)
	var t := UiStyle.bold(UiStyle.s(e, "title", "A judgement"), UiStyle.PARCH_INK, 30)
	t.add_theme_color_override(&"font_shadow_color", Color(0, 0, 0, 0))
	t.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	card.content.add_child(t)
	if UiStyle.s(e, "date_text") != "":
		var d := UiStyle.label(UiStyle.s(e, "date_text"), &"", Color(0.40, 0.29, 0.18), 28)
		d.add_theme_color_override(&"font_shadow_color", Color(0, 0, 0, 0))
		card.content.add_child(d)

func _detail_chronicle(cid: String) -> void:
	var e: Dictionary = _chron_entry(cid)
	var pc := PanelContainer.new()
	pc.add_theme_stylebox_override(&"panel", UiStyle.parchment_style())
	_detail.add_child(pc)
	var v := UiStyle.vbox(12)
	pc.add_child(v)
	var t := _ink(UiStyle.label(UiStyle.s(e, "title", "A judgement"), &"Heading", UiStyle.PARCH_RED, 38))
	t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(t)
	if UiStyle.s(e, "date_text") != "":
		v.add_child(_ink(UiStyle.label(UiStyle.s(e, "date_text"), &"", Color(0.40, 0.29, 0.18), 28)))
	var lines: Array = UiStyle.arr(e, "lines")
	if lines.is_empty() and UiStyle.s(e, "text") != "":
		lines = [UiStyle.s(e, "text")]
	for i: int in mini(lines.size(), 3):
		v.add_child(_ink(UiStyle.para(str(lines[i]), UiStyle.PARCH_INK, 30)))

func _add_name_card() -> void:
	var info: Dictionary = CourtApi.epithet_info()
	var card := _card_shell("name")
	card.content.add_child(UiStyle.label("Your Name", &"", UiStyle.INK_DIM, 28))
	if info.is_empty():
		card.content.add_child(UiStyle.italic_label("Not yet named", UiStyle.INK, 32))
	else:
		var n := UiStyle.label(UiStyle.s(info, "styled"), &"", UiStyle.GOLD_BRIGHT if UiStyle.s(info, "tone") != "shame" else Color(0.85, 0.42, 0.36), 32)
		n.add_theme_font_override(&"font", UiStyle.FONT_HEAD)
		n.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		card.content.add_child(n)

func _add_whisper_card(w: Dictionary, i: int) -> void:
	var card := _card_shell("w:%d" % i)
	card.content.add_child(UiStyle.label("A whisper", &"", UiStyle.INK_FAINT, 28))
	card.content.add_child(UiStyle.italic_label("…%s?" % UiStyle.s(w, "name"), UiStyle.INK_DIM, 32))

func _detail_names(sel: String) -> void:
	var info: Dictionary = CourtApi.epithet_info()
	if sel.begins_with("w:"):
		var ws: Array[Dictionary] = CourtApi.epithet_whispers()
		var wi: int = int(sel.substr(2))
		var w: Dictionary = ws[wi] if wi < ws.size() else {}
		_detail.add_child(UiStyle.italic_label("Some have begun to call you…", UiStyle.INK_DIM, 30))
		var n := UiStyle.label(UiStyle.s(w, "name", "?") + "?", &"", Color(0.82, 0.74, 0.58), 56)
		n.add_theme_font_override(&"font", UiStyle.FONT_HEAD)
		n.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_detail.add_child(n)
		var txt: String = UiStyle.s(w, "text", UiStyle.s(w, "hint"))
		if txt != "":
			_detail.add_child(UiStyle.para(txt, UiStyle.INK, 30))
		_detail.add_child(InkSmudge.new("Nothing is certain. Tavern talk changes with the wind."))
		return
	if info.is_empty():
		var h := UiStyle.label("The realm has not yet named you", &"Heading")
		h.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_detail.add_child(h)
		_detail.add_child(UiStyle.para("Rule a while longer. Your deeds will decide what they call you.", UiStyle.INK, 30))
		_detail.add_child(UiStyle.para("Once it is given, the name is yours for the rest of your reign.", UiStyle.INK_DIM, 28))
		var ws2: Array[Dictionary] = CourtApi.epithet_whispers()
		_section("Whispers")
		if ws2.is_empty():
			_detail.add_child(InkSmudge.new("No one has a name for you yet."))
		for i: int in mini(ws2.size(), 3):
			_detail.add_child(UiStyle.italic_label("…%s?" % UiStyle.s(ws2[i], "name"), Color(0.82, 0.74, 0.58), 32))
		return
	var shame: bool = UiStyle.s(info, "tone") == "shame"
	_detail.add_child(UiStyle.label("Your people call you", &"", UiStyle.INK_DIM, 30))
	var big := UiStyle.label(UiStyle.s(info, "styled"), &"", Color(0.85, 0.42, 0.36) if shame else UiStyle.GOLD_BRIGHT, 52)
	big.add_theme_font_override(&"font", UiStyle.FONT_HEAD)
	big.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail.add_child(big)
	if UiStyle.s(info, "reason") != "":
		_section("Earned For")
		_detail.add_child(UiStyle.para(UiStyle.s(info, "reason"), UiStyle.INK, 30))
	if UiStyle.s(info, "date_text") != "":
		_detail.add_child(UiStyle.label("Named on " + UiStyle.s(info, "date_text"), &"", UiStyle.INK_DIM, 28))
	var fx: Array = UiStyle.arr(info, "effects")
	if not fx.is_empty():
		_section("What It Means")
		var flow := HFlowContainer.new()
		flow.add_theme_constant_override(&"h_separation", 10)
		flow.add_theme_constant_override(&"v_separation", 8)
		flow.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_detail.add_child(flow)
		for e: Variant in fx:
			flow.add_child(CourtApi.effect_chip(e))
	_detail.add_child(UiStyle.italic_label("The name is yours until the end of your reign.", UiStyle.INK_FAINT, 28))

# ------------------------------------------------------------- navigation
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

func _nothing() -> void:
	AudioDirector.ui(&"error")

func _push_history() -> void:
	var fo: Control = FocusUtil.remember(self)
	_history.append({"tab": _tab, "sel": _selected, "filter": _filter, "focus": _actions.find(fo)})
	if _history.size() > 24:
		_history.pop_front()

func _jump_person(pid: String) -> void:
	if _person(pid).is_empty():
		AudioDirector.ui(&"error")
		return
	_jump(T_PEOPLE, pid)

func _jump_house(hid: String) -> void:
	if _house(hid).is_empty():
		AudioDirector.ui(&"error")
		return
	_jump(T_HOUSES, hid)

func _jump(tab: int, sel: String) -> void:
	AudioDirector.ui(&"page")
	_push_history()
	_tab = tab
	_filter = 0
	_selected = sel
	_result_panel.visible = false
	_rebuild()
	if _selected_card != null:
		_selected_card.grab_focus()

## For tests and other screens: which entry is shown and how deep the back-stack is.
func current_entry() -> Dictionary:
	return {"tab": TABS[_tab], "id": _selected, "history": _history.size()}
