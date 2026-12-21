extends SceneTree
## Dev renderer for the realm map. Run (needs a display, e.g. xvfb-run):
##   xvfb-run -a -s "-screen 0 1920x1080x24" godot --path . --rendering-driver opengl3 \
##     --resolution 1920x1080 -s res://tools/render_realm.gd
## Env: OUT=<png path> (default user://realm.png), SHOT=overview|highlands|capital|column|editor|march
func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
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
			var hp: Vector3 = (realm.get("fx") as RealmFx).host_position("host_royal")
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
			realm.call("select", "army:host_royal")
			realm.call("enter_march", "host_royal")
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
