class_name BattleFX
extends Node3D
## Cheap CPU particles drawn with ONE MultiMesh of camera-facing quads:
## shield sparks, hit spray, dust puffs where men fall or a charge lands.
## Fully deterministic-free (visual only) and works on every renderer.

const MAX: int = 700

enum Kind { SPARK, SPRAY, DUST }

var _pos: PackedVector3Array = PackedVector3Array()
var _vel: PackedVector3Array = PackedVector3Array()
var _life: PackedFloat32Array = PackedFloat32Array()
var _max: PackedFloat32Array = PackedFloat32Array()
var _size: PackedFloat32Array = PackedFloat32Array()
var _kind: PackedInt32Array = PackedInt32Array()
var _col: PackedColorArray = PackedColorArray()
var _count: int = 0
var _mm: MultiMesh
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	_rng.seed = 4242
	_pos.resize(MAX)
	_vel.resize(MAX)
	_life.resize(MAX)
	_max.resize(MAX)
	_size.resize(MAX)
	_kind.resize(MAX)
	_col.resize(MAX)
	var q := QuadMesh.new()
	q.size = Vector2(1, 1)
	var sh := Shader.new()
	sh.code = FX_SHADER
	var m := ShaderMaterial.new()
	m.shader = sh
	q.material = m
	_mm = MultiMesh.new()
	_mm.transform_format = MultiMesh.TRANSFORM_3D
	_mm.use_colors = true
	_mm.use_custom_data = true
	_mm.mesh = q
	_mm.instance_count = MAX
	_mm.visible_instance_count = 0
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = _mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.custom_aabb = AABB(Vector3(-250, -50, -250), Vector3(500, 200, 500))
	add_child(mmi)

func _spawn(kind: int, p: Vector3, v: Vector3, life: float, size: float, c: Color) -> void:
	if _count >= MAX:
		return
	var k: int = _count
	_pos[k] = p
	_vel[k] = v
	_life[k] = life
	_max[k] = life
	_size[k] = size
	_kind[k] = kind
	_col[k] = c
	_count += 1

## Steel on shield: a burst of hot sparks.
func sparks(p: Vector3, dir: Vector3) -> void:
	for i: int in 9:
		var v := Vector3(_rng.randf_range(-1, 1), _rng.randf_range(0.3, 1.6), _rng.randf_range(-1, 1)) * 2.6 + dir * 1.5
		_spawn(Kind.SPARK, p, v, _rng.randf_range(0.18, 0.38), _rng.randf_range(0.035, 0.06), Color(3.2, 1.9, 0.7, 1.0))

## A blow that lands: a small dark spray.
func spray(p: Vector3, dir: Vector3) -> void:
	for i: int in 5:
		var v := dir * _rng.randf_range(1.0, 2.2) + Vector3(_rng.randf_range(-0.6, 0.6), _rng.randf_range(0.2, 1.4), _rng.randf_range(-0.6, 0.6))
		_spawn(Kind.SPRAY, p, v, _rng.randf_range(0.3, 0.5), _rng.randf_range(0.05, 0.09), Color(0.32, 0.05, 0.04, 0.9))

## Dust where a man falls or a charge lands.
func dust(p: Vector3, amount: float = 1.0) -> void:
	var n: int = int(6.0 * amount)
	for i: int in n:
		var v := Vector3(_rng.randf_range(-1, 1), _rng.randf_range(0.1, 0.5), _rng.randf_range(-1, 1)) * 0.9
		_spawn(Kind.DUST, p + Vector3(_rng.randf_range(-0.4, 0.4), 0.15, _rng.randf_range(-0.4, 0.4)), v,
			_rng.randf_range(0.9, 1.6), _rng.randf_range(0.45, 0.9) * (0.7 + 0.3 * amount), Color(0.42, 0.37, 0.30, 0.42))

func _process(delta: float) -> void:
	var k: int = 0
	while k < _count:
		_life[k] -= delta
		if _life[k] <= 0.0:
			_count -= 1
			_pos[k] = _pos[_count]
			_vel[k] = _vel[_count]
			_life[k] = _life[_count]
			_max[k] = _max[_count]
			_size[k] = _size[_count]
			_kind[k] = _kind[_count]
			_col[k] = _col[_count]
			continue
		var v: Vector3 = _vel[k]
		match _kind[k]:
			Kind.DUST:
				v *= maxf(0.0, 1.0 - delta * 1.8)
				v.y += delta * 0.25
			_:
				v.y -= 9.8 * delta
		_vel[k] = v
		_pos[k] += v * delta
		var f: float = 1.0 - _life[k] / _max[k]
		var sz: float = _size[k] * (1.0 + f * 1.6 if _kind[k] == Kind.DUST else 1.0)
		_mm.set_instance_transform(k, Transform3D(Basis().scaled(Vector3(sz, sz, sz)), _pos[k]))
		_mm.set_instance_color(k, _col[k])
		_mm.set_instance_custom_data(k, Color(f, float(_kind[k]), 0.0, 0.0))
		k += 1
	_mm.visible_instance_count = _count

const FX_SHADER: String = """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
varying vec4 col;
varying vec4 cust;
void vertex() {
	col = COLOR;
	cust = INSTANCE_CUSTOM;
	// Billboard: keep the instance scale, face the camera.
	float s = length(MODEL_MATRIX[0].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0] * s, INV_VIEW_MATRIX[1] * s, INV_VIEW_MATRIX[2] * s, MODEL_MATRIX[3]);
}
void fragment() {
	float r = length(UV - vec2(0.5)) * 2.0;
	float life = cust.x;
	float kind = cust.y;
	float a;
	if (kind > 1.5) {
		a = (1.0 - smoothstep(0.2, 1.0, r)) * (1.0 - life) * smoothstep(0.0, 0.15, life);
	} else {
		a = 1.0 - smoothstep(0.55, 1.0, r);
		a *= 1.0 - life * 0.6;
	}
	if (a < 0.01) { discard; }
	ALBEDO = col.rgb;
	ALPHA = a * col.a;
}
"""
