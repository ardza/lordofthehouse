extends SceneTree
## Dev tool: prints the authored arm layer's hand placement on the spear
## shaft (metres, relative to the shoulder midpoint; +Z forward, +X the
## character's left) for logical clips at clip fractions, sampled after the
## skeleton modifiers run.
##   M=mrpg_levy L=ready_idle,thrust@0.08,thrust,thrust@0.75,block \
##     godot --headless --path . -s res://tools/render_probe_arms.gd
var _cv: CharacterVisual
var _sk: Skeleton3D
var _tag: String = ""
var _want: bool = false

func _initialize() -> void:
	_run.call_deferred()

func _gp(n: String) -> Transform3D:
	return _sk.get_bone_global_pose(_sk.find_bone(n))

func _on_up() -> void:
	if not _want:
		return
	_want = false
	var rig: CharacterVisual._HandRig = _cv._rig
	var u: float = rig.metre
	var out: String = _tag
	var d: Vector3 = rig.spear_dir
	if d != Vector3.ZERO:
		var gap: Vector3 = rig.dbg_lead - rig.dbg_rear
		var off_line: float = (gap - d * gap.dot(d)).length()
		out += " rear=(%+.2f %+.2f %+.2f) lead=(%+.2f %+.2f %+.2f) gap=%.2fm offShaft=%.3fm pitch=%+.0f yaw=%+.0f" % [
			rig.dbg_rear.x, rig.dbg_rear.y, rig.dbg_rear.z, rig.dbg_lead.x, rig.dbg_lead.y, rig.dbg_lead.z,
			gap.length(), off_line, rad_to_deg(asin(clampf(d.y, -1, 1))), rad_to_deg(atan2(d.x, d.z))]
		var tip_y: float = (_gp("Hips").origin.y / u) * 0.0 + (rig.dbg_rear + d * (1.79 - 0.3)).y
		out += " tipY(relShoulder)=%+.2f" % tip_y
	for side: String in ["Left", "Right"]:
		var a: Vector3 = _gp(side + "UpperArm").origin
		var b: Vector3 = _gp(side + "LowerArm").origin
		var c: Vector3 = _gp(side + "Hand").origin
		var sp: Basis = _gp("Spine").basis.orthonormalized()
		var outv: Vector3 = sp.x * (1.0 if side == "Left" else -1.0)
		var abd: float = rad_to_deg(asin(clampf((b - a).normalized().dot(outv), -1, 1)))
		out += "  %s elbow=%.0f abduct=%.0f" % [side[0], rad_to_deg(PI - (b - a).angle_to(c - b) ), abd]
	print(out)

## Raw clip length (get_anim_length divides by speed_scale, 0 when frozen).
func _clip_len(id: StringName) -> float:
	var real: String = _cv._real(id)
	return _cv._player.get_animation(real).length if real != "" else 0.0

func _run() -> void:
	_cv = CharacterVisual.new()
	var m: String = OS.get_environment("M")
	_cv.model_id = StringName(m if m != "" else "mrpg_levy")
	root.add_child(_cv)
	await process_frame
	_sk = _cv._skeleton
	_sk.skeleton_updated.connect(_on_up)
	var ids: String = OS.get_environment("L")
	for entry: String in (ids if ids != "" else "ready_idle,thrust@0.08,thrust@0.25,thrust,thrust@0.75,attack_alt,attack_alt2,block,idle").split(","):
		var parts: PackedStringArray = entry.split("@")
		var id := StringName(parts[0])
		var t: float = -1.0
		if parts.size() > 1:
			t = float(parts[1]) * _clip_len(id)
		elif not CharacterVisual.LEVELLED.has(id):
			t = 0.45 * _clip_len(id)
		_cv.freeze_pose(id, t)
		_tag = "%-16s" % entry
		_want = true
		for i: int in 3:
			await process_frame
	quit()
