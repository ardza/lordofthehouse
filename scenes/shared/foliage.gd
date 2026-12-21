class_name Foliage
extends RefCounted
## Procedural trees and rocks for any outdoor scene (battle, realm map, city
## outskirts). No downloaded assets: every mesh is built here from noise, so
## there is nothing to license. Meshes are in metres, origin at the base, and
## cached per variant, so MultiMesh many instances of a few variants.
##   Foliage.pine(v)       ~10 m conifer: layered, drooping, irregular tiers
##   Foliage.broadleaf(v)  ~8 m deciduous: trunk + clustered lumpy canopy
##   Foliage.rock(v)       ~1 m boulder: noise-displaced, flattened, mossy top
##   Foliage.material()    shared vertex-colour material (use as override)
## v = 0..VARIANTS-1. Colours live in vertex colours, so one material serves all.

const VARIANTS: int = 3

static var _cache: Dictionary = {}
static var _mat: StandardMaterial3D

static func material() -> StandardMaterial3D:
	if _mat == null:
		_mat = StandardMaterial3D.new()
		_mat.vertex_color_use_as_albedo = true
		_mat.roughness = 0.92
		_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_mat.diffuse_mode = BaseMaterial3D.DIFFUSE_BURLEY
	return _mat

static func pine(v: int) -> ArrayMesh:
	var key: String = "pine%d" % v
	if not _cache.has(key):
		_cache[key] = _build_pine(v)
	return _cache[key] as ArrayMesh

static func broadleaf(v: int) -> ArrayMesh:
	var key: String = "broad%d" % v
	if not _cache.has(key):
		_cache[key] = _build_broadleaf(v)
	return _cache[key] as ArrayMesh

static func rock(v: int) -> ArrayMesh:
	var key: String = "rock%d" % v
	if not _cache.has(key):
		_cache[key] = _build_rock(v)
	return _cache[key] as ArrayMesh

static func _noise(seed_value: int, freq: float) -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.seed = seed_value
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = freq
	n.fractal_octaves = 3
	return n

