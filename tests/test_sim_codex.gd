extends RefCounted
## Royal Codex + intel: shape, no leaks at any intel level, spies, stances, lore.

var f: Array[String] = []

func _start(boon: String = "coin_charter", seed_value: int = 2024) -> void:
	Game.battle_requests_enabled = false
	Game.new_campaign("House Testwick", {"emblem": "key", "primary": Color.NAVY_BLUE, "secondary": Color.SILVER}, boon, seed_value)

func run(_tree: SceneTree) -> Array[String]:
	var saved: Dictionary = Game.to_save_dict()
	var saved_flag: bool = Game.battle_requests_enabled
	_test_shape()
	_test_no_leaks()
	_test_spy()
	_test_stances()
	_test_lore()
	Game.battle_requests_enabled = saved_flag
	if saved.is_empty():
		Game.clear_campaign()
	else:
		Game.from_save_dict(saved)
	return f

func _house(cx: Dictionary, hid: String) -> Dictionary:
	for h: Dictionary in cx["houses"]:
		if String(h["id"]) == hid:
			return h
	return {}

func _person(cx: Dictionary, cid: String) -> Dictionary:
	for p: Dictionary in cx["people"]:
		if String(p["id"]) == cid:
			return p
	return {}

func _test_shape() -> void:
	_start()
	var cx: Dictionary = Game.get_codex()
	for k: String in ["houses", "people", "provinces", "lore"]:
		if not cx.has(k):
			f.append("codex missing %s" % k)
	if (cx["houses"] as Array).size() != 5:
		f.append("expected 5 houses, got %d" % (cx["houses"] as Array).size())
	for h: Dictionary in cx["houses"]:
		for k: String in ["id", "name", "seat", "sigil", "lore", "active", "claimant", "head_id", "people", "provinces",
				"stance_to_player", "stance_text", "relations", "strength_text", "intel", "intel_text"]:
			if not h.has(k):
				f.append("house %s missing %s" % [h.get("id", "?"), k])
		if not ((h["sigil"] as Dictionary)["primary"] is Color):
			f.append("sigil colour must be Color")
		if (h["lore"] as Array).size() > 3:
			f.append("house lore too long")
		var ppl: Array = h["people"]
		if String(h["id"]) != "player" and (ppl.size() < 2 or ppl.size() > 5):
			f.append("house %s shows %d people" % [h["id"], ppl.size()])
		if not ppl.has(h["head_id"]):
			f.append("house %s head not listed" % h["id"])
	if String(_house(cx, "player")["stance_to_player"]) != "self":
		f.append("player stance should be self")
	for hid: String in ["aldermere", "caddoc", "sabine"]:
		var h: Dictionary = _house(cx, hid)
		if bool(h["active"]) or not String(h["stance_to_player"]) in ["neutral", "wary"]:
			f.append("distant house %s should be inactive and neutral/wary (%s)" % [hid, h["stance_to_player"]])
	if not bool(_house(cx, "morcant")["claimant"]):
		f.append("Morcant should hold a claimant")
	for p: Dictionary in cx["people"]:
		for k: String in ["id", "name", "title", "house_id", "role", "status", "portrait", "traits", "loyalty_text", "loyalty",
				"liege", "ambition_text", "relations", "known_secret_text", "notes", "intel", "intel_text"]:
			if not p.has(k):
				f.append("person %s missing %s" % [p.get("id", "?"), k])
		if (p["notes"] as Array).size() > 2:
			f.append("too many notes on %s" % p["id"])
	var own: Dictionary = _person(cx, "aldric_thorne")
	if float(own["loyalty"]) < 0.0 or int(own["intel"]) != 3:
		f.append("own court should show exact loyalty")
	var n_lore: int = (cx["lore"] as Array).size()
	if n_lore < 6 or n_lore > 10:
		f.append("expected 6-10 lore entries")
	if (cx["provinces"] as Array).size() != 4:
		f.append("codex should list 4 provinces")

