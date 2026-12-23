class_name RealmTerrain
extends Node3D
## Sculpted, deterministic heightmap terrain for the realm (no hexes).
##
## build(seats, parcels): real geography, seeded per campaign (set_world_seed):
##   - island + sea; each seat lends its province a character (Biome), blended
##     by distance: Greywood deep forest, Iron Highlands ridges / scree / pines /
##     a tarn, Horse Plains open rolling grass with escarpments, Saltmere dunes,
##     salt marsh and sea cliffs, the heartland farmed, Blackmere black fen and
##     meres,
##   - woods as dense masses with crisp edges and glades; moor and heath on the
##     high ground; hedged field strips (varied crops) round every settlement,
##   - hamlets on about half the parcels between the seats,
##   - lakes / meres with raised rims, and rivers from the high ground to the
##     sea (tributaries join larger rivers), fords and bridges where roads cross,
##   - trees (TREE_KINDS: procedural Foliage, or drop-in models) and noise rocks
##     via MultiMesh, seats and hamlets as clusters of the shared building
##     prefabs (RealmPrefabs),
##   - one terrain ShaderMaterial that also draws the political layer
##     (parcels / provinces / fiefs, see realm_terrain.gdshader).
## set_roads(roads): roads EMERGE FROM TRAFFIC (Game.get_roads()); each is a
##   terrain-hugging ribbon whose look follows its level (1 trail, 2 dirt
##   road, 3 king's road) and wear, eased over time, never popping.
##
## A "seat": {key, kind: &"province"|&"capital", house, terrain: StringName,
##   map_pos: Vector2, region: int (province index), variant: String}

const TEX_DIR: String = "res://assets/textures/terrain/"
const MAP_SCALE: float = 2.0
const HALF: float = 112.0
const STEP: float = 0.8
const SEA_FLOOR: float = -4.0
const SEED: int = 1187
const MAX_PROVINCES: int = 8
const MAX_FIEFS: int = 16
const ROAD_EASE: float = 0.35     # level units per second when wear changes

var seats: Array[Dictionary] = []
var parcels: Array[Dictionary] = []
var parcel_adj: Array[PackedInt32Array] = []
var seat_world: Dictionary = {}          # key -> Vector3
var road_paths: Array[PackedVector3Array] = []
var river_path: PackedVector3Array = PackedVector3Array()

var material: ShaderMaterial              # terrain

var _n: int = 0
var _h: PackedFloat32Array = PackedFloat32Array()
var _mask: PackedColorArray = PackedColorArray()
var _normals: PackedVector3Array = PackedVector3Array()
var _keep: PackedByteArray = PackedByteArray()
var _hills: FastNoiseLite
var _ridge: FastNoiseLite
var _detail: FastNoiseLite
var _woods: FastNoiseLite
var _glade: FastNoiseLite
var _scarp: FastNoiseLite
var _wet: FastNoiseLite
var world_seed: int = SEED
var road_mask: Image
var _road_tex: ImageTexture
var _cobble_tex: Texture2D = load(TEX_DIR + "cobble_albedo.jpg") as Texture2D if ResourceLoader.exists(TEX_DIR + "cobble_albedo.jpg") else null
var _batches: Dictionary = {}
var _roads: Dictionary = {}               # key -> {mi, mat, pts, level, target, wear, a, b}
var _road_holder: Node3D
var _road_shader: Shader = preload("res://scenes/realm/shaders/realm_road.gdshader")

func _init() -> void:
	material = ShaderMaterial.new()
	material.shader = preload("res://scenes/realm/shaders/realm_terrain.gdshader")
	material.set_shader_parameter(&"map_scale", MAP_SCALE)
	var nt: NoiseTexture2D = NoiseTexture2D.new()
	var cn: FastNoiseLite = FastNoiseLite.new()
	cn.seed = SEED + 5
	cn.frequency = 0.012
	cn.fractal_octaves = 3
	nt.noise = cn
	nt.seamless = true
	nt.width = 256
	nt.height = 256
	material.set_shader_parameter(&"cloud_noise", nt)
	_load_textures()
	_hills = FastNoiseLite.new()
	_hills.frequency = 0.016
	_hills.fractal_octaves = 4
	_ridge = FastNoiseLite.new()
	_ridge.frequency = 0.016
	_ridge.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	_ridge.fractal_octaves = 4
	_ridge.fractal_gain = 0.52
	_woods = FastNoiseLite.new()
	_woods.frequency = 0.022
	_woods.fractal_octaves = 3
	_woods.domain_warp_enabled = true
	_woods.domain_warp_amplitude = 14.0
	_detail = FastNoiseLite.new()
	_detail.frequency = 0.08
	_glade = FastNoiseLite.new()
	_glade.frequency = 0.09
	_glade.fractal_octaves = 2
	_scarp = FastNoiseLite.new()
	_scarp.frequency = 0.012
	_scarp.fractal_octaves = 2
	_scarp.domain_warp_enabled = true
	_scarp.domain_warp_amplitude = 20.0
	_wet = FastNoiseLite.new()
	_wet.frequency = 0.11
	_wet.fractal_octaves = 3
	set_world_seed(SEED)

## Landscape seed (the campaign's): noise, lakes, rivers, hamlets. Call before build().
func set_world_seed(v: int) -> void:
	world_seed = v
	var b: int = absi(hash("realm_%d" % v)) % 1000000
	_hills.seed = b
	_ridge.seed = b + 11
	_woods.seed = b + 41
	_detail.seed = b + 23
	_glade.seed = b + 57
	_scarp.seed = b + 71
	_wet.seed = b + 89

func _load_textures() -> void:
	## Optional textures from the Assets engineer; any missing -> procedural.
	if not DirAccess.dir_exists_absolute(TEX_DIR):
		return
	var files: PackedStringArray = DirAccess.get_files_at(TEX_DIR)
	var slots: Dictionary = {&"tex_grass": ["grass"], &"tex_rock": ["rock", "cliff", "stone"],
		&"tex_dirt": ["forest", "dirt", "ground", "soil"], &"tex_sand": ["sand", "beach"]}
	var found: int = 0
	for slot: StringName in slots:
		for f: String in files:
			var lf: String = f.to_lower()
			if lf.ends_with(".import") or "normal" in lf or "_nor" in lf or "rough" in lf or "_ao" in lf or "disp" in lf:
				continue
			if not (lf.ends_with(".png") or lf.ends_with(".jpg") or lf.ends_with(".webp")):
				continue
			var hit: bool = false
			for kw: String in (slots[slot] as Array):
				if kw in lf:
					hit = true
			if hit:
				var t: Texture2D = load(TEX_DIR + f) as Texture2D
				if t != null:
					material.set_shader_parameter(slot, t)
					found += 1
					break
	material.set_shader_parameter(&"use_textures", found >= 2)
	for f: String in files:
		if f.to_lower().begins_with("rock") and "normal" in f.to_lower() and not f.ends_with(".import"):
			var nt: Texture2D = load(TEX_DIR + f) as Texture2D
			if nt != null:
				material.set_shader_parameter(&"tex_rock_n", nt)
				material.set_shader_parameter(&"use_rock_normal", true)

# ======================================================================= public

func map_to_world(m: Vector2) -> Vector2:
	return (m - Vector2(50, 50)) * MAP_SCALE

func world_to_map(w: Vector2) -> Vector2:
	return w / MAP_SCALE + Vector2(50, 50)

func extent() -> Vector2:
	return Vector2(100, 100) * MAP_SCALE + Vector2(16, 16)

## Land test in map space (used for parcel generation before build()).
func is_land_map(m: Vector2) -> bool:
	return _land_value(m) > 0.5

func build(seat_list: Array[Dictionary], parcel_list: Array[Dictionary]) -> void:
	seats = seat_list
	if parcel_list.is_empty():
		parcels = RealmParcels.generate(seats, is_land_map)
	else:
		parcels = parcel_list
	_plan_hamlets()
	_heights()
	_lakes()
	_rivers()
	_flatten_seats()
	_compute_normals()
	_build_mesh()
	_build_water()
	_road_holder = Node3D.new()
	_road_holder.name = "Roads"
	add_child(_road_holder)
	_parcel_adjacency()
	_scatter()
	_flush_batches()
	_flush_trees()
	for s: Dictionary in seats:
		build_seat_buildings(s)
	_build_hamlets()
	_flush_seats()
	_update_ground_mask()

func height_at(xz: Vector2) -> float:
	var fx: float = (xz.x + HALF) / STEP
	var fz: float = (xz.y + HALF) / STEP
	if fx < 0.0 or fz < 0.0 or fx >= float(_n - 1) or fz >= float(_n - 1):
		return SEA_FLOOR
	var ix: int = int(fx)
	var iz: int = int(fz)
	var tx: float = fx - float(ix)
	var tz: float = fz - float(iz)
	var a: float = _h[iz * _n + ix]
	var b: float = _h[iz * _n + ix + 1]
	var c: float = _h[(iz + 1) * _n + ix]
	var d: float = _h[(iz + 1) * _n + ix + 1]
	return lerpf(lerpf(a, b, tx), lerpf(c, d, tx), tz)

## Landcover mask at a world point (r mountain, g forest, b farmland, a coast).
func mask_at(xz: Vector2) -> Color:
	if _n == 0:
		return Color(0, 0, 0, 0)
	return _mask[_idx(int(round((xz.x + HALF) / STEP)), int(round((xz.y + HALF) / STEP)))]

## Ground or water surface height (for cursors, labels, tokens).
func surface_at(xz: Vector2) -> float:
	return maxf(height_at(xz), 0.0)

## Alias kept for older callers.
func cell_height_at(xz: Vector2) -> float:
	return surface_at(xz)

func update_clouds(delta: float) -> void:
	update_roads(delta)   # cloud shade itself is animated in the terrain shader

func parcel_at_world(xz: Vector2) -> int:
	if height_at(xz) < 0.05:
		return -1
	return RealmParcels.nearest(parcels, world_to_map(xz))

func parcel_world(i: int) -> Vector3:
	var w: Vector2 = map_to_world(parcels[i]["map_pos"] as Vector2)
	return Vector3(w.x, surface_at(w), w.y)

# ---- political layer uniforms ---------------------------------------------------

## province_index: Dictionary province_id -> int; fief_index: fief_id -> int
func set_parcel_data(province_index: Dictionary, fief_index: Dictionary) -> void:
	var data: Array[Vector4] = []
	for i: int in 64:
		if i < parcels.size():
			var p: Dictionary = parcels[i]
			var mp: Vector2 = p["map_pos"]
			var pi: int = int(province_index.get(String(p.get("province_id", "")), 0))
			var fi: int = int(fief_index.get(String(p.get("fief_id", "")), -1))
			data.append(Vector4(mp.x, mp.y, float(pi), float(fi)))
		else:
			data.append(Vector4(-999, -999, 0, -1))
	material.set_shader_parameter(&"parcel_data", data)
	material.set_shader_parameter(&"parcel_count", mini(parcels.size(), 64))

func set_parcel_states(states: PackedFloat32Array) -> void:
	var arr: PackedFloat32Array = states.duplicate()
	arr.resize(64)
	material.set_shader_parameter(&"parcel_state", arr)

func set_province_style(index: int, tint: Color, strength: float, line: Color) -> void:
	if index < 0 or index >= MAX_PROVINCES:
		return
	var tints: PackedColorArray = _color_array(&"province_tint", MAX_PROVINCES)
	tints[index] = Color(tint.r, tint.g, tint.b, strength)
	material.set_shader_parameter(&"province_tint", tints)
	var lines: PackedColorArray = _color_array(&"province_line", MAX_PROVINCES)
	lines[index] = line
	material.set_shader_parameter(&"province_line", lines)

func set_fief_color(index: int, c: Color) -> void:
	if index < 0 or index >= MAX_FIEFS:
		return
	var arr: PackedColorArray = _color_array(&"fief_color", MAX_FIEFS)
	arr[index] = Color(c.r, c.g, c.b, 1.0)
	material.set_shader_parameter(&"fief_color", arr)

func _color_array(param: StringName, size: int) -> PackedColorArray:
	var v: Variant = material.get_shader_parameter(param)
	var arr: PackedColorArray = v if v is PackedColorArray else PackedColorArray()
	if arr.size() != size:
		arr.resize(size)
	return arr

func set_selected_region(region: int) -> void:
	material.set_shader_parameter(&"selected_province", region)

func set_editor(on: bool, draft: Color) -> void:
	material.set_shader_parameter(&"editor_on", 1.0 if on else 0.0)
	material.set_shader_parameter(&"draft_color", draft)

