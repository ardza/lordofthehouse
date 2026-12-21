class_name CityBuildings
extends RefCounted
## Builds building visuals from defs: toned KayKit model (+ variants, decor),
## chimney smoke, translucent ghosts, and the "rise + dust puff" construction
## effect. All particle/ghost materials are shared statics.

const SMOKE_IDS: Array[String] = ["house", "smithy", "tavern", "keep", "barracks"]

static var _smoke_pm: ParticleProcessMaterial
static var _smoke_mesh: QuadMesh
static var _dust_pm: ParticleProcessMaterial
static var _dust_mesh: QuadMesh
static var _ghost_ok: ShaderMaterial
static var _ghost_bad: ShaderMaterial

static func resolve_path(path: String, color: String) -> String:
	return path.replace("{color}", color)

static func model_path_for(def: Dictionary, color: String, uid: int) -> String:
	var variants: Array = def.get("model_variants", []) as Array
	var p: String = String(def.get("model", ""))
	if not variants.is_empty():
		p = String(variants[absi(uid * 7919) % variants.size()])
	return resolve_path(p, color)

static func footprint_of(def: Dictionary) -> Vector2:
	var fp: Variant = def.get("footprint", [4.0, 4.0])
	if fp is Vector2:
		return fp as Vector2
	if fp is Array and (fp as Array).size() >= 2:
		var a: Array = fp as Array
		return Vector2(float(a[0]), float(a[1]))
	return Vector2(4.0, 4.0)

## Full building node (model + decor + smoke). `uid` picks a stable variant.
static func make(def: Dictionary, color: String, uid: int) -> Node3D:
	var root: Node3D = Node3D.new()
	root.name = "Building_%d" % uid
	var model_root: Node3D = Node3D.new()
	model_root.name = "Model"
	root.add_child(model_root)
	var sc: float = float(def.get("model_scale", 3.0))
	var model: Node3D = _substitute(model_path_for(def, color, uid), footprint_of(def), sc, uid)
	if model != null:
		sc = 1.0
	else:
		model = CityLook.instance(model_path_for(def, color, uid))
	if model == null:
		model = _placeholder(footprint_of(def))
		sc = 1.0
	model.scale = Vector3.ONE * sc
	var mpath: String = model_path_for(def, color, uid)
	if not model.has_meta(&"composed"):
		model.position.y = -CityLook.plinth_height(mpath) * sc - 0.02
	model_root.add_child(model)
	var fp: Vector2 = footprint_of(def)
	var decor: Array = def.get("decor", []) as Array
	var corners: Array[Vector3] = [Vector3(0.5, 0, 0.5), Vector3(-0.5, 0, 0.5), Vector3(0.5, 0, -0.5), Vector3(-0.5, 0, -0.5)]
	var slot: int = 0
	for i: int in decor.size():
		var dpath: String = resolve_path(String(decor[i]), color)
		if is_field_decor(dpath):
			# KayKit grain/dirt plots are hexagon tiles: replace them with a
			# rectangular crop field and move the main model to a back corner.
			var ma: AABB = CityLook.local_aabb(model)
			var mhalf: Vector2 = Vector2(ma.size.x, ma.size.z) * sc * 0.5
			model.position.x = maxf(fp.x * 0.5 - mhalf.x - 0.3, 0.0)
			model.position.z = minf(-fp.y * 0.5 + mhalf.y + 0.3, 0.0)
			var field: MultiMeshInstance3D = make_field(fp, Rect2(Vector2(model.position.x - mhalf.x - 0.4, model.position.z - mhalf.y - 0.4), mhalf * 2.0 + Vector2(0.8, 0.8)), uid)
			model_root.add_child(field)
			root.set_meta(&"field", true)
			continue
		var d: Node3D = CityLook.instance(dpath)
		if d == null:
			continue
		d.scale = Vector3.ONE * sc
		d.position.y = -CityLook.plinth_height(dpath) * sc
		var c: Vector3 = corners[slot % corners.size()]
		slot += 1
		d.position.x = c.x * maxf(fp.x - 1.0, 0.5)
		d.position.z = c.z * maxf(fp.y - 1.0, 0.5)
		d.rotation.y = float(uid % 5) * 0.7 + float(i)
		for gi: Node in d.find_children("*", "GeometryInstance3D", true, false):
			var g: GeometryInstance3D = gi as GeometryInstance3D
			g.visibility_range_end = 90.0
		model_root.add_child(d)
	var aabb: AABB = CityLook.local_aabb(model)
	var top: float = (aabb.position.y + aabb.size.y) * model.scale.y + model.position.y
	root.set_meta(&"height", top)
	if SMOKE_IDS.has(String(def.get("id", ""))):
		var smoke: GPUParticles3D = make_smoke()
		var cx: float = (aabb.position.x + aabb.size.x * 0.72) * model.scale.x
		var cz: float = (aabb.position.z + aabb.size.z * 0.35) * model.scale.z
		smoke.position = Vector3(cx, top * 0.92, cz) + model.position
		root.add_child(smoke)
	return root

