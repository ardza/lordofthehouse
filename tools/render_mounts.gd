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

# ------------------------------------------------------------------ riding
# The rider is fitted to the measured horse, not to guesses:
#  1. A "Mount" frame rides on the horse's spine bone (BoneAttachment3D on
#     "Torso"): metres, -Z = the horse's forward, +Y up at rest.
#  2. The barrel is sliced in that frame (triangle/plane intersections, every
#     2 cm along the body, 1 cm in height) for every probed frame of idle,
#     walk, trot and gallop; the union of those slices is the envelope.
#  3. The seat goes on the back a fixed distance behind the withers; the
#     saddle is built on the envelope; thighs and shins are solved so that
#     knees and ankles sit outside the envelope by the limb radius plus a
#     margin, and the whole thigh and shin clear it.
#  4. The rider's real (skinned) vertices are then tested against the exact
#     slices of each probed frame; the worst depth inside the barrel is
#     printed, and the margin grows until it is zero.

const MOUNT_BONE: String = "Torso"
const GAITS: Array = [["Idle", "idle"], ["WalkSlow", "walk"], ["Walk", "trot"], ["Run", "gallop"]]
const PROBE_FRAMES: int = 6
const SEAT_BEHIND_WITHERS: float = 0.42   # pelvis this far behind the withers (m)
const PAD: float = 0.035                  # saddle seat thickness over the back (m)
const R_THIGH: float = 0.085              # limb radii (armoured knight), metres
const R_KNEE: float = 0.075
const R_SHIN: float = 0.07

func _skel(horse: Node3D) -> Skeleton3D:
	return horse.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D

func _anim(horse: Node3D) -> AnimationPlayer:
	# The horse's own player (a rider mounted below has one too).
	return horse.get_child(0).find_child("AnimationPlayer", false, false) as AnimationPlayer

func _pose_horse(horse: Node3D, anim: String, frac: float) -> void:
	var ap: AnimationPlayer = _anim(horse)
	ap.play("Armature|" + anim)
	ap.seek(ap.current_animation_length * frac, true)
	ap.pause()

func _mount(horse: Node3D, bone: String = MOUNT_BONE) -> Node3D:
	var sk: Skeleton3D = _skel(horse)
	var gx: Transform3D = sk.global_transform
	var torso_rest: Transform3D = gx * sk.get_bone_global_rest(sk.find_bone("Torso"))
	var bone_rest: Transform3D = gx * sk.get_bone_global_rest(sk.find_bone(bone))
	var fwd: Vector3 = (gx * sk.get_bone_global_rest(sk.find_bone("Torso_end"))).origin \
		- (gx * sk.get_bone_global_rest(sk.find_bone("Hips"))).origin
	fwd.y = 0.0
	fwd = fwd.normalized()
	var s_rest := Transform3D(Basis.looking_at(fwd, Vector3.UP), torso_rest.origin)
	var att := BoneAttachment3D.new()
	att.bone_name = bone
	sk.add_child(att)
	var mount := Node3D.new()
	mount.name = "Mount"
	att.add_child(mount)
	mount.transform = bone_rest.affine_inverse() * s_rest
	mount.set_meta("bone", bone)
	return mount

## The mount frame as the horse's current bone pose puts it (not the
## attachment node, which may update a frame later).
func _frame(horse: Node3D, mount: Node3D) -> Transform3D:
	var sk: Skeleton3D = _skel(horse)
	return sk.global_transform * sk.get_bone_global_pose(sk.find_bone(String(mount.get_meta("bone")))) * mount.transform

func _horse_tris(horse: Node3D, frame: Transform3D) -> PackedVector3Array:
	var inv: Transform3D = frame.affine_inverse()
	var out := PackedVector3Array()
	for m: Node in horse.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		if mi.skin == null or mi.get_node_or_null(mi.skeleton) != _skel(horse):
			continue
		var baked: ArrayMesh = mi.bake_mesh_from_current_skeleton_pose()
		var xf: Transform3D = inv * mi.global_transform
		for si: int in baked.get_surface_count():
			var arr: Array = baked.surface_get_arrays(si)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
			if idx.is_empty():
				for i: int in v.size():
					out.append(xf * v[i])
			else:
				for i: int in idx:
					out.append(xf * v[i])
	return out