func set_parcel_lines(v: float) -> void:
	material.set_shader_parameter(&"parcel_lines", v)

# ======================================================================= heights

func _seat_weights(m: Vector2) -> PackedFloat32Array:
	var p: Vector2 = m + RealmParcels.warp(m)
	var ws: PackedFloat32Array = PackedFloat32Array()
	ws.resize(seats.size())
	var dmin: float = INF
	for i: int in seats.size():
		var sp: Vector2 = seats[i]["map_pos"]
		var d: float = p.distance_to(sp) * (1.08 if seats[i]["kind"] == &"capital" else 1.0)
		ws[i] = d
		dmin = minf(dmin, d)
	var total: float = 0.0
	for i: int in ws.size():
		var w: float = exp(-(ws[i] - dmin) / 4.5)
		ws[i] = w
		total += w
	for i: int in ws.size():
		ws[i] /= total
	return ws

## Distance of a map point from the land's outline, in rounded-square units
## (0 centre, ~1 coast), with the coastal provinces opening onto the sea.
func _edge(m: Vector2) -> float:
	var d: Vector2 = (m - Vector2(50, 50)) / 50.0
	var se: float = pow(pow(absf(d.x), 4.0) + pow(absf(d.y), 4.0), 0.25)
	var edge: float = se + _hills.get_noise_2d(m.x * 1.4, m.y * 1.4) * 0.09
	if not seats.is_empty():
		var ws: PackedFloat32Array = _seat_weights(m)
		for i: int in seats.size():
			if seats[i]["terrain"] != &"coast" or ws[i] < 0.01:
				continue
			var sp: Vector2 = seats[i]["map_pos"]
			var out: Vector2 = (sp - Vector2(50, 50)).normalized()
			var along: float = (m - sp).dot(out) + _detail.get_noise_2d(m.x * 0.8, m.y * 0.8) * 3.0
			edge += smoothstep(2.5, 9.0, along) * 0.3 * ws[i]
	return edge

func _land_value(m: Vector2) -> float:
	return clampf((1.0 - _edge(m)) / 0.08 + 0.5, 0.0, 1.0)

# ---- landscape character -------------------------------------------------------
# Every seat lends its province a character; cells blend them by seat weight.
enum Biome { MOUNTAIN, FOREST, COAST, PLAINS, HEARTLAND, FEN }
const BIOMES: int = 6
## Woodland threshold on the woods noise (-1..1): lower = more forest.
const FOREST_THRESHOLD: PackedFloat32Array = [0.02, -0.42, 0.36, 0.5, 0.2, 0.3]
## How much farmland a settlement clears around itself.
const FARM_SHARE: PackedFloat32Array = [0.45, 0.8, 0.8, 0.55, 1.0, 0.6]

var _seat_biome: PackedInt32Array = PackedInt32Array()
var _aux: PackedVector2Array = PackedVector2Array()    # x wet (marsh/fen), y salt (1 = salt marsh)
var _aux2: PackedVector2Array = PackedVector2Array()   # x moor/heath, y seashore (beaches)
var _crag: PackedFloat32Array = PackedFloat32Array()   # escarpment faces (scree)
var _biome_cell: PackedByteArray = PackedByteArray()   # dominant Biome per cell (tree species)
var _wet_cells: PackedByteArray = PackedByteArray()    # 1 river, 2 lake (roads bridge / avoid)
var lakes: Array[Dictionary] = []                       # {c: Vector2 (world), r, level}
var hamlets: Array[Dictionary] = []                     # {key, w: Vector2 (world), parcel}
var rivers: Array[PackedVector3Array] = []

static func biome_of(terrain: StringName) -> int:
	match terrain:
		&"mountain":
			return Biome.MOUNTAIN
		&"forest":
			return Biome.FOREST
		&"coast":
			return Biome.COAST
		&"plains":
			return Biome.PLAINS
		&"heartland_rival", &"fen":
			return Biome.FEN
	return Biome.HEARTLAND

func _biome_weights(ws: PackedFloat32Array) -> PackedFloat32Array:
	var bw: PackedFloat32Array = PackedFloat32Array()
	bw.resize(BIOMES)
	for i: int in ws.size():
		bw[_seat_biome[i]] += ws[i]
	return bw

