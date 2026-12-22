class_name RealmPrefabs
extends RefCounted
## Map-scale versions of the shared building prefabs
## (res://scenes/shared/buildings/*.tscn).
##
## A prefab is a tree of hundreds of modular kit pieces. For the realm map each
## one is baked once into a single ArrayMesh, one surface per material.
## Pieces too small to read from the map camera (trim, glass, ornaments) are
## dropped. Every placement of the same prefab then shares one MultiMesh, so a
## whole town costs a few draw calls per building type.

const DIR: String = "res://scenes/shared/buildings/"
## Kit pieces whose largest extent (prefab metres) is below this are dropped.
const MIN_PIECE: float = 0.9
## Smallest share of the full triangle count a baked LOD may keep.
const LOD_KEEP: float = 0.04
## Materials not worth drawing at map scale.
const SKIP_MATERIALS: Array[String] = ["MI_WindowGlass", "MI_MetalOrnaments"]

static var _meshes: Dictionary = {}    # id -> ArrayMesh
static var _meta: Dictionary = {}      # id -> [footprint: Vector2, height: float]

## Baked, merged mesh for a prefab id (e.g. "keep"), in prefab metres.
static func mesh(id: String) -> ArrayMesh:
	if _meshes.has(id):
		return _meshes[id]
	return _bake(id, DIR + id + ".tscn", MIN_PIECE)

## Any model scene (.tscn / .glb) baked the same way, keeping every piece.
## Used for drop-in tree models.
static func scene_mesh(path: String) -> ArrayMesh:
	if _meshes.has(path):
		return _meshes[path]
	return _bake(path, path, 0.0)

static func _bake(id: String, path: String, min_piece: float) -> ArrayMesh:
	var ps: PackedScene = load(path) as PackedScene if ResourceLoader.exists(path) else null
	if ps == null:
		push_warning("RealmPrefabs: missing prefab " + path)
		_meshes[id] = null
		return null
	var root: Node3D = ps.instantiate() as Node3D
	if root == null:
		_meshes[id] = null
		return null
	_meta[id] = [root.get_meta(&"footprint", Vector2(8, 8)) as Vector2, float(root.get_meta(&"height", 8.0))]
	var tools: Dictionary = {}      # Material -> SurfaceTool
	var order: Array[Material] = []
	_collect(root, Transform3D.IDENTITY, tools, order, true, min_piece)
	root.free()
	if order.is_empty():
		_meshes[id] = null
		return null
	# Weld, then let the importer build automatic LODs: from the map camera a
	# whole keep is a few dozen pixels, so the engine draws a coarse LOD.
	var im: ImporterMesh = ImporterMesh.new()
	for m: Material in order:
		var st: SurfaceTool = tools[m]
		st.index()
		im.add_surface(Mesh.PRIMITIVE_TRIANGLES, st.commit_to_arrays(), [], {}, m, m.resource_name)
	im.generate_lods(25.0, 60.0, [])
	# Seen from the map camera a building is a few dozen pixels tall, and the
	# compatibility renderer does not pick mesh LODs for MultiMeshes, so bake
	# a decimated level straight in.
	var out: ArrayMesh = ArrayMesh.new()
	for s: int in im.get_surface_count():
		var arrays: Array = im.get_surface_arrays(s)
		var base_n: int = (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size()
		for l: int in im.get_surface_lod_count(s):
			var idx: PackedInt32Array = im.get_surface_lod_indices(s, l)
			if idx.size() >= 3 and float(idx.size()) >= float(base_n) * LOD_KEEP:
				arrays[Mesh.ARRAY_INDEX] = idx
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		out.surface_set_material(s, im.get_surface_material(s))
	_meshes[id] = out
	return out

static func footprint(id: String) -> Vector2:
	if not _meta.has(id):
		mesh(id)
	return (_meta.get(id, [Vector2(8, 8), 8.0]) as Array)[0]

static func height(id: String) -> float:
	if not _meta.has(id):
		mesh(id)
	return float((_meta.get(id, [Vector2(8, 8), 8.0]) as Array)[1])

static func _collect(n: Node, xf: Transform3D, tools: Dictionary, order: Array[Material], is_root: bool, min_piece: float = MIN_PIECE) -> void:
	var here: Transform3D = xf
	if n is Node3D and not is_root:
		here = xf * (n as Node3D).transform
	if n is MeshInstance3D:
		var mi: MeshInstance3D = n
		if mi.mesh != null and mi.visible:
			var big: Vector3 = (here.basis * mi.mesh.get_aabb().size).abs()
			var ext: float = maxf(big.x, maxf(big.y, big.z))
			if ext >= min_piece:
				for s: int in mi.mesh.get_surface_count():
					var m: Material = mi.get_active_material(s)
					if m != null and SKIP_MATERIALS.has(m.resource_name):
						continue
					if m == null:
						m = _fallback()
					if not tools.has(m):
						var st: SurfaceTool = SurfaceTool.new()
						st.begin(Mesh.PRIMITIVE_TRIANGLES)
						tools[m] = st
						order.append(m)
					(tools[m] as SurfaceTool).append_from(mi.mesh, s, here)
	for c: Node in n.get_children():
		_collect(c, here, tools, order, false, min_piece)

static func _fallback() -> Material:
	if not _meshes.has("__mat"):
		var m: StandardMaterial3D = StandardMaterial3D.new()
		m.albedo_color = Color(0.5, 0.45, 0.4)
		_meshes["__mat"] = m
	return _meshes["__mat"]


## Collects placements of prefabs and turns them into one MultiMeshInstance3D
## per prefab id.
class Batch extends RefCounted:
	var placements: Dictionary = {}   # id -> Array[Transform3D]

	func add(id: String, xf: Transform3D) -> void:
		if not placements.has(id):
			placements[id] = [] as Array[Transform3D]
		(placements[id] as Array[Transform3D]).append(xf)

	func count() -> int:
		var n: int = 0
		for id: String in placements:
			n += (placements[id] as Array[Transform3D]).size()
		return n

	## Adds the MultiMeshInstance3Ds to parent and returns them.
	func flush(parent: Node3D) -> Array[MultiMeshInstance3D]:
		var out: Array[MultiMeshInstance3D] = []
		for id: String in placements:
			var m: ArrayMesh = RealmPrefabs.mesh(id)
			if m == null:
				continue
			var xs: Array[Transform3D] = placements[id]
			var mm: MultiMesh = MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = m
			mm.instance_count = xs.size()
			for i: int in xs.size():
				mm.set_instance_transform(i, xs[i])
			var mmi: MultiMeshInstance3D = MultiMeshInstance3D.new()
			mmi.name = "PF_" + id
			mmi.multimesh = mm
			parent.add_child(mmi)
			out.append(mmi)
		placements.clear()
		return out