## Rider vertices in the mount frame: legs (weighted mostly to leg bones),
## the rest of the body, and carried props.
func _rider_points(cv: CharacterVisual, mount: Node3D) -> Dictionary:
	var inv: Transform3D = mount.global_transform.affine_inverse()
	var legs := PackedVector3Array()
	var body := PackedVector3Array()
	var props := PackedVector3Array()
	var by_prop: Dictionary = {}
	var sk: Skeleton3D = cv.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	for m: Node in cv.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		if not mi.is_visible_in_tree():
			continue
		var xf: Transform3D = inv * mi.global_transform
		if mi.skin == null:
			for si: int in mi.mesh.get_surface_count():
				var pv: PackedVector3Array = mi.mesh.surface_get_arrays(si)[Mesh.ARRAY_VERTEX]
				var mine := PackedVector3Array()
				for p: Vector3 in pv:
					props.append(xf * p)
					mine.append(xf * p)
				by_prop[String(mi.get_parent().name) + "/" + String(mi.name)] = mine
			continue
		var baked: ArrayMesh = mi.bake_mesh_from_current_skeleton_pose()
		for si: int in baked.get_surface_count():
			var v: PackedVector3Array = baked.surface_get_arrays(si)[Mesh.ARRAY_VERTEX]
			var src: Array = mi.mesh.surface_get_arrays(si)
			var bones: PackedInt32Array = src[Mesh.ARRAY_BONES]
			var wts: PackedFloat32Array = src[Mesh.ARRAY_WEIGHTS]
			var stride: int = bones.size() / maxi(v.size(), 1)
			for i: int in v.size():
				var best: int = 0
				for k: int in stride:
					if wts[i * stride + k] > wts[i * stride + best]:
						best = k
				var bind: int = bones[i * stride + best]
				var bone: int = mi.skin.get_bind_bone(bind)
				if bone < 0:
					bone = sk.find_bone(mi.skin.get_bind_name(bind))
				var bn: String = sk.get_bone_name(bone) if bone >= 0 else ""
				if bn.contains("Leg") or bn.contains("Foot") or bn.contains("Toes"):
					legs.append(xf * v[i])
				else:
					body.append(xf * v[i])
	return {"legs": legs, "body": body, "props": props, "by_prop": by_prop}

## Puts the hips on the seat and hands the leg targets to the pose.
func _place_rider(cv: CharacterVisual, mount: Node3D, pose: _Pose, fit: Dictionary) -> void:
	var sk: Skeleton3D = cv.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	cv.transform = Transform3D.IDENTITY
	var r2s: Transform3D = mount.global_transform.affine_inverse() * sk.global_transform
	var hip0: Vector3 = r2s * Vector3(0.0, pose.hip_y(), 0.0)
	cv.position = (fit["hips"] as Vector3) - hip0
	r2s = mount.global_transform.affine_inverse() * sk.global_transform
	var s2r: Transform3D = r2s.affine_inverse()
	var tg: Array[Vector3] = []
	for p: Vector3 in fit["targets"] as Array[Vector3]:
		tg.append(s2r * p)
	pose.leg_targets = tg

## Leg geometry for this rider, in the mount frame.
func _rider_dims(cv: CharacterVisual, mount: Node3D, pose: _Pose) -> Dictionary:
	var sk: Skeleton3D = cv.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var r2s: Transform3D = mount.global_transform.affine_inverse() * sk.global_transform
	var k: float = r2s.basis.get_scale().x
	var hips_xf := Transform3D(pose.hips_rest_basis(), Vector3(0.0, pose.hip_y(), 0.0))
	var joints: Array[Vector3] = []
	for side: String in ["Left", "Right"]:
		joints.append(r2s * (hips_xf * sk.get_bone_rest(sk.find_bone(side + "UpperLeg")).origin) - r2s * Vector3(0.0, pose.hip_y(), 0.0))
	return {
		"thigh": sk.get_bone_rest(sk.find_bone("LeftLowerLeg")).origin.length() * k,
		"shin": sk.get_bone_rest(sk.find_bone("LeftFoot")).origin.length() * k,
		"hip_joints": joints,     # relative to the hips origin
	}

