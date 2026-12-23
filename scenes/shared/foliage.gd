class_name Foliage
extends RefCounted
## Shared trees and rocks (realm map, city outskirts, battlefields).
##
## Trees are the approved Stylized Nature MegaKit models (Quaternius, CC0,
## assets/nature/trees/, see CREDITS.md): each species baked once into an
## ArrayMesh at map scale (~3 m tall; the battle scales ~3x), base at the
## origin, the model's own two materials (bark, leaves) kept per surface.
## Callers draw them through MultiMeshes with material_override =
## material() (null for the models, so their own materials show).
##   lod 0  near (realm / city far)     -> model LOD1
##   lod 1  far                         -> model LOD2
##   lod 2  close-up (battle / city)    -> model LOD0
## If the models are missing, the old procedural trees (vertex-coloured,
## instance-tinted through foliage_tree.gdshader) stand in.
## Rocks: rock(v) noise-displaced, faceted boulders ~1 m, rock_material().

enum Kind { CONIFER, BROADLEAF, SCRUB, BIRCH, SPRUCE, DEAD, SNAG, SAPLING, BUSH, FERN }

const MODEL_DIR: String = "res://assets/nature/trees/"
## Kind -> three variants of [model file, height in map units].
const SPECIES: Dictionary = {
	Kind.CONIFER: [["Pine_1", 3.4], ["Pine_3", 3.6], ["Pine_2", 3.0]],
	Kind.BROADLEAF: [["CommonTree_1", 2.9], ["CommonTree_2", 3.0], ["CommonTree_4", 2.6]],
	Kind.SCRUB: [["Bush_Common", 0.7], ["Bush_Common_Flowers", 0.6], ["CommonTree_5", 1.2]],
	Kind.BIRCH: [["Birch_1", 2.8], ["Birch_2", 2.3], ["Birch_1", 2.5]],
	Kind.SPRUCE: [["Pine_4", 3.2], ["Pine_4", 2.8], ["Pine_4", 3.5]],
	Kind.DEAD: [["DeadTree_1", 2.6], ["DeadTree_2", 2.8], ["DeadTree_1", 2.3]],
	Kind.SNAG: [["DeadTree_3", 2.4], ["DeadTree_3", 2.0], ["DeadTree_2", 2.5]],
	Kind.SAPLING: [["Pine_5", 1.1], ["CommonTree_5", 1.2], ["Birch_2", 1.0]],
	Kind.BUSH: [["Bush_Common", 0.7], ["Bush_Common_Flowers", 0.6], ["Bush_Common", 0.55]],
	Kind.FERN: [["Fern_1", 0.35], ["Fern_1", 0.3], ["Fern_1", 0.42]],
}
## Our lod -> the model's LOD node.
const MODEL_LOD: Array[String] = ["LOD1", "LOD2", "LOD0"]

static var _cache: Dictionary = {}

## True when the approved tree models are present (the normal case).
static func uses_models() -> bool:
	if not _cache.has("models"):
		# FOLIAGE_PROCEDURAL=1 (dev): the old procedural trees, for comparisons.
		_cache["models"] = ResourceLoader.exists(MODEL_DIR + "CommonTree_1.gltf") and OS.get_environment("FOLIAGE_PROCEDURAL") != "1"
	return bool(_cache["models"])

## Tree mesh for a kind / variant (0..2) / lod (see above).
static func mesh(kind: Kind, variant: int, lod: int) -> ArrayMesh:
	var key: String = "%d_%d_%d" % [kind, variant, lod]
	if _cache.has(key):
		return _cache[key]
	var m: ArrayMesh = null
	if uses_models():
		var sp: Array = (SPECIES[kind] as Array)[posmod(variant, 3)]
		m = _model(String(sp[0]), float(sp[1]), MODEL_LOD[clampi(lod, 0, 2)])
	if m == null:
		m = _procedural(kind, variant, lod)
	_cache[key] = m
	return m

