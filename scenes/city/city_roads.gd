class_name CityRoads
extends RefCounted
## The capital's street network. The player never lays roads: the town starts
## with the old highway, the keep approach and the market square, and every
## building placed is joined to the network from its door by a lane routed
## with A* over a 1 m occupancy grid (around buildings, away from water and
## steep ground, joining the nearest road it can reach).
##
## Each edge carries `wear` (0..100) from townsfolk walking it: dirt lane,
## then gravel (>= 35), then cobble (>= 70). CityRoadMesh draws the network as
## soft-edged ribbons; `version` bumps whenever geometry or a wear level
## changes so the mesh knows to rebuild.

const CELL: float = 1.0
const GRID_HALF: float = 160.0               ## grid covers -GRID_HALF..GRID_HALF
const GRID_N: int = 320
const LANE_W: float = 3.0
const HIGHWAY_W: float = 4.4
const SPUR_W: float = 1.8                    ## door paths
const GRAVEL_AT: float = 35.0
const COBBLE_AT: float = 70.0
const WEAR_PER_PASS: float = 0.35
const MAX_EXPAND: int = 9000

## Plaza (market square) in front of the keep: x0, z0, x1, z1.
const PLAZA: Rect2 = Rect2(-12.0, 10.0, 24.0, 19.0)

enum Cell { FREE = 0, ROAD = 1, BUILDING = 2, WATER = 3 }

var nodes: PackedVector2Array = PackedVector2Array()
var adj: Array[PackedInt32Array] = []
var widths: PackedFloat32Array = PackedFloat32Array()
var plaza_nodes: Dictionary = {}     # node id -> true (drawn by the plaza mesh)
var wear: Dictionary = {}            # Vector2i(lo, hi) -> float
var version: int = 0                 ## geometry / wear level changes
var grid: PackedByteArray = PackedByteArray()
var owner: PackedInt32Array = PackedInt32Array()   ## building uid per cell (BUILDING cells)
var terrain: CityTerrain

var _levels: Dictionary = {}         # edge -> last drawn wear band (for version bumps)
var _block_c: Vector2 = Vector2.ZERO  # footprint being planned (not yet on the grid)
var _block_hs: Vector2 = Vector2.ZERO
var _block_ax: Vector2 = Vector2.RIGHT
var _block_az: Vector2 = Vector2.DOWN

# ------------------------------------------------------------------ graph basics
func add_node(p: Vector2, width: float = LANE_W) -> int:
	nodes.append(p)
	adj.append(PackedInt32Array())
	widths.append(width)
	return nodes.size() - 1

static func ekey(a: int, b: int) -> Vector2i:
	return Vector2i(mini(a, b), maxi(a, b))

func link(a: int, b: int, w: float = -1.0) -> void:
	if a == b:
		return
	if not adj[a].has(b):
		adj[a].append(b)
	if not adj[b].has(a):
		adj[b].append(a)
	var k: Vector2i = ekey(a, b)
	if not wear.has(k):
		wear[k] = maxf(w, 0.0)

func unlink(a: int, b: int) -> float:
	var ia: int = adj[a].find(b)
	if ia >= 0:
		adj[a].remove_at(ia)
	var ib: int = adj[b].find(a)
	if ib >= 0:
		adj[b].remove_at(ib)
	var k: Vector2i = ekey(a, b)
	var w: float = float(wear.get(k, 0.0))
	wear.erase(k)
	return w

func edge_width(a: int, b: int) -> float:
	return minf(widths[a], widths[b])

func edge_wear(a: int, b: int) -> float:
	return float(wear.get(ekey(a, b), 0.0))

static func wear_band(w: float) -> int:
	return 2 if w >= COBBLE_AT else (1 if w >= GRAVEL_AT else 0)

static func band_name(w: float) -> String:
	return ["dirt", "gravel", "cobble"][wear_band(w)]

