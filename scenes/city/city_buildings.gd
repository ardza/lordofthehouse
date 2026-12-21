class_name CityBuildings
extends RefCounted
## Building visuals from defs. Every def names a prefab scene under
## scenes/shared/buildings/ (`model`, optional `model_variants`, `model_scale`,
## `model_look`). Prefabs are drawn at real-world scale (a cottage is 6 x 8 m,
## the keep 16 x 16 m).
##
## In the town every placed building is flattened into "pieces" (mesh + local
## transform) and drawn through CityBatch MultiMeshes: the whole town costs one
## draw per unique piece mesh, not one per wall panel. A full node tree is only
## instanced for ghosts, the rise-from-the-ground animation and thumbnails.
##
## Looks: "hovel" swaps the tiled roof for a thatch-coloured one and the
## plaster for a rougher, dirtier render (scaled-down cottage).

const SMOKE_IDS: Array[String] = ["hovel", "house", "townhouse", "smithy", "tavern", "keep", "barracks"]
const DEFAULT_FP: Vector2 = Vector2(6.0, 6.0)

static var _scenes: Dictionary = {}       # path -> PackedScene
static var _pieces: Dictionary = {}       # "path|look" -> Array[Dictionary]
static var _mesh_copies: Dictionary = {}  # "mesh id|mat ids" -> Mesh
static var _look_mats: Dictionary = {}    # "look|material id" -> Material
static var _smoke_pm: ParticleProcessMaterial
static var _smoke_mesh: QuadMesh
static var _dust_pm: ParticleProcessMaterial
static var _dust_mesh: QuadMesh
static var _ghost_ok: ShaderMaterial
static var _ghost_bad: ShaderMaterial

# ------------------------------------------------------------------ defs
static func footprint_of(def: Dictionary) -> Vector2:
	var fp: Variant = def.get("footprint", [DEFAULT_FP.x, DEFAULT_FP.y])
	if fp is Vector2:
		return fp as Vector2
	if fp is Array and (fp as Array).size() >= 2:
		var a: Array = fp as Array
		return Vector2(float(a[0]), float(a[1]))
	return DEFAULT_FP

static func prefab_path(def: Dictionary, uid: int) -> String:
	var variants: Array = def.get("model_variants", []) as Array
	if not variants.is_empty():
		return String(variants[absi(uid * 7919 + 3) % variants.size()])
	return String(def.get("model", ""))

static func model_scale(def: Dictionary) -> float:
	return float(def.get("model_scale", 1.0))

static func look_of(def: Dictionary) -> String:
	return String(def.get("model_look", ""))

static func scene(path: String) -> PackedScene:
	if _scenes.has(path):
		return _scenes[path] as PackedScene
	var ps: PackedScene = null
	if path != "" and ResourceLoader.exists(path):
		ps = load(path) as PackedScene
	if ps == null:
		push_warning("CityBuildings: missing prefab " + path)
	_scenes[path] = ps
	return ps

## Prefab footprint metadata (metres, unscaled).
static func prefab_footprint(path: String) -> Vector2:
	var ps: PackedScene = scene(path)
	if ps == null:
		return DEFAULT_FP
	var st: SceneState = ps.get_state()
	for i: int in st.get_node_property_count(0):
		if st.get_node_property_name(0, i) == &"metadata/footprint":
			return st.get_node_property_value(0, i) as Vector2
	return DEFAULT_FP

static func prefab_height(path: String) -> float:
	var ps: PackedScene = scene(path)
	if ps == null:
		return 3.0
	var st: SceneState = ps.get_state()
	for i: int in st.get_node_property_count(0):
		if st.get_node_property_name(0, i) == &"metadata/height":
			return float(st.get_node_property_value(0, i))
	return 6.0

## Local transform of the prefab inside the building's plot: scaled, and
## pushed forward so a smaller variant (6 x 6 house on a 6 x 9 plot) keeps
## its door on the street with a yard behind.
static func model_xform(def: Dictionary, path: String) -> Transform3D:
	var sc: float = model_scale(def)
	var fp: Vector2 = footprint_of(def)
	var pf: Vector2 = prefab_footprint(path) * sc
	var dz: float = maxf((fp.y - pf.y) * 0.5, 0.0)
	return Transform3D(Basis().scaled(Vector3.ONE * sc), Vector3(0.0, 0.0, dz))

static func height_of(def: Dictionary, uid: int) -> float:
	return prefab_height(prefab_path(def, uid)) * model_scale(def)