static func _placeholder(fp: Vector2) -> Node3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var bm: BoxMesh = BoxMesh.new()
	bm.size = Vector3(fp.x * 0.9, 2.5, fp.y * 0.9)
	mi.mesh = bm
	mi.position.y = 1.25
	var holder: Node3D = Node3D.new()
	holder.add_child(mi)
	return holder

## Models whose silhouette is a hexagon tile (KayKit mine = hex rock mound)
## are rebuilt from loose rocks and props. Returns null when no substitute.
static func _substitute(path: String, fp: Vector2, sc: float, uid: int) -> Node3D:
	var f: String = path.get_file()
	if not f.begins_with("building_mine"):
		return null
	const NAT: String = "res://assets/kaykit/medieval/decoration/nature/"
	const PROPS: String = "res://assets/kaykit/medieval/decoration/props/"
	var root: Node3D = Node3D.new()
	root.set_meta(&"composed", true)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = uid * 13 + 5
	var rocks: Array[String] = ["rock_single_B", "rock_single_C", "rock_single_D", "rock_single_E"]
	var spots: Array[Vector3] = [Vector3(-0.22, 0, -0.28), Vector3(0.2, 0, -0.3), Vector3(-0.32, 0, 0.0), Vector3(0.0, 0, -0.08), Vector3(0.3, 0, -0.05), Vector3(-0.05, 0, -0.34), Vector3(0.36, 0, -0.32)]
	for i: int in spots.size():
		var r: Node3D = CityLook.instance(NAT + rocks[i % rocks.size()] + ".gltf", Color(0.6, 0.58, 0.54))
		if r == null:
			continue
		var k: float = sc * rng.randf_range(2.4, 3.6) * (1.2 if i < 2 else 0.85)
		r.scale = Vector3(k, k * rng.randf_range(0.9, 1.7), k * rng.randf_range(0.8, 1.2))
		r.rotation.y = rng.randf() * TAU
		r.position = Vector3(spots[i].x * fp.x, -0.1, spots[i].z * fp.y)
		root.add_child(r)
	var props: Array[Array] = [["resource_stone", Vector3(0.18, 0, 0.28)], ["resource_stone", Vector3(-0.12, 0, 0.32)], ["wheelbarrow", Vector3(0.35, 0, 0.3)], ["pallet", Vector3(-0.35, 0, 0.32)], ["crate_A_big", Vector3(0.38, 0, 0.12)]]
	for pr: Array in props:
		var n: Node3D = CityLook.instance(PROPS + String(pr[0]) + ".gltf")
		if n == null:
			continue
		var pos: Vector3 = pr[1]
		n.scale = Vector3.ONE * sc
		n.rotation.y = rng.randf() * TAU
		n.position = Vector3(pos.x * fp.x, 0.0, pos.z * fp.y)
		root.add_child(n)
	return root

static func is_field_decor(path: String) -> bool:
	var f: String = path.get_file()
	return f.begins_with("building_grain") or f.begins_with("building_dirt") or f.contains("hex")

# ------------------------------------------------------------------ crop fields
static var _wheat_mesh: ArrayMesh
static var _wheat_mat: ShaderMaterial