## Adds walker wear to an edge. Bumps `version` when its look band changes.
func add_wear(a: int, b: int, amount: float) -> void:
	var k: Vector2i = ekey(a, b)
	if not wear.has(k):
		return
	var w: float = minf(float(wear[k]) + amount, 100.0)
	wear[k] = w
	# Redraw in 10-point steps so roads visibly darken/firm up as they wear.
	var band: int = int(w / 10.0)
	if int(_levels.get(k, -1)) != band:
		_levels[k] = band
		version += 1

# ------------------------------------------------------------------ setup
## Starting network: the old highway through the valley, the market square in
## front of the keep and the keep's approach.
func generate(t: CityTerrain) -> void:
	terrain = t
	grid.resize(GRID_N * GRID_N)
	grid.fill(Cell.FREE)
	owner.resize(GRID_N * GRID_N)
	owner.fill(0)
	for j: int in GRID_N:
		for i: int in GRID_N:
			var p: Vector2 = cell_center(Vector2i(i, j))
			if terrain.is_water(p.x, p.y) or CityTerrain.river_distance(p.x, p.y) < 12.0:
				grid[j * GRID_N + i] = Cell.WATER
	# Plaza: perimeter loop + centre cross, all cobbled.
	var x0: float = PLAZA.position.x
	var z0: float = PLAZA.position.y
	var x1: float = PLAZA.end.x
	var z1: float = PLAZA.end.y
	var ring: Array[int] = []
	var corners: Array[Vector2] = [Vector2(x0, z0), Vector2(x1, z0), Vector2(x1, z1), Vector2(x0, z1)]
	for ci: int in 4:
		var a: Vector2 = corners[ci]
		var b: Vector2 = corners[(ci + 1) % 4]
		var steps: int = maxi(1, int(a.distance_to(b) / 6.0))
		for s: int in steps:
			ring.append(add_node(a.lerp(b, float(s) / float(steps)), LANE_W))
	for i: int in ring.size():
		link(ring[i], ring[(i + 1) % ring.size()], 100.0)
		plaza_nodes[ring[i]] = true
	var centre: int = add_node(PLAZA.get_center(), LANE_W)
	plaza_nodes[centre] = true
	for dir: Vector2 in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
		var want: Vector2 = PLAZA.get_center() + dir * 40.0
		var best: int = ring[0]
		for id: int in ring:
			if nodes[id].distance_to(want) < nodes[best].distance_to(want):
				best = id
		link(centre, best, 100.0)
	# Keep approach: gate (front of the keep, +Z) to the plaza's north edge.
	var gate: int = add_node(Vector2(0.0, 8.6), LANE_W + 0.4)
	link(gate, nearest_node(Vector2(0.0, z0)), 100.0)
	# The highway, east-west along the plaza's south side.
	var prev: int = -1
	var x: float = -GRID_HALF - 20.0
	while x <= GRID_HALF + 20.0:
		var p: Vector2 = Vector2(x, highway_z(x))
		var id: int = add_node(p, HIGHWAY_W)
		if prev >= 0:
			link(prev, id, 48.0)
		prev = id
		x += 6.0
	# Join the plaza's south edge to the highway at both corners and the middle.
	for jx: float in [x0, 0.0, x1]:
		var hp: int = _split_nearest(Vector2(jx, z1 + 2.0), HIGHWAY_W - 0.1)
		var pp: int = nearest_node(Vector2(jx, z1))
		if hp >= 0 and pp >= 0 and nodes[hp].distance_to(nodes[pp]) > 0.5:
			link(hp, pp, 100.0)
	for i: int in nodes.size():
		for j: int in adj[i]:
			if j > i:
				_mark_edge(i, j)
	_mark_rect_cells(PLAZA.get_center(), PLAZA.size, 0.0, Cell.ROAD, 0)
	version += 1

static func highway_z(x: float) -> float:
	var away: float = smoothstep(14.0, 60.0, absf(x))
	return 31.4 + (6.0 * sin(x * 0.021 + 0.4) + 2.5 * sin(x * 0.053)) * away

