extends SceneTree
# Dev tool: renders a lineup of the KayKit characters to a PNG for review.
func _init() -> void:
	var root3d := Node3D.new()
	get_root().add_child(root3d)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.35, 0.45, 0.6)
	sm.sky_horizon_color = Color(0.75, 0.7, 0.62)
	sky.sky_material = sm
	e.background_mode = Environment.BG_SKY
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.fog_enabled = true
	e.fog_density = 0.01
	env.environment = e
	root3d.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35, -40, 0)
	sun.light_energy = 1.3
	sun.light_color = Color(1.0, 0.92, 0.8)
	sun.shadow_enabled = true
	root3d.add_child(sun)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new(); pm.size = Vector2(40, 40)
	var gm := StandardMaterial3D.new(); gm.albedo_color = Color(0.33, 0.38, 0.22)
	pm.material = gm
	ground.mesh = pm
	root3d.add_child(ground)
	if OS.get_environment("MODE") == "buildings":
		var b := ["castle", "home_A", "tavern", "blacksmith", "lumbermill", "mine", "windmill", "barracks"]
		var bx := -7.0
		for n in b:
			var bs: PackedScene = load("res://assets/kaykit/medieval/buildings/blue/building_%s_blue.gltf" % n)
			var bi := bs.instantiate()
			root3d.add_child(bi)
			bi.position = Vector3(bx, 0, 0)
			bi.scale = Vector3.ONE * 1.0
			bx += 2.0
	var names := [] if OS.get_environment("MODE") == "buildings" else ["Knight", "Barbarian", "Rogue", "Rogue_Hooded", "Mage"]
	var x := -4.0
	for n in names:
		var ps: PackedScene = load("res://assets/kaykit/characters/%s.glb" % n)
		var inst := ps.instantiate()
		root3d.add_child(inst)
		inst.position = Vector3(x, 0, 0)
		x += 2.0
		var ap: AnimationPlayer = inst.find_child("AnimationPlayer", true, false)
		if ap:
			if n == "Knight":
				print(ap.get_animation_list())
			var a := "Idle" if ap.has_animation("Idle") else ap.get_animation_list()[0]
			ap.play(a)
	var cam := Camera3D.new()
	root3d.add_child(cam)
	var mode := OS.get_environment("MODE")
	if mode == "buildings":
		for c in root3d.get_children():
			if c.name.begins_with("Knight") or c is Node3D and c.scene_file_path.ends_with(".glb"):
				pass
		cam.look_at_from_position(Vector3(0, 6, 12), Vector3(0, 0.5, 0))
	else:
		cam.look_at_from_position(Vector3(0, 2.2, 7.5), Vector3(0, 1.0, 0))
	cam.fov = 50
	for i in 30:
		await process_frame
	var img := get_root().get_texture().get_image()
	img.save_png(OS.get_environment("OUT"))
	quit()
