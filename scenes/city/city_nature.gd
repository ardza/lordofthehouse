class_name CityNature
extends Node3D
## Countryside round the capital: woods and hedgerow trees from the shared
## Foliage module (conifer, broadleaf, scrub; 3 LODs), Foliage boulders,
## grass tufts, and strip fields beyond the town (ploughed soil, ripe wheat,
## green barley) divided by hedges. Everything is chunked MultiMeshes.
## Instances under newly placed buildings or lanes are hidden ("cleared").

const CHUNK: float = 64.0
const NEAR_LOD: float = 70.0      ## close-up tree detail inside this

var terrain: CityTerrain
var roads: CityRoads
var town_radius: float = 40.0

## Every instance we may later need to clear: {mmis: Array, index, pos: Vector2}
var _clearable: Array[Dictionary] = []
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _trees: Dictionary = {}       # "kind|variant|cx|cz" -> [xforms, colors]
var _field_rects: Array[Dictionary] = []
var _crop_xf: Dictionary = {0: [] as Array[Transform3D], 1: [] as Array[Transform3D], 2: [] as Array[Transform3D]}
## Outskirt props for the City's prop batch: [{key, c, r, pieces}] (gardens,
## paddocks, barns). Orchard trees go into the tree MultiMeshes.
var fringe: Array[Dictionary] = []
## Fenced pastures among the outskirts: [{key, c, size, rot}] (for livestock).
var paddocks: Array[Dictionary] = []
var _fringe_rects: Array[Dictionary] = []

func build() -> void:
	_rng.seed = 4242
	_build_outskirts()
	_build_fields()
	_flush_crops()
	_scatter_trees()
	_flush_trees()
	_build_rocks()
	_build_grass()
	terrain.commit_mask()

func _free_land(p: Vector2, pad: float) -> bool:
	if roads != null and not roads.is_clear(p, pad):
		return false
	if roads != null and roads.cell_at(p) == CityRoads.Cell.ROAD:
		return false
	return true

func in_field(p: Vector2) -> bool:
	for f: Dictionary in _field_rects:
		var d: Vector2 = p - (f["c"] as Vector2)
		var hs: Vector2 = (f["size"] as Vector2) * 0.5 + Vector2(1.5, 1.5)
		if absf(d.dot(f["ax"] as Vector2)) < hs.x and absf(d.dot(f["az"] as Vector2)) < hs.y:
			return true
	return false

# ------------------------------------------------------------------ trees
func _scatter_trees() -> void:
	var forest: FastNoiseLite = FastNoiseLite.new()
	forest.seed = 913
	forest.frequency = 0.016
	forest.fractal_octaves = 3
	var half: float = terrain.half_size() - 4.0
	var clear_r: float = town_radius + 26.0
	var step: float = 3.6
	var x: float = -half
	while x < half:
		var z: float = -half
		x += step
		while z < half:
			var px: float = x + _rng.randf_range(-1.5, 1.5)
			var pz: float = z + _rng.randf_range(-1.5, 1.5)
			z += step
			var p: Vector2 = Vector2(px, pz)
			var r: float = p.length()
			var h: float = terrain.height_at(px, pz)
			if h < CityTerrain.WATER_LEVEL + 0.7:
				continue
			var river_d: float = CityTerrain.river_distance(px, pz)
			var slope: float = terrain.slope_at(px, pz)
			var f: float = forest.get_noise_2d(px, pz) * 0.5 + 0.5
			var edge: float = smoothstep(clear_r, clear_r + 45.0, r)
			var density: float = smoothstep(0.46, 0.64, f) * edge * 0.9 + edge * 0.04 + smoothstep(140.0, 185.0, r) * 0.45
			if river_d < 15.0:
				density = 0.04 if river_d > 9.0 else 0.0   # alders on the bank
			if r < clear_r:
				density = 0.0
			if slope > 0.9:
				density *= 0.4
			if not _free_land(p, 2.0) or in_field(p):
				density = 0.0
			if _rng.randf() >= density:
				continue
			var kind: int = Foliage.Kind.CONIFER if (f > 0.58 or h > 6.0) and _rng.randf() < 0.75 else Foliage.Kind.BROADLEAF
			if density < 0.2 and _rng.randf() < 0.3:
				kind = Foliage.Kind.SCRUB
			_add_tree(kind, p, h)
			if r < 125.0:
				terrain.paint_disc(p, 2.4, 2, 0.6)

