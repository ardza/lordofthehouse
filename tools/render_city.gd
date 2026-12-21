extends SceneTree
## Dev renderer for the city scene. Env:
##   OUT=path.png  SHOT=overview|build|evening|close|info  FRAMES=n
## xvfb-run -a -s "-screen 0 1920x1080x24" godot --path . --rendering-driver opengl3 \
##   --resolution 1920x1080 -s res://tools/render_city.gd

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var shot: String = OS.get_environment("SHOT")
	if shot == "":
		shot = "overview"
	var ps: PackedScene = load("res://scenes/city/city.tscn") as PackedScene
	var city: Node3D = ps.instantiate() as Node3D
	if shot == "evening":
		city.set(&"day_phase", 0.8)
	city.set(&"day_cycle", false)
	root.add_child(city)
	current_scene = city
	await process_frame
	var cam: CityCamera = city.get(&"cam") as CityCamera
	match shot:
		"overview":
			cam.frame(Vector3(0, 0, 2), 62.0, deg_to_rad(22.0), deg_to_rad(38.0))
		"close":
			cam.frame(Vector3(-6, 0, 12), 22.0, deg_to_rad(35.0), deg_to_rad(33.0))
		"evening":
			cam.frame(Vector3(6, 0, 12), 34.0, deg_to_rad(-25.0), deg_to_rad(34.0))
		"build":
			cam.frame(Vector3(8, 0, 25), 34.0, deg_to_rad(10.0), deg_to_rad(45.0))
			city.call(&"enter_build_mode", "tavern")
		"buildbad":
			cam.frame(Vector3(12, 0, 15), 34.0, deg_to_rad(10.0), deg_to_rad(45.0))
			city.call(&"enter_build_mode", "house")
		"info":
			cam.frame(Vector3(12, 0, 17), 30.0, deg_to_rad(-15.0), deg_to_rad(40.0))
			await process_frame
			city.call(&"_select", 7)
		"far":
			cam.frame(Vector3(0, 0, 0), 90.0, deg_to_rad(0.0), deg_to_rad(30.0))
		"river":
			cam.frame(Vector3(0, 0, -50), 60.0, deg_to_rad(160.0), deg_to_rad(32.0))
	var frames: int = int(OS.get_environment("FRAMES")) if OS.get_environment("FRAMES") != "" else 90
	for i: int in frames:
		await process_frame
	var img: Image = root.get_texture().get_image()
	var out: String = OS.get_environment("OUT")
	if out == "":
		out = "/tmp/city.png"
	img.save_png(out)
	print("saved ", out)
	quit()
