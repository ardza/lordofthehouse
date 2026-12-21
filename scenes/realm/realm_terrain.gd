class_name RealmTerrain
extends Node3D
## Procedural, deterministic hex diorama of the realm built from KayKit tiles.
##
## build(seats) lays out:
##   island + sea ring, one region per seat (Voronoi with noise-warped borders),
##   region character (mountain / plains / coast / forest / heartland),
##   a river from a highland tarn to the sea, a road network (MST between seats,
##   crossing the river only on straight bridge tiles), coast tiles, decoration,
##   seat buildings (owner-coloured KayKit variants) and province border glow.
## Tiles and decoration are drawn with one MultiMesh per source mesh, all using
## a single graded ShaderMaterial (realm_toned.gdshader).
##
## A "seat" Dictionary: {key: String, kind: &"province"|&"capital", house: String,
##   terrain: StringName, map_pos: Vector2, region: int, primary: Color}

const KK: String = "res://assets/kaykit/medieval/"
const MAP_SCALE: float = 0.62            # world units per map unit (0..100)
const SEED: int = 1187
const MAX_REGIONS: int = 8

const ROAD_TILES: Dictionary = {
	"roads/hex_road_A": 0b001001, "roads/hex_road_B": 0b101000, "roads/hex_road_C": 0b011000,
	"roads/hex_road_D": 0b101010, "roads/hex_road_E": 0b101001, "roads/hex_road_F": 0b001011,
	"roads/hex_road_G": 0b011100, "roads/hex_road_H": 0b011101, "roads/hex_road_I": 0b110110,
	"roads/hex_road_J": 0b001111, "roads/hex_road_K": 0b111110, "roads/hex_road_L": 0b111111,
	"roads/hex_road_M": 0b001000,
}
const RIVER_TILES: Dictionary = {
	"rivers/hex_river_A": 0b001001, "rivers/hex_river_B": 0b101000, "rivers/hex_river_C": 0b011000,
	"rivers/hex_river_D": 0b101010, "rivers/hex_river_E": 0b101001, "rivers/hex_river_F": 0b001011,
	"rivers/hex_river_G": 0b011100, "rivers/hex_river_H": 0b011101, "rivers/hex_river_I": 0b110110,
	"rivers/hex_river_J": 0b001111, "rivers/hex_river_K": 0b111110, "rivers/hex_river_L": 0b111111,
}
const COAST_TILES: Dictionary = {
	"coast/hex_coast_A": 0b000010, "coast/hex_coast_B": 0b000110,
	"coast/hex_coast_C": 0b000111, "coast/hex_coast_D": 0b100111,
}
## River {0,3} + road {1,4} / {2,5}
const CROSSING_TILES: Dictionary = {
	"rivers/hex_river_crossing_A": [0b001001, 0b010010],
	"rivers/hex_river_crossing_B": [0b001001, 0b100100],
}

enum Kind { VOID, SEA, LAND }

class Cell:
	var c: Vector2i
	var world: Vector2
	var map: Vector2
	var kind: int = Kind.VOID
	var region: int = -1
	var terrain: StringName = &""
	var height: float = 0.0
	var river: int = 0          # mask
	var road: int = 0           # mask
	var seat: String = ""
	var reserved: bool = false   # building / seat neighbourhood: no clutter
	var lake: bool = false

var cells: Dictionary = {}          # Vector2i -> Cell
var seats: Array[Dictionary] = []
var seat_cell: Dictionary = {}      # key -> Vector2i
var seat_world: Dictionary = {}     # key -> Vector3 (top of seat cell)
var road_paths: Array[PackedVector3Array] = []
var region_cells: Dictionary = {}   # region -> Array[Vector2i]

var material: ShaderMaterial
var _noise: FastNoiseLite
var _noise2: FastNoiseLite
var _meshes: Dictionary = {}        # path -> Mesh
var _batches: Dictionary = {}       # path -> {"xf": Array[Transform3D], "reg": PackedFloat32Array}
var _seat_nodes: Dictionary = {}    # key -> Node3D (buildings for that seat)
var _border_nodes: Dictionary = {}  # region -> MeshInstance3D
var _border_mats: Dictionary = {}   # region -> ShaderMaterial
var _clouds: Array[Node3D] = []
var _extent: Vector2 = Vector2.ZERO

func _init() -> void:
	material = ShaderMaterial.new()
	material.shader = preload("res://scenes/realm/shaders/realm_toned.gdshader")
	material.set_shader_parameter(&"atlas", load(KK + "hexagons_medieval.png"))
	var tints: Array[Color] = []
	for i: int in MAX_REGIONS:
		tints.append(Color(1, 1, 1, 0))
	material.set_shader_parameter(&"region_tint", PackedColorArray(tints))
	_noise = FastNoiseLite.new()
	_noise.seed = SEED
	_noise.frequency = 0.045
	_noise2 = FastNoiseLite.new()
	_noise2.seed = SEED + 77
	_noise2.frequency = 0.11

