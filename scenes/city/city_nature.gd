class_name CityNature
extends Node3D
## Forests, rocks, grass tufts and the distant mountain ring, all as chunked
## MultiMeshInstance3D (one draw per mesh per chunk, shared toned material,
## per-chunk visibility ranges). Instances inside newly placed building
## footprints are hidden (land is "cleared").

const NAT: String = "res://assets/kaykit/medieval/decoration/nature/"
const CHUNK: float = 80.0

var terrain: CityTerrain
var clear_radius: float = 44.0   ## keep the town core free of forest

## Every instance we may later need to clear: [{mmi, index, pos: Vector2, xform}]
var _clearable: Array[Dictionary] = []
var _grass_mesh: ArrayMesh
var _grass_mat: ShaderMaterial
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

func build() -> void:
	_rng.seed = 4242
	var forest_noise: FastNoiseLite = FastNoiseLite.new()
	forest_noise.seed = 913
	forest_noise.frequency = 0.017
	forest_noise.fractal_octaves = 3
	var trees: Array[Dictionary] = []   # {path, xform}
	var rocks: Array[Dictionary] = []
	var tree_paths: Array[String] = [NAT + "tree_single_A.gltf", NAT + "tree_single_B.gltf"]
	var grove_paths: Array[String] = [NAT + "trees_A_large.gltf", NAT + "trees_B_large.gltf", NAT + "trees_A_medium.gltf", NAT + "trees_B_medium.gltf"]
	var rock_paths: Array[String] = [NAT + "rock_single_A.gltf", NAT + "rock_single_B.gltf", NAT + "rock_single_C.gltf", NAT + "rock_single_D.gltf", NAT + "rock_single_E.gltf"]
	var half: float = terrain.half_size() - 4.0
	var step: float = 3.0
	var x: float = -half
	while x < half:
		var z: float = -half
		while z < half:
			var px: float = x + _rng.randf_range(-1.3, 1.3)
			var pz: float = z + _rng.randf_range(-1.3, 1.3)
			z += step
			var r: float = Vector2(px, pz).length()
			var h: float = terrain.height_at(px, pz)
			if h < CityTerrain.WATER_LEVEL + 0.7:
				continue
			var river_d: float = CityTerrain.river_distance(px, pz)
			var road: float = terrain.mask_at(px, pz, 0) + terrain.mask_at(px, pz, 1)
			var slope: float = terrain.slope_at(px, pz)
			var f: float = forest_noise.get_noise_2d(px, pz) * 0.5 + 0.5
			# Denser woods with distance from the town; none on roads.
			var edge: float = smoothstep(clear_radius, clear_radius + 40.0, r)
			var density: float = smoothstep(0.42, 0.62, f) * edge + edge * 0.08 + smoothstep(150.0, 190.0, r) * 0.3
			if river_d < 16.0:
				density *= 0.35
			if road > 0.15:
				density = 0.0
			if r < clear_radius - 8.0:
				density = 0.0
			if slope > 0.9:
				density *= 0.3
			if _rng.randf() < density:
				var big: bool = f > 0.62 and _rng.randf() < 0.18 and r > clear_radius + 20.0
				var path: String = grove_paths[_rng.randi() % grove_paths.size()] if big else tree_paths[_rng.randi() % tree_paths.size()]
				var s: float = _rng.randf_range(3.2, 5.0) if not big else _rng.randf_range(3.4, 4.2)
				var basis: Basis = Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s * _rng.randf_range(0.9, 1.2), s))
				trees.append({"path": path, "xform": Transform3D(basis, Vector3(px, h - 0.15, pz))})
				if r < 125.0:
					terrain.paint_disc(Vector2(px, pz), 2.6 if not big else 5.0, 2, 0.9)
			elif _rng.randf() < 0.012 + slope * 0.05 + (0.05 if river_d < 20.0 and river_d > 11.0 else 0.0):
				if road > 0.1 or r < clear_radius + 4.0:
					continue
				var rs: float = _rng.randf_range(2.5, 6.0) * (1.5 if slope > 0.4 else 1.0)
				var rb: Basis = Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(rs, rs * _rng.randf_range(0.8, 1.6), rs))
				rocks.append({"path": rock_paths[_rng.randi() % rock_paths.size()], "xform": Transform3D(rb, Vector3(px, h - 0.1, pz))})
		x += step
	terrain.commit_mask()
	_emit_multimeshes(trees, 0.0, true, Color(0.62, 0.70, 0.56), 0.42)
	_emit_multimeshes(rocks, 150.0, true, Color(0.62, 0.6, 0.56), 0.35)
	_build_grass()
	_build_mountains()

