class_name RealmBanner
extends Node3D
## Pole + wind-swayed cloth banner in a house's colours. set_colors(...,
## animate = true) lowers the old banner down the pole, swaps colours and
## raises the new one (ownership change / absorption).

const POLE_HEIGHT: float = 2.6
const CLOTH_W: float = 1.25
const CLOTH_H: float = 0.8

var _cloth: MeshInstance3D
var _mat: ShaderMaterial
var _primary: Color = Color.GRAY
var _secondary: Color = Color.WHITE
var _tween: Tween
var _target: Color = Color.GRAY

func _init() -> void:
	var pole: MeshInstance3D = MeshInstance3D.new()
	var cm: CylinderMesh = CylinderMesh.new()
	cm.top_radius = 0.035
	cm.bottom_radius = 0.05
	cm.height = POLE_HEIGHT
	cm.radial_segments = 8
	pole.mesh = cm
	var pm: StandardMaterial3D = StandardMaterial3D.new()
	pm.albedo_color = Color(0.22, 0.16, 0.10)
	pm.roughness = 0.8
	pole.material_override = pm
	pole.position.y = POLE_HEIGHT * 0.5
	add_child(pole)
	var finial: MeshInstance3D = MeshInstance3D.new()
	var sm: SphereMesh = SphereMesh.new()
	sm.radius = 0.08
	sm.height = 0.16
	finial.mesh = sm
	var fm: StandardMaterial3D = StandardMaterial3D.new()
	fm.albedo_color = Color(0.75, 0.58, 0.25)
	fm.metallic = 0.8
	fm.roughness = 0.35
	finial.material_override = fm
	finial.position.y = POLE_HEIGHT + 0.05
	add_child(finial)

	_cloth = MeshInstance3D.new()
	var qm: PlaneMesh = PlaneMesh.new()
	qm.size = Vector2(CLOTH_W, CLOTH_H)
	qm.subdivide_width = 12
	qm.subdivide_depth = 4
	qm.orientation = PlaneMesh.FACE_Z
	qm.center_offset = Vector3(CLOTH_W * 0.5, 0, 0)
	_cloth.mesh = qm
	_mat = ShaderMaterial.new()
	_mat.shader = preload("res://scenes/realm/shaders/realm_banner.gdshader")
	_cloth.material_override = _mat
	_cloth.position = Vector3(0.03, POLE_HEIGHT - CLOTH_H * 0.5 - 0.05, 0)
	add_child(_cloth)

func _ready() -> void:
	_mat.set_shader_parameter(&"phase", position.x * 0.7 + position.z * 0.3)

## The colour this banner shows (or is animating towards).
func primary() -> Color:
	return _target

func set_colors(p: Color, s: Color, animate: bool = false) -> void:
	if p.is_equal_approx(_target) and s.is_equal_approx(_secondary):
		return
	_target = p
	if not animate or not is_inside_tree():
		_apply(p, s)
		return
	if _tween != null and _tween.is_valid():
		_tween.kill()
	var top_y: float = POLE_HEIGHT - CLOTH_H * 0.5 - 0.05
	var low_y: float = CLOTH_H * 0.5 + 0.1
	_tween = create_tween()
	_tween.tween_property(_cloth, "position:y", low_y, 0.9).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	_tween.tween_callback(_apply.bind(p, s))
	_tween.tween_method(_set_glow, 0.8, 0.0, 1.2)
	_tween.parallel().tween_property(_cloth, "position:y", top_y, 1.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func _apply(p: Color, s: Color) -> void:
	_primary = p
	_secondary = s
	_mat.set_shader_parameter(&"primary", p)
	_mat.set_shader_parameter(&"secondary", s)

func _set_glow(v: float) -> void:
	_mat.set_shader_parameter(&"glow", v)

func is_animating() -> bool:
	return _tween != null and _tween.is_valid() and _tween.is_running()