# ============================================================== public

func map_to_world(m: Vector2) -> Vector2:
	return (m - Vector2(50, 50)) * MAP_SCALE

func world_to_map(w: Vector2) -> Vector2:
	return w / MAP_SCALE + Vector2(50, 50)

func extent() -> Vector2:
	return _extent

func build(seat_list: Array[Dictionary]) -> void:
	seats = seat_list
	_make_cells()
	_assign_regions()
	_place_seats()
	_carve_coast()
	_make_river()
	_make_roads()
	_assign_heights()
	_lay_tiles()
	_decorate()
	_flush_batches()
	for s: Dictionary in seats:
		build_seat_buildings(s)
	_build_borders()
	_build_clouds()
	_build_base()

func set_region_tint(region: int, color: Color, strength: float) -> void:
	var arr: PackedColorArray = material.get_shader_parameter(&"region_tint")
	if region < 0 or region >= arr.size():
		return
	arr[region] = Color(color.r, color.g, color.b, strength)
	material.set_shader_parameter(&"region_tint", arr)

func set_selected_region(region: int) -> void:
	material.set_shader_parameter(&"selected_region", region)
	for r: Variant in _border_mats:
		var m: ShaderMaterial = _border_mats[r]
		var sel: bool = int(r) == region
		m.set_shader_parameter(&"intensity", 2.2 if sel else 0.75)
		m.set_shader_parameter(&"pulse", 1.0 if sel else 0.0)

func set_border_color(region: int, color: Color) -> void:
	if _border_mats.has(region):
		var m: ShaderMaterial = _border_mats[region]
		m.set_shader_parameter(&"line_color", Color(color.r, color.g, color.b, 0.9))

func cell_height_at(world_xz: Vector2) -> float:
	var c: Vector2i = RealmHex.from_world(world_xz)
	if cells.has(c):
		var cell: Cell = cells[c]
		if cell.kind == Kind.LAND:
			return cell.height
		if cell.kind == Kind.SEA:
			return -0.2
	return -0.2

## Rebuild the owner-coloured buildings of one seat (on ownership change).
func build_seat_buildings(s: Dictionary) -> void:
	var key: String = s["key"]
	if _seat_nodes.has(key):
		var old: Node3D = _seat_nodes[key]
		old.queue_free()
		_seat_nodes.erase(key)
	var holder: Node3D = Node3D.new()
	holder.name = "Seat_" + key
	add_child(holder)
	_seat_nodes[key] = holder
	var variant: String = String(s.get("variant", "yellow"))
	var c0: Vector2i = seat_cell[key]
	var region: int = s["region"]
	var main: String = _main_building(s)
	_place_building(holder, "buildings/%s/building_%s_%s" % [variant, main, variant], c0, region, _rot_for(c0), 1.3 if main == "castle" else 1.1)
	var ring: Array[Vector2i] = _seat_ring(c0)
	var extras: Array[String] = _extra_buildings(s)
	var i: int = 0
	for c: Vector2i in ring:
		if i >= extras.size():
			break
		var b: String = extras[i]
		var path: String = ("buildings/neutral/building_%s" % b) if b == "grain" \
			else ("buildings/%s/building_%s_%s" % [variant, b, variant])
		_place_building(holder, path, c, region, _rot_for(c), 1.0)
		i += 1

func seat_ring_cells(key: String) -> Array[Vector2i]:
	return _seat_ring(seat_cell[key])

func update_clouds(delta: float) -> void:
	for n: Node3D in _clouds:
		var spd: float = float(n.get_meta(&"speed", 0.4))
		n.position.x += spd * delta
		if n.position.x > _extent.x * 0.75:
			n.position.x = -_extent.x * 0.75

# ============================================================== generation

func _make_cells() -> void:
	cells.clear()
	var half: Vector2 = map_to_world(Vector2(100, 100)) * 1.0
	var pad: float = 5.0
	var rmin: int = int(floor((-half.y - pad) / RealmHex.ROW_STEP))
	var rmax: int = int(ceil((half.y + pad) / RealmHex.ROW_STEP))
	for r: int in range(rmin, rmax + 1):
		var qmin: int = int(floor((-half.x - pad) / RealmHex.WIDTH - float(r) * 0.5))
		var qmax: int = int(ceil((half.x + pad) / RealmHex.WIDTH - float(r) * 0.5))
		for q: int in range(qmin, qmax + 1):
			var cell: Cell = Cell.new()
			cell.c = Vector2i(q, r)
			cell.world = RealmHex.to_world(cell.c)
			cell.map = world_to_map(cell.world)
			var d: Vector2 = (cell.map - Vector2(50, 50)) / 50.0
			var se: float = pow(pow(absf(d.x), 4.0) + pow(absf(d.y), 4.0), 0.25)
			var n: float = _noise.get_noise_2d(cell.map.x * 1.3, cell.map.y * 1.3)
			var edge: float = se + n * 0.10
			if edge < 0.98:
				cell.kind = Kind.LAND
			elif edge < 1.10:
				cell.kind = Kind.SEA
			else:
				continue
			cells[cell.c] = cell
	_extent = half * 2.0 + Vector2(pad, pad) * 2.0

