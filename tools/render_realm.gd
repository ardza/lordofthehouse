extends SceneTree
## Dev renderer for the realm map. Run (needs a display, e.g. xvfb-run):
##   xvfb-run -a -s "-screen 0 1920x1080x24" godot --path . --rendering-driver opengl3 \
##     --resolution 1920x1080 -s res://tools/render_realm.gd
## Env: OUT=<png path> (default user://realm.png), SEED=<landscape seed>,
##   SHOT=overview|mid|forest|close_farm|highlands|capital|column|editor|farmland|stages|village|march
func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	if OS.get_environment("LIVE") == "1":
		_live_campaign()
	var ps: PackedScene = load("res://scenes/realm/realm_map.tscn")
	var realm: Node = ps.instantiate()
	if OS.get_environment("SEED") != "":
		realm.set("world_seed", int(OS.get_environment("SEED")))
	root.add_child(realm)
	current_scene = realm
	for i: int in 10:
		await process_frame
	var shot: String = OS.get_environment("SHOT")
	if shot == "":
		shot = "overview"
	match shot:
		"highlands":
			realm.call("select", "iron_highlands")
			realm.set("_glide", true)
			realm.set("zoom", 46.0)
			realm.set("pitch", 34.0)
			realm.set("yaw", -14.0)
		"capital":
			realm.call("select", "capital")
			realm.set("_glide", true)
			realm.set("zoom", 34.0)
			realm.set("pitch", 44.0)
		"column":
			var cid: String = "home"
			for a: Dictionary in ((realm.get("fiefs") as Object).call("armies") as Array[Dictionary]):
				if String(a.get("owner", "")) == "player" and int(a.get("size", 0)) > 0 and String(a["id"]) != "home":
					cid = String(a["id"])
					break
			var hp: Vector3 = (realm.get("fx") as RealmFx).host_position(cid)
			realm.call("select", "")
			realm.set("focus", hp)
			realm.set("zoom", 12.0)
			realm.set("pitch", 40.0)
			realm.set("yaw", 20.0)
		"editor":
			realm.call("select", "capital")
			realm.call("enter_divide")
			var terrain: RealmTerrain = realm.get("terrain")
			var free: Array[int] = []
			for i: int in terrain.parcels.size():
				var p: Dictionary = terrain.parcels[i]
				if String(p["province_id"]) == "capital" and not bool(p.get("seat", false)) and String(p.get("fief_id", "")) == "":
					free.append(i)
			var cap: Vector3 = realm.call("_seat_pos", "capital")
			free.sort_custom(func(x: int, y: int) -> bool:
				return terrain.parcel_world(x).distance_to(cap) < terrain.parcel_world(y).distance_to(cap))
			if not free.is_empty():
				realm.call("toggle_parcel", free[0])
				for n: int in terrain.parcel_adj[free[0]]:
					if free.has(n):
						realm.call("toggle_parcel", n)
						break
				realm.set("focus", terrain.parcel_world(free[0]))
			realm.set("zoom", 58.0)
			realm.set("pitch", 58.0)
		"farmland":
			var a: Vector3 = realm.call("_seat_pos", "capital")
			var b: Vector3 = realm.call("_seat_pos", "greywood")
			realm.call("select", "")
			realm.set("focus", a.lerp(b, 0.45))
			realm.set("zoom", 62.0)
			realm.set("pitch", 42.0)
			realm.set("yaw", 15.0)
		"stages":
			# one lord's seat at each stage, side by side on open ground
			var terrain: RealmTerrain = realm.get("terrain")
			var a: Vector3 = realm.call("_seat_pos", "capital")
			var b: Vector3 = realm.call("_seat_pos", "horse_plains")
			var mid: Vector3 = a.lerp(b, 0.5)
			var side: Vector3 = Vector3.RIGHT
			var col: Dictionary = realm.call("_colors", "player")
			var names: Array[String] = ["Ashford", "Brackenhurst", "Coldwater Keep", "Dunmere"]
			realm.set("zoom", 30.0)
			for i: int in 4:
				var p: Vector3 = mid + side * (float(i) - 1.5) * 7.5
				p.y = terrain.surface_at(Vector2(p.x, p.z))
				var c: RealmCastle = RealmCastle.new(terrain)
				c.position = p
				c.scale = Vector3.ONE * 2.4
				terrain.add_child(c)
				c.setup({"name": names[i], "stage": i, "lord_name": "Ser Aldric"}, col, false)
				c.label.scale = Vector3.ONE * (float(realm.call("label_scale")) / 2.4) * 0.9
				c.sub.scale = c.label.scale
			realm.call("select", "")
			realm.set("focus", mid)
			realm.set("zoom", 30.0)
			realm.set("pitch", 40.0)
			realm.set("yaw", 0.0)
		"forest", "close_farm", "mid", "forest_deep":
			# close zoom over woodland / farmland, or a mid zoom over a province
			var terrain: RealmTerrain = realm.get("terrain")
			var at: String = OS.get_environment("KEY")
			if at == "":
				at = "greywood" if shot.begins_with("forest") else "capital"
			var spot: Vector3 = realm.call("_seat_pos", at)
			spot = _find_spot(terrain, spot, shot)
			realm.call("select", "")
			realm.set("focus", spot)
			realm.set("zoom", 110.0 if shot == "mid" else (36.0 if shot == "forest" else 16.0))
			realm.set("pitch", 50.0 if shot == "mid" else 38.0)
			realm.set("yaw", 10.0)
		"hamlet_close", "capital_close", "fief_close":
			# the player's close camera over a hamlet, the capital, a fief castle
			var terrain: RealmTerrain = realm.get("terrain")
			var cap: Vector3 = realm.call("_seat_pos", "capital")
			var spot: Vector3 = cap
			if shot == "hamlet_close" and not terrain.hamlets.is_empty():
				var best: float = 1e9
				for hm: Dictionary in terrain.hamlets:
					var hw: Vector2 = hm["w"]
					var d: float = hw.distance_to(Vector2(cap.x, cap.z))
					if d < best:
						best = d
						spot = Vector3(hw.x, terrain.surface_at(hw), hw.y)
			elif shot == "fief_close":
				var b: Vector3 = realm.call("_seat_pos", "horse_plains")
				spot = cap.lerp(b, 0.4)
				spot.y = terrain.surface_at(Vector2(spot.x, spot.z))
				var c: RealmCastle = RealmCastle.new(terrain)
				c.position = spot
				c.scale = Vector3.ONE * 2.4
				terrain.add_child(c)
				c.setup({"name": "Ashford", "stage": 2, "lord_name": "Ser Aldric"}, realm.call("_colors", "player"), false)
				terrain.add_ground(Vector2(spot.x, spot.z), 2.4 * RealmCastle.STONE_R * 1.6, 2.4 * RealmCastle.STONE_R * 1.05)
			realm.call("select", "")
			realm.set("focus", spot)
			realm.set("zoom", 16.0)
			realm.set("pitch", 38.0)
			realm.set("yaw", 10.0)
		"village":
			realm.call("select", "horse_plains")
			realm.set("_glide", true)
			realm.set("zoom", 26.0)
			realm.set("pitch", 42.0)
		"march":
			var aid: String = "home"
			for a: Dictionary in ((realm.get("fiefs") as Object).call("armies") as Array[Dictionary]):
				if String(a.get("owner", "")) == "player" and int(a.get("size", 0)) > 0:
					aid = String(a["id"])
					break
			realm.call("select", "army:" + aid)
			realm.call("enter_march", aid)
			realm.set("focus", realm.call("_seat_pos", "horse_plains"))
			realm.set("zoom", 90.0)
			realm.set("pitch", 60.0)
		_:
			realm.set("zoom", 240.0)
			realm.set("pitch", 64.0)
			realm.set("focus", Vector3(0, 0, -14))
			realm.call("select", "")
	var frames: int = int(OS.get_environment("FRAMES")) if OS.get_environment("FRAMES") != "" else 90
	for i: int in frames:
		await process_frame
	if OS.get_environment("PERF") == "1":
		var vp_rid: RID = root.get_viewport_rid()
		RenderingServer.viewport_set_measure_render_time(vp_rid, true)
		var cpu: float = 0.0
		var gpu: float = 0.0
		var n: int = 20
		for i: int in n:
			await process_frame
			cpu += RenderingServer.viewport_get_measured_render_time_cpu(vp_rid)
			gpu += RenderingServer.viewport_get_measured_render_time_gpu(vp_rid)
		print("PERF shot=%s draw_calls=%d primitives=%d objects=%d render_cpu_ms=%.2f render_gpu_ms=%.2f process_ms=%.2f trees=%d" % [shot,
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME),
			cpu / float(n), gpu / float(n), Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
			(realm.get("terrain") as RealmTerrain).tree_count()])
	# ZOOMS="60,40,34,...": a zoom-in sequence (frame every ZSTEP frames),
	# saved as OUT with _00, _01 ... before the extension.
	if OS.get_environment("ZOOMS") != "":
		var base_out: String = OS.get_environment("OUT")
		var step: int = int(OS.get_environment("ZSTEP")) if OS.get_environment("ZSTEP") != "" else 3
		var zi: int = 0
		for zs: String in OS.get_environment("ZOOMS").split(","):
			realm.set("zoom", float(zs))
			for i: int in step:
				await process_frame
			var cam: Camera3D = realm.get("camera")
			print("ZOOM %02d zoom=%s cam_dist=%.1f" % [zi, zs, cam.position.distance_to(realm.get("focus") as Vector3)])
			root.get_texture().get_image().save_png(base_out.get_basename() + "_%02d.png" % zi)
			zi += 1
		quit()
		return
	var img: Image = root.get_texture().get_image()
	var out: String = OS.get_environment("OUT")
	if out == "":
		out = "user://realm.png"
	img.save_png(out)
	quit()