func _solve_fit(env: _Barrel, dims: Dictionary, margin: float, seat_raise: float) -> Dictionary:
	var withers_z: float = env.withers_z()
	var seat_z: float = withers_z + SEAT_BEHIND_WITHERS
	var top: float = env.top(seat_z)
	# Hip joints sit ~0.1 m above the seat surface (measured, see seat gap).
	var hips := Vector3(0.0, top + PAD + 0.1 + seat_raise, seat_z)
	var lt: float = float(dims["thigh"])
	var ls: float = float(dims["shin"])
	var targets: Array[Vector3] = []
	for i: int in 2:
		var hj: Vector3 = hips + (dims["hip_joints"] as Array[Vector3])[i]
		var s: float = signf(hj.x)
		var m: float = margin
		var knee := Vector3.ZERO
		var ankle := Vector3.ZERO
		for attempt: int in 40:
			# Knee forward of the hip, just off the barrel side.
			knee = _on_side(env, hj, lt, hj.z - 0.13, R_KNEE + m, s)
			# Heel under the hip, lower leg along the side, off the barrel.
			ankle = _on_side(env, knee, ls, hj.z + 0.03, R_SHIN + m, s)
			if env.clear(hj, knee, R_THIGH + margin, R_KNEE + margin, 0.3) and env.clear(knee, ankle, R_KNEE + margin, R_SHIN + margin):
				break
			m += 0.01
		print("leg ", i, " clearance margin ", m)
		targets.append(knee)
		targets.append(ankle)
	return {"hips": hips, "targets": targets, "seat_z": seat_z, "top": top, "withers_z": withers_z}

## A point at `len` from `from`, at depth z, whose x is `clear` outside the
## envelope at its own height (bisection on the height).
func _on_side(env: _Barrel, from: Vector3, len: float, z: float, clear: float, s: float) -> Vector3:
	var lo: float = from.y - len
	var hi: float = from.y
	var p := Vector3.ZERO
	for it: int in 40:
		var y: float = (lo + hi) * 0.5
		p = Vector3(s * maxf(env.half(y, z, s) + clear, absf(from.x)), y, z)
		if p.distance_to(from) > len:
			lo = y
		else:
			hi = y
	return p

func _saddle_mesh(env: _Barrel, fit: Dictionary) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var seat_z: float = float(fit["seat_z"])
	var rows: Array = []
	var nz: int = 13
	for iz: int in nz:
		var f: float = float(iz) / float(nz - 1)          # 0 front .. 1 back
		var z: float = seat_z - 0.26 + 0.5 * f
		var top: float = env.top(z)
		var raise: float = 0.075 * smoothstep(0.75, 1.0, f) + 0.05 * smoothstep(0.2, 0.0, f)
		var pts: Array[Vector3] = []
		for k: int in 13:                                   # left flap, bottom -> top
			var y: float = top - 0.3 + 0.3 * float(k) / 12.0
			pts.append(Vector3(env.half(y, z, -1.0) * -1.0 - 0.012 - PAD * smoothstep(top - 0.12, top, y), y, z))
		for k: int in range(1, 8):                          # seat across the back
			var u: float = float(k) / 8.0
			var x: float = lerpf(pts[pts.size() - 1].x, -pts[pts.size() - 1].x, u)
			var dome: float = 1.0 - pow(2.0 * u - 1.0, 2.0)
			pts.append(Vector3(x, top + PAD * 0.5 + PAD * 0.5 * dome + raise * dome, z))
		for k: int in range(12, -1, -1):                    # right flap, top -> bottom
			var y: float = top - 0.3 + 0.3 * float(k) / 12.0
			pts.append(Vector3(env.half(y, z, 1.0) + 0.012 + PAD * smoothstep(top - 0.12, top, y), y, z))
		rows.append(pts)
	for iz: int in nz - 1:
		var a: Array = rows[iz]
		var b: Array = rows[iz + 1]
		for k: int in a.size() - 1:
			var quad: Array[Vector3] = [a[k], a[k + 1], b[k + 1], b[k]]
			var uv: Array[Vector2] = [Vector2(k, iz), Vector2(k + 1, iz), Vector2(k + 1, iz + 1), Vector2(k, iz + 1)]
			for t: Array in [[0, 1, 2], [0, 2, 3]]:
				for j: int in t:
					st.set_uv(uv[j] * 0.12)
					st.add_vertex(quad[j])
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = load("res://assets/textures/props/brown_leather_albedo.jpg") as Texture2D
	mat.roughness_texture = load("res://assets/textures/props/brown_leather_rough.jpg") as Texture2D
	mat.albedo_color = Color(0.62, 0.45, 0.33)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = mat
	mi.name = "Saddle"
	return mi