func _assign_regions() -> void:
	region_cells.clear()
	for k: Variant in cells:
		var cell: Cell = cells[k]
		var warp: Vector2 = Vector2(_noise.get_noise_2d(cell.map.x, cell.map.y + 300.0),
			_noise.get_noise_2d(cell.map.x + 300.0, cell.map.y)) * 9.0
		var p: Vector2 = cell.map + warp
		var best: int = -1
		var best_d: float = INF
		for s: Dictionary in seats:
			var sp: Vector2 = s["map_pos"]
			var weight: float = 0.92 if s["kind"] == &"capital" else 1.0
			var dd: float = p.distance_to(sp) / weight
			if dd < best_d:
				best_d = dd
				best = int(s["region"])
		cell.region = best
		cell.terrain = _terrain_of_region(best)
		if not region_cells.has(best):
			region_cells[best] = [] as Array[Vector2i]
		var arr: Array[Vector2i] = region_cells[best]
		arr.append(cell.c)
	# The coastal province opens onto the sea on its outward side.
	for s: Dictionary in seats:
		if s["terrain"] != &"coast":
			continue
		var sp: Vector2 = s["map_pos"]
		var out: Vector2 = (sp - Vector2(50, 50)).normalized()
		if out == Vector2.ZERO:
			out = Vector2.RIGHT
		for k: Variant in cells:
			var cell: Cell = cells[k]
			if cell.region != int(s["region"]):
				continue
			var along: float = (cell.map - sp).dot(out)
			var n: float = _noise2.get_noise_2d(cell.map.x, cell.map.y) * 4.0
			if along > 4.5 + n:
				cell.kind = Kind.SEA

func _terrain_of_region(region: int) -> StringName:
	for s: Dictionary in seats:
		if int(s["region"]) == region:
			return s["terrain"]
	return &"plains"

func _place_seats() -> void:
	seat_cell.clear()
	seat_world.clear()
	for s: Dictionary in seats:
		var w: Vector2 = map_to_world(s["map_pos"])
		var c: Vector2i = RealmHex.from_world(w)
		if not cells.has(c) or (cells[c] as Cell).kind != Kind.LAND:
			c = _nearest_land(c)
		var cell: Cell = cells[c]
		cell.kind = Kind.LAND
		cell.seat = String(s["key"])
		cell.reserved = true
		seat_cell[s["key"]] = c
		for k: int in 6:
			var nc: Vector2i = RealmHex.neighbor(c, k)
			if cells.has(nc):
				var ncell: Cell = cells[nc]
				ncell.kind = Kind.LAND
				ncell.reserved = true

func _nearest_land(c: Vector2i) -> Vector2i:
	var best: Vector2i = c
	var bd: int = 1 << 30
	for k: Variant in cells:
		var cell: Cell = cells[k]
		if cell.kind != Kind.LAND:
			continue
		var d: int = RealmHex.distance(cell.c, c)
		if d < bd:
			bd = d
			best = cell.c
	return best

func _water_mask(c: Vector2i) -> int:
	var m: int = 0
	for k: int in 6:
		var nc: Vector2i = RealmHex.neighbor(c, k)
		if cells.has(nc) and (cells[nc] as Cell).kind == Kind.SEA:
			m |= 1 << k
	return m

func _carve_coast() -> void:
	# Smooth: land with 5+ sea neighbours becomes sea; sea fully enclosed becomes land.
	for _pass: int in 3:
		for k: Variant in cells:
			var cell: Cell = cells[k]
			var wm: int = _water_mask(cell.c)
			var n: int = RealmHex.mask_count(wm)
			if cell.kind == Kind.LAND and not cell.reserved and n >= 5:
				cell.kind = Kind.SEA
			elif cell.kind == Kind.SEA and n <= 1 and _land_neighbors(cell.c) >= 5:
				cell.kind = Kind.LAND

func _land_neighbors(c: Vector2i) -> int:
	var n: int = 0
	for k: int in 6:
		var nc: Vector2i = RealmHex.neighbor(c, k)
		if cells.has(nc) and (cells[nc] as Cell).kind == Kind.LAND:
			n += 1
	return n

