extends RefCounted
## Simulation: new campaign per boon, 12-month soak, building, edicts.

var f: Array[String] = []

func _start(boon: String, seed_value: int = 4242) -> void:
	Game.battle_requests_enabled = false
	Game.new_campaign("House Testwick", {"emblem": "wolf", "primary": Color.DARK_BLUE, "secondary": Color.GOLD}, boon, seed_value)

func run(_tree: SceneTree) -> Array[String]:
	var saved: Dictionary = Game.to_save_dict()
	var saved_flag: bool = Game.battle_requests_enabled
	_test_boons()
	_test_soak()
	_test_build()
	_test_edicts()
	_test_recruit()
	Game.battle_requests_enabled = saved_flag
	if saved.is_empty():
		Game.clear_campaign()
	else:
		Game.from_save_dict(saved)
	return f

func _test_boons() -> void:
	var gold: Dictionary = {}
	for b: Dictionary in Data.table("boons"):
		var id: String = String(b["id"])
		_start(id)
		if not Game.has_campaign():
			f.append("no campaign for boon %s" % id)
			continue
		var h: Dictionary = Game.get_player_house()
		if String(h.get("boon_id", "")) != id or String(h.get("name", "")) != "House Testwick":
			f.append("house mismatch for %s: %s" % [id, str(h)])
		if not (h["sigil"]["primary"] is Color):
			f.append("sigil colour should be Color")
		var blds: Array[Dictionary] = Game.get_buildings()
		if blds.size() != 1 or String(blds[0]["def_id"]) != "keep" or not (blds[0]["pos"] is Vector3):
			f.append("keep should be auto-placed at origin (%s)" % id)
		var c: Dictionary = Game.get_council()
		for seat: String in ["marshal", "coin", "spymaster", "steward"]:
			if String(c.get(seat, "")) == "":
				f.append("seat %s empty at start (%s)" % [seat, id])
		var res: Dictionary = Game.get_resources()
		for r: StringName in [&"food", &"fun", &"lumber", &"stone", &"gold", &"iron", &"manpower", &"order"]:
			if not res.has(r):
				f.append("missing resource %s" % r)
		gold[id] = Game.get_resource(&"gold")
		if Game.get_provinces().size() != 4:
			f.append("expected 4 provinces")
		if Game.get_crisis().is_empty():
			f.append("no starting crisis (%s)" % id)
		if Game.get_date_text() == "":
			f.append("no date text")
		# Enough to lay out a small town: two farms, two houses, a mill and a quarry at least.
		var cost: Dictionary = {}
		for bid: String in ["house", "house", "farm", "farm", "lumber_mill", "quarry"]:
			var bc: Dictionary = Data.get_def("buildings", bid).get("cost", {})
			for k: String in bc:
				cost[k] = float(cost.get(k, 0.0)) + float(bc[k])
		if not Game.can_afford(cost):
			f.append("boon %s cannot afford a starter town %s vs %s" % [id, str(cost), str(Game.get_resources())])
	if float(gold.get("coin_charter", 0.0)) <= float(gold.get("iron_oath", 0.0)):
		f.append("coin_charter should start richer")
	_start("iron_oath")
	if String(Game.get_council()["marshal"]) != "gareth_holloway":
		f.append("iron_oath should seat Gareth as marshal")
	_start("shadows_whispers")
	if String(Game.get_council()["spymaster"]) != "silas_crane":
		f.append("shadows_whispers should seat Silas as spymaster")
	# Different seeds give different openings.
	var openings: Dictionary = {}
	for sd: int in [1, 2, 3, 4, 5, 6, 7, 8]:
		_start("coin_charter", sd)
		openings[String(Game.get_crisis()["id"]) + str(int(Game.get_province("greywood")["loyalty"]))] = true
	if openings.size() < 3:
		f.append("campaign openings are not randomised enough")

func _test_soak() -> void:
	for boon: String in ["coin_charter", "hearth_harvest"]:
		_start(boon, 777)
		var x: float = -16.0
		for bid: String in ["farm", "house", "house", "lumber_mill", "quarry", "farm", "tavern", "market"]:
			Game.place_building(bid, Vector3(x, 0, 18), 0.0)
			x += 9.0
		for m: int in 12:
			Game.advance_days(30)
			if Game.is_game_over():
				break
			var r: Dictionary = Game.get_resources()
			for k: StringName in r:
				var v: float = float(r[k])
				if is_nan(v) or v < 0.0 or v > 100000.0:
					f.append("resource %s insane after month %d: %f" % [k, m + 1, v])
			if float(r[&"order"]) > 100.0 or float(r[&"fun"]) > 100.0:
				f.append("order/fun out of range")
			for fid: String in Game.get_factions():
				var a: float = float(Game.get_factions()[fid]["approval"])
				if a < 0.0 or a > 100.0:
					f.append("faction %s out of range" % fid)
		if Game.get_day() < 300 and not Game.is_game_over():
			f.append("days did not advance: %d" % Game.get_day())
		var pop: Dictionary = Game.get_population()
		if int(pop["total"]) <= 0:
			f.append("population collapsed (%s)" % boon)
		var delta: Dictionary = Game.get_monthly_delta()
		if not delta.has(&"gold"):
			f.append("monthly delta lacks gold")