## Rows of wheat filling the footprint (minus the `skip` rect, local xz).
static func make_field(fp: Vector2, skip: Rect2, seed_value: int) -> MultiMeshInstance3D:
	if _wheat_mesh == null:
		var st: SurfaceTool = SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var rng0: RandomNumberGenerator = RandomNumberGenerator.new()
		rng0.seed = 11
		for b: int in 7:
			var a: float = rng0.randf() * TAU
			var off: Vector3 = Vector3(rng0.randf_range(-0.12, 0.12), 0.0, rng0.randf_range(-0.12, 0.12))
			var h: float = rng0.randf_range(0.75, 1.0)
			var side: Vector3 = Vector3(cos(a), 0.0, sin(a)) * 0.05
			var tip: Vector3 = off + Vector3(rng0.randf_range(-0.06, 0.06), h, rng0.randf_range(-0.06, 0.06))
			for vv: Array in [[off - side, Vector2(0, 1)], [off + side, Vector2(1, 1)], [tip, Vector2(0.5, 0)]]:
				st.set_normal(Vector3.UP)
				st.set_uv(vv[1] as Vector2)
				st.add_vertex(vv[0] as Vector3)
		_wheat_mesh = st.commit()
		_wheat_mat = ShaderMaterial.new()
		_wheat_mat.shader = load("res://scenes/city/grass.gdshader") as Shader
		_wheat_mat.set_shader_parameter(&"root_col", Color(0.30, 0.27, 0.12))
		_wheat_mat.set_shader_parameter(&"tip_lush", Color(0.62, 0.52, 0.26))
		_wheat_mat.set_shader_parameter(&"tip_dry", Color(0.70, 0.60, 0.33))
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value * 31 + 7
	var xforms: Array[Transform3D] = []
	var half: Vector2 = fp * 0.5 - Vector2(0.4, 0.4)
	var z: float = -half.y
	while z <= half.y:
		var x: float = -half.x
		while x <= half.x:
			var p: Vector2 = Vector2(x + rng.randf_range(-0.08, 0.08), z + rng.randf_range(-0.06, 0.06))
			x += 0.32
			if skip.has_point(p):
				continue
			var sc: float = rng.randf_range(0.8, 1.15)
			xforms.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(sc, sc, sc)), Vector3(p.x, -0.05, p.y)))
		z += 0.62
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _wheat_mesh
	mm.instance_count = xforms.size()
	for i: int in xforms.size():
		mm.set_instance_transform(i, xforms[i])
	var mmi: MultiMeshInstance3D = MultiMeshInstance3D.new()
	mmi.name = "Field"
	mmi.multimesh = mm
	mmi.material_override = _wheat_mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_end = 160.0
	return mmi

# ------------------------------------------------------------------ ghosts
static func ghost_material(ok: bool) -> ShaderMaterial:
	if _ghost_ok == null:
		var sh: Shader = load("res://scenes/city/ghost.gdshader") as Shader
		_ghost_ok = ShaderMaterial.new()
		_ghost_ok.shader = sh
		_ghost_ok.set_shader_parameter(&"tint", Color(0.45, 0.95, 0.55))
		_ghost_bad = ShaderMaterial.new()
		_ghost_bad.shader = sh
		_ghost_bad.set_shader_parameter(&"tint", Color(1.0, 0.28, 0.2))
	return _ghost_ok if ok else _ghost_bad

static func make_ghost(def: Dictionary, color: String) -> Node3D:
	var root: Node3D = Node3D.new()
	root.name = "Ghost"
	var sc: float = float(def.get("model_scale", 3.0))
	var model: Node3D = _substitute(model_path_for(def, color, 0), footprint_of(def), sc, 0)
	if model == null:
		var ps: PackedScene = CityLook.scene(model_path_for(def, color, 0))
		model = ps.instantiate() as Node3D if ps != null else _placeholder(footprint_of(def))
		model.scale = Vector3.ONE * (sc if ps != null else 1.0)
		if ps != null:
			model.position.y = -CityLook.plinth_height(model_path_for(def, color, 0)) * sc
	root.add_child(model)
	set_ghost_state(root, true)
	return root

static func set_ghost_state(ghost: Node3D, ok: bool) -> void:
	var m: ShaderMaterial = ghost_material(ok)
	for c: Node in ghost.find_children("*", "GeometryInstance3D", true, false):
		var g: GeometryInstance3D = c as GeometryInstance3D
		g.material_override = m
		g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

# ------------------------------------------------------------------ particles
static func _soft_dot() -> GradientTexture2D:
	var g: Gradient = Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	g.add_point(0.45, Color(1, 1, 1, 0.55))
	var t: GradientTexture2D = GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = 64
	t.height = 64
	return t

static func _billboard_mat(tex: Texture2D) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_texture = tex
	m.vertex_color_use_as_albedo = true
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	m.roughness = 1.0
	m.disable_receive_shadows = true
	return m