func _make_river() -> void:
	var src_seat: Dictionary = {}
	for s: Dictionary in seats:
		if s["terrain"] == &"mountain":
			src_seat = s
			break
	if src_seat.is_empty():
		return
	var sp: Vector2 = src_seat["map_pos"]
	var out: Vector2 = (sp - Vector2(50, 50)).normalized()
	var target_map: Vector2 = sp + out * 7.0 + Vector2(out.y, -out.x) * 6.0
	var lake: Vector2i = Vector2i(999999, 0)
	var ld: float = INF
	for k: Variant in cells:
		var cell: Cell = cells[k]
		if cell.kind != Kind.LAND or cell.reserved or _land_neighbors(cell.c) < 6:
			continue
		if cell.region != int(src_seat["region"]):
			continue
		var d: float = cell.map.distance_to(target_map)
		if d < ld:
			ld = d
			lake = cell.c
	if lake.x == 999999:
		return
	var lc: Cell = cells[lake]
	lc.kind = Kind.SEA
	lc.lake = true
	# Dijkstra from lake to the sea (not the lake itself).
	var dist: Dictionary = {lake: 0.0}
	var prev: Dictionary = {}
	var open: Array[Vector2i] = [lake]
	var goal: Vector2i = lake
	var found: bool = false
	while not open.is_empty():
		var bi: int = 0
		for i: int in open.size():
			if float(dist[open[i]]) < float(dist[open[bi]]):
				bi = i
		var cur: Vector2i = open[bi]
		open.remove_at(bi)
		var curc: Cell = cells[cur]
		if cur != lake and curc.kind == Kind.SEA and not curc.lake:
			goal = cur
			found = true
			break
		for k: int in 6:
			var nc: Vector2i = RealmHex.neighbor(cur, k)
			if not cells.has(nc):
				continue
			var ncell: Cell = cells[nc]
			var cost: float = 1.0
			if ncell.kind == Kind.LAND:
				if ncell.seat != "":
					continue
				if ncell.reserved:
					cost += 6.0
				cost += (_noise2.get_noise_2d(ncell.map.x * 2.0, ncell.map.y * 2.0) + 1.0) * 1.6
				# Rivers hug lowlands: avoid running alongside the coast.
				if _water_mask(nc) != 0 and cur != lake:
					cost += 3.0
			elif ncell.lake:
				continue
			var nd: float = float(dist[cur]) + cost
			if not dist.has(nc) or nd < float(dist[nc]):
				dist[nc] = nd
				prev[nc] = cur
				if not open.has(nc):
					open.append(nc)
	if not found:
		return
	var path: Array[Vector2i] = [goal]
	var p: Vector2i = goal
	while prev.has(p):
		p = prev[p]
		path.push_front(p)
	for i: int in range(1, path.size() - 1):
		var cell: Cell = cells[path[i]]
		var a: int = RealmHex.dir_to(path[i], path[i - 1])
		var b: int = RealmHex.dir_to(path[i], path[i + 1])
		cell.river = (1 << a) | (1 << b)
		cell.reserved = cell.reserved or false

func _make_roads() -> void:
	road_paths.clear()
	# Minimum spanning tree over seats (Prim), by map distance.
	var keys: Array[String] = []
	for s: Dictionary in seats:
		keys.append(String(s["key"]))
	if keys.size() < 2:
		return
	var in_tree: Array[String] = [keys[0]]
	var edges: Array[Array] = []
	while in_tree.size() < keys.size():
		var best: Array = []
		var bd: float = INF
		for a: String in in_tree:
			for b: String in keys:
				if in_tree.has(b):
					continue
				var d: float = (_seat_map(a)).distance_to(_seat_map(b))
				if d < bd:
					bd = d
					best = [a, b]
		in_tree.append(String(best[1]))
		edges.append(best)
	for e: Array in edges:
		_route_road(seat_cell[e[0]], seat_cell[e[1]])

func _seat_map(key: String) -> Vector2:
	for s: Dictionary in seats:
		if s["key"] == key:
			return s["map_pos"]
	return Vector2.ZERO

