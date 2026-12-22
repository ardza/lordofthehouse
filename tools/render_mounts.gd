extends SceneTree
## Dev tool (art review only; nothing here is used by the game): candidate
## renders for the horse, a mounted rider and seated councillors on a bench.
##   MODE=horse  OUT=/abs/out.png  xvfb-run ... godot --path . -s res://tools/render_mounts.gd
##   MODE=bench  OUT=/abs/out.png  [BENCH=res://...glb]
## The riding and sitting poses are authored here on the MRPG skeleton (in
## the same way as the combat stances: pelvis placed, thighs/shins aimed,
## feet flat) by a tool-side SkeletonModifier3D, so they can be reviewed
## before anything goes into CharacterVisual.

const HORSE: String = "res://assets/candidates/animals/Horse.fbx"
const HORSE_LEN: float = 2.4        # nose to rump, metres (a ~15 hh riding horse)
const WITHERS: float = 1.25         # Shoulders bone height; puts the withers at ~1.55 m (15 hh)

func _initialize() -> void:
	_run.call_deferred()

func _env(key: String, def: String) -> String:
	var v: String = OS.get_environment(key)
	return def if v == "" else v

func _vec(s: String) -> Vector3:
	var p: PackedStringArray = s.split(",")
	return Vector3(float(p[0]), float(p[1]), float(p[2]))

func _world() -> Node3D:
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
	return world

func _label(world: Node3D, text: String, pos: Vector3) -> void:
	if _env("LABELS", "1") != "1":
		return
	var l := Label3D.new()
	l.text = text
	l.font_size = 36
	l.pixel_size = 0.004
	l.position = pos
	l.rotation_degrees = Vector3(-70, 0, 0)
	l.outline_size = 8
	world.add_child(l)

func _run() -> void:
	var world: Node3D = _world()
	if _env("MODE", "horse") == "bench":
		await _bench(world)
	else:
		await _horses(world)
	for k: int in 16:
		await process_frame
	var out: String = _env("OUT", "/tmp/mounts.png")
	root.get_texture().get_image().save_png(out)
	print("saved ", out)
	quit()

# ------------------------------------------------------------------ horse

func _horse(world: Node3D, anim: String, frac: float, pos: Vector3, yaw_deg: float) -> Node3D:
	var n: Node3D = (load(HORSE) as PackedScene).instantiate() as Node3D
	for extra: Node in n.find_children("*", "Camera3D", true, false) + n.find_children("*", "Light3D", true, false):
		extra.free()
	var holder := Node3D.new()
	world.add_child(holder)
	holder.add_child(n)
	holder.position = pos
	holder.rotation.y = deg_to_rad(yaw_deg)
	# Scale so the withers stand ~1.55 m (a 15 hh riding horse).
	var sk: Skeleton3D = n.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var wy: float = (sk.global_transform * sk.get_bone_global_rest(sk.find_bone("Shoulders"))).origin.y
	n.scale *= WITHERS / maxf(wy, 0.001)
	var ap: AnimationPlayer = n.find_child("AnimationPlayer", true, false) as AnimationPlayer
	ap.play("Armature|" + anim)
	ap.seek(ap.current_animation_length * frac, true)
	ap.pause()
	if _env("DEBUG", "") == "1":
		var mi: MeshInstance3D = n.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
		print("horse ", anim, " aabb ", mi.global_transform * mi.bake_mesh_from_current_skeleton_pose().get_aabb())
	return holder

## World transform of the saddle: on the back above the Torso bone.
func _saddle(horse: Node3D) -> Transform3D:
	var sk: Skeleton3D = horse.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var t: Transform3D = sk.global_transform * sk.get_bone_global_pose(sk.find_bone("Torso"))
	var body: Transform3D = sk.global_transform * sk.get_bone_global_pose(sk.find_bone("Hips"))
	var fwd: Vector3 = (t.origin - body.origin)
	fwd.y = 0.0
	fwd = fwd.normalized()
	var up_off: float = HORSE_LEN * 0.075          # back surface above the spine bone
	return Transform3D(Basis.looking_at(fwd, Vector3.UP), t.origin + Vector3.UP * up_off - fwd * HORSE_LEN * 0.16)

