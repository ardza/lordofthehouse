class_name CityCamera
extends Node3D
## DualSense strategy camera. Left stick pans (speed scales with zoom), right
## stick X orbits / Y pitches (30°–75°), R2/L2 zoom (12–90 m). Everything is
## exponentially damped. The rig's focus point is the screen-centre ground
## point, which doubles as the build cursor.

const MIN_DIST: float = 12.0
const MAX_DIST: float = 90.0
const MIN_PITCH: float = deg_to_rad(30.0)
const MAX_PITCH: float = deg_to_rad(75.0)

var terrain: CityTerrain
var camera: Camera3D
## Max distance of the focus point from the origin.
var bounds_radius: float = 80.0
var input_enabled: bool = true

var focus: Vector3 = Vector3.ZERO
var yaw: float = deg_to_rad(18.0)
var pitch: float = deg_to_rad(48.0)
var distance: float = 46.0

var _t_focus: Vector3 = Vector3.ZERO
var _t_yaw: float = yaw
var _t_pitch: float = pitch
var _t_dist: float = distance

func _ready() -> void:
	camera = Camera3D.new()
	camera.name = "Camera"
	camera.fov = 50.0
	camera.near = 0.3
	camera.far = 900.0
	add_child(camera)
	camera.make_current()
	_apply()

## Snap instantly (no damping) — used on scene start.
func frame(target: Vector3, dist: float, yaw_rad: float, pitch_rad: float) -> void:
	_t_focus = target
	_t_dist = clampf(dist, MIN_DIST, MAX_DIST)
	_t_yaw = yaw_rad
	_t_pitch = clampf(pitch_rad, MIN_PITCH, MAX_PITCH)
	focus = _t_focus
	distance = _t_dist
	yaw = _t_yaw
	pitch = _t_pitch
	_apply()

func set_target_focus(p: Vector3) -> void:
	_t_focus = p

func target_focus() -> Vector3:
	return _t_focus

func _process(delta: float) -> void:
	Trace.tick("camera proc")
	if input_enabled:
		_read_input(delta)
	var k: float = 1.0 - exp(-delta * 9.0)
	var kr: float = 1.0 - exp(-delta * 10.0)
	focus = focus.lerp(_t_focus, k)
	yaw = lerp_angle(yaw, _t_yaw, kr)
	pitch = lerpf(pitch, _t_pitch, kr)
	distance = lerpf(distance, _t_dist, 1.0 - exp(-delta * 7.0))
	_apply()

func _read_input(delta: float) -> void:
	var mv: Vector2 = InputSetup.move_vector()
	var cv: Vector2 = InputSetup.cam_vector()
	var z: float = InputSetup.zoom_axis()
	if mv.length_squared() > 0.0:
		var speed: float = lerpf(9.0, 55.0, inverse_lerp(MIN_DIST, MAX_DIST, _t_dist))
		var fwd: Vector3 = Vector3(-sin(_t_yaw), 0.0, -cos(_t_yaw))
		var right: Vector3 = Vector3(cos(_t_yaw), 0.0, -sin(_t_yaw))
		_t_focus += (right * mv.x - fwd * mv.y) * speed * delta
	_t_yaw -= cv.x * 2.1 * delta
	_t_pitch = clampf(_t_pitch + cv.y * 1.3 * delta, MIN_PITCH, MAX_PITCH)
	if absf(z) > 0.0:
		_t_dist = clampf(_t_dist * exp(-z * 1.6 * delta), MIN_DIST, MAX_DIST)
	var flat: Vector2 = Vector2(_t_focus.x, _t_focus.z)
	if flat.length() > bounds_radius:
		flat = flat.normalized() * bounds_radius
	_t_focus.x = flat.x
	_t_focus.z = flat.y
	if terrain != null:
		_t_focus.y = maxf(terrain.height_at(_t_focus.x, _t_focus.z), CityTerrain.WATER_LEVEL)

func _apply() -> void:
	if camera == null:
		return
	var offset: Vector3 = Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * distance
	var pos: Vector3 = focus + offset
	if terrain != null:
		var ground: float = terrain.height_at(pos.x, pos.z)
		pos.y = maxf(pos.y, ground + 3.0)
	camera.global_position = pos
	camera.look_at(focus, Vector3.UP)

## Screen-centre ground point (the build / selection cursor).
func cursor() -> Vector3:
	return focus

## Flat forward direction the camera looks along.
func flat_forward() -> Vector3:
	return Vector3(-sin(yaw), 0.0, -cos(yaw))