## Nearest ground to `from` that is forest (mask g) / farmland (mask b), or the
## province's seat itself for the mid zoom.
func _find_spot(terrain: RealmTerrain, from: Vector3, shot: String) -> Vector3:
	if shot == "mid":
		return from
	var best: Vector3 = from
	var bd: float = INF
	for r: int in range(6, 60, 2):
		for k: int in 24:
			var a: float = TAU * float(k) / 24.0
			var w: Vector2 = Vector2(from.x, from.z) + Vector2(cos(a), sin(a)) * float(r)
			var mk: Color = terrain.mask_at(w)
			# a wood's edge (so the trees, glades and undergrowth read), or open fields
			var ok: bool = (mk.g > 0.35 and mk.g < 0.75) if shot == "forest" else (mk.g > 0.85 if shot == "forest_deep" else (mk.b > 0.6 and mk.g < 0.2))
			if ok and float(r) < bd:
				bd = float(r)
				best = Vector3(w.x, terrain.surface_at(w), w.y)
		if bd < INF:
			break
	return best

## LIVE=1: a real campaign a few weeks in, with a granted fief, a marching host
## and traffic on the roads.
func _live_campaign() -> void:
	var game: Node = root.get_node("/root/Game")
	game.set("battle_requests_enabled", false)
	game.call("new_campaign", "House Varn", {"emblem": "tower", "primary": Color(0.16, 0.30, 0.58), "secondary": Color(0.86, 0.72, 0.36)}, "coin_charter", 7)
	var parcels: Array = game.call("get_parcels", "capital")
	var pick: Array[String] = []
	for p: Variant in parcels:
		var d: Dictionary = p
		if bool(d.get("seat", false)):
			continue
		if pick.is_empty():
			pick.append(String(d["id"]))
		elif (d.get("neighbors", []) as Array).has(pick[0]) and pick.size() < 2:
			pick.append(String(d["id"]))
	var res: Dictionary = game.call("create_fief", pick)
	var fid: String = String(res.get("fief_id", ""))
	if fid != "":
		var cands: Array = game.call("get_lord_candidates", fid)
		if not cands.is_empty():
			game.call("grant_fief", fid, String((cands[0] as Dictionary).get("char_id", "")), {"tax_share": 0.2, "levy_share": 0.1})
	game.call("advance_days", 120)
	game.call("dispatch_army", "", {}, "horse_plains")
	game.call("advance_days", 1)
