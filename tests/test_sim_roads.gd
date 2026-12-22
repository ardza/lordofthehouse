extends RefCounted
## Roads from traffic, travel times, armies on the map, delayed envoys, royal progress.

var f: Array[String] = []

func _start(seed_value: int = 99) -> SimCampaign:
	Game.battle_requests_enabled = false
	Game.new_campaign("House Testwick", {"emblem": "stag", "primary": Color.DARK_RED, "secondary": Color.WHITE}, "coin_charter", seed_value)
	var c: SimCampaign = Game.sim()
	SimDocket.st(c)["next_day"] = 99999
	return c

func run(_tree: SceneTree) -> Array[String]:
	var saved: Dictionary = Game.to_save_dict()
	var saved_flag: bool = Game.battle_requests_enabled
	_test_layout()
	_test_roads_shape()
	_test_wear_and_decay()
	_test_eta()
	_test_dispatch()
	_test_warning_and_meeting()
	_test_envoy_delay()
	_test_progress()
	Game.battle_requests_enabled = saved_flag
	if saved.is_empty():
		Game.clear_campaign()
	else:
		Game.from_save_dict(saved)
	return f

func _test_roads_shape() -> void:
	_start()
	var roads: Array[Dictionary] = Game.get_roads()
	if roads.is_empty():
		f.append("a new realm should start with old trails")
		return
	var old_way: bool = false
	for r: Dictionary in roads:
		for k: String in ["a", "b", "a_pos", "b_pos", "wear", "level", "level_name", "old_way"]:
			if not r.has(k):
				f.append("road missing %s" % k)
				return
		if bool(r["old_way"]) and int(r["level"]) == 3:
			old_way = true
	if not old_way:
		f.append("the Old Way should be paved from the start")

func _test_wear_and_decay() -> void:
	var c: SimCampaign = _start()
	var a: String = "crown_4"
	var b: String = "crown_5"
	if SimRoads.level(c, a, b) != 0:
		f.append("crown_4-crown_5 should start wild")
	for i: int in 20:
		SimRoads.add_wear(c, a, b, 5.0)
	if SimRoads.level(c, a, b) < 2:
		f.append("heavy traffic should wear a road (level %d)" % SimRoads.level(c, a, b))
	var w0: float = SimRoads.wear(c, SimRoads.key(a, b))
	for i: int in 12:
		SimRoads.tick_month(c)
	if SimRoads.wear(c, SimRoads.key(a, b)) >= w0:
		f.append("an unused road should grass over")
	var ow: Array = SimRoads.st(c)["old_way"]
	if ow.is_empty() or SimRoads.wear(c, String(ow[0])) < 85.0:
		f.append("the Old Way does not decay")
	# A walked path gets used again (routing prefers roads).
	var r0: Dictionary = SimRoads.route(c, "crown_2", "crown_4", 1.0)
	if (r0["path"] as Array).is_empty():
		f.append("route found nothing")

func _test_eta() -> void:
	var c: SimCampaign = _start()
	var far: float = Game.travel_days("capital", "rival_capital")
	if far < 7.0 or far > 13.0:
		f.append("capital to Blackmere should take 8-12 days, got %.1f" % far)
	var near: float = Game.travel_days("capital", "horse_plains")
	if near < 1.5 or near > 5.0:
		f.append("a neighbouring province should be 2-4 days, got %.1f" % near)
	# Pave the whole way: much faster.
	var path: Array = SimRoads.route(c, SimLand.seat_parcel(c, "capital"), SimLand.seat_parcel(c, "rival_capital"), 1.0)["path"]
	for i: int in path.size() - 1:
		(SimRoads.st(c)["wear"] as Dictionary)[SimRoads.key(String(path[i]), String(path[i + 1]))] = 95.0
	var paved: float = Game.travel_days("capital", "rival_capital")
	if paved >= far or paved < 4.0 or paved > 8.0:
		f.append("a paved road should cut the march to 5-7 days, got %.1f" % paved)