func _route_road(from: Vector2i, to: Vector2i) -> void:
	# State = cell * 8 + incoming dir (6 = none). Dijkstra with a binary-free
	# linear open list (map is small: ~1k cells).
	var start: int = _state(from, 6)
	var dist: Dictionary = {start: 0.0}
	var prev: Dictionary = {}
	var open: Array[int] = [start]
	var goal_state: int = -1
	var closed: Dictionary = {}
	while not open.is_empty():
		var bi: int = 0
		for i: int in open.size():
			if float(dist[open[i]]) < float(dist[open[bi]]):
				bi = i
		var st: int = open[bi]
		open.remove_at(bi)
		if closed.has(st):
			continue
		closed[st] = true
		var cur: Vector2i = _state_cell(st)
		var din: int = st & 7
		if cur == to:
			goal_state = st
			break
		var curc: Cell = cells[cur]
		for k: int in 6:
			if curc.river != 0 and din != 6 and k != din:
				continue   # must cross a river straight
			var nc: Vector2i = RealmHex.neighbor(cur, k)
			if not cells.has(nc):
				continue
			var ncell: Cell = cells[nc]
			if ncell.kind != Kind.LAND:
				continue
			if ncell.seat != "" and nc != to:
				continue
			var cost: float = 1.0
			if ncell.river != 0:
				if ncell.road != 0 or RealmHex.mask_count(ncell.river) != 2:
					continue
				var rv: int = ncell.river
				var axis_ok: bool = false
				for a: int in 3:
					if rv == ((1 << a) | (1 << (a + 3))) and (k % 3) != a:
						axis_ok = true
				if not axis_ok:
					continue
				# The far side must be enterable too.
				var far: Vector2i = RealmHex.neighbor(nc, k)
				if not cells.has(far) or (cells[far] as Cell).kind != Kind.LAND or (cells[far] as Cell).river != 0:
					continue
				cost += 4.0
			if ncell.terrain == &"mountain":
				cost += 1.6
			elif ncell.terrain == &"forest":
				cost += 0.5
			if ncell.road != 0:
				cost *= 0.35
			if _water_mask(nc) != 0:
				cost += 0.8
			cost += (_noise2.get_noise_2d(ncell.map.x * 3.0, ncell.map.y * 3.0) + 1.0) * 0.4
			var ns: int = _state(nc, k)
			var nd: float = float(dist[st]) + cost
			if not dist.has(ns) or nd < float(dist[ns]):
				dist[ns] = nd
				prev[ns] = st
				open.append(ns)
	if goal_state < 0:
		push_warning("RealmTerrain: no road route %s -> %s" % [from, to])
		return
	var path: Array[Vector2i] = []
	var s2: int = goal_state
	path.push_front(_state_cell(s2))
	while prev.has(s2):
		s2 = prev[s2]
		path.push_front(_state_cell(s2))
	var pts: PackedVector3Array = PackedVector3Array()
	for i: int in path.size():
		var w: Vector2 = RealmHex.to_world(path[i])
		pts.append(Vector3(w.x, 0.05, w.y))
		var cell: Cell = cells[path[i]]
		if cell.seat != "":
			continue
		if i > 0:
			cell.road |= 1 << RealmHex.dir_to(path[i], path[i - 1])
		if i < path.size() - 1:
			cell.road |= 1 << RealmHex.dir_to(path[i], path[i + 1])
	road_paths.append(pts)

func _state(c: Vector2i, d: int) -> int:
	return ((c.x + 512) * 2048 + (c.y + 512)) * 8 + d

func _state_cell(s: int) -> Vector2i:
	var cc: int = s >> 3
	return Vector2i(cc / 2048 - 512, cc % 2048 - 512)

func _assign_heights() -> void:
	for k: Variant in cells:
		var cell: Cell = cells[k]
		if cell.kind != Kind.LAND or cell.terrain != &"mountain":
			continue
		if cell.road != 0 or cell.river != 0 or cell.reserved or _water_mask(cell.c) != 0:
			continue
		var n: float = (_noise.get_noise_2d(cell.map.x * 2.2, cell.map.y * 2.2) + 1.0) * 0.5
		var seat_d: float = INF
		for s: Dictionary in seats:
			if int(s["region"]) == cell.region:
				seat_d = cell.map.distance_to(s["map_pos"])
		var h: float = clampf(n * 0.9 + clampf(seat_d / 30.0, 0.0, 0.5), 0.0, 1.0)
		cell.height = snappedf(h * 0.75, 0.25)

# ============================================================== tile placement

func _lay_tiles() -> void:
	for k: Variant in cells:
		var cell: Cell = cells[k]
		var pos: Vector3 = Vector3(cell.world.x, cell.height, cell.world.y)
		var reg: float = float(cell.region)
		if cell.kind == Kind.SEA:
			_add("tiles/base/hex_water", Transform3D(Basis(), Vector3(cell.world.x, 0.0, cell.world.y)), reg if cell.lake else -1.0)
			continue
		if cell.river != 0 and cell.road != 0:
			var placed: bool = false
			for path: String in CROSSING_TILES:
				var pair: Array = CROSSING_TILES[path]
				for r: int in 6:
					if RealmHex.rotate_mask(int(pair[0]), r) == cell.river and RealmHex.rotate_mask(int(pair[1]), r) == cell.road:
						_add("tiles/" + path, _xf(pos, r), reg)
						placed = true
						break
				if placed:
					break
			if not placed:
				_add_masked(RIVER_TILES, cell.river, pos, reg, "tiles/rivers/hex_river_A")
			continue
		if cell.river != 0:
			var alt: bool = cell.river == 0b001001 and _hash(cell.c, 3) % 2 == 0
			if alt:
				_add("tiles/rivers/hex_river_A_curvy", _xf(pos, 0 if _hash(cell.c, 4) % 2 == 0 else 3), reg)
			else:
				_add_masked(RIVER_TILES, cell.river, pos, reg, "tiles/rivers/hex_river_A")
			continue
		if cell.road != 0:
			_add_masked(ROAD_TILES, cell.road, pos, reg, "tiles/roads/hex_road_A")
			continue
		var wm: int = _water_mask(cell.c)
		if wm != 0 and cell.height == 0.0:
			var run: int = RealmHex.contiguous_run(wm)
			if run >= 1 and run <= 4:
				if _add_masked(COAST_TILES, wm, pos, reg, ""):
					continue
		_add("tiles/base/hex_grass", _xf(pos, _hash(cell.c, 1) % 6), reg)