func _horses(world: Node3D) -> void:
	var gaits: Array = [["Idle", 0.2, "idle"], ["WalkSlow", 0.3, "walk"], ["Walk", 0.35, "trot"], ["Run", 0.45, "gallop"]]
	var x: float = -6.0
	if _env("ROW", "1") != "1":
		gaits = []        # riders only (close-up)
	var soldier := CharacterVisual.new()
	soldier.model_id = &"mrpg_man_at_arms"
	world.add_child(soldier)
	soldier.position = Vector3(x, 0, 0) if gaits.size() > 0 else _vec(_env("SOLDIER", "0,0,-2.6"))
	soldier.rotation.y = PI
	if gaits.size() > 0:
		_label(world, "man_at_arms", Vector3(x, 0.05, 1.6))
	x += 1.9
	for g: Array in gaits:
		_horse(world, String(g[0]), float(g[1]), Vector3(x, 0, 0), 90.0)
		_label(world, "horse " + String(g[2]), Vector3(x, 0.05, 1.6))
		x += 3.3
	await process_frame
	# Probe horse (far off camera): measure the barrel over all gaits.
	var probe: Node3D = _horse(world, "Idle", 0.0, Vector3(300, 0, 0), 0.0)
	await process_frame
	var pmount: Node3D = _mount(probe, _env("MBONE", MOUNT_BONE))
	if _env("DEBUG", "") == "3":
		_pose_horse(probe, "Idle", 0.0)
		var fr0: Transform3D = _frame(probe, pmount)
		var psk: Skeleton3D = _skel(probe)
		for m: Node in probe.find_children("*", "MeshInstance3D", true, false):
			var mi := m as MeshInstance3D
			if mi.skin == null:
				continue
			var baked: ArrayMesh = mi.bake_mesh_from_current_skeleton_pose()
			var xf: Transform3D = fr0.affine_inverse() * mi.global_transform
			var agg: Dictionary = {}
			var n_sel: int = 0
			for si: int in baked.get_surface_count():
				var v: PackedVector3Array = baked.surface_get_arrays(si)[Mesh.ARRAY_VERTEX]
				var src: Array = mi.mesh.surface_get_arrays(si)
				var bones: PackedInt32Array = src[Mesh.ARRAY_BONES]
				var wts: PackedFloat32Array = src[Mesh.ARRAY_WEIGHTS]
				var st: int = bones.size() / v.size()
				for i: int in v.size():
					var p: Vector3 = xf * v[i]
					if absf(p.z) < 0.3 and p.y > -0.4:
						n_sel += 1
						for k: int in st:
							var bn: String = psk.get_bone_name(mi.skin.get_bind_bone(bones[i * st + k])) if mi.skin.get_bind_bone(bones[i * st + k]) >= 0 else mi.skin.get_bind_name(bones[i * st + k])
							agg[bn] = float(agg.get(bn, 0.0)) + wts[i * st + k]
			print("weights near seat (", n_sel, " verts): ", agg)
	if _env("DEBUG", "") == "2":
		for bn: String in ["Body", "Hips", "Torso", "Shoulders", "Back"]:
			var mt: Node3D = _mount(probe, bn)
			var line: String = bn + ": "
			for g: Array in GAITS:
				var tmin: float = INF
				var tmax: float = -INF
				for f: int in PROBE_FRAMES:
					_pose_horse(probe, String(g[0]), float(f) / PROBE_FRAMES)
					await process_frame
					await process_frame
					var bb := _Barrel.new()
					bb.add_tris(_horse_tris(probe, _frame(probe, mt)))
					tmin = minf(tmin, bb.top(0.0))
					tmax = maxf(tmax, bb.top(0.0))
				line += "%s %.3f..%.3f  " % [g[1], tmin, tmax]
			print("bone ", line)
	var env := _Barrel.new()
	var frames: Array = []
	for g: Array in GAITS:
		for f: int in PROBE_FRAMES:
			var frac: float = float(f) / float(PROBE_FRAMES)
			_pose_horse(probe, String(g[0]), frac)
			# Let the skeleton and skin settle before baking.
			await process_frame
			await process_frame
			var bar := _Barrel.new()
			bar.add_tris(_horse_tris(probe, _frame(probe, pmount)))
			env.merge(bar)
			frames.append([String(g[1]), frac, bar])
	print("withers_z ", env.withers_z(), " back profile: ", env.profile())
	if _env("DEBUG", "") == "1":
		for fr: Array in [frames[0], frames[18], frames[20]]:
			var bb: _Barrel = fr[2] as _Barrel
			var line: String = "%s %.2f half@z0: " % [fr[0], fr[1]]
			for yi: int in range(-8, 6):
				line += "%.1f:%.2f/%.2f " % [yi * 0.1, bb.half(yi * 0.1, 0.0, 1.0), bb.half(yi * 0.1, 0.0, -1.0)]
			print(line)
		var le: String = "env half@z0: "
		for yi: int in range(-8, 6):
			le += "%.1f:%.2f " % [yi * 0.1, env.half(yi * 0.1, 0.0, 1.0)]
		print(le)
	# Probe rider: fit, then verify against every probed frame.
	var pcv := CharacterVisual.new()
	pcv.model_id = &"mrpg_knight"
	world.add_child(pcv)
	await process_frame
	var ppose: _Pose = await _seat_rider_init(pcv, pmount)
	var dims: Dictionary = _rider_dims(pcv, pmount, ppose)
	var margin: float = 0.015
	var raise: float = 0.0
	var fit: Dictionary = {}
	var report: Array = []
	for attempt: int in 6:
		fit = _solve_fit(env, dims, margin, raise)
		_place_rider(pcv, pmount, ppose, fit)
		report = await _check(probe, pmount, pcv, frames)
		var gap: float = float(report[3])
		print("fit attempt ", attempt, " margin ", margin, " raise ", raise, " legs ", report[0], " body ", report[1], " props ", report[2], " seat gap ", gap)
		if absf(gap) > 0.01:
			raise -= gap
			continue
		if float(report[0]) <= 0.0005 and float(report[1]) <= 0.0005:
			break
		margin += 0.015
	print("PENETRATION legs_max=", report[0], " body_max=", report[1], " props_max=", report[2], " seat_gap=", report[3], " worst=", report[4])
	print("per gait: ", report[5])
	print("fit hips ", fit["hips"], " knee/ankle ", fit["targets"], " seat_z ", fit["seat_z"], " top ", fit["top"])
	# Ridden display horses.
	var ry: float = float(_env("RYAW", "60"))
	var riders: Array = [["Idle", 0.2, _vec(_env("RIDER1", "-1.8,0,-4.2"))], ["Run", 0.45, _vec(_env("RIDER2", "1.8,0,-4.2"))]]
	for r: Array in riders:
		var h: Node3D = _horse(world, String(r[0]), float(r[1]), r[2] as Vector3, ry)
		await process_frame
		var mount: Node3D = _mount(h)
		mount.add_child(_saddle_mesh(env, fit))
		var cv := CharacterVisual.new()
		cv.model_id = &"mrpg_knight"
		world.add_child(cv)
		await process_frame
		var pose: _Pose = await _seat_rider_init(cv, mount)
		_place_rider(cv, mount, pose, fit)
	var cam := Camera3D.new()
	world.add_child(cam)
	cam.fov = float(_env("FOV", "44"))
	cam.current = true
	cam.look_at_from_position(_vec(_env("CAM", "0.4,3.2,12.5")), _vec(_env("LOOK", "0.4,1.0,-1.5")))
	await process_frame

