extends SceneTree
## Dev renderer for the city look (mid-game sandbox town). Writes
## docs/screenshots/city_r2_{overview,street,build,market}.png, or one shot with
## SHOT=name. Run:
##   xvfb-run -a -s "-screen 0 1920x1080x24" godot --path . --rendering-driver opengl3 \
##     --resolution 1920x1080 -s res://scenes/city/dev_render_city.gd

const SHOTS: Array[String] = ["overview", "street", "build", "market", "farm"]

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	root.size = Vector2i(1920, 1080)
	var only: String = OS.get_environment("SHOT")
	if only == "campaign":
		await _campaign_shot()
		quit()
		return
	if only == "gate":
		await _gate_sequence()
		quit()
		return
	var ps: PackedScene = load("res://scenes/city/city.tscn") as PackedScene
	var city: Node3D = ps.instantiate() as Node3D
	city.set(&"day_cycle", false)
	city.set(&"sandbox_radius", 78.0)
	city.set(&"sandbox_plan", 1)
	city.set(&"sandbox_shanties", {"count": 9, "people": 40, "severity": 0.6})
	var tb: int = Time.get_ticks_msec()
	root.add_child(city)
	current_scene = city
	print("ready ms ", Time.get_ticks_msec() - tb, "  buildings ", city.call(&"building_count"))
	# Let the walkers spread out along the streets.
	var warm: int = int(OS.get_environment("WARM")) if OS.get_environment("WARM") != "" else 60
	var tw: int = Time.get_ticks_msec()
	for i: int in warm:
		await process_frame
		if i % 10 == 0:
			print("warm frame ", i, " t=", Time.get_ticks_msec() - tw)
	var cam: Node3D = city.get(&"cam") as Node3D
	for shot: String in SHOTS:
		if only != "" and only != shot:
			continue
		await _shot(city, cam, shot)
	quit()

## A freshly started campaign: the real resource bar and the opening town.
func _campaign_shot() -> void:
	# Autoloads are looked up at run time (this script is compiled before they exist).
	var data: Node = root.get_node(^"Data")
	var game: Node = root.get_node(^"Game")
	var boons: Array = data.call(&"table", "boons") as Array
	var boon: String = String((boons[0] as Dictionary)["id"]) if not boons.is_empty() else ""
	game.call(&"new_campaign", "House Render", {"emblem": "wolf", "primary": Color(0.55, 0.14, 0.12), "secondary": Color.GOLD}, boon, 77)
	var city: Node3D = (load("res://scenes/city/city.tscn") as PackedScene).instantiate() as Node3D
	city.set(&"day_cycle", false)
	root.add_child(city)
	current_scene = city
	print("campaign city buildings ", city.call(&"building_count"), " resources ", game.call(&"get_resources"))
	for i: int in 40:
		await process_frame
	var cam: Node3D = city.get(&"cam") as Node3D
	cam.call(&"frame", Vector3(4, 0, 16), 58.0, deg_to_rad(24.0), deg_to_rad(40.0))
	for i: int in 10:
		await process_frame
	var out: String = "res://docs/screenshots/city_r2_campaign.png"
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(out))
	print("saved ", out)

## Townsfolk movement check: a fresh campaign (keep + market, the town the
## player first walks into), camera close on the keep gate, FRAMES captures
## STEP seconds apart. Run with --fixed-fps 60 so every frame is 1/60 s of
## game time; rendering is switched off between captures. Writes
## <OUT>_<n>.png (OUT defaults to user://gate).
func _gate_sequence() -> void:
	var data: Node = root.get_node(^"Data")
	var game: Node = root.get_node(^"Game")
	var boons: Array = data.call(&"table", "boons") as Array
	var boon: String = String((boons[0] as Dictionary)["id"]) if not boons.is_empty() else ""
	game.call(&"new_campaign", "House Render", {"emblem": "wolf", "primary": Color(0.55, 0.14, 0.12), "secondary": Color.GOLD}, boon, 77)
	var city: Node3D = (load("res://scenes/city/city.tscn") as PackedScene).instantiate() as Node3D
	city.set(&"day_cycle", false)
	root.add_child(city)
	current_scene = city
	var cam: Node3D = city.get(&"cam") as Node3D
	cam.set_process(false)
	var cam3d: Camera3D = cam.get(&"camera") as Camera3D
	var terrain: Node3D = city.get(&"terrain") as Node3D
	var focus: Vector3 = Vector3.ZERO
	var eye: Vector3 = Vector3(0, 10, 16)
	for f: Dictionary in city.call(&"footprints") as Array[Dictionary]:
		if String(f["def_id"]) != "keep":
			continue
		var c: Vector2 = f["c"]
		var rot: float = float(f["rot"])
		var az: Vector2 = Vector2(sin(rot), cos(rot))
		var ax: Vector2 = Vector2(cos(rot), -sin(rot))
		var door: Vector2 = c + az * ((f["fp"] as Vector2).y * 0.5 + 3.0)
		var e: Vector2 = door + az * 15.0 + ax * 4.0
		focus = Vector3(door.x, float(terrain.call(&"height_at", door.x, door.y)) + 0.8, door.y)
		eye = Vector3(e.x, focus.y + 9.0, e.y)
		break
	var warm_s: float = float(OS.get_environment("WARM_S")) if OS.get_environment("WARM_S") != "" else 20.0
	var step_s: float = float(OS.get_environment("STEP")) if OS.get_environment("STEP") != "" else 0.5
	var frames: int = int(OS.get_environment("FRAMES")) if OS.get_environment("FRAMES") != "" else 8
	var out: String = OS.get_environment("OUT") if OS.get_environment("OUT") != "" else "user://gate"
	RenderingServer.render_loop_enabled = false
	for i: int in int(warm_s * 60.0):
		await process_frame
	for k: int in frames:
		for i: int in maxi(int(step_s * 60.0) - 2, 0):
			await process_frame
		RenderingServer.render_loop_enabled = true
		cam3d.global_position = eye
		cam3d.look_at(focus, Vector3.UP)
		await process_frame
		await process_frame
		var path: String = "%s_%d.png" % [out, k]
		root.get_texture().get_image().save_png(path if path.begins_with("/") else ProjectSettings.globalize_path(path))
		RenderingServer.render_loop_enabled = false
		print("saved ", path, "  walkers vis ", (city.get(&"citizens") as Node).call(&"visible_count"))