func _add_masked(lib: Dictionary, mask: int, pos: Vector3, reg: float, fallback: String) -> bool:
	for path: String in lib:
		var tm: int = lib[path]
		for r: int in 6:
			if RealmHex.rotate_mask(tm, r) == mask:
				_add("tiles/" + path, _xf(pos, r), reg)
				return true
	if fallback != "":
		_add(fallback, _xf(pos, 0), reg)
	return false

func _xf(pos: Vector3, rot_steps: int, s: float = 1.0) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, deg_to_rad(60.0 * float(rot_steps))).scaled(Vector3.ONE * s), pos)

func _hash(c: Vector2i, salt: int) -> int:
	var h: int = (c.x * 73856093) ^ (c.y * 19349663) ^ (salt * 83492791) ^ SEED
	h = (h ^ (h >> 13)) * 1274126177
	return absi(h ^ (h >> 16))

func _rand(c: Vector2i, salt: int) -> float:
	return float(_hash(c, salt) % 10000) / 10000.0

# ============================================================== decoration

func _decorate() -> void:
	for k: Variant in cells:
		var cell: Cell = cells[k]
		if cell.kind != Kind.LAND or cell.road != 0 or cell.river != 0 or cell.reserved:
			continue
		var coastal: bool = _water_mask(cell.c) != 0
		var pos: Vector3 = Vector3(cell.world.x, cell.height, cell.world.y)
		var r0: float = _rand(cell.c, 10)
		var rot: int = _hash(cell.c, 11) % 6
		var jitter: Vector3 = Vector3(_rand(cell.c, 12) - 0.5, 0.0, _rand(cell.c, 13) - 0.5) * 0.3
		match cell.terrain:
			&"mountain":
				if coastal:
					if r0 < 0.4:
						_add("decoration/nature/rock_single_%s" % ["A", "B", "C", "D", "E"][_hash(cell.c, 14) % 5], _xf(pos + jitter, rot), float(cell.region))
				elif r0 < 0.62:
					var v: String = ["A", "B", "C"][_hash(cell.c, 15) % 3]
					var suffix: String = ["", "_grass", "_grass_trees"][_hash(cell.c, 16) % 3]
					_add("decoration/nature/mountain_%s%s" % [v, suffix], _xf(pos, rot, 1.0 + _rand(cell.c, 17) * 0.25), float(cell.region))
				elif r0 < 0.85:
					_add("decoration/nature/hills_%s%s" % [["A", "B", "C"][_hash(cell.c, 18) % 3], "_trees" if _rand(cell.c, 19) < 0.4 else ""], _xf(pos, rot), float(cell.region))
				else:
					_add("decoration/nature/rock_single_%s" % ["A", "B", "C", "D", "E"][_hash(cell.c, 14) % 5], _xf(pos + jitter, rot), float(cell.region))
			&"forest":
				if r0 < 0.86:
					var size: String = ["large", "large", "medium", "medium", "small"][_hash(cell.c, 20) % 5]
					_add("decoration/nature/trees_%s_%s" % [["A", "B"][_hash(cell.c, 21) % 2], size], _xf(pos + jitter * 0.5, rot), float(cell.region))
				elif r0 < 0.93:
					_add("decoration/nature/trees_%s_cut" % ["A", "B"][_hash(cell.c, 21) % 2], _xf(pos, rot), float(cell.region))
				else:
					_add("decoration/nature/hill_single_%s" % ["A", "B", "C"][_hash(cell.c, 22) % 3], _xf(pos, rot), float(cell.region))
			&"coast":
				if coastal:
					if r0 < 0.18:
						_add("decoration/nature/rock_single_%s" % ["A", "B", "C", "D", "E"][_hash(cell.c, 14) % 5], _xf(pos + jitter, rot), float(cell.region))
				elif r0 < 0.22:
					_add("decoration/nature/trees_B_small", _xf(pos + jitter, rot), float(cell.region))
				elif r0 < 0.34:
					_add("decoration/nature/tree_single_%s" % ["A", "B"][_hash(cell.c, 23) % 2], _xf(pos + jitter * 2.0, rot), float(cell.region))
				elif r0 < 0.42:
					_add("decoration/nature/hill_single_%s" % ["A", "B", "C"][_hash(cell.c, 22) % 3], _xf(pos, rot), float(cell.region))
				elif r0 < 0.45:
					_add("buildings/neutral/building_grain", _xf(pos, rot), float(cell.region))
			&"plains":
				if coastal:
					continue
				if r0 < 0.07:
					_add("buildings/neutral/building_grain", _xf(pos, rot), float(cell.region))
				elif r0 < 0.15:
					_add("decoration/nature/trees_%s_small" % ["A", "B"][_hash(cell.c, 21) % 2], _xf(pos + jitter, rot), float(cell.region))
				elif r0 < 0.24:
					_add("decoration/nature/tree_single_%s" % ["A", "B"][_hash(cell.c, 23) % 2], _xf(pos + jitter * 2.0, rot), float(cell.region))
				elif r0 < 0.30:
					_add("decoration/nature/hill_single_%s" % ["A", "B", "C"][_hash(cell.c, 22) % 3], _xf(pos, rot), float(cell.region))
				elif r0 < 0.33:
					_add("decoration/nature/trees_A_small", _xf(pos + jitter, rot), float(cell.region))
			_:
				# Capital heartlands: farmland, copses, a few hamlets.
				if coastal:
					if r0 < 0.15:
						_add("decoration/nature/rock_single_%s" % ["A", "B", "C", "D", "E"][_hash(cell.c, 14) % 5], _xf(pos + jitter, rot), float(cell.region))
					continue
				if r0 < 0.09:
					_add("buildings/neutral/building_grain", _xf(pos, rot), float(cell.region))
				elif r0 < 0.30:
					_add("decoration/nature/trees_%s_medium" % ["A", "B"][_hash(cell.c, 21) % 2], _xf(pos + jitter, rot), float(cell.region))
				elif r0 < 0.42:
					_add("decoration/nature/hills_%s_trees" % ["A", "B", "C"][_hash(cell.c, 18) % 3], _xf(pos, rot), float(cell.region))
				elif r0 < 0.46:
					_add("decoration/nature/tree_single_A", _xf(pos + jitter * 2.0, rot), float(cell.region))
	# Water life on the lake and calm sea near shore.
	for k: Variant in cells:
		var cell: Cell = cells[k]
		if cell.kind == Kind.SEA and _land_neighbors(cell.c) >= 3 and _rand(cell.c, 30) < 0.35:
			var pos: Vector3 = Vector3(cell.world.x, -0.2, cell.world.y)
			_add("decoration/nature/waterlily_%s" % ["A", "B"][_hash(cell.c, 31) % 2], _xf(pos + Vector3(_rand(cell.c, 32) - 0.5, 0, _rand(cell.c, 33) - 0.5), _hash(cell.c, 34) % 6), -1.0)

