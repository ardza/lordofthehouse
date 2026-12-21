class_name BattleCamera
extends Node3D
## The King's free camera. Left stick pans, right stick orbits/pitches,
## R2/L2 zoom from 8 m (in the clash) to 140 m (ridge overview). Modes:
## free, focus a regiment, follow the General, cinematic auto-cam.

enum Mode { FREE, FOCUS, FOLLOW_GENERAL, AUTO }

const MIN_DIST: float = 8.0
const MAX_DIST: float = 140.0

var bf: BattleField
var cam: Camera3D
var mode: int = Mode.FREE
var focus: BattleRegiment = null
var pivot: Vector3 = Vector3.ZERO
var yaw: float = 0.0
var pitch: float = -0.5
var dist: float = 70.0
var _pivot_s: Vector3 = Vector3.ZERO
var _yaw_s: float = 0.0
var _pitch_s: float = -0.5
var _dist_s: float = 70.0
var _auto_phase: float = 0.0
var _auto_point: Vector3 = Vector3.ZERO
var _trauma: float = 0.0
var _shake_t: float = 0.0

## Micro-shake for nearby impacts (charges); scaled down with distance.
func add_shake(amount: float, at: Vector3) -> void:
	if cam == null:
		return
	var d: float = cam.global_position.distance_to(at)
	if d > 45.0:
		return
	_trauma = minf(1.0, _trauma + amount * clampf(1.2 - d / 45.0, 0.0, 1.0))

func setup(p_bf: BattleField) -> void:
	bf = p_bf
	cam = Camera3D.new()
	cam.fov = 52.0
	cam.near = 0.2
	cam.far = 900.0
	add_child(cam)
	cam.current = true

func snap(p: Vector3, p_yaw: float, p_pitch: float, p_dist: float) -> void:
	pivot = p
	yaw = p_yaw
	pitch = p_pitch
	dist = p_dist
	_pivot_s = p
	_yaw_s = p_yaw
	_pitch_s = p_pitch
	_dist_s = p_dist
	_apply()

func set_mode(m: int) -> void:
	mode = m
	if m != Mode.FOCUS:
		focus = null

func _process(delta: float) -> void:
	if bf == null:
		return
	var mv: Vector2 = InputSetup.move_vector()
	var cv: Vector2 = InputSetup.cam_vector()
	var zm: float = InputSetup.zoom_axis()
	if mv.length() > 0.05 and mode != Mode.FREE:
		if mode == Mode.FOCUS or mode == Mode.FOLLOW_GENERAL or mode == Mode.AUTO:
			mode = Mode.FREE
			focus = null
	var fwd := Vector3(-sin(yaw), 0, -cos(yaw))
	var right := Vector3(cos(yaw), 0, -sin(yaw))
	var pan_speed: float = 10.0 + dist * 0.9
	pivot += (right * mv.x - fwd * mv.y) * pan_speed * delta
	yaw -= cv.x * 1.8 * delta
	pitch = clampf(pitch - cv.y * 1.1 * delta, -1.35, -0.08)
	dist = clampf(dist * exp(-zm * 1.4 * delta), MIN_DIST, MAX_DIST)
	match mode:
		Mode.FOCUS:
			if focus != null and focus.present_count() > 0:
				pivot = pivot.lerp(focus.centroid(), clampf(delta * 3.0, 0.0, 1.0))
			else:
				mode = Mode.FREE
		Mode.FOLLOW_GENERAL:
			var g: BattleSoldier = bf.player_general()
			if g != null and not g.gone():
				pivot = pivot.lerp(g.position, clampf(delta * 3.0, 0.0, 1.0))
			else:
				mode = Mode.FREE
		Mode.AUTO:
			_auto_phase += delta
			if int(_auto_phase * 10.0) % 20 == 0:
				_auto_point = bf.hot_point()
			pivot = pivot.lerp(_auto_point, clampf(delta * 0.6, 0.0, 1.0))
			yaw += delta * 0.07
			var want_d: float = 26.0 + 14.0 * sin(_auto_phase * 0.11)
			dist = lerpf(dist, want_d, clampf(delta * 0.3, 0.0, 1.0))
			pitch = lerpf(pitch, -0.32 - 0.12 * sin(_auto_phase * 0.07), clampf(delta * 0.3, 0.0, 1.0))
	pivot.x = clampf(pivot.x, -BattleTerrain.HALF - 20.0, BattleTerrain.HALF + 20.0)
	pivot.z = clampf(pivot.z, -BattleTerrain.HALF - 20.0, BattleTerrain.HALF + 20.0)
	pivot.y = bf.terrain.height_at(pivot.x, pivot.z) + 1.2
	var k: float = clampf(delta * 6.0, 0.0, 1.0)
	_pivot_s = _pivot_s.lerp(pivot, k)
	_yaw_s = lerp_angle(_yaw_s, yaw, k)
	_pitch_s = lerpf(_pitch_s, pitch, k)
	_dist_s = lerpf(_dist_s, dist, k)
	_trauma = maxf(0.0, _trauma - delta * 1.6)
	_shake_t += delta
	_apply()

func _apply() -> void:
	var dir := Vector3(-sin(_yaw_s) * cos(_pitch_s), -sin(_pitch_s), -cos(_yaw_s) * cos(_pitch_s))
	# dir points from pivot back towards the camera
	var back := Vector3(sin(_yaw_s) * cos(_pitch_s), -sin(_pitch_s), cos(_yaw_s) * cos(_pitch_s))
	var p: Vector3 = _pivot_s + back * _dist_s
	var gh: float = bf.terrain.height_at(p.x, p.z) + 1.6
	if p.y < gh:
		p.y = gh
	var look: Vector3 = _pivot_s
	if _trauma > 0.0:
		var k2: float = _trauma * _trauma * 0.28
		var off := Vector3(sin(_shake_t * 47.0), sin(_shake_t * 59.0 + 1.3), sin(_shake_t * 53.0 + 2.1)) * k2
		p += off
		look += off * 0.5
	cam.global_position = p
	if dir.length() > 0.0 and (look - p).length() > 0.1:
		cam.look_at(look, Vector3.UP)