## Hedgerow trees and scrub along field edges.
func _hedge_tree(p: Vector2) -> void:
	if not _free_land(p, 1.5):
		return
	var kind: int = Foliage.Kind.BROADLEAF if _rng.randf() < 0.35 else Foliage.Kind.SCRUB
	_add_tree(kind, p, terrain.height_at(p.x, p.y))

func _add_tree(kind: int, p: Vector2, h: float) -> void:
	var sc: float
	var tint: Color
	if kind == Foliage.Kind.CONIFER:
		sc = _rng.randf_range(3.4, 4.8)
		tint = Color(0.13, 0.19, 0.12).lerp(Color(0.18, 0.23, 0.13), _rng.randf())
	elif kind == Foliage.Kind.BROADLEAF:
		sc = _rng.randf_range(3.6, 5.0)
		tint = Color(0.21, 0.27, 0.12).lerp(Color(0.31, 0.32, 0.14), _rng.randf())
		if _rng.randf() < 0.04:
			tint = Color(0.36, 0.30, 0.13)
	else:
		sc = _rng.randf_range(1.8, 2.8)
		tint = Color(0.23, 0.25, 0.13).lerp(Color(0.29, 0.25, 0.15), _rng.randf())
	var xf: Transform3D = Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(sc, sc * _rng.randf_range(0.9, 1.15), sc)), Vector3(p.x, h - 0.12, p.y))
	_add_tree_xf(kind, p, xf, tint)

func _add_tree_xf(kind: int, p: Vector2, xf: Transform3D, tint: Color) -> void:
	var variant: int = _rng.randi() % 3
	var ck: Vector2i = Vector2i(floori(p.x / CHUNK), floori(p.y / CHUNK))
	var key: String = "%d|%d|%d|%d" % [kind, variant, ck.x, ck.y]
	if not _trees.has(key):
		_trees[key] = [[] as Array[Transform3D], [] as Array[Color]]
	var b: Array = _trees[key]
	(b[0] as Array[Transform3D]).append(xf)
	(b[1] as Array[Color]).append(tint)

func _flush_trees() -> void:
	var mat: ShaderMaterial = Foliage.material()
	var holder: Node3D = Node3D.new()
	holder.name = "Trees"
	add_child(holder)
	for key: String in _trees:
		var parts: PackedStringArray = key.split("|")
		var kind: Foliage.Kind = int(parts[0]) as Foliage.Kind
		var variant: int = int(parts[1])
		var b: Array = _trees[key]
		var xs: Array[Transform3D] = b[0]
		var tints: Array[Color] = b[1]
		var mmis: Array[MultiMeshInstance3D] = []
		# lod 2 near (close-up detail), 0 beyond. Foliage's lod 1 (a bare
		# cone) reads as a toy from the town camera, so it is not used.
		for lod: int in [2, 0]:
			var mm: MultiMesh = MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_colors = true
			mm.mesh = Foliage.mesh(kind, variant, lod)
			mm.instance_count = xs.size()
			for i: int in xs.size():
				mm.set_instance_transform(i, xs[i])
				mm.set_instance_color(i, tints[i])
			var mmi: MultiMeshInstance3D = MultiMeshInstance3D.new()
			mmi.multimesh = mm
			mmi.material_override = mat
			mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			if lod == 2:
				mmi.visibility_range_end = NEAR_LOD
				mmi.visibility_range_end_margin = 10.0
			else:
				mmi.visibility_range_begin = NEAR_LOD
				mmi.visibility_range_begin_margin = 10.0
				# Far trees still shade the ground near the town; past the
				# shadow distance they cost nothing extra.
			holder.add_child(mmi)
			mmis.append(mmi)
		for i: int in xs.size():
			var o: Vector3 = xs[i].origin
			if Vector2(o.x, o.z).length() < town_radius + 90.0:
				_clearable.append({"mmis": mmis, "index": i, "pos": Vector2(o.x, o.z)})
	_trees.clear()

