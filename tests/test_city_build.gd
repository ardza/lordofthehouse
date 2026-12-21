extends RefCounted
## City scene: sandbox build flow (enter build mode, toggle snap, rotate,
## place a house, cycle cards, wall drag, demolish) without errors.

func run(tree: SceneTree) -> Array[String]:
	var f: Array[String] = []
	if Game.has_campaign():
		# The sandbox only runs without a campaign; don't disturb a live one.
		return f
	var ps: PackedScene = load("res://scenes/city/city.tscn") as PackedScene
	if ps == null:
		return ["city.tscn failed to load"]
	var city: Node3D = ps.instantiate() as Node3D
	city.set(&"day_cycle", false)
	tree.root.add_child(city)
	await tree.process_frame
	await tree.process_frame
	if not bool(city.get(&"sandbox")):
		f.append("expected sandbox mode without a campaign")
	var builder: CityBuilder = city.get(&"builder") as CityBuilder
	var before: int = int(city.call(&"building_count"))
	if before < 1:
		f.append("sandbox should start with the keep")
	var walkers: int = (city.get(&"citizens") as CityCitizens).count()
	if walkers < CityCitizens.MIN_WALKERS:
		f.append("expected at least %d walkers, got %d" % [CityCitizens.MIN_WALKERS, walkers])

	city.call(&"enter_build_mode", "house")
	await tree.process_frame
	if not builder.active or builder.def_id != "house":
		f.append("build mode did not open on the house card")
	if not builder.snap:
		f.append("build mode should start in Grid Snap")
	builder.rotate_tap(1)
	builder.toggle_snap()
	if builder.snap:
		f.append("Square should switch to Free-form")
	builder.rotate_tap(-1)
	builder.toggle_snap()
	if not builder.snap:
		f.append("Square should switch back to Grid Snap")

	# Find a free, valid plot for a house and place it.
	var placed: int = -1
	for r: float in [22.0, 26.0, 30.0, 34.0]:
		for i: int in 16:
			var a: float = TAU * float(i) / 16.0
			var uid: int = builder.place_at(Vector2(cos(a), sin(a)) * r)
			if uid > 0:
				placed = uid
				break
		if placed > 0:
			break
	await tree.process_frame
	if placed <= 0:
		f.append("could not place a house anywhere in the sandbox")
	elif int(city.call(&"building_count")) != before + 1:
		f.append("building count did not increase after placing")

	# Overlap must be refused.
	if placed > 0:
		var info: Dictionary = city.call(&"building_info", placed) as Dictionary
		var c: Vector2 = info["c"]
		builder.toggle_snap()   # free-form so the ghost sits exactly on it
		var again: int = builder.place_at(c)
		if again > 0:
			f.append("placing on top of an existing house should fail")
		builder.toggle_snap()

	# Outside the buildable radius must be refused.
	var far: int = builder.place_at(Vector2(0, Game.get_buildable_radius() + 15.0))
	if far > 0:
		f.append("placing outside the buildable radius should fail")

	# Wall drag: hold Cross, move the cursor ~13 m, release -> 2 segments.
	city.call(&"enter_build_mode", "wall")
	var cam: CityCamera = city.get(&"cam") as CityCamera
	var start: Vector2 = Vector2.ZERO
	for r: float in [18.0, 22.0, 26.0, 30.0]:
		for i: int in 24:
			var a: float = TAU * float(i) / 24.0
			var c: Vector2 = Vector2(cos(a), sin(a)) * r
			var ok: bool = true
			for k: float in [3.0, 9.0, 15.0]:
				if builder.check_def("wall", c + Vector2(k, 0), 0.0) != "":
					ok = false
			if ok:
				start = c
				break
		if start != Vector2.ZERO:
			break
	cam.frame(Vector3(start.x, 0, start.y), cam.distance, cam.yaw, cam.pitch)
	await tree.process_frame
	var walls0: int = int(city.call(&"count_of", "wall"))
	builder.press_confirm()
	for step: int in 14:
		cam.frame(Vector3(start.x + float(step + 1), 0, start.y), cam.distance, cam.yaw, cam.pitch)
		await tree.process_frame
	builder.release_confirm()
	var laid: int = int(city.call(&"count_of", "wall")) - walls0
	if laid < 2:
		f.append("wall drag should lay at least 2 segments, laid %d" % laid)

	var before_def: String = builder.def_id
	city.call(&"cycle_building", 1)
	if builder.def_id == before_def:
		f.append("D-pad cycling should change the selected building")
	city.call(&"exit_build_mode")
	if builder.active:
		f.append("build mode should close")

	if placed > 0:
		var n: int = int(city.call(&"building_count"))
		city.call(&"demolish", placed)
		if int(city.call(&"building_count")) != n - 1:
			f.append("demolish should remove the building")

	for i: int in 3:
		await tree.process_frame
	city.queue_free()
	await tree.process_frame
	return f
