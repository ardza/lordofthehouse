class_name CityBatch
extends Node3D
## Draws many static models as MultiMeshes: one MultiMeshInstance3D per unique
## piece mesh, shared by every entry that uses it. Entries (a building with its
## yard props, a shack, a market stall) are lists of {mesh, xform} in entry
## space plus one world transform. Changing an entry only rewrites the
## MultiMeshes of the meshes it uses, on the next frame.

var cast_shadows: bool = true
## 0 = no limit. Small props fade out beyond this distance.
var visibility_end: float = 0.0

var _entries: Dictionary = {}     # key -> {pieces: Array[Dictionary], xf: Transform3D, hidden: bool}
var _by_mesh: Dictionary = {}     # Mesh -> {key: true}
var _mmis: Dictionary = {}        # Mesh -> MultiMeshInstance3D
var _dirty: Dictionary = {}       # Mesh -> true

func set_entry(key: Variant, pieces: Array[Dictionary], xf: Transform3D) -> void:
	remove(key)
	_entries[key] = {"pieces": pieces, "xf": xf, "hidden": false}
	for p: Dictionary in pieces:
		var m: Mesh = p["mesh"]
		if not _by_mesh.has(m):
			_by_mesh[m] = {}
		(_by_mesh[m] as Dictionary)[key] = true
		_dirty[m] = true

func remove(key: Variant) -> void:
	if not _entries.has(key):
		return
	var e: Dictionary = _entries[key]
	for p: Dictionary in e["pieces"] as Array[Dictionary]:
		var m: Mesh = p["mesh"]
		if _by_mesh.has(m):
			(_by_mesh[m] as Dictionary).erase(key)
		_dirty[m] = true
	_entries.erase(key)

func has_entry(key: Variant) -> bool:
	return _entries.has(key)

func set_hidden(key: Variant, hidden: bool) -> void:
	if not _entries.has(key):
		return
	var e: Dictionary = _entries[key]
	if bool(e["hidden"]) == hidden:
		return
	e["hidden"] = hidden
	for p: Dictionary in e["pieces"] as Array[Dictionary]:
		_dirty[p["mesh"]] = true

func clear() -> void:
	for k: Variant in _entries.keys():
		remove(k)
	flush()

func entry_count() -> int:
	return _entries.size()

## Number of MultiMeshInstance3D nodes (≈ draw calls per pass x surfaces).
func batch_count() -> int:
	return _mmis.size()

func instance_count() -> int:
	var n: int = 0
	for m: Variant in _mmis:
		n += (_mmis[m] as MultiMeshInstance3D).multimesh.instance_count
	return n

func _process(_delta: float) -> void:
	Trace.tick("batch proc")
	if not _dirty.is_empty():
		flush()

## Rewrites every dirty MultiMesh now.
func flush() -> void:
	for m: Variant in _dirty:
		_rebuild(m as Mesh)
	_dirty.clear()

func _rebuild(mesh: Mesh) -> void:
	var keys: Dictionary = _by_mesh.get(mesh, {}) as Dictionary
	var xforms: Array[Transform3D] = []
	for key: Variant in keys:
		var e: Dictionary = _entries[key]
		if bool(e["hidden"]):
			continue
		var exf: Transform3D = e["xf"]
		for p: Dictionary in e["pieces"] as Array[Dictionary]:
			if p["mesh"] == mesh:
				xforms.append(exf * (p["xform"] as Transform3D))
	var mmi: MultiMeshInstance3D = _mmis.get(mesh) as MultiMeshInstance3D
	if xforms.is_empty():
		if mmi != null:
			mmi.queue_free()
			_mmis.erase(mesh)
		if keys.is_empty():
			_by_mesh.erase(mesh)
		return
	if mmi == null:
		mmi = MultiMeshInstance3D.new()
		var mm: MultiMesh = MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mmi.multimesh = mm
		if not cast_shadows:
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if visibility_end > 0.0:
			mmi.visibility_range_end = visibility_end
			mmi.visibility_range_end_margin = 15.0
			mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		add_child(mmi)
		_mmis[mesh] = mmi
	var mmesh: MultiMesh = mmi.multimesh
	var buf: PackedFloat32Array = PackedFloat32Array()
	buf.resize(xforms.size() * 12)
	var k: int = 0
	for t: Transform3D in xforms:
		var b: Basis = t.basis
		buf[k] = b.x.x; buf[k + 1] = b.y.x; buf[k + 2] = b.z.x; buf[k + 3] = t.origin.x
		buf[k + 4] = b.x.y; buf[k + 5] = b.y.y; buf[k + 6] = b.z.y; buf[k + 7] = t.origin.y
		buf[k + 8] = b.x.z; buf[k + 9] = b.y.z; buf[k + 10] = b.z.z; buf[k + 11] = t.origin.z
		k += 12
	mmesh.instance_count = xforms.size()
	mmesh.buffer = buf
