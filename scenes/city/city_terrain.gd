class_name CityTerrain
extends Node3D
## Heightmapped valley around the keep (origin). Central buildable area is
## kept nearly flat with a soft falloff into rolling hills; a river winds
## along the northern edge. The ground uses the shared TerrainMaterial
## (grass, worn earth, rock on slopes); worn earth is painted through vertex
## colour from a CPU paint mask (R = trampled earth / tilled soil,
## B = forest floor). The mesh is split into chunks so flattening a building
## pad or painting a yard only rebuilds the chunks it touches.

const SIZE: float = 400.0          ## metres, square, centred on origin
const RES: int = 320               ## quads per side (1.25 m)
const CHUNK_Q: int = 32            ## quads per chunk side
const FLAT_RADIUS: float = 90.0    ## metres of gently rolling farmland round the keep
const WATER_LEVEL: float = -1.25
const MASK_RES: int = 768
const MASK_EXTENT: float = 384.0   ## metres covered by the paint mask (centred)

@export var seed_value: int = 1187

var _heights: PackedFloat32Array = PackedFloat32Array()
var _raw: PackedFloat32Array = PackedFloat32Array()
var _locked: PackedByteArray = PackedByteArray()
var _step: float = SIZE / float(RES)
var _hills: FastNoiseLite
var _detail: FastNoiseLite
var _mask_img: Image
var _mask_dirty_rect: Rect2i = Rect2i()
var _material: ShaderMaterial
var _chunks: Array[MeshInstance3D] = []
var _dirty_chunks: Dictionary = {}   # chunk index -> true
var water: MeshInstance3D

func _init() -> void:
	_hills = FastNoiseLite.new()
	_hills.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_hills.frequency = 0.0085
	_hills.fractal_type = FastNoiseLite.FRACTAL_FBM
	_hills.fractal_octaves = 4
	_detail = FastNoiseLite.new()
	_detail.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_detail.frequency = 0.045
	_detail.fractal_octaves = 2

func build() -> void:
	_hills.seed = seed_value
	_detail.seed = seed_value + 17
	_generate_heights()
	_mask_img = Image.create(MASK_RES, MASK_RES, false, Image.FORMAT_RGBA8)
	_mask_img.fill(Color(0, 0, 0, 0))
	_material = TerrainMaterial.make(&"grass")
	_material.set_shader_parameter(&"use_vertex_color", 1.0)
	_material.set_shader_parameter(&"patch_amount", 0.1)
	_material.set_shader_parameter(&"macro_strength", 0.38)
	# The meadow texture is sun-bleached straw; tint it toward a grazed green.
	_material.set_shader_parameter(&"a_tint", Vector3(0.62, 0.82, 0.44))
	var n: int = RES / CHUNK_Q
	for cz: int in n:
		for cx: int in n:
			var mi: MeshInstance3D = MeshInstance3D.new()
			mi.name = "Ground_%d_%d" % [cx, cz]
			mi.material_override = _material
			add_child(mi)
			_chunks.append(mi)
			_dirty_chunks[cz * n + cx] = true
	_rebuild_dirty()
	_build_water()

# ------------------------------------------------------------------ heights
## Centre-line Z of the river at a given X (river runs east-west, north side).
static func river_z(x: float) -> float:
	return -86.0 + 11.0 * sin(x * 0.021) + 5.0 * sin(x * 0.057 + 1.3)

static func river_distance(x: float, z: float) -> float:
	return absf(z - river_z(x)) * 0.94

func _raw_height(x: float, z: float) -> float:
	var r: float = Vector2(x, z).length()
	var t: float = smoothstep(FLAT_RADIUS - 20.0, FLAT_RADIUS + 70.0, r)
	var n: float = _hills.get_noise_2d(x, z)
	var hills: float = (maxf(n, -0.35) + 0.35) * 20.0 * t
	# Surrounding ridges far out to frame the valley.
	var ridge: float = pow(maxf(r - 130.0, 0.0) / 70.0, 2.0) * 26.0
	var near: float = _detail.get_noise_2d(x, z) * lerpf(0.22, 1.2, t)
	var h: float = hills + ridge + near + 0.15
	# River valley: soften the land toward the water, then carve the channel.
	var d: float = river_distance(x, z)
	var valley: float = 1.0 - smoothstep(9.0, 42.0, d)
	h = lerpf(h, minf(h, 0.35), valley)
	var carve: float = 1.0 - smoothstep(5.0, 13.0, d)
	h = lerpf(h, WATER_LEVEL - 1.6, carve)
	return h