# ------------------------------------------------------------------ rocks
func _build_rocks() -> void:
	var xfs: Array[Array] = [[] as Array[Transform3D], [] as Array[Transform3D], [] as Array[Transform3D]]
	for i: int in 220:
		var a: float = _rng.randf() * TAU
		var r: float = _rng.randf_range(town_radius + 30.0, 190.0)
		var p: Vector2 = Vector2(cos(a), sin(a)) * r
		var slope: float = terrain.slope_at(p.x, p.y)
		if _rng.randf() > 0.25 + slope * 1.2:
			continue
		if terrain.is_water(p.x, p.y) or not _free_land(p, 1.0) or in_field(p):
			continue
		var s: float = _rng.randf_range(0.5, 1.6) * (1.6 if slope > 0.4 else 1.0)
		var b: Basis = Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s * _rng.randf_range(0.7, 1.2), s))
		(xfs[_rng.randi() % 3] as Array[Transform3D]).append(Transform3D(b, Vector3(p.x, terrain.height_at(p.x, p.y) - 0.15 * s, p.y)))
	for v: int in 3:
		var list: Array[Transform3D] = xfs[v]
		if list.is_empty():
			continue
		var mm: MultiMesh = MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = Foliage.rock(v)
		mm.instance_count = list.size()
		for i: int in list.size():
			mm.set_instance_transform(i, list[i])
		var mmi: MultiMeshInstance3D = MultiMeshInstance3D.new()
		mmi.name = "Rocks%d" % v
		mmi.multimesh = mm
		mmi.material_override = Foliage.rock_material()
		mmi.visibility_range_end = 200.0
		add_child(mmi)

# ------------------------------------------------------------------ fields
static var _crop_mesh: ArrayMesh
static var _crop_mats: Dictionary = {}

func _crop_material(kind: int) -> ShaderMaterial:
	if _crop_mats.has(kind):
		return _crop_mats[kind] as ShaderMaterial
	var m: ShaderMaterial = ShaderMaterial.new()
	m.shader = load("res://scenes/city/grass.gdshader") as Shader
	if kind == 0:   # ripe wheat
		m.set_shader_parameter(&"root_col", Color(0.30, 0.27, 0.13))
		m.set_shader_parameter(&"tip_lush", Color(0.60, 0.51, 0.27))
		m.set_shader_parameter(&"tip_dry", Color(0.66, 0.56, 0.31))
	elif kind == 2: # kitchen-garden greens: cabbages, leeks, beans
		m.set_shader_parameter(&"root_col", Color(0.12, 0.18, 0.08))
		m.set_shader_parameter(&"tip_lush", Color(0.30, 0.42, 0.16))
		m.set_shader_parameter(&"tip_dry", Color(0.36, 0.44, 0.2))
	else:           # green barley
		m.set_shader_parameter(&"root_col", Color(0.16, 0.20, 0.08))
		m.set_shader_parameter(&"tip_lush", Color(0.36, 0.42, 0.17))
		m.set_shader_parameter(&"tip_dry", Color(0.44, 0.45, 0.2))
	_crop_mats[kind] = m
	return m

static func _crop() -> ArrayMesh:
	if _crop_mesh != null:
		return _crop_mesh
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng0: RandomNumberGenerator = RandomNumberGenerator.new()
	rng0.seed = 11
	# A short row segment: a dozen stalks along local X.
	for b: int in 12:
		var a: float = rng0.randf() * TAU
		var off: Vector3 = Vector3(rng0.randf_range(-0.5, 0.5), 0.0, rng0.randf_range(-0.1, 0.1))
		var h: float = rng0.randf_range(0.7, 1.0)
		var side: Vector3 = Vector3(cos(a), 0.0, sin(a)) * 0.06
		var tip: Vector3 = off + Vector3(rng0.randf_range(-0.07, 0.07), h, rng0.randf_range(-0.07, 0.07))
		for vv: Array in [[off - side, Vector2(0, 1)], [off + side, Vector2(1, 1)], [tip, Vector2(0.5, 0)]]:
			st.set_normal(Vector3.UP)
			st.set_uv(vv[1] as Vector2)
			st.add_vertex(vv[0] as Vector3)
	_crop_mesh = st.commit()
	return _crop_mesh