func _horses(world: Node3D) -> void:
	var gaits: Array = [["Idle", 0.2, "idle"], ["WalkSlow", 0.3, "walk"], ["Walk", 0.35, "trot"], ["Run", 0.45, "gallop"]]
	var x: float = -6.0
	if _env("ROW", "1") != "1":
		gaits = []        # riders only (close-up)
		x = 0.4
	var soldier := CharacterVisual.new()
	soldier.model_id = &"mrpg_man_at_arms"
	world.add_child(soldier)
	soldier.position = Vector3(x, 0, 0 if gaits.size() > 0 else -3.2)
	soldier.rotation.y = PI
	_label(world, "man_at_arms", Vector3(x, 0.05, 1.6))
	x += 1.9
	for g: Array in gaits:
		_horse(world, String(g[0]), float(g[1]), Vector3(x, 0, 0), 90.0)
		_label(world, "horse " + String(g[2]), Vector3(x, 0.05, 1.6))
		x += 3.3
	if _env("DEBUG", "") == "1":
		await process_frame
		for c: Node in soldier.find_children("*", "MeshInstance3D", true, false):
			var q := c as MeshInstance3D
			if q.skin != null:
				print("soldier ", q.name, " ", q.global_transform * q.bake_mesh_from_current_skeleton_pose().get_aabb())
	# Ridden: a knight on an idle horse and on a galloping one (behind the row).
	await process_frame
	var riders: Array = [["Idle", 0.2, Vector3(-2.6, 0, -4.2), 0.0], ["Run", 0.45, Vector3(2.8, 0, -4.2), 12.0]]
	for r: Array in riders:
		var h: Node3D = _horse(world, String(r[0]), float(r[1]), r[2] as Vector3, 60.0)
		await process_frame
		await process_frame
		var cv := CharacterVisual.new()
		cv.model_id = &"mrpg_knight"
		world.add_child(cv)
		await process_frame
		var sx: Transform3D = _saddle(h)
		var pose := _Pose.new()
		pose.mode = &"ride"
		pose.lean = float(r[3])
		_attach_pose(cv, pose)
		# CharacterVisual faces -Z: turn it to the horse's forward.
		cv.global_transform = Transform3D(sx.basis.rotated(Vector3.UP, 0.0), sx.origin - Vector3.UP * pose.hip_height_m())
		cv.play(&"idle")
	var cam := Camera3D.new()
	world.add_child(cam)
	cam.fov = float(_env("FOV", "44"))
	cam.current = true
	cam.look_at_from_position(_vec(_env("CAM", "0.4,3.2,12.5")), _vec(_env("LOOK", "0.4,1.0,-1.5")))
	await process_frame

# ------------------------------------------------------------------ bench

func _bench(world: Node3D) -> void:
	var who: Array = [["mrpg_peasant", ""], ["mrpg_peasant", "res://assets/candidates/robe/robe_dark.glb"],
		["mrpg_knight", ""], ["mrpg_peasant_f", "res://assets/candidates/robe/robe_brown.glb"]]
	var xs: Array[float] = [-1.1, -0.37, 0.37, 1.1]
	var first: Skeleton3D = null
	for i: int in who.size():
		var cv := CharacterVisual.new()
		cv.model_id = StringName(who[i][0])
		world.add_child(cv)
		cv.position = Vector3(xs[i], 0, 0)
		cv.rotation.y = PI
		await process_frame
		if String(who[i][1]) != "":
			_dress(cv, String(who[i][1]))
		# Councillors come unarmed: hide the carried props (unskinned meshes).
		for m: Node in cv.find_children("*", "MeshInstance3D", true, false):
			if (m as MeshInstance3D).skin == null and not String(m.name).begins_with("Outfit_"):
				(m as MeshInstance3D).visible = false
		var pose := _Pose.new()
		pose.mode = &"sit"
		pose.variant = i
		_attach_pose(cv, pose)
		cv.play(&"idle")
		if first == null:
			first = cv.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	for k: int in 4:
		await process_frame
	# The seat sits under the thighs: hip-joint height less the thigh's half-thickness.
	var hip: Vector3 = (first.global_transform * first.get_bone_global_pose(first.find_bone("LeftUpperLeg"))).origin
	var knee: Vector3 = (first.global_transform * first.get_bone_global_pose(first.find_bone("LeftLowerLeg"))).origin
	var seat_h: float = minf(hip.y, knee.y) - 0.085
	print("seat ", seat_h, " hip ", hip, " knee ", knee)
	var bench: Node3D = _make_bench(world, seat_h, 3.0)
	bench.position = Vector3(0, 0, (hip.z + 0.0) - 0.02)
	var stand := CharacterVisual.new()
	stand.model_id = &"mrpg_man_at_arms"
	world.add_child(stand)
	stand.position = Vector3(2.3, 0, -0.7)
	stand.rotation.y = PI - 0.4
	var cam := Camera3D.new()
	world.add_child(cam)
	cam.fov = float(_env("FOV", "40"))
	cam.current = true
	cam.look_at_from_position(_vec(_env("CAM", "1.2,1.7,4.6")), _vec(_env("LOOK", "0.4,0.75,0")))
	await process_frame