# ------------------------------------------------------------------ pieces
## Flattened [{mesh, xform}] of a prefab with its look applied, cached.
static func pieces(path: String, look: String = "") -> Array[Dictionary]:
	var key: String = path + "|" + look
	if _pieces.has(key):
		var cached: Array[Dictionary] = []
		cached.assign(_pieces[key] as Array)
		return cached
	var out: Array[Dictionary] = []
	var ps: PackedScene = scene(path)
	if ps != null:
		var n: Node = ps.instantiate()
		_collect(n, Transform3D.IDENTITY, look, out, true)
		n.free()
	_pieces[key] = out
	return out

## Pieces for a building def at uid (variant), in plot space.
static func def_pieces(def: Dictionary, uid: int) -> Array[Dictionary]:
	var path: String = prefab_path(def, uid)
	var xf: Transform3D = model_xform(def, path)
	var out: Array[Dictionary] = []
	for p: Dictionary in pieces(path, look_of(def)):
		out.append({"mesh": p["mesh"], "xform": xf * (p["xform"] as Transform3D)})
	return out

static func _collect(n: Node, parent_xf: Transform3D, look: String, out: Array[Dictionary], is_root: bool) -> void:
	var xf: Transform3D = parent_xf
	if n is Node3D and not is_root:
		xf = parent_xf * (n as Node3D).transform
	if n is MeshInstance3D:
		var mi: MeshInstance3D = n as MeshInstance3D
		if mi.mesh != null and mi.visible:
			out.append({"mesh": _resolved_mesh(mi, look), "xform": xf})
	for c: Node in n.get_children():
		_collect(c, xf, look, out, false)

## The MeshInstance's mesh with its active materials (overrides + look) baked
## into a shared copy, so a MultiMesh can draw it without overrides.
static func _resolved_mesh(mi: MeshInstance3D, look: String) -> Mesh:
	var mesh: Mesh = mi.mesh
	var mats: Array[Material] = []
	var changed: bool = false
	for s: int in mesh.get_surface_count():
		var own: Material = mesh.surface_get_material(s)
		var m: Material = mi.material_override
		if m == null:
			m = mi.get_surface_override_material(s)
		if m == null:
			m = own
		m = look_material(m, look)
		if m != own:
			changed = true
		mats.append(m)
	if not changed or not (mesh is ArrayMesh):
		return mesh
	var key: String = str(mesh.get_instance_id())
	for m: Material in mats:
		key += "|" + (str(m.get_instance_id()) if m != null else "0")
	if _mesh_copies.has(key):
		return _mesh_copies[key] as Mesh
	var copy: ArrayMesh = (mesh as ArrayMesh).duplicate(false) as ArrayMesh
	for s: int in copy.get_surface_count():
		copy.surface_set_material(s, mats[s])
	_mesh_copies[key] = copy
	return copy

## Material swap for a look ("" = unchanged).
static func look_material(m: Material, look: String) -> Material:
	if look == "" or m == null:
		return m
	var key: String = look + "|" + str(m.get_instance_id())
	if _look_mats.has(key):
		return _look_mats[key] as Material
	if m is ShaderMaterial:
		var sm: ShaderMaterial = m as ShaderMaterial
		var sn: String = (sm.resource_name + " " + sm.resource_path.get_file()).to_lower()
		var so: Material = m
		if look == "hovel" and sm.shader != null and sm.shader.resource_path.ends_with("building_triplanar.gdshader"):
			var d: ShaderMaterial = sm.duplicate() as ShaderMaterial
			if sn.contains("roundtiles") or sn.contains("roof"):
				# Old thatch: straw-brown, matte, mossy.
				d.set_shader_parameter(&"tint", Color(0.78, 0.64, 0.42))
				d.set_shader_parameter(&"desaturate", 0.85)
				d.set_shader_parameter(&"moss_amount", 0.55)
				d.set_shader_parameter(&"rough_mul", 1.3)
				so = d
			elif sn.contains("plaster"):
				d.set_shader_parameter(&"tint", Color(0.74, 0.66, 0.55))
				d.set_shader_parameter(&"normal_strength", 1.8)
				d.set_shader_parameter(&"grime", 0.8)
				so = d
			elif sn.contains("wood"):
				d.set_shader_parameter(&"tint", Color(0.72, 0.66, 0.6))
				d.set_shader_parameter(&"grime", 0.7)
				so = d
		_look_mats[key] = so
		return so
	if not (m is StandardMaterial3D):
		return m
	var src: StandardMaterial3D = m as StandardMaterial3D
	var nm: String = (src.resource_name + " " + src.resource_path.get_file()).to_lower()
	var out: Material = m
	if look == "hovel":
		if nm.contains("roundtiles") or nm.contains("roof"):
			# Old thatch: straw-brown, matte, dark in the hollows.
			var t: StandardMaterial3D = src.duplicate() as StandardMaterial3D
			if t.albedo_texture != null:
				t.albedo_texture = CityLook.toned_texture(t.albedo_texture, 0.05)
			t.albedo_color = Color(0.78, 0.66, 0.44)
			t.roughness = 1.0
			t.metallic_specular = 0.2
			out = t
		elif nm.contains("plaster"):
			var p: StandardMaterial3D = src.duplicate() as StandardMaterial3D
			p.albedo_color = Color(0.74, 0.66, 0.55)
			p.normal_scale = 1.8
			p.roughness = 1.0
			out = p
		elif nm.contains("wood"):
			var w: StandardMaterial3D = src.duplicate() as StandardMaterial3D
			w.albedo_color = Color(0.72, 0.66, 0.6)
			out = w
	_look_mats[key] = out
	return out