func _main_building(s: Dictionary) -> String:
	if s["kind"] == &"capital":
		return "castle"
	match StringName(s["terrain"]):
		&"mountain":
			return "mine"
		&"forest":
			return "lumbermill"
		&"coast":
			return "market"
		_:
			return "windmill"

func _extra_buildings(s: Dictionary) -> Array[String]:
	if s["kind"] == &"capital":
		return ["home_A", "church", "tavern", "home_B", "barracks", "windmill"]
	match StringName(s["terrain"]):
		&"mountain":
			return ["blacksmith", "home_A", "tower_A"]
		&"forest":
			return ["home_B", "archeryrange", "home_A"]
		&"coast":
			return ["tavern", "home_A", "watermill", "home_B"]
		_:
			return ["grain", "windmill", "home_A", "grain", "barracks"]

func _seat_ring(c0: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var order: Array[int] = [5, 3, 1, 0, 4, 2]
	for k: int in order:
		var nc: Vector2i = RealmHex.neighbor(c0, k)
		if not cells.has(nc):
			continue
		var cell: Cell = cells[nc]
		if cell.kind == Kind.LAND and cell.road == 0 and cell.river == 0:
			out.append(nc)
	return out

func _rot_for(c: Vector2i) -> int:
	return _hash(c, 40) % 6

func _place_building(holder: Node3D, path: String, c: Vector2i, region: int, rot: int, s: float) -> void:
	var ps: PackedScene = load(KK + path + ".gltf") as PackedScene
	if ps == null:
		push_warning("RealmTerrain: missing " + path)
		return
	var inst: Node3D = ps.instantiate() as Node3D
	var cell: Cell = cells[c]
	inst.transform = _xf(Vector3(cell.world.x, cell.height, cell.world.y), rot, s)
	holder.add_child(inst)
	_apply_material(inst, region)

func _apply_material(n: Node, region: int) -> void:
	if n is MeshInstance3D:
		var mi: MeshInstance3D = n
		mi.material_override = material
		mi.set_instance_shader_parameter(&"region_id", float(region))
	for ch: Node in n.get_children():
		_apply_material(ch, region)

# ============================================================== batching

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
	if m == null:
		push_warning("RealmTerrain: no mesh in " + path)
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

func _add(path: String, xf: Transform3D, region: float) -> void:
	if not _batches.has(path):
		_batches[path] = {"xf": [] as Array[Transform3D], "reg": PackedFloat32Array()}
	var b: Dictionary = _batches[path]
	var xs: Array[Transform3D] = b["xf"]
	xs.append(xf)
	var regs: PackedFloat32Array = b["reg"]
	regs.append(region)
	b["reg"] = regs

func _flush_batches() -> void:
	for path: String in _batches:
		var mesh: Mesh = _mesh(path)
		if mesh == null:
			continue
		var b: Dictionary = _batches[path]
		var xs: Array[Transform3D] = b["xf"]
		var regs: PackedFloat32Array = b["reg"]
		var mm: MultiMesh = MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = mesh
		mm.instance_count = xs.size()
		for i: int in xs.size():
			mm.set_instance_transform(i, xs[i])
			mm.set_instance_custom_data(i, Color(regs[i] if regs[i] >= 0.0 else 99.0, 0, 0, 0))
		var mmi: MultiMeshInstance3D = MultiMeshInstance3D.new()
		mmi.name = "MM_" + path.get_file()
		mmi.multimesh = mm
		mmi.material_override = material
		add_child(mmi)
	_batches.clear()

# ============================================================== borders

func _build_borders() -> void:
	var shader: Shader = preload("res://scenes/realm/shaders/realm_border.gdshader")
	var per_region: Dictionary = {}
	for k: Variant in cells:
		var cell: Cell = cells[k]
		if cell.kind != Kind.LAND or cell.region < 0:
			continue
		for d: int in 6:
			var nc: Vector2i = RealmHex.neighbor(cell.c, d)
			var other_region: int = -2
			if cells.has(nc):
				var ncell: Cell = cells[nc]
				other_region = ncell.region if ncell.kind == Kind.LAND else -3
			if other_region == cell.region:
				continue
			if not per_region.has(cell.region):
				var st: SurfaceTool = SurfaceTool.new()
				st.begin(Mesh.PRIMITIVE_TRIANGLES)
				per_region[cell.region] = st
			var stool: SurfaceTool = per_region[cell.region]
			var y: float = cell.height + 0.035
			if other_region < 0:
				continue
			var w: float = 0.40
			var o0: Vector2 = cell.world + RealmHex.corner(d, 0.98)
			var o1: Vector2 = cell.world + RealmHex.corner(d + 1, 0.98)
			var i0: Vector2 = cell.world + RealmHex.corner(d, 0.98 - w * 0.5)
			var i1: Vector2 = cell.world + RealmHex.corner(d + 1, 0.98 - w * 0.5)
			var verts: Array[Vector3] = [Vector3(o0.x, y, o0.y), Vector3(o1.x, y, o1.y), Vector3(i1.x, y, i1.y), Vector3(i0.x, y, i0.y)]
			var uvs: Array[Vector2] = [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
			for idx: int in [0, 1, 2, 0, 2, 3]:
				stool.set_uv(uvs[idx])
				stool.add_vertex(verts[idx])
	for r: Variant in per_region:
		var stool: SurfaceTool = per_region[r]
		var mi: MeshInstance3D = MeshInstance3D.new()
		mi.name = "Border_%d" % int(r)
		mi.mesh = stool.commit()
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var m: ShaderMaterial = ShaderMaterial.new()
		m.shader = shader
		mi.material_override = m
		add_child(mi)
		_border_nodes[int(r)] = mi
		_border_mats[int(r)] = m

# ============================================================== clouds & base

func _build_clouds() -> void:
	var holder: Node3D = Node3D.new()
	holder.name = "Clouds"
	add_child(holder)
	for i: int in 9:
		var path: String = "decoration/nature/cloud_big" if i % 3 != 0 else "decoration/nature/cloud_small"
		var mi: MeshInstance3D = MeshInstance3D.new()
		mi.mesh = _mesh(path)
		var cm: ShaderMaterial = material.duplicate() as ShaderMaterial
		cm.set_shader_parameter(&"emission_boost", 0.35)
		cm.set_shader_parameter(&"desaturate", 0.6)
		mi.material_override = cm
		var c: Vector2i = Vector2i(i, i * 7)
		var x: float = (_rand(c, 50) - 0.5) * _extent.x * 1.3
		var z: float = (_rand(c, 51) - 0.5) * _extent.y * 0.9
		mi.position = Vector3(x, 9.0 + _rand(c, 52) * 3.0, z)
		mi.rotation.y = _rand(c, 53) * TAU
		mi.scale = Vector3.ONE * (1.3 + _rand(c, 54) * 0.9)
		mi.set_meta(&"speed", 0.25 + _rand(c, 55) * 0.35)
		# Most clouds are felt, not seen: drifting shadows over the land.
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		mi.position.y = 14.0 + _rand(c, 52) * 4.0
		holder.add_child(mi)
		_clouds.append(mi)

func _build_base() -> void:
	# A dark plinth far under the island; the fog swallows its edges so the
	# diorama reads as floating over a misty void.
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = "MistFloor"
	var pm: PlaneMesh = PlaneMesh.new()
	pm.size = Vector2(400, 400)
	mi.mesh = pm
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = Color(0.09, 0.09, 0.08)
	m.roughness = 1.0
	mi.material_override = m
	mi.position.y = -1.3
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
