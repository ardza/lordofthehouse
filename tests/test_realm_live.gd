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
	# The map spreads the seats per seed: the capital sits at the layout's view
	# of Game.get_capitals(), and the parcels move with it.
	var cap: Vector2 = (Game.get_capitals()["player"] as Dictionary)["map_pos"]
	var lay: RealmLayout = realm.get("layout")
	var cw: Vector2 = terrain.map_to_world(lay.to_view(cap))
	var sw: Vector3 = terrain.seat_world["capital"]
	var sp: Vector2 = Vector2(sw.x, sw.z)
	if cw.distance_to(sp) > 1.0:
		f.append("live: player capital not placed at the layout's view of Game.get_capitals()")
	if lay.seed_value != int(Game.sim().s.get("seed", 0)):
		f.append("live: the landscape should follow the campaign seed")
	var seat_parcel: String = ""
	for p: Dictionary in Game.get_parcels("capital"):
		if bool(p.get("seat", false)):
			seat_parcel = String(p["id"])
	for p: Dictionary in terrain.parcels:
		if String(p["id"]) == seat_parcel and (p["map_pos"] as Vector2).distance_to(lay.to_view(cap)) > 0.5:
			f.append("live: the capital's seat parcel should move with the capital")
	# The map draws the Simulation's own positions (SimLayout): no second warp.
	var gp: Dictionary = {}
	for p: Dictionary in Game.get_parcels():
		gp[String(p["id"])] = p["map_pos"]
	for p: Dictionary in terrain.parcels:
		var id: String = String(p["id"])
		if gp.has(id) and (p["map_pos"] as Vector2).distance_to(gp[id] as Vector2) > 0.05:
			f.append("live: map parcel %s drawn away from its sim position" % id)
			break
	for pv: Dictionary in Game.get_provinces():
		var w: Vector3 = terrain.seat_world.get(String(pv["id"]), Vector3.INF)
		if w != Vector3.INF and terrain.map_to_world(pv["map_pos"] as Vector2).distance_to(Vector2(w.x, w.z)) > 1.0:
			f.append("live: seat %s not at its sim position" % pv["id"])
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
