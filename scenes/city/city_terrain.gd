class_name CityTerrain
extends Node3D
## Heightmapped valley around the keep (origin). Central buildable area is
## kept nearly flat with a soft falloff into rolling hills; a river winds
## along the northern edge. Ground colour blends grass/dirt/rock by slope
## plus a painted mask (R = dirt path, G = cobble, B = forest floor).
## Uses res://assets/textures/terrain/* when present, else procedural noise.

const SIZE: float = 400.0          ## metres, square, centred on origin
const RES: int = 256               ## quads per side
const FLAT_RADIUS: float = 50.0    ## metres of nearly flat land round the keep
const WATER_LEVEL: float = -1.25
const MASK_RES: int = 512
const MASK_EXTENT: float = 256.0   ## metres covered by the paint mask (centred)
const TEX_DIR: String = "res://assets/textures/terrain/"

@export var seed_value: int = 1187

var _heights: PackedFloat32Array = PackedFloat32Array()
var _step: float = SIZE / float(RES)
var _hills: FastNoiseLite
var _detail: FastNoiseLite
var _mask_img: Image
var _mask_tex: ImageTexture
var _mask_dirty: bool = false
var _material: ShaderMaterial
var mesh_instance: MeshInstance3D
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
	_mask_tex = ImageTexture.create_from_image(_mask_img)
	_build_mesh()
	_build_water()

# ------------------------------------------------------------------ heights
## Centre-line Z of the river at a given X (river runs east-west, north side).
static func river_z(x: float) -> float:
	return -78.0 + 11.0 * sin(x * 0.021) + 5.0 * sin(x * 0.057 + 1.3)

static func river_distance(x: float, z: float) -> float:
	return absf(z - river_z(x)) * 0.94

func _raw_height(x: float, z: float) -> float:
	var r: float = Vector2(x, z).length()
	var t: float = smoothstep(FLAT_RADIUS - 6.0, FLAT_RADIUS + 50.0, r)
	var n: float = _hills.get_noise_2d(x, z)
	var hills: float = (maxf(n, -0.35) + 0.35) * 22.0 * t
	# Surrounding ridges far out to frame the valley.
	var ridge: float = pow(maxf(r - 120.0, 0.0) / 80.0, 2.0) * 26.0
	var near: float = _detail.get_noise_2d(x, z) * lerpf(0.18, 1.2, t)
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
	var half: float = SIZE * 0.5
	for j: int in n:
		var z: float = -half + float(j) * _step
		for i: int in n:
			var x: float = -half + float(i) * _step
			_heights[j * n + i] = _raw_height(x, z)

func height_at(x: float, z: float) -> float:
	var half: float = SIZE * 0.5
	var fx: float = clampf((x + half) / _step, 0.0, float(RES) - 0.001)
	var fz: float = clampf((z + half) / _step, 0.0, float(RES) - 0.001)
	var i: int = int(fx)
	var j: int = int(fz)
	var tx: float = fx - float(i)
	var tz: float = fz - float(j)
	var n: int = RES + 1
	if _heights.is_empty():
		return 0.0
	var h00: float = _heights[j * n + i]
	var h10: float = _heights[j * n + i + 1]
	var h01: float = _heights[(j + 1) * n + i]
	var h11: float = _heights[(j + 1) * n + i + 1]
	return lerpf(lerpf(h00, h10, tx), lerpf(h01, h11, tx), tz)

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