## The same tree mesh with its own copies of the materials for a `group`
## (the realm map), so the group's near-camera canopy fade (set_near_fade)
## does not touch the city or battle trees.
static func mesh_in(kind: Kind, variant: int, lod: int, group: StringName) -> ArrayMesh:
	var key: String = "%d_%d_%d_%s" % [kind, variant, lod, group]
	if _cache.has(key):
		return _cache[key]
	var base: ArrayMesh = mesh(kind, variant, lod)
	if not uses_models():
		_cache[key] = base
		return base
	var m: ArrayMesh = base.duplicate() as ArrayMesh
	var mats: Array = _group_mats(group)
	for s: int in m.get_surface_count():
		var src: BaseMaterial3D = m.surface_get_material(s) as BaseMaterial3D
		if src == null:
			continue
		var gk: String = "grp_%s_%d" % [group, src.get_instance_id()]
		if not _cache.has(gk):
			var gm: BaseMaterial3D = src.duplicate() as BaseMaterial3D
			# Always dithered (switching modes would recompile shaders mid-zoom);
			# min = max = 0 leaves everything opaque.
			gm.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_DITHER
			gm.distance_fade_min_distance = 0.0
			gm.distance_fade_max_distance = 0.0
			_cache[gk] = gm
			mats.append(gm)
		m.surface_set_material(s, _cache[gk] as Material)
	_cache[key] = m
	return m

static func _group_mats(group: StringName) -> Array:
	var k: String = "grpmats_" + String(group)
	if not _cache.has(k):
		_cache[k] = []
	return _cache[k]

## Dithers away a group's trees closer to the camera than `near`, fading in
## by `far`, so the ground under a close camera shows through the canopy.
## near = far = 0 turns it off.
static func set_near_fade(group: StringName, near: float, far: float) -> void:
	for m: BaseMaterial3D in _group_mats(group):
		m.distance_fade_min_distance = near
		m.distance_fade_max_distance = far

## One LOD of a model, stood on the origin and scaled to `height`.
static func _model(file: String, height: float, lod_name: String) -> ArrayMesh:
	var ps: PackedScene = load(MODEL_DIR + file + ".gltf") as PackedScene
	if ps == null:
		return null
	var root: Node = ps.instantiate()
	var mi: MeshInstance3D = root.find_child(lod_name, true, false) as MeshInstance3D
	if mi == null:
		for n: Node in root.find_children("*", "MeshInstance3D", true, false):
			mi = n as MeshInstance3D
			break
	if mi == null or mi.mesh == null:
		root.free()
		return null
	var src: Mesh = mi.mesh
	# Height and trunk position from the full-detail LOD so every LOD lines up.
	var ref: MeshInstance3D = root.find_child("LOD0", true, false) as MeshInstance3D
	var b: AABB = (ref.mesh if ref != null and ref.mesh != null else src).get_aabb()
	var k: float = height / maxf(b.size.y, 0.001)
	var c: Vector3 = b.get_center()
	var xf: Transform3D = Transform3D(Basis().scaled(Vector3.ONE * k), Vector3(-c.x * k, -b.position.y * k, -c.z * k))
	var out: ArrayMesh = ArrayMesh.new()
	for s: int in src.get_surface_count():
		var st: SurfaceTool = SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.append_from(src, s, xf)
		st.set_material(_lit(src.surface_get_material(s)))
		st.commit(out)
	root.free()
	return out

## Leaf cards lit from behind and lifted a little, so a canopy seen from
## close above reads as green foliage instead of a black wall (one shared
## copy per source material).
static func _lit(mat: Material) -> Material:
	var bm: BaseMaterial3D = mat as BaseMaterial3D
	if bm == null or not bm.resource_name.to_lower().contains("lea"):
		return mat
	var key: String = "lit_" + bm.resource_name
	if _cache.has(key):
		return _cache[key]
	var m: BaseMaterial3D = bm.duplicate() as BaseMaterial3D
	m.albedo_color = Color(0.95, 0.86, 0.9)
	m.backlight_enabled = true
	m.backlight = Color(0.2, 0.21, 0.13)
	m.rim_enabled = true
	m.rim = 0.2
	m.rim_tint = 0.6
	# Alpha-scissor cards lose coverage in the smaller mip levels, so distant
	# crowns thinned to bare branches: a lower cut-off and alpha-to-coverage
	# keep them full at every distance.
	m.alpha_scissor_threshold = minf(m.alpha_scissor_threshold, 0.22)
	m.alpha_antialiasing_mode = BaseMaterial3D.ALPHA_ANTIALIASING_ALPHA_TO_COVERAGE
	_cache[key] = m
	return m

static func _procedural(kind: Kind, variant: int, lod: int) -> ArrayMesh:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 7919 * (int(kind) + 1) + variant * 104729
	match kind:
		Kind.CONIFER, Kind.SPRUCE, Kind.SAPLING:
			_conifer(st, rng, lod)
		Kind.BROADLEAF, Kind.BIRCH, Kind.DEAD, Kind.SNAG:
			_broadleaf(st, rng, lod)
		_:
			_scrub(st, rng, lod)
	st.generate_normals()
	return st.commit()

