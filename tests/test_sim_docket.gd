extends RefCounted
## The Docket & the Hall: letters, rot, delegation, gambits, echoes, chronicle, saves.

var f: Array[String] = []

func _start(seed_value: int = 77) -> SimCampaign:
	Game.battle_requests_enabled = false
	Game.new_campaign("House Testwick", {"emblem": "stag", "primary": Color.DARK_RED, "secondary": Color.WHITE}, "coin_charter", seed_value)
	var c: SimCampaign = Game.sim()
	(SimDocket.st(c)["docket"] as Array).clear()
	SimDocket.st(c)["next_day"] = 99999
	return c

func run(_tree: SceneTree) -> Array[String]:
	var saved: Dictionary = Game.to_save_dict()
	var saved_flag: bool = Game.battle_requests_enabled
	var saved_dir: String = SaveSystem.save_dir
	SaveSystem.save_dir = "user://test_saves_docket"
	_test_arrivals()
	_test_hearing_shape()
	_test_rot()
	_test_delegate()
	_test_gambits()
	_test_echo()
	_test_major_autosave()
	_test_save_roundtrip()
	_test_data()
	SaveSystem.delete_slot("auto")
	DirAccess.remove_absolute(SaveSystem.save_dir)
	SaveSystem.save_dir = saved_dir
	Game.battle_requests_enabled = saved_flag
	if saved.is_empty():
		Game.clear_campaign()
	else:
		Game.from_save_dict(saved)
	return f

func _test_arrivals() -> void:
	var c: SimCampaign = _start()
	SimDocket.st(c)["next_day"] = c.day() + 1
	var d: Array[Dictionary] = []
	for i: int in 20:
		Game.advance_days(10)
		if not Game.get_docket().is_empty():
			d = Game.get_docket()
	if d.is_empty():
		f.append("letters should arrive over 200 days")
	if d.size() > SimDocket.MAX_DOCKET:
		f.append("docket over capacity: %d" % d.size())
	for it: Dictionary in d:
		for k: String in ["id", "petition_id", "title", "from", "seal", "seal_name", "urgency", "days_left", "summary", "status", "major", "echo"]:
			if not it.has(k):
				f.append("docket item missing %s" % k)
				return
	if Game.get_wit() < 0.0 or Game.get_wit() > 3.0:
		f.append("wit out of range")

func _test_hearing_shape() -> void:
	var c: SimCampaign = _start()
	var id: String = SimDocket.add_letter(c, "goose_dispute")
	Game.docket_action(id, &"hear")
	var h: Dictionary = Game.get_hearing(id)
	for k: String in ["title", "petitioner", "lines", "verdicts", "whispers", "crowd", "crowd_wants", "gambits", "wit", "days_left"]:
		if not h.has(k):
			f.append("hearing missing %s" % k)
	if (h["lines"] as Array).size() > 3:
		f.append("hearing has more than 3 lines")
	if (h["gambits"] as Array).size() != SimDocket.GAMBITS.size():
		f.append("gambits missing")
	for w: Dictionary in h["whispers"]:
		if String(w["advice"]).length() > 110:
			f.append("advice too long: %s" % w["advice"])
	var r: Dictionary = Game.resolve_hearing(id, 0)
	if String(r["message"]) == "" or String(r["message"]).split("\n").size() > 3:
		f.append("verdict message bad")
	if not SimDocket.item(c, id).is_empty():
		f.append("heard letter should leave the docket")
	if Game.get_chronicle().is_empty():
		f.append("goose ruling should enter the chronicle")
	if SimEpithets.stat(c, "tag_goose") < 1.0:
		f.append("goose tag not counted")

func _test_rot() -> void:
	var c: SimCampaign = _start()
	var id: String = SimDocket.add_letter(c, "back_pay")
	var resolved: Array[int] = []
	var cb: Callable = func(_p: String, ch: int) -> void: resolved.append(ch)
	EventBus.petition_resolved.connect(cb)
	Game.docket_action(id, &"ignore")
	Game.advance_days(60)
	EventBus.petition_resolved.disconnect(cb)
	if not SimDocket.item(c, id).is_empty():
		f.append("ignored letter should rot off the docket")
	if not resolved.has(-1):
		f.append("rot should emit petition_resolved(-1)")
	if SimEpithets.stat(c, "neglect") < 1.0:
		f.append("rot should count as neglect")

