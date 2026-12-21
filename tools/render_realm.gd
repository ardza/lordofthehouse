extends SceneTree
## Dev renderer for the realm map. Run (needs a display, e.g. xvfb-run):
##   xvfb-run -a -s "-screen 0 1920x1080x24" godot --path . --rendering-driver opengl3 \
##     --resolution 1920x1080 -s res://tools/render_realm.gd
## Env: OUT=<png path> (default user://realm.png), SHOT=overview|highlands|capital|column|editor|march
func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	if OS.get_environment("LIVE") == "1":
		_live_campaign()
	var ps: PackedScene = load("res://scenes/realm/realm_map.tscn")
	var realm: Node = ps.instantiate()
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
			var hp: Vector3 = (realm.get("fx") as RealmFx).host_position("home")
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
	var img: Image = root.get_texture().get_image()
	var out: String = OS.get_environment("OUT")
	if out == "":
		out = "user://realm.png"
	img.save_png(out)
	quit()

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
