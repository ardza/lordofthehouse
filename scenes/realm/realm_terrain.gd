class_name RealmTerrain
extends Node3D
## Sculpted, deterministic heightmap terrain for the realm (no hexes).
##
## build(seats, parcels):
##   - island + sea; terrain character blended softly between seat regions
##     (ridged mountains with real silhouettes in the highlands, rolling plains,
##     forest hills, low coast, farmed heartlands), seats flattened,
##   - a river from a highland spring carving a valley down to the sea,
##   - trees and rocks via MultiMesh, seat buildings as small props,
##   - one terrain ShaderMaterial that also draws the political layer
##     (parcels / provinces / fiefs, see realm_terrain.gdshader).
## set_roads(roads): roads EMERGE FROM TRAFFIC (Game.get_roads()); each is a
##   terrain-hugging ribbon whose look follows its level (1 trail, 2 dirt
##   road, 3 king's road) and wear, eased over time, never popping.
##
## A "seat": {key, kind: &"province"|&"capital", house, terrain: StringName,
##   map_pos: Vector2, region: int (province index), variant: String}

const KK: String = "res://assets/kaykit/medieval/"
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
var prop_material: ShaderMaterial         # KayKit props (graded)

var _n: int = 0
var _h: PackedFloat32Array = PackedFloat32Array()
var _mask: PackedColorArray = PackedColorArray()
var _normals: PackedVector3Array = PackedVector3Array()
var _keep: PackedByteArray = PackedByteArray()
var _hills: FastNoiseLite
var _ridge: FastNoiseLite
var _detail: FastNoiseLite
var _woods: FastNoiseLite
var road_mask: Image
var _road_tex: ImageTexture
var _cobble_tex: Texture2D = load(TEX_DIR + "cobble_albedo.jpg") as Texture2D if ResourceLoader.exists(TEX_DIR + "cobble_albedo.jpg") else null
var _meshes: Dictionary = {}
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
	prop_material = ShaderMaterial.new()
	prop_material.shader = preload("res://scenes/realm/shaders/realm_toned.gdshader")
	prop_material.set_shader_parameter(&"atlas", load(KK + "hexagons_medieval.png"))
	var tints: Array[Color] = []
	for i: int in 8:
		tints.append(Color(1, 1, 1, 0))
	prop_material.set_shader_parameter(&"region_tint", PackedColorArray(tints))
	_hills = FastNoiseLite.new()
	_hills.seed = SEED
	_hills.frequency = 0.016
	_hills.fractal_octaves = 4
	_ridge = FastNoiseLite.new()
	_ridge.seed = SEED + 11
	_ridge.frequency = 0.016
	_ridge.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	_ridge.fractal_octaves = 4
	_ridge.fractal_gain = 0.52
	_woods = FastNoiseLite.new()
	_woods.seed = SEED + 41
	_woods.frequency = 0.035
	_woods.fractal_octaves = 3
	_woods.domain_warp_enabled = true
	_woods.domain_warp_amplitude = 18.0
	_detail = FastNoiseLite.new()
	_detail.seed = SEED + 23
	_detail.frequency = 0.08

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
	_heights()
	_river()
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
	_flush_seats()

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

func _land_value(m: Vector2) -> float:
	var d: Vector2 = (m - Vector2(50, 50)) / 50.0
	var se: float = pow(pow(absf(d.x), 4.0) + pow(absf(d.y), 4.0), 0.25)
	var edge: float = se + _hills.get_noise_2d(m.x * 1.4, m.y * 1.4) * 0.09
	# Coastal provinces open onto the sea on their outward side.
	if not seats.is_empty():
		var ws: PackedFloat32Array = _seat_weights(m)
		for i: int in seats.size():
			if seats[i]["terrain"] != &"coast" or ws[i] < 0.01:
				continue
			var sp: Vector2 = seats[i]["map_pos"]
			var out: Vector2 = (sp - Vector2(50, 50)).normalized()
			var along: float = (m - sp).dot(out) + _detail.get_noise_2d(m.x * 0.8, m.y * 0.8) * 3.0
			edge += smoothstep(2.5, 9.0, along) * 0.3 * ws[i]
	return clampf((1.0 - edge) / 0.08 + 0.5, 0.0, 1.0)

