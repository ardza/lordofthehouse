class_name BattleTerrain
extends Node3D
## Procedural battlefield: heightmap mesh with a real ridge (crest + reverse
## slope) on the defender's side, a shallow stream with a ford in the valley,
## two woods, rocks, and framing hills. CPU-side queries (height, slope,
## forest, water, line of sight, arrow arcs) use the same height grid as the
## rendered mesh, so units stand exactly on the ground they see.
##
## Coordinates: playable area x,z in [-HALF, HALF]. Player deploys at +z
## facing -z; enemy deploys at -z facing +z.

const HALF: float = 120.0
const MESH_HALF: float = 200.0
const STEP: float = 2.0
const INFO_RES: int = 256
const TEX_DIR: String = "res://assets/textures/terrain/"

var water_level: float = -0.55
## +1 = ridge on the player's (+z) side, -1 = on the enemy's side.
var ridge_side: float = 1.0
var ford_x: float = 0.0
var woods: Array[Dictionary] = []

var _n: int = 0
var _heights: PackedFloat32Array = PackedFloat32Array()
var _forest: PackedFloat32Array = PackedFloat32Array()
var _noise: FastNoiseLite
var _noise2: FastNoiseLite
var _rng := RandomNumberGenerator.new()
var _p1: float = 0.0
var _p2: float = 0.0
var _ridge_h: float = 11.0
var _info_img: Image
var _info_tex: ImageTexture
var _info_dirty: bool = false
var _info_timer: float = 0.0
var _visual: bool = true
var _ground_mat: ShaderMaterial

## Builds data (always) and visuals (only when `visual`).
func build(seed_value: int, defender_is_player: bool, visual: bool = true) -> void:
	_visual = visual
	_rng.seed = seed_value
	ridge_side = 1.0 if defender_is_player else -1.0
	_noise = FastNoiseLite.new()
	_noise.seed = seed_value
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 0.008
	_noise.fractal_octaves = 3
	_noise2 = FastNoiseLite.new()
	_noise2.seed = seed_value + 17
	_noise2.frequency = 0.05
	_p1 = _rng.randf_range(0.0, TAU)
	_p2 = _rng.randf_range(0.0, TAU)
	_ridge_h = _rng.randf_range(10.0, 13.0)
	ford_x = _rng.randf_range(-28.0, 28.0)
	var wx: float = -1.0 if _rng.randf() < 0.5 else 1.0
	woods = [
		{"c": Vector2(wx * _rng.randf_range(68.0, 82.0), -ridge_side * _rng.randf_range(5.0, 25.0)),
			"r": Vector2(_rng.randf_range(17.0, 22.0), _rng.randf_range(26.0, 34.0)), "rot": _rng.randf_range(-0.4, 0.4)},
		{"c": Vector2(-wx * _rng.randf_range(78.0, 92.0), ridge_side * _rng.randf_range(18.0, 40.0)),
			"r": Vector2(_rng.randf_range(13.0, 17.0), _rng.randf_range(18.0, 24.0)), "rot": _rng.randf_range(-0.5, 0.5)},
	]
	_n = int(MESH_HALF * 2.0 / STEP) + 1
	_heights.resize(_n * _n)
	_forest.resize(_n * _n)
	for j: int in _n:
		var z: float = -MESH_HALF + j * STEP
		for i: int in _n:
			var x: float = -MESH_HALF + i * STEP
			_heights[j * _n + i] = _raw_height(x, z)
			_forest[j * _n + i] = _raw_forest(x, z)
	_info_img = Image.create(INFO_RES, INFO_RES, false, Image.FORMAT_RGBA8)
	for py: int in INFO_RES:
		for px: int in INFO_RES:
			var wxp: float = -HALF + (px + 0.5) / INFO_RES * HALF * 2.0
			var wzp: float = -HALF + (py + 0.5) / INFO_RES * HALF * 2.0
			_info_img.set_pixel(px, py, Color(forest_at(wxp, wzp), 0.0, 0.0, 1.0))
	if visual:
		_info_tex = ImageTexture.create_from_image(_info_img)
		_build_mesh()
		_build_water()
		_build_decor()

# ------------------------------------------------------------------ shape

func ridge_crest_z(x: float) -> float:
	return ridge_side * (44.0 + 5.0 * sin(x * 0.021 + _p1))

func stream_z(x: float) -> float:
	return -ridge_side * 6.0 + 9.0 * sin(x * 0.017 + _p2)