## Hamlets: about half the parcels that are not seats grow a hamlet at their
## heart (seeded), kept clear of the seats and of each other.
func _plan_hamlets() -> void:
	hamlets.clear()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = world_seed * 31 + 5
	var taken: Array[Vector2] = []
	for s: Dictionary in seats:
		taken.append(map_to_world(s["map_pos"] as Vector2))
	var order: Array[int] = []
	for i: int in parcels.size():
		order.append(i)
	for i: int in range(order.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var t: int = order[i]
		order[i] = order[j]
		order[j] = t
	for i: int in order:
		var p: Dictionary = parcels[i]
		if bool(p.get("seat", false)) or rng.randf() > 0.62:
			continue
		var m: Vector2 = p["map_pos"]
		# off the parcel centre a little, so hamlets don't sit on a grid
		m += Vector2(rng.randf_range(-2.5, 2.5), rng.randf_range(-2.5, 2.5))
		if _edge(m) > 0.86:
			continue
		var w: Vector2 = map_to_world(m)
		var ok: bool = true
		for o: int in taken.size():
			if taken[o].distance_to(w) < (17.0 if o < seats.size() else 12.0):
				ok = false
				break
		if not ok:
			continue
		taken.append(w)
		hamlets.append({"key": "hamlet_%d" % i, "w": w, "parcel": i, "name": String(p.get("name", ""))})

func _heights() -> void:
	_n = int(HALF * 2.0 / STEP) + 1
	var cells: int = _n * _n
	_h.resize(cells)
	_mask.resize(cells)
	_aux.resize(cells)
	_aux2.resize(cells)
	_crag.resize(cells)
	_biome_cell.resize(cells)
	_biome_cell.fill(Biome.HEARTLAND)
	_keep.resize(cells)
	_keep.fill(0)
	_wet_cells.resize(cells)
	_wet_cells.fill(0)
	_seat_biome.resize(seats.size())
	for i: int in seats.size():
		_seat_biome[i] = biome_of(StringName(seats[i]["terrain"]))
	var mtn_seat: Vector2 = Vector2(-999, -999)
	for s: Dictionary in seats:
		if s["terrain"] == &"mountain":
			mtn_seat = map_to_world(s["map_pos"])
	var seat_w: Array[Vector2] = []
	var seat_r: PackedFloat32Array = PackedFloat32Array()
	for s: Dictionary in seats:
		seat_w.append(map_to_world(s["map_pos"] as Vector2))
		seat_r.append(30.0 if s["kind"] == &"capital" else 22.0)
	for iz: int in _n:
		for ix: int in _n:
			var x: float = -HALF + float(ix) * STEP
			var z: float = -HALF + float(iz) * STEP
			var i: int = iz * _n + ix
			var m: Vector2 = world_to_map(Vector2(x, z))
			var edge: float = _edge(m)
			var land: float = clampf((1.0 - edge) / 0.08 + 0.5, 0.0, 1.0)
			var h: float = lerpf(SEA_FLOOR, 1.0, smoothstep(0.0, 1.0, land))
			var mask: Color = Color(0, 0, 0, 0)
			var wet: float = 0.0
			var salt: float = 0.0
			var moor: float = 0.0
			var scarp_rock: float = 0.0
			if land > 0.0:
				var ws: PackedFloat32Array = _seat_weights(m)
				var bw: PackedFloat32Array = _biome_weights(ws)
				var top: int = 0
				for b0: int in BIOMES:
					if bw[b0] > bw[top]:
						top = b0
				_biome_cell[i] = top
				var hills: float = _hills.get_noise_2d(x, z)
				var swell: float = _hills.get_noise_2d(x * 0.45 + 300.0, z * 0.45 - 120.0)
				var shore: float = (1.0 - edge) * 50.0        # leagues inland
				# --- relief ------------------------------------------------------
				var lift: float = 0.0
				if bw[Biome.MOUNTAIN] > 0.005:
					var r: float = pow((_ridge.get_noise_2d(x, z) + 1.0) * 0.5, 1.6)
					var valley: float = smoothstep(8.0, 30.0, Vector2(x, z).distance_to(mtn_seat))
					lift += bw[Biome.MOUNTAIN] * (1.5 + r * 26.0 * valley + hills * 2.5)
				lift += bw[Biome.FOREST] * (1.3 + (hills + 0.4) * 3.4)
				lift += bw[Biome.COAST] * (0.5 + hills * 1.0)
				lift += bw[Biome.PLAINS] * (0.9 + (swell + 0.3) * 3.0 + hills * 0.6)
				lift += bw[Biome.HEARTLAND] * (0.9 + hills * 1.6 + (swell + 0.2) * 1.4)
				lift += bw[Biome.FEN] * (0.4 + hills * 0.35)
				# Escarpments: a tableland stepping up along a winding line.
				var sc: float = _scarp.get_noise_2d(x, z)
				var esc: float = bw[Biome.PLAINS] * 3.4 + bw[Biome.HEARTLAND] * 1.8 + bw[Biome.FOREST] * 2.2 + bw[Biome.COAST] * 1.2
				var stepv: float = smoothstep(0.08, 0.14, sc)
				lift += esc * stepv
				scarp_rock = esc * (1.0 - absf(stepv * 2.0 - 1.0)) * smoothstep(0.5, 1.5, esc)
				h += land * lift + _detail.get_noise_2d(x * 2.0, z * 2.0) * 0.15 * land
				# Sea cliffs on some stretches of coast; dunes on the others.
				var cliffy: float = smoothstep(0.1, 0.32, _scarp.get_noise_2d(x * 0.7 + 500.0, z * 0.7))
				cliffy *= clampf(bw[Biome.COAST] * 1.2 + bw[Biome.MOUNTAIN] * 0.9 + bw[Biome.FOREST] * 0.5 + bw[Biome.PLAINS] * 0.3, 0.0, 1.0)
				h += cliffy * 3.4 * smoothstep(0.6, 0.74, land)
				var dunes: float = bw[Biome.COAST] * (1.0 - cliffy) * (1.0 - smoothstep(2.0, 5.5, shore)) * smoothstep(0.55, 0.8, land)
				if dunes > 0.01:
					var dn: float = absf(_detail.get_noise_2d(x * 1.1 + z * 0.4, z * 0.9 - 40.0))
					h += dunes * (0.25 + (1.0 - dn) * 0.9)
					mask.a = clampf(dunes * 1.6, 0.0, 1.0)
				# --- wetland -----------------------------------------------------
				# Salt marsh behind the dunes; black fen round Blackmere.
				var wn: float = _wet.get_noise_2d(x * 0.25, z * 0.25)
				var sm: float = bw[Biome.COAST] * (1.0 - cliffy) * smoothstep(2.5, 4.5, shore) * (1.0 - smoothstep(8.0, 13.0, shore)) * smoothstep(-0.25, 0.1, wn)
				var fen: float = bw[Biome.FEN] * smoothstep(-0.35, 0.05, wn) * smoothstep(0.7, 0.95, land)
				wet = clampf(maxf(sm, fen) * 1.3, 0.0, 1.0)
				salt = sm / maxf(sm + fen, 0.001)
				if wet > 0.0:
					var pools: float = _wet.get_noise_2d(x, z)
					h = lerpf(h, 0.16 + pools * 0.42, wet * smoothstep(0.55, 0.85, land))
				# --- settlements, woods, moor ---------------------------------------
				var wx: Vector2 = Vector2(x, z)
				var near: float = 0.0
				var nn: float = _hills.get_noise_2d(x * 1.7, z * 1.7)
				for si: int in seat_w.size():
					var d: float = seat_w[si].distance_to(wx) + nn * 9.0
					near = maxf(near, 1.0 - smoothstep(seat_r[si] * 0.35, seat_r[si], d))
				for hm: Dictionary in hamlets:
					var d2: float = (hm["w"] as Vector2).distance_to(wx) + nn * 5.0
					if d2 < 16.0:
						near = maxf(near, 1.0 - smoothstep(4.5, 13.0, d2))
				var share: float = 0.0
				for b: int in BIOMES:
					share += bw[b] * FARM_SHARE[b]
				mask.b = clampf(near * share * 1.25, 0.0, 1.0) * (1.0 - wet)
				var thr: float = 0.0
				for b: int in BIOMES:
					thr += bw[b] * FOREST_THRESHOLD[b]
				var woods: float = smoothstep(thr, thr + 0.045, _woods.get_noise_2d(x, z))
				var glade: float = smoothstep(0.38, 0.46, _glade.get_noise_2d(x, z)) * (0.35 + bw[Biome.FOREST] * 0.65)
				woods *= 1.0 - glade
				woods *= 1.0 - smoothstep(9.0, 13.0, h)          # tree line
				woods *= 1.0 - wet
				woods *= 1.0 - smoothstep(0.15, 0.6, near) * 0.97
				woods *= 1.0 - mask.a
				mask.g = clampf(woods, 0.0, 1.0)
				mask.r = bw[Biome.MOUNTAIN]
				# Moor and heath on the high ground (the plains keep their grass).
				var moor_k: float = 1.0 - bw[Biome.PLAINS] * 0.8 - bw[Biome.HEARTLAND] * 0.6
				moor = smoothstep(5.0, 8.5, h + hills * 1.5) * maxf(moor_k, 0.0) * (1.0 - mask.g) * (1.0 - mask.b) * (1.0 - smoothstep(13.0, 17.0, h))
			_h[i] = h
			_mask[i] = mask
			_aux[i] = Vector2(wet, salt)
			_aux2[i] = Vector2(moor, 1.0 - smoothstep(1.2, 3.5, (1.0 - edge) * 50.0))
			_crag[i] = scarp_rock

func _idx(ix: int, iz: int) -> int:
	return clampi(iz, 0, _n - 1) * _n + clampi(ix, 0, _n - 1)

func _to_grid(xz: Vector2) -> Vector2i:
	return Vector2i(clampi(int(round((xz.x + HALF) / STEP)), 0, _n - 1), clampi(int(round((xz.y + HALF) / STEP)), 0, _n - 1))

func _grid_world(ix: int, iz: int) -> Vector2:
	return Vector2(-HALF + float(ix) * STEP, -HALF + float(iz) * STEP)

func _flatten_seats() -> void:
	for hm: Dictionary in hamlets:
		var hw: Vector2 = hm["w"]
		hm["base"] = _flatten_at(hw, 3.2, maxf(height_at(hw), 0.9))
	for s: Dictionary in seats:
		var w: Vector2 = map_to_world(s["map_pos"])
		seat_world[s["key"]] = Vector3(w.x, _flatten_at(w, 7.0, maxf(height_at(w), 1.0)), w.y)

## Levels the ground round a settlement (and keeps scatter off it). Returns the level.
func _flatten_at(w: Vector2, r: float, base: float) -> float:
	var g: Vector2i = _to_grid(w)
	var cells: int = int(ceil((r + 4.0) / STEP))
	for dz: int in range(-cells, cells + 1):
		for dx: int in range(-cells, cells + 1):
			var ix: int = g.x + dx
			var iz: int = g.y + dz
			if ix < 0 or iz < 0 or ix >= _n or iz >= _n:
				continue
			var p: Vector2 = _grid_world(ix, iz)
			var d: float = p.distance_to(w)
			var t: float = 1.0 - smoothstep(r * 0.55, r + 4.0, d)
			var i: int = iz * _n + ix
			_h[i] = lerpf(_h[i], base, t)
			if d < r * 0.9:
				_keep[i] = 1
			if d < r + 2.0:
				_aux[i] = _aux[i] * smoothstep(r * 0.5, r + 2.0, d)
	return base

func _compute_normals() -> void:
	_normals.resize(_n * _n)
	for iz: int in _n:
		for ix: int in _n:
			var hl: float = _h[_idx(ix - 1, iz)]
			var hr: float = _h[_idx(ix + 1, iz)]
			var hd: float = _h[_idx(ix, iz - 1)]
			var hu: float = _h[_idx(ix, iz + 1)]
			_normals[iz * _n + ix] = Vector3(hl - hr, 2.0 * STEP, hd - hu).normalized()
	# Two light blur passes: soft, sculpted shading instead of triangle facets.
	for pass_i: int in 2:
		var src: PackedVector3Array = _normals.duplicate()
		for iz: int in range(1, _n - 1):
			for ix: int in range(1, _n - 1):
				var i: int = iz * _n + ix
				var acc: Vector3 = src[i] * 4.0 + src[i - 1] + src[i + 1] + src[i - _n] + src[i + _n]
				_normals[i] = acc.normalized()

func _build_mesh() -> void:
	var verts: PackedVector3Array = PackedVector3Array()
	verts.resize(_n * _n)
	for iz: int in _n:
		for ix: int in _n:
			var i: int = iz * _n + ix
			var p: Vector2 = _grid_world(ix, iz)
			verts[i] = Vector3(p.x, _h[i], p.y)
	var idx: PackedInt32Array = PackedInt32Array()
	idx.resize((_n - 1) * (_n - 1) * 6)
	var k: int = 0
	for iz: int in _n - 1:
		for ix: int in _n - 1:
			var a: int = iz * _n + ix
			var b: int = a + 1
			var c: int = a + _n
			var d: int = c + 1
			idx[k] = a
			idx[k + 1] = b
			idx[k + 2] = c
			idx[k + 3] = b
			idx[k + 4] = d
			idx[k + 5] = c
			k += 6
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = _normals
	arrays[Mesh.ARRAY_COLOR] = _mask
	arrays[Mesh.ARRAY_TEX_UV] = _aux
	arrays[Mesh.ARRAY_TEX_UV2] = _aux2
	arrays[Mesh.ARRAY_INDEX] = idx
	var am: ArrayMesh = ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = "Land"
	mi.mesh = am
	mi.material_override = material
	add_child(mi)
	var floor_mi: MeshInstance3D = MeshInstance3D.new()
	floor_mi.name = "SeaFloor"
	var pm: PlaneMesh = PlaneMesh.new()
	pm.size = Vector2(1400, 1400)
	floor_mi.mesh = pm
	var fm: StandardMaterial3D = StandardMaterial3D.new()
	fm.albedo_color = Color(0.04, 0.07, 0.08)
	fm.roughness = 1.0
	floor_mi.material_override = fm
	floor_mi.position.y = SEA_FLOOR - 0.02
	floor_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(floor_mi)

func _build_water() -> void:
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = "Sea"
	var pm: PlaneMesh = PlaneMesh.new()
	pm.size = Vector2(1400, 1400)
	mi.mesh = pm
	var wm: ShaderMaterial = ShaderMaterial.new()
	wm.shader = preload("res://scenes/realm/shaders/realm_water.gdshader")
	mi.material_override = wm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	for l: Dictionary in lakes:
		_lake_mesh(l)

# ======================================================================= pathing

## Dijkstra on the vertex grid subsampled by `sub` (8-connected, binary heap).
## to_fn(world_xz) -> bool marks goals; cost_fn(a_idx, b_idx, len) -> float (INF = blocked).
func _grid_path(from: Vector2, to_fn: Callable, cost_fn: Callable, sub: int) -> PackedVector2Array:
	var gn: int = (_n - 1) / sub + 1
	var start: Vector2i = _to_grid(from) / sub
	var dist: PackedFloat32Array = PackedFloat32Array()
	dist.resize(gn * gn)
	dist.fill(INF)
	var prev: PackedInt32Array = PackedInt32Array()
	prev.resize(gn * gn)
	prev.fill(-1)
	var s: int = start.y * gn + start.x
	dist[s] = 0.0
	var heap: Array[Vector2] = [Vector2(0.0, float(s))]
	var goal: int = -1
	var dirs: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
		Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]
	while not heap.is_empty():
		var top: Vector2 = _heap_pop(heap)
		var cur: int = int(top.y)
		if top.x > dist[cur]:
			continue
		var cx: int = cur % gn
		var cz: int = cur / gn
		if cur != s and bool(to_fn.call(_grid_world(cx * sub, cz * sub))):
			goal = cur
			break
		var ci: int = _idx(cx * sub, cz * sub)
		for d: Vector2i in dirs:
			var nx: int = cx + d.x
			var nz: int = cz + d.y
			if nx < 0 or nz < 0 or nx >= gn or nz >= gn:
				continue
			var ni: int = _idx(nx * sub, nz * sub)
			var step_len: float = (1.4142 if d.x != 0 and d.y != 0 else 1.0) * STEP * float(sub)
			var c: float = float(cost_fn.call(ci, ni, step_len))
			if c == INF:
				continue
			var nd: float = dist[cur] + c
			var nk: int = nz * gn + nx
			if nd < dist[nk]:
				dist[nk] = nd
				prev[nk] = cur
				_heap_push(heap, Vector2(nd, float(nk)))
	var out: PackedVector2Array = PackedVector2Array()
	if goal < 0:
		return out
	var k: int = goal
	while k >= 0:
		out.append(_grid_world((k % gn) * sub, (k / gn) * sub))
		k = prev[k]
	out.reverse()
	return out

func _heap_push(heap: Array[Vector2], v: Vector2) -> void:
	heap.append(v)
	var i: int = heap.size() - 1
	while i > 0:
		var p: int = (i - 1) / 2
		if heap[p].x <= heap[i].x:
			break
		var t: Vector2 = heap[p]
		heap[p] = heap[i]
		heap[i] = t
		i = p

func _heap_pop(heap: Array[Vector2]) -> Vector2:
	var top: Vector2 = heap[0]
	var last: Vector2 = heap.pop_back()
	if heap.is_empty():
		return top
	heap[0] = last
	var i: int = 0
	var n: int = heap.size()
	while true:
		var l: int = i * 2 + 1
		var r: int = l + 1
		var m: int = i
		if l < n and heap[l].x < heap[m].x:
			m = l
		if r < n and heap[r].x < heap[m].x:
			m = r
		if m == i:
			break
		var t: Vector2 = heap[m]
		heap[m] = heap[i]
		heap[i] = t
		i = m
	return top

func _chaikin(pts: PackedVector2Array, iterations: int) -> PackedVector2Array:
	var cur: PackedVector2Array = pts
	for _it: int in iterations:
		if cur.size() < 3:
			return cur
		var nxt: PackedVector2Array = PackedVector2Array([cur[0]])
		for i: int in cur.size() - 1:
			nxt.append(cur[i].lerp(cur[i + 1], 0.25))
			nxt.append(cur[i].lerp(cur[i + 1], 0.75))
		nxt.append(cur[cur.size() - 1])
		cur = nxt
	return cur

func _resample(pts: PackedVector2Array, spacing: float) -> PackedVector2Array:
	if pts.size() < 2:
		return pts
	var out: PackedVector2Array = PackedVector2Array([pts[0]])
	var carry: float = 0.0
	for i: int in pts.size() - 1:
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[i + 1]
		var seg: float = a.distance_to(b)
		if seg < 0.0001:
			continue
		var t: float = spacing - carry
		while t <= seg:
			out.append(a.lerp(b, t / seg))
			t += spacing
		carry = seg - (t - spacing)
	out.append(pts[pts.size() - 1])
	return out

# ======================================================================= river

## Rivers run from the high ground to the sea (or into a larger river):
## the highlands always feed one; the seed adds one or two more from the
## highest hills elsewhere.
func _rivers() -> void:
	rivers.clear()
	river_path = PackedVector3Array()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = world_seed * 13 + 1
	var springs: Array[Vector2] = []
	for s: Dictionary in seats:
		if s["terrain"] == &"mountain":
			var sp: Vector2 = s["map_pos"]
			var out: Vector2 = (sp - Vector2(50, 50)).normalized()
			var side: float = 1.0 if rng.randf() < 0.5 else -1.0
			springs.append(map_to_world(sp + Vector2(out.y, -out.x) * 9.0 * side + out * 2.0))
	# the highest open ground elsewhere, far from other springs and the seats
	var extra: int = 1 + (1 if rng.randf() < 0.6 else 0)
	var cands: Array[Vector3] = []
	for k: int in 500:
		var w: Vector2 = Vector2(rng.randf_range(-HALF * 0.8, HALF * 0.8), rng.randf_range(-HALF * 0.8, HALF * 0.8))
		var h: float = height_at(w)
		if h < 3.0 or h > 14.0:
			continue
		cands.append(Vector3(w.x, w.y, h + rng.randf() * 2.0))
	cands.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.z > b.z)
	for c: Vector3 in cands:
		if extra <= 0:
			break
		var w2: Vector2 = Vector2(c.x, c.y)
		var ok: bool = true
		for o: Vector2 in springs:
			if o.distance_to(w2) < 70.0:
				ok = false
		for s: Dictionary in seats:
			if map_to_world(s["map_pos"] as Vector2).distance_to(w2) < 18.0:
				ok = false
		if ok:
			springs.append(w2)
			extra -= 1
	for i: int in springs.size():
		_river_from(springs[i], 1.9 if i == 0 else 1.4)