## Material override for tree MultiMeshes: null with the models (they keep
## their own bark / leaf materials), the vertex-colour shader otherwise.
static func material() -> ShaderMaterial:
	if uses_models():
		return null
	if _cache.has("mat"):
		return _cache["mat"]
	var m: ShaderMaterial = ShaderMaterial.new()
	m.shader = preload("res://scenes/shared/foliage_tree.gdshader")
	_cache["mat"] = m
	return m

static func _trunk(st: SurfaceTool, h: float, r: float, sides: int) -> void:
	var c: Color = Color(0.30, 0.22, 0.15, 0.0)   # alpha 0 = trunk (no sway, no tint)
	for i: int in sides:
		var a0: float = TAU * float(i) / float(sides)
		var a1: float = TAU * float(i + 1) / float(sides)
		var p0: Vector3 = Vector3(cos(a0) * r, 0, sin(a0) * r)
		var p1: Vector3 = Vector3(cos(a1) * r, 0, sin(a1) * r)
		var q0: Vector3 = p0 * 0.6 + Vector3(0, h, 0)
		var q1: Vector3 = p1 * 0.6 + Vector3(0, h, 0)
		for v: Vector3 in [p0, q0, p1, p1, q0, q1]:
			_col(st, c)
			st.add_vertex(v)

## A ragged cone: ring of jittered points around a centre, apex on top.
static func _cone(st: SurfaceTool, rng: RandomNumberGenerator, base_y: float, h: float, r: float, sides: int, shade: float) -> void:
	var ring: Array[Vector3] = []
	for i: int in sides:
		var a: float = TAU * (float(i) + rng.randf_range(-0.2, 0.2)) / float(sides)
		var rr: float = r * rng.randf_range(0.78, 1.12)
		ring.append(Vector3(cos(a) * rr, base_y + rng.randf_range(-0.06, 0.08) * h, sin(a) * rr))
	var apex: Vector3 = Vector3(rng.randf_range(-0.05, 0.05) * r, base_y + h, rng.randf_range(-0.05, 0.05) * r)
	var under: Vector3 = Vector3(0, base_y + h * 0.18, 0)
	var dark: Color = Color(shade * 0.62, shade * 0.62, shade * 0.62, 1.0)
	var lit: Color = Color(shade * 1.05, shade * 1.05, shade * 1.05, 1.0)
	for i: int in sides:
		var a: Vector3 = ring[i]
		var b: Vector3 = ring[(i + 1) % sides]
		_col(st, dark)
		st.add_vertex(a)
		_col(st, lit)
		st.add_vertex(apex)
		_col(st, dark)
		st.add_vertex(b)
		# underside (shadowed) so tiers read from low camera angles
		_col(st, Color(shade * 0.43, shade * 0.43, shade * 0.43, 1.0))
		st.add_vertex(b)
		st.add_vertex(under)
		st.add_vertex(a)

static func _conifer(st: SurfaceTool, rng: RandomNumberGenerator, lod: int) -> void:
	var h: float = rng.randf_range(2.6, 3.4)
	if lod == 1:
		_cone(st, rng, 0.3, h, 0.75, 5, 0.9)
		return
	_trunk(st, h * 0.4, 0.09, 5 if lod == 0 else 7)
	var tiers: int = (3 if lod == 0 else 6) + rng.randi_range(0, 1)
	var sides: int = 6 if lod == 0 else 10
	for t: int in tiers:
		var f: float = float(t) / float(tiers)
		var base_y: float = 0.35 + f * h * 0.62
		var r: float = lerpf(0.85, 0.32, f) * rng.randf_range(0.9, 1.1)
		var th: float = h * (lerpf(0.42, 0.34, f) if lod == 0 else lerpf(0.3, 0.26, f))
		_cone(st, rng, base_y, th, r, sides, lerpf(0.82, 1.08, f))