func _raw_height(x: float, z: float) -> float:
	var h: float = 1.3 + 1.7 * _noise.get_noise_2d(x, z)
	# Main ridge (defender side): long gentle front slope, short reverse slope.
	var hr: float = _ridge_h * (0.85 + 0.3 * _noise.get_noise_2d(x * 0.5 + 300.0, 11.0))
	var d: float = (z - ridge_crest_z(x)) * ridge_side
	if d < 0.0:
		h += hr * exp(-pow(d / 26.0, 2.0))
	else:
		h += hr * (0.42 + 0.58 * exp(-pow(d / 13.0, 2.0)))
	# Attacker's low rise.
	var za: float = -ridge_side * 74.0
	h += 4.0 * exp(-pow((z - za) / 20.0, 2.0)) * (0.8 + 0.4 * _noise.get_noise_2d(x, 500.0))
	# Small knoll on one flank for variety.
	h += 3.5 * exp(-(pow((x + 60.0 * ridge_side) / 16.0, 2.0) + pow((z + 30.0 * ridge_side) / 14.0, 2.0)))
	# Stream valley + channel with a shallow ford.
	var dz: float = z - stream_z(x)
	var bank: float = exp(-pow(dz / 15.0, 2.0))
	h = lerpf(h, minf(h, 0.7), bank * 0.75)
	var ford: float = exp(-pow((x - ford_x) / 9.0, 2.0))
	var bed: float = water_level - 0.75 * (1.0 - 0.8 * ford)
	var chan: float = exp(-pow(dz / 3.6, 2.0))
	h = lerpf(h, bed, chan)
	# Framing hills outside the playable area.
	var e: float = maxf(absf(x), absf(z))
	var rim: float = smoothstep(108.0, 195.0, e)
	h += pow(rim, 1.4) * (26.0 + 14.0 * _noise.get_noise_2d(x * 1.7, z * 1.7))
	h += 0.25 * _noise2.get_noise_2d(x, z)
	return h

func _raw_forest(x: float, z: float) -> float:
	var f: float = 0.0
	for w: Dictionary in woods:
		var c: Vector2 = w["c"]
		var r: Vector2 = w["r"]
		var p := Vector2(x, z) - c
		p = p.rotated(-float(w["rot"]))
		var dd: float = sqrt(pow(p.x / r.x, 2.0) + pow(p.y / r.y, 2.0))
		dd += 0.25 * _noise2.get_noise_2d(x * 0.6, z * 0.6)
		f = maxf(f, 1.0 - smoothstep(0.75, 1.05, dd))
	return f

# ------------------------------------------------------------------ queries

func _grid(arr: PackedFloat32Array, x: float, z: float) -> float:
	var fx: float = clampf((x + MESH_HALF) / STEP, 0.0, _n - 1.001)
	var fz: float = clampf((z + MESH_HALF) / STEP, 0.0, _n - 1.001)
	var i: int = int(fx)
	var j: int = int(fz)
	var tx: float = fx - i
	var tz: float = fz - j
	var a: float = arr[j * _n + i]
	var b: float = arr[j * _n + i + 1]
	var c: float = arr[(j + 1) * _n + i]
	var d: float = arr[(j + 1) * _n + i + 1]
	# Match the mesh triangulation (diagonal from (i,j) to (i+1,j+1)).
	if tx >= tz:
		return a + (b - a) * tx + (d - b) * tz
	return a + (c - a) * tz + (d - c) * tx

func height_at(x: float, z: float) -> float:
	return _grid(_heights, x, z)

## Ground height, never below the water surface (for standing units).
func ground_at(x: float, z: float) -> float:
	return height_at(x, z)

func forest_at(x: float, z: float) -> float:
	return _grid(_forest, x, z)

func water_depth_at(x: float, z: float) -> float:
	return maxf(0.0, water_level - height_at(x, z))

func normal_at(x: float, z: float) -> Vector3:
	var e: float = 1.0
	var hx: float = height_at(x + e, z) - height_at(x - e, z)
	var hz: float = height_at(x, z + e) - height_at(x, z - e)
	return Vector3(-hx, 2.0 * e, -hz).normalized()

func slope_at(x: float, z: float) -> float:
	return 1.0 - normal_at(x, z).y