func _river_from(spring: Vector2, max_w: float) -> void:
	var seat_ws: Array[Vector2] = []
	for s: Dictionary in seats:
		seat_ws.append(map_to_world(s["map_pos"]))
	for hm: Dictionary in hamlets:
		seat_ws.append(hm["w"] as Vector2)
	var start: Vector2 = spring
	var to_fn: Callable = func(w: Vector2) -> bool:
		if height_at(w) < -0.5:
			return true
		var g: Vector2i = _to_grid(w)
		return _wet_cells[g.y * _n + g.x] == 1 and w.distance_to(start) > 12.0
	var cost_fn: Callable = func(a: int, b: int, len: float) -> float:
		if _wet_cells[b] == 2:
			return INF
		var hb: float = _h[b]
		var up: float = maxf(0.0, hb - _h[a])
		var c: float = len * (1.0 + up * 6.0 + maxf(hb, 0.0) * 0.25)
		var bw: Vector2 = _grid_world(b % _n, b / _n)
		for si: int in seat_ws.size():
			var d: float = bw.distance_to(seat_ws[si])
			var rr: float = 12.0 if si < seats.size() else 6.0
			if d < rr:
				c += (rr - d) * 3.0
		c += (_detail.get_noise_2d(bw.x * 0.7, bw.y * 0.7) + 1.0) * len * 0.8
		# broad meanders where the ground is flat
		c += (_wet.get_noise_2d(bw.x * 0.3 + 77.0, bw.y * 0.3) + 1.0) * len * 2.2 * (1.0 - smoothstep(1.0, 4.0, up * 10.0))
		return c
	var path: PackedVector2Array = _grid_path(spring, to_fn, cost_fn, 3)
	if path.size() < 4:
		return
	path = _meander(_resample(_chaikin(path, 3), 1.0))
	var surf: PackedFloat32Array = PackedFloat32Array()
	surf.resize(path.size())
	var running: float = height_at(path[0]) - 0.4
	for i: int in path.size():
		running = minf(running, height_at(path[i]) - 0.4)
		surf[i] = maxf(running, 0.04)
	var widths: PackedFloat32Array = PackedFloat32Array()
	widths.resize(path.size())
	for i: int in path.size():
		widths[i] = lerpf(0.55, max_w, float(i) / float(path.size() - 1))
	_carve(path, surf, widths)
	var p3: PackedVector3Array = PackedVector3Array()
	for i: int in path.size():
		p3.append(Vector3(path[i].x, surf[i], path[i].y))
	rivers.append(p3)
	if river_path.is_empty():
		river_path = p3
	_river_mesh(path, surf, widths)

## Rivers on low, flat ground swing in wide bends (the grid search alone
## runs them dead straight across the fens).
func _meander(path: PackedVector2Array) -> PackedVector2Array:
	var out: PackedVector2Array = PackedVector2Array()
	var along: float = 0.0
	var n: int = path.size()
	for i: int in n:
		if i > 0:
			along += path[i].distance_to(path[i - 1])
		var a: Vector2 = path[maxi(i - 2, 0)]
		var b: Vector2 = path[mini(i + 2, n - 1)]
		var dir: Vector2 = (b - a).normalized()
		var nrm: Vector2 = Vector2(-dir.y, dir.x)
		var flat: float = 1.0 - smoothstep(1.2, 4.0, height_at(path[i]))
		var taper: float = smoothstep(0.0, 10.0, along) * smoothstep(0.0, 8.0, float(n - 1 - i))
		var off: float = (sin(along * 0.15 + float(world_seed % 17)) * 0.7 + _wet.get_noise_1d(along * 0.5) * 0.6) * 8.0
		var p: Vector2 = path[i] + nrm * off * flat * taper
		# never swing into the sea or a lake
		if height_at(p) < -0.3 or _wet_cells[_idx(_to_grid(p).x, _to_grid(p).y)] == 2:
			p = path[i]
		out.append(p)
	return _resample(_chaikin(out, 2), 1.0)

## Meres and lakes: a mere beside Blackmere, a tarn in the highlands and a
## few more on flat ground, seeded. Each gets a raised rim and its own water.
func _lakes() -> void:
	lakes.clear()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = world_seed * 17 + 3
	var want: int = 3 + rng.randi_range(0, 2)
	var cands: Array[Vector3] = []          # x, z, radius
	for i: int in seats.size():
		if _seat_biome[i] == Biome.FEN:
			var sw: Vector2 = map_to_world(seats[i]["map_pos"] as Vector2)
			for k: int in 12:
				var a: float = rng.randf() * TAU
				var w: Vector2 = sw + Vector2(cos(a), sin(a)) * rng.randf_range(14.0, 20.0)
				cands.append(Vector3(w.x, w.y, rng.randf_range(6.0, 8.5)))
			want += 1
	for k: int in 500:
		cands.append(Vector3(rng.randf_range(-HALF * 0.78, HALF * 0.78), rng.randf_range(-HALF * 0.78, HALF * 0.78), rng.randf_range(3.2, 6.5)))
	var others: Array[Vector2] = []
	for s: Dictionary in seats:
		others.append(map_to_world(s["map_pos"] as Vector2))
	for c: Vector3 in cands:
		if lakes.size() >= want:
			break
		var w: Vector2 = Vector2(c.x, c.y)
		var r: float = c.z
		var h: float = height_at(w)
		if h < 0.9 or h > 12.0:
			continue
		var gi: Vector2i = _to_grid(w)
		if _aux[gi.y * _n + gi.x].x > 0.3:
			continue
		var ok: bool = true
		for o: Vector2 in others:
			if o.distance_to(w) < r + 13.0:
				ok = false
		for hm: Dictionary in hamlets:
			if (hm["w"] as Vector2).distance_to(w) < r + 6.0:
				ok = false
		for l: Dictionary in lakes:
			if (l["c"] as Vector2).distance_to(w) < 34.0:
				ok = false
		if not ok:
			continue
		# flat enough: the rim varies little
		var lo: float = INF
		var hi: float = -INF
		for k: int in 16:
			var a: float = TAU * float(k) / 16.0
			var rh: float = height_at(w + Vector2(cos(a), sin(a)) * (r + 1.5))
			lo = minf(lo, rh)
			hi = maxf(hi, rh)
		if hi - lo > 2.4 or lo < 0.6:
			continue
		var level: float = lo - 0.2
		_carve_lake(w, r, level)
		lakes.append({"c": w, "r": r, "level": level})

func _carve_lake(c: Vector2, r: float, level: float) -> void:
	var g: Vector2i = _to_grid(c)
	var cells: int = int(ceil((r * 1.35 + 4.0) / STEP))
	for dz: int in range(-cells, cells + 1):
		for dx: int in range(-cells, cells + 1):
			var ix: int = g.x + dx
			var iz: int = g.y + dz
			if ix < 0 or iz < 0 or ix >= _n or iz >= _n:
				continue
			var p: Vector2 = _grid_world(ix, iz)
			var v: Vector2 = p - c
			var re: float = _lake_shore(c, r, atan2(v.y, v.x))
			var d: float = v.length()
			var i: int = iz * _n + ix
			if d < re:
				var bed: float = level - 0.35 - 1.6 * pow(1.0 - d / re, 0.6)
				_h[i] = minf(_h[i], bed)
				_wet_cells[i] = 2
				_keep[i] = 1
				_mask[i] = Color(_mask[i].r, 0.0, 0.0, 0.0)
				_aux[i] = Vector2.ZERO
			elif d < re + 3.5:
				# rim: at least a little above the water; reeds and wet ground
				var t: float = (d - re) / 3.5
				_h[i] = maxf(_h[i], level + 0.12 + t * 0.4)
				var mk: Color = _mask[i]
				mk.g *= smoothstep(0.3, 1.0, t)
				mk.b *= t
				_mask[i] = mk
				_aux[i] = Vector2(maxf(_aux[i].x, (1.0 - t) * 0.6), _aux[i].y)
				if t < 0.3:
					_keep[i] = 1

## Irregular shore radius at angle a.
func _lake_shore(c: Vector2, r: float, a: float) -> float:
	var ph: float = float(absi(hash(c)) % 1000) * 0.01
	return r * (1.0 + 0.22 * sin(a * 3.0 + ph) + 0.12 * sin(a * 5.0 + ph * 2.3))

func _lake_mesh(l: Dictionary) -> void:
	var c: Vector2 = l["c"]
	var lr: float = float(l["r"])
	var y: float = float(l["level"])
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var seg: int = 40
	for k: int in seg:
		var a0: float = TAU * float(k) / float(seg)
		var a1: float = TAU * float(k + 1) / float(seg)
		var r0: float = _lake_shore(c, lr, a0) + 1.8
		var r1: float = _lake_shore(c, lr, a1) + 1.8
		for v: Vector3 in [Vector3(c.x, y, c.y), Vector3(c.x + cos(a1) * r1, y, c.y + sin(a1) * r1), Vector3(c.x + cos(a0) * r0, y, c.y + sin(a0) * r0)]:
			st.set_normal(Vector3.UP)
			st.set_uv(Vector2(v.x, v.z) * 0.1)
			st.add_vertex(v)
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = "Lake"
	mi.mesh = st.commit()
	var wm: ShaderMaterial = ShaderMaterial.new()
	wm.shader = preload("res://scenes/realm/shaders/realm_water.gdshader")
	wm.set_shader_parameter(&"alpha", 0.94)
	wm.set_shader_parameter(&"deep", Color(0.04, 0.07, 0.075))
	wm.set_shader_parameter(&"shallow", Color(0.09, 0.14, 0.13))
	mi.material_override = wm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)

func _carve(path: PackedVector2Array, surf: PackedFloat32Array, widths: PackedFloat32Array) -> void:
	var bank: float = 6.5
	for i: int in path.size():
		var g: Vector2i = _to_grid(path[i])
		var r: int = int(ceil((widths[i] + bank) / STEP))
		for dz: int in range(-r, r + 1):
			for dx: int in range(-r, r + 1):
				var ix: int = g.x + dx
				var iz: int = g.y + dz
				if ix < 0 or iz < 0 or ix >= _n or iz >= _n:
					continue
				var d: float = _grid_world(ix, iz).distance_to(path[i])
				if d > widths[i] + bank:
					continue
				var t: float = 1.0 - smoothstep(widths[i] * 0.7, widths[i] + bank, d)
				var k: int = iz * _n + ix
				var target: float = lerpf(_h[k], surf[i] - 0.55, t)
				if d > widths[i] * 1.1:
					target = maxf(target, minf(_h[k], 0.08))   # banks stay dry ground
				if target < _h[k]:
					_h[k] = target
				if d < widths[i] + 1.5:
					_keep[k] = 1
				if d < widths[i] + 0.4 and _wet_cells[k] == 0:
					_wet_cells[k] = 1
					_mask[k] = Color(_mask[k].r, 0.0, _mask[k].b * 0.3, 0.0)

func _river_mesh(path: PackedVector2Array, surf: PackedFloat32Array, widths: PackedFloat32Array) -> void:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var along: float = 0.0
	var prev_l: Vector3 = Vector3.ZERO
	var prev_r: Vector3 = Vector3.ZERO
	var prev_u: float = 0.0
	for i: int in path.size():
		var a: Vector2 = path[maxi(i - 1, 0)]
		var b: Vector2 = path[mini(i + 1, path.size() - 1)]
		var dir: Vector2 = (b - a).normalized()
		var nrm: Vector2 = Vector2(-dir.y, dir.x) * (widths[i] + 0.35)
		var y: float = surf[i]
		var l: Vector3 = Vector3(path[i].x + nrm.x, y, path[i].y + nrm.y)
		var r: Vector3 = Vector3(path[i].x - nrm.x, y, path[i].y - nrm.y)
		if i > 0:
			along += path[i].distance_to(path[i - 1])
			var u: float = along / 6.0
			for v: Array in [[prev_l, Vector2(prev_u, 0)], [prev_r, Vector2(prev_u, 1)], [r, Vector2(u, 1)],
					[prev_l, Vector2(prev_u, 0)], [r, Vector2(u, 1)], [l, Vector2(u, 0)]]:
				st.set_normal(Vector3.UP)
				st.set_uv(v[1] as Vector2)
				st.add_vertex(v[0] as Vector3)
			prev_u = u
		prev_l = l
		prev_r = r
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = "River"
	mi.mesh = st.commit()
	var wm: ShaderMaterial = ShaderMaterial.new()
	wm.shader = preload("res://scenes/realm/shaders/realm_water.gdshader")
	wm.set_shader_parameter(&"flow", 1.2)
	wm.set_shader_parameter(&"alpha", 0.92)
	wm.set_shader_parameter(&"shallow", Color(0.13, 0.22, 0.22))
	mi.material_override = wm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)

