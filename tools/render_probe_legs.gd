extends SceneTree
## Dev tool: prints knee flexion, foot pitch and ankle/toe heights for KayKit
## source clips (A=Idle,...) and the retargeted MRPG rig (L=idle,thrust,...;
## M=model id), sampled after the skeleton modifiers run.
##   A=Idle L=idle,thrust godot --headless --path . -s res://tools/render_probe_legs.gd
const BONES: Array[String] = ["Hips", "LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "LeftToes", "RightUpperLeg", "RightLowerLeg", "RightFoot", "RightToes"]
func _gp(sk: Skeleton3D, n: String) -> Vector3:
	return sk.global_transform * sk.get_bone_global_pose(sk.find_bone(n)).origin
func _report(tag: String, sk: Skeleton3D) -> void:
	var out: String = tag
	for side: String in ["Left", "Right"]:
		var h: Vector3 = _gp(sk, side + "UpperLeg")
		var k: Vector3 = _gp(sk, side + "LowerLeg")
		var f: Vector3 = _gp(sk, side + "Foot")
		var t: Vector3 = _gp(sk, side + "Toes")
		var knee: float = rad_to_deg((k - h).angle_to(f - k))
		var ft: Vector3 = t - f
		var pitch: float = rad_to_deg(atan2(ft.y, Vector2(ft.x, ft.z).length()))
		out += "  %s knee=%.0f footpitch=%.0f ankleY=%.3f" % [side[0], knee, pitch, f.y]
	var la: Vector3 = _gp(sk, "LeftFoot")
	var ra: Vector3 = _gp(sk, "RightFoot")
	var hips: Vector3 = _gp(sk, "Hips")
	var head: Vector3 = _gp(sk, "Head")
	var torso: Vector3 = head - hips
	var tilt: float = rad_to_deg(torso.angle_to(Vector3.UP))
	var lk: Vector3 = _gp(sk, "LeftLowerLeg")
	var lt: Vector3 = _gp(sk, "LeftToes")
	# Forward is world -Z for an unrotated CharacterVisual.
	out += "  stagger=%.2fm width=%.2fm torso=%.0fdeg hipY=%.2f kneeOverToe=%+.2fm" % [
		ra.z - la.z, absf(la.x - ra.x), tilt, hips.y, lt.z - lk.z]
	print(out)
var _tag: String = ""
var _sk: Skeleton3D
var _want: bool = false
func _on_up() -> void:
	if _want:
		_want = false
		_report(_tag, _sk)
func _initialize() -> void:
	_run.call_deferred()
func _run() -> void:
	var anims: PackedStringArray = OS.get_environment("A").split(",")
	# Source KayKit rig
	var src: Node3D = (load("res://assets/candidates/anims/kk_anims.glb") as PackedScene).instantiate() as Node3D
	root.add_child(src)
	var ssk: Skeleton3D = src.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	ssk.reset_bone_poses()
	_report("KK REST                      ", ssk)
	var ap: AnimationPlayer = src.find_child("AnimationPlayer", true, false) as AnimationPlayer
	for a: String in anims:
		ap.play(a); ap.seek(float(OS.get_environment("T")) if OS.get_environment("T") != "" else 0.3, true); ap.pause()
		await process_frame
		_report("KK   %-28s" % a, ssk)
	var cv := CharacterVisual.new()
	cv.model_id = StringName(OS.get_environment("M") if OS.get_environment("M") != "" else "mrpg_man_at_arms")
	root.add_child(cv)
	await process_frame
	var sk: Skeleton3D = cv._skeleton
	sk.reset_bone_poses()
	_report("MRPG REST                    ", sk)
	for a: String in OS.get_environment("L").split(","):
		cv.freeze_pose(StringName(a), -1.0)
		_tag = "MRPG %-28s" % a
		_sk = sk
		if not sk.skeleton_updated.is_connected(_on_up):
			sk.skeleton_updated.connect(_on_up)
		_want = true
		await process_frame
		await process_frame
		await process_frame
		if OS.get_environment("DBG") != "":
			print("   act=%.2f kind=%s metre=%.2f pos=%.2f/%.2f imp=%.2f" % [cv._rig.action, cv._rig.stance_kind, cv._rig.metre,
				cv._player.current_animation_position, cv._player.current_animation_length, cv.get_attack_impact_time(StringName(a))])
		for side: String in ["Left", "Right"]:
			var fb: int = sk.find_bone(side + "Foot")
			var bg: Basis = sk.get_bone_global_pose(fb).basis.orthonormalized()
			var f: Vector3 = sk.get_bone_global_pose(fb).origin
			var t: Vector3 = sk.get_bone_global_pose(sk.find_bone(side + "Toes")).origin
			var d: Vector3 = (t - f).normalized()
			var flat: Vector3 = Vector3(d.x, 0, d.z).normalized()
			var r := Basis(Quaternion(d, flat))
			var c: Quaternion = (bg.inverse() * r * bg).get_rotation_quaternion()
			print("   ", side, " C=", c, " axis=", c.get_axis(), " ang=", rad_to_deg(c.get_angle()))
	quit()