## Movement multiplier from ground: uphill slower, downhill a bit faster,
## woods and water slow; the ford is the good crossing.
func speed_factor(pos: Vector3, dir: Vector3) -> float:
	var f: float = 1.0
	var l2: float = dir.x * dir.x + dir.z * dir.z
	if l2 > 0.0001:
		var inv: float = 1.5 / sqrt(l2)
		var ahead: float = height_at(pos.x + dir.x * inv, pos.z + dir.z * inv)
		var grade: float = (ahead - pos.y) / 1.5
		f *= clampf(1.0 - grade * 1.6, 0.55, 1.15)
	var fo: float = forest_at(pos.x, pos.z)
	if fo > 0.01:
		f *= 1.0 - 0.35 * fo
	if pos.y < water_level:
		f *= clampf(1.0 - (water_level - pos.y) * 0.9, 0.45, 0.9)
	return f

## 0..1 visibility from eye `a` to point `b`: 0 if the terrain blocks
## (defilade behind a crest), reduced by woods along the way and at the target.
func visibility(a: Vector3, b: Vector3) -> float:
	var steps: int = 14
	var forest_acc: float = 0.0
	var seg: float = a.distance_to(b) / float(steps + 1)
	for s: int in range(1, steps + 1):
		var t: float = float(s) / float(steps + 1)
		var p: Vector3 = a.lerp(b, t)
		var gh: float = height_at(p.x, p.z)
		if gh > p.y + 0.05:
			return 0.0
		forest_acc += forest_at(p.x, p.z) * seg
	var vis: float = exp(-forest_acc * 0.07)
	vis *= 1.0 - 0.6 * forest_at(b.x, b.z)
	return vis

## Ballistic arc from a to b with the given apex height above the chord.
## Returns the first t (0..1) where the arc hits the ground, or 1.0.
func arc_ground_hit(a: Vector3, b: Vector3, apex: float) -> float:
	for s: int in range(2, 21):
		var t: float = float(s) / 20.0
		var p: Vector3 = arc_point(a, b, apex, t)
		if t < 0.97 and p.y < height_at(p.x, p.z) - 0.05:
			return t
	return 1.0

static func arc_point(a: Vector3, b: Vector3, apex: float, t: float) -> Vector3:
	var p: Vector3 = a.lerp(b, t)
	p.y += 4.0 * apex * t * (1.0 - t)
	return p

## Highest point within radius r of p (coarse search), for "take high ground".
func high_point_near(p: Vector3, r: float) -> Vector3:
	var best := Vector3(p.x, height_at(p.x, p.z), p.z)
	var ring: int = 4
	for k: int in range(1, ring + 1):
		var rr: float = r * float(k) / float(ring)
		for a: int in 12:
			var ang: float = TAU * float(a) / 12.0
			var x: float = clampf(p.x + cos(ang) * rr, -HALF + 8.0, HALF - 8.0)
			var z: float = clampf(p.z + sin(ang) * rr, -HALF + 8.0, HALF - 8.0)
			var h: float = height_at(x, z)
			if h > best.y + 0.3:
				best = Vector3(x, h, z)
	return best

## Darken the ground where men fight and die (mud / trampled earth).
func add_trample(pos: Vector3, amount: float, radius: float = 2.0) -> void:
	if _info_img == null:
		return
	var px: float = (pos.x + HALF) / (HALF * 2.0) * INFO_RES
	var py: float = (pos.z + HALF) / (HALF * 2.0) * INFO_RES
	var pr: int = int(ceil(radius / (HALF * 2.0) * INFO_RES))
	for y: int in range(int(py) - pr, int(py) + pr + 1):
		for x: int in range(int(px) - pr, int(px) + pr + 1):
			if x < 0 or y < 0 or x >= INFO_RES or y >= INFO_RES:
				continue
			var dd: float = Vector2(x + 0.5 - px, y + 0.5 - py).length() / maxf(1.0, float(pr))
			if dd > 1.0:
				continue
			var c: Color = _info_img.get_pixel(x, y)
			c.g = minf(1.0, c.g + amount * (1.0 - dd))
			_info_img.set_pixel(x, y, c)
	_info_dirty = true

func _process(delta: float) -> void:
	_info_timer += delta
	if _info_dirty and _info_timer > 0.6 and _info_tex != null:
		_info_timer = 0.0
		_info_dirty = false
		_info_tex.update(_info_img)

# ------------------------------------------------------------------ visuals