func _generate_heights() -> void:
	var n: int = RES + 1
	_heights.resize(n * n)
	_locked.resize(n * n)
	_locked.fill(0)
	var half: float = SIZE * 0.5
	for j: int in n:
		var z: float = -half + float(j) * _step
		for i: int in n:
			var x: float = -half + float(i) * _step
			_heights[j * n + i] = _raw_height(x, z)
	_raw = _heights.duplicate()

func height_at(x: float, z: float) -> float:
	if _heights.is_empty():
		return 0.0
	var half: float = SIZE * 0.5
	var fx: float = clampf((x + half) / _step, 0.0, float(RES) - 0.001)
	var fz: float = clampf((z + half) / _step, 0.0, float(RES) - 0.001)
	var i: int = int(fx)
	var j: int = int(fz)
	var tx: float = fx - float(i)
	var tz: float = fz - float(j)
	var n: int = RES + 1
	var a: int = j * n + i
	# Match the mesh triangulation exactly (alternating diagonals) so things
	# placed on the ground neither float nor sink between vertices.
	var h00: float = _heights[a]
	var h10: float = _heights[a + 1]
	var h01: float = _heights[a + n]
	var h11: float = _heights[a + n + 1]
	if (i + j) % 2 == 0:
		# diagonal 00 -> 11
		if tx >= tz:
			return h00 + (h10 - h00) * tx + (h11 - h10) * tz
		return h00 + (h11 - h01) * tx + (h01 - h00) * tz
	# diagonal 10 -> 01
	if tx + tz <= 1.0:
		return h00 + (h10 - h00) * tx + (h01 - h00) * tz
	return h11 + (h01 - h11) * (1.0 - tx) + (h10 - h11) * (1.0 - tz)

func normal_at(x: float, z: float) -> Vector3:
	var e: float = 0.75
	var dx: float = height_at(x + e, z) - height_at(x - e, z)
	var dz: float = height_at(x, z + e) - height_at(x, z - e)
	return Vector3(-dx, 2.0 * e, -dz).normalized()

## Rise over run (0 = flat, 1 = 45°).
func slope_at(x: float, z: float) -> float:
	var nrm: Vector3 = normal_at(x, z)
	return sqrt(maxf(1.0 - nrm.y * nrm.y, 0.0)) / maxf(nrm.y, 0.01)

func is_water(x: float, z: float) -> bool:
	return height_at(x, z) < WATER_LEVEL + 0.35

func half_size() -> float:
	return SIZE * 0.5

# ------------------------------------------------------------------ building pads
## Average natural ground height over an oriented rectangle (corners + centre).
func pad_height(c: Vector2, size: Vector2, rot_y: float) -> float:
	var ax: Vector2 = Vector2(cos(rot_y), -sin(rot_y)) * size.x * 0.5
	var az: Vector2 = Vector2(sin(rot_y), cos(rot_y)) * size.y * 0.5
	var pts: Array[Vector2] = [c, c + ax + az, c + ax - az, c - ax - az, c - ax + az]
	var s: float = 0.0
	for p: Vector2 in pts:
		s += height_at(p.x, p.y)
	return s / float(pts.size())