# ------------------------------------------------------------------ nodes
## Full node tree of a building (ghosts, construction, thumbnails). The root
## origin is the plot centre at ground level; meta "height" = roof top.
static func make(def: Dictionary, uid: int) -> Node3D:
	var root: Node3D = Node3D.new()
	root.name = "Building_%d" % uid
	var model_root: Node3D = Node3D.new()
	model_root.name = "Model"
	root.add_child(model_root)
	var path: String = prefab_path(def, uid)
	var model: Node3D = null
	var ps: PackedScene = scene(path)
	if ps != null:
		model = ps.instantiate() as Node3D
	if model == null:
		model = _placeholder(footprint_of(def))
	model.transform = model_xform(def, path)
	var look: String = look_of(def)
	if look != "":
		for c: Node in model.find_children("*", "MeshInstance3D", true, false):
			var mi: MeshInstance3D = c as MeshInstance3D
			if mi.mesh != null:
				mi.mesh = _resolved_mesh(mi, look)
				mi.material_override = null
	model_root.add_child(model)
	root.set_meta(&"height", height_of(def, uid))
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

## Chimney smoke position (plot space) for a def, or Vector3.INF.
static func smoke_spot(def: Dictionary, uid: int) -> Vector3:
	if not SMOKE_IDS.has(String(def.get("id", ""))):
		return Vector3.INF
	var path: String = prefab_path(def, uid)
	var xf: Transform3D = model_xform(def, path)
	var best: Vector3 = Vector3.INF
	var best_y: float = -INF
	for p: Dictionary in pieces(path, look_of(def)):
		var mesh: Mesh = p["mesh"]
		var nm: String = mesh.resource_name.to_lower()
		if not nm.contains("chimney"):
			continue
		var a: AABB = (p["xform"] as Transform3D) * mesh.get_aabb()
		var top: Vector3 = Vector3(a.get_center().x, a.end.y + 0.3, a.get_center().z)
		if top.y > best_y:
			best_y = top.y
			best = top
	if best == Vector3.INF:
		# No chimney piece: a vent near the ridge, toward the back.
		var fp: Vector2 = footprint_of(def)
		best = Vector3(fp.x * 0.22, prefab_height(path) * 0.9, -fp.y * 0.2)
		return best * Vector3(1.0, model_scale(def), 1.0)
	return xf * best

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

static func make_ghost(def: Dictionary) -> Node3D:
	var root: Node3D = make(def, 0)
	root.name = "Ghost"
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
		ramp.add_point(0.15, Color(0.5, 0.48, 0.46, 0.3))
		ramp.add_point(0.6, Color(0.62, 0.6, 0.58, 0.14))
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
	p.amount = 10
	p.lifetime = 5.5
	p.preprocess = 5.0
	p.process_material = _smoke_pm
	p.draw_pass_1 = _smoke_mesh
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-4, -1, -4), Vector3(8, 12, 8))
	p.visibility_range_end = 110.0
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
		_dust_pm.emission_box_extents = Vector3(2.0, 0.2, 2.0)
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
	p.scale = Vector3(maxf(fp.x / 4.0, 0.6), 1.0, maxf(fp.y / 4.0, 0.6))
	return p

## Construction: the model rises out of the ground with a dust puff. Calls
## `done` when finished.
static func play_construct(root: Node3D, fp: Vector2, done: Callable) -> void:
	var model: Node3D = root.get_node_or_null(^"Model") as Node3D
	if model == null:
		done.call()
		return
	var h: float = float(root.get_meta(&"height", 3.0))
	model.position.y = -h * 0.85
	model.scale = Vector3(1.04, 0.2, 1.04)
	var tw: Tween = root.create_tween()
	tw.set_parallel(true)
	tw.tween_property(model, ^"position:y", 0.0, 0.75).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(model, ^"scale", Vector3.ONE, 0.7).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.chain().tween_callback(done)
	var dust: GPUParticles3D = make_dust(fp)
	dust.position.y = 0.3
	root.add_child(dust)
	dust.emitting = true
	dust.finished.connect(dust.queue_free)