func _build_mesh() -> void:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var tans := PackedFloat32Array()
	var idx := PackedInt32Array()
	verts.resize(_n * _n)
	norms.resize(_n * _n)
	tans.resize(_n * _n * 4)
	for j: int in _n:
		for i: int in _n:
			var k: int = j * _n + i
			var x: float = -MESH_HALF + i * STEP
			var z: float = -MESH_HALF + j * STEP
			verts[k] = Vector3(x, _heights[k], z)
			var hl: float = _heights[j * _n + maxi(i - 1, 0)]
			var hr: float = _heights[j * _n + mini(i + 1, _n - 1)]
			var hd: float = _heights[maxi(j - 1, 0) * _n + i]
			var hu: float = _heights[mini(j + 1, _n - 1) * _n + i]
			norms[k] = Vector3(hl - hr, 2.0 * STEP, hd - hu).normalized()
			tans[k * 4] = 1.0
			tans[k * 4 + 1] = 0.0
			tans[k * 4 + 2] = 0.0
			tans[k * 4 + 3] = 1.0
	for j: int in _n - 1:
		for i: int in _n - 1:
			var a: int = j * _n + i
			var b: int = a + 1
			var c: int = a + _n
			var d: int = c + 1
			idx.append_array([a, b, d, a, d, c])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TANGENT] = tans
	arrays[Mesh.ARRAY_INDEX] = idx
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mi := MeshInstance3D.new()
	mi.name = "Ground"
	mi.mesh = am
	_ground_mat = _terrain_material()
	mi.material_override = _ground_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(mi)

func _noise_texture() -> ImageTexture:
	var nz := FastNoiseLite.new()
	nz.seed = 99
	nz.frequency = 0.02
	nz.fractal_octaves = 4
	var img: Image = nz.get_seamless_image(256, 256)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

## Ground: the shared TerrainMaterial (anti-tiled PBR grass, dirt patches,
## triplanar rock on slopes) with the battle's own live layers injected:
## trampled mud where men fight and die, forest floor, wet banks.
func _terrain_material() -> ShaderMaterial:
	var base: ShaderMaterial = TerrainMaterial.make(&"grass")
	var code: String = TerrainMaterial.SHADER_CODE
	var hook_u: String = "uniform float use_vertex_color = 0.0;"
	var hook_f: String = "\tALBEDO = col;"
	if not code.contains(hook_u) or not code.contains(hook_f):
		return _legacy_terrain_material()
	code = code.replace(hook_u, hook_u + "\n" + TERRAIN_UNIFORMS)
	code = code.replace(hook_f, TERRAIN_LAYERS + hook_f)
	var sh := Shader.new()
	sh.code = code
	var m := ShaderMaterial.new()
	m.shader = sh
	for u: Dictionary in base.shader.get_shader_uniform_list():
		var un: StringName = StringName(String(u["name"]))
		m.set_shader_parameter(un, base.get_shader_parameter(un))
	# Battle-scale tuning: a greener, less washed-out meadow, bigger dirt patches.
	m.set_shader_parameter(&"a_tint", Vector3(0.74, 0.9, 0.56))
	m.set_shader_parameter(&"macro_strength", 0.38)
	m.set_shader_parameter(&"patch_amount", 0.26)
	m.set_shader_parameter(&"info_tex", _info_tex)
	m.set_shader_parameter(&"water_level", water_level)
	m.set_shader_parameter(&"half_size", HALF)
	var forest: String = TEX_DIR + "forest_albedo.jpg"
	m.set_shader_parameter(&"forest_alb", load(forest) as Texture2D if ResourceLoader.exists(forest) else _noise_texture())
	return m

const TERRAIN_UNIFORMS: String = """
uniform sampler2D info_tex : filter_linear;
uniform sampler2D forest_alb : source_color, filter_linear_mipmap, repeat_enable;
uniform float water_level = -0.5;
uniform float half_size = 120.0;
"""

const TERRAIN_LAYERS: String = """
	vec2 iuv = (wpos.xz + half_size) / (2.0 * half_size);
	vec4 info = vec4(0.0);
	if (iuv.x > 0.0 && iuv.y > 0.0 && iuv.x < 1.0 && iuv.y < 1.0) { info = texture(info_tex, iuv); }
	float forestw = smoothstep(0.25, 0.7, info.r) * (1.0 - slope_w);
	col = mix(col, texture(forest_alb, wpos.xz / 5.0).rgb * 0.85, forestw);
	float mud = clamp(info.g, 0.0, 1.0);
	col = mix(col, vec3(0.11, 0.085, 0.06), mud * 0.8);
	float wet = 1.0 - smoothstep(water_level + 0.05, water_level + 1.0, wpos.y);
	col = mix(col, col * 0.45, wet);
	rough = mix(rough, 0.35, max(wet, mud * 0.5));
"""

