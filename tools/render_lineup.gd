extends SceneTree
## Dev tool: art-review lineup of arbitrary model candidates next to MRPG
## characters, scaled to real-world size, posed at an animation frame.
##   ITEMS="res://a/Horse.fbx|L2.4|Idle|0.3|0;cv:mrpg_man_at_arms|idle|0.45" \
##   OUT=/abs/out.png xvfb-run ... godot --path . -s res://tools/render_lineup.gd
## Item fields: scene path | size (L<len> longest horizontal, H<height>) |
## animation name substring | clip fraction | yaw degrees (0 = facing camera
## side-on, model's own +X toward the camera's right). "cv:<model_id>|<anim>|<frac>"
## places a CharacterVisual. Optional env: CAM=x,y,z LOOK=x,y,z FOV GAP LABELS.

func _initialize() -> void:
	_run.call_deferred()

func _env(key: String, def: String) -> String:
	var v: String = OS.get_environment(key)
	return def if v == "" else v

func _vec(s: String) -> Vector3:
	var p: PackedStringArray = s.split(",")
	return Vector3(float(p[0]), float(p[1]), float(p[2]))

func _bounds(n: Node3D) -> AABB:
	var out := AABB()
	var first: bool = true
	for m: Node in n.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		var local: AABB = mi.get_aabb()
		if mi.skin != null or mi.skeleton != NodePath(""):
			# Skinned: measure the posed mesh, not the bind pose.
			var baked: ArrayMesh = mi.bake_mesh_from_current_skeleton_pose()
			if baked != null:
				local = baked.get_aabb()
		var b: AABB = mi.global_transform * local
		out = b if first else out.merge(b)
		first = false
	return out

## Candidate outfit: skinned meshes from a glTF built on the same MRPG armature
## (same import bone map), bound to the character's own skeleton by bone name.
## The hair and the boots (fully inside the robe) are hidden.
func _dress(cv: CharacterVisual, path: String) -> void:
	var sk: Skeleton3D = cv.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	for m: Node in sk.find_children("*", "MeshInstance3D", true, false):
		if String(m.name).contains("hair") or String(m.name).contains("boots"):
			(m as MeshInstance3D).visible = false
	var src: Node = (load(path) as PackedScene).instantiate()
	for m: Node in src.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		var copy := MeshInstance3D.new()
		copy.name = "Outfit_" + mi.name
		copy.mesh = mi.mesh
		copy.skin = mi.skin
		sk.add_child(copy)
		copy.skeleton = NodePath("..")
	src.free()