func _test_dispatch() -> void:
	var c: SimCampaign = _start()
	var home0: int = c.soldiers()
	var r: Dictionary = Game.dispatch_army("", {"levy_spear": 5}, "horse_plains")
	if bool(r["ok"]):
		f.append("fewer than 10 men should not march")
	r = Game.dispatch_army("", {}, "horse_plains")
	if not bool(r["ok"]) or float(r["eta_days"]) < 1.0:
		f.append("dispatch failed: %s" % r["message"])
		return
	if c.soldiers() != 0 or c.all_soldiers() != home0:
		f.append("marching men leave home but stay on the rolls")
	var mine: Dictionary = {}
	for a: Dictionary in Game.get_armies():
		for k: String in ["id", "owner", "general_id", "name", "troops", "pos", "path", "dest", "eta_days", "state", "supply"]:
			if not a.has(k):
				f.append("army missing %s" % k)
				return
		if String(a["id"]) == String(r["army_id"]):
			mine = a
	if mine.is_empty() or String(mine["state"]) != "marching":
		f.append("dispatched army should be marching")
		return
	var p0: Vector2 = mine["pos"]
	Game.advance_days(1)
	var moved: Dictionary = SimArmies.get_army(c, String(r["army_id"]))
	if SimRoads.pos_now(c, moved).distance_to(p0) < 1.0:
		f.append("army should move each day")
	var rc: Dictionary = Game.recall_army(String(r["army_id"]))
	if not bool(rc["ok"]):
		f.append("recall failed")
	for i: int in 15:
		Game.advance_days(1)
		if c.soldiers() == home0:
			break
	if c.soldiers() != home0:
		f.append("recalled army should rejoin the garrison")

func _test_warning_and_meeting() -> void:
	var c: SimCampaign = _start()
	c.s["log"] = []
	SimArmies.rival_dispatch(c, "capital", 0.7)
	var warned_day: int = -1
	var battle_day: int = -1
	for i: int in 30:
		Game.advance_days(1)
		if warned_day < 0:
			for e: Dictionary in Game.get_log():
				if String(e["text"]).contains("days from"):
					warned_day = c.day()
		if not Game.last_battle_setup.is_empty():
			battle_day = c.day()
			break
	if warned_day < 0:
		f.append("a marching host should be reported before it arrives")
	if battle_day < 0:
		f.append("a host reaching the capital should bring battle")
	elif warned_day >= battle_day:
		f.append("warning should come before the battle (%d vs %d)" % [warned_day, battle_day])
	# Two hosts meeting in the field fight there.
	c = _start(7)
	var r: Dictionary = Game.dispatch_army("", {}, "rival_capital")
	SimArmies.rival_dispatch(c, "capital", 0.7)
	var kind: String = ""
	for i: int in 20:
		Game.advance_days(1)
		if not Game.last_battle_setup.is_empty():
			kind = String(Game.last_battle_setup.get("kind", ""))
			break
	if kind != "field":
		f.append("armies meeting on the road should fight a field battle (got '%s', %s)" % [kind, r["message"]])
	elif String(Game.last_battle_setup.get("army_id", "")) == "":
		f.append("field battle should name the army")

func _test_envoy_delay() -> void:
	var c: SimCampaign = _start()
	var loy0: float = float(c.prov("saltmere_coast")["loyalty"])
	var r: Dictionary = Game.province_action("saltmere_coast", &"envoy")
	if not bool(r["ok"]) or not bool(r.get("en_route", false)):
		f.append("envoy should ride out: %s" % r["message"])
		return
	if float(c.prov("saltmere_coast")["loyalty"]) != loy0:
		f.append("envoy effect should wait for arrival")
	var days: int = ceili(float(r["eta_days"]))
	if days < 3:
		f.append("saltmere is far; the envoy should take days (%d)" % days)
	var travelling: bool = false
	for t: Dictionary in Game.get_travelers():
		if String(t["kind"]) == "courier":
			travelling = true
	if not travelling:
		f.append("the envoy should be on the road")
	Game.advance_days(days + 1)
	if float(c.prov("saltmere_coast")["loyalty"]) <= loy0:
		f.append("envoy should land on arrival")
	# Spies ride too.
	c.add_res("gold", 500.0)
	var sp: Dictionary = Game.intel_action("caddoc", &"plant_spy")
	if not bool(sp.get("en_route", false)):
		f.append("spies should take days to arrive")