func _test_build() -> void:
	_start("coin_charter")
	var gold0: float = Game.get_resource(&"gold")
	var uid: int = Game.place_building("farm", Vector3(15, 0, 0), 0.0)
	if uid <= 0:
		f.append("farm placement failed")
	if Game.get_resource(&"gold") >= gold0:
		f.append("farm did not cost gold")
	if Game.place_building("farm", Vector3(15.5, 0, 0.5), 0.0) != -1:
		f.append("overlapping building allowed")
	if Game.place_building("farm", Vector3(500, 0, 0), 0.0) != -1:
		f.append("building outside radius allowed")
	if Game.place_building("keep", Vector3(-20, 0, 0), 0.0) != -1:
		f.append("second keep allowed")
	if Game.place_building("dungeon", Vector3(-15, 0, -15), 0.0) <= 0:
		f.append("dungeon placement failed")
	if Game.place_building("dungeon", Vector3(15, 0, -15), 0.0) != -1:
		f.append("second dungeon allowed")
	if bool(Game.can_place_building("house", Vector3(500, 0, 0))["ok"]):
		f.append("can_place_building should refuse")
	# Production really depends on staffing.
	var before: float = float(Game.get_monthly_delta()[&"food"])
	Game.place_building("farm", Vector3(0, 0, 18), 0.0)
	if float(Game.get_monthly_delta()[&"food"]) <= before:
		f.append("second farm should raise food delta")
	# Bankrupt: cannot afford.
	Game.spend({"gold": Game.get_resource(&"gold")})
	if Game.place_building("market", Vector3(-18, 0, 18), 0.0) != -1:
		f.append("unaffordable building placed")
	var n: int = Game.get_buildings().size()
	Game.remove_building(uid)
	if Game.get_buildings().size() != n - 1:
		f.append("remove_building failed")
	Game.remove_building(1)
	if Game.get_buildings().size() != n - 1:
		f.append("keep must not be removable")

func _test_edicts() -> void:
	_start("coin_charter")
	if Game.get_edicts().size() != 5:
		f.append("expected 5 edicts")
	var gold_before: float = float(Game.get_monthly_delta()[&"gold"])
	var msg: String = Game.set_edict_active("war_tax", true)
	if msg == "":
		f.append("edict gave no message")
	if float(Game.get_monthly_delta()[&"gold"]) <= gold_before:
		f.append("war tax should raise gold delta")
	var com: float = float(Game.get_factions()["commoners"]["approval"])
	Game.advance_days(30)
	if float(Game.get_factions()["commoners"]["approval"]) >= com:
		f.append("war tax should anger commoners")
	Game.set_edict_active("war_tax", false)
	var fun_before: float = Game.get_resource(&"fun")
	Game.set_edict_active("feast_day", true)
	Game.advance_days(30)
	if Game.get_resource(&"fun") <= fun_before:
		f.append("feast day should raise fun")
	var lev: int = 0
	for a: Dictionary in Game.get_army():
		if String(a["troop_id"]) == "levy_spear":
			lev = int(a["count"])
	Game.set_edict_active("conscription", true)
	Game.advance_days(30)
	var lev2: int = 0
	for a: Dictionary in Game.get_army():
		if String(a["troop_id"]) == "levy_spear":
			lev2 = int(a["count"])
	if lev2 <= lev:
		f.append("conscription should add levies")
	Game.set_edict_active("martial_law", true)
	var active: int = 0
	for e: Dictionary in Game.get_edicts():
		if bool(e["active"]):
			active += 1
	if active != 3:
		f.append("expected 3 active edicts, got %d" % active)

func _test_recruit() -> void:
	_start("coin_charter")
	var pop0: Dictionary = Game.get_population()
	var r: Dictionary = Game.recruit("archers", 5)
	if not bool(r["ok"]):
		f.append("recruit failed: %s" % r["message"])
	var pop1: Dictionary = Game.get_population()
	if int(pop1["soldiers"]) != int(pop0["soldiers"]) + 5:
		f.append("recruits should become soldiers")
	if int(pop1["total"]) != int(pop0["total"]):
		f.append("recruiting moves citizens, total should be unchanged")
	if bool(Game.recruit("knights", 1)["ok"]):
		f.append("knights require the Horse Plains")
