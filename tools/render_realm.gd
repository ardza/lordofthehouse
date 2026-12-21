extends SceneTree
## Dev renderer for the realm map. Run (needs a display, e.g. xvfb-run):
##   xvfb-run -a -s "-screen 0 1920x1080x24" godot --path . --rendering-driver opengl3 \
##     --resolution 1920x1080 -s res://tools/render_realm.gd
## Env: OUT=<png path> (default user://realm.png), SHOT=overview|select|close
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
		"select":
			realm.call("select", "horse_plains")
			realm.set("_glide", true)
			realm.set("zoom", 30.0)
		"close":
			realm.call("select", "iron_highlands")
			realm.set("_glide", true)
			realm.set("zoom", 20.0)
			realm.set("pitch", 42.0)
			realm.set("yaw", -18.0)
		"coast":
			realm.call("select", "saltmere_coast")
			realm.set("_glide", true)
			realm.set("zoom", 24.0)
			realm.set("pitch", 46.0)
			realm.set("yaw", 20.0)
		"capital":
			realm.call("select", "capital")
			realm.set("_glide", true)
			realm.set("zoom", 18.0)
			realm.set("pitch", 40.0)
		_:
			realm.set("zoom", 64.0)
			realm.set("pitch", 60.0)
			realm.set("focus", Vector3(0, 0, -7))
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
