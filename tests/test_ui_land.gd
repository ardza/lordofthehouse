extends RefCounted
## Fiefs, castles and armies through the UI against the real sim: grant a
## fief (land, lord, terms, investiture), read it in the Codex, answer a
## castle-name letter with the letter wheel, revoke the fief behind a
## confirm, and dispatch a host with an ETA.

var f: Array[String] = []
var tree: SceneTree
var ov: Node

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
	Game.new_campaign("House Fiefwell", {"emblem": "tower", "primary": Color(0.2, 0.3, 0.6), "secondary": Color(0.85, 0.75, 0.5)}, "coin_charter", 31)
	var fid: String = await _grant()
	if fid != "":
		await _codex(fid)
		await _castle_letter(fid)
		await _revoke(fid)
	await _armies()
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

func _frames(n: int) -> void:
	for i: int in n:
		await tree.process_frame

func _texts(n: Node, out: PackedStringArray) -> void:
	if n is Label:
		out.append((n as Label).text)
	elif n is Button:
		out.append((n as Button).text)
	for ch: Node in n.get_children():
		_texts(ch, out)

func _all_text(n: Node) -> String:
	var out: PackedStringArray = []
	_texts(n, out)
	return "\n".join(out)

func _focus_inside(o: Control) -> bool:
	var fo: Control = tree.root.gui_get_focus_owner()
	return fo != null and o.is_ancestor_of(fo)

## Up to three free crown parcels that touch.
func _land() -> Array:
	var by_id: Dictionary = {}
	var free: Array = []
	for p: Dictionary in Game.get_parcels():
		by_id[String(p["id"])] = p
		if bool(p["crown"]) and String(p["fief_id"]) == "" and not bool(p["seat"]):
			free.append(String(p["id"]))
	if free.is_empty():
		return []
	var out: Array = [free[0]]
	for pid: Variant in free:
		if out.size() >= 3:
			break
		if out.has(pid):
			continue
		for o: Variant in out:
			if ((by_id[str(o)] as Dictionary)["neighbors"] as Array).has(pid):
				out.append(pid)
				break
	return out

# ------------------------------------------------------------- grant
func _grant() -> String:
	var land: Array = _land()
	if land.is_empty():
		f.append("no free crown land at the start")
		return ""
	var done: Array[String] = []
	var g: Control = ov.call("open", &"grant_fief", {"parcel_ids": land, "on_done": func(id: String) -> void: done.append(id)})
	await _frames(4)
	if g == null or not bool(ov.call("is_open", &"grant_fief")):
		f.append("grant_fief should open")
		return ""
	if not _focus_inside(g):
		f.append("grant_fief: focus should start inside the screen")
	var cands: Array[Dictionary] = Game.get_lord_candidates()
	if cands.is_empty():
		f.append("no lord candidates")
		return ""
	var kinds: Array = []
	for c: Dictionary in cands:
		kinds.append(String(c["kind"]))
	if not kinds.has("commoner"):
		f.append("candidates should include a commoner to raise")
	g.call("_on_lord", cands[0])
	var tax: Stepper = g.get("_tax")
	tax.index = 3   # 15%: a generous lord
	tax.changed.emit(3)
	await _frames(2)
	if not _all_text(g).contains("gold a month"):
		f.append("grant_fief: projected income should show")
	g.call("_seal")
	await _frames(3)
	if not bool(g.call("is_ceremony")):
		f.append("grant_fief: sealing should start the investiture (%s)" % _all_text(g).substr(0, 200))
		return ""
	var fid: String = str(g.call("fief_id"))
	var fief: Dictionary = Game.get_fief(fid)
	if String(fief.get("lord_id", "")) == "":
		f.append("the fief should have a lord after the grant")
	if absf(float((fief["contract"] as Dictionary)["tax_share"]) - 0.15) > 0.001:
		f.append("the chosen tax share should be sealed into the contract")
	var btn: Button = g.get("_ceremony_btn")
	btn.emit_signal(&"pressed")
	await _frames(4)
	if bool(ov.call("is_open", &"grant_fief")):
		f.append("the investiture should close on Cross")
	if done.is_empty() or done[0] != fid:
		f.append("on_done should report the new fief")
	return fid

