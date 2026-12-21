extends RefCounted
## The Docket & The Hall against the real simulation: hear a letter (speech,
## whispers, verdict, result), delegate one, set one aside, play a gambit;
## the Codex shows nothing hidden about a house we have no spies in; an
## earned name opens the naming ceremony.

var f: Array[String] = []
var tree: SceneTree
var ov: Node
var _card: LetterCard

func run(t: SceneTree) -> Array[String]:
	tree = t
	ov = tree.root.get_node("Overlays")
	var saved: Dictionary = Game.to_save_dict()
	var tips: bool = Settings.tutorials_enabled
	var battles: bool = Game.battle_requests_enabled
	var prev_victory: bool = bool(ov.get("_victory_shown"))
	Settings.tutorials_enabled = false
	Game.battle_requests_enabled = false
	ov.set("_victory_shown", true)
	ov.call("close_all")
	Game.new_campaign("House Livewell", {"emblem": "tower", "primary": Color(0.2, 0.3, 0.6), "secondary": Color(0.85, 0.75, 0.5)}, "coin_charter", 21)
	var c: SimCampaign = Game.sim()
	var heard: String = SimDocket.add_letter(c, "goose_dispute")
	var deleg: String = SimDocket.add_letter(c, "back_pay")
	var ignored: String = SimDocket.add_letter(c, "abbey_roof")
	var gamb: String = SimDocket.add_letter(c, "poachers_widow")
	var crowd: String = SimDocket.add_letter(c, "poachers_widow")
	if "" in [heard, deleg, ignored, gamb, crowd]:
		f.append("could not force letters onto the docket")
	else:
		SimDocket.add_wit(c, 3.0)
		await _hear(heard)
		await _delegate(deleg)
		await _ignore(ignored)
		await _gambit(gamb)
		await _crowd(crowd)
	await _codex_hidden(c)
	await _epithet(c)
	ov.call("close_all")
	await _frames(4)
	Settings.tutorials_enabled = tips
	Game.battle_requests_enabled = battles
	ov.set("_victory_shown", prev_victory)
	if saved.is_empty():
		Game.clear_campaign()
	else:
		Game.from_save_dict(saved)
	return f

# ------------------------------------------------------------- helpers
func _frames(n: int) -> void:
	for i: int in n:
		await tree.process_frame

func _texts(n: Node, out: PackedStringArray) -> void:
	if n is Label:
		out.append((n as Label).text)
	elif n is RichTextLabel:
		out.append((n as RichTextLabel).get_parsed_text())
	elif n is Button:
		out.append((n as Button).text)
	for ch: Node in n.get_children():
		_texts(ch, out)

func _all_text(n: Node) -> String:
	var out: PackedStringArray = []
	_texts(n, out)
	return "\n".join(out)

func _on_docket(id: String) -> Dictionary:
	for l: Dictionary in Game.get_docket():
		if String(l["id"]) == id:
			return l
	return {}

func _open_docket_on(id: String) -> Control:
	ov.call("close_all")
	await _frames(2)
	var docket: Control = ov.call("open", &"docket")
	await _frames(3)
	var cards: Array = docket.get("_cards")
	for card: Variant in cards:
		if card is LetterCard and String((card as LetterCard).letter.get("id", "")) == id:
			_card = card as LetterCard
			_card.grab_focus()
			await _frames(1)
			return docket
	f.append("docket: letter %s has no card" % id)
	return null

func _press_focused() -> void:
	var b: Control = tree.root.gui_get_focus_owner()
	if b is BaseButton:
		(b as BaseButton).emit_signal(&"pressed")
	await _frames(2)

func _to_decide(hall: Control, check_whispers: bool) -> void:
	var seen_whisper: bool = false
	var guard: int = 0
	while str(hall.call("phase_name")) in ["speak", "whisper"] and guard < 24:
		guard += 1
		if str(hall.call("phase_name")) == "whisper":
			var txt: String = _all_text(hall)
			var gh: Dictionary = Game.get_hearing(String(hall.get("_hearing")["id"]))
			for w: Variant in gh["whispers"]:
				if txt.contains(CourtApi.clean_advice(String((w as Dictionary)["advice"]), gh["verdicts"])):
					seen_whisper = true
		await _press_focused()
	if check_whispers and not seen_whisper:
		f.append("hall: no councillor's whisper was shown")

func _wait_result(hall: Control) -> String:
	for i: int in 120:
		if str(hall.call("phase_name")) != "duel":
			break
		await tree.create_timer(0.1, true).timeout
	return str(hall.call("phase_name"))