static func make_smoke() -> GPUParticles3D:
	if _smoke_pm == null:
		_smoke_pm = ParticleProcessMaterial.new()
		_smoke_pm.direction = Vector3(0, 1, 0)
		_smoke_pm.spread = 8.0
		_smoke_pm.initial_velocity_min = 0.5
		_smoke_pm.initial_velocity_max = 0.9
		_smoke_pm.gravity = Vector3(0.22, 0.12, 0.08)
		_smoke_pm.damping_min = 0.05
		_smoke_pm.damping_max = 0.1
		_smoke_pm.scale_min = 0.6
		_smoke_pm.scale_max = 0.9
		var sc: Curve = Curve.new()
		sc.add_point(Vector2(0, 0.35))
		sc.add_point(Vector2(1, 2.4))
		var sct: CurveTexture = CurveTexture.new()
		sct.curve = sc
		_smoke_pm.scale_curve = sct
		var ramp: Gradient = Gradient.new()
		ramp.set_color(0, Color(0.55, 0.53, 0.5, 0.0))
		ramp.set_color(1, Color(0.7, 0.68, 0.66, 0.0))
		ramp.add_point(0.15, Color(0.5, 0.48, 0.46, 0.38))
		ramp.add_point(0.6, Color(0.62, 0.6, 0.58, 0.2))
		var rt: GradientTexture1D = GradientTexture1D.new()
		rt.gradient = ramp
		_smoke_pm.color_ramp = rt
		_smoke_pm.angle_min = -180.0
		_smoke_pm.angle_max = 180.0
		_smoke_mesh = QuadMesh.new()
		_smoke_mesh.size = Vector2(1.0, 1.0)
		_smoke_mesh.material = _billboard_mat(_soft_dot())
	var p: GPUParticles3D = GPUParticles3D.new()
	p.name = "Smoke"
	p.amount = 12
	p.lifetime = 5.5
	p.preprocess = 5.0
	p.process_material = _smoke_pm
	p.draw_pass_1 = _smoke_mesh
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-4, -1, -4), Vector3(8, 12, 8))
	p.visibility_range_end = 120.0
	return p

static func make_dust(fp: Vector2) -> GPUParticles3D:
	if _dust_pm == null:
		_dust_pm = ParticleProcessMaterial.new()
		_dust_pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		_dust_pm.direction = Vector3(0, 0.6, 0)
		_dust_pm.spread = 80.0
		_dust_pm.initial_velocity_min = 1.5
		_dust_pm.initial_velocity_max = 3.5
		_dust_pm.gravity = Vector3(0, -0.6, 0)
		_dust_pm.damping_min = 1.5
		_dust_pm.damping_max = 2.5
		_dust_pm.scale_min = 0.9
		_dust_pm.scale_max = 1.8
		var sc: Curve = Curve.new()
		sc.add_point(Vector2(0, 0.5))
		sc.add_point(Vector2(1, 2.2))
		var sct: CurveTexture = CurveTexture.new()
		sct.curve = sc
		_dust_pm.scale_curve = sct
		var ramp: Gradient = Gradient.new()
		ramp.set_color(0, Color(0.55, 0.45, 0.33, 0.7))
		ramp.set_color(1, Color(0.6, 0.52, 0.42, 0.0))
		var rt: GradientTexture1D = GradientTexture1D.new()
		rt.gradient = ramp
		_dust_pm.color_ramp = rt
		_dust_mesh = QuadMesh.new()
		_dust_mesh.size = Vector2(1.2, 1.2)
		_dust_mesh.material = _billboard_mat(_soft_dot())
	var p: GPUParticles3D = GPUParticles3D.new()
	p.name = "Dust"
	p.amount = 36
	p.lifetime = 1.8
	p.one_shot = true
	p.explosiveness = 0.85
	p.process_material = _dust_pm
	p.draw_pass_1 = _dust_mesh
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-10, -1, -10), Vector3(20, 8, 20))
	# Emission box size is per-material; scale the node instead for big footprints.
	_dust_pm.emission_box_extents = Vector3(2.0, 0.2, 2.0)
	p.scale = Vector3(maxf(fp.x / 4.0, 0.6), 1.0, maxf(fp.y / 4.0, 0.6))
	return p

## Construction: the model rises out of the ground with a dust puff.
static func play_construct(root: Node3D, fp: Vector2) -> void:
	var model: Node3D = root.get_node_or_null(^"Model") as Node3D
	if model == null:
		return
	var h: float = float(root.get_meta(&"height", 3.0))
	model.position.y = -h * 0.85
	model.scale = Vector3(1.04, 0.2, 1.04)
	var tw: Tween = root.create_tween()
	tw.set_parallel(true)
	tw.tween_property(model, ^"position:y", 0.0, 0.75).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(model, ^"scale", Vector3.ONE, 0.7).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	var dust: GPUParticles3D = make_dust(fp)
	dust.position.y = 0.3
	root.add_child(dust)
	dust.emitting = true
	dust.finished.connect(dust.queue_free)