func _test_progress() -> void:
	var c: SimCampaign = _start()
	if bool(Game.royal_progress("rival_capital")["ok"]):
		f.append("no progress through enemy land")
	var r: Dictionary = Game.royal_progress("horse_plains")
	if not bool(r["ok"]):
		f.append("royal progress failed: %s" % r["message"])
		return
	if not SimArmies.king_away(c) or not bool(Game.get_progress()["active"]):
		f.append("the King should be away")
	var loy0: float = float(c.prov("horse_plains")["loyalty"])
	Game.advance_days(20)
	if float(c.prov("horse_plains")["loyalty"]) <= loy0:
		f.append("a royal visit should raise loyalty")
	if int(Game.get_progress().get("letter_delay_days", 0)) < 1:
		f.append("letters should be slow while the King travels")
	var id: String = SimDocket.add_letter(c, "goose_dispute")
	if String(SimDocket.item(c, id).get("status", "")) != "en_route":
		f.append("a letter should chase the travelling King")
	Game.end_progress()
	for i: int in 20:
		Game.advance_days(1)
		if not SimArmies.king_away(c):
			break
	if SimArmies.king_away(c):
		f.append("the King should come home")

func _test_layout() -> void:
	var c: SimCampaign = _start(99)
	var lay: Dictionary = c.s.get("layout", {})
	if (lay.get("parcels", {}) as Dictionary).size() < 40 or (lay.get("seats", {}) as Dictionary).size() < 6:
		f.append("campaign should store its spread seat and parcel positions")
		return
	# Seats are spread (no bunching) and the sim uses the stored spots.
	var keys: Array[Vector2] = [(Game.get_capitals()["player"] as Dictionary)["map_pos"], (Game.get_capitals()["rival"] as Dictionary)["map_pos"]]
	for pv: Dictionary in Game.get_provinces():
		keys.append(pv["map_pos"])
	for i: int in keys.size():
		for j: int in range(i + 1, keys.size()):
			if keys[i].distance_to(keys[j]) < RealmLayout.min_seat_dist() - 0.5:
				f.append("seats too close: %s %s" % [keys[i], keys[j]])
	var cap_parcel: Vector2 = SimLand.pos(c, SimLand.seat_parcel(c, "capital"))
	if cap_parcel.distance_to(keys[0]) > 0.05:
		f.append("the capital's seat parcel should sit on the capital")
	var d_sim: float = SimRoads.route(c, SimRoads.node_of(c, "capital"), SimRoads.node_of(c, "horse_plains"), 1.0)["leagues"]
	var hp: Vector2 = Game.get_province("horse_plains")["map_pos"]
	if d_sim < keys[0].distance_to(hp) - 0.05:
		f.append("travel distance should follow the spread map")
	# Old save without a layout: recomputed from the seed, identically.
	var before: Dictionary = Game.to_save_dict()
	var old: Dictionary = before.duplicate(true)
	old.erase("layout")
	Game.from_save_dict(old)
	var after: Dictionary = Game.to_save_dict()
	if JSON.stringify(before.get("layout", {})) != JSON.stringify(after.get("layout", {})):
		f.append("old saves should recompute the same layout from the seed")
	var c2: SimCampaign = _start(100)
	if JSON.stringify(c2.s["layout"]) == JSON.stringify(before["layout"]):
		f.append("another seed should give another layout")