# ------------------------------------------------------------- flows
func _hear(id: String) -> void:
	var docket: Control = await _open_docket_on(id)
	if docket == null:
		return
	_card.emit_signal(&"pressed")
	await _frames(3)
	var hall: Control = ov.call("top")
	if hall == null or not bool(ov.call("is_open", &"hall")):
		f.append("Cross on a letter should open the hall")
		return
	if str(hall.call("phase_name")) != "speak":
		f.append("hall should open on the petitioner (got %s)" % hall.call("phase_name"))
	var h: Dictionary = Game.get_hearing(id)
	var pet: Variant = h["petitioner"]
	var pet_name: String = String((pet as Dictionary)["name"]) if pet is Dictionary else str(pet)
	if not _all_text(hall).contains(pet_name):
		f.append("hall: the petitioner's name should be shown")
	await _to_decide(hall, not (h["whispers"] as Array).is_empty())
	if str(hall.call("phase_name")) != "decide":
		f.append("hall should reach judgement (got %s)" % hall.call("phase_name"))
		return
	hall.call("_choose", 0)
	await _frames(3)
	var ph: String = await _wait_result(hall)
	if ph != "result":
		f.append("a verdict should show the result (got %s)" % ph)
	if not _on_docket(id).is_empty():
		f.append("a judged letter should leave the docket")

func _delegate(id: String) -> void:
	var docket: Control = await _open_docket_on(id)
	if docket == null:
		return
	docket.call("on_square")
	await _frames(3)
	var picker: Control = ov.call("top")
	if picker == null or not bool(ov.call("is_open", &"picker")):
		f.append("Square should offer councillors to delegate to")
		return
	var opts: Array = UiStyle.arr(picker.get("args") as Dictionary, "options")
	if opts.is_empty():
		f.append("no councillor offered for delegation")
		return
	picker.call("_pick", (opts[0] as Dictionary)["value"])
	await _frames(4)
	if not _on_docket(id).is_empty():
		f.append("a delegated letter should leave the docket")
	var panel: Control = docket.get("_result_panel")
	if not panel.visible or _all_text(panel).find("in your stead") < 0:
		f.append("docket: delegation result should be shown")

func _ignore(id: String) -> void:
	var docket: Control = await _open_docket_on(id)
	if docket == null:
		return
	docket.call("on_triangle")
	await _frames(3)
	var conf: Control = ov.call("top")
	if conf == null or not bool(ov.call("is_open", &"confirm")):
		f.append("Triangle should ask before setting a letter aside")
		return
	conf.call("_on_yes")
	await _frames(4)
	if String(_on_docket(id).get("status", "")) != "ignored":
		f.append("a set-aside letter should stay on the docket as ignored")
	var cards: Array = docket.get("_cards")
	var shown: bool = false
	for card: Variant in cards:
		if card is LetterCard and String((card as LetterCard).letter.get("id", "")) == id:
			shown = _all_text(card as Node).contains("Set aside")
	if not shown:
		f.append("docket: an ignored letter should read 'Set aside'")

func _gambit(id: String) -> void:
	var docket: Control = await _open_docket_on(id)
	if docket == null:
		return
	_card.emit_signal(&"pressed")
	await _frames(3)
	var hall: Control = ov.call("top")
	if hall == null or not bool(ov.call("is_open", &"hall")):
		f.append("gambit: the hall did not open")
		return
	await _to_decide(hall, false)
	var wit0: float = Game.get_wit()
	hall.call("_gambit", {"id": "trial_by_combat"})
	await _frames(3)
	var ph: String = await _wait_result(hall)
	if ph != "result":
		f.append("trial by combat should end in a result (got %s)" % ph)
	if Game.get_wit() > wit0 - 0.99:
		f.append("a gambit should spend Royal Wit")
	if not _on_docket(id).is_empty():
		f.append("a letter settled by combat should leave the docket")

## The crowd meter must put a faction on the For side of a verdict that
## favours it, and Against on one that hurts it (e.g. "Pay her from the
## treasury" raises the commoners).
func _crowd(id: String) -> void:
	var docket: Control = await _open_docket_on(id)
	if docket == null:
		return
	_card.emit_signal(&"pressed")
	await _frames(3)
	var hall: Control = ov.call("top")
	if hall == null or not bool(ov.call("is_open", &"hall")):
		f.append("crowd: the hall did not open")
		return
	await _to_decide(hall, false)
	var meter: CrowdMeter = hall.get("_meter")
	var vs: Array = UiStyle.arr(Data.get_def("petitions", "poachers_widow"), "verdicts")
	for i: int in vs.size():
		hall.call("_preview", i)
		var fx: Dictionary = UiStyle.dict(UiStyle.dict(vs[i] as Dictionary, "effects"), "factions")
		for fid: Variant in fx.keys():
			var d: float = float(fx[fid])
			var lean: float = meter.lean_of(str(fid))
			if (d > 0.0 and lean <= 0.0) or (d < 0.0 and lean >= 0.0):
				f.append("crowd: %s should lean %s on verdict %d (got %.2f)" % [fid, "For" if d > 0.0 else "Against", i, lean])
	hall.call("_preview", 0)
	if meter.lean_of("commoners") <= 0.0:
		f.append("crowd: paying the widow should put Commoners on the For side")
	var whisper_txt: String = ""
	for cd: Variant in UiStyle.arr(hall.get("_hearing") as Dictionary, "council"):
		whisper_txt += UiStyle.s(cd as Dictionary, "line")
	for v: Variant in vs:
		if whisper_txt.contains("'" + String((v as Dictionary)["label"]) + "'"):
			f.append("whispers should not quote verdict names in extra quotes")