# ======================================================================= roads

## roads: [{key, a_pos: Vector2 (map), b_pos: Vector2 (map), level: 0..3, wear: 0..100}]
## New roads are routed once (cached); level/wear changes ease in over time.
func set_roads(list: Array[Dictionary]) -> void:
	var seen: Dictionary = {}
	for r: Dictionary in list:
		var key: String = String(r.get("key", ""))
		if key == "":
			continue
		seen[key] = true
		var level: float = clampf(float(r.get("level", 1)), 0.0, 3.0)
		# Wear (0..100, trail >= 15, road >= 45, king's road >= 85) maps to a
		# continuous visual level so growth reads smoothly between thresholds.
		var target: float = clampf(wear_to_level(float(r.get("wear", 50.0))), level - 0.5, level + 0.95)
		if bool(r.get("old_way", false)):
			target = 3.0
		target = clampf(target, 0.0, 3.0)
		if not _roads.has(key):
			var pts: PackedVector3Array = _route_road(r.get("a_pos", Vector2.ZERO) as Vector2, r.get("b_pos", Vector2.ZERO) as Vector2)
			if pts.size() < 2:
				continue
			var mi: MeshInstance3D = MeshInstance3D.new()
			mi.name = "Road_" + key.validate_node_name()
			mi.mesh = _ribbon(pts, 0.9)
			var mat: ShaderMaterial = ShaderMaterial.new()
			mat.shader = _road_shader
			mat.render_priority = -1
			mat.set_shader_parameter(&"level", 0.0)
			if _cobble_tex != null:
				mat.set_shader_parameter(&"cobble_tex", _cobble_tex)
				mat.set_shader_parameter(&"use_cobble_tex", true)
			mi.material_override = mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_road_holder.add_child(mi)
			_roads[key] = {"mi": mi, "mat": mat, "pts": pts, "level": 0.0, "target": target,
				"a": r.get("a_pos", Vector2.ZERO), "b": r.get("b_pos", Vector2.ZERO),
				"crossings": _build_crossings(pts, key)}
		else:
			(_roads[key] as Dictionary)["target"] = target
	for key: Variant in _roads.keys():
		if not seen.has(key):
			(_roads[key] as Dictionary)["target"] = 0.0   # fades out, freed in update_roads
	road_paths.clear()
	for key: Variant in _roads:
		road_paths.append((_roads[key] as Dictionary)["pts"] as PackedVector3Array)
	_update_road_mask()

# ---- settlement ground -----------------------------------------------------------
# Nothing is farmed under buildings: every settlement, castle and camp clears
# the crop strips (and the woods floor and marsh) from its footprint plus a
# margin, and lays trodden earth and a green (r) with cobbles or packed
# gravel at seats and castles (g). Fields start outside the margin.
const GROUND_RES: int = 512
const GROUND_MARGIN: float = 2.5
var _ground_spots: Array[Vector4] = []    # x, z, yard radius, paved radius
var _ground_img: Image
var _ground_tex: ImageTexture

## Clears farmland round a footprint at `w` (world xz): yard out to `r`,
## cobbles / gravel out to `paved`. Also hides trees standing on it.
func add_ground(w: Vector2, r: float, paved: float = 0.0) -> void:
	_ground_spots.append(Vector4(w.x, w.y, r, paved))
	if _ground_img != null:
		_paint_ground(_ground_spots[_ground_spots.size() - 1])
		_ground_tex.update(_ground_img)
		_clear_trees(w, r * 0.85)

func _update_ground_mask() -> void:
	_ground_img = Image.create(GROUND_RES, GROUND_RES, false, Image.FORMAT_RG8)
	_ground_img.fill(Color(0, 0, 0))
	for sp: Vector4 in _ground_spots:
		_paint_ground(sp)
	_ground_tex = ImageTexture.create_from_image(_ground_img)
	material.set_shader_parameter(&"ground_mask", _ground_tex)

func _paint_ground(sp: Vector4) -> void:
	var px: float = float(GROUND_RES) / (HALF * 2.0)
	var outer: float = sp.z + GROUND_MARGIN
	var cx: float = (sp.x + HALF) * px
	var cz: float = (sp.y + HALF) * px
	var rad: int = int(ceil(outer * px)) + 1
	for dz: int in range(-rad, rad + 1):
		for dx: int in range(-rad, rad + 1):
			var x: int = int(cx) + dx
			var z: int = int(cz) + dz
			if x < 0 or z < 0 or x >= GROUND_RES or z >= GROUND_RES:
				continue
			var d: float = Vector2(float(x) + 0.5 - cx, float(z) + 0.5 - cz).length() / px
			# a ragged edge, not a stamped disc
			d += sin(atan2(float(dz), float(dx)) * 5.0 + sp.x) * sp.z * 0.08
			var yard: float = 1.0 - smoothstep(sp.z, outer, d)
			var pave: float = 0.0 if sp.w <= 0.0 else 1.0 - smoothstep(sp.w * 0.85, sp.w + 0.6, d)
			var o: Color = _ground_img.get_pixel(x, z)
			_ground_img.set_pixel(x, z, Color(maxf(o.r, yard), maxf(o.g, pave), 0.0))

## Hides scattered trees inside a footprint added after the map was built
## (a fief castle raised in a wood).
func _clear_trees(w: Vector2, r: float) -> void:
	var holder: Node = get_node_or_null("Trees")
	if holder == null:
		return
	for c: Node in holder.get_children():
		var mmi: MultiMeshInstance3D = c as MultiMeshInstance3D
		if mmi == null or mmi.multimesh == null:
			continue
		var mm: MultiMesh = mmi.multimesh
		var box: AABB = mm.get_aabb().grow(r)
		if not box.has_point(Vector3(w.x, box.get_center().y, w.y)):
			continue
		for i: int in mm.instance_count:
			var xf: Transform3D = mm.get_instance_transform(i)
			if Vector2(xf.origin.x, xf.origin.z).distance_to(w) < r:
				mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * 0.0001), xf.origin))

## Farmland follows the roads: a soft proximity mask of every road that is at
## least a worn trail, rebuilt only when that set changes.
var _road_mask_sig: String = ""
func _update_road_mask() -> void:
	var keys: PackedStringArray = PackedStringArray()
	for key: Variant in _roads:
		if float((_roads[key] as Dictionary)["target"]) >= 0.8:
			keys.append(String(key))
	keys.sort()
	var sig: String = ",".join(keys)
	if sig == _road_mask_sig and _road_tex != null:
		return
	_road_mask_sig = sig
	var res: int = 160
	road_mask = Image.create(res, res, false, Image.FORMAT_L8)
	road_mask.fill(Color(0, 0, 0))
	var px: float = float(res) / (HALF * 2.0)
	var rad: int = 4
	for key: String in keys:
		var pts: PackedVector3Array = (_roads[key] as Dictionary)["pts"]
		for i: int in range(0, pts.size(), 3):
			var cx: int = int((pts[i].x + HALF) * px)
			var cz: int = int((pts[i].z + HALF) * px)
			for dz: int in range(-rad, rad + 1):
				for dx: int in range(-rad, rad + 1):
					var x: int = cx + dx
					var z: int = cz + dz
					if x < 0 or z < 0 or x >= res or z >= res:
						continue
					var v: float = clampf(1.0 - sqrt(float(dx * dx + dz * dz)) / float(rad), 0.0, 1.0)
					if v > road_mask.get_pixel(x, z).r:
						road_mask.set_pixel(x, z, Color(v, v, v))
	if _road_tex == null:
		_road_tex = ImageTexture.create_from_image(road_mask)
	else:
		_road_tex.update(road_mask)
	material.set_shader_parameter(&"road_mask", _road_tex)
	material.set_shader_parameter(&"map_half", HALF)

static func wear_to_level(wear: float) -> float:
	if wear < 15.0:
		return wear / 15.0
	if wear < 45.0:
		return 1.0 + (wear - 15.0) / 30.0
	if wear < 85.0:
		return 2.0 + (wear - 45.0) / 40.0
	return 3.0

func update_roads(delta: float) -> void:
	for key: Variant in _roads.keys():
		var r: Dictionary = _roads[key]
		var cur: float = r["level"]
		var tgt: float = r["target"]
		if is_equal_approx(cur, tgt):
			continue
		cur = move_toward(cur, tgt, ROAD_EASE * delta)
		r["level"] = cur
		(r["mat"] as ShaderMaterial).set_shader_parameter(&"level", cur)
		_show_crossings(r)
		if cur <= 0.0 and tgt <= 0.0:
			(r["mi"] as Node).queue_free()
			for c: Variant in (r.get("crossings", []) as Array):
				for n: Variant in (c as Array):
					(n as Node).queue_free()
			_roads.erase(key)

## Snap road visuals to their targets immediately (first build / tests).
func settle_roads() -> void:
	for key: Variant in _roads:
		var r: Dictionary = _roads[key]
		r["level"] = r["target"]
		(r["mat"] as ShaderMaterial).set_shader_parameter(&"level", float(r["target"]))
		_show_crossings(r)

func road_level(key: String) -> float:
	return float((_roads[key] as Dictionary)["level"]) if _roads.has(key) else -1.0

func road_points(key: String) -> PackedVector3Array:
	return (_roads[key] as Dictionary)["pts"] if _roads.has(key) else PackedVector3Array()

## Road polyline between two map points if a road links them (either way), else [].
func road_between(a: Vector2, b: Vector2) -> PackedVector3Array:
	for key: Variant in _roads:
		var r: Dictionary = _roads[key]
		var ra: Vector2 = r["a"]
		var rb: Vector2 = r["b"]
		if ra.distance_to(a) < 3.0 and rb.distance_to(b) < 3.0:
			return r["pts"]
		if ra.distance_to(b) < 3.0 and rb.distance_to(a) < 3.0:
			var rev: PackedVector3Array = (r["pts"] as PackedVector3Array).duplicate()
			rev.reverse()
			return rev
	return PackedVector3Array()

## World polyline for a map-space path: follows a road where one links two
## consecutive points, else a straight line draped over the ground.
func world_path(map_pts: PackedVector2Array) -> PackedVector3Array:
	var out: PackedVector3Array = PackedVector3Array()
	for i: int in range(1, map_pts.size()):
		var seg: PackedVector3Array = road_between(map_pts[i - 1], map_pts[i])
		if seg.is_empty():
			var a: Vector2 = map_to_world(map_pts[i - 1])
			var b: Vector2 = map_to_world(map_pts[i])
			var n: int = maxi(1, int(a.distance_to(b) / 1.5))
			for k: int in n + 1:
				var w: Vector2 = a.lerp(b, float(k) / float(n))
				seg.append(Vector3(w.x, surface_at(w) + 0.08, w.y))
		var start: int = 1 if not out.is_empty() else 0
		for k: int in range(start, seg.size()):
			out.append(seg[k])
	if out.is_empty() and map_pts.size() == 1:
		var w: Vector2 = map_to_world(map_pts[0])
		out.append(Vector3(w.x, surface_at(w), w.y))
	return out

func _route_road(a_map: Vector2, b_map: Vector2) -> PackedVector3Array:
	var from: Vector2 = map_to_world(a_map)
	var to2: Vector2 = map_to_world(b_map)
	var to_fn: Callable = func(w: Vector2) -> bool: return w.distance_to(to2) < 2.5
	var cost_fn: Callable = func(a: int, b: int, len: float) -> float:
		var wc: int = _wet_cells[b]
		if wc == 2:
			return INF                         # lakes: go round
		var hb: float = _h[b]
		if wc == 0 and hb < 0.05:
			return INF                         # sea and marsh pools
		var slope: float = absf(hb - _h[a]) / len
		var c: float = len * (1.0 + slope * slope * 40.0 + slope * 4.0 + maxf(hb - 5.0, 0.0) * 0.15)
		if wc == 1:
			c += 5.0                           # cross rivers rarely: at a ford or bridge
		return c * (1.0 + _aux[b].x * 1.5)     # causeways over the fen cost more
	var path: PackedVector2Array = _grid_path(from, to_fn, cost_fn, 2)
	if path.size() < 2:
		return PackedVector3Array()
	path[0] = from
	path.append(to2)
	path = _resample(_chaikin(path, 3), 0.6)
	var pts: PackedVector3Array = PackedVector3Array()
	for p: Vector2 in path:
		pts.append(Vector3(p.x, surface_at(p) + 0.08, p.y))
	return pts

