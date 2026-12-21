class_name BattleArrows
extends Node3D
## Pooled arrows: ballistic arcs simulated at the battle's fixed step,
## drawn with one MultiMesh. Arrows that clip a crest stick in the ground
## (defilade made visible); landed arrows stay stuck for a while.

const MAX: int = 900
const STUCK_TIME: float = 22.0

class Arrow:
	var a: Vector3
	var b: Vector3
	var apex: float
	var t: float = 0.0
	var prev_t: float = 0.0
	var dur: float = 1.0
	var land_t: float = 1.0
	var delay: float = 0.0
	var stuck: float = -1.0
	var shooter: BattleSoldier
	var side: int = 0
	var dmg: float = 10.0
	var vis: float = 1.0
	var drawn: bool = false

var bf: BattleField
var arrows: Array[Arrow] = []
var _mm: MultiMesh
var _mmi: MultiMeshInstance3D

func setup(p_bf: BattleField, visual: bool) -> void:
	bf = p_bf
	if not visual:
		return
	var box := BoxMesh.new()
	box.size = Vector3(0.035, 0.035, 0.9)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.22, 0.17, 0.12)
	mat.roughness = 0.9
	box.material = mat
	_mm = MultiMesh.new()
	_mm.transform_format = MultiMesh.TRANSFORM_3D
	_mm.mesh = box
	_mm.instance_count = MAX
	_mm.visible_instance_count = 0
	_mmi = MultiMeshInstance3D.new()
	_mmi.multimesh = _mm
	_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mmi.custom_aabb = AABB(Vector3(-250, -50, -250), Vector3(500, 200, 500))
	add_child(_mmi)

func launch(shooter: BattleSoldier, aim: Vector3, dmg: float, vis: float, delay: float) -> void:
	if arrows.size() >= MAX:
		# Recycle the oldest stuck arrow.
		for k: int in arrows.size():
			if arrows[k].stuck >= 0.0:
				arrows.remove_at(k)
				break
		if arrows.size() >= MAX:
			return
	var ar := Arrow.new()
	ar.shooter = shooter
	ar.side = shooter.side
	ar.a = shooter.pos + Vector3(0, 1.55, 0)
	ar.b = aim
	var dist: float = BattleGeneralAI._flat(aim - ar.a).length()
	ar.apex = 2.0 + dist * 0.22
	ar.dur = 0.5 + dist / 30.0
	ar.dmg = dmg
	ar.vis = vis
	ar.delay = delay
	ar.land_t = bf.terrain.arc_ground_hit(ar.a, ar.b, ar.apex)
	arrows.append(ar)

func step(dt: float) -> void:
	var k: int = arrows.size() - 1
	while k >= 0:
		var ar: Arrow = arrows[k]
		if ar.delay > 0.0:
			ar.delay -= dt
			var live: bool = ar.shooter != null and ar.shooter.alive() and ar.shooter.state == BattleSoldier.State.FORMED
			if not ar.drawn and ar.delay < 0.22 and live:
				ar.drawn = true
				ar.shooter.one_shot(ar.shooter.pick_first(BattleSoldier.RELEASE), 0.6)
			if ar.delay <= 0.0:
				if live:
					ar.a = ar.shooter.pos + Vector3(0, 1.5, 0) + ar.shooter.forward() * 0.4
					ar.land_t = bf.terrain.arc_ground_hit(ar.a, ar.b, ar.apex)
				else:
					arrows.remove_at(k)
		elif ar.stuck >= 0.0:
			ar.stuck -= dt
			if ar.stuck < 0.0:
				arrows.remove_at(k)
		else:
			ar.prev_t = ar.t
			ar.t = minf(ar.land_t, ar.t + dt / ar.dur)
			if ar.t >= ar.land_t:
				ar.prev_t = ar.t
				ar.stuck = STUCK_TIME
				var res: int = bf.arrow_landed(BattleTerrain.arc_point(ar.a, ar.b, ar.apex, ar.land_t), ar.side, ar.dmg, ar.vis, ar.land_t < 0.999, ar.a)
				if res == 1:
					arrows.remove_at(k)
				elif res == 2:
					# Stuck in a shield: hang there briefly, then drop.
					ar.stuck = 3.0
					ar.b = bf.last_block_pos
					ar.a = ar.b - (ar.b - ar.a).normalized() * 3.0
					ar.apex = 0.0
					ar.land_t = 1.0
		k -= 1

func _process(_delta: float) -> void:
	if _mm == null or bf == null:
		return
	var alpha: float = bf.interp_alpha()
	var n: int = 0
	for ar: Arrow in arrows:
		if ar.delay > 0.0:
			continue
		var t: float = lerpf(ar.prev_t, ar.t, alpha) if ar.stuck < 0.0 else ar.land_t
		var p: Vector3 = BattleTerrain.arc_point(ar.a, ar.b, ar.apex, t)
		var p2: Vector3 = BattleTerrain.arc_point(ar.a, ar.b, ar.apex, minf(1.2, t + 0.02))
		var dir: Vector3 = p2 - p
		if dir.length_squared() < 0.000001:
			dir = Vector3(0, -1, 0.01)
		var basis := Basis.looking_at(dir.normalized(), Vector3.UP if absf(dir.normalized().y) < 0.98 else Vector3.RIGHT)
		if ar.stuck >= 0.0:
			p += dir.normalized() * -0.3
		_mm.set_instance_transform(n, Transform3D(basis, p))
		n += 1
		if n >= MAX:
			break
	_mm.visible_instance_count = n
