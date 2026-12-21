class_name CityShanties
extends Node3D
## Shanty town: when housing runs short, squatters throw up lean-tos at the
## edge of town (Game.get_shanties().count shacks). Shacks are modelled here
## from rough planks, poles and patched cloth (a few seeded variants, real
## wood/plaster textures), drawn as MultiMeshes with junk from the Village
## pack (crates, sacks, barrels, a cook fire). As severity rises the camp
## sprawls, the ground turns to mud and the junk piles up.

const VARIANTS: int = 8
## Scavenged sheets: faded madder, woad, ochre, moss, sacking, a striped awning cast-off.
const PATCHES: Array[Color] = [
	Color(0.62, 0.30, 0.22), Color(0.32, 0.40, 0.52), Color(0.70, 0.56, 0.28),
	Color(0.42, 0.48, 0.30), Color(0.62, 0.55, 0.42), Color(0.52, 0.42, 0.50),
	Color(0.74, 0.70, 0.60),
]
const WOOD_TEX: String = "res://assets/buildings/megakit/textures/woodtrim_albedo.jpg"
const CLOTH_TEX: String = "res://assets/buildings/megakit/textures/plaster_albedo.jpg"

var city: Node
var terrain: CityTerrain
var roads: CityRoads

var _batch: CityBatch
var _count: int = -1
var _severity: float = -1.0
var _spots: Array[Dictionary] = []    # {p: Vector2, yaw: float}
var _smokes: Array[GPUParticles3D] = []

static var _meshes: Array[ArrayMesh] = []
static var _wood: StandardMaterial3D
static var _cloth: StandardMaterial3D

func _ready() -> void:
	_batch = CityBatch.new()
	_batch.name = "Shacks"
	_batch.visibility_end = 170.0
	add_child(_batch)

func count() -> int:
	return maxi(_count, 0)

func spots() -> Array[Dictionary]:
	return _spots

## Rebuilds the camp when the count or severity band changes.
func show_state(n: int, severity: float) -> void:
	n = clampi(n, 0, 60)
	if n == _count and absf(severity - _severity) < 0.1:
		return
	_count = n
	_severity = severity
	_batch.clear()
	for s: GPUParticles3D in _smokes:
		s.queue_free()
	_smokes.clear()
	_spots.clear()
	if n == 0:
		return
	var sites: Array[Vector2] = _choose_spots(n)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 991
	var fires: int = 0
	for i: int in sites.size():
		var p: Vector2 = sites[i]
		var yaw: float = _face_road(p) + rng.randf_range(-0.5, 0.5)
		_spots.append({"p": p, "yaw": yaw})
		var pieces: Array[Dictionary] = []
		var mesh: ArrayMesh = shack_mesh(i % VARIANTS)
		var s: float = rng.randf_range(1.2, 1.45)
		var h: float = terrain.height_at(p.x, p.y)
		pieces.append({"mesh": mesh, "xform": Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3(s, s * rng.randf_range(0.92, 1.08), s)), Vector3(p.x, h - 0.05, p.y))})
		# Junk round the door; more of it the worse things are.
		var junk: int = 1 + int(severity * 3.0) + rng.randi_range(0, 1)
		var picks: Array[StringName] = [&"crate", &"sacks", &"barrel", &"crate", &"hay"]
		var fwd: Vector2 = Vector2(sin(yaw), cos(yaw))
		for k: int in junk:
			var q: Vector2 = p + fwd * rng.randf_range(1.6, 3.0) + fwd.orthogonal() * rng.randf_range(-2.2, 2.2)
			if roads.is_clear(q, 0.0):
				CityDressing.put(pieces, picks[rng.randi() % picks.size()], q, rng.randf() * TAU, terrain, rng.randf_range(0.75, 1.0))
		if i % 2 == 0 and fires < 10:
			var fp: Vector2 = p + fwd * 3.8 + fwd.orthogonal() * rng.randf_range(-1.0, 1.0)
			if roads.is_clear(fp, 0.5):
				CityDressing.put(pieces, &"fire", fp, rng.randf() * TAU, terrain)
				_add_smoke(Vector3(fp.x, terrain.height_at(fp.x, fp.y) + 0.6, fp.y), 10)
				fires += 1
		elif i % 3 == 1:
			# Cooking smoke seeping out through the roof.
			_add_smoke(Vector3(p.x, h + 2.4 * s, p.y), 5)
		_batch.set_entry(i, pieces, Transform3D.IDENTITY)
		# Trampled mud under and around the camp.
		terrain.paint_disc(p, 2.6 + severity * 2.0, 0, 0.55 + severity * 0.35)
	_batch.flush()