## Levels the ground under an oriented rectangle to `h` (plus `margin`) and
## blends back to the surrounding ground over `blend` metres. Vertices inside
## another building's pad are left alone so neighbours stay seated.
func flatten_rect(c: Vector2, size: Vector2, rot_y: float, h: float, margin: float = 0.9, blend: float = 3.0) -> void:
	var ax: Vector2 = Vector2(cos(rot_y), -sin(rot_y))
	var az: Vector2 = Vector2(sin(rot_y), cos(rot_y))
	var hs: Vector2 = size * 0.5 + Vector2(margin, margin)
	var reach: float = hs.length() + blend + _step
	var half: float = SIZE * 0.5
	var n: int = RES + 1
	var i0: int = clampi(int(floor((c.x - reach + half) / _step)), 0, RES)
	var i1: int = clampi(int(ceil((c.x + reach + half) / _step)), 0, RES)
	var j0: int = clampi(int(floor((c.y - reach + half) / _step)), 0, RES)
	var j1: int = clampi(int(ceil((c.y + reach + half) / _step)), 0, RES)
	var lock_now: Array[int] = []
	for j: int in range(j0, j1 + 1):
		for i: int in range(i0, i1 + 1):
			var idx: int = j * n + i
			if _locked[idx] == 1:
				continue
			var p: Vector2 = Vector2(-half + float(i) * _step, -half + float(j) * _step)
			var d: Vector2 = p - c
			var lx: float = absf(d.dot(ax)) - hs.x
			var lz: float = absf(d.dot(az)) - hs.y
			var outside: float = maxf(lx, lz)
			if outside <= 0.0:
				_heights[idx] = h
				lock_now.append(idx)
			elif outside < blend:
				var w: float = smoothstep(blend, 0.0, outside)
				_heights[idx] = lerpf(_heights[idx], h, w)
			else:
				continue
			_mark_vertex_dirty(i, j)
	for idx: int in lock_now:
		_locked[idx] = 1

## Lets a demolished building's pad blend again (the ground keeps its shape).
func unlock_rect(c: Vector2, size: Vector2, rot_y: float, margin: float = 0.9) -> void:
	var ax: Vector2 = Vector2(cos(rot_y), -sin(rot_y))
	var az: Vector2 = Vector2(sin(rot_y), cos(rot_y))
	var hs: Vector2 = size * 0.5 + Vector2(margin, margin)
	var reach: float = hs.length() + _step
	var half: float = SIZE * 0.5
	var n: int = RES + 1
	for j: int in range(clampi(int(floor((c.y - reach + half) / _step)), 0, RES), clampi(int(ceil((c.y + reach + half) / _step)), 0, RES) + 1):
		for i: int in range(clampi(int(floor((c.x - reach + half) / _step)), 0, RES), clampi(int(ceil((c.x + reach + half) / _step)), 0, RES) + 1):
			var p: Vector2 = Vector2(-half + float(i) * _step, -half + float(j) * _step)
			var d: Vector2 = p - c
			if absf(d.dot(ax)) <= hs.x and absf(d.dot(az)) <= hs.y:
				_locked[j * n + i] = 0

func _mark_vertex_dirty(i: int, j: int) -> void:
	var nch: int = RES / CHUNK_Q
	for dj: int in [-1, 0, 1]:
		for di: int in [-1, 0, 1]:
			var ci: int = clampi((i + di) / CHUNK_Q, 0, nch - 1)
			var cj: int = clampi((j + dj) / CHUNK_Q, 0, nch - 1)
			_dirty_chunks[cj * nch + ci] = true

# ------------------------------------------------------------------ mesh
func _rebuild_dirty() -> void:
	if _dirty_chunks.is_empty():
		return
	var nch: int = RES / CHUNK_Q
	for k: int in _dirty_chunks:
		_build_chunk(k % nch, k / nch)
	_dirty_chunks.clear()