static func _rng(seed_value: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = seed_value
	return r

# ------------------------------------------------------------------ trunk

static func _trunk(st: SurfaceTool, h: float, r0: float, r1: float, segs: int, col: Color, rng: RandomNumberGenerator) -> void:
	var lean := Vector3(rng.randf_range(-0.12, 0.12), 0.0, rng.randf_range(-0.12, 0.12))
	for i: int in segs:
		var a0: float = TAU * float(i) / float(segs)
		var a1: float = TAU * float(i + 1) / float(segs)
		var b0 := Vector3(cos(a0) * r0, -0.3, sin(a0) * r0)
		var b1 := Vector3(cos(a1) * r0, -0.3, sin(a1) * r0)
		var t0 := Vector3(cos(a0) * r1, h, sin(a0) * r1) + lean * h
		var t1 := Vector3(cos(a1) * r1, h, sin(a1) * r1) + lean * h
		var n0 := Vector3(cos(a0), 0.0, sin(a0))
		var n1 := Vector3(cos(a1), 0.0, sin(a1))
		var dark: Color = col.darkened(0.25)
		_tri(st, [b0, t0, t1], [n0, n0, n1], [dark, col, col])
		_tri(st, [b0, t1, b1], [n0, n1, n1], [dark, col, dark])

static func _tri(st: SurfaceTool, p: Array[Vector3], n: Array[Vector3], c: Array[Color]) -> void:
	for k: int in 3:
		st.set_color(c[k])
		st.set_normal(n[k])
		st.add_vertex(p[k])

# ------------------------------------------------------------------ pine

static func _build_pine(v: int) -> ArrayMesh:
	var rng: RandomNumberGenerator = _rng(9100 + v * 31)
	var nz: FastNoiseLite = _noise(400 + v, 0.9)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h: float = rng.randf_range(9.5, 12.5)
	var bark := Color(0.23, 0.17, 0.12)
	_trunk(st, h * 0.55, 0.28, 0.12, 7, bark, rng)
	# Needle colours: deep blue-green, each variant a little different.
	var hue_shift: float = [0.0, 0.025, -0.02][v % 3]
	var deep := Color.from_hsv(0.36 + hue_shift, 0.55, 0.20)
	var tip := Color.from_hsv(0.30 + hue_shift, 0.52, 0.47)
	var tiers: int = 6 + v % 2
	var base_y: float = h * 0.16
	for t: int in tiers:
		var f: float = float(t) / float(tiers - 1)          # 0 bottom .. 1 top
		var y0: float = lerpf(base_y, h * 0.86, pow(f, 0.85))
		var radius: float = lerpf(2.7, 0.55, f) * rng.randf_range(0.88, 1.1)
		var th: float = lerpf(2.6, 1.6, f)                   # tier height
		var segs: int = 11 if f < 0.5 else 8
		var off := Vector3(rng.randf_range(-0.15, 0.15), 0.0, rng.randf_range(-0.15, 0.15))
		var apex := Vector3(0.0, y0 + th, 0.0) + off * 0.5
		var rot: float = rng.randf_range(0.0, TAU)
		var outer: Array[Vector3] = []
		var inner: Array[Vector3] = []
		for i: int in segs + 1:
			var a: float = rot + TAU * float(i % segs) / float(segs)
			var j: float = 0.78 + 0.44 * (nz.get_noise_2d(float(t) * 13.0 + cos(a) * 2.0, sin(a) * 2.0) * 0.5 + 0.5)
			var r: float = radius * j
			var droop: float = 0.45 + 0.4 * j
			outer.append(Vector3(cos(a) * r, y0 - droop, sin(a) * r) + off)
			inner.append(Vector3(cos(a) * r * 0.45, y0 + th * 0.42, sin(a) * r * 0.45) + off)
		for i: int in segs:
			var c_in: Color = deep.lerp(tip, 0.35 + 0.25 * f)
			var c_out: Color = deep.lerp(tip, 0.75 + 0.25 * rng.randf())
			# Normals point out and up from the trunk: soft, rounded light.
			var n_ap := Vector3.UP
			var n_i0: Vector3 = (Vector3(inner[i].x, 0.0, inner[i].z).normalized() + Vector3.UP * 0.9).normalized()
			var n_i1: Vector3 = (Vector3(inner[i + 1].x, 0.0, inner[i + 1].z).normalized() + Vector3.UP * 0.9).normalized()
			var n_o0: Vector3 = (Vector3(outer[i].x, 0.0, outer[i].z).normalized() + Vector3.UP * 0.35).normalized()
			var n_o1: Vector3 = (Vector3(outer[i + 1].x, 0.0, outer[i + 1].z).normalized() + Vector3.UP * 0.35).normalized()
			_tri(st, [apex, inner[i + 1], inner[i]], [n_ap, n_i1, n_i0], [c_in, c_in, c_in])
			_tri(st, [inner[i], inner[i + 1], outer[i + 1]], [n_i0, n_i1, n_o1], [c_in, c_in, c_out])
			_tri(st, [inner[i], outer[i + 1], outer[i]], [n_i0, n_o1, n_o0], [c_in, c_out, c_out])
			# Underside skirt (dark) so the tier reads solid from below.
			var under := Vector3(0.0, y0 + th * 0.1, 0.0) + off
			var c_dk: Color = deep.darkened(0.35)
			_tri(st, [under, outer[i], outer[i + 1]], [Vector3.DOWN, n_o0, n_o1], [c_dk, c_dk, c_dk])
	return st.commit()

# ------------------------------------------------------------------ broadleaf

static func _blob(st: SurfaceTool, center: Vector3, radius: Vector3, nz: FastNoiseLite, seed_off: float,
		c_low: Color, c_high: Color, canopy_c: Vector3, rings: int = 6, radial: int = 10) -> void:
	# Lumpy sphere: displaced lat/long grid, normals from the canopy centre
	# (so a cluster of blobs shades like one soft crown).
	var pts: Array[Vector3] = []
	var nrm: Array[Vector3] = []
	var cols: Array[Color] = []
	for i: int in rings + 1:
		var phi: float = PI * float(i) / float(rings)
		for j: int in radial + 1:
			var th: float = TAU * float(j % radial) / float(radial)
			var d := Vector3(sin(phi) * cos(th), cos(phi), sin(phi) * sin(th))
			var k: float = 1.0 + 0.32 * nz.get_noise_3d(d.x * 2.2 + seed_off, d.y * 2.2, d.z * 2.2)
			var p: Vector3 = center + d * radius * k
			pts.append(p)
			nrm.append(((p - canopy_c).normalized() * 0.7 + d * 0.3).normalized())
			var up: float = clampf(d.y * 0.5 + 0.5, 0.0, 1.0)
			cols.append(c_low.lerp(c_high, up * (0.75 + 0.25 * k)))
	var w: int = radial + 1
	for i: int in rings:
		for j: int in radial:
			var a: int = i * w + j
			var b: int = a + 1
			var c: int = a + w
			var e: int = c + 1
			_tri(st, [pts[a], pts[b], pts[e]], [nrm[a], nrm[b], nrm[e]], [cols[a], cols[b], cols[e]])
			_tri(st, [pts[a], pts[e], pts[c]], [nrm[a], nrm[e], nrm[c]], [cols[a], cols[e], cols[c]])

static func _build_broadleaf(v: int) -> ArrayMesh:
	var rng: RandomNumberGenerator = _rng(7300 + v * 57)
	var nz: FastNoiseLite = _noise(700 + v, 0.8)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h: float = rng.randf_range(7.0, 9.0)
	_trunk(st, h * 0.62, 0.32, 0.18, 7, Color(0.27, 0.21, 0.15), rng)
	var hue_shift: float = [0.0, -0.03, 0.02][v % 3]
	var low := Color.from_hsv(0.25 + hue_shift, 0.66, 0.26)
	var high := Color.from_hsv(0.21 + hue_shift, 0.62, 0.62)
	var crown_c := Vector3(0.0, h * 0.68, 0.0)
	var n: int = 6 + v
	for k: int in n:
		var a: float = TAU * float(k) / float(n) + rng.randf_range(-0.3, 0.3)
		var rr: float = rng.randf_range(1.1, 2.1)
		var c := crown_c + Vector3(cos(a) * rr, rng.randf_range(-0.9, 1.3), sin(a) * rr)
		var s: float = rng.randf_range(1.5, 2.3)
		_blob(st, c, Vector3(s, s * 0.82, s), nz, float(k) * 7.1, low, high, crown_c)
	_blob(st, crown_c + Vector3(0.0, 1.5, 0.0), Vector3(2.2, 1.8, 2.2), nz, 99.0, low, high, crown_c)
	return st.commit()

# ------------------------------------------------------------------ rock

static func _build_rock(v: int) -> ArrayMesh:
	var rng: RandomNumberGenerator = _rng(5100 + v * 17)
	var nz: FastNoiseLite = _noise(500 + v, 1.1)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings: int = 7
	var radial: int = 12
	var sx: float = rng.randf_range(0.9, 1.3)
	var sz: float = rng.randf_range(0.7, 1.1)
	var sy: float = rng.randf_range(0.45, 0.7)
	var pts: Array[Vector3] = []
	var cols: Array[Color] = []
	var stone := Color(0.42, 0.40, 0.36).lerp(Color(0.46, 0.40, 0.32), float(v) / 2.0)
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
			var n1: Vector3 = (pts[e] - pts[a]).cross(pts[b] - pts[a]).normalized()
			var n2: Vector3 = (pts[c2] - pts[a]).cross(pts[e] - pts[a]).normalized()
			_tri(st, [pts[a], pts[b], pts[e]], [n1, n1, n1], [cols[a], cols[b], cols[e]])
			_tri(st, [pts[a], pts[e], pts[c2]], [n2, n2, n2], [cols[a], cols[e], cols[c2]])
	return st.commit()