## Groups instances by (mesh, chunk) and makes one MultiMeshInstance3D each.
func _emit_multimeshes(items: Array[Dictionary], vis_end: float, clearable: bool, tint: Color = Color.WHITE, sat: float = 0.5) -> void:
	var groups: Dictionary = {}   # key -> {mesh, mat, xforms: Array[Transform3D]}
	for it: Dictionary in items:
		var path: String = it["path"]
		var xf: Transform3D = it["xform"]
		var ck: Vector2i = Vector2i(floori(xf.origin.x / CHUNK), floori(xf.origin.z / CHUNK))
		for md: Dictionary in CityLook.meshes_of(path):
			var mesh: Mesh = md["mesh"]
			var key: String = "%d|%d|%d" % [mesh.get_instance_id(), ck.x, ck.y]
			if not groups.has(key):
				groups[key] = {"mesh": mesh, "xforms": [] as Array[Transform3D]}
			var arr: Array[Transform3D] = (groups[key] as Dictionary)["xforms"]
			arr.append(xf * (md["xform"] as Transform3D))
	for key: String in groups:
		var g: Dictionary = groups[key]
		var mesh: Mesh = g["mesh"]
		var xforms: Array[Transform3D] = g["xforms"]
		var mm: MultiMesh = MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = xforms.size()
		for i: int in xforms.size():
			mm.set_instance_transform(i, xforms[i])
		var mmi: MultiMeshInstance3D = MultiMeshInstance3D.new()
		mmi.multimesh = mm
		var src: Material = mesh.surface_get_material(0)
		if src != null:
			mmi.material_override = CityLook.toned(src, sat, tint)
		if vis_end > 0.0:
			mmi.visibility_range_end = vis_end
			mmi.visibility_range_end_margin = 20.0
			mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		add_child(mmi)
		if clearable:
			for i: int in xforms.size():
				var o: Vector3 = xforms[i].origin
				if Vector2(o.x, o.z).length() < 110.0:
					_clearable.append({"mmi": mmi, "index": i, "pos": Vector2(o.x, o.z), "xform": xforms[i]})

# ------------------------------------------------------------------ grass
func _make_grass_mesh() -> ArrayMesh:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 5
	for b: int in 9:
		var a: float = rng.randf() * TAU
		var off: Vector3 = Vector3(rng.randf_range(-0.18, 0.18), 0.0, rng.randf_range(-0.18, 0.18))
		var h: float = rng.randf_range(0.35, 0.65)
		var w: float = rng.randf_range(0.035, 0.06)
		var side: Vector3 = Vector3(cos(a), 0.0, sin(a)) * w
		var lean: Vector3 = Vector3(sin(a), 0.0, -cos(a)) * rng.randf_range(0.05, 0.18)
		var tip: Vector3 = off + Vector3(0.0, h, 0.0) + lean
		var nrm: Vector3 = Vector3(0.0, 1.0, 0.0)
		st.set_normal(nrm)
		st.set_uv(Vector2(0.0, 1.0))
		st.add_vertex(off - side)
		st.set_normal(nrm)
		st.set_uv(Vector2(1.0, 1.0))
		st.add_vertex(off + side)
		st.set_normal(nrm)
		st.set_uv(Vector2(0.5, 0.0))
		st.add_vertex(tip)
	return st.commit()