## Open-field strips in the farmland ring outside the town: each furlong is a
## long narrow strip, ploughed, in wheat or in barley, hedged on the outside.
func _build_fields() -> void:
	var r0: float = maxf(town_radius + 16.0, 62.0)
	var groups: Array[Dictionary] = []
	var sectors: int = 12
	for ring: int in 2:
		for s: int in sectors:
			# Of a few candidate spots in this sector, plough the flattest.
			var best: Dictionary = {}
			var best_slope: float = INF
			for attempt: int in 5:
				var a: float = TAU * (float(s) + _rng.randf_range(0.05, 0.95)) / float(sectors)
				var dir: Vector2 = Vector2(cos(a), sin(a))
				var dist: float = r0 + (_rng.randf_range(16.0, 30.0) if ring == 0 else _rng.randf_range(48.0, 64.0))
				var centre: Vector2 = dir * dist
				if centre.length() > 165.0:
					continue
				var sl: float = _broad_slope(centre)
				if sl < best_slope:
					best_slope = sl
					# Furlong orientation: roughly radial, jittered.
					best = {"c": centre, "rot": atan2(dir.x, dir.y) + _rng.randf_range(-0.35, 0.35)}
			if not best.is_empty():
				groups.append(best)
	var crop_xf: Dictionary = _crop_xf
	for g: Dictionary in groups:
		var gc: Vector2 = g["c"]
		var rot: float = g["rot"]
		var ax: Vector2 = Vector2(cos(rot), -sin(rot))
		var az: Vector2 = Vector2(sin(rot), cos(rot))
		var strips: int = _rng.randi_range(3, 6)
		var length: float = _rng.randf_range(30.0, 46.0)
		var x: float = -float(strips) * 6.0
		for k: int in strips:
			var w: float = _rng.randf_range(8.0, 13.0)
			var c: Vector2 = gc + ax * (x + w * 0.5)
			x += w + 1.2
			var size: Vector2 = Vector2(w, length)
			if not _field_ok(c, size, rot):
				continue
			var kind: int = _rng.randi() % 3   # 0 wheat, 1 barley, 2 ploughed / fallow
			_field_rects.append({"c": c, "size": size, "ax": ax, "az": az, "rot": rot})
			terrain.paint_rect(c, size, rot, 0, 0.95 if kind == 2 else 0.8, 0.6)
			if kind < 2:
				var rows: Array[Transform3D] = crop_xf[kind]
				var z: float = -length * 0.5 + 0.6
				while z < length * 0.5 - 0.6:
					var lx: float = -w * 0.5 + 0.5
					while lx < w * 0.5 - 0.5:
						var p: Vector2 = c + ax * (lx + _rng.randf_range(-0.05, 0.05)) + az * z
						var sc: float = _rng.randf_range(0.85, 1.12)
						# Rows run along the strip (local Z): rotate the row mesh so its X follows az.
						var b: Basis = Basis(Vector3.UP, rot + PI * 0.5 + _rng.randf_range(-0.06, 0.06)).scaled(Vector3(sc, sc * _rng.randf_range(0.9, 1.1), sc))
						rows.append(Transform3D(b, Vector3(p.x, terrain.height_at(p.x, p.y) - 0.05, p.y)))
						lx += 0.55
					z += 1.0
			# Hedgerow along the strip's outer long edge, now and then.
			if _rng.randf() < 0.55:
				var t: float = -length * 0.5
				while t < length * 0.5:
					_hedge_tree(c + ax * (w * 0.5 + 0.7) + az * t)
					t += _rng.randf_range(2.6, 6.0)

## Crop rows of fields and gardens as chunked MultiMeshes.
func _flush_crops() -> void:
	for kind: int in _crop_xf:
		var all: Array[Transform3D] = _crop_xf[kind]
		var chunks: Dictionary = {}
		for xf: Transform3D in all:
			var ck: Vector2i = Vector2i(floori(xf.origin.x / 40.0), floori(xf.origin.z / 40.0))
			if not chunks.has(ck):
				chunks[ck] = [] as Array[Transform3D]
			(chunks[ck] as Array[Transform3D]).append(xf)
		for ck: Vector2i in chunks:
			var list: Array[Transform3D] = chunks[ck]
			var mm: MultiMesh = MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = _crop()
			mm.instance_count = list.size()
			for i: int in list.size():
				mm.set_instance_transform(i, list[i])
			var mmi: MultiMeshInstance3D = MultiMeshInstance3D.new()
			mmi.name = "Crops"
			mmi.multimesh = mm
			mmi.material_override = _crop_material(kind)
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mmi.visibility_range_end = 190.0
			mmi.visibility_range_end_margin = 20.0
			mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			add_child(mmi)