func _seat_rider_init(cv: CharacterVisual, mount: Node3D) -> _Pose:
	cv.get_parent().remove_child(cv)
	mount.add_child(cv)
	cv.transform = Transform3D.IDENTITY
	await process_frame
	var pose := _Pose.new()
	pose.mode = &"ride"
	_attach_pose(cv, pose)
	cv.play(&"idle")
	return pose

## Worst depth of rider vertices inside the horse over the probed frames:
## [legs, body, props, seat gap, worst description, per-gait legs max].
func _check(probe: Node3D, mount: Node3D, cv: CharacterVisual, frames: Array) -> Array:
	var sk: Skeleton3D = cv.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var worst: Array[float] = [0.0, 0.0, 0.0]
	var where: String = ""
	var per: Dictionary = {}
	var gap: float = 0.0
	for fr: Array in frames:
		_pose_horse(probe, _gait_anim(String(fr[0])), float(fr[1]))
		await process_frame
		await process_frame
		await sk.skeleton_updated
		var pts: Dictionary = _rider_points(cv, mount)
		var bar: _Barrel = fr[2] as _Barrel
		var keys: Array[String] = ["legs", "body", "props"]
		for ki: int in 3:
			var res: Array = bar.max_depth(pts[keys[ki]] as PackedVector3Array)
			if float(res[0]) > worst[ki]:
				worst[ki] = float(res[0])
				if ki == 0:
					where = "%s @%.2f at %s" % [fr[0], fr[1], res[1]]
			if ki == 0:
				per[fr[0]] = maxf(float(per.get(fr[0], 0.0)), float(res[0]))
		if float(worst[2]) > 0.0 and _env("DEBUG", "") == "4":
			for nm: String in (pts["by_prop"] as Dictionary).keys():
				print("  prop ", nm, " ", bar.max_depth((pts["by_prop"] as Dictionary)[nm] as PackedVector3Array))
		if String(fr[0]) == "idle" and float(fr[1]) == 0.0:
			gap = bar.seat_gap(pts["body"] as PackedVector3Array, pts["legs"] as PackedVector3Array, PAD)
	return [worst[0], worst[1], worst[2], gap, where, per]