# ------------------------------------------------------------------ occupancy grid
func to_cell(p: Vector2) -> Vector2i:
	return Vector2i(int(floor((p.x + GRID_HALF) / CELL)), int(floor((p.y + GRID_HALF) / CELL)))

func cell_center(c: Vector2i) -> Vector2:
	return Vector2((float(c.x) + 0.5) * CELL - GRID_HALF, (float(c.y) + 0.5) * CELL - GRID_HALF)

func in_grid(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < GRID_N and c.y < GRID_N

func cell_at(p: Vector2) -> int:
	var c: Vector2i = to_cell(p)
	return grid[c.y * GRID_N + c.x] if in_grid(c) else Cell.FREE

func is_road(p: Vector2) -> bool:
	return cell_at(p) == Cell.ROAD

func _mark_edge(a: int, b: int) -> void:
	_mark_segment(nodes[a], nodes[b], edge_width(a, b))

func _mark_segment(a: Vector2, b: Vector2, w: float) -> void:
	var r: float = w * 0.5
	var lo: Vector2i = to_cell(Vector2(minf(a.x, b.x) - r, minf(a.y, b.y) - r))
	var hi: Vector2i = to_cell(Vector2(maxf(a.x, b.x) + r, maxf(a.y, b.y) + r))
	var ab: Vector2 = b - a
	var l2: float = maxf(ab.length_squared(), 0.0001)
	for j: int in range(maxi(lo.y, 0), mini(hi.y, GRID_N - 1) + 1):
		for i: int in range(maxi(lo.x, 0), mini(hi.x, GRID_N - 1) + 1):
			var p: Vector2 = cell_center(Vector2i(i, j))
			var t: float = clampf((p - a).dot(ab) / l2, 0.0, 1.0)
			if p.distance_to(a + ab * t) <= r:
				var k: int = j * GRID_N + i
				if grid[k] == Cell.FREE:
					grid[k] = Cell.ROAD

func _rect_cells(c: Vector2, size: Vector2, rot: float, pad: float) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var ax: Vector2 = Vector2(cos(rot), -sin(rot))
	var az: Vector2 = Vector2(sin(rot), cos(rot))
	var hs: Vector2 = size * 0.5 + Vector2(pad, pad)
	var reach: float = hs.length() + CELL
	var lo: Vector2i = to_cell(c - Vector2(reach, reach))
	var hi: Vector2i = to_cell(c + Vector2(reach, reach))
	for j: int in range(maxi(lo.y, 0), mini(hi.y, GRID_N - 1) + 1):
		for i: int in range(maxi(lo.x, 0), mini(hi.x, GRID_N - 1) + 1):
			var d: Vector2 = cell_center(Vector2i(i, j)) - c
			if absf(d.dot(ax)) <= hs.x and absf(d.dot(az)) <= hs.y:
				out.append(Vector2i(i, j))
	return out

func _mark_rect_cells(c: Vector2, size: Vector2, rot: float, value: int, uid: int) -> void:
	for cc: Vector2i in _rect_cells(c, size, rot, 0.0):
		var k: int = cc.y * GRID_N + cc.x
		if value == Cell.ROAD and grid[k] != Cell.FREE:
			continue
		grid[k] = value
		owner[k] = uid

func mark_building(uid: int, c: Vector2, fp: Vector2, rot: float) -> void:
	for cc: Vector2i in _rect_cells(c, fp, rot, 0.0):
		var k: int = cc.y * GRID_N + cc.x
		if grid[k] == Cell.FREE:
			grid[k] = Cell.BUILDING
			owner[k] = uid

func unmark_building(uid: int, c: Vector2, fp: Vector2, rot: float) -> void:
	for cc: Vector2i in _rect_cells(c, fp, rot, 0.5):
		var k: int = cc.y * GRID_N + cc.x
		if grid[k] == Cell.BUILDING and owner[k] == uid:
			grid[k] = Cell.FREE
			owner[k] = 0

## True if an oriented rectangle covers road cells (a building may not sit on a street).
func rect_hits_road(c: Vector2, fp: Vector2, rot: float) -> bool:
	for cc: Vector2i in _rect_cells(c, fp - Vector2(0.4, 0.4), rot, 0.0):
		if grid[cc.y * GRID_N + cc.x] == Cell.ROAD:
			return true
	return false

## Centres of the ROAD cells under an oriented rectangle.
func road_cells_in(c: Vector2, fp: Vector2, rot: float) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for cc: Vector2i in _rect_cells(c, fp - Vector2(0.4, 0.4), rot, 0.0):
		if grid[cc.y * GRID_N + cc.x] == Cell.ROAD:
			out.append(cell_center(cc))
	return out

## Free-space test for yard props and shacks: no road/building/water cell
## within `pad` metres of p.
func is_clear(p: Vector2, pad: float = 0.0) -> bool:
	var r: int = int(ceil(pad / CELL))
	var c: Vector2i = to_cell(p)
	for dj: int in range(-r, r + 1):
		for di: int in range(-r, r + 1):
			var q: Vector2i = c + Vector2i(di, dj)
			if not in_grid(q):
				continue
			if grid[q.y * GRID_N + q.x] != Cell.FREE:
				return false
	return true

# ------------------------------------------------------------------ queries
## Closest point on any road edge (min_width filters out door paths):
## {"point", "dir", "dist", "width", "a", "b", "t"}
func nearest_edge(p: Vector2, min_width: float = 0.0) -> Dictionary:
	var best: Dictionary = {}
	var bd: float = INF
	for i: int in nodes.size():
		for j: int in adj[i]:
			if j <= i:
				continue
			var w: float = edge_width(i, j)
			if w < min_width:
				continue
			var a: Vector2 = nodes[i]
			var b: Vector2 = nodes[j]
			var ab: Vector2 = b - a
			var l2: float = ab.length_squared()
			if l2 < 0.0001:
				continue
			var t: float = clampf((p - a).dot(ab) / l2, 0.0, 1.0)
			var q: Vector2 = a + ab * t
			var d: float = q.distance_to(p)
			if d < bd:
				bd = d
				best = {"point": q, "dir": ab.normalized(), "dist": d, "width": w, "a": i, "b": j, "t": t}
	return best

func nearest_node(p: Vector2) -> int:
	var best: int = -1
	var bd: float = INF
	for i: int in nodes.size():
		if adj[i].is_empty():
			continue
		var d: float = nodes[i].distance_squared_to(p)
		if d < bd:
			bd = d
			best = i
	return best

## Splits the nearest edge (wider than min_width) at the closest point to p;
## returns the node there (an existing end node if close to one).
func _split_nearest(p: Vector2, min_width: float = 0.0) -> int:
	var e: Dictionary = nearest_edge(p, min_width)
	if e.is_empty():
		return -1
	var a: int = int(e["a"])
	var b: int = int(e["b"])
	var q: Vector2 = e["point"]
	if q.distance_to(nodes[a]) < 1.2:
		return a
	if q.distance_to(nodes[b]) < 1.2:
		return b
	var w: float = unlink(a, b)
	var mid: int = add_node(q, edge_width(a, b))
	if plaza_nodes.has(a) and plaza_nodes.has(b):
		plaza_nodes[mid] = true
	link(a, mid, w)
	link(mid, b, w)
	return mid

# ------------------------------------------------------------------ auto roads
## Plans a lane from a building's door to the network without changing it.
## Returns {"ok", "points": PackedVector2Array (door..join), "join": Vector2,
## "reason"}. `porch` is a point just outside the door.
func plan_route(door: Vector2, porch: Vector2, ignore_uid: int = -1, block_c: Vector2 = Vector2.ZERO, block_fp: Vector2 = Vector2.ZERO, block_rot: float = 0.0) -> Dictionary:
	_block_c = block_c
	_block_hs = block_fp * 0.5
	_block_ax = Vector2(cos(block_rot), -sin(block_rot))
	_block_az = Vector2(sin(block_rot), cos(block_rot))
	var r: Dictionary = _plan(door, porch, ignore_uid)
	_block_hs = Vector2.ZERO
	return r

func _plan(door: Vector2, porch: Vector2, ignore_uid: int) -> Dictionary:
	if is_road(porch) or is_road(door):
		var e: Dictionary = nearest_edge(porch, LANE_W - 0.1)
		if e.is_empty():
			return {"ok": false, "reason": "No road to join", "points": PackedVector2Array()}
		return {"ok": true, "points": PackedVector2Array([door, e["point"] as Vector2]), "join": e["point"], "reason": ""}
	var start: Vector2i = to_cell(porch)
	if not in_grid(start):
		return {"ok": false, "reason": "Too far from any road", "points": PackedVector2Array()}
	var target_e: Dictionary = nearest_edge(porch, LANE_W - 0.1)
	if target_e.is_empty():
		return {"ok": false, "reason": "No road to join", "points": PackedVector2Array()}
	var target: Vector2 = target_e["point"]
	var cells: Array[Vector2i] = _astar(start, target, porch, ignore_uid)
	if cells.is_empty():
		return {"ok": false, "reason": "No way through to a road", "points": PackedVector2Array()}
	var pts: Array[Vector2] = [door]
	for cc: Vector2i in _simplify(cells, porch, ignore_uid):
		pts.append(cell_center(cc))
	# Finish exactly on the road's centreline.
	var last: Vector2 = pts[pts.size() - 1]
	var e2: Dictionary = nearest_edge(last, LANE_W - 0.1)
	if not e2.is_empty():
		pts[pts.size() - 1] = e2["point"]
	var out: PackedVector2Array = PackedVector2Array()
	for p: Vector2 in pts:
		if out.is_empty() or out[out.size() - 1].distance_to(p) > 0.3:
			out.append(p)
	return {"ok": out.size() >= 2, "points": out, "join": out[out.size() - 1] if not out.is_empty() else Vector2.ZERO, "reason": ""}

## Builds the planned lane into the network. Returns the door node id.
func build_route(route: Dictionary) -> int:
	var pts: PackedVector2Array = route["points"]
	if pts.size() < 2:
		return -1
	var join: int = _split_nearest(pts[pts.size() - 1], LANE_W - 0.1)
	var door: int = add_node(pts[0], SPUR_W)
	var prev: int = door
	for i: int in range(1, pts.size() - 1):
		var id: int = add_node(pts[i], LANE_W)
		link(prev, id, 0.0)
		_mark_edge(prev, id)
		prev = id
	if join >= 0:
		link(prev, join, 0.0)
		_mark_edge(prev, join)
	version += 1
	return door

## Door node for a building flush with a road: a short footpath.
func connect_point(p: Vector2) -> int:
	var e: Dictionary = nearest_edge(p, LANE_W - 0.1)
	var door: int = add_node(p, SPUR_W)
	if e.is_empty():
		return door
	var join: int = _split_nearest(p, LANE_W - 0.1)
	if join >= 0:
		link(door, join, 0.0)
	version += 1
	return door

func _passable(c: Vector2i, start_p: Vector2, ignore_uid: int) -> bool:
	if not in_grid(c):
		return false
	var v: int = grid[c.y * GRID_N + c.x]
	if v == Cell.WATER:
		return false
	if v == Cell.ROAD:
		return true
	if v == Cell.BUILDING and owner[c.y * GRID_N + c.x] != ignore_uid:
		return false
	var near_door: bool = cell_center(c).distance_to(start_p) < 2.6
	if _block_hs != Vector2.ZERO:
		var d: Vector2 = cell_center(c) - _block_c
		var lx: float = absf(d.dot(_block_ax)) - _block_hs.x
		var lz: float = absf(d.dot(_block_az)) - _block_hs.y
		var outside: float = maxf(lx, lz)
		if outside < 0.2 or (outside < 1.6 and not near_door):
			return false
	# Keep a lane's half-width clear of walls, except right at the door.
	if near_door:
		return true
	for dj: int in [-1, 0, 1]:
		for di: int in [-1, 0, 1]:
			var q: Vector2i = c + Vector2i(di, dj)
			if in_grid(q):
				var k: int = q.y * GRID_N + q.x
				if grid[k] == Cell.BUILDING and owner[k] != ignore_uid:
					return false
	return true

func _astar(start: Vector2i, target: Vector2, start_p: Vector2, ignore_uid: int) -> Array[Vector2i]:
	var heap: Array[Vector3] = []   # (f, g, packed cell)
	var came: Dictionary = {}       # packed -> packed
	var gbest: Dictionary = {}      # packed -> g
	var sk: int = start.y * GRID_N + start.x
	gbest[sk] = 0.0
	_heap_push(heap, Vector3(start_p.distance_to(target), 0.0, float(sk)))
	var dirs: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]
	var expanded: int = 0
	var goal: int = -1
	while not heap.is_empty() and expanded < MAX_EXPAND:
		var top: Vector3 = _heap_pop(heap)
		var k: int = int(top.z)
		if top.y > float(gbest.get(k, INF)) + 0.001:
			continue
		expanded += 1
		var c: Vector2i = Vector2i(k % GRID_N, k / GRID_N)
		if grid[k] == Cell.ROAD:
			goal = k
			break
		var ph: float = terrain.height_at(cell_center(c).x, cell_center(c).y)
		for d: Vector2i in dirs:
			var q: Vector2i = c + d
			if not _passable(q, start_p, ignore_uid):
				continue
			if d.x != 0 and d.y != 0:
				# No corner cutting past walls.
				if not _passable(Vector2i(c.x + d.x, c.y), start_p, ignore_uid) or not _passable(Vector2i(c.x, c.y + d.y), start_p, ignore_uid):
					continue
			var qp: Vector2 = cell_center(q)
			var step: float = 1.4142 if (d.x != 0 and d.y != 0) else 1.0
			var rise: float = absf(terrain.height_at(qp.x, qp.y) - ph)
			var g: float = top.y + step * (1.0 + rise * 6.0)
			var qk: int = q.y * GRID_N + q.x
			if g < float(gbest.get(qk, INF)):
				gbest[qk] = g
				came[qk] = k
				_heap_push(heap, Vector3(g + qp.distance_to(target), g, float(qk)))
	if goal < 0:
		return []
	var rev: Array[Vector2i] = []
	var cur: int = goal
	while true:
		rev.append(Vector2i(cur % GRID_N, cur / GRID_N))
		if cur == sk or not came.has(cur):
			break
		cur = int(came[cur])
	rev.reverse()
	return rev