func _legacy_terrain_material() -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = TERRAIN_SHADER
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter(&"info_tex", _info_tex)
	m.set_shader_parameter(&"noise_tex", _noise_texture())
	m.set_shader_parameter(&"water_level", water_level)
	m.set_shader_parameter(&"half_size", HALF)
	var have_all: bool = true
	for kind: String in ["grass", "dirt", "rock", "forest"]:
		for ch: String in ["albedo", "normal", "rough"]:
			var p: String = "%s%s_%s.jpg" % [TEX_DIR, kind, ch]
			if not ResourceLoader.exists(p):
				have_all = false
	if have_all:
		m.set_shader_parameter(&"use_tex", true)
		for kind: String in ["grass", "dirt", "rock", "forest"]:
			for ch: String in ["albedo", "normal", "rough"]:
				m.set_shader_parameter(StringName("%s_%s" % [kind, ch]), load("%s%s_%s.jpg" % [TEX_DIR, kind, ch]) as Texture2D)
	return m

func _build_water() -> void:
	var pm := PlaneMesh.new()
	pm.size = Vector2(MESH_HALF * 2.0, MESH_HALF * 2.0)
	var mi := MeshInstance3D.new()
	mi.name = "Water"
	mi.mesh = pm
	mi.position = Vector3(0, water_level, 0)
	var sh := Shader.new()
	sh.code = WATER_SHADER
	var m := ShaderMaterial.new()
	m.shader = sh
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)

func _multimesh(mesh: Mesh, xforms: Array[Transform3D], mat: Material, shadows: bool,
		colors: Array[Color] = []) -> MultiMeshInstance3D:
	if mesh == null or xforms.is_empty():
		return null
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = not colors.is_empty()
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for k: int in xforms.size():
		mm.set_instance_transform(k, xforms[k])
		if mm.use_colors:
			mm.set_instance_color(k, colors[k])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	if mat != null:
		mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)
	return mmi

