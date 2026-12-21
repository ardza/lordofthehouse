extends SceneTree
## Dev tool (offline, run after re-importing the candidate animations):
##   godot --headless --path . -s res://tools/render_bake_kk_retarget.gd
##
## Completes the KayKit -> MRPG retarget. KayKit's rig has a Chest bone and no
## Shoulder bones, the MRPG rig has Shoulders and no Chest. Godot's BoneMap
## retarget writes each bone's LOCAL rotation, so on the MRPG rig the arm
## rotations end up relative to the shoulder instead of the chest (arms
## raised and crossed), and the chest twist is lost. For every clip this:
##   * folds the Chest rotation into Spine (spine' = spine * chest),
##   * re-parents the upper-arm keys through the MRPG shoulder rest
##     (upper' = shoulder_rest^-1 * upper),
##   * swings the upper arms ADDUCT degrees in toward the torso: KayKit's
##     chibi bodies are so wide that its arms are posed far out from the
##     body, which reads as an ape-like stance on human proportions,
##   * levels the feet: KayKit's Foot bone rest runs along the shin-to-toe
##     line, so its planted feet are keyed 46 degrees toe-down relative to
##     rest; on the MRPG rig (sole-aligned foot rest) that put every soldier
##     on tiptoe. Measured as a constant local rotation about the foot's +X
##     (tools/render_probe_legs.gd), so foot' = foot * Rx(FOOT_PITCH),
##   * drops non-root position/scale tracks (bone lengths differ).
## Output: res://assets/candidates/anims/kk_mrpg.res (used by CharacterVisual).

const SRC: String = "res://assets/candidates/anims/kk_anims.glb"
const TARGET_RIG: String = "res://assets/candidates/mrpg/mrpg_knight.glb"
const OUT: String = "res://assets/candidates/anims/kk_mrpg.res"
const PRE: String = "%GeneralSkeleton:"
const ADDUCT: float = 24.0
const FOOT_PITCH: float = 46.1

func _initialize() -> void:
	var rig: Node = (load(TARGET_RIG) as PackedScene).instantiate()
	var sk: Skeleton3D = rig.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var shoulder: Dictionary = {}
	for side: String in ["Left", "Right"]:
		var b: int = sk.find_bone(side + "Shoulder")
		shoulder[side] = sk.get_bone_rest(b).basis.get_rotation_quaternion().inverse()
		print(side, "Shoulder rest^-1 = ", shoulder[side])
	rig.free()
	var src_scene: Node = (load(SRC) as PackedScene).instantiate()
	var ap: AnimationPlayer = src_scene.find_child("AnimationPlayer", true, false) as AnimationPlayer
	var src: AnimationLibrary = ap.get_animation_library("")
	var out := AnimationLibrary.new()
	for anim_name: StringName in src.get_animation_list():
		var a: Animation = src.get_animation(anim_name).duplicate(true) as Animation
		var spine: int = a.find_track(NodePath(PRE + "Spine"), Animation.TYPE_ROTATION_3D)
		var chest: int = a.find_track(NodePath(PRE + "Chest"), Animation.TYPE_ROTATION_3D)
		if spine >= 0 and chest >= 0:
			var times: PackedFloat32Array = PackedFloat32Array()
			for k: int in a.track_get_key_count(chest):
				times.append(a.track_get_key_time(chest, k))
			for k: int in a.track_get_key_count(spine):
				var t: float = a.track_get_key_time(spine, k)
				if not times.has(t):
					times.append(t)
			times.sort()
			var merged: Array[Quaternion] = []
			for t: float in times:
				merged.append(a.rotation_track_interpolate(spine, t) * a.rotation_track_interpolate(chest, t))
			while a.track_get_key_count(spine) > 0:
				a.track_remove_key(spine, 0)
			for i: int in times.size():
				a.rotation_track_insert_key(spine, times[i], merged[i])
		for side: String in ["Left", "Right"]:
			var tr: int = a.find_track(NodePath(PRE + side + "UpperArm"), Animation.TYPE_ROTATION_3D)
			if tr < 0:
				continue
			# Torso space: +Z forward, left arm on +X; swing down toward the body.
			var add := Quaternion(Vector3.BACK, deg_to_rad(-ADDUCT if side == "Left" else ADDUCT))
			for k: int in a.track_get_key_count(tr):
				var q: Quaternion = a.track_get_key_value(tr, k)
				a.track_set_key_value(tr, k, (shoulder[side] as Quaternion) * add * q)
		var level := Quaternion(Vector3.RIGHT, deg_to_rad(FOOT_PITCH))
		for side: String in ["Left", "Right"]:
			var ft: int = a.find_track(NodePath(PRE + side + "Foot"), Animation.TYPE_ROTATION_3D)
			if ft < 0:
				continue
			for k: int in a.track_get_key_count(ft):
				var q: Quaternion = a.track_get_key_value(ft, k)
				a.track_set_key_value(ft, k, q * level)
		for t: int in range(a.get_track_count() - 1, -1, -1):
			var p: String = String(a.track_get_path(t))
			var typ: Animation.TrackType = a.track_get_type(t)
			var drop: bool = p == PRE + "Chest"
			if typ == Animation.TYPE_SCALE_3D:
				drop = true
			if typ == Animation.TYPE_POSITION_3D and p != PRE + "Hips":
				drop = true
			if drop:
				a.remove_track(t)
		out.add_animation(anim_name, a)
	src_scene.free()
	var err: Error = ResourceSaver.save(out, OUT, ResourceSaver.FLAG_COMPRESS)
	print("baked ", out.get_animation_list().size(), " clips -> ", OUT, " err=", err)
	quit()