## Drops cells a straight lane can skip (line of sight over passable cells).
func _simplify(cells: Array[Vector2i], start_p: Vector2, ignore_uid: int) -> Array[Vector2i]:
	if cells.size() <= 2:
		return cells
	var out: Array[Vector2i] = [cells[0]]
	var i: int = 0
	while i < cells.size() - 1:
		var j: int = cells.size() - 1
		while j > i + 1 and not _line_clear(cells[i], cells[j], start_p, ignore_uid):
			j -= 1
		out.append(cells[j])
		i = j
	return out

func _line_clear(a: Vector2i, b: Vector2i, start_p: Vector2, ignore_uid: int) -> bool:
	var pa: Vector2 = cell_center(a)
	var pb: Vector2 = cell_center(b)
	var n: int = int(ceil(pa.distance_to(pb) / (CELL * 0.5)))
	for s: int in range(1, n):
		var p: Vector2 = pa.lerp(pb, float(s) / float(n))
		var c: Vector2i = to_cell(p)
		if grid[c.y * GRID_N + c.x] == Cell.ROAD and s < n - 1:
			# Crossing a road part way: stop there instead.
			return false
		if not _passable(c, start_p, ignore_uid):
			return false
	return true

static func _heap_push(h: Array[Vector3], v: Vector3) -> void:
	h.append(v)
	var i: int = h.size() - 1
	while i > 0:
		var p: int = (i - 1) / 2
		if h[p].x <= h[i].x:
			break
		var t: Vector3 = h[p]
		h[p] = h[i]
		h[i] = t
		i = p