## Bench: the Fantasy Props MegaKit bench if given (BENCH env), else a plank
## bench built from the MegaKit wood trim (seat, two trestle legs, a brace).
func _make_bench(world: Node3D, seat_h: float, length: float) -> Node3D:
	var g := Node3D.new()
	world.add_child(g)
	var path: String = _env("BENCH", "")
	if path != "" and ResourceLoader.exists(path):
		var n: Node3D = (load(path) as PackedScene).instantiate() as Node3D
		g.add_child(n)
		var aabb := AABB()
		var first: bool = true
		for m: Node in n.find_children("*", "MeshInstance3D", true, false):
			var mi := m as MeshInstance3D
			var b: AABB = mi.global_transform * mi.get_aabb()
			aabb = b if first else aabb.merge(b)
			first = false
		# Scale to the seat height, keep proportions; stretch along its length.
		var s: float = seat_h / maxf(aabb.size.y, 0.001)
		var long_x: bool = aabb.size.x >= aabb.size.z
		var along: float = length / maxf((aabb.size.x if long_x else aabb.size.z) * s, 0.001)
		n.scale = Vector3(s * (along if long_x else 1.0), s, s * (1.0 if long_x else along))
		if not long_x:
			n.rotation.y = PI * 0.5
		return g
	var wood: Material = load("res://assets/buildings/materials/TP_Wood.tres") as Material
	var parts: Array = [[Vector3(length, 0.07, 0.34), Vector3(0, seat_h - 0.035, 0)]]
	for sx: float in [-length * 0.38, length * 0.38]:
		parts.append([Vector3(0.07, seat_h - 0.07, 0.3), Vector3(sx, (seat_h - 0.07) * 0.5, 0)])
	parts.append([Vector3(length * 0.8, 0.06, 0.05), Vector3(0, 0.16, 0)])
	for p: Array in parts:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = p[0] as Vector3
		mi.mesh = bm
		mi.material_override = wood
		mi.position = p[1] as Vector3
		g.add_child(mi)
	return g

## Same outfit binding as tools/render_lineup.gd.
func _dress(cv: CharacterVisual, path: String) -> void:
	var sk: Skeleton3D = cv.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	for m: Node in sk.find_children("*", "MeshInstance3D", true, false):
		if String(m.name).contains("hair"):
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

func _attach_pose(cv: CharacterVisual, pose: _Pose) -> void:
	var sk: Skeleton3D = cv.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var s: float = 1.0
	var n: Node = sk
	while n != null and n != cv:
		if n is Node3D:
			s *= (n as Node3D).scale.x
		n = n.get_parent()
	pose.metre = 1.0 / maxf(s, 0.0001)
	sk.add_child(pose)   # after CharacterVisual's own rig: runs last
	pose.setup(sk)