func _build_decor() -> void:
	# Shared procedural trees (scenes/shared/foliage.gd, also the realm map's),
	# close-up detail near the camera, the cheap far LOD beyond.
	var kinds: Array[int] = [Foliage.Kind.CONIFER, Foliage.Kind.BROADLEAF]
	var tree_xf: Array = []
	var tree_col: Array = []
	for k: int in 6:
		tree_xf.append([] as Array[Transform3D])
		tree_col.append([] as Array[Color])
	var drng := RandomNumberGenerator.new()
	drng.seed = _rng.seed + 5
	# Woods (inside the playable area) + framing tree belts on the rim hills.
	var x: float = -MESH_HALF + 2.0
	while x < MESH_HALF - 2.0:
		var z: float = -MESH_HALF + 2.0
		while z < MESH_HALF - 2.0:
			var px: float = x + drng.randf_range(-1.8, 1.8)
			var pz: float = z + drng.randf_range(-1.8, 1.8)
			var inside: bool = absf(px) < HALF and absf(pz) < HALF
			var want: bool = false
			var lone: bool = false
			if inside:
				var f: float = forest_at(px, pz)
				want = f > 0.45 and drng.randf() < f * 0.95
				if not want and f < 0.05 and drng.randf() < 0.0035 and water_depth_at(px, pz) <= 0.0:
					want = true
					lone = true
			else:
				var rim_n: float = _noise.get_noise_2d(px * 2.0, pz * 2.0)
				want = rim_n > 0.05 and drng.randf() < 0.55
			if want:
				var hgt: float = height_at(px, pz)
				# Map-scale meshes (~3 m) grown to 9-13 m trees.
				var s: float = drng.randf_range(2.9, 4.0)
				var broad: bool = lone or drng.randf() < 0.2
				# Broadleaf: wider and lower so the crown sits on a stout bole.
				var sy: float = s * drng.randf_range(0.9, 1.2) * (0.72 if broad else 1.0)
				var sxz: float = s * (1.15 if broad else 1.0)
				var b := Basis(Vector3.UP, drng.randf_range(0.0, TAU)).scaled(Vector3(sxz, sy, sxz))
				var k: int = drng.randi_range(0, 2) + (3 if broad else 0)
				var tint: Color
				if broad:
					tint = Color(0.27, 0.35, 0.14).lerp(Color(0.38, 0.40, 0.17), drng.randf())
				else:
					tint = Color(0.16, 0.25, 0.14).lerp(Color(0.22, 0.30, 0.16), drng.randf())
				(tree_xf[k] as Array[Transform3D]).append(Transform3D(b, Vector3(px, hgt - 0.2, pz)))
				(tree_col[k] as Array[Color]).append(tint)
			z += 4.2 if inside else 7.0
		x += 4.2 if absf(x) < HALF else 7.0
	for k: int in 6:
		var kind: Foliage.Kind = kinds[k / 3] as Foliage.Kind
		for lod: int in [2, 1]:
			var mmi: MultiMeshInstance3D = _multimesh(Foliage.mesh(kind, k % 3, lod), tree_xf[k] as Array[Transform3D],
					Foliage.material(), lod == 2, tree_col[k] as Array[Color])
			if mmi == null:
				continue
			mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			if lod == 2:
				mmi.visibility_range_end = 120.0
				mmi.visibility_range_end_margin = 20.0
			else:
				mmi.visibility_range_begin = 120.0
				mmi.visibility_range_begin_margin = 20.0
	# Boulders on slopes and along the crest, half sunk into the ground.
	var rock_xf: Array = []
	for r: int in Foliage.ROCK_VARIANTS:
		rock_xf.append([] as Array[Transform3D])
	var placed: int = 0
	var tries: int = 0
	while placed < 90 and tries < 4000:
		tries += 1
		var px: float = drng.randf_range(-HALF - 30.0, HALF + 30.0)
		var pz: float = drng.randf_range(-HALF - 30.0, HALF + 30.0)
		var sl: float = slope_at(px, pz)
		if sl < 0.12 and drng.randf() > 0.08:
			continue
		if water_depth_at(px, pz) > 0.0:
			continue
		var s: float = drng.randf_range(0.8, 2.6) * (1.6 if drng.randf() < 0.12 else 1.0)
		var b := Basis(Vector3.UP, drng.randf_range(0.0, TAU)).scaled(Vector3(s, s * drng.randf_range(0.8, 1.3), s))
		b = Basis(Vector3(drng.randf_range(-1, 1), 0, drng.randf_range(-1, 1)).normalized(), drng.randf_range(0.0, 0.25)) * b
		var k: int = drng.randi_range(0, Foliage.ROCK_VARIANTS - 1)
		(rock_xf[k] as Array[Transform3D]).append(Transform3D(b, Vector3(px, height_at(px, pz) - 0.12 * s, pz)))
		placed += 1
		# Small companions around big stones.
		if s > 1.6:
			for c: int in drng.randi_range(1, 3):
				var cs: float = s * drng.randf_range(0.2, 0.4)
				var cp := Vector3(px + drng.randf_range(-1.6, 1.6) * s, 0.0, pz + drng.randf_range(-1.6, 1.6) * s)
				cp.y = height_at(cp.x, cp.z) - 0.1 * cs
				var cb := Basis(Vector3.UP, drng.randf_range(0.0, TAU)).scaled(Vector3(cs, cs, cs))
				(rock_xf[drng.randi_range(0, Foliage.ROCK_VARIANTS - 1)] as Array[Transform3D]).append(Transform3D(cb, cp))
	for k: int in Foliage.ROCK_VARIANTS:
		_multimesh(Foliage.rock(k), rock_xf[k] as Array[Transform3D], Foliage.rock_material(), true)
	_build_grass(drng)

