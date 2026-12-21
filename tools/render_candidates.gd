extends SceneTree
## Dev tool: renders character candidates for art review.
##   MODE=lineup MODELS=mrpg_knight,mrpg_peasant OUT=/abs/out.png \
##     xvfb-run -a -s "-screen 0 1600x900x24" godot --path . --rendering-driver opengl3 \
##     --resolution 1600x900 -s res://tools/render_candidates.gd
##   MODE=poses MODELS=mrpg_knight ANIMS=idle,walk,attack,thrust@0.2,block,death OUT=...
##   (attack ids freeze at impact; "id@0.2" freezes at 20% of the clip)
## Optional: PRESET=menu|battle|city|realm, LABELS=0, SPACING=1.3

const DEFAULT_ANIMS: String = "idle,walk,attack,block,hit,death"

func _initialize() -> void:
	_run.call_deferred()

func _env(key: String, def: String) -> String:
	var v: String = OS.get_environment(key)
	return def if v == "" else v

func _run() -> void:
	var mode: String = _env("MODE", "lineup")
	var preset: StringName = StringName(_env("PRESET", "menu"))
	var models: PackedStringArray = _env("MODELS", "knight").split(",")
	var anims: PackedStringArray = _env("ANIMS", DEFAULT_ANIMS).split(",")
	var labels: bool = _env("LABELS", "1") == "1"
	var spacing: float = float(_env("SPACING", "1.3"))
	var out: String = _env("OUT", "/tmp/candidate.png")

	var world := Node3D.new()
	root.add_child(world)
	var we := WorldEnvironment.new()
	we.environment = Atmosphere.make_environment(preset)
	world.add_child(we)
	world.add_child(Atmosphere.make_sun(preset))
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(400, 400)
	ground.mesh = pm
	ground.material_override = TerrainMaterial.make(&"grass")
	world.add_child(ground)
	_add_backdrop(world)

	if mode == "clash":
		await _clash(world, out)
		return
	var count: int = models.size() if mode == "lineup" else anims.size()
	var x0: float = -spacing * float(count - 1) * 0.5
	for i: int in count:
		var id: StringName = StringName(models[i] if mode == "lineup" else models[0])
		var v := CharacterVisual.new()
		v.model_id = id
		world.add_child(v)
		v.position = Vector3(x0 + spacing * float(i), 0.0, 0.0)
		v.rotation.y = deg_to_rad(-18.0 + float(i % 2) * 8.0) + PI + deg_to_rad(float(_env("YAW", "0")))   # face the camera (+Z)
		if labels:
			var l := Label3D.new()
			l.text = String(id) if mode == "lineup" else String(anims[i])
			l.font_size = 40
			l.pixel_size = 0.004
			l.position = Vector3(x0 + spacing * float(i), 0.08, 0.75)
			l.rotation_degrees = Vector3(-60, 0, 0)
			l.modulate = Color(1, 0.95, 0.85)
			l.outline_size = 8
			world.add_child(l)
		if mode == "poses":
			var logical: StringName = StringName(anims[i].get_slice("@", 0))
			if _env("RAW", "0") == "1":
				pass
			elif CharacterVisual.LOOPING.has(logical):
				v.play(logical)
			else:
				v.play_once(logical)
	var cam := Camera3D.new()
	world.add_child(cam)
	var width: float = spacing * float(count)
	var dist: float = maxf(3.6, width * float(_env("ZOOM", "0.8")))
	cam.fov = 42.0
	cam.look_at_from_position(Vector3(0.0, 1.35, dist), Vector3(0.0, 0.9, 0.0))
	for f: int in 8:
		await process_frame
	# Freeze each pose at a characteristic moment.
	if mode == "poses":
		var vis: Array[Node] = world.find_children("*", "CharacterVisual", true, false)
		for i: int in vis.size():
			var cv: CharacterVisual = vis[i] as CharacterVisual
			# "thrust@0.2" freezes at 20% of the clip; plain attack ids freeze
			# at the impact frame, everything else at 45%.
			var logical: StringName = StringName(anims[i].get_slice("@", 0))
			var frac: float = 0.45
			if CharacterVisual.LEVELLED.has(logical):
				frac = -1.0
			frac = float(_env("FRAC_" + String(logical).to_upper(), str(frac)))
			if anims[i].contains("@"):
				frac = float(anims[i].get_slice("@", 1))
			if String(logical).to_lower().contains("death"):
				frac = 0.98
			cv.freeze_pose(logical, -1.0 if frac < 0.0 else _clip_len(cv, logical) * frac)
	for f: int in 24:
		await process_frame
	var img: Image = root.get_texture().get_image()
	img.save_png(out)
	print("saved ", out)
	quit()