## Slope over ~12 m, ignoring the small ground bumps a plough rides over.
func _broad_slope(p: Vector2) -> float:
	var e: float = 6.0
	var dx: float = terrain.height_at(p.x + e, p.y) - terrain.height_at(p.x - e, p.y)
	var dz: float = terrain.height_at(p.x, p.y + e) - terrain.height_at(p.x, p.y - e)
	return Vector2(dx, dz).length() / (2.0 * e)

func _field_ok(c: Vector2, size: Vector2, rot: float) -> bool:
	for k: Vector2 in CityBuilder.corners(c, size, rot) + [c]:
		if k.length() < town_radius + 12.0 or k.length() > 178.0:
			return false
		if terrain.is_water(k.x, k.y) or CityTerrain.river_distance(k.x, k.y) < 16.0:
			return false
		if _broad_slope(k) > 0.3:
			return false
		if roads != null and not roads.is_clear(k, 3.0):
			return false
	# Don't let a strip straddle the highway.
	var ax: Vector2 = Vector2(cos(rot), -sin(rot))
	var az: Vector2 = Vector2(sin(rot), cos(rot))
	for i: int in 5:
		for j: int in 9:
			var p: Vector2 = c + ax * (float(i) / 4.0 - 0.5) * size.x + az * (float(j) / 8.0 - 0.5) * size.y
			if roads != null and roads.cell_at(p) == CityRoads.Cell.ROAD:
				return false
			if absf(p.y - CityRoads.highway_z(p.x)) < 5.0:
				return false
	for f: Dictionary in _field_rects + _fringe_rects:
		if CityBuilder.rects_overlap(c, size + Vector2(1.0, 1.0), rot, f["c"] as Vector2, f["size"] as Vector2, float(f["rot"])):
			return false
	return true

# ------------------------------------------------------------------ outskirts
## The town's ragged edge, just outside the buildable land and before the open
## fields: kitchen gardens, small orchards, fenced paddocks with hay, and the
## odd barn or byre, loosely following the edge.
func _build_outskirts() -> void:
	var r_in: float = town_radius + 1.5
	var r_out: float = town_radius + 11.0
	var a: float = _rng.randf() * TAU
	var circ: float = TAU * (r_in + 5.0)
	var made: int = 0
	var travelled: float = 0.0
	while travelled < circ:
		var kind: int = _rng.randi() % 10   # 0-3 garden, 4-5 orchard, 6-8 paddock, 9 barn
		var size: Vector2
		if kind <= 3:
			size = Vector2(_rng.randf_range(5.0, 8.0), _rng.randf_range(4.0, 6.0))
		elif kind <= 5:
			size = Vector2(_rng.randf_range(10.0, 14.0), _rng.randf_range(8.0, 9.5))
		elif kind <= 8:
			size = Vector2(_rng.randf_range(9.0, 13.0), _rng.randf_range(7.0, 9.0))
		else:
			size = Vector2(5.4, 7.2)
		var dir: Vector2 = Vector2(cos(a), sin(a))
		var depth: float = minf(size.x, size.y)
		var c: Vector2 = dir * (r_in + depth * 0.5 + _rng.randf_range(0.0, maxf(r_out - r_in - depth, 0.0)))
		var rot: float = atan2(dir.x, dir.y) + _rng.randf_range(-0.25, 0.25)
		var step: float = size.x + _rng.randf_range(2.0, 9.0)
		if _rng.randf() < 0.22:
			step += _rng.randf_range(6.0, 16.0)   # open grass between holdings
		if _outskirt_ok(c, size, rot):
			_fringe_rects.append({"c": c, "size": size, "rot": rot})
			var pieces: Array[Dictionary] = []
			if kind <= 3:
				_garden(pieces, c, size, rot)
			elif kind <= 5:
				_orchard(c, size, rot)
			elif kind <= 8:
				_paddock(pieces, c, size, rot)
				paddocks.append({"key": "edge_%d" % made, "c": c, "size": size, "rot": rot})
			else:
				_barn(pieces, c, rot)
			if not pieces.is_empty():
				fringe.append({"key": "edge_%d" % made, "c": c, "r": size.length() * 0.5, "pieces": pieces})
			made += 1
		travelled += step
		a += step / (r_in + 5.0)