func _run() -> void:
	var world := Node3D.new()
	root.add_child(world)
	var preset: StringName = StringName(_env("PRESET", "menu"))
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
	var items: PackedStringArray = _env("ITEMS", "").split(";")
	var gap: float = float(_env("GAP", "0.6"))
	var placed: Array[Node3D] = []
	var widths: Array[float] = []
	var labels: Array[String] = []
	var poses: Array = []
	for it: String in items:
		var f: PackedStringArray = it.split("|")
		if f[0].begins_with("cv:"):
			var cv := CharacterVisual.new()
			cv.model_id = StringName(f[0].trim_prefix("cv:"))
			world.add_child(cv)
			cv.rotation.y = PI + deg_to_rad(float(f[3]) if f.size() > 3 else 0.0)
			if f.size() > 4 and f[4] != "":
				await process_frame
				_dress(cv, f[4])
			placed.append(cv)
			widths.append(0.8)
			labels.append(String(cv.model_id).trim_prefix("mrpg_") + " " + f[1])
			poses.append([f[1], float(f[2]) if f.size() > 2 else 0.45])
			continue
		var n: Node3D = (load(f[0]) as PackedScene).instantiate() as Node3D
		for extra: Node in n.find_children("*", "Camera3D", true, false) + n.find_children("*", "Light3D", true, false):
			extra.free()   # FBX exports often carry the author's camera / lamp
		var holder := Node3D.new()
		world.add_child(holder)
		holder.add_child(n)
		var yaw: float = float(f[4]) if f.size() > 4 else 0.0
		holder.rotation.y = deg_to_rad(yaw)
		var ap: AnimationPlayer = n.find_child("AnimationPlayer", true, false) as AnimationPlayer
		var anim: String = ""
		if ap != null and f.size() > 2 and f[2] != "":
			for a: String in ap.get_animation_list():
				if a.to_lower().ends_with(f[2].to_lower()) or a.to_lower().contains(f[2].to_lower()):
					if anim == "" or a.to_lower().ends_with("|" + f[2].to_lower()):
						anim = a
			if anim != "":
				ap.play(anim)
				ap.seek(ap.current_animation_length * (float(f[3]) if f.size() > 3 else 0.3), true)
				ap.pause()
		await process_frame
		var b: AABB = _bounds(n)
		var spec: String = f[1] if f.size() > 1 else "H1"
		var cur: float = b.size.y if spec.begins_with("H") else maxf(b.size.x, b.size.z)
		if spec.begins_with("L"):
			# Longest horizontal measured in the holder's frame (yaw-independent).
			var hb: AABB = holder.global_transform.affine_inverse() * b
			cur = maxf(hb.size.x, hb.size.z)
		var s: float = float(spec.substr(1)) / maxf(cur, 0.00001)
		n.scale *= s
		await process_frame
		b = _bounds(n)
		n.position.y -= b.position.y
		placed.append(holder)
		widths.append(b.size.x)
		labels.append(f[0].get_file().get_basename() + (" " + anim.get_slice("|", 1) if anim != "" else ""))
		poses.append([])
		print("item ", f[0].get_file(), " scale=", s, " bounds=", b)
	var total: float = 0.0
	for w: float in widths:
		total += w + gap
	var x: float = -total * 0.5
	for i: int in placed.size():
		x += widths[i] * 0.5 + gap * 0.5
		var b: AABB = _bounds(placed[i]) if not (placed[i] is CharacterVisual) else AABB()
		var cx: float = (b.position.x + b.size.x * 0.5) - placed[i].position.x if b.size != Vector3.ZERO else 0.0
		placed[i].position.x = x - cx
		var cz: float = (b.position.z + b.size.z * 0.5) - placed[i].position.z if b.size != Vector3.ZERO else 0.0
		placed[i].position.z = -cz
		if _env("LABELS", "1") == "1":
			var l := Label3D.new()
			l.text = labels[i]
			l.font_size = 36
			l.pixel_size = 0.004
			l.position = Vector3(x, 0.05, 1.2)
			l.rotation_degrees = Vector3(-70, 0, 0)
			l.outline_size = 8
			world.add_child(l)
		x += widths[i] * 0.5 + gap * 0.5
	var cam := Camera3D.new()
	world.add_child(cam)
	cam.fov = float(_env("FOV", "40"))
	cam.current = true
	var dist: float = maxf(4.0, total * 0.95)
	cam.look_at_from_position(_vec(_env("CAM", "0,%f,%f" % [dist * 0.28, dist])), _vec(_env("LOOK", "0,0.8,0")))
	print("cam ", cam.global_position, " total ", total)
	for k: int in 6:
		await process_frame
	for i: int in placed.size():
		if placed[i] is CharacterVisual and poses[i].size() == 2:
			var cv: CharacterVisual = placed[i] as CharacterVisual
			var lg := StringName(poses[i][0])
			var real: String = cv._real(lg)
			var len: float = cv._player.get_animation(real).length if real != "" else 0.0
			cv.freeze_pose(lg, len * float(poses[i][1]))
	for k: int in 20:
		await process_frame
	var out: String = _env("OUT", "/tmp/lineup.png")
	root.get_texture().get_image().save_png(out)
	print("saved ", out)
	quit()
