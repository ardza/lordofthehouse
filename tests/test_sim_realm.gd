extends RefCounted
## Simulation: provinces, absorption, battles, save/load, game over.

var f: Array[String] = []

func _start(boon: String = "coin_charter", seed_value: int = 1234) -> void:
	Game.battle_requests_enabled = false
	Game.new_campaign("House Testwick", {"emblem": "tower", "primary": Color.MAROON, "secondary": Color.BLACK}, boon, seed_value)

func run(_tree: SceneTree) -> Array[String]:
	var saved: Dictionary = Game.to_save_dict()
	var saved_flag: bool = Game.battle_requests_enabled
	var saved_dir: String = SaveSystem.save_dir
	SaveSystem.save_dir = "user://test_saves_realm"
	_test_absorb()
	_test_battle_setup()
	_test_battle_result()
	_test_save_roundtrip()
	_test_game_over()
	_test_rival_war()
	for slot: String in SaveSystem.SLOTS:
		SaveSystem.delete_slot(slot)
	DirAccess.remove_absolute(SaveSystem.save_dir)
	SaveSystem.save_dir = saved_dir
	Game.battle_requests_enabled = saved_flag
	if saved.is_empty():
		Game.clear_campaign()
	else:
		Game.from_save_dict(saved)
	return f

func _test_absorb() -> void:
	_start()
	var p: Dictionary = Game.get_province("horse_plains")
	for k: String in ["id", "name", "owner", "absorbed", "loyalty", "rival_loyalty", "specialty", "specialty_text", "map_pos", "garrison", "unrest", "warden"]:
		if not p.has(k):
			f.append("province view missing %s" % k)
	if not (p["map_pos"] is Vector2):
		f.append("map_pos must be Vector2")
	if Game.get_province_actions("horse_plains").size() != 7:
		f.append("expected 7 province actions")
	if bool(Game.province_action("horse_plains", &"absorb")["ok"]):
		f.append("absorb should need loyalty")
	var radius0: float = Game.get_buildable_radius()
	var guard: int = 0
	Game.spend({"gold": 0})
	Game.sim().add_res("gold", 2000)
	while float(Game.get_province("horse_plains")["loyalty"]) < 75.0 and guard < 40:
		guard += 1
		for act: StringName in [&"gift", &"trade", &"envoy"]:
			Game.province_action("horse_plains", act)
		Game.advance_days(31)
	var r: Dictionary = Game.province_action("horse_plains", &"absorb")
	if not bool(r["ok"]):
		f.append("absorb failed at loyalty %f: %s" % [float(Game.get_province("horse_plains")["loyalty"]), r["message"]])
		return
	p = Game.get_province("horse_plains")
	if String(p["owner"]) != "player" or not bool(p["absorbed"]):
		f.append("province not absorbed")
	if Game.get_buildable_radius() <= radius0:
		f.append("radius should grow on absorption")
	if not bool(Game.recruit("knights", 2)["ok"]):
		f.append("knights should unlock with horse_plains")

func _side_total(side: Dictionary) -> int:
	var t: int = 0
	for e: Variant in side["army"]:
		t += int((e as Dictionary)["count"])
	return t