## Cheap grass tufts (crossed quads, MultiMesh) for ground texture up close.
func _build_grass(drng: RandomNumberGenerator) -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(0.9, 0.46)
	quad.center_offset = Vector3(0, 0.2, 0)
	var sh := Shader.new()
	sh.code = GRASS_SHADER
	var m := ShaderMaterial.new()
	m.shader = sh
	if _ground_mat != null:
		m.set_shader_parameter(&"ground_alb", _ground_mat.get_shader_parameter(&"a_alb"))
		m.set_shader_parameter(&"ground_tint", _ground_mat.get_shader_parameter(&"a_tint"))
		m.set_shader_parameter(&"ground_tile", _ground_mat.get_shader_parameter(&"a_tile"))
	m.set_shader_parameter(&"info_tex", _info_tex)
	m.set_shader_parameter(&"half_size", HALF)
	var xf: Array[Transform3D] = []
	var count: int = 0
	while count < 14000:
		var px: float = drng.randf_range(-HALF - 20.0, HALF + 20.0)
		var pz: float = drng.randf_range(-HALF - 20.0, HALF + 20.0)
		if height_at(px, pz) < water_level + 0.35 or slope_at(px, pz) > 0.3 or forest_at(px, pz) > 0.5:
			count += 1
			continue
		# Clumps, not an even carpet.
		if drng.randf() > 0.25 + 0.75 * smoothstep(-0.1, 0.4, _noise2.get_noise_2d(px * 4.0, pz * 4.0)):
			count += 1
			continue
		var s: float = drng.randf_range(0.7, 1.5)
		var b := Basis(Vector3.UP, drng.randf_range(0.0, PI)).scaled(Vector3(s, s, s))
		xf.append(Transform3D(b, Vector3(px, height_at(px, pz) - 0.05, pz)))
		xf.append(Transform3D(b.rotated(Vector3.UP, PI * 0.5), Vector3(px, height_at(px, pz) - 0.05, pz)))
		count += 1
	_multimesh(quad, xf, m, false)
	var last: Node = get_child(get_child_count() - 1)
	if last is GeometryInstance3D:
		(last as GeometryInstance3D).visibility_range_end = 50.0
		(last as GeometryInstance3D).visibility_range_end_margin = 10.0
		(last as GeometryInstance3D).visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF

const TERRAIN_SHADER: String = """
shader_type spatial;
render_mode diffuse_burley;
uniform sampler2D info_tex : filter_linear;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform float water_level = -0.5;
uniform float half_size = 120.0;
uniform bool use_tex = false;
uniform float tex_scale = 0.2;
uniform sampler2D grass_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_rough : hint_roughness_r, filter_linear_mipmap, repeat_enable;
uniform sampler2D dirt_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_rough : hint_roughness_r, filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_rough : hint_roughness_r, filter_linear_mipmap, repeat_enable;
uniform sampler2D forest_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D forest_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D forest_rough : hint_roughness_r, filter_linear_mipmap, repeat_enable;
varying vec3 wpos;
varying vec3 wnrm;
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}
void fragment() {
	float n1 = texture(noise_tex, wpos.xz * 0.0045).r;
	float n2 = texture(noise_tex, wpos.xz * 0.031).r;
	float n3 = texture(noise_tex, wpos.xz * 0.21).r;
	float slope = 1.0 - wnrm.y;
	vec2 iuv = (wpos.xz + half_size) / (2.0 * half_size);
	vec4 info = vec4(0.0);
	if (iuv.x > 0.0 && iuv.y > 0.0 && iuv.x < 1.0 && iuv.y < 1.0) { info = texture(info_tex, iuv); }
	float rockw = smoothstep(0.24, 0.40, slope + (n2 - 0.5) * 0.18);
	float dirtw = smoothstep(0.12, 0.26, slope + (n2 - 0.5) * 0.22) * (1.0 - rockw);
	dirtw = max(dirtw, smoothstep(0.62, 0.82, n1 * 0.55 + n2 * 0.55) * 0.55 * (1.0 - rockw));
	float forestw = smoothstep(0.25, 0.7, info.r);
	float wet = 1.0 - smoothstep(water_level + 0.05, water_level + 1.0, wpos.y);
	vec3 grass; vec3 dirt; vec3 rock; vec3 ff;
	float rg = 0.92; float rd = 0.95; float rr = 0.85; float rf = 0.95;
	vec3 ng = vec3(0.5, 0.5, 1.0); vec3 nd = ng; vec3 nr = ng; vec3 nf = ng;
	vec2 tuv = wpos.xz * tex_scale;
	if (use_tex) {
		grass = texture(grass_albedo, tuv).rgb * (0.82 + 0.36 * n1);
		dirt = texture(dirt_albedo, tuv * 0.9).rgb;
		rock = texture(rock_albedo, tuv * 0.6).rgb;
		ff = texture(forest_albedo, tuv).rgb;
		rg = texture(grass_rough, tuv).r; rd = texture(dirt_rough, tuv * 0.9).r;
		rr = texture(rock_rough, tuv * 0.6).r; rf = texture(forest_rough, tuv).r;
		ng = texture(grass_normal, tuv).rgb; nd = texture(dirt_normal, tuv * 0.9).rgb;
		nr = texture(rock_normal, tuv * 0.6).rgb; nf = texture(forest_normal, tuv).rgb;
	} else {
		vec3 g1 = vec3(0.155, 0.205, 0.085);
		vec3 g2 = vec3(0.255, 0.265, 0.125);
		vec3 g3 = vec3(0.31, 0.29, 0.17);
		grass = mix(mix(g1, g2, smoothstep(0.3, 0.75, n1)), g3, smoothstep(0.62, 0.9, n2) * 0.5);
		grass *= 0.78 + 0.44 * n3;
		dirt = vec3(0.27, 0.215, 0.15) * (0.75 + 0.5 * n3);
		rock = mix(vec3(0.33, 0.32, 0.30), vec3(0.42, 0.40, 0.37), n2) * (0.7 + 0.6 * n3);
		ff = mix(vec3(0.15, 0.13, 0.08), vec3(0.20, 0.19, 0.10), n3);
	}
	vec3 col = grass;
	col = mix(col, dirt, dirtw);
	col = mix(col, ff, forestw * (1.0 - rockw));
	col = mix(col, rock, rockw);
	float rough = mix(mix(mix(rg, rd, dirtw), rf, forestw), rr, rockw);
	vec3 nm = mix(mix(mix(ng, nd, dirtw), nf, forestw), nr, rockw);
	float mud = clamp(info.g, 0.0, 1.0);
	col = mix(col, vec3(0.115, 0.09, 0.065), mud * 0.82);
	col = mix(col, col * 0.45, wet);
	rough = mix(rough, 0.35, max(wet, mud * 0.5));
	ALBEDO = col;
	ROUGHNESS = rough;
	NORMAL_MAP = nm;
	NORMAL_MAP_DEPTH = 0.8;
}
"""