func _build_chunk(cx: int, cz: int) -> void:
	var n: int = RES + 1
	var cn: int = CHUNK_Q + 1
	var half: float = SIZE * 0.5
	var verts: PackedVector3Array = PackedVector3Array()
	var normals: PackedVector3Array = PackedVector3Array()
	var cols: PackedColorArray = PackedColorArray()
	verts.resize(cn * cn)
	normals.resize(cn * cn)
	cols.resize(cn * cn)
	var px_per_m: float = float(MASK_RES) / MASK_EXTENT
	var mhalf: float = MASK_EXTENT * 0.5
	for lj: int in cn:
		var j: int = cz * CHUNK_Q + lj
		for li: int in cn:
			var i: int = cx * CHUNK_Q + li
			var idx: int = j * n + i
			var x: float = -half + float(i) * _step
			var z: float = -half + float(j) * _step
			var k: int = lj * cn + li
			verts[k] = Vector3(x, _heights[idx], z)
			var hl: float = _heights[j * n + maxi(i - 1, 0)]
			var hr: float = _heights[j * n + mini(i + 1, RES)]
			var hd: float = _heights[maxi(j - 1, 0) * n + i]
			var hu: float = _heights[mini(j + 1, RES) * n + i]
			normals[k] = Vector3(hl - hr, 2.0 * _step, hd - hu).normalized()
			var c: Color = Color(0, 0, 0, 1)
			if absf(x) < mhalf and absf(z) < mhalf:
				var m: Color = _mask_img.get_pixel(clampi(int((x + mhalf) * px_per_m), 0, MASK_RES - 1), clampi(int((z + mhalf) * px_per_m), 0, MASK_RES - 1))
				c.r = clampf(m.r + m.b * 0.45, 0.0, 1.0)
			cols[k] = c
	var indices: PackedInt32Array = PackedInt32Array()
	indices.resize(CHUNK_Q * CHUNK_Q * 6)
	var w: int = 0
	for lj: int in CHUNK_Q:
		for li: int in CHUNK_Q:
			var a: int = lj * cn + li
			var b: int = a + 1
			var c2: int = a + cn
			var d: int = c2 + 1
			# Alternate the diagonal (global parity, see height_at()).
			if ((cx * CHUNK_Q + li) + (cz * CHUNK_Q + lj)) % 2 == 0:
				indices[w] = a; indices[w + 1] = b; indices[w + 2] = d
				indices[w + 3] = a; indices[w + 4] = d; indices[w + 5] = c2
			else:
				indices[w] = a; indices[w + 1] = b; indices[w + 2] = c2
				indices[w + 3] = b; indices[w + 4] = d; indices[w + 5] = c2
			w += 6
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_INDEX] = indices
	var am: ArrayMesh = ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_chunks[cz * (RES / CHUNK_Q) + cx].mesh = am

func _build_water() -> void:
	water = MeshInstance3D.new()
	water.name = "River"
	var pm: PlaneMesh = PlaneMesh.new()
	pm.size = Vector2(SIZE, 70.0)
	pm.subdivide_width = 64
	pm.subdivide_depth = 8
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = load("res://scenes/city/water.gdshader") as Shader
	pm.material = mat
	water.mesh = pm
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	water.position = Vector3(0, WATER_LEVEL, river_z(0.0))
	add_child(water)

# ------------------------------------------------------------------ paint mask
func _to_px(p: Vector2) -> Vector2:
	return (p + Vector2.ONE * MASK_EXTENT * 0.5) / MASK_EXTENT * float(MASK_RES)

func _touch(lo: Vector2i, hi: Vector2i) -> void:
	var m_per_px: float = MASK_EXTENT / float(MASK_RES)
	var half: float = SIZE * 0.5
	var mh: float = MASK_EXTENT * 0.5
	var x0: float = float(lo.x) * m_per_px - mh
	var x1: float = float(hi.x + 1) * m_per_px - mh
	var z0: float = float(lo.y) * m_per_px - mh
	var z1: float = float(hi.y + 1) * m_per_px - mh
	var i0: int = clampi(int(floor((x0 + half) / _step)), 0, RES)
	var i1: int = clampi(int(ceil((x1 + half) / _step)), 0, RES)
	var j0: int = clampi(int(floor((z0 + half) / _step)), 0, RES)
	var j1: int = clampi(int(ceil((z1 + half) / _step)), 0, RES)
	var nch: int = RES / CHUNK_Q
	for cj: int in range(clampi(j0 / CHUNK_Q, 0, nch - 1), clampi(j1 / CHUNK_Q, 0, nch - 1) + 1):
		for ci: int in range(clampi(i0 / CHUNK_Q, 0, nch - 1), clampi(i1 / CHUNK_Q, 0, nch - 1) + 1):
			_dirty_chunks[cj * nch + ci] = true