func _shot(city: Node3D, cam: Node3D, shot: String) -> void:
	var cam3d: Camera3D = cam.get(&"camera") as Camera3D
	var terrain: Node3D = city.get(&"terrain") as Node3D
	cam.set_process(true)
	match shot:
		"overview":
			cam.set_process(false)
		"build":
			cam.call(&"frame", Vector3(47, 0, 4), 34.0, deg_to_rad(28.0), deg_to_rad(52.0))
			await process_frame
			cam.call(&"frame", Vector3(44, 0, -6), 42.0, deg_to_rad(90.0), deg_to_rad(52.0))
			city.call(&"enter_build_mode", "house")
		"street", "market", "farm":
			cam.set_process(false)
	if shot == "overview":
		# Higher and further back than the play camera's 90 m cap, to take in
		# the whole town, the shanties on the high road and the fields.
		cam3d.global_position = Vector3(62.0, 92.0, 128.0)
		cam3d.look_at(Vector3(4.0, 0.0, 14.0), Vector3.UP)
	for i: int in 8:
		await process_frame
	if shot == "street":
		# Stand on the high street east of the square, eye a little above head height.
		var roads: CityRoads = city.get(&"roads") as CityRoads
		var best: Vector2 = Vector2(40.0, CityRoads.highway_z(40.0))
		var best_d: float = INF
		for p: Vector2 in roads.nodes:
			if absf(p.y - CityRoads.highway_z(p.x)) < 1.0 and absf(p.x - 38.0) < best_d:
				best_d = absf(p.x - 38.0)
				best = p
		var eye: Vector3 = Vector3(best.x, 0.0, best.y)
		eye.y = float(terrain.call(&"height_at", eye.x, eye.z)) + 3.4
		var tx: float = best.x - 30.0
		var at: Vector3 = Vector3(tx, 0.0, CityRoads.highway_z(tx))
		at.y = float(terrain.call(&"height_at", at.x, at.z)) + 1.2
		cam3d.global_position = eye
		cam3d.look_at(at, Vector3.UP)
	elif shot == "farm":
		# Close on the first farm's stock pen and yard.
		for f: Dictionary in city.call(&"footprints") as Array[Dictionary]:
			if String(f["def_id"]) != "farm":
				continue
			var c: Vector2 = f["c"]
			var rot: float = float(f["rot"])
			var ax: Vector2 = Vector2(cos(rot), -sin(rot))
			var az: Vector2 = Vector2(sin(rot), cos(rot))
			# Loaded at run time: a class reference here would compile the
			# builder (and its autoload deps) before the autoloads exist.
			var dressing: GDScript = load("res://scenes/city/city_dressing.gd") as GDScript
			var pen: Dictionary = dressing.call(&"farm_pen", c, f["fp"], rot, city.get(&"roads"), terrain) as Dictionary
			var focus: Vector2 = (pen["c"] as Vector2) if not pen.is_empty() else c
			var eye3: Vector2 = focus + az * 10.0 + ax * 7.0
			var e3: Vector3 = Vector3(eye3.x, float(terrain.call(&"height_at", eye3.x, eye3.y)) + 5.5, eye3.y)
			cam3d.global_position = e3
			cam3d.look_at(Vector3(focus.x, float(terrain.call(&"height_at", focus.x, focus.y)) + 0.4, focus.y), Vector3.UP)
			break
	elif shot == "market":
		var pr: Rect2 = CityRoads.PLAZA
		var eye2: Vector3 = Vector3(pr.end.x - 1.0, 0.0, pr.end.y - 1.0)
		eye2.y = float(terrain.call(&"height_at", eye2.x, eye2.z)) + 12.0
		cam3d.global_position = eye2
		var c: Vector2 = pr.get_center() + Vector2(-3.0, -3.0)
		cam3d.look_at(Vector3(c.x, float(terrain.call(&"height_at", c.x, c.y)), c.y), Vector3.UP)
	var t0: int = Time.get_ticks_msec()
	for i: int in 6:
		await process_frame
	var ms: float = float(Time.get_ticks_msec() - t0) / 6.0
	var out: String = "res://docs/screenshots/city_r2_%s.png" % shot
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(out))
	print("saved ", out, "  ms/frame ", ms, "  draw calls ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), "  prims ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME), "  walkers vis ", (city.get(&"citizens") as Node).call(&"visible_count"))
	if shot == "build":
		city.call(&"exit_build_mode")