## Every foreign person's output must respect their intel level.
func _check_levels(cx: Dictionary, tag: String) -> void:
	var sim: SimCampaign = Game.sim()
	var text: String = JSON.stringify(cx)
	for cid: String in sim.char_ids():
		var ch: Dictionary = sim.ch(cid)
		var sd: Dictionary = sim.secret_def(cid)
		var p: Dictionary = _person(cx, cid)
		var lv: int = SimIntel.person_level(sim, cid)
		if not sd.is_empty() and (lv < 3 or not bool(ch["secret_known"])) and text.contains(String(sd["text"])):
			f.append("%s: secret of %s leaked" % [tag, cid])
		if p.is_empty():
			if bool(ch.get("public", true)) == false and lv < 2 and text.contains("\"%s\"" % cid):
				f.append("%s: hidden person %s referenced" % [tag, cid])
			continue
		if int(p["intel"]) != lv:
			f.append("%s: intel mismatch for %s" % [tag, cid])
		if lv < 3:
			if float(p["loyalty"]) != -1.0 or String(p["known_secret_text"]) != "":
				f.append("%s: %s shows level-3 data at level %d" % [tag, cid, lv])
			for r: Dictionary in p["relations"]:
				if String(r["kind"]) == "lover":
					f.append("%s: secret relation of %s leaked" % [tag, cid])
		if lv < 2:
			if String(p["loyalty_text"]) != "Unknown" or String(p["ambition_text"]) != "Unknown":
				f.append("%s: %s shows level-2 data at level %d" % [tag, cid, lv])
			for t: Variant in p["traits"]:
				if not String(t).begins_with("Rumoured"):
					f.append("%s: %s trait not hidden" % [tag, cid])
			for r: Dictionary in p["relations"]:
				if not String(r["kind"]) in ["kin", "spouse", "sworn"]:
					f.append("%s: %s private relation shown at level %d" % [tag, cid, lv])
		if lv == 0 and (not (p["traits"] as Array).is_empty() or not (p["relations"] as Array).is_empty()):
			f.append("%s: %s shows rumours at level 0" % [tag, cid])
		var gc: Dictionary = Game.get_character(cid)
		if lv < 3 and (float(gc["loyalty"]) != -1.0 or String(gc["secret_text"]) != ""):
			f.append("%s: get_character leaks %s" % [tag, cid])
	for h: Dictionary in cx["houses"]:
		if String(h["id"]) != "player" and int(h["intel"]) < 2:
			for r: Dictionary in h["relations"]:
				if String(r["stance"]) != "unknown":
					f.append("%s: house relations of %s shown at low intel" % [tag, h["id"]])

func _test_no_leaks() -> void:
	_start()
	var sim: SimCampaign = Game.sim()
	# Mark every foreign secret as "known" without intel: must still not leak.
	for cid: String in sim.char_ids():
		if String(sim.ch(cid)["side"]) != "player":
			sim.ch(cid)["secret_known"] = true
	_check_levels(Game.get_codex(), "start")
	if not _person(Game.get_codex(), "corvin_morcant").is_empty():
		f.append("Brother Corvin should be hidden at low intel")
	for lv: float in [0.0, 1.0, 2.0, 3.0]:
		for hid: String in ["morcant", "aldermere", "caddoc", "sabine"]:
			((sim.s["intel"] as Dictionary)["houses"] as Dictionary)[hid]["level"] = lv
		_check_levels(Game.get_codex(), "level %d" % int(lv))
	var cx: Dictionary = Game.get_codex()
	if String(_person(cx, "ysolde_morcant")["known_secret_text"]) == "":
		f.append("level 3 + known secret should show it")
	if _person(cx, "corvin_morcant").is_empty():
		f.append("Corvin should appear at level 3")
	if String((_house(cx, "morcant")["relations"] as Array)[0]["stance"]) == "unknown":
		f.append("house relations should show at level 3")