func _heights() -> void:
	_n = int(HALF * 2.0 / STEP) + 1
	_h.resize(_n * _n)
	_mask.resize(_n * _n)
	_keep.resize(_n * _n)
	_keep.fill(0)
	var mtn_seat: Vector2 = Vector2(-999, -999)
	for s: Dictionary in seats:
		if s["terrain"] == &"mountain":
			mtn_seat = map_to_world(s["map_pos"])
	var seat_w: Array[Vector2] = []
	for s: Dictionary in seats:
		seat_w.append(map_to_world(s["map_pos"] as Vector2))
	for iz: int in _n:
		for ix: int in _n:
			var x: float = -HALF + float(ix) * STEP
			var z: float = -HALF + float(iz) * STEP
			var m: Vector2 = world_to_map(Vector2(x, z))
			var land: float = _land_value(m)
			var h: float = lerpf(SEA_FLOOR, 1.0, smoothstep(0.0, 1.0, land))
			var mask: Color = Color(0, 0, 0, 0)
			if land > 0.0:
				var ws: PackedFloat32Array = _seat_weights(m)
				var hills: float = _hills.get_noise_2d(x, z)
				var lift: float = 0.0
				for i: int in seats.size():
					var w: float = ws[i]
					if w < 0.005:
						continue
					match StringName(seats[i]["terrain"]):
						&"mountain":
							var r: float = (_ridge.get_noise_2d(x, z) + 1.0) * 0.5
							r = pow(r, 1.6)
							var valley: float = smoothstep(8.0, 30.0, Vector2(x, z).distance_to(mtn_seat))
							lift += w * (1.5 + r * 26.0 * valley + hills * 2.5)
							mask.r += w
						&"forest":
							lift += w * (1.2 + (hills + 0.4) * 3.2)
							mask.g += w * clampf(0.55 + _detail.get_noise_2d(x * 0.6, z * 0.6) * 1.2, 0.0, 1.0)
						&"coast":
							lift += w * (0.4 + hills * 0.9)
							mask.a += w
						&"plains":
							lift += w * (0.7 + hills * 1.4)
							mask.b += w * 0.75
							mask.g += w * clampf(_detail.get_noise_2d(x * 0.35 - 70.0, z * 0.35) * 2.4 - 0.9, 0.0, 1.0) * 0.7
						_:
							lift += w * (0.9 + hills * 1.8)
							mask.b += w
							mask.g += w * clampf(_detail.get_noise_2d(x * 0.5 + 40.0, z * 0.5) * 2.0 - 0.5, 0.0, 1.0) * 0.8
				h += land * lift + _detail.get_noise_2d(x * 2.0, z * 2.0) * 0.15 * land
				# Farmland clusters around settlements and thins into meadow.
				var dn: float = INF
				for sw: Vector2 in seat_w:
					dn = minf(dn, sw.distance_to(Vector2(x, z)))
				var near: float = 1.0 - smoothstep(8.0, 24.0, dn + _hills.get_noise_2d(x * 1.7, z * 1.7) * 9.0)
				mask.b *= near
				# Woodland: irregular clumps away from the fields, thickest in the forest.
				var wn: float = _woods.get_noise_2d(x, z)
				var clump: float = smoothstep(0.14, 0.36, wn) * (1.0 - near * 0.85) * (1.0 - mask.r * 0.6) * (1.0 - mask.a * 0.5)
				mask.g = clampf(maxf(mask.g, clump), 0.0, 1.0)
			_h[iz * _n + ix] = h
			_mask[iz * _n + ix] = mask

func _idx(ix: int, iz: int) -> int:
	return clampi(iz, 0, _n - 1) * _n + clampi(ix, 0, _n - 1)