static func _heap_pop(h: Array[Vector3]) -> Vector3:
	var top: Vector3 = h[0]
	var last: Vector3 = h.pop_back()
	if h.is_empty():
		return top
	h[0] = last
	var i: int = 0
	var n: int = h.size()
	while true:
		var l: int = i * 2 + 1
		var r: int = l + 1
		var m: int = i
		if l < n and h[l].x < h[m].x:
			m = l
		if r < n and h[r].x < h[m].x:
			m = r
		if m == i:
			break
		var t: Vector3 = h[m]
		h[m] = h[i]
		h[i] = t
		i = m
	return top

# ------------------------------------------------------------------ walking
## Dijkstra over the graph; returns node ids from a to b (inclusive).
func find_path_ids(from_id: int, to_id: int) -> PackedInt32Array:
	var out: PackedInt32Array = PackedInt32Array()
	if from_id < 0 or to_id < 0:
		return out
	var n: int = nodes.size()
	var dist: PackedFloat32Array = PackedFloat32Array()
	dist.resize(n)
	dist.fill(INF)
	var prev: PackedInt32Array = PackedInt32Array()
	prev.resize(n)
	prev.fill(-1)
	var done: PackedByteArray = PackedByteArray()
	done.resize(n)
	dist[from_id] = 0.0
	var heap: Array[Vector3] = []
	_heap_push(heap, Vector3(0.0, 0.0, float(from_id)))
	while not heap.is_empty():
		var top: Vector3 = _heap_pop(heap)
		var u: int = int(top.z)
		if done[u] == 1:
			continue
		done[u] = 1
		if u == to_id:
			break
		for v: int in adj[u]:
			# Walkers prefer worn, firm streets a little.
			var cost: float = nodes[u].distance_to(nodes[v]) * (1.0 - edge_wear(u, v) * 0.002)
			var nd: float = dist[u] + cost
			if nd < dist[v]:
				dist[v] = nd
				prev[v] = u
				_heap_push(heap, Vector3(nd, 0.0, float(v)))
	if from_id != to_id and prev[to_id] == -1:
		return out
	var cur: int = to_id
	var rev: Array[int] = []
	while cur != -1:
		rev.append(cur)
		if cur == from_id:
			break
		cur = prev[cur]
	rev.reverse()
	for v: int in rev:
		out.append(v)
	return out

func find_path(from_id: int, to_id: int) -> PackedVector2Array:
	var out: PackedVector2Array = PackedVector2Array()
	for id: int in find_path_ids(from_id, to_id):
		out.append(nodes[id])
	return out

## Wears every edge along a node path (one walker pass).
func wear_path(ids: PackedInt32Array, amount: float = WEAR_PER_PASS) -> void:
	for i: int in range(1, ids.size()):
		add_wear(ids[i - 1], ids[i], amount)

## Total metres of road per band [dirt, gravel, cobble] (outside the plaza).
func length_by_band() -> Array[float]:
	var out: Array[float] = [0.0, 0.0, 0.0]
	for k: Vector2i in wear:
		if plaza_nodes.has(k.x) and plaza_nodes.has(k.y):
			continue
		if edge_width(k.x, k.y) < LANE_W - 0.2:
			continue
		out[wear_band(float(wear[k]))] += nodes[k.x].distance_to(nodes[k.y])
	return out