# ---- fords and bridges ----------------------------------------------------------
## Where a road meets a river: a ford (stepping stones) while it is a trail,
## a stone bridge once it is a proper road (level >= BRIDGE_LEVEL).
const BRIDGE_LEVEL: float = 1.5

## Returns [[bridge: Node3D, ford: Node3D], ...] for each river crossing.
func _build_crossings(pts: PackedVector3Array, key: String) -> Array:
	var out: Array = []
	var i: int = 0
	while i < pts.size():
		if not _is_river(Vector2(pts[i].x, pts[i].z)):
			i += 1
			continue
		var a: int = maxi(i - 1, 0)
		var j: int = i
		while j < pts.size() and _is_river(Vector2(pts[j].x, pts[j].z)):
			j += 1
		var b: int = mini(j, pts.size() - 1)
		# extend onto dry bank a little
		a = maxi(a - 1, 0)
		b = mini(b + 1, pts.size() - 1)
		var pa: Vector3 = pts[a]
		var pb: Vector3 = pts[b]
		var water: float = _river_surface_near(Vector2((pa.x + pb.x) * 0.5, (pa.z + pb.z) * 0.5))
		var bridge: Node3D = _bridge(pa, pb, water, key)
		var ford: Node3D = _ford(pa, pb, water)
		_road_holder.add_child(bridge)
		_road_holder.add_child(ford)
		bridge.visible = false
		ford.visible = false
		out.append([bridge, ford])
		i = j + 1
	return out

func _is_river(w: Vector2) -> bool:
	if _n == 0:
		return false
	var g: Vector2i = _to_grid(w)
	return _wet_cells[g.y * _n + g.x] == 1

func _river_surface_near(w: Vector2) -> float:
	var best: float = INF
	var y: float = maxf(height_at(w), 0.0) + 0.5
	for rp: PackedVector3Array in rivers:
		for k: int in range(0, rp.size(), 2):
			var d: float = Vector2(rp[k].x, rp[k].z).distance_squared_to(w)
			if d < best:
				best = d
				y = rp[k].y
	return y

func _show_crossings(r: Dictionary) -> void:
	var lv: float = float(r["level"])
	for c: Variant in (r.get("crossings", []) as Array):
		var pair: Array = c
		(pair[0] as Node3D).visible = lv >= BRIDGE_LEVEL
		(pair[1] as Node3D).visible = lv > 0.15 and lv < BRIDGE_LEVEL

static var _stone_mat: StandardMaterial3D
static func _stone_material() -> StandardMaterial3D:
	if _stone_mat == null:
		_stone_mat = StandardMaterial3D.new()
		_stone_mat.albedo_color = Color(0.40, 0.37, 0.33)
		_stone_mat.roughness = 0.95
		_stone_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _stone_mat

## A humped stone bridge from bank a to bank b: deck, parapets and a dark arch.
func _bridge(a: Vector3, b: Vector3, water: float, key: String) -> Node3D:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var dir: Vector3 = Vector3(b.x - a.x, 0.0, b.z - a.z)
	var length: float = dir.length()
	dir = dir.normalized() if length > 0.01 else Vector3.RIGHT
	var side: Vector3 = Vector3(-dir.z, 0.0, dir.x)
	var half_w: float = 0.62
	var segs: int = 10
	var top: float = maxf(maxf(a.y, b.y), water + 0.55)
	var deck: Array[Vector3] = []
	for k: int in segs + 1:
		var t: float = float(k) / float(segs)
		var p: Vector3 = a.lerp(b, t)
		var ends: float = lerpf(a.y, b.y, t)
		p.y = lerpf(ends, top + 0.25, sin(t * PI)) + 0.04
		deck.append(p)
	for k: int in segs:
		var p0: Vector3 = deck[k]
		var p1: Vector3 = deck[k + 1]
		# deck
		_quad(st, p0 + side * half_w, p1 + side * half_w, p1 - side * half_w, p0 - side * half_w, Vector3.UP)
		# parapets (outer, top, inner) and the spandrel walls down to the water
		for sgn: float in [1.0, -1.0]:
			var o: Vector3 = side * (half_w * sgn)
			var up: Vector3 = Vector3(0, 0.22, 0)
			var n: Vector3 = side * sgn
			_quad(st, p0 + o + up, p1 + o + up, p1 + o, p0 + o, n)
			_quad(st, p0 + o, p1 + o, Vector3(p1.x, water - 0.2, p1.z) + o, Vector3(p0.x, water - 0.2, p0.z) + o, n)
			_quad(st, p0 + o * 0.86 + up, p1 + o * 0.86 + up, p1 + o + up, p0 + o + up, Vector3.UP)
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = "Bridge_" + key.validate_node_name()
	mi.mesh = st.commit()
	mi.material_override = _stone_material()
	return mi

## One flat quad (drawn double-sided by the stone material).
func _quad(st: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, n: Vector3) -> void:
	for v: Vector3 in [p0, p1, p2, p0, p2, p3]:
		st.set_normal(n)
		st.add_vertex(v)

## Stepping stones across a shallow ford.
func _ford(a: Vector3, b: Vector3, water: float) -> Node3D:
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = Foliage.rock(1)
	var n: int = maxi(3, int(Vector2(a.x, a.z).distance_to(Vector2(b.x, b.z)) / 0.55))
	mm.instance_count = n
	for k: int in n:
		var t: float = (float(k) + 0.5) / float(n)
		var p: Vector3 = a.lerp(b, t)
		var side: Vector3 = Vector3(-(b.z - a.z), 0.0, b.x - a.x).normalized() * (0.18 if k % 2 == 0 else -0.18)
		p += side
		p.y = water - 0.05
		mm.set_instance_transform(k, Transform3D(Basis(Vector3.UP, float(k) * 1.7).scaled(Vector3(0.32, 0.22, 0.28)), p))
	var mmi: MultiMeshInstance3D = MultiMeshInstance3D.new()
	mmi.name = "Ford"
	mmi.multimesh = mm
	mmi.material_override = _rock_material()
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mmi

func _ribbon(pts: PackedVector3Array, half_w: float) -> ArrayMesh:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var along: float = 0.0
	for i: int in pts.size() - 1:
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[i + 1]
		var d0: Vector3 = pts[mini(i + 1, pts.size() - 1)] - pts[maxi(i - 1, 0)]
		var d1: Vector3 = pts[mini(i + 2, pts.size() - 1)] - pts[i]
		var n0: Vector3 = Vector3(-d0.z, 0, d0.x).normalized() * half_w
		var n1: Vector3 = Vector3(-d1.z, 0, d1.x).normalized() * half_w
		var u0: float = along
		along += a.distance_to(b)
		var u1: float = along
		var corners: Array[Vector3] = [a + n0, a - n0, b - n1, b + n1]
		for ci: int in corners.size():
			var c: Vector3 = corners[ci]
			c.y = surface_at(Vector2(c.x, c.z)) + 0.08
			corners[ci] = c
		var uvs: Array[Vector2] = [Vector2(u0, 0), Vector2(u0, 1), Vector2(u1, 1), Vector2(u1, 0)]
		for k: int in [0, 1, 2, 0, 2, 3]:
			st.set_normal(Vector3.UP)
			st.set_uv(uvs[k])
			st.add_vertex(corners[k])
	return st.commit()

# ======================================================================= parcels

func _parcel_adjacency() -> void:
	var w: int = 120
	var raster: PackedInt32Array = PackedInt32Array()
	raster.resize(w * w)
	for y: int in w:
		for x: int in w:
			var m: Vector2 = Vector2((float(x) + 0.5) / float(w) * 100.0, (float(y) + 0.5) / float(w) * 100.0)
			if height_at(map_to_world(m)) < 0.05:
				raster[y * w + x] = -1
			else:
				raster[y * w + x] = RealmParcels.nearest(parcels, m)
	parcel_adj = RealmParcels.adjacency(raster, w, w, parcels.size())
	# The Simulation's own neighbour lists win (its rules decide contiguity).
	if not parcels.is_empty() and parcels[0].has("neighbors"):
		var idx: Dictionary = {}
		for i: int in parcels.size():
			idx[String(parcels[i]["id"])] = i
		for i: int in parcels.size():
			var arr: PackedInt32Array = PackedInt32Array()
			for nid: Variant in (parcels[i]["neighbors"] as Array):
				if idx.has(String(nid)):
					arr.append(int(idx[String(nid)]))
			parcel_adj[i] = arr

# ======================================================================= scatter

func _scatter() -> void:
	var spacing: float = 1.05
	var count: int = int(HALF * 2.0 / spacing)
	for gz: int in count:
		for gx: int in count:
			var sv: Vector2i = Vector2i(gx, gz)
			var p: Vector2 = Vector2(-HALF + (float(gx) + _rand(sv, 1)) * spacing, -HALF + (float(gz) + _rand(sv, 2)) * spacing)
			var g: Vector2i = _to_grid(p)
			var i: int = g.y * _n + g.x
			if _keep[i] != 0 or _wet_cells[i] != 0:
				continue
			var h: float = height_at(p)
			if h < 0.35:
				continue
			var slope: float = 1.0 - _normals[i].y
			var mk: Color = _mask[i]
			var wet: float = _aux[i].x
			var moor: float = _aux2[i].x
			var r: float = _rand(sv, 3)
			var rot: float = _rand(sv, 4) * TAU
			var pos: Vector3 = Vector3(p.x, h - 0.08, p.y)
			# Rocks: scree under cliffs and crags, boulders on the high moor.
			var rock_p: float = 0.0
			if slope > 0.3 or mk.r > 0.5:
				rock_p = 0.045 + mk.r * 0.05 + smoothstep(0.35, 0.6, slope) * 0.06
			rock_p += moor * 0.012 + _crag[i] * 0.05
			if r < rock_p and slope < 0.78:
				var rs: float = 0.16 + _rand(sv, 6) * 0.32
				_add(_hash(sv, 5) % Foliage.ROCK_VARIANTS, Transform3D(Basis(Vector3.UP, rot).scaled(Vector3(rs, rs * (0.8 + _rand(sv, 20) * 0.5), rs)), pos))
				continue
			if slope > 0.38 or h > 15.0 or h < (0.3 if wet > 0.2 else 0.8):
				continue
			# Woods are dense with clean edges; open country keeps a few lone
			# trees, hedgerow oaks by the fields, gorse on the moor, alders in the fen.
			var forest: float = mk.g
			var density: float = smoothstep(0.25, 0.6, forest) * 0.97
			var copse: float = clampf((_detail.get_noise_2d(p.x * 2.0, p.y * 2.0) - 0.35) * 3.0, 0.0, 1.0)
			var open_land: float = 1.0 - clampf(forest + mk.b, 0.0, 1.0)
			density += mk.b * copse * 0.16 + open_land * 0.008 + moor * 0.03 + wet * 0.02
			density += smoothstep(0.05, 0.25, forest) * (1.0 - smoothstep(0.25, 0.5, forest)) * 0.2   # woodland fringe
			if r >= density:
				continue
			var n_trees: int = 1 + (1 if density > 0.7 and _rand(sv, 9) < 0.9 else 0) + (1 if density > 0.9 and _rand(sv, 22) < 0.15 else 0)
			for t: int in n_trees:
				var tp: Vector2 = p + (Vector2(_rand(sv, 10 + t), _rand(sv, 12 + t)) - Vector2(0.5, 0.5)) * spacing * 0.9 * float(mini(t, 1)) + (Vector2(0.45, -0.4) * spacing if t == 2 else Vector2.ZERO)
				var th: float = height_at(tp)
				var kind: StringName = _tree_kind(sv, t, mk, th, forest, moor, wet, _biome_cell[i])
				var spec: Dictionary = TREE_KINDS[kind]
				var sc: float = (0.75 + _rand(sv, 8 + t) * 0.7) * (1.12 if density > 0.6 else 0.95) * float(spec.get("scale", 1.0))
				var tints: Array = spec["tints"]
				var tint: Color = (tints[0] as Color).lerp(tints[1] as Color, _rand(sv, 15 + t))
				if kind == &"oak" and _rand(sv, 16 + t) < 0.035:
					tint = Color(0.36, 0.30, 0.13)   # an early-turning oak
				var slim: float = float(spec.get("slim", 1.0))
				var bs: Basis = Basis(Vector3.UP, rot + float(t)).scaled(Vector3(sc * slim, sc * (0.9 + _rand(sv, 17 + t) * 0.25), sc * slim))
				if _biome_cell[i] == Biome.COAST and kind == &"pine":
					bs = Basis(Vector3(0.8, 0.0, 0.6), 0.16 + _rand(sv, 23) * 0.12) * bs   # bent by the sea wind
				var xf: Transform3D = Transform3D(bs, Vector3(tp.x, th - 0.1, tp.y))
				var vs: Array = spec.get("variants", [0, 1, 2])
				_add_tree(kind, int(vs[_hash(sv, 18 + t) % vs.size()]), xf, tint)