func _outskirt_ok(c: Vector2, size: Vector2, rot: float) -> bool:
	for k: Vector2 in CityBuilder.corners(c, size, rot) + [c]:
		if k.length() < town_radius + 1.0 or k.length() > town_radius + 11.5:
			return false
		if terrain.is_water(k.x, k.y) or CityTerrain.river_distance(k.x, k.y) < 12.0:
			return false
		if _broad_slope(k) > 0.3:
			return false
		if roads != null and not roads.is_clear(k, 1.5):
			return false
	for i: int in 5:
		for j: int in 5:
			var ax: Vector2 = Vector2(cos(rot), -sin(rot))
			var az: Vector2 = Vector2(sin(rot), cos(rot))
			var p: Vector2 = c + ax * (float(i) / 4.0 - 0.5) * size.x + az * (float(j) / 4.0 - 0.5) * size.y
			if roads != null and roads.cell_at(p) == CityRoads.Cell.ROAD:
				return false
			if absf(p.y - CityRoads.highway_z(p.x)) < 4.0:
				return false
	return true

func _fence_rect(out: Array[Dictionary], c: Vector2, size: Vector2, rot: float, gap_side: int) -> void:
	var ax: Vector2 = Vector2(cos(rot), -sin(rot))
	var az: Vector2 = Vector2(sin(rot), cos(rot))
	var hs: Vector2 = size * 0.5
	var sides: Array[Array] = [
		[c - ax * hs.x - az * hs.y, c + ax * hs.x - az * hs.y],
		[c + ax * hs.x - az * hs.y, c + ax * hs.x + az * hs.y],
		[c + ax * hs.x + az * hs.y, c - ax * hs.x + az * hs.y],
		[c - ax * hs.x + az * hs.y, c - ax * hs.x - az * hs.y],
	]
	for si: int in sides.size():
		var p0: Vector2 = sides[si][0]
		var p1: Vector2 = sides[si][1]
		var l: float = p0.distance_to(p1)
		var n: int = maxi(int(round(l / 2.06)), 1)
		var d: Vector2 = (p1 - p0) / float(n)
		var yaw: float = atan2(d.x, d.y) + PI * 0.5
		for k: int in n:
			if si == gap_side and k == n / 2:
				continue   # the gate
			if _rng.randf() < 0.06:
				continue   # a rail down
			CityDressing.put(out, &"fence", p0 + d * (float(k) + 0.5), yaw + _rng.randf_range(-0.04, 0.04), terrain, l / float(n) / 2.06)

func _garden(out: Array[Dictionary], c: Vector2, size: Vector2, rot: float) -> void:
	var ax: Vector2 = Vector2(cos(rot), -sin(rot))
	var az: Vector2 = Vector2(sin(rot), cos(rot))
	terrain.paint_rect(c, size - Vector2(0.6, 0.6), rot, 0, 0.9, 0.4)
	var rows: Array[Transform3D] = _crop_xf[2]
	var x: float = -size.x * 0.5 + 0.8
	while x < size.x * 0.5 - 0.6:
		if _rng.randf() < 0.8:
			var z: float = -size.y * 0.5 + 0.9
			while z < size.y * 0.5 - 0.7:
				var p: Vector2 = c + ax * x + az * z
				var sc: float = _rng.randf_range(0.7, 0.95)
				var b: Basis = Basis(Vector3.UP, rot + PI * 0.5).scaled(Vector3(sc, sc * 0.42, sc))
				rows.append(Transform3D(b, Vector3(p.x, terrain.height_at(p.x, p.y) - 0.03, p.y)))
				z += 1.0
		x += 0.9
	_fence_rect(out, c, size, rot, 0)
	if _rng.randf() < 0.5:
		CityDressing.put(out, &"sacks", c + ax * (size.x * 0.5 - 0.6) - az * (size.y * 0.5 + 0.7), _rng.randf() * TAU, terrain, 0.8)