## 2v2 clash storyboard: 4 frames composed into one 2x2 PNG.
func _clash(world: Node3D, out: String) -> void:
	var p_models: PackedStringArray = _env("PLAYER", "mrpg_knight,mrpg_man_at_arms").split(",")
	var r_models: PackedStringArray = _env("RIVAL", "mrpg_rival_man_at_arms,mrpg_rival_knight").split(",")
	var fighters: Array[CharacterVisual] = []
	for i: int in 4:
		var v := CharacterVisual.new()
		v.model_id = StringName(p_models[i] if i < 2 else r_models[i - 2])
		v.speed_jitter = 0.0
		world.add_child(v)
		var z: float = -1.1 if i % 2 == 0 else 1.1
		var player_side: bool = i < 2
		v.position = Vector3(-0.62 if player_side else 0.62, 0.0, z)
		# CharacterVisual forward is -Z: player faces +X (toward rivals), rivals face -X.
		v.rotation.y = -PI * 0.5 if player_side else PI * 0.5
		fighters.append(v)
	var cam := Camera3D.new()
	world.add_child(cam)
	cam.fov = 36.0
	# Front three-quarter on the player line, a little above head height.
	cam.look_at_from_position(Vector3(1.3, 2.0, 5.3), Vector3(-0.1, 0.9, 0.0))
	await process_frame
	# [player1, player2, rival1, rival2] -> [logical, fraction of clip or -1 = impact time]
	var frames: Array = [
		[[&"walk", 0.3], [&"walk", 0.75], [&"ready_idle", 0.2], [&"block", 0.5]],
		[[&"attack", 0.3], [&"thrust", 0.12], [&"block", 0.5], [&"attack_alt", 0.18]],
		[[&"attack", -1.0], [&"thrust", -1.0], [&"block_hit", 0.12], [&"hit_heavy", 0.22]],
		[[&"attack_alt2", -1.0], [&"ready_idle", 0.4], [&"bash", -1.0], [&"death_alt", 0.99]],
	]
	var tiles: Array[Image] = []
	for f: Array in frames:
		for i: int in 4:
			_pose(fighters[i], f[i][0], float(f[i][1]))
		for k: int in 6:
			await process_frame
		var img: Image = root.get_texture().get_image()
		img.resize(img.get_width() / 2, img.get_height() / 2, Image.INTERPOLATE_LANCZOS)
		tiles.append(img)
	var tw: int = tiles[0].get_width()
	var th: int = tiles[0].get_height()
	var sheet: Image = Image.create(tw * 2, th * 2, false, tiles[0].get_format())
	for i: int in 4:
		sheet.blit_rect(tiles[i], Rect2i(0, 0, tw, th), Vector2i((i % 2) * tw, (i / 2) * th))
	sheet.save_png(out)
	print("saved ", out)
	quit()

func _pose(v: CharacterVisual, logical: StringName, frac: float) -> void:
	v.set_speed_scale(1.0)
	v.freeze_pose(logical, -1.0 if frac < 0.0 else _clip_len(v, logical) * frac)

func _clip_len(v: CharacterVisual, logical: StringName) -> float:
	var ap: AnimationPlayer = v.find_child("AnimationPlayer", true, false) as AnimationPlayer
	var real: String = String((CharacterVisual.MODELS[v.model_id]["anims"] as Dictionary).get(logical, ""))
	if ap == null or not ap.has_animation(real):
		return 0.0
	return ap.get_animation(real).length

func _add_backdrop(world: Node3D) -> void:
	# A few rocks and a distant treeline silhouette so the fog has depth to work on.
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var rock_mat: ShaderMaterial = TerrainMaterial.make(&"rock")
	for i: int in 14:
		var r := MeshInstance3D.new()
		var sm := SphereMesh.new()
		var s: float = rng.randf_range(0.4, 2.2)
		sm.radius = s
		sm.height = s * rng.randf_range(0.9, 1.4)
		sm.radial_segments = 10
		sm.rings = 6
		r.mesh = sm
		r.material_override = rock_mat
		r.position = Vector3(rng.randf_range(-30, 30), -s * 0.3, rng.randf_range(-40, -8))
		r.scale = Vector3(1.0, rng.randf_range(0.5, 0.9), rng.randf_range(0.8, 1.3))
		world.add_child(r)
	var tree_mat := StandardMaterial3D.new()
	tree_mat.albedo_color = Color(0.05, 0.08, 0.05)
	tree_mat.roughness = 1.0
	for i: int in int(_env("TREES", "0")):
		var t := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		var h: float = rng.randf_range(7.0, 13.0)
		cm.top_radius = 0.0
		cm.bottom_radius = rng.randf_range(1.6, 2.6)
		cm.height = h
		cm.radial_segments = 8
		t.mesh = cm
		t.material_override = tree_mat
		t.position = Vector3(rng.randf_range(-70, 70), h * 0.5, rng.randf_range(-85, -50))
		world.add_child(t)