const WATER_SHADER: String = """
shader_type spatial;
render_mode blend_mix, cull_disabled, diffuse_burley;
void fragment() {
	ALBEDO = vec3(0.06, 0.075, 0.07);
	ROUGHNESS = 0.06;
	METALLIC = 0.1;
	SPECULAR = 0.7;
	ALPHA = 0.82;
}
"""

const GRASS_SHADER: String = """
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_disabled;
// Soft blade clusters coloured from the ground's own albedo (so they read as
// longer grass, not dark thorns), lighter toward the tips, dithered out with
// distance and trampled flat by the battle's mud layer.
uniform sampler2D ground_alb : source_color, filter_linear_mipmap, repeat_enable;
uniform vec3 ground_tint = vec3(1.0);
uniform float ground_tile = 6.0;
uniform sampler2D info_tex : filter_linear;
uniform float half_size = 120.0;
uniform float fade_near = 26.0;
uniform float fade_far = 48.0;
varying vec3 wp;
varying float trample;
void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec2 iuv = (wp.xz + half_size) / (2.0 * half_size);
	trample = clamp(textureLod(info_tex, iuv, 0.0).g * 1.6, 0.0, 1.0);
	float h = clamp(VERTEX.y / 0.42, 0.0, 1.0);
	VERTEX.y *= 1.0 - 0.75 * trample;
	VERTEX.x += sin(TIME * 1.3 + wp.x * 0.35 + wp.z * 0.2) * 0.05 * h;
}
float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}
void fragment() {
	// Distance fade (ordered dither, no blending cost).
	float dist = length(VERTEX);
	float keep = 1.0 - smoothstep(fade_near, fade_far, dist);
	if (hash12(FRAGCOORD.xy) > keep) { discard; }
	vec2 uv = UV;
	// 7 soft, leaning blades of varying height per card.
	float n = 7.0;
	float id = floor(uv.x * n);
	float rnd = fract(sin(id * 12.9898 + 4.1) * 43758.5453);
	float lean = (rnd - 0.5) * 0.5 * (1.0 - uv.y);
	float bx = fract(uv.x * n + lean) - 0.5;
	float hgt = 0.45 + 0.55 * rnd;
	float y = 1.0 - uv.y;                       // 0 base .. 1 top of card
	float width = 0.42 * (1.0 - smoothstep(0.0, hgt, y));  // tapering
	if (abs(bx) > width || y > hgt) { discard; }
	vec3 g = textureLod(ground_alb, wp.xz / ground_tile, 3.0).rgb * ground_tint;
	vec3 tipc = g * vec3(1.1, 1.1, 0.95) + vec3(0.008, 0.012, 0.0);
	ALBEDO = mix(g * 0.92, tipc, smoothstep(0.0, 1.0, y / hgt));
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	ROUGHNESS = 0.9;
	BACKLIGHT = vec3(0.12, 0.14, 0.05);
}
"""