func _test_battle_setup() -> void:
	_start()
	var s: Dictionary = Game.make_battle_setup("iron_highlands", true)
	for k: String in ["id", "location_name", "province_id", "terrain_seed", "player_attacking", "player", "enemy"]:
		if not s.has(k):
			f.append("setup missing %s" % k)
	for side: String in ["player", "enemy"]:
		var sd: Dictionary = s[side]
		for k: String in ["house_name", "colors", "general", "army"]:
			if not sd.has(k):
				f.append("%s missing %s" % [side, k])
		if not ((sd["colors"] as Dictionary)["primary"] is Color):
			f.append("%s colors must be Color" % side)
		var g: Dictionary = sd["general"]
		for k: String in ["id", "name", "doctrine", "skill"]:
			if not g.has(k):
				f.append("%s general missing %s" % [side, k])
		if Data.get_def("doctrines", String(g["doctrine"])).is_empty():
			f.append("%s general doctrine unknown: %s" % [side, g["doctrine"]])
		var n: int = _side_total(sd)
		if n < 40 or n > 80:
			f.append("%s has %d units, expected 40..80" % [side, n])
		for e: Variant in sd["army"]:
			if Data.get_def("troops", String((e as Dictionary)["troop_id"])).is_empty():
				f.append("unknown troop in setup")
	# Big armies get trimmed to 80.
	Game.sim().add_troops("levy_spear", 100)
	s = Game.make_battle_setup("capital", false)
	if _side_total(s["player"]) > 80 or _side_total(s["enemy"]) > 80:
		f.append("sides must be capped at 80")
	if String((s["enemy"] as Dictionary)["troop_models"]["levy_spear"]) != "mrpg_rival_levy":
		f.append("rival should field its own levy models (mrpg_rival_levy)")

func _test_battle_result() -> void:
	_start()
	var pop0: int = int(Game.get_population()["total"])
	var army0: int = int(Game.get_population()["soldiers"])
	var army_before: Dictionary = Game.get_army()[1]
	var r: Dictionary = Game.province_action("iron_highlands", &"attack")
	if not bool(r["ok"]):
		f.append("attack failed: %s" % r["message"])
		return
	if float(r.get("eta_days", 0.0)) < 1.0:
		f.append("an attack should take days to arrive")
	if not Game.last_battle_setup.is_empty():
		f.append("attack should not be instant")
	if int(Game.get_population()["soldiers"]) != army0:
		f.append("marching soldiers still count as soldiers")
	for i: int in 40:
		if not Game.last_battle_setup.is_empty():
			break
		Game.advance_days(1)
	var s: Dictionary = Game.last_battle_setup
	if s.is_empty() or not bool(s["player_attacking"]):
		f.append("attack should produce a setup")
		return
	Game.apply_battle_result({"battle_id": s["id"], "province_id": "iron_highlands", "winner": "player",
		"player_losses": {"men_at_arms": 5, "levy_spear": 3}, "enemy_losses": {"levy_spear": 20},
		"player_general_fell": false, "enemy_general_fell": false, "summary_lines": ["The ridge held."]})
	if String(Game.get_province("iron_highlands")["owner"]) != "player":
		f.append("winning an attack should take the province")
	if int(Game.get_population()["soldiers"]) >= army0:
		f.append("losses not applied to army")
	if int(Game.get_population()["total"]) >= pop0:
		f.append("losses should reduce population")
	for i: int in 40:
		if SimArmies.armies_view(Game.sim()).size() <= 1:
			break
		Game.advance_days(1)
	if int(Game.get_army()[1]["count"]) > int(army_before["count"]) - 5:
		f.append("men_at_arms losses wrong")
	# A lost battle where the general falls.
	var marshal: String = String(Game.get_council()["marshal"])
	Game.make_battle_setup("greywood", true)
	Game.apply_battle_result({"battle_id": "x", "province_id": "greywood", "winner": "enemy",
		"player_losses": {"archers": 4}, "enemy_losses": {}, "player_general_fell": true,
		"enemy_general_fell": false, "summary_lines": ["Our left broke at the ford."]})
	if String(Game.get_character(marshal)["status"]) != "dead":
		f.append("general who fell should be dead")
	if String(Game.get_council()["marshal"]) != "":
		f.append("dead marshal should vacate seat")