func _orchard(c: Vector2, size: Vector2, rot: float) -> void:
	var ax: Vector2 = Vector2(cos(rot), -sin(rot))
	var az: Vector2 = Vector2(sin(rot), cos(rot))
	var nx: int = maxi(int(size.x / 3.8), 2)
	var nz: int = maxi(int(size.y / 3.8), 2)
	for i: int in nx:
		for j: int in nz:
			if _rng.randf() < 0.1:
				continue
			var p: Vector2 = c + ax * ((float(i) + 0.5) / float(nx) - 0.5) * size.x + az * ((float(j) + 0.5) / float(nz) - 0.5) * size.y
			p += Vector2(_rng.randf_range(-0.3, 0.3), _rng.randf_range(-0.3, 0.3))
			var sc: float = _rng.randf_range(1.6, 2.1)
			var tint: Color = Color(0.24, 0.31, 0.12).lerp(Color(0.32, 0.36, 0.14), _rng.randf())
			var xf: Transform3D = Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(sc, sc * 0.85, sc)), Vector3(p.x, terrain.height_at(p.x, p.y) - 0.1, p.y))
			_add_tree_xf(Foliage.Kind.BROADLEAF, p, xf, tint)

func _paddock(out: Array[Dictionary], c: Vector2, size: Vector2, rot: float) -> void:
	var ax: Vector2 = Vector2(cos(rot), -sin(rot))
	var az: Vector2 = Vector2(sin(rot), cos(rot))
	_fence_rect(out, c, size, rot, _rng.randi() % 4)
	# Grazed-down, trodden ground by the gate and the trough.
	terrain.paint_disc(c - az * size.y * 0.25, 2.2, 0, 0.45)
	for k: int in _rng.randi_range(1, 3):
		CityDressing.put(out, &"hay", c + ax * _rng.randf_range(-0.3, 0.3) * size.x + az * _rng.randf_range(-0.3, 0.3) * size.y, _rng.randf() * TAU, terrain, _rng.randf_range(0.85, 1.05))
	CityDressing.put(out, &"barrel", c - ax * (size.x * 0.5 - 0.9) - az * (size.y * 0.5 - 0.9), 0.0, terrain, 0.9)

func _barn(out: Array[Dictionary], c: Vector2, rot: float) -> void:
	# A byre: the cottage frame with an old thatch, a little lower and longer.
	var path: String = "res://scenes/shared/buildings/house_b.tscn"
	var h: float = terrain.pad_height(c, Vector2(5.4, 7.2), rot)
	terrain.flatten_rect(c, Vector2(5.4, 7.2), rot, h, 0.6, 2.5)
	var xf: Transform3D = Transform3D(Basis(Vector3.UP, rot).scaled(Vector3(0.9, 0.82, 0.9)), Vector3(c.x, h, c.y))
	for pc: Dictionary in CityBuildings.pieces(path, "hovel"):
		out.append({"mesh": pc["mesh"], "xform": xf * (pc["xform"] as Transform3D)})
	var az: Vector2 = Vector2(sin(rot), cos(rot))
	var ax: Vector2 = Vector2(cos(rot), -sin(rot))
	CityDressing.put(out, &"hay", c + az * 4.6 + ax * 1.5, _rng.randf() * TAU, terrain)
	CityDressing.put(out, &"cart", c + az * 4.4 - ax * 2.0, rot + 1.3, terrain)
	terrain.paint_disc(c + az * 4.2, 3.0, 0, 0.55)

# ------------------------------------------------------------------ grass
func _make_grass_mesh() -> ArrayMesh:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 5
	for b: int in 9:
		var a: float = rng.randf() * TAU
		var off: Vector3 = Vector3(rng.randf_range(-0.18, 0.18), 0.0, rng.randf_range(-0.18, 0.18))
		var h: float = rng.randf_range(0.3, 0.55)
		var w: float = rng.randf_range(0.03, 0.05)
		var side: Vector3 = Vector3(cos(a), 0.0, sin(a)) * w
		var lean: Vector3 = Vector3(sin(a), 0.0, -cos(a)) * rng.randf_range(0.05, 0.16)
		var tip: Vector3 = off + Vector3(0.0, h, 0.0) + lean
		for vv: Array in [[off - side, Vector2(0.0, 1.0)], [off + side, Vector2(1.0, 1.0)], [tip, Vector2(0.5, 0.0)]]:
			st.set_normal(Vector3.UP)
			st.set_uv(vv[1] as Vector2)
			st.add_vertex(vv[0] as Vector3)
	return st.commit()