func _gait_anim(label: String) -> String:
	for g: Array in GAITS:
		if String(g[1]) == label:
			return String(g[0])
	return "Idle"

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
	## ride: knee, ankle, knee, ankle (Left, Right) in skeleton space.
	var leg_targets: Array[Vector3] = []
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

	func hip_y() -> float:
		return _hip_rest_y

	func hips_rest_basis() -> Basis:
		return _hips_rest

	## Rotate `bone` (keeping its origin) so the vector to `child` points along dir.
	func _aim(sk: Skeleton3D, bone: int, child: int, dir: Vector3) -> void:
		var p: Transform3D = sk.get_bone_global_pose(bone)
		var cur: Vector3 = sk.get_bone_global_pose(child).origin - p.origin
		if cur.length() < 0.00001:
			return
		var q := Quaternion(cur.normalized(), dir.normalized())
		sk.set_bone_global_pose(bone, Transform3D(Basis(q) * p.basis, p.origin))

	## Foot flat-ish with the heel dropped and toes turned slightly out.
	func continue_foot(sk: Skeleton3D, c: PackedInt32Array, i: int) -> void:
		var f: Transform3D = sk.get_bone_global_pose(c[2])
		var fb: Basis = Basis(Vector3.UP, deg_to_rad(12.0 if i == 0 else -12.0)) * _foot_rest[i]
		fb = Basis(Vector3.RIGHT, deg_to_rad(-10.0)) * fb
		sk.set_bone_global_pose(c[2], Transform3D(fb, f.origin))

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
		var fitted: bool = mode == &"ride" and leg_targets.size() == 4
		for i: int in 2:
			var c: PackedInt32Array = _legs[i]
			if fitted:
				# Aim at the solved knee and ankle (lengths already match).
				_aim(sk, c[0], c[1], leg_targets[i * 2] - sk.get_bone_global_pose(c[0]).origin)
				_aim(sk, c[1], c[2], leg_targets[i * 2 + 1] - sk.get_bone_global_pose(c[1]).origin)
				continue_foot(sk, c, i)
				continue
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
			elif i == 0:   # bridle hand forward at the reins
				# (shield on the forearm, held out to the left of the neck)
				_aim(sk, a[0], a[1], Vector3(0.38, -0.85, 0.25))
				_aim(sk, a[1], a[2], Vector3(0.3, 0.05, 1.0))
			else:          # sword hand: elbow in, blade carried up clear of the horse
				_aim(sk, a[0], a[1], Vector3(-0.2, -0.9, 0.3))
				_aim(sk, a[1], a[2], Vector3(-0.05, 0.75, 0.65))