func _test_save_roundtrip() -> void:
	_start("shadows_whispers", 31337)
	Game.place_building("farm", Vector3(12, 0, 3), 0.5)
	Game.set_edict_active("merchant_charter", true)
	Game.advance_days(75)
	var before: Dictionary = Game.to_save_dict()
	if not SaveSystem.save_to("slot_2"):
		f.append("save_to failed")
		return
	var slots: Array[Dictionary] = SaveSystem.list_slots()
	var found: bool = false
	for sl: Dictionary in slots:
		if String(sl["slot"]) == "slot_2" and bool(sl["exists"]) and String(sl["house_name"]) == "House Testwick":
			found = true
	if not found:
		f.append("list_slots does not show slot_2")
	var file: Dictionary = SaveSystem.read_slot("slot_2")
	for k: String in ["version", "saved_at", "label", "house_name", "date_text", "game", "clock"]:
		if not file.has(k):
			f.append("save file missing %s" % k)
	Game.advance_days(60)
	Game.new_campaign("House Other", {"emblem": "sun", "primary": Color.RED, "secondary": Color.WHITE}, "coin_charter", 5)
	if not SaveSystem.restore("slot_2"):
		f.append("restore failed")
		return
	var after: Dictionary = Game.to_save_dict()
	var a: String = JSON.stringify(before, "", true, true)
	var b: String = JSON.stringify(after, "", true, true)
	if a != b:
		f.append("save round-trip mismatch")
	# Determinism: same future after load.
	Game.advance_days(90)
	var fut1: String = JSON.stringify(Game.to_save_dict(), "", true, true)
	SaveSystem.restore("slot_2")
	Game.advance_days(90)
	var fut2: String = JSON.stringify(Game.to_save_dict(), "", true, true)
	if fut1 != fut2:
		f.append("RNG state not restored (futures differ)")
	SaveSystem.delete_slot("slot_2")
	if SaveSystem.read_slot("slot_2").size() > 0:
		f.append("delete_slot failed")

func _test_game_over() -> void:
	_start()
	var reasons: Array[String] = []
	var cb: Callable = func(reason: StringName, _t: String) -> void: reasons.append(String(reason))
	EventBus.game_over.connect(cb)
	var s: Dictionary = Game.make_battle_setup("capital", false)
	Game.apply_battle_result({"battle_id": s["id"], "province_id": "capital", "winner": "enemy",
		"player_losses": {"levy_spear": 10}, "enemy_losses": {}, "player_general_fell": false,
		"enemy_general_fell": false, "summary_lines": ["The gate fell."]})
	EventBus.game_over.disconnect(cb)
	if not Game.is_game_over() or not reasons.has("capital_fallen"):
		f.append("losing the capital should end the game")
	var d: int = Game.get_day()
	Game.advance_days(5)
	if Game.get_day() != d:
		f.append("time should stop after game over")
	# Ruler death without heir.
	_start()
	var sim: SimCampaign = Game.sim()
	sim.ch("heir")["status"] = "dead"
	SimCourt.ruler_dies(sim, "Test.")
	if not sim.is_over():
		f.append("ruler death without heir should end the game")
	_start()
	sim = Game.sim()
	SimCourt.ruler_dies(sim, "Test.")
	if sim.is_over() or String(Game.get_player_house()["ruler_id"]) != "heir":
		f.append("heir should succeed")

func _test_rival_war() -> void:
	# Two years with a provoked rival: battles auto-resolve, nothing explodes.
	_start("iron_oath", 555)
	var sim: SimCampaign = Game.sim()
	var p: Dictionary = sim.prov("greywood")
	p["loyalty"] = 70.0
	p["rival_loyalty"] = 10.0
	sim.rival()["aggression"] = 95.0
	var requested: Array[int] = [0]
	for m: int in 24:
		Game.advance_days(30)
		if not Game.last_battle_setup.is_empty() and not bool(Game.last_battle_setup["player_attacking"]):
			requested[0] += 1
			Game.last_battle_setup = {}
		if Game.is_game_over():
			break
	if requested[0] == 0:
		f.append("an aggressive rival should attack within two years")
	if Game.get_rival().is_empty() or int(Game.get_rival()["strength"]) < 0:
		f.append("rival view broken")