func _to_grid(xz: Vector2) -> Vector2i:
	return Vector2i(clampi(int(round((xz.x + HALF) / STEP)), 0, _n - 1), clampi(int(round((xz.y + HALF) / STEP)), 0, _n - 1))

func _grid_world(ix: int, iz: int) -> Vector2:
	return Vector2(-HALF + float(ix) * STEP, -HALF + float(iz) * STEP)

func _flatten_seats() -> void:
	for s: Dictionary in seats:
		var w: Vector2 = map_to_world(s["map_pos"])
		var base: float = maxf(height_at(w), 1.0)
		var r: float = 7.0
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
		seat_world[s["key"]] = Vector3(w.x, base, w.y)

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

func _river() -> void:
	var src_seat: Dictionary = {}
	for s: Dictionary in seats:
		if s["terrain"] == &"mountain":
			src_seat = s
	if src_seat.is_empty():
		return
	var sp: Vector2 = src_seat["map_pos"]
	var out: Vector2 = (sp - Vector2(50, 50)).normalized()
	var spring: Vector2 = map_to_world(sp + Vector2(out.y, -out.x) * 9.0 + out * 2.0)
	var seat_ws: Array[Vector2] = []
	for s: Dictionary in seats:
		seat_ws.append(map_to_world(s["map_pos"]))
	var to_fn: Callable = func(w: Vector2) -> bool: return height_at(w) < -0.5
	var cost_fn: Callable = func(a: int, b: int, len: float) -> float:
		var hb: float = _h[b]
		var up: float = maxf(0.0, hb - _h[a])
		var c: float = len * (1.0 + up * 6.0 + maxf(hb, 0.0) * 0.25)
		var bw: Vector2 = _grid_world(b % _n, b / _n)
		for sw: Vector2 in seat_ws:
			var d: float = bw.distance_to(sw)
			if d < 12.0:
				c += (12.0 - d) * 3.0
		c += (_detail.get_noise_2d(bw.x * 0.7, bw.y * 0.7) + 1.0) * len * 0.8
		return c
	var path: PackedVector2Array = _grid_path(spring, to_fn, cost_fn, 3)
	if path.size() < 4:
		return
	path = _resample(_chaikin(path, 3), 1.0)
	var surf: PackedFloat32Array = PackedFloat32Array()
	surf.resize(path.size())
	var running: float = height_at(path[0]) - 0.4
	for i: int in path.size():
		running = minf(running, height_at(path[i]) - 0.4)
		surf[i] = maxf(running, 0.04)
	var widths: PackedFloat32Array = PackedFloat32Array()
	widths.resize(path.size())
	for i: int in path.size():
		widths[i] = lerpf(0.6, 1.9, float(i) / float(path.size() - 1))
	_carve(path, surf, widths)
	river_path = PackedVector3Array()
	for i: int in path.size():
		river_path.append(Vector3(path[i].x, surf[i], path[i].y))
	_river_mesh(path, surf, widths)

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
				if target < _h[k]:
					_h[k] = target
				if d < widths[i] + 1.5:
					_keep[k] = 1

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
				"a": r.get("a_pos", Vector2.ZERO), "b": r.get("b_pos", Vector2.ZERO)}
		else:
			(_roads[key] as Dictionary)["target"] = target
	for key: Variant in _roads.keys():
		if not seen.has(key):
			(_roads[key] as Dictionary)["target"] = 0.0   # fades out, freed in update_roads
	road_paths.clear()
	for key: Variant in _roads:
		road_paths.append((_roads[key] as Dictionary)["pts"] as PackedVector3Array)
	_update_road_mask()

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
		if cur <= 0.0 and tgt <= 0.0:
			(r["mi"] as Node).queue_free()
			_roads.erase(key)