func _codex_hidden(c: SimCampaign) -> void:
	ov.call("close_all")
	var hid: String = "caddoc"
	var houses: Dictionary = (c.s["intel"] as Dictionary)["houses"]
	for cid: String in c.char_ids():
		if String(c.ch(cid)["side"]) != "player":
			c.ch(cid)["secret_known"] = true
	# What the realm would show with full intel...
	houses[hid]["level"] = 3.0
	var full: Dictionary = Game.get_codex()
	houses[hid]["level"] = 0.0
	var none: Dictionary = Game.get_codex()
	var hidden: PackedStringArray = []
	_diff(_find(full, "houses", hid), _find(none, "houses", hid), hidden)
	var shown_people: Array = []
	for pid: Variant in _find(none, "houses", hid).get("people", []):
		shown_people.append(String(pid))
		_diff(_find(full, "people", String(pid)), _find(none, "people", String(pid)), hidden)
	for pid2: Variant in _find(full, "houses", hid).get("people", []):
		if not shown_people.has(String(pid2)):
			var nm: String = String(_find(full, "people", String(pid2)).get("name", ""))
			if nm != "":
				hidden.append(nm)
	if hidden.is_empty():
		f.append("codex: expected some facts to be hidden at intel 0")
	var views: Array[Dictionary] = [{"tab": "houses", "house_id": hid}]
	for pid3: String in shown_people:
		views.append({"tab": "people", "person_id": pid3})
	for args: Dictionary in views:
		var cx: Control = ov.call("open", &"codex", args)
		await _frames(4)
		var txt: String = _all_text(cx)
		for h: String in hidden:
			if txt.contains(h):
				f.append("codex leaks '%s' at intel 0 (%s)" % [h, args])
		ov.call("close_all")
		await _frames(2)

func _find(cx: Dictionary, key: String, id: String) -> Dictionary:
	for e: Variant in cx.get(key, []):
		if e is Dictionary and String((e as Dictionary).get("id", "")) == id:
			return e
	return {}

## Strings shown at full intel but not at none: these must never be rendered.
func _diff(full: Dictionary, none: Dictionary, out: PackedStringArray) -> void:
	for k: Variant in full.keys():
		var a: Variant = full[k]
		var b: Variant = none.get(k)
		if a is String and String(a).length() > 8 and a != b and not String(a).begins_with("Unknown"):
			out.append(String(a))
		elif a is Array and b is Array:
			for x: Variant in a:
				if x is Dictionary:
					for kk: Variant in (x as Dictionary).keys():
						var s: Variant = (x as Dictionary)[kk]
						if s is String and String(s).length() > 8 and not _in(b as Array, String(s)) and not String(s).begins_with("Unknown"):
							out.append(String(s))

func _in(arr: Array, s: String) -> bool:
	for x: Variant in arr:
		if x is Dictionary and (x as Dictionary).values().has(s):
			return true
	return false

func _epithet(c: SimCampaign) -> void:
	ov.call("close_all")
	await _frames(2)
	SimEpithets.bump(c, "sieges_survived")
	SimEpithets.check_deeds(c)
	Game.advance_days(1)
	await _frames(4)
	if Game.get_epithet().is_empty():
		f.append("epithet: surviving a siege should name the ruler")
		return
	if not bool(ov.call("is_open", &"epithet")):
		f.append("earning a name should open the naming ceremony")
		return
	var top: Control = ov.call("top")
	if top != null and top.has_method("_finish_reveal"):
		top.call("_finish_reveal")
		await _frames(2)
	var name: String = String(Game.get_epithet()["name"])
	if top == null or not _all_text(top).to_upper().contains(name.to_upper()):
		f.append("the ceremony should show the earned name")
	if not CourtApi.styled_ruler_name().contains(name):
		f.append("the styled ruler name should carry the epithet")