## Which tree grows here, by province and ground: Greywood oak, beech and
## birch with dead trees; the highlands pine and spruce with snags; lone
## oaks and hedgerow bushes on the plains; wind-bent pines and bushes on the
## coast; birch and snags in the fen; ferns and saplings at wood edges.
func _tree_kind(sv: Vector2i, t: int, mk: Color, th: float, forest: float, moor: float, wet: float, biome: int) -> StringName:
	var u: float = _rand(sv, 7 + t)
	var v: float = _rand(sv, 21 + t)
	if forest > 0.05 and forest < 0.45:
		# woodland fringe: undergrowth, young trees, the odd dead one
		if u < 0.25:
			return &"fern"
		if u < 0.42:
			return &"sapling"
		if u < 0.54:
			return &"bush"
		if u < 0.58:
			return &"dead"
	elif forest < 0.05:
		if moor > 0.3:
			return &"bush" if u < 0.9 else &"snag"
		if mk.b > 0.2 and u < 0.55:
			return &"bush"           # hedgerows
	if wet > 0.3:
		return &"birch" if u < 0.65 else (&"snag" if u < 0.75 else &"bush")
	if mk.r > 0.5 or th > 8.0 or biome == Biome.MOUNTAIN:
		if u < 0.03:
			return &"snag"
		return &"pine" if v < 0.5 else &"spruce"
	match biome:
		Biome.FOREST:
			if u < 0.42:
				return &"oak"
			if u < 0.76:
				return &"beech"
			if u < 0.94:
				return &"birch"
			return &"pine"
		Biome.COAST:
			return &"pine" if u < 0.6 else &"bush"
		Biome.PLAINS:
			return &"oak" if u < 0.8 else &"birch"
		Biome.FEN:
			return &"birch" if u < 0.55 else (&"dead" if u < 0.65 else &"oak")
	if u < 0.55:
		return &"oak"
	if u < 0.75:
		return &"beech"
	return &"birch" if u < 0.9 else &"pine"

# ---- tree kinds -------------------------------------------------------------------
## Model-agnostic tree lookup. Each kind is drawn by the procedural Foliage
## tree, unless a model for it is dropped in at TREE_MODEL_DIR/<kind>.glb (or
## .tscn / .gltf): then that model is baked once and drawn instead (scale =
## map units per model metre; its own materials, no tint).
const TREE_MODEL_DIR: String = "res://assets/models/trees/realm/"
## The approved models are ~35% slimmer in the crown than the old trees, so
## the realm draws them at 1.35x (scale).
const TREE_KINDS: Dictionary = {
	&"pine": {"foliage": Foliage.Kind.CONIFER, "model_scale": 0.32, "scale": 1.35,
		"tints": [Color(0.12, 0.19, 0.11), Color(0.17, 0.23, 0.12)]},
	&"spruce": {"foliage": Foliage.Kind.SPRUCE, "model_scale": 0.32, "scale": 1.35,
		"tints": [Color(0.11, 0.17, 0.11), Color(0.15, 0.21, 0.12)]},
	&"oak": {"foliage": Foliage.Kind.BROADLEAF, "variants": [0], "model_scale": 0.3, "scale": 1.35,
		"tints": [Color(0.21, 0.28, 0.11), Color(0.31, 0.32, 0.13)]},
	&"beech": {"foliage": Foliage.Kind.BROADLEAF, "variants": [1, 2], "model_scale": 0.3, "scale": 1.35,
		"tints": [Color(0.22, 0.29, 0.12), Color(0.30, 0.33, 0.14)]},
	&"birch": {"foliage": Foliage.Kind.BIRCH, "model_scale": 0.3, "scale": 1.3,
		"tints": [Color(0.30, 0.34, 0.15), Color(0.38, 0.38, 0.17)]},
	&"dead": {"foliage": Foliage.Kind.DEAD, "model_scale": 0.3, "scale": 1.3,
		"tints": [Color(0.25, 0.22, 0.18), Color(0.30, 0.27, 0.22)]},
	&"snag": {"foliage": Foliage.Kind.SNAG, "model_scale": 0.3, "scale": 1.3,
		"tints": [Color(0.25, 0.22, 0.18), Color(0.30, 0.27, 0.22)]},
	&"sapling": {"foliage": Foliage.Kind.SAPLING, "model_scale": 0.3, "scale": 1.35,
		"tints": [Color(0.22, 0.29, 0.12), Color(0.30, 0.33, 0.14)]},
	&"bush": {"foliage": Foliage.Kind.BUSH, "model_scale": 0.3, "scale": 1.35,
		"tints": [Color(0.23, 0.25, 0.12), Color(0.30, 0.25, 0.15)]},
	&"fern": {"foliage": Foliage.Kind.FERN, "model_scale": 0.3, "scale": 1.35,
		"tints": [Color(0.20, 0.27, 0.11), Color(0.26, 0.30, 0.12)]},
	&"scrub": {"foliage": Foliage.Kind.SCRUB, "model_scale": 0.3, "scale": 1.35,
		"tints": [Color(0.23, 0.25, 0.12), Color(0.30, 0.25, 0.15)]},
}

static var _tree_models: Dictionary = {}   # kind -> ArrayMesh or null

## The dropped-in model for a tree kind, or null (use the procedural tree).
static func tree_model(kind: StringName) -> ArrayMesh:
	if _tree_models.has(kind):
		return _tree_models[kind]
	var m: ArrayMesh = null
	for ext: String in [".glb", ".tscn", ".gltf"]:
		var path: String = TREE_MODEL_DIR + String(kind) + ext
		if ResourceLoader.exists(path):
			m = RealmPrefabs.scene_mesh(path)
			if m != null:
				break
	_tree_models[kind] = m
	return m

## Trees are batched per (kind, variant, chunk) so chunks frustum-cull and
## swap to a cheap LOD in the distance.
## Small chunks so the near / far switch (by batch centre) is tight.
const TREE_CHUNK: float = 28.0
const TREE_LOD_DIST: float = 115.0
## The model trees switch to their far LOD sooner (LOD1 is ~1k triangles).
const MODEL_LOD_DIST: float = 34.0
## Undergrowth (ferns, bushes, saplings) is not drawn beyond this.
const UNDERGROWTH_DIST: float = 130.0
## Undergrowth casts no shadow (a few pixels of shade, many triangles).
const NO_SHADOW_KINDS: Array[StringName] = [&"fern", &"bush", &"sapling", &"scrub"]
var _tree_batches: Dictionary = {}     # "kind|variant|cx|cz" -> [xforms, tints]
var _tree_kinds: Dictionary = {}       # kind -> count (tests / tuning)

## Trees placed per kind (StringName -> int).
func tree_kind_counts() -> Dictionary:
	return _tree_kinds.duplicate()

func _add_tree(kind: StringName, variant: int, xf: Transform3D, tint: Color) -> void:
	var cx: int = int(floor((xf.origin.x + HALF) / TREE_CHUNK))
	var cz: int = int(floor((xf.origin.z + HALF) / TREE_CHUNK))
	var key: String = "%s|%d|%d|%d" % [kind, variant, cx, cz]
	_tree_kinds[kind] = int(_tree_kinds.get(kind, 0)) + 1
	if not _tree_batches.has(key):
		_tree_batches[key] = [[] as Array[Transform3D], [] as Array[Color]]
	var b: Array = _tree_batches[key]
	(b[0] as Array[Transform3D]).append(xf)
	(b[1] as Array[Color]).append(tint)

func _flush_trees() -> void:
	var mat: ShaderMaterial = Foliage.material()
	var holder: Node3D = Node3D.new()
	holder.name = "Trees"
	add_child(holder)
	for key: String in _tree_batches:
		var parts: PackedStringArray = key.split("|")
		var kind: StringName = StringName(parts[0])
		var variant: int = int(parts[1])
		var spec: Dictionary = TREE_KINDS[kind]
		var model: ArrayMesh = tree_model(kind)
		var b: Array = _tree_batches[key]
		var xs: Array[Transform3D] = b[0]
		var tints: Array[Color] = b[1]
		for lod: int in (1 if model != null else 2):
			var mm: MultiMesh = MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_colors = model == null
			# near trees carry the realm's own materials (near-camera canopy fade)
			mm.mesh = model if model != null else (Foliage.mesh_in(spec["foliage"] as Foliage.Kind, variant, lod, &"realm") if lod == 0 else Foliage.mesh(spec["foliage"] as Foliage.Kind, variant, lod))
			mm.instance_count = xs.size()
			var ms: float = float(spec.get("model_scale", 1.0))
			for i: int in xs.size():
				var xf: Transform3D = xs[i]
				if model != null:
					xf = Transform3D(xf.basis.scaled(Vector3.ONE * ms), xf.origin)
				mm.set_instance_transform(i, xf)
				if model == null:
					var t: Color = tints[i]
					mm.set_instance_color(i, Color(t.r, t.g, t.b, 1.0))
			var mmi: MultiMeshInstance3D = MultiMeshInstance3D.new()
			mmi.multimesh = mm
			if model == null and mat != null:
				mmi.material_override = mat
			if model != null:
				pass
			elif lod == 0:
				mmi.visibility_range_end = MODEL_LOD_DIST if Foliage.uses_models() else TREE_LOD_DIST
				mmi.visibility_range_end_margin = 4.0
				# No fade with the model trees: a fading instance is drawn in the
				# transparent pass, where the alpha-scissor leaves dropped out and
				# whole woods showed bare branches mid-zoom. The near and far
				# models match closely, so a hard switch (margin = hysteresis)
				# is all but invisible.
				mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED if Foliage.uses_models() else GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
				if NO_SHADOW_KINDS.has(kind):
					mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				elif Foliage.uses_models():
					# Near trees draw full detail, but cast their shadow from the
					# far LOD (a shadow-only copy): the shadow passes cost less
					# than half as many triangles and look the same.
					mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					var sh: MultiMeshInstance3D = MultiMeshInstance3D.new()
					var smm: MultiMesh = MultiMesh.new()
					smm.transform_format = MultiMesh.TRANSFORM_3D
					smm.mesh = Foliage.mesh(spec["foliage"] as Foliage.Kind, variant, 1)
					smm.instance_count = xs.size()
					for i: int in xs.size():
						smm.set_instance_transform(i, mm.get_instance_transform(i))
					sh.multimesh = smm
					sh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
					sh.visibility_range_end = MODEL_LOD_DIST
					sh.visibility_range_end_margin = 4.0
					sh.set_meta(&"shadow", true)
					holder.add_child(sh)
			else:
				mmi.visibility_range_begin = MODEL_LOD_DIST if Foliage.uses_models() else TREE_LOD_DIST
				mmi.visibility_range_begin_margin = 4.0
				if NO_SHADOW_KINDS.has(kind):
					mmi.visibility_range_end = UNDERGROWTH_DIST
					mmi.visibility_range_end_margin = 10.0
				mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED if Foliage.uses_models() else GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
				mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			holder.add_child(mmi)
	_tree_batches.clear()

func tree_count() -> int:
	var n: int = 0
	var holder: Node = get_node_or_null("Trees")
	if holder == null:
		return 0
	for c: Node in holder.get_children():
		var mmi: MultiMeshInstance3D = c as MultiMeshInstance3D
		if mmi != null and mmi.visibility_range_begin <= 0.0 and not mmi.has_meta(&"shadow"):
			n += mmi.multimesh.instance_count
	return n

func _hash(c: Vector2i, salt: int) -> int:
	var h: int = (c.x * 73856093) ^ (c.y * 19349663) ^ (salt * 83492791) ^ world_seed
	h = (h ^ (h >> 13)) * 1274126177
	return absi(h ^ (h >> 16))

func _rand(c: Vector2i, salt: int) -> float:
	return float(_hash(c, salt) % 10000) / 10000.0

var _rock_mat: StandardMaterial3D