func _test_delegate() -> void:
	var c: SimCampaign = _start()
	var id: String = SimDocket.add_letter(c, "abbey_roof")
	var bad: Dictionary = Game.docket_action(id, &"delegate", "nobody")
	if bool(bad["ok"]):
		f.append("delegating to nobody should fail")
	var cid: String = c.seat_holder("steward")
	if cid == "":
		cid = c.seat_holder("coin")
	var r: Dictionary = Game.docket_action(id, &"delegate", cid)
	if not bool(r["ok"]) or not SimDocket.item(c, id).is_empty():
		f.append("delegation failed: %s" % r.get("message", ""))
	# A bent delegate is eventually caught by a spymaster.
	var court: Dictionary = SimDocket.st(c)
	(court["delegations"] as Array).append({"day": c.day(), "char_id": cid, "petition_id": "abbey_roof", "verdict": 0, "bent": true, "known": false})
	if c.seat_holder("spymaster") != "":
		for i: int in 40:
			SimDocket.tick_month(c)
		if not bool(c.ch(cid).get("corruption_known", false)):
			f.append("spymaster should uncover a bent ruling within 40 months")
		elif not SimCourt.is_just(c, cid):
			f.append("known corruption should make arrest just")

func _test_gambits() -> void:
	for g: String in SimDocket.GAMBITS:
		var c: SimCampaign = _start(500 + SimDocket.GAMBITS.find(g))
		SimDocket.st(c)["wit"] = 3.0
		var id: String = SimDocket.add_letter(c, "poachers_widow")
		var r: Dictionary = Game.resolve_hearing(id, StringName(g))
		if String(r.get("message", "")) == "":
			f.append("gambit %s gave no message" % g)
		if g == "defer":
			var it: Dictionary = SimDocket.item(c, id)
			if it.is_empty() or not bool(it["deferred"]):
				f.append("defer should keep the letter, marked deferred")
			elif Game.get_wit() != 3.0:
				f.append("defer should not cost wit")
			var again: Dictionary = Game.resolve_hearing(id, &"defer")
			if not SimDocket.item(c, id).is_empty() and int(SimDocket.item(c, id)["deadline"]) > c.day() + 80:
				f.append("defer should only work once: %s" % again["message"])
		else:
			if not SimDocket.item(c, id).is_empty():
				f.append("gambit %s should settle the matter" % g)
			if Game.get_wit() != 2.0:
				f.append("gambit %s should cost one wit" % g)
		if g == "trial_by_combat" and not r.has("duel"):
			f.append("trial by combat should report the duel")
	# No wit, no gambit.
	var c2: SimCampaign = _start()
	SimDocket.st(c2)["wit"] = 0.0
	var id2: String = SimDocket.add_letter(c2, "goose_dispute")
	Game.resolve_hearing(id2, &"royal_jest")
	if SimDocket.item(c2, id2).is_empty():
		f.append("gambit without wit should be refused")

func _test_echo() -> void:
	var c: SimCampaign = _start()
	var id: String = SimDocket.add_letter(c, "envoy_in_black")
	Game.resolve_hearing(id, 0)
	if not SimDocket.has_flag(c, "envoy_truce"):
		f.append("verdict flag not set")
	SimDocket.st(c)["next_day"] = c.day() + 1
	var found: bool = false
	for i: int in 12:
		Game.advance_days(30)
		for it: Dictionary in Game.get_docket():
			if String(it["petition_id"]) == "truce_price":
				found = true
				if not bool(it["echo"]):
					f.append("echo letter should be marked echo")
		if found:
			break
	if not found:
		f.append("the truce should come back to bite (echo) within a year")

func _test_major_autosave() -> void:
	var c: SimCampaign = _start()
	var id: String = SimDocket.add_letter(c, "envoy_in_black")
	SaveSystem.delete_slot("auto")
	var agg: float = float(c.rival()["aggression"])
	Game.resolve_hearing(id, 2)
	if SaveSystem.read_slot("auto").is_empty():
		f.append("major petition should autosave first")
	if float(c.rival()["aggression"]) <= agg:
		f.append("beheading the envoy should anger the rival")

func _test_save_roundtrip() -> void:
	var c: SimCampaign = _start()
	SimDocket.add_letter(c, "goose_dispute")
	SimDocket.add_letter(c, "abbey_roof")
	SimDocket.chronicle(c, "A test entry.")
	var d1: Dictionary = Game.to_save_dict()
	Game.from_save_dict(d1)
	var d2: Dictionary = Game.to_save_dict()
	if JSON.stringify(d1) != JSON.stringify(d2):
		f.append("docket state should round-trip through saves")
	if Game.get_docket().size() != 2:
		f.append("docket lost on load")

func _test_data() -> void:
	var c: SimCampaign = Game.sim()
	for d: Dictionary in Data.table("petitions"):
		var vs: Array = d.get("verdicts", [])
		if vs.size() < 2:
			f.append("%s needs two verdicts" % d["id"])
		for l: Variant in d.get("lines", []):
			if String(l).length() > 95:
				f.append("line too long in %s" % d["id"])
		for m: Variant in d.get("motives", []):
			if c.defs.ref("characters", String((m as Dictionary)["char_id"])).is_empty():
				f.append("%s motive names unknown char" % d["id"])