func _build_grass() -> void:
	_grass_mesh = _make_grass_mesh()
	_grass_mat = ShaderMaterial.new()
	_grass_mat.shader = load("res://scenes/city/grass.gdshader") as Shader
	var noise: FastNoiseLite = FastNoiseLite.new()
	noise.seed = 31
	noise.frequency = 0.05
	var groups: Dictionary = {}   # Vector2i -> Array[Transform3D]
	var count: int = 0
	var tries: int = 0
	while count < 22000 and tries < 90000:
		tries += 1
		var r: float = sqrt(_rng.randf()) * 120.0
		var a: float = _rng.randf() * TAU
		var px: float = cos(a) * r
		var pz: float = sin(a) * r
		if terrain.mask_at(px, pz, 0) > 0.25 or terrain.mask_at(px, pz, 1) > 0.2:
			continue
		if terrain.height_at(px, pz) < CityTerrain.WATER_LEVEL + 0.4:
			continue
		if noise.get_noise_2d(px, pz) < -0.15:
			continue
		var s: float = _rng.randf_range(0.45, 0.9)
		var xf: Transform3D = Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s, s)), Vector3(px, terrain.height_at(px, pz) - 0.03, pz))
		var ck: Vector2i = Vector2i(floori(px / 30.0), floori(pz / 30.0))
		if not groups.has(ck):
			groups[ck] = [] as Array[Transform3D]
		(groups[ck] as Array[Transform3D]).append(xf)
		count += 1
	for ck: Vector2i in groups:
		var xforms: Array[Transform3D] = groups[ck]
		var mm: MultiMesh = MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = _grass_mesh
		mm.instance_count = xforms.size()
		for i: int in xforms.size():
			mm.set_instance_transform(i, xforms[i])
		var mmi: MultiMeshInstance3D = MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = _grass_mat
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.visibility_range_end = 85.0
		mmi.visibility_range_end_margin = 15.0
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		add_child(mmi)
		for i: int in xforms.size():
			_clearable.append({"mmi": mmi, "index": i, "pos": Vector2(xforms[i].origin.x, xforms[i].origin.z), "xform": xforms[i]})

# ------------------------------------------------------------------ mountains
func _build_mountains() -> void:
	var paths: Array[String] = [NAT + "mountain_A_grass_trees.gltf", NAT + "mountain_B_grass_trees.gltf", NAT + "mountain_C_grass_trees.gltf", NAT + "mountain_B_grass.gltf", NAT + "mountain_C_grass.gltf"]
	var items: Array[Dictionary] = []
	var n: int = 26
	for i: int in n:
		var a: float = TAU * float(i) / float(n) + _rng.randf_range(-0.08, 0.08)
		var r: float = _rng.randf_range(215.0, 260.0)
		var s: float = _rng.randf_range(34.0, 52.0)
		var p: Vector3 = Vector3(cos(a) * r, 0.0, sin(a) * r)
		p.y = terrain.height_at(p.x * 0.85, p.z * 0.85) - 6.0
		var b: Basis = Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s * _rng.randf_range(0.7, 1.05), s))
		items.append({"path": paths[_rng.randi() % paths.size()], "xform": Transform3D(b, p)})
	var holder: Node3D = Node3D.new()
	holder.name = "Mountains"
	add_child(holder)
	for it: Dictionary in items:
		for md: Dictionary in CityLook.meshes_of(it["path"] as String):
			var mi: MeshInstance3D = MeshInstance3D.new()
			var mesh: Mesh = md["mesh"]
			mi.mesh = mesh
			mi.transform = (it["xform"] as Transform3D) * (md["xform"] as Transform3D)
			var src: Material = mesh.surface_get_material(0)
			if src != null:
				mi.material_override = CityLook.toned(src, 0.4, Color(0.66, 0.72, 0.64))
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			holder.add_child(mi)

## Hide trees / rocks / grass inside an oriented rectangle (building footprint).
func clear_rect(center: Vector2, size: Vector2, rot_y: float, margin: float = 0.8) -> void:
	var ax: Vector2 = Vector2(cos(rot_y), -sin(rot_y))
	var az: Vector2 = Vector2(sin(rot_y), cos(rot_y))
	var hs: Vector2 = size * 0.5 + Vector2(margin, margin)
	var reach: float = hs.length() + 0.5
	for it: Dictionary in _clearable:
		var p: Vector2 = it["pos"]
		if absf(p.x - center.x) > reach or absf(p.y - center.y) > reach:
			continue
		var d: Vector2 = p - center
		if absf(d.dot(ax)) <= hs.x and absf(d.dot(az)) <= hs.y:
			var mmi: MultiMeshInstance3D = it["mmi"]
			mmi.multimesh.set_instance_transform(int(it["index"]), Transform3D(Basis().scaled(Vector3.ZERO), Vector3(p.x, -50.0, p.y)))
