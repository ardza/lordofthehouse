extends SceneTree
## Dev tool: renders building prefabs in a row with MRPG townsfolk for scale.
##   IDS=house_a,tavern PRESET=menu OUT=/tmp/x.png godot --path . -s res://tools/render_buildings.gd
## Optional: CAM=x,y,z  LOOK=x,y,z  FOV=40  GAP=4  LABELS=1

func _initialize() -> void:
	_run.call_deferred()

func _env(k: String, d: String) -> String:
	var v: String = OS.get_environment(k)
	return v if v != "" else d

func _vec(s: String) -> Vector3:
	var p: PackedStringArray = s.split(",")
	return Vector3(float(p[0]), float(p[1]), float(p[2]))

func _run() -> void:
	var ids: PackedStringArray = _env("IDS", "house_a").split(",")
	var preset: StringName = StringName(_env("PRESET", "menu"))
	var world := Node3D.new()
	root.add_child(world)
	var we := WorldEnvironment.new()
	we.environment = Atmosphere.make_environment(preset)
	world.add_child(we)
	var sun: DirectionalLight3D = Atmosphere.make_sun(preset)
	sun.directional_shadow_max_distance = float(_env("SHADOW", "120"))
	world.add_child(sun)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(600, 600)
	ground.mesh = pm
	ground.material_override = TerrainMaterial.make(&"grass")
	world.add_child(ground)
	var gap: float = float(_env("GAP", "4"))
	var widths: Array[float] = []
	var total: float = 0.0
	for id: String in ids:
		var ps: PackedScene = load("res://scenes/shared/buildings/" + id + ".tscn") as PackedScene
		var probe: Node3D = ps.instantiate() as Node3D
		var fp: Vector2 = probe.get_meta(&"footprint", Vector2(8, 8)) as Vector2
		probe.free()
		widths.append(fp.x)
		total += fp.x + gap
	var x: float = -total * 0.5
	var folk: Array[StringName] = [&"mrpg_peasant", &"mrpg_peasant_f", &"mrpg_smith", &"mrpg_man_at_arms", &"mrpg_knight", &"mrpg_levy"]
	for i: int in ids.size():
		var b: Node3D = (load("res://scenes/shared/buildings/" + ids[i] + ".tscn") as PackedScene).instantiate() as Node3D
		var cx: float = x + widths[i] * 0.5 + gap * 0.5
		b.position = Vector3(cx, 0, 0)
		world.add_child(b)
		var fp: Vector2 = b.get_meta(&"footprint", Vector2(8, 8)) as Vector2
		var v := CharacterVisual.new()
		v.model_id = folk[i % folk.size()]
		world.add_child(v)
		v.position = Vector3(cx + widths[i] * 0.25, 0, fp.y * 0.5 + 1.6)
		v.rotation.y = PI + 0.3
		if _env("LABELS", "1") == "1":
			var l := Label3D.new()
			l.text = ids[i]
			l.font_size = 64
			l.pixel_size = 0.01
			l.outline_size = 12
			l.position = Vector3(cx, 0.05, fp.y * 0.5 + 3.5)
			l.rotation_degrees.x = -70
			world.add_child(l)
		x += widths[i] + gap
	var cam := Camera3D.new()
	world.add_child(cam)
	cam.fov = float(_env("FOV", "40"))
	var dist: float = maxf(14.0, total * 0.95)
	cam.look_at_from_position(_vec(_env("CAM", "%f,%f,%f" % [total * 0.08, dist * 0.42, dist])),
		_vec(_env("LOOK", "0,4,0")))
	for f: int in 30:
		await process_frame
	root.get_texture().get_image().save_png(_env("OUT", "/tmp/buildings.png"))
	print("saved ", _env("OUT", "/tmp/buildings.png"))
	quit()
