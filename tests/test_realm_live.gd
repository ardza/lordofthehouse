extends RefCounted
## Realm map against the real Simulation: seats come from Game, absorbing a
## province (EventBus.province_absorbed) recolours its banner.

func run(tree: SceneTree) -> Array[String]:
	var f: Array[String] = []
	var saved: Dictionary = Game.to_save_dict()
	var saved_flag: bool = Game.battle_requests_enabled
	Game.battle_requests_enabled = false
	Game.new_campaign("House Testwick", {"emblem": "tower", "primary": Color(0.1, 0.5, 0.2), "secondary": Color.BLACK}, "coin_charter", 99)
	var realm: Node3D = (load("res://scenes/realm/realm_map.tscn") as PackedScene).instantiate() as Node3D
	tree.root.add_child(realm)
	await tree.process_frame
	var order: Array[String] = realm.get("cycle_order")
	if order.size() != 2 + Game.get_provinces().size():
		f.append("live: seat count mismatch")
	var terrain: RealmTerrain = realm.get("terrain")
	var cap: Vector2 = (Game.get_capitals()["player"] as Dictionary)["map_pos"]
	var cw: Vector2 = terrain.map_to_world(cap)
	var sw: Vector3 = terrain.seat_world["capital"]
	var sp: Vector2 = Vector2(sw.x, sw.z)
	if cw.distance_to(sp) > 1.0:
		f.append("live: player capital not placed at Game.get_capitals() position")
	var terr: RealmTerrain = realm.get("terrain")
	if terr.parcels.size() != mini(Game.get_parcels().size(), RealmParcels.MAX_PARCELS):
		f.append("live: map parcels should come from Game.get_parcels()")
	var adapter: RealmFiefs = realm.get("fiefs")
	if adapter.armies().is_empty():
		f.append("live: the home garrison should be on the map")
	Game.sim().add_res("gold", 5000)
	var guard: int = 0
	while float(Game.get_province("horse_plains")["loyalty"]) < 75.0 and guard < 40:
		guard += 1
		for act: StringName in [&"gift", &"trade", &"envoy"]:
			Game.province_action("horse_plains", act)
		Game.advance_days(31)
	var r: Dictionary = Game.province_action("horse_plains", &"absorb")
	await tree.process_frame
	if bool(r["ok"]):
		var pc: Color = Game.get_house_colors("player")["primary"]
		if not (realm.call("banner_color", "horse_plains") as Color).is_equal_approx(pc):
			f.append("live: absorbed province banner not in player colours")
	else:
		f.append("live: could not absorb horse_plains (%s)" % String(r.get("message", "")))
	realm.queue_free()
	await tree.process_frame
	Game.battle_requests_enabled = saved_flag
	if saved.is_empty():
		Game.clear_campaign()
	else:
		Game.from_save_dict(saved)
	RealmClock.reset()
	return f