## Snap road visuals to their targets immediately (first build / tests).
func settle_roads() -> void:
	for key: Variant in _roads:
		var r: Dictionary = _roads[key]
		r["level"] = r["target"]
		(r["mat"] as ShaderMaterial).set_shader_parameter(&"level", float(r["target"]))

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
		var hb: float = _h[b]
		if hb < 0.3:
			return INF
		var slope: float = absf(hb - _h[a]) / len
		return len * (1.0 + slope * slope * 40.0 + slope * 4.0 + maxf(hb - 5.0, 0.0) * 0.15)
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
			if _keep[i] != 0:
				continue
			var h: float = height_at(p)
			if h < 0.8:
				continue
			var slope: float = 1.0 - _normals[i].y
			var mk: Color = _mask[i]
			var r: float = _rand(sv, 3)
			var rot: float = _rand(sv, 4) * TAU
			var pos: Vector3 = Vector3(p.x, h - 0.08, p.y)
			if (slope > 0.3 or mk.r > 0.5) and r < 0.07 + mk.r * 0.06 and slope < 0.75:
				var rock: String = "decoration/nature/rock_single_%s" % ["A", "B", "C", "D", "E"][_hash(sv, 5) % 5]
				_add(rock, Transform3D(Basis(Vector3.UP, rot).scaled(Vector3.ONE * (0.8 + _rand(sv, 6) * 1.2)), pos))
				continue
			if slope > 0.38 or h > 15.0:
				continue
			var density: float = smoothstep(0.15, 0.6, mk.g) * 0.95 + mk.r * 0.18 * (1.0 - smoothstep(5.0, 13.0, h))
			# hedgerow trees and lone oaks among the fields; scrub on open ground
			var copse: float = clampf((_detail.get_noise_2d(p.x * 2.0, p.y * 2.0) - 0.35) * 3.0, 0.0, 1.0)
			density += mk.b * copse * 0.25 + mk.a * 0.03 + (1.0 - clampf(mk.g + mk.b, 0.0, 1.0)) * 0.035
			if r >= density:
				continue
			# Several trees per cell inside thick woods, singles elsewhere.
			var n_trees: int = 1 + (1 if density > 0.7 and _rand(sv, 9) < 0.6 else 0)
			for t: int in n_trees:
				var tp: Vector2 = p + (Vector2(_rand(sv, 10 + t), _rand(sv, 12 + t)) - Vector2(0.5, 0.5)) * spacing * 0.9 * float(t)
				var th: float = height_at(tp)
				var conifer_bias: float = mk.r * 0.9 + smoothstep(3.0, 9.0, th) * 0.5 + (0.35 if mk.g > 0.5 else 0.15)
				var kind: int = Foliage.Kind.CONIFER if _rand(sv, 7 + t) < conifer_bias else Foliage.Kind.BROADLEAF
				if density < 0.25 and _rand(sv, 14 + t) < 0.45:
					kind = Foliage.Kind.SCRUB
				var sc: float = (0.75 + _rand(sv, 8 + t) * 0.7) * (1.15 if density > 0.6 else 0.95)
				var tint: Color
				if kind == Foliage.Kind.CONIFER:
					tint = Color(0.13, 0.20, 0.12).lerp(Color(0.18, 0.24, 0.13), _rand(sv, 15 + t))
				elif kind == Foliage.Kind.BROADLEAF:
					tint = Color(0.22, 0.29, 0.12).lerp(Color(0.33, 0.33, 0.14), _rand(sv, 15 + t))
					if _rand(sv, 16 + t) < 0.035:
						tint = Color(0.36, 0.30, 0.13)   # an early-turning oak
				else:
					tint = Color(0.24, 0.26, 0.13).lerp(Color(0.30, 0.25, 0.16), _rand(sv, 15 + t))
				var xf: Transform3D = Transform3D(Basis(Vector3.UP, rot + float(t)).scaled(Vector3(sc, sc * (0.9 + _rand(sv, 17 + t) * 0.25), sc)), Vector3(tp.x, th - 0.1, tp.y))
				_add_tree(kind, _hash(sv, 18 + t) % 3, xf, Color(tint.r, tint.g, tint.b, _rand(sv, 19 + t)))

