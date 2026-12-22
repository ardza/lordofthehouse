class_name RealmFigures
extends RefCounted
## Map-scale people: one MRPG character per model id, posed mid-stride and
## baked into a static mesh (body, kit and weapons merged, one surface per
## material). Hosts and travellers draw them through MultiMeshes, so a column
## of 27 soldiers is a handful of draw calls.
##
## Baking needs the character in the scene tree for a couple of frames, so it
## is asynchronous: assign() fills the MultiMesh right away when the bake is
## cached, otherwise as soon as it finishes.

## Map units per metre of figure (a 1.8 m man stands ~0.6 units tall).
const FIG_K: float = 0.34

static var _baked: Dictionary = {}       # model id -> Mesh
static var _waiting: Dictionary = {}     # model id -> Array[MultiMesh]

static func assign(mm: MultiMesh, model: StringName, host: Node) -> void:
	if _baked.has(model):
		mm.mesh = _baked[model]
		return
	# Never leave a MultiMesh without a mesh (Forward+ logs an error per frame).
	if mm.mesh == null:
		mm.mesh = _placeholder()
	var first: bool = not _waiting.has(model)
	if first:
		_waiting[model] = [] as Array[MultiMesh]
	(_waiting[model] as Array[MultiMesh]).append(mm)
	if first:
		_bake(model, host)

static var _empty: ArrayMesh

## A single degenerate triangle: draws nothing until the bake lands.
static func _placeholder() -> ArrayMesh:
	if _empty == null:
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.ZERO, Vector3.ZERO])
		_empty = ArrayMesh.new()
		_empty.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return _empty

static func is_baked(model: StringName) -> bool:
	return _baked.has(model)

static func _finish(model: StringName, m: Mesh) -> void:
	_baked[model] = m
	for mm: MultiMesh in (_waiting.get(model, [] as Array[MultiMesh]) as Array[MultiMesh]):
		if is_instance_valid(mm):
			mm.mesh = m
	_waiting.erase(model)

static func _bake(model: StringName, host: Node) -> void:
	# Skinned meshes can only be posed with a real renderer.
	if not is_instance_valid(host) or not host.is_inside_tree() or DisplayServer.get_name() == "headless":
		_finish(model, _fallback())
		return
	var tree: SceneTree = host.get_tree()
	var v: CharacterVisual = CharacterVisual.new()
	v.model_id = model
	v.position = Vector3(0, -500, 0)      # out of sight while it poses
	host.add_child(v)
	await tree.process_frame
	if not is_instance_valid(v):
		_finish(model, _fallback())
		return
	v.freeze_pose(&"walk", 0.3)
	for i: int in 3:
		await tree.process_frame
	if not is_instance_valid(v):
		_finish(model, _fallback())
		return
	var m: Mesh = _merge(v)
	v.queue_free()
	_finish(model, m if m != null else _fallback())

static func _merge(v: CharacterVisual) -> Mesh:
	var inv: Transform3D = v.global_transform.affine_inverse()
	var tools: Dictionary = {}
	var order: Array[Material] = []
	for n: Node in v.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = n as MeshInstance3D
		if mi.mesh == null or not mi.is_visible_in_tree():
			continue
		var src: Mesh = mi.mesh
		if mi.skin != null:
			var posed: ArrayMesh = mi.bake_mesh_from_current_skeleton_pose()
			if posed != null:
				src = posed
		var xf: Transform3D = inv * mi.global_transform
		for s: int in src.get_surface_count():
			var mat: Material = mi.get_active_material(s)
			if mat == null:
				mat = _fallback_mat()
			if not tools.has(mat):
				var st: SurfaceTool = SurfaceTool.new()
				st.begin(Mesh.PRIMITIVE_TRIANGLES)
				tools[mat] = st
				order.append(mat)
			(tools[mat] as SurfaceTool).append_from(src, s, xf)
	if order.is_empty():
		return null
	var out: ArrayMesh = ArrayMesh.new()
	for mat: Material in order:
		var arrays: Array = (tools[mat] as SurfaceTool).commit_to_arrays()
		arrays[Mesh.ARRAY_BONES] = null
		arrays[Mesh.ARRAY_WEIGHTS] = null
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		out.surface_set_material(out.get_surface_count() - 1, mat)
	return out

static func _fallback_mat() -> Material:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = Color(0.45, 0.40, 0.34)
	return m

## A plain standing figure, used only if a character can't be posed.
static func _fallback() -> Mesh:
	var cm: CapsuleMesh = CapsuleMesh.new()
	cm.radius = 0.3
	cm.height = 1.75
	cm.radial_segments = 6
	cm.rings = 2
	var am: ArrayMesh = ArrayMesh.new()
	var arr: Array = cm.surface_get_arrays(0)
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	for i: int in verts.size():
		verts[i].y += 0.875
	arr[Mesh.ARRAY_VERTEX] = verts
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	am.surface_set_material(0, _fallback_mat())
	return am

## Character models for a house's soldiers and captain.
static func troop_model(owner: String) -> StringName:
	return &"mrpg_rival_man_at_arms" if owner == "rival" else (&"mrpg_man_at_arms" if owner == "player" else &"mrpg_levy")

static func levy_model(owner: String) -> StringName:
	return &"mrpg_rival_levy" if owner == "rival" else &"mrpg_levy"

static func captain_model(owner: String) -> StringName:
	return &"mrpg_rival_knight" if owner == "rival" else &"mrpg_knight"

## A MultiMeshInstance3D of one model at the given local offsets (map units),
## all facing the node's forward (+Z, the direction of travel).
static func group(model: StringName, offsets: Array[Vector3], host: Node) -> MultiMeshInstance3D:
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.instance_count = offsets.size()
	for i: int in offsets.size():
		mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, PI).scaled(Vector3.ONE * FIG_K), offsets[i]))
	var mmi: MultiMeshInstance3D = MultiMeshInstance3D.new()
	mmi.multimesh = mm
	assign(mm, model, host)
	return mmi