func _test_spy() -> void:
	_start("shadows_whispers", 77)
	var sim: SimCampaign = Game.sim()
	var lv0: int = SimIntel.house_level(sim, "caddoc")
	var acts: Array[Dictionary] = Game.get_intel_actions("caddoc")
	if acts.size() != 3:
		f.append("expected 3 intel actions")
	if not Game.get_intel_actions("player").is_empty():
		f.append("no intel actions on yourself")
	var planted: bool = false
	for i: int in 12:
		sim.add_res("gold", 200.0)
		var hs: Dictionary = ((sim.s["intel"] as Dictionary)["houses"] as Dictionary)["caddoc"]
		if not bool(hs["spy"]):
			var r: Dictionary = Game.intel_action("caddoc", &"plant_spy")
			if String(r["message"]) == "":
				f.append("plant_spy gave no message")
		Game.advance_days(30)
		planted = planted or bool(hs["spy"])
		if Game.is_game_over():
			break
	if not planted:
		f.append("a spy should be planted within 12 tries")
	if SimIntel.house_level(sim, "caddoc") <= lv0:
		f.append("spy should raise intel (%d -> %d)" % [lv0, SimIntel.house_level(sim, "caddoc")])
	if Game.get_intel_actions("caddoc")[1]["enabled"] and not bool(((sim.s["intel"] as Dictionary)["houses"] as Dictionary)["caddoc"]["spy"]):
		f.append("recall should be disabled without a spy")
	_check_levels(Game.get_codex(), "after spying")
	# Save/load keeps intel.
	var before: String = JSON.stringify(Game.to_save_dict(), "", true, true)
	Game.from_save_dict(JSON.parse_string(before))
	if JSON.stringify(Game.to_save_dict(), "", true, true) != before:
		f.append("intel state does not round-trip")

func _test_stances() -> void:
	_start()
	var s0: String = String(_house(Game.get_codex(), "morcant")["stance_to_player"])
	if s0 == "at_war":
		f.append("should not start at war")
	var setup: Dictionary = Game.make_battle_setup("greywood", false)
	if String(_house(Game.get_codex(), "morcant")["stance_to_player"]) != "at_war":
		f.append("rival attack in progress should read as at war")
	Game.apply_battle_result(Game.quick_resolve_battle(setup))
	var after: Dictionary = _house(Game.get_codex(), "morcant")
	if String(after["stance_to_player"]) != "at_war" or String(after["stance_text"]) == "":
		f.append("stance after rival attack should be at war")
	Game.advance_days(120)
	if String(_house(Game.get_codex(), "morcant")["stance_to_player"]) == "at_war" and not bool(Game.sim().rival()["capital_threat"]) and (Game.sim().s["pending_battle"] as Dictionary).is_empty():
		f.append("war stance should fade after a quiet season")
	# Envoys warm a distant house.
	_start()
	var sim: SimCampaign = Game.sim()
	var st0: String = String(_house(Game.get_codex(), "sabine")["stance_to_player"])
	for i: int in 4:
		sim.add_res("gold", 100.0)
		if not bool(Game.intel_action("sabine", &"send_envoy")["ok"]):
			f.append("envoy failed")
		Game.advance_days(61)
	var st1: String = String(_house(Game.get_codex(), "sabine")["stance_to_player"])
	if SimIntel.STANCE_ORDER.find(st1) >= SimIntel.STANCE_ORDER.find(st0):
		f.append("envoys should warm Sabine (%s -> %s)" % [st0, st1])

func _test_lore() -> void:
	_start()
	var known0: int = 0
	for l: Dictionary in Game.get_codex()["lore"]:
		if bool(l["known"]):
			known0 += 1
		elif not (l["lines"] as Array).is_empty():
			f.append("unknown lore leaks its lines")
	var setup: Dictionary = Game.make_battle_setup("iron_highlands", true)
	Game.apply_battle_result(Game.quick_resolve_battle(setup))
	var known1: int = 0
	for l: Dictionary in Game.get_codex()["lore"]:
		if bool(l["known"]):
			known1 += 1
	if known1 <= known0:
		f.append("a first battle should unlock a legend")