func _add_smoke(at: Vector3, amount: int) -> void:
	var smoke: GPUParticles3D = CityBuildings.make_smoke()
	smoke.position = at
	smoke.amount = amount
	smoke.lifetime = 7.0
	smoke.preprocess = 6.0
	add_child(smoke)
	_smokes.append(smoke)

func _face_road(p: Vector2) -> float:
	var e: Dictionary = roads.nearest_edge(p, CityRoads.LANE_W - 0.1)
	if e.is_empty():
		return atan2(-p.x, -p.y)
	var to: Vector2 = (e["point"] as Vector2) - p
	return atan2(to.x, to.y)

## Camp sites: just outside the built-up area along the highway (both ends),
## then the river meadow. Rows of shacks a few metres apart off the road.
func _choose_spots(n: int) -> Array[Vector2]:
	var out: Array[Vector2] = []
	var radius: float = float(city.call(&"buildable_radius"))
	var extent: float = 16.0
	for f: Dictionary in city.call(&"footprints") as Array[Dictionary]:
		var c: Vector2 = f["c"]
		extent = maxf(extent, c.length() + (f["fp"] as Vector2).length() * 0.5)
	var start_r: float = clampf(extent + 4.0, 22.0, radius + 10.0)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 2207
	# Seeds: west and east highway exits, then a spot toward the river.
	var seeds: Array[Vector2] = []
	for sx: float in [-1.0, 1.0]:
		var x: float = sx * start_r
		seeds.append(Vector2(x, CityRoads.highway_z(x) + 7.5))
		seeds.append(Vector2(x, CityRoads.highway_z(x) - 7.5))
	seeds.append(Vector2(-start_r * 0.55, -start_r * 0.8))
	var tries: int = 0
	var si: int = 0
	while out.size() < n and tries < n * 60:
		tries += 1
		var base: Vector2 = seeds[si % seeds.size()]
		si += 1
		# Spiral outward from the seed as the camp grows.
		var k: int = out.size() / seeds.size()
		var a: float = rng.randf() * TAU
		var p: Vector2 = base + Vector2(cos(a), sin(a)) * (2.0 + float(k) * 4.0 + rng.randf_range(0.0, 2.5)) * Vector2(1.6, 0.8)
		if not roads.is_clear(p, 2.0) or terrain.is_water(p.x, p.y) or terrain.slope_at(p.x, p.y) > 0.35:
			continue
		if CityTerrain.river_distance(p.x, p.y) < 13.0:
			continue
		var crowded: bool = false
		for q: Vector2 in out:
			if q.distance_to(p) < 5.4:
				crowded = true
				break
		if crowded:
			continue
		out.append(p)
	return out

# ------------------------------------------------------------------ shack meshes
static func materials() -> Array[StandardMaterial3D]:
	if _wood == null:
		_wood = StandardMaterial3D.new()
		_wood.vertex_color_use_as_albedo = true
		if ResourceLoader.exists(WOOD_TEX):
			_wood.albedo_texture = load(WOOD_TEX) as Texture2D
		_wood.uv1_triplanar = true
		_wood.uv1_scale = Vector3(0.7, 0.7, 0.7)
		_wood.roughness = 1.0
		_cloth = StandardMaterial3D.new()
		_cloth.vertex_color_use_as_albedo = true
		if ResourceLoader.exists(CLOTH_TEX):
			_cloth.albedo_texture = load(CLOTH_TEX) as Texture2D
		_cloth.uv1_triplanar = true
		_cloth.uv1_scale = Vector3(0.5, 0.5, 0.5)
		_cloth.roughness = 1.0
		_cloth.cull_mode = BaseMaterial3D.CULL_DISABLED
	return [_wood, _cloth]

