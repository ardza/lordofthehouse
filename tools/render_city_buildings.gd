extends SceneTree
## Dev renderer: close-up contact sheet of every building type, to check that
## models sit in the ground (no plinths / hex tiles showing).
##   OUT=sheet.png xvfb-run ... godot --path . --rendering-driver opengl3 -s res://tools/render_city_buildings.gd

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var city: Node3D = (load("res://scenes/city/city.tscn") as PackedScene).instantiate() as Node3D
	city.set(&"day_cycle", false)
	root.add_child(city)
	current_scene = city
	await process_frame
	(city.get(&"hud") as CanvasLayer).visible = false
	var cam: Node3D = city.get(&"cam") as Node3D
	var ids: Array[String] = ["keep"]
	ids.append_array(city.get(&"build_ids") as Array[String])
	# Make sure every type exists at least once.
	var spots: Array[Vector2] = [Vector2(-30, 18), Vector2(30, 18), Vector2(-18, 33), Vector2(18, 33), Vector2(0, -33)]
	var si: int = 0
	for id: String in ids:
		if int(city.call(&"count_of", id)) == 0 and si < spots.size():
			city.call(&"_sb_place", id, Vector3(spots[si].x, 0, spots[si].y), 0.4, false)
			si += 1
	city.get(&"terrain").call(&"commit_mask")
	if OS.get_environment("IDS") != "":
		var only: Array[String] = []
		for x: String in OS.get_environment("IDS").split(","):
			only.append(x)
		ids = only
	var cols: int = 4 if ids.size() > 4 else 2
	var cell: Vector2i = Vector2i(480, 270) if cols == 4 else Vector2i(960, 540)
	var rows: int = int(ceil(float(ids.size()) / float(cols)))
	var sheet: Image = Image.create(cell.x * cols, cell.y * rows, false, Image.FORMAT_RGBA8)
	var i: int = 0
	for id: String in ids:
		var uids: Array[int] = city.call(&"uids_of", [id] as Array[String]) as Array[int]
		var c: Vector2 = Vector2.ZERO
		if id == "wall":
			for f: Dictionary in city.call(&"footprints") as Array[Dictionary]:
				if String(f["def_id"]) == "wall":
					c = f["c"]
		elif not uids.is_empty():
			c = (city.call(&"building_info", uids[0]) as Dictionary)["c"]
		var dist: float = (13.0 if id != "keep" else 20.0) * float(OS.get_environment("ZOOM") if OS.get_environment("ZOOM") != "" else "1.0")
		cam.call(&"frame", Vector3(c.x, 0, c.y), dist, deg_to_rad(30.0 + 40.0 * float(i % 3)), deg_to_rad(30.0))
		for k: int in 3:
			await process_frame
		var img: Image = root.get_texture().get_image()
		img.resize(cell.x, cell.y, Image.INTERPOLATE_BILINEAR)
		img.convert(Image.FORMAT_RGBA8)
		sheet.blit_rect(img, Rect2i(Vector2i.ZERO, cell), Vector2i((i % cols) * cell.x, (i / cols) * cell.y))
		print("shot ", id)
		i += 1
	var out: String = OS.get_environment("OUT")
	sheet.save_png(out if out != "" else "/tmp/city_buildings.png")
	quit()