## Cross-sections of the horse in the mount frame. For each 2 cm slice along
## Z and 1 cm row in Y: the leftmost and rightmost surface X.
class _Barrel:
	const Z0: float = -1.9
	const Z1: float = 1.7
	const DZ: float = 0.02
	const Y0: float = -1.9
	const Y1: float = 0.9
	const DY: float = 0.01
	var nz: int = 0
	var ny: int = 0
	var lo: PackedFloat32Array
	var hi: PackedFloat32Array

	func _init() -> void:
		nz = int((Z1 - Z0) / DZ) + 1
		ny = int((Y1 - Y0) / DY) + 1
		lo = PackedFloat32Array()
		hi = PackedFloat32Array()
		lo.resize(nz * ny)
		hi.resize(nz * ny)
		lo.fill(INF)
		hi.fill(-INF)

	func _put(iz: int, iy: int, x: float) -> void:
		if iy < 0 or iy >= ny:
			return
		var c: int = iz * ny + iy
		if x < lo[c]:
			lo[c] = x
		if x > hi[c]:
			hi[c] = x

	func add_tris(v: PackedVector3Array) -> void:
		for t: int in range(0, v.size() - 2, 3):
			var a: Vector3 = v[t]
			var b: Vector3 = v[t + 1]
			var c: Vector3 = v[t + 2]
			var zmin: float = minf(a.z, minf(b.z, c.z))
			var zmax: float = maxf(a.z, maxf(b.z, c.z))
			var iz0: int = maxi(0, ceili((zmin - Z0) / DZ))
			var iz1: int = mini(nz - 1, floori((zmax - Z0) / DZ))
			for iz: int in range(iz0, iz1 + 1):
				var z: float = Z0 + iz * DZ
				var pts: Array[Vector3] = []
				for e: Array in [[a, b], [b, c], [c, a]]:
					var p: Vector3 = e[0]
					var q: Vector3 = e[1]
					if (p.z - z) * (q.z - z) <= 0.0 and absf(q.z - p.z) > 1e-7:
						pts.append(p.lerp(q, (z - p.z) / (q.z - p.z)))
				if pts.size() < 2:
					continue
				var p0: Vector3 = pts[0]
				var p1: Vector3 = pts[1]
				var y0: float = minf(p0.y, p1.y)
				var y1: float = maxf(p0.y, p1.y)
				var iy0: int = ceili((y0 - Y0) / DY)
				var iy1: int = floori((y1 - Y0) / DY)
				if iy1 < iy0:
					var iy: int = roundi((y0 - Y0) / DY)
					_put(iz, iy, p0.x)
					_put(iz, iy, p1.x)
					continue
				for iy: int in range(iy0, iy1 + 1):
					var y: float = Y0 + iy * DY
					var f: float = 0.0 if absf(p1.y - p0.y) < 1e-7 else (y - p0.y) / (p1.y - p0.y)
					_put(iz, iy, lerpf(p0.x, p1.x, f))

	func merge(o: _Barrel) -> void:
		for i: int in lo.size():
			lo[i] = minf(lo[i], o.lo[i])
			hi[i] = maxf(hi[i], o.hi[i])

	func _iz(z: float) -> int:
		return clampi(roundi((z - Z0) / DZ), 0, nz - 1)

	## Half-width on side s (+1 right, -1 left) at height y, depth z (0 if
	## the slice has no surface at that height).
	func half(y: float, z: float, s: float) -> float:
		var iy: int = roundi((y - Y0) / DY)
		if iy < 0 or iy >= ny:
			return 0.0
		var best: float = 0.0
		# Use the widest of the neighbouring slices (limbs have thickness in Z).
		for dz: int in range(-4, 5):
			var c: int = clampi(_iz(z) + dz, 0, nz - 1) * ny + iy
			if lo[c] > hi[c]:
				continue
			best = maxf(best, hi[c] if s > 0.0 else -lo[c])
		return maxf(best, 0.0)

	## True if a limb from p to q (radius r0 -> r1) stays outside. The first
	## fifth of a thigh is the seat itself (it rests on the saddle) and the
	## vertex test covers it.
	func clear(p: Vector3, q: Vector3, r0: float, r1: float, from_t: float = 0.0) -> bool:
		for k: int in 13:
			var t: float = lerpf(from_t, 1.0, float(k) / 12.0)
			var c: Vector3 = p.lerp(q, t)
			if absf(c.x) < half(c.y, c.z, signf(c.x)) + lerpf(r0, r1, t) - 0.002:
				return false
		return true

	func top(z: float) -> float:
		var iz: int = _iz(z)
		for iy: int in range(ny - 1, -1, -1):
			var c: int = iz * ny + iy
			if lo[c] <= hi[c] and lo[c] < 0.06 and hi[c] > -0.06:
				return Y0 + iy * DY
		return 0.0

	## The withers: the lowest point of the topline between the croup and
	## the base of the neck, searched forward of the spine bone (z < 0),
	## where the back line stops falling and the neck starts to rise steeply.
	func withers_z() -> float:
		var best_z: float = 0.0
		for iz: int in range(_iz(0.0), _iz(-1.2), -1):
			var z: float = Z0 + iz * DZ
			var slope: float = (top(z - 0.06) - top(z)) / 0.06
			if slope > 0.6:
				return z
			best_z = z
		return best_z

	func profile() -> String:
		var s: String = ""
		for zc: int in range(-12, 9):
			var z: float = zc * 0.1
			s += "%.1f:%.2f " % [z, top(z)]
		return s

	## [deepest inside distance, the point] for points against these slices.
	func max_depth(pts: PackedVector3Array) -> Array:
		var worst: float = 0.0
		var at := Vector3.ZERO
		for p: Vector3 in pts:
			var iz: int = roundi((p.z - Z0) / DZ)
			var iy: int = roundi((p.y - Y0) / DY)
			if iz < 0 or iz >= nz or iy < 0 or iy >= ny:
				continue
			var c: int = iz * ny + iy
			if lo[c] > hi[c]:
				continue
			var d: float = minf(p.x - lo[c], hi[c] - p.x)
			if d > worst:
				worst = d
				at = p
		return [worst, at]

	## How far the rider's seat (lowest body/thigh point within 12 cm of the
	## centre line over the seat) floats above the saddle (+) or sinks (-).
	func seat_gap(body: PackedVector3Array, legs: PackedVector3Array, pad: float) -> float:
		var low: float = INF
		var lowz: float = 0.0
		for arr: PackedVector3Array in [body, legs]:
			for p: Vector3 in arr:
				if absf(p.x) < 0.12 and p.y < low and p.y > -0.5:
					low = p.y
					lowz = p.z
		return low - (top(lowz) + pad)