## Trees are batched per (kind, variant, chunk) so chunks frustum-cull and
## swap to a cheap LOD in the distance.
const TREE_CHUNK: float = 56.0
const TREE_LOD_DIST: float = 115.0
var _tree_batches: Dictionary = {}     # "kind|variant|cx|cz" -> [xforms, tints]

func _add_tree(kind: int, variant: int, xf: Transform3D, tint: Color) -> void:
	var cx: int = int(floor((xf.origin.x + HALF) / TREE_CHUNK))
	var cz: int = int(floor((xf.origin.z + HALF) / TREE_CHUNK))
	var key: String = "%d|%d|%d|%d" % [kind, variant, cx, cz]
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
		var kind: Foliage.Kind = int(parts[0]) as Foliage.Kind
		var variant: int = int(parts[1])
		var b: Array = _tree_batches[key]
		var xs: Array[Transform3D] = b[0]
		var tints: Array[Color] = b[1]
		for lod: int in 2:
			var mm: MultiMesh = MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_colors = true
			mm.mesh = Foliage.mesh(kind, variant, lod)
			mm.instance_count = xs.size()
			for i: int in xs.size():
				mm.set_instance_transform(i, xs[i])
				var t: Color = tints[i]
				mm.set_instance_color(i, Color(t.r, t.g, t.b, 1.0))
			var mmi: MultiMeshInstance3D = MultiMeshInstance3D.new()
			mmi.multimesh = mm
			mmi.material_override = mat
			if lod == 0:
				mmi.visibility_range_end = TREE_LOD_DIST
				mmi.visibility_range_end_margin = 20.0
				mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			else:
				mmi.visibility_range_begin = TREE_LOD_DIST
				mmi.visibility_range_begin_margin = 20.0
				mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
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
		if mmi != null and mmi.visibility_range_begin <= 0.0:
			n += mmi.multimesh.instance_count
	return n

func _hash(c: Vector2i, salt: int) -> int:
	var h: int = (c.x * 73856093) ^ (c.y * 19349663) ^ (salt * 83492791) ^ SEED
	h = (h ^ (h >> 13)) * 1274126177
	return absi(h ^ (h >> 16))

func _rand(c: Vector2i, salt: int) -> float:
	return float(_hash(c, salt) % 10000) / 10000.0

func _mesh(path: String) -> Mesh:
	if _meshes.has(path):
		return _meshes[path]
	var ps: PackedScene = load(KK + path + ".gltf") as PackedScene
	var m: Mesh = null
	if ps != null:
		var n: Node = ps.instantiate()
		var mi: MeshInstance3D = _first_mesh(n)
		if mi != null:
			m = mi.mesh
		n.free()
	_meshes[path] = m
	return m

func _first_mesh(n: Node) -> MeshInstance3D:
	if n is MeshInstance3D:
		return n
	for ch: Node in n.get_children():
		var r: MeshInstance3D = _first_mesh(ch)
		if r != null:
			return r
	return null

func _add(path: String, xf: Transform3D) -> void:
	if not _batches.has(path):
		_batches[path] = [] as Array[Transform3D]
	var arr: Array[Transform3D] = _batches[path]
	arr.append(xf)

func _flush_batches() -> void:
	for path: String in _batches:
		var mesh: Mesh = _mesh(path)
		if mesh == null:
			continue
		var xs: Array[Transform3D] = _batches[path]
		var mm: MultiMesh = MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = mesh
		mm.instance_count = xs.size()
		for i: int in xs.size():
			mm.set_instance_transform(i, xs[i])
			mm.set_instance_custom_data(i, Color(99, 0, 0, 0))
		var mmi: MultiMeshInstance3D = MultiMeshInstance3D.new()
		mmi.name = "MM_" + path.get_file()
		mmi.multimesh = mm
		mmi.material_override = prop_material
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
	rng.seed = hash(key) + SEED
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