## channel: 0 = trampled earth / soil, 1 = (unused, kept for callers), 2 = forest floor.
func paint_segment(a: Vector2, b: Vector2, width: float, channel: int, strength: float = 1.0) -> void:
	var pa: Vector2 = _to_px(a)
	var pb: Vector2 = _to_px(b)
	var px_per_m: float = float(MASK_RES) / MASK_EXTENT
	var rad: float = width * 0.5 * px_per_m
	var feather: float = maxf(1.5, rad * 0.6)
	var lo: Vector2i = Vector2i(int(floorf(minf(pa.x, pb.x) - rad - feather)), int(floorf(minf(pa.y, pb.y) - rad - feather)))
	var hi: Vector2i = Vector2i(int(ceilf(maxf(pa.x, pb.x) + rad + feather)), int(ceilf(maxf(pa.y, pb.y) + rad + feather)))
	lo = lo.clamp(Vector2i.ZERO, Vector2i(MASK_RES - 1, MASK_RES - 1))
	hi = hi.clamp(Vector2i.ZERO, Vector2i(MASK_RES - 1, MASK_RES - 1))
	var ab: Vector2 = pb - pa
	var len2: float = maxf(ab.length_squared(), 0.0001)
	for y: int in range(lo.y, hi.y + 1):
		for x: int in range(lo.x, hi.x + 1):
			var p: Vector2 = Vector2(float(x) + 0.5, float(y) + 0.5)
			var t: float = clampf((p - pa).dot(ab) / len2, 0.0, 1.0)
			var d: float = p.distance_to(pa + ab * t)
			var w: float = (1.0 - smoothstep(rad - feather * 0.5, rad + feather * 0.5, d)) * strength
			if w <= 0.0:
				continue
			_blend_px(x, y, channel, w)
	_touch(lo, hi)

func paint_disc(c: Vector2, radius: float, channel: int, strength: float = 1.0) -> void:
	paint_segment(c, c + Vector2(0.001, 0), radius * 2.0, channel, strength)

## Oriented rectangle (centre, size [x,z], rotation) e.g. dirt yard under a building.
func paint_rect(c: Vector2, size: Vector2, rot_y: float, channel: int, strength: float = 1.0, feather_m: float = 1.2) -> void:
	var px_per_m: float = float(MASK_RES) / MASK_EXTENT
	var feather: float = feather_m * px_per_m
	var pc: Vector2 = _to_px(c)
	var hs: Vector2 = size * 0.5 * px_per_m
	var r: float = hs.length() + feather
	var lo: Vector2i = Vector2i(int(pc.x - r), int(pc.y - r)).clamp(Vector2i.ZERO, Vector2i(MASK_RES - 1, MASK_RES - 1))
	var hi: Vector2i = Vector2i(int(pc.x + r) + 1, int(pc.y + r) + 1).clamp(Vector2i.ZERO, Vector2i(MASK_RES - 1, MASK_RES - 1))
	# Local axes: Godot rotation about +Y maps local +X to (cos, -sin) in (x, z).
	var ax: Vector2 = Vector2(cos(rot_y), -sin(rot_y))
	var az: Vector2 = Vector2(sin(rot_y), cos(rot_y))
	for y: int in range(lo.y, hi.y + 1):
		for x: int in range(lo.x, hi.x + 1):
			var d: Vector2 = Vector2(float(x) + 0.5, float(y) + 0.5) - pc
			var lx: float = absf(d.dot(ax)) - hs.x
			var lz: float = absf(d.dot(az)) - hs.y
			var outside: float = maxf(lx, lz)
			var w: float = (1.0 - smoothstep(-feather, feather, outside)) * strength
			if w > 0.0:
				_blend_px(x, y, channel, w)
	_touch(lo, hi)

func _blend_px(x: int, y: int, channel: int, w: float) -> void:
	var col: Color = _mask_img.get_pixel(x, y)
	match channel:
		0:
			col.r = maxf(col.r, w)
		1:
			col.g = maxf(col.g, w)
		_:
			col.b = maxf(col.b, w)
	_mask_img.set_pixel(x, y, col)

## Mask value (0..1) of channel at world xz.
func mask_at(x: float, z: float, channel: int) -> float:
	var p: Vector2 = _to_px(Vector2(x, z))
	var xi: int = int(p.x)
	var yi: int = int(p.y)
	if xi < 0 or yi < 0 or xi >= MASK_RES or yi >= MASK_RES:
		return 0.0
	var col: Color = _mask_img.get_pixel(xi, yi)
	return col.r if channel == 0 else (col.g if channel == 1 else col.b)

## Rebuilds the ground chunks touched by pending paints and pad flattening
## (call once after a batch of edits).
func commit_mask() -> void:
	_rebuild_dirty()