## Lumpy crown: a few jittered low-poly blobs.
static func _blob(st: SurfaceTool, rng: RandomNumberGenerator, c: Vector3, r: float, shade: float, detail: int, flat: float = 0.85) -> void:
	var rings: int = [3, 2, 5][detail]
	var segs: int = [6, 4, 9][detail]
	var pts: Array[Array] = []
	for j: int in rings + 1:
		var row: Array[Vector3] = []
		var phi: float = PI * float(j) / float(rings)
		for i: int in segs:
			var th: float = TAU * float(i) / float(segs) + float(j) * 0.4
			var rr: float = r * rng.randf_range(0.82, 1.12)
			row.append(c + Vector3(sin(phi) * cos(th) * rr, cos(phi) * rr * flat, sin(phi) * sin(th) * rr))
		pts.append(row)
	for j: int in rings:
		var shade_a: float = shade * lerpf(1.08, 0.6, float(j) / float(rings))
		var shade_b: float = shade * lerpf(1.08, 0.6, float(j + 1) / float(rings))
		var ca: Color = Color(shade_a, shade_a, shade_a, 1.0)
		var cb: Color = Color(shade_b, shade_b, shade_b, 1.0)
		var r0: Array = pts[j]
		var r1: Array = pts[j + 1]
		for i: int in segs:
			var a: Vector3 = r0[i]
			var b: Vector3 = r0[(i + 1) % segs]
			var d: Vector3 = r1[i]
			var e: Vector3 = r1[(i + 1) % segs]
			_col(st, ca)
			st.add_vertex(a)
			st.add_vertex(b)
			_col(st, cb)
			st.add_vertex(d)
			st.add_vertex(d)
			_col(st, ca)
			st.add_vertex(b)
			_col(st, cb)
			st.add_vertex(e)

## Broad, flat-topped crown: a short bole, a few limbs spreading out, and a
## ring of flattened leaf clumps with sky showing between them, capped by
## one or two clumps on top. Wider than tall, like an oak or field maple.
static func _broadleaf(st: SurfaceTool, rng: RandomNumberGenerator, lod: int) -> void:
	var h: float = rng.randf_range(1.0, 1.3)
	if lod == 1:
		_blob(st, rng, Vector3(0, h + 0.55, 0), 1.25, 0.95, 1, 0.55)
		_trunk(st, h + 0.2, 0.12, 4)
		return
	var detail: int = 0 if lod == 0 else 2
	_trunk(st, h, 0.13, 5 if lod == 0 else 7)
	var n: int = (5 if lod == 0 else 7) + rng.randi_range(0, 1)
	var a0: float = rng.randf() * TAU
	for i: int in n:
		var a: float = a0 + TAU * (float(i) + rng.randf_range(-0.15, 0.15)) / float(n)
		var rr: float = rng.randf_range(0.78, 1.0)
		var c := Vector3(cos(a) * rr, h + rng.randf_range(0.35, 0.65), sin(a) * rr)
		# Every other clump hangs on a visible limb from the bole.
		if i % 2 == 0:
			_limb(st, Vector3(0, h * 0.8, 0), c * Vector3(0.85, 1.0, 0.85) - Vector3(0, 0.12, 0), 0.06, lod)
		var rad: float = rng.randf_range(0.42, 0.56) * (1.0 if lod == 0 else 0.92)
		_blob(st, rng, c, rad, rng.randf_range(0.86, 1.02), detail, 0.62)
	for k: int in 1 + rng.randi_range(0, 1):
		var tc := Vector3(rng.randf_range(-0.25, 0.25), h + 0.9 + rng.randf_range(-0.05, 0.1), rng.randf_range(-0.25, 0.25))
		_blob(st, rng, tc, rng.randf_range(0.5, 0.62), rng.randf_range(0.98, 1.1), detail, 0.6)

## A tapered branch (trunk-coloured, no sway) between two points.
static func _limb(st: SurfaceTool, from: Vector3, to: Vector3, r: float, lod: int) -> void:
	var c: Color = Color(0.30, 0.22, 0.15, 0.0)
	var axis: Vector3 = (to - from).normalized()
	var side: Vector3 = axis.cross(Vector3.UP)
	if side.length_squared() < 0.0001:
		side = Vector3.RIGHT
	side = side.normalized()
	var up: Vector3 = side.cross(axis).normalized()
	var sides: int = 4 if lod == 0 else 5
	for i: int in sides:
		var a0: float = TAU * float(i) / float(sides)
		var a1: float = TAU * float(i + 1) / float(sides)
		var d0: Vector3 = side * cos(a0) + up * sin(a0)
		var d1: Vector3 = side * cos(a1) + up * sin(a1)
		var p0: Vector3 = from + d0 * r
		var p1: Vector3 = from + d1 * r
		var q0: Vector3 = to + d0 * r * 0.45
		var q1: Vector3 = to + d1 * r * 0.45
		# Both windings: the limb frame's handedness varies with direction.
		for v: Vector3 in [p0, q0, p1, p1, q0, q1, p1, q0, p0, q1, q0, p1]:
			_col(st, c)
			st.add_vertex(v)