## The shared rock material, darkened to sit in the map's earthier palette.
func _rock_material() -> StandardMaterial3D:
	if _rock_mat == null:
		_rock_mat = Foliage.rock_material().duplicate() as StandardMaterial3D
		_rock_mat.albedo_color = Color(0.52, 0.50, 0.47)
	return _rock_mat

## Shared noise rocks (Foliage), batched per variant.
func _add(variant: int, xf: Transform3D) -> void:
	if not _batches.has(variant):
		_batches[variant] = [] as Array[Transform3D]
	(_batches[variant] as Array[Transform3D]).append(xf)

func _flush_batches() -> void:
	for v: int in _batches:
		var xs: Array[Transform3D] = _batches[v]
		var mm: MultiMesh = MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = Foliage.rock(v)
		mm.instance_count = xs.size()
		for i: int in xs.size():
			mm.set_instance_transform(i, xs[i])
		var mmi: MultiMeshInstance3D = MultiMeshInstance3D.new()
		mmi.name = "Rocks_%d" % v
		mmi.multimesh = mm
		mmi.material_override = _rock_material()
		add_child(mmi)
	_batches.clear()

func prop_count() -> int:
	var n: int = 0
	for c: Node in get_children():
		if c is MultiMeshInstance3D:
			n += (c as MultiMeshInstance3D).multimesh.instance_count
	return n

# ======================================================================= seats
# Seats are small clusters of the shared building prefabs (RealmPrefabs),
# laid out in prefab metres and scaled down to map units. All seats share one
# MultiMesh per prefab type.

## Map units per prefab metre (buildings read larger than true scale).
const CAPITAL_K: float = 0.17
const VILLAGE_K: float = 0.16
## Capital curtain wall radius, prefab metres.
const CAPITAL_WALL_R: float = 31.0

var _seat_batch: RealmPrefabs.Batch = RealmPrefabs.Batch.new()
var _seat_info: Dictionary = {}       # key -> {"banners": Array[Vector3], "smoke": Array[Vector3]}
var _seat_holder: Node3D

## Lays out one seat's buildings. They don't depend on the owner, so a seat
## changing hands keeps its town (only banners recolour).
func build_seat_buildings(s: Dictionary) -> void:
	var key: String = s["key"]
	if _seat_info.has(key):
		return
	var base: Vector3 = seat_world[key]
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = hash(key) + world_seed
	var info: Dictionary = {"banners": [] as Array[Vector3], "smoke": [] as Array[Vector3]}
	if s["kind"] == &"capital":
		_layout_capital(base, rng, info)
	else:
		_layout_village(s, base, rng, info)
	_seat_info[key] = info
	if _seat_holder != null:
		_flush_seats()

func _flush_seats() -> void:
	if _seat_holder == null:
		_seat_holder = Node3D.new()
		_seat_holder.name = "Seats"
		add_child(_seat_holder)
	_seat_batch.flush(_seat_holder)

## World points for a seat's house banners.
func seat_banner_points(key: String) -> Array[Vector3]:
	var info: Dictionary = _seat_info.get(key, {})
	var out: Array[Vector3] = []
	out.assign(info.get("banners", []) as Array)
	return out

func seat_smoke_points(key: String) -> Array[Vector3]:
	var info: Dictionary = _seat_info.get(key, {})
	var out: Array[Vector3] = []
	out.assign(info.get("smoke", []) as Array)
	return out

## Places a prefab at a metre offset from a seat centre.
func _place(id: String, base: Vector3, k: float, off: Vector2, rot: float, sc: Vector3 = Vector3.ONE) -> Vector3:
	var w: Vector2 = Vector2(base.x, base.z) + off * k
	var p: Vector3 = Vector3(w.x, surface_at(w) - 0.03, w.y)
	_seat_batch.add(id, Transform3D(Basis(Vector3.UP, rot) * Basis.from_scale(sc * k), p))
	return p

## Rotation that turns a prefab's front (+Z) towards a point.
static func _face(from: Vector2, to: Vector2) -> float:
	var d: Vector2 = to - from
	return atan2(d.x, d.y)

## Greedy house packing: candidates in an annulus, rejected where they would
## overlap anything already placed (circles, metres).
func _pack_houses(base: Vector3, k: float, rng: RandomNumberGenerator, taken: Array[Vector3], r0: float, r1: float, want: int, tries: int, info: Dictionary) -> int:
	var placed: int = 0
	var kinds: Array[String] = ["house_a", "house_b", "house_c"]
	for t: int in tries:
		if placed >= want:
			break
		var a: float = rng.randf() * TAU
		var r: float = rng.randf_range(r0, r1)
		var c: Vector2 = Vector2(cos(a), sin(a)) * r
		var id: String = kinds[rng.randi() % kinds.size()]
		var fp: Vector2 = RealmPrefabs.footprint(id)
		var rad: float = maxf(fp.x, fp.y) * 0.5
		var ok: bool = true
		for q: Vector3 in taken:
			if c.distance_to(Vector2(q.x, q.y)) < rad + q.z:
				ok = false
				break
		if not ok:
			continue
		taken.append(Vector3(c.x, c.y, rad))
		var p: Vector3 = _place(id, base, k, c, _face(c, Vector2.ZERO) + rng.randf_range(-0.25, 0.25))
		if placed < 3:
			(info["smoke"] as Array[Vector3]).append(p + Vector3(0, RealmPrefabs.height(id) * k * 0.85, 0))
		placed += 1
	return placed

## Keep, packed houses and a chapel spire inside a towered curtain wall with
## a gatehouse facing the camera (+Z), and a few houses outside the gate.
func _layout_capital(base: Vector3, rng: RandomNumberGenerator, info: Dictionary) -> void:
	var k: float = CAPITAL_K
	# cobbles inside the wall, trodden earth and greens out to the suburbs
	add_ground(Vector2(base.x, base.z), (CAPITAL_WALL_R + 12.0) * k, (CAPITAL_WALL_R + 1.0) * k)
	var taken: Array[Vector3] = []          # x, z, radius (metres)
	_place("keep", base, k, Vector2(0, -6), 0.0, Vector3.ONE * 1.3)
	taken.append(Vector3(0, -6, 14.5))
	var chapel_at: Vector2 = Vector2(16, 4)
	_place("chapel", base, k, chapel_at, -0.35)
	taken.append(Vector3(chapel_at.x, chapel_at.y, 8.5))
	_place("well", base, k, Vector2(-3, 12), 0.6)
	taken.append(Vector3(-3, 12, 3.0))
	# keep the gate lane and the wall walk clear
	for z: float in [16.0, 22.0, 28.0]:
		taken.append(Vector3(0, z, 4.5))
	var inner: int = _pack_houses(base, k, rng, taken, 12.0, CAPITAL_WALL_R - 6.0, 22, 500, info)
	# curtain wall
	var n: int = int(round(TAU * CAPITAL_WALL_R / 8.0))
	var chord: float = 2.0 * CAPITAL_WALL_R * sin(PI / float(n))
	var gate_i: int = int(round(float(n) * 0.25))    # angle PI/2 = +Z
	for i: int in n:
		var a: float = float(i) * TAU / float(n)          # segment i is centred here
		var mid: Vector2 = Vector2(cos(a), sin(a)) * CAPITAL_WALL_R * cos(PI / float(n))
		var rot: float = -a - PI * 0.5
		if i == gate_i:
			_place("gate", base, k, mid, rot, Vector3(chord / 10.0 * 1.1, 1.0, 1.0))
		else:
			_place("wall_segment", base, k, mid, rot, Vector3(chord / 8.0 * 1.04, 1.0, 1.4))
	for i: int in n:
		var near_gate: bool = i == gate_i or i == gate_i + 1
		if i % 4 != 2 and not near_gate:
			continue
		var a: float = (float(i) - 0.5) * TAU / float(n)  # vertex between segments i-1 and i
		var v: Vector2 = Vector2(cos(a), sin(a)) * CAPITAL_WALL_R
		_place("tower", base, k, v, -a, Vector3(1.25, 0.62, 1.25))
	# suburbs outside the wall and a windmill on the rise
	var outside: Array[Vector3] = taken.duplicate()
	outside.append(Vector3(0, 0, CAPITAL_WALL_R + 3.0))
	for z: float in [CAPITAL_WALL_R + 6.0, CAPITAL_WALL_R + 12.0]:
		outside.append(Vector3(0, z, 4.0))
	_pack_houses(base, k, rng, outside, CAPITAL_WALL_R + 4.5, CAPITAL_WALL_R + 9.0, 6, 300, info)
	_place("windmill", base, k, Vector2(-CAPITAL_WALL_R - 8.0, -12.0), 0.9)
	# banners fly either side of the keep
	(info["banners"] as Array[Vector3]).append(base + Vector3(12.5, 0, -1.0) * k)
	(info["banners"] as Array[Vector3]).append(base + Vector3(-12.5, 0, -1.0) * k)
	(info["smoke"] as Array[Vector3]).append(base + Vector3(0, 28.0, -6.0) * k)
	if inner < 3:
		push_warning("RealmTerrain: capital fitted only %d houses" % inner)

## 4-8 houses round a well, with the province's trade building at the edge.
func _layout_village(s: Dictionary, base: Vector3, rng: RandomNumberGenerator, info: Dictionary) -> void:
	var k: float = VILLAGE_K
	var taken: Array[Vector3] = []
	add_ground(Vector2(base.x, base.z), 30.0 * k, 7.0 * k)
	_place("well", base, k, Vector2.ZERO, rng.randf() * TAU, Vector3.ONE * 1.5)
	taken.append(Vector3(0, 0, 5.0))
	var trade: String = "windmill"
	match StringName(s["terrain"]):
		&"mountain":
			trade = "mine"
		&"forest":
			trade = "sawmill"
		&"coast":
			trade = "market"
	var ta: float = rng.randf_range(PI * 1.1, PI * 1.9)    # behind the well, away from camera
	var tp: Vector2 = Vector2(cos(ta), sin(ta)) * 22.0
	_place(trade, base, k, tp, _face(tp, Vector2.ZERO))
	var tfp: Vector2 = RealmPrefabs.footprint(trade)
	taken.append(Vector3(tp.x, tp.y, maxf(tfp.x, tfp.y) * 0.5))
	# the house banner stands clear of the houses
	var bp: Vector2 = Vector2(2.4, 1.4) / k
	taken.append(Vector3(bp.x, bp.y, 4.0))
	(info["banners"] as Array[Vector3]).append(base + Vector3(2.4, 0, 1.4))
	var want: int = 4 + absi(hash(String(s["key"]) + "houses")) % 5
	_pack_houses(base, k, rng, taken, 9.0, 27.0, want, 300, info)

## Hamlets between the seats: a few cottages round a green, sometimes a well,
## a chapel or a windmill. They share the seats' prefab MultiMeshes.
const HAMLET_K: float = 0.15

func _build_hamlets() -> void:
	for hm: Dictionary in hamlets:
		var w: Vector2 = hm["w"]
		var base: Vector3 = Vector3(w.x, float(hm.get("base", height_at(w))), w.y)
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		rng.seed = hash(String(hm["key"])) + world_seed
		var taken: Array[Vector3] = [Vector3(0, 0, 3.0)]
		add_ground(w, 21.0 * HAMLET_K, 0.0)
		var roll: float = rng.randf()
		if roll < 0.3:
			_place("well", base, HAMLET_K, Vector2.ZERO, rng.randf() * TAU)
		elif roll < 0.42:
			var cp: Vector2 = Vector2(rng.randf_range(-3.0, 3.0), -9.0)
			_place("chapel", base, HAMLET_K, cp, _face(cp, Vector2.ZERO))
			var fp: Vector2 = RealmPrefabs.footprint("chapel")
			taken.append(Vector3(cp.x, cp.y, maxf(fp.x, fp.y) * 0.5))
		elif roll < 0.55 and mask_at(w).g < 0.3:
			var mp: Vector2 = Vector2(cos(rng.randf() * TAU), sin(rng.randf() * TAU)).normalized() * 15.0
			_place("windmill", base, HAMLET_K, mp, rng.randf() * TAU)
			taken.append(Vector3(mp.x, mp.y, 4.0))
		var info: Dictionary = {"banners": [] as Array[Vector3], "smoke": [] as Array[Vector3]}
		hm["houses"] = _pack_houses(base, HAMLET_K, rng, taken, 4.0, 15.0, 2 + rng.randi_range(0, 3), 160, info)
		hm["smoke"] = info["smoke"]

func hamlet_count() -> int:
	return hamlets.size()