func _build_grass() -> void:
	var mesh: ArrayMesh = _make_grass_mesh()
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = load("res://scenes/city/grass.gdshader") as Shader
	mat.set_shader_parameter(&"root_col", Color(0.17, 0.2, 0.09))
	mat.set_shader_parameter(&"tip_lush", Color(0.34, 0.38, 0.17))
	mat.set_shader_parameter(&"tip_dry", Color(0.45, 0.43, 0.24))
	var noise: FastNoiseLite = FastNoiseLite.new()
	noise.seed = 31
	noise.frequency = 0.05
	var groups: Dictionary = {}   # Vector2i -> Array[Transform3D]
	var count: int = 0
	var tries: int = 0
	while count < 24000 and tries < 90000:
		tries += 1
		var r: float = sqrt(_rng.randf()) * 125.0
		var a: float = _rng.randf() * TAU
		var p: Vector2 = Vector2(cos(a), sin(a)) * r
		if terrain.mask_at(p.x, p.y, 0) > 0.25:
			continue
		if roads != null and not roads.is_clear(p, 0.0):
			continue
		if terrain.height_at(p.x, p.y) < CityTerrain.WATER_LEVEL + 0.4:
			continue
		if noise.get_noise_2d(p.x, p.y) < -0.15:
			continue
		var s: float = _rng.randf_range(0.5, 0.95)
		var xf: Transform3D = Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s, s)), Vector3(p.x, terrain.height_at(p.x, p.y) - 0.03, p.y))
		var ck: Vector2i = Vector2i(floori(p.x / 30.0), floori(p.y / 30.0))
		if not groups.has(ck):
			groups[ck] = [] as Array[Transform3D]
		(groups[ck] as Array[Transform3D]).append(xf)
		count += 1
	for ck: Vector2i in groups:
		var xforms: Array[Transform3D] = groups[ck]
		var mm: MultiMesh = MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = xforms.size()
		for i: int in xforms.size():
			mm.set_instance_transform(i, xforms[i])
		var mmi: MultiMeshInstance3D = MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = mat
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.visibility_range_end = 80.0
		mmi.visibility_range_end_margin = 15.0
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		add_child(mmi)
		var arr: Array[MultiMeshInstance3D] = [mmi]
		for i: int in xforms.size():
			_clearable.append({"mmis": arr, "index": i, "pos": Vector2(xforms[i].origin.x, xforms[i].origin.z)})

# ------------------------------------------------------------------ clearing
## Hide trees / grass inside an oriented rectangle (building footprint).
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
			_hide(it)

## Hide trees / grass along a new lane.
func clear_segment(a: Vector2, b: Vector2, width: float) -> void:
	var ab: Vector2 = b - a
	var l2: float = maxf(ab.length_squared(), 0.0001)
	var r: float = width * 0.5 + 1.0
	var lo: Vector2 = Vector2(minf(a.x, b.x), minf(a.y, b.y)) - Vector2(r + 3.0, r + 3.0)
	var hi: Vector2 = Vector2(maxf(a.x, b.x), maxf(a.y, b.y)) + Vector2(r + 3.0, r + 3.0)
	for it: Dictionary in _clearable:
		var p: Vector2 = it["pos"]
		if p.x < lo.x or p.y < lo.y or p.x > hi.x or p.y > hi.y:
			continue
		var t: float = clampf((p - a).dot(ab) / l2, 0.0, 1.0)
		if p.distance_to(a + ab * t) < r:
			_hide(it)

func _hide(it: Dictionary) -> void:
	var p: Vector2 = it["pos"]
	for mmi: MultiMeshInstance3D in it["mmis"] as Array[MultiMeshInstance3D]:
		mmi.multimesh.set_instance_transform(int(it["index"]), Transform3D(Basis().scaled(Vector3.ZERO), Vector3(p.x, -50.0, p.y)))