## Sitting / riding pose on the MRPG skeleton (skeleton space: +Z forward,
## +X the character's left, Y up; distances in metres x `metre`).
##   sit  - pelvis on the seat (hip joints ~0.1 m above it), thighs level and
##          slightly apart, knees at ~90 degrees, shins vertical, feet flat;
##          torso upright, hands resting on the thighs (variant 1: forearms on
##          the knees, leaning in; variant 3: hands folded in the lap).
##   ride - pelvis at rest height over the saddle, thighs spread round the
##          barrel and forward, knees bent, heels down under the hips; left
##          fist forward at the reins, the sword arm left to the clip.
class _Pose extends SkeletonModifier3D:
	var mode: StringName = &"sit"
	var metre: float = 1.0
	var seat_h: float = 0.46
	var lean: float = 0.0
	var variant: int = 0
	var _hips: int = -1
	var _spine: int = -1
	var _legs: Array[PackedInt32Array] = []
	var _arms: Array[PackedInt32Array] = []
	var _foot_rest: Array[Basis] = []
	var _hips_rest: Basis = Basis.IDENTITY
	var _spine_rest: Basis = Basis.IDENTITY
	var _hip_rest_y: float = 0.9

	func setup(sk: Skeleton3D) -> void:
		_hips = sk.find_bone("Hips")
		_spine = sk.find_bone("Spine")
		_hips_rest = sk.get_bone_global_rest(_hips).basis.orthonormalized()
		_spine_rest = sk.get_bone_global_rest(_spine).basis.orthonormalized()
		_hip_rest_y = sk.get_bone_global_rest(_hips).origin.y
		for side: String in ["Left", "Right"]:
			var c := PackedInt32Array([sk.find_bone(side + "UpperLeg"), sk.find_bone(side + "LowerLeg"),
				sk.find_bone(side + "Foot"), sk.find_bone(side + "Toes")])
			_legs.append(c)
			_foot_rest.append(sk.get_bone_global_rest(c[2]).basis.orthonormalized())
			_arms.append(PackedInt32Array([sk.find_bone(side + "UpperArm"), sk.find_bone(side + "LowerArm"),
				sk.find_bone(side + "Hand")]))

	func hip_height_m() -> float:
		return _hip_rest_y / metre

	## Rotate `bone` (keeping its origin) so the vector to `child` points along dir.
	func _aim(sk: Skeleton3D, bone: int, child: int, dir: Vector3) -> void:
		var p: Transform3D = sk.get_bone_global_pose(bone)
		var cur: Vector3 = sk.get_bone_global_pose(child).origin - p.origin
		if cur.length() < 0.00001:
			return
		var q := Quaternion(cur.normalized(), dir.normalized())
		sk.set_bone_global_pose(bone, Transform3D(Basis(q) * p.basis, p.origin))

	func _process_modification_with_delta(_delta: float) -> void:
		var sk: Skeleton3D = get_skeleton()
		if sk == null or _hips < 0:
			return
		var ankle_y: float = sk.get_bone_global_rest(_legs[0][2]).origin.y
		var lb: float = sk.get_bone_global_rest(_legs[0][1]).origin.distance_to(sk.get_bone_global_rest(_legs[0][2]).origin)
		var thigh: Array[Vector3] = []
		var shin: Array[Vector3] = []
		var tilt: float = 0.0
		var hip_y: float = _hip_rest_y
		if mode == &"sit":
			# Hip joints on the seat plane + 0.1 m; feet land flat: the bench
			# height follows from the leg lengths (see seat_h in the tool).
			hip_y = ankle_y + lb + (_hip_rest_y - sk.get_bone_global_rest(_legs[0][0]).origin.y)
			tilt = -4.0 if variant != 1 else 14.0
			for s: float in [1.0, -1.0]:
				thigh.append(Vector3(0.1 * s, -0.03, 1.0))
				shin.append(Vector3(0.02 * s, -1.0, 0.06 if variant != 1 else 0.14))
		else:
			tilt = 6.0 + lean
			for s: float in [1.0, -1.0]:
				thigh.append(Vector3(0.55 * s, -0.7, 0.42))
				shin.append(Vector3(0.12 * s, -0.95, -0.22))
		# Pelvis upright (rest orientation), placed; torso from the rest pose
		# with a forward tilt at the hip.
		sk.set_bone_global_pose(_hips, Transform3D(_hips_rest, Vector3(0.0, hip_y, 0.0)))
		var sp: Transform3D = sk.get_bone_global_pose(_spine)
		sk.set_bone_global_pose(_spine, Transform3D(Basis(Vector3.RIGHT, deg_to_rad(tilt)) * _spine_rest, sp.origin))
		for i: int in 2:
			var c: PackedInt32Array = _legs[i]
			_aim(sk, c[0], c[1], thigh[i])
			_aim(sk, c[1], c[2], shin[i])
			var f: Transform3D = sk.get_bone_global_pose(c[2])
			var fb: Basis = _foot_rest[i]
			if mode == &"ride":
				fb = Basis(Vector3.UP, deg_to_rad(18.0 if i == 0 else -18.0)) * fb
				fb = Basis(Vector3.RIGHT, deg_to_rad(-12.0)) * fb   # heel down
			sk.set_bone_global_pose(c[2], Transform3D(fb, f.origin))
		# Arms.
		for i: int in 2:
			var a: PackedInt32Array = _arms[i]
			var s: float = 1.0 if i == 0 else -1.0
			if mode == &"sit":
				match variant:
					1:   # leaning in, forearms on the knees
						_aim(sk, a[0], a[1], Vector3(0.12 * s, -0.75, 0.62))
						_aim(sk, a[1], a[2], Vector3(-0.25 * s, -0.25, 1.0))
					3:   # hands folded in the lap
						_aim(sk, a[0], a[1], Vector3(0.1 * s, -0.95, 0.25))
						_aim(sk, a[1], a[2], Vector3(-0.75 * s, -0.2, 0.65))
					_:   # hands resting on the thighs
						_aim(sk, a[0], a[1], Vector3(0.14 * s, -0.9, 0.38))
						_aim(sk, a[1], a[2], Vector3(-0.1 * s, -0.62, 0.8))
			elif i == 0:
				_aim(sk, a[0], a[1], Vector3(0.12, -0.85, 0.45))
				_aim(sk, a[1], a[2], Vector3(-0.2, 0.05, 1.0))
