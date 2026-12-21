class_name RealmFx
extends Node3D
## Small living touches: chimney smoke over seats, circling birds, and a
## marching army token that walks a road when the rival raises troops.

var _birds: Array[Node3D] = []
var _bird_phase: Array[float] = []
var _bird_center: Array[Vector3] = []
var _t: float = 0.0
var _armies: Array[Dictionary] = []

func add_smoke(pos: Vector3) -> void:
	var p: CPUParticles3D = CPUParticles3D.new()
	p.position = pos
	p.amount = 14
	p.lifetime = 5.0
	p.preprocess = 5.0
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.12
	p.direction = Vector3(0.25, 1, 0)
	p.spread = 12.0
	p.gravity = Vector3(0.12, 0.10, 0.0)
	p.initial_velocity_min = 0.25
	p.initial_velocity_max = 0.4
	p.scale_amount_min = 0.5
	p.scale_amount_max = 0.9
	var curve: Curve = Curve.new()
	curve.add_point(Vector2(0, 0.4))
	curve.add_point(Vector2(1, 1.6))
	p.scale_amount_curve = curve
	var ramp: Gradient = Gradient.new()
	ramp.set_color(0, Color(0.55, 0.52, 0.48, 0.0))
	ramp.set_color(1, Color(0.4, 0.38, 0.36, 0.0))
	ramp.add_point(0.15, Color(0.55, 0.52, 0.48, 0.42))
	p.color_ramp = ramp
	var qm: QuadMesh = QuadMesh.new()
	qm.size = Vector2(0.6, 0.6)
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.albedo_texture = _soft_dot()
	qm.material = m
	p.mesh = qm
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)

var _dot_tex: Texture2D
func _soft_dot() -> Texture2D:
	if _dot_tex != null:
		return _dot_tex
	var g: Gradient = Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	var gt: GradientTexture2D = GradientTexture2D.new()
	gt.gradient = g
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(1.0, 0.5)
	gt.width = 64
	gt.height = 64
	_dot_tex = gt
	return _dot_tex

func add_birds(center: Vector3, count: int, seed_value: int) -> void:
	var mesh: ArrayMesh = _bird_mesh()
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = Color(0.10, 0.09, 0.08)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 1.0
	for i: int in count:
		var b: MeshInstance3D = MeshInstance3D.new()
		b.mesh = mesh
		b.material_override = m
		b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		add_child(b)
		_birds.append(b)
		_bird_phase.append(float(seed_value * 13 + i * 71 % 360) * 0.0174533 + float(i) * 0.9)
		_bird_center.append(center + Vector3(sin(float(i) * 2.1) * 1.5, float(i % 3) * 0.6, cos(float(i) * 1.7) * 1.5))

func _bird_mesh() -> ArrayMesh:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pts: Array[Vector3] = [
		Vector3(0, 0, -0.08), Vector3(-0.38, 0.06, 0.04), Vector3(0, 0, 0.06),
		Vector3(0, 0, -0.08), Vector3(0, 0, 0.06), Vector3(0.38, 0.06, 0.04),
	]
	for p: Vector3 in pts:
		st.set_normal(Vector3.UP)
		st.add_vertex(p)
	return st.commit()

func march(points: PackedVector3Array, color: Color, secondary: Color, height_fn: Callable) -> void:
	if points.size() < 2:
		return
	var token: Node3D = Node3D.new()
	token.name = "ArmyToken"
	add_child(token)
	var banner: RealmBanner = RealmBanner.new()
	banner.scale = Vector3.ONE * 0.55
	token.add_child(banner)
	banner.set_colors(color, secondary)
	var sm: StandardMaterial3D = StandardMaterial3D.new()
	sm.albedo_color = color.darkened(0.35)
	sm.roughness = 0.7
	for i: int in 5:
		var s: MeshInstance3D = MeshInstance3D.new()
		var cm: CylinderMesh = CylinderMesh.new()
		cm.top_radius = 0.05
		cm.bottom_radius = 0.11
		cm.height = 0.42
		cm.radial_segments = 6
		s.mesh = cm
		s.material_override = sm
		s.position = Vector3(-0.3 + float(i % 3) * 0.3, 0.21, 0.25 + float(i / 3) * 0.3)
		token.add_child(s)
	var length: float = 0.0
	for i: int in range(1, points.size()):
		length += points[i].distance_to(points[i - 1])
	_armies.append({"node": token, "points": points, "length": length, "d": 0.0, "height": height_fn})

func army_count() -> int:
	return _armies.size()

func _process(delta: float) -> void:
	_t += delta
	for i: int in _birds.size():
		var ph: float = _bird_phase[i] + _t * 0.35
		var c: Vector3 = _bird_center[i]
		var r: float = 3.0 + float(i % 2) * 1.2
		var b: Node3D = _birds[i]
		b.position = c + Vector3(cos(ph) * r, sin(_t * 0.7 + float(i)) * 0.3, sin(ph) * r)
		b.rotation.y = -ph
		b.scale = Vector3(1.0, 1.0 + sin(_t * 9.0 + float(i) * 2.0) * 0.9, 1.0)
	var done: Array[int] = []
	for i: int in _armies.size():
		var a: Dictionary = _armies[i]
		var d: float = float(a["d"]) + delta * 1.4
		a["d"] = d
		var node: Node3D = a["node"]
		var pts: PackedVector3Array = a["points"]
		var total: float = a["length"]
		if d >= total:
			node.queue_free()
			done.append(i)
			continue
		var acc: float = 0.0
		for j: int in range(1, pts.size()):
			var seg: float = pts[j].distance_to(pts[j - 1])
			if acc + seg >= d:
				var p: Vector3 = pts[j - 1].lerp(pts[j], (d - acc) / maxf(seg, 0.001))
				var hf: Callable = a["height"]
				p.y = float(hf.call(Vector2(p.x, p.z)))
				node.position = p
				var dir: Vector3 = pts[j] - pts[j - 1]
				node.rotation.y = atan2(dir.x, dir.z)
				break
			acc += seg
	done.reverse()
	for i: int in done:
		_armies.remove_at(i)
