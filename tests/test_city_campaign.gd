extends RefCounted
## City scene against the real Simulation: spawns Game.get_buildings(), places
## through Game.place_building (cost spent, EventBus mirrored), demolishes.

func run(tree: SceneTree) -> Array[String]:
	var f: Array[String] = []
	var saved: Dictionary = Game.to_save_dict()
	var saved_flag: bool = Game.battle_requests_enabled
	Game.battle_requests_enabled = false
	var boons: Array[Dictionary] = Data.table("boons")
	var boon: String = String(boons[0]["id"]) if not boons.is_empty() else ""
	Game.new_campaign("House Cityward", {"emblem": "wolf", "primary": Color(0.7, 0.15, 0.12), "secondary": Color.GOLD}, boon, 77)
	if not Game.has_campaign():
		return ["could not start a campaign"]
	var city: Node3D = (load("res://scenes/city/city.tscn") as PackedScene).instantiate() as Node3D
	city.set(&"day_cycle", false)
	tree.root.add_child(city)
	await tree.process_frame
	if bool(city.get(&"sandbox")):
		f.append("city should not be in sandbox mode during a campaign")
	var n0: int = Game.get_buildings().size()
	if int(city.call(&"building_count")) != n0:
		f.append("city shows %d buildings, Game has %d" % [int(city.call(&"building_count")), n0])
	var batch: CityBatch = city.get(&"batch") as CityBatch
	if batch == null or batch.entry_count() < n0:
		f.append("every building should be drawn from its prefab batch")
	var builder: CityBuilder = city.get(&"builder") as CityBuilder
	city.call(&"enter_build_mode", "house")
	var placed: int = -1
	for r: float in [20.0, 24.0, 28.0, 32.0]:
		for i: int in 16:
			var a: float = TAU * float(i) / 16.0 + 0.1
			placed = builder.place_at(Vector2(cos(a), sin(a)) * r)
			if placed > 0:
				break
		if placed > 0:
			break
	await tree.process_frame
	if placed <= 0:
		f.append("could not place a house through Game.place_building")
	else:
		if Game.get_buildings().size() != n0 + 1:
			f.append("Game did not record the new house")
		if int(city.call(&"building_count")) != n0 + 1:
			f.append("city did not spawn the new house exactly once")
		city.call(&"exit_build_mode")
		city.call(&"demolish", placed)
		await tree.process_frame
		if Game.get_buildings().size() != n0:
			f.append("demolish should remove the house from Game")
		if int(city.call(&"building_count")) != n0:
			f.append("demolish should remove the house visual")
	city.queue_free()
	await tree.process_frame
	Game.battle_requests_enabled = saved_flag
	if saved.is_empty():
		Game.clear_campaign()
	else:
		Game.from_save_dict(saved)
	return f