# ------------------------------------------------------------- codex
func _codex(fid: String) -> void:
	ov.call("close_all")
	await _frames(2)
	var cx: Control = ov.call("open", &"codex", {"tab": "houses", "house_id": "vassal:" + fid})
	await _frames(4)
	var txt: String = _all_text(cx)
	var stage: String = String(Game.get_castle(fid)["stage_name"])
	if not txt.contains(stage):
		f.append("codex: the vassal page should show the castle stage (%s)" % stage)
	if not txt.contains("Terms of Fealty") or not txt.contains("Revoke the fief"):
		f.append("codex: the vassal page should show the terms and a Revoke action")
	ov.call("close_all")
	await _frames(2)

# ------------------------------------------------------------- castle letter
func _castle_letter(fid: String) -> void:
	var c: SimCampaign = Game.sim()
	var cs: Dictionary = SimLand.fief(c, fid)["castle"]
	cs["stage"] = "palisade"
	SimLand._propose_name(c, fid)
	var lid: String = ""
	for l: Dictionary in Game.get_docket():
		if String(l["petition_id"]) == "castle_name":
			lid = String(l["id"])
	if lid == "":
		f.append("castle: no name letter reached the docket")
		return
	var hall: Control = ov.call("open", &"hall", {"letter_id": lid})
	await _frames(4)
	hall.call("on_triangle")
	await _frames(3)
	var txt: String = _all_text(hall)
	for want: String in ["Approve", "Rename it yourself", "Refuse"]:
		if not txt.contains(want):
			f.append("castle letter: missing option '%s'" % want)
	hall.call("_rename_castle")
	await _frames(4)
	var ne: Control = ov.call("top")
	if ne == null or not bool(ov.call("is_open", &"name_entry")):
		f.append("Rename should open the letter wheel")
		return
	if not _focus_inside(ne):
		f.append("name entry: focus should be on the wheel")
	var wheel: LetterWheel = ne.get("_wheel")
	wheel.set_text("Ravenhold")
	wheel.confirm_name()
	await _frames(4)
	if String(Game.get_castle(fid)["name"]) != "Ravenhold":
		f.append("castle should be named Ravenhold (got %s)" % Game.get_castle(fid)["name"])
	if str(hall.call("phase_name")) != "result":
		f.append("hall should show the result after naming (got %s)" % hall.call("phase_name"))
	ov.call("close_all")
	await _frames(2)

# ------------------------------------------------------------- revoke
func _revoke(fid: String) -> void:
	var cx: Control = ov.call("open", &"codex", {"tab": "houses", "house_id": "vassal:" + fid})
	await _frames(4)
	var acts: Array = cx.get("_actions")
	var rb: CardButton = null
	for a: Variant in acts:
		if a is CardButton and _all_text(a as Node).contains("Revoke the fief"):
			rb = a
	if rb == null:
		f.append("revoke: no button")
		return
	rb.emit_signal(&"pressed")
	await _frames(3)
	var conf: Control = ov.call("top")
	if conf == null or not bool(ov.call("is_open", &"confirm")):
		f.append("revoke should ask first")
		return
	if not _all_text(conf).contains("next"):
		f.append("revoke warning should be stark")
	conf.call("_on_yes")
	await _frames(4)
	var fief: Dictionary = Game.get_fief(fid)
	if String(fief.get("lord_id", "")) != "" and not bool(fief.get("rebel", false)):
		f.append("revoke should take the land back (or provoke a revolt)")
	ov.call("close_all")
	await _frames(2)

# ------------------------------------------------------------- armies
func _armies() -> void:
	var dest: String = String(Game.get_provinces()[0]["id"])
	var ao: Control = ov.call("open", &"army_orders", {"dest_id": dest})
	await _frames(4)
	if not _focus_inside(ao):
		f.append("army orders: focus should be on a host")
	if not _all_text(ao).contains("Garrison"):
		f.append("army orders: the home garrison should be listed")
	var before: int = Game.get_armies().size()
	ao.call("_after_general", "")
	await _frames(4)
	if Game.get_armies().size() <= before:
		f.append("army orders: dispatch should put a host in the field (%s)" % _all_text(ao.get("_result_panel") as Node))
		return
	if not _all_text(ao.get("_result_panel") as Node).contains("days"):
		f.append("army orders: the result should give the ETA in days")
	var aid: String = ""
	for a: Dictionary in Game.get_armies():
		if String(a["owner"]) == "player" and String(a["id"]) != "home":
			aid = String(a["id"])
	ao.call("_on_order", "recall", {"id": aid})
	await _frames(3)
	for a2: Dictionary in Game.get_armies():
		if String(a2["id"]) == aid and String(a2["state"]) != "returning":
			f.append("recall should turn the host for home (state %s)" % a2["state"])