## A lean-to (front +Z): two tall front poles, a low back, a roof of uneven
## planks sloping back with a patched cloth over part of it, plank back and
## side walls with gaps, a cloth door flap. ~3 x 2.4 m, 2 m high.
static func shack_mesh(v: int) -> ArrayMesh:
	while _meshes.size() <= v:
		_meshes.append(null)
	if _meshes[v] != null:
		return _meshes[v]
	var mats: Array[StandardMaterial3D] = materials()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 7301 + v * 131
	var wood: SurfaceTool = SurfaceTool.new()
	wood.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cloth: SurfaceTool = SurfaceTool.new()
	cloth.begin(Mesh.PRIMITIVE_TRIANGLES)
	var w: float = rng.randf_range(2.6, 3.4)
	var d: float = rng.randf_range(2.1, 2.7)
	var hf: float = rng.randf_range(1.85, 2.15)
	var hb: float = rng.randf_range(0.9, 1.2)
	var tent: bool = v % 4 == 3
	var grey: Callable = func() -> Color:
		var g: float = rng.randf_range(0.42, 0.62)
		return Color(g, g * 0.94, g * 0.86)
	# Poles.
	for px: float in [-w * 0.5, w * 0.5]:
		_box(wood, Vector3(px, hf * 0.5, d * 0.5), Vector3(0.11, hf + 0.1, 0.11), rng.randf_range(-0.06, 0.06), 0.0, Color(0.36, 0.3, 0.24))
		_box(wood, Vector3(px, hb * 0.5, -d * 0.5), Vector3(0.1, hb + 0.1, 0.1), 0.0, 0.0, Color(0.34, 0.28, 0.22))
	if tent:
		# A cloth tent over a ridge pole instead.
		_box(wood, Vector3(0, hf, 0), Vector3(0.09, 0.09, d + 0.5), 0.0, 0.0, Color(0.35, 0.29, 0.22))
		for side: float in [-1.0, 1.0]:
			var cc: Color = PATCHES[rng.randi() % PATCHES.size()]
			_cloth_sheet(cloth, rng, Vector3(0, hf, -d * 0.55), Vector3(0, hf, d * 0.55), Vector3(side * w * 0.62, 0.05, d * 0.55), Vector3(side * w * 0.62, 0.05, -d * 0.55), cc.darkened(rng.randf_range(0.0, 0.2)))
			# A sewn-on patch of another cloth.
			var pc: Color = PATCHES[rng.randi() % PATCHES.size()]
			var t0: float = rng.randf_range(0.2, 0.5)
			var z0: float = rng.randf_range(-0.3, 0.1) * d
			var a: Vector3 = Vector3(side * w * 0.62 * t0, lerpf(hf, 0.05, t0) + 0.03, z0)
			var b: Vector3 = Vector3(side * w * 0.62 * t0, lerpf(hf, 0.05, t0) + 0.03, z0 + d * 0.35)
			var t1: float = t0 + 0.3
			_cloth_sheet(cloth, rng, a, b, Vector3(side * w * 0.62 * t1, lerpf(hf, 0.05, t1) + 0.03, z0 + d * 0.35), Vector3(side * w * 0.62 * t1, lerpf(hf, 0.05, t1) + 0.03, z0), pc)
	else:
		# Roof planks, front high to back low, uneven lengths, a gap or two.
		var n: int = int(w / 0.27)
		var slope_len: float = Vector2(d + 0.5, hf - hb).length()
		var pitch: float = atan2(hf - hb, d)
		for i: int in n:
			if rng.randf() < 0.1:
				continue
			var x: float = -w * 0.5 + (float(i) + 0.5) * w / float(n)
			var l: float = slope_len * rng.randf_range(0.88, 1.06)
			var mid: Vector3 = Vector3(x + rng.randf_range(-0.03, 0.03), (hf + hb) * 0.5 + 0.08, rng.randf_range(-0.12, 0.12))
			_box(wood, mid, Vector3(0.25, 0.035, l), -pitch + rng.randf_range(-0.04, 0.04), rng.randf_range(-0.05, 0.05), grey.call() as Color)
		# Patched cloth over part of the roof.
		var cw: float = w * rng.randf_range(0.45, 0.7)
		var cx: float = rng.randf_range(-w * 0.5 + cw * 0.5, w * 0.5 - cw * 0.5)
		var cc: Color = PATCHES[(v + rng.randi()) % PATCHES.size()]
		_cloth_sheet(cloth, rng, Vector3(cx - cw * 0.5, hf + 0.14, d * 0.5 + 0.2), Vector3(cx + cw * 0.5, hf + 0.14, d * 0.5 + 0.2), Vector3(cx + cw * 0.5, hb + 0.0, -d * 0.5 - 0.35), Vector3(cx - cw * 0.5, hb + 0.0, -d * 0.5 - 0.35), cc)
		# A second, smaller sheet of another colour weighed down beside it.
		var cw2: float = w * rng.randf_range(0.25, 0.4)
		var cx2: float = clampf(cx + (cw + cw2) * 0.5 * (1.0 if cx < 0.0 else -1.0), -w * 0.5 + cw2 * 0.5, w * 0.5 - cw2 * 0.5)
		var pc: Color = PATCHES[(v * 3 + 1 + rng.randi()) % PATCHES.size()]
		var zf: float = rng.randf_range(0.0, 0.4)
		_cloth_sheet(cloth, rng, Vector3(cx2 - cw2 * 0.5, lerpf(hf, hb, zf) + 0.18, lerpf(d * 0.5, -d * 0.5, zf)), Vector3(cx2 + cw2 * 0.5, lerpf(hf, hb, zf) + 0.18, lerpf(d * 0.5, -d * 0.5, zf)), Vector3(cx2 + cw2 * 0.5, lerpf(hf, hb, zf + 0.5) + 0.18, lerpf(d * 0.5, -d * 0.5, zf + 0.5)), Vector3(cx2 - cw2 * 0.5, lerpf(hf, hb, zf + 0.5) + 0.18, lerpf(d * 0.5, -d * 0.5, zf + 0.5)), pc)
		# Back wall of upright planks.
		var nb: int = int(w / 0.3)
		for i: int in nb:
			if rng.randf() < 0.12:
				continue
			var x: float = -w * 0.5 + (float(i) + 0.5) * w / float(nb)
			var h: float = hb * rng.randf_range(0.9, 1.05)
			_box(wood, Vector3(x, h * 0.5, -d * 0.5 + 0.04), Vector3(0.27, h, 0.03), 0.0, rng.randf_range(-0.04, 0.04), grey.call() as Color)
		# One side boarded (sloped top), the other hung with cloth.
		var side_x: float = w * 0.5 * (1.0 if v % 2 == 0 else -1.0)
		var ns: int = int(d / 0.3)
		for i: int in ns:
			var z: float = -d * 0.5 + (float(i) + 0.5) * d / float(ns)
			var top: float = lerpf(hb, hf, (z + d * 0.5) / d) * rng.randf_range(0.85, 0.98)
			_box(wood, Vector3(side_x, top * 0.5, z), Vector3(0.03, top, 0.28), rng.randf_range(-0.03, 0.03), 0.0, grey.call() as Color)
		var ox: float = -side_x
		_cloth_sheet(cloth, rng, Vector3(ox, hf - 0.05, d * 0.5), Vector3(ox, hb - 0.05, -d * 0.5), Vector3(ox, 0.15, -d * 0.5), Vector3(ox, 0.25, d * 0.5), cc.darkened(0.15))
		# Door flap, half open.
		_cloth_sheet(cloth, rng, Vector3(-w * 0.15, hf - 0.1, d * 0.5 + 0.02), Vector3(w * 0.2, hf - 0.1, d * 0.5 + 0.02), Vector3(w * 0.28, 0.35, d * 0.5 + 0.18), Vector3(-w * 0.12, 0.3, d * 0.5 + 0.1), PATCHES[(v + 2) % PATCHES.size()].darkened(0.1))
	wood.generate_normals()
	cloth.generate_normals()
	var m: ArrayMesh = wood.commit()
	m.surface_set_material(0, mats[0])
	cloth.commit(m)
	m.surface_set_material(1, mats[1])
	_meshes[v] = m
	return m