static func _scrub(st: SurfaceTool, rng: RandomNumberGenerator, lod: int) -> void:
	var n: int = 1 if lod == 1 else 3
	for i: int in n:
		var off: Vector3 = Vector3(rng.randf_range(-0.35, 0.35), 0.25, rng.randf_range(-0.35, 0.35)) if i > 0 else Vector3(0, 0.3, 0)
		_blob(st, rng, off, rng.randf_range(0.35, 0.5), 0.85, 1)

## Vertex colour carries the baked shade; UV.x carries the foliage flag
## (1 foliage, 0 trunk) because vertex-colour alpha is unreliable on the
## compatibility renderer.
static func _col(st: SurfaceTool, c: Color) -> void:
	st.set_color(Color(c.r, c.g, c.b, 1.0))
	st.set_uv(Vector2(c.a, 0.0))

# ------------------------------------------------------------------ rocks

const ROCK_VARIANTS: int = 3
static var _rock_mat: StandardMaterial3D

static func rock(v: int) -> ArrayMesh:
	var key: String = "rock%d" % v
	if not _cache.has(key):
		_cache[key] = _build_rock(v)
	return _cache[key] as ArrayMesh

static func rock_material() -> StandardMaterial3D:
	if _rock_mat == null:
		_rock_mat = StandardMaterial3D.new()
		_rock_mat.vertex_color_use_as_albedo = true
		_rock_mat.roughness = 0.92
		_rock_mat.diffuse_mode = BaseMaterial3D.DIFFUSE_BURLEY
	return _rock_mat

static func _rock_noise(seed_value: int, freq: float) -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.seed = seed_value
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = freq
	n.fractal_octaves = 3
	return n

static func _tri(st: SurfaceTool, p: Array[Vector3], n: Array[Vector3], c: Array[Color]) -> void:
	for k: int in 3:
		st.set_color(c[k])
		st.set_normal(n[k])
		st.add_vertex(p[k])

static func _build_rock(v: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5100 + v * 17
	var nz: FastNoiseLite = _rock_noise(500 + v, 1.1)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings: int = 7
	var radial: int = 12
	var sx: float = rng.randf_range(0.9, 1.3)
	var sz: float = rng.randf_range(0.7, 1.1)
	var sy: float = rng.randf_range(0.6, 0.85)
	var pts: Array[Vector3] = []
	var cols: Array[Color] = []
	var stone := Color(0.56, 0.54, 0.50).lerp(Color(0.58, 0.52, 0.44), float(v) / 2.0)
	var moss := Color(0.25, 0.30, 0.12)
	for i: int in rings + 1:
		var phi: float = PI * float(i) / float(rings)
		for j: int in radial + 1:
			var th: float = TAU * float(j % radial) / float(radial)
			var d := Vector3(sin(phi) * cos(th), cos(phi), sin(phi) * sin(th))
			var k: float = 1.0 + 0.38 * nz.get_noise_3d(d.x * 1.6, d.y * 1.6, d.z * 1.6) \
					+ 0.12 * nz.get_noise_3d(d.x * 5.0 + 9.0, d.y * 5.0, d.z * 5.0)
			var p := Vector3(d.x * sx, d.y * sy, d.z * sz) * k
			# Flat-ish base sunk into the ground; a few planar facets.
			p.y = maxf(p.y, -0.25)
			pts.append(p)
			var g: float = 0.82 + 0.3 * (nz.get_noise_3d(d.x * 6.0, d.y * 6.0 + 3.0, d.z * 6.0) * 0.5 + 0.5)
			var c: Color = stone * g
			c.a = 1.0
			var top: float = smoothstep(0.35, 0.85, d.y + 0.25 * nz.get_noise_3d(d.x * 3.0, 7.0, d.z * 3.0))
			cols.append(c.lerp(moss, top * 0.6))
	var w: int = radial + 1
	for i: int in rings:
		for j: int in radial:
			var a: int = i * w + j
			var b: int = a + 1
			var c2: int = a + w
			var e: int = c2 + 1
			# Faceted (flat) normals: reads as broken stone, not a blob.
			# Outward normals; clockwise (Godot front-face) winding seen from outside.
			var n1: Vector3 = (pts[b] - pts[a]).cross(pts[e] - pts[a]).normalized()
			var n2: Vector3 = (pts[e] - pts[a]).cross(pts[c2] - pts[a]).normalized()
			_tri(st, [pts[a], pts[e], pts[b]], [n1, n1, n1], [cols[a], cols[e], cols[b]])
			_tri(st, [pts[a], pts[c2], pts[e]], [n2, n2, n2], [cols[a], cols[c2], cols[e]])
	return st.commit()
