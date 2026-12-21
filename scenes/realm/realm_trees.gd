class_name RealmTrees
extends RefCounted
## Procedural map-scale trees (no CC0 tree meshes beyond KayKit's cones ship
## with the project): layered, ragged conifers, lumpy broadleaf crowns and
## low scrub. Built once with SurfaceTool (vertex colours: trunk vs foliage,
## darker inside / lighter on top), drawn through chunked MultiMeshes with
## per-instance tint, and a cheap far LOD so the overview stays fast.

enum Kind { CONIFER, BROADLEAF, SCRUB }

static var _cache: Dictionary = {}

## lod 0 = near detail, 1 = far (a few triangles).
static func mesh(kind: Kind, variant: int, lod: int) -> ArrayMesh:
	var key: String = "%d_%d_%d" % [kind, variant, lod]
	if _cache.has(key):
		return _cache[key]
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 7919 * (int(kind) + 1) + variant * 104729
	match kind:
		Kind.CONIFER:
			_conifer(st, rng, lod)
		Kind.BROADLEAF:
			_broadleaf(st, rng, lod)
		_:
			_scrub(st, rng, lod)
	st.generate_normals()
	var m: ArrayMesh = st.commit()
	_cache[key] = m
	return m

static func material() -> ShaderMaterial:
	if _cache.has("mat"):
		return _cache["mat"]
	var m: ShaderMaterial = ShaderMaterial.new()
	m.shader = preload("res://scenes/realm/shaders/realm_tree.gdshader")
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
	_trunk(st, h * 0.4, 0.09, 5)
	var tiers: int = 3 + rng.randi_range(0, 1)
	for t: int in tiers:
		var f: float = float(t) / float(tiers)
		var base_y: float = 0.35 + f * h * 0.62
		var r: float = lerpf(0.85, 0.32, f) * rng.randf_range(0.9, 1.1)
		_cone(st, rng, base_y, h * lerpf(0.42, 0.34, f), r, 6, lerpf(0.82, 1.08, f))

## Lumpy crown: a few jittered low-poly blobs.
static func _blob(st: SurfaceTool, rng: RandomNumberGenerator, c: Vector3, r: float, shade: float, detail: int) -> void:
	var rings: int = 3 if detail == 0 else 2
	var segs: int = 6 if detail == 0 else 4
	var pts: Array[Array] = []
	for j: int in rings + 1:
		var row: Array[Vector3] = []
		var phi: float = PI * float(j) / float(rings)
		for i: int in segs:
			var th: float = TAU * float(i) / float(segs) + float(j) * 0.4
			var rr: float = r * rng.randf_range(0.82, 1.12)
			row.append(c + Vector3(sin(phi) * cos(th) * rr, cos(phi) * rr * 0.85, sin(phi) * sin(th) * rr))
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

static func _broadleaf(st: SurfaceTool, rng: RandomNumberGenerator, lod: int) -> void:
	var h: float = rng.randf_range(1.5, 2.1)
	if lod == 1:
		_blob(st, rng, Vector3(0, h + 0.4, 0), 0.95, 0.95, 1)
		return
	_trunk(st, h, 0.1, 5)
	var n: int = 3 + rng.randi_range(0, 1)
	for i: int in n:
		var a: float = TAU * float(i) / float(n) + rng.randf() * 0.8
		var off: Vector3 = Vector3(cos(a) * 0.45, rng.randf_range(-0.1, 0.35), sin(a) * 0.45) if i > 0 else Vector3(0, 0.45, 0)
		_blob(st, rng, Vector3(0, h + 0.3, 0) + off, rng.randf_range(0.55, 0.78), rng.randf_range(0.88, 1.05), 0)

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