## Oriented plank: centre, size, pitch about X, roll about Z.
static func _box(st: SurfaceTool, c: Vector3, s: Vector3, pitch: float, roll: float, col: Color) -> void:
	var b: Basis = Basis(Vector3.RIGHT, pitch) * Basis(Vector3.BACK, roll)
	var h: Vector3 = s * 0.5
	var corners: Array[Vector3] = []
	for k: int in 8:
		var v: Vector3 = Vector3(h.x if k & 1 else -h.x, h.y if k & 2 else -h.y, h.z if k & 4 else -h.z)
		corners.append(c + b * v)
	var faces: Array[Array] = [[0, 1, 3, 2], [4, 6, 7, 5], [0, 4, 5, 1], [2, 3, 7, 6], [0, 2, 6, 4], [1, 5, 7, 3]]
	for f: Array in faces:
		var a: Vector3 = corners[int(f[0])]
		var bb: Vector3 = corners[int(f[1])]
		var cc: Vector3 = corners[int(f[2])]
		var dd: Vector3 = corners[int(f[3])]
		for p: Vector3 in [a, bb, cc, a, cc, dd]:
			st.set_color(col)
			st.add_vertex(p)

## A sagging cloth quad (a, b along the top, c, d bottom) as a 4x3 grid.
static func _cloth_sheet(st: SurfaceTool, rng: RandomNumberGenerator, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color) -> void:
	var nu: int = 4
	var nv: int = 3
	var grid: Array[Vector3] = []
	for j: int in nv + 1:
		var tv: float = float(j) / float(nv)
		for i: int in nu + 1:
			var tu: float = float(i) / float(nu)
			var top: Vector3 = a.lerp(b, tu)
			var bot: Vector3 = d.lerp(c, tu)
			var p: Vector3 = top.lerp(bot, tv)
			var sag: float = sin(tu * PI) * sin(tv * PI) * 0.12
			p.y -= sag
			p += Vector3(rng.randf_range(-0.03, 0.03), rng.randf_range(-0.03, 0.03), rng.randf_range(-0.03, 0.03))
			grid.append(p)
	for j: int in nv:
		for i: int in nu:
			var k: int = j * (nu + 1) + i
			var shade: Color = col * rng.randf_range(0.85, 1.05)
			shade.a = 1.0
			for idx: int in [k, k + 1, k + nu + 2, k, k + nu + 2, k + nu + 1]:
				st.set_color(shade)
				st.add_vertex(grid[idx])