# ------------------------------------------------------------------ mesh
func _build_mesh() -> void:
	var n: int = RES + 1
	var half: float = SIZE * 0.5
	var verts: PackedVector3Array = PackedVector3Array()
	var normals: PackedVector3Array = PackedVector3Array()
	var uvs: PackedVector2Array = PackedVector2Array()
	verts.resize(n * n)
	normals.resize(n * n)
	uvs.resize(n * n)
	for j: int in n:
		for i: int in n:
			var idx: int = j * n + i
			var x: float = -half + float(i) * _step
			var z: float = -half + float(j) * _step
			verts[idx] = Vector3(x, _heights[idx], z)
			var hl: float = _heights[j * n + maxi(i - 1, 0)]
			var hr: float = _heights[j * n + mini(i + 1, RES)]
			var hd: float = _heights[maxi(j - 1, 0) * n + i]
			var hu: float = _heights[mini(j + 1, RES) * n + i]
			normals[idx] = Vector3(hl - hr, 2.0 * _step, hd - hu).normalized()
			uvs[idx] = Vector2(x, z)
	var indices: PackedInt32Array = PackedInt32Array()
	indices.resize(RES * RES * 6)
	var k: int = 0
	for j: int in RES:
		for i: int in RES:
			var a: int = j * n + i
			var b: int = a + 1
			var c: int = a + n
			var d: int = c + 1
			# Alternate the diagonal for a less regular look.
			if (i + j) % 2 == 0:
				indices[k] = a; indices[k + 1] = b; indices[k + 2] = d
				indices[k + 3] = a; indices[k + 4] = d; indices[k + 5] = c
			else:
				indices[k] = a; indices[k + 1] = b; indices[k + 2] = c
				indices[k + 3] = b; indices[k + 4] = d; indices[k + 5] = c
			k += 6
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var am: ArrayMesh = ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_material = ShaderMaterial.new()
	_material.shader = load("res://scenes/city/terrain.gdshader") as Shader
	_material.set_shader_parameter(&"mask_tex", _mask_tex)
	_material.set_shader_parameter(&"mask_extent", MASK_EXTENT)
	_material.set_shader_parameter(&"water_level", WATER_LEVEL)
	_apply_textures()
	am.surface_set_material(0, _material)
	mesh_instance = MeshInstance3D.new()
	mesh_instance.name = "TerrainMesh"
	mesh_instance.mesh = am
	add_child(mesh_instance)

func _apply_textures() -> void:
	var layers: Array[String] = ["grass", "dirt", "rock", "forest", "cobble"]
	var have_all: bool = true
	for l: String in layers:
		var p: String = TEX_DIR + l + "_albedo.jpg"
		if not ResourceLoader.exists(p):
			have_all = false
			continue
		_material.set_shader_parameter(StringName(l + "_albedo"), load(p) as Texture2D)
		for kind: String in ["normal", "rough"]:
			var q: String = TEX_DIR + l + "_" + kind + ".jpg"
			if ResourceLoader.exists(q):
				_material.set_shader_parameter(StringName(l + "_" + kind), load(q) as Texture2D)
	_material.set_shader_parameter(&"use_textures", have_all)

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

## channel: 0 = dirt path, 1 = cobble, 2 = forest floor.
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
	_mask_dirty = true

func paint_disc(c: Vector2, radius: float, channel: int, strength: float = 1.0) -> void:
	paint_segment(c, c + Vector2(0.001, 0), radius * 2.0, channel, strength)

## Oriented rectangle (centre, size [x,z], rotation) e.g. dirt yard under a building.
func paint_rect(c: Vector2, size: Vector2, rot_y: float, channel: int, strength: float = 1.0) -> void:
	var px_per_m: float = float(MASK_RES) / MASK_EXTENT
	var feather: float = 1.2 * px_per_m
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
	_mask_dirty = true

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

## Path mask value (0..1) of channel at world xz.
func mask_at(x: float, z: float, channel: int) -> float:
	var p: Vector2 = _to_px(Vector2(x, z))
	var xi: int = int(p.x)
	var yi: int = int(p.y)
	if xi < 0 or yi < 0 or xi >= MASK_RES or yi >= MASK_RES:
		return 0.0
	var col: Color = _mask_img.get_pixel(xi, yi)
	return col.r if channel == 0 else (col.g if channel == 1 else col.b)

## Uploads pending mask strokes to the GPU (call once after a batch of paints).
func commit_mask() -> void:
	if _mask_dirty:
		_mask_tex.update(_mask_img)
		_mask_dirty = false
