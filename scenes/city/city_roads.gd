class_name CityRoads
extends RefCounted
## Road / footpath graph of the capital. Painted onto the terrain mask, used
## for build-snap alignment and as the waypoint network citizens walk on.

var nodes: PackedVector2Array = PackedVector2Array()
var adj: Array[PackedInt32Array] = []
## Width (m) of the road each node belongs to (for edge-flush snapping).
var widths: PackedFloat32Array = PackedFloat32Array()

const MAIN_W: float = 3.2
const LANE_W: float = 1.6

func add_node(p: Vector2, width: float = LANE_W) -> int:
	nodes.append(p)
	adj.append(PackedInt32Array())
	widths.append(width)
	return nodes.size() - 1

func link(a: int, b: int) -> void:
	if a == b:
		return
	if not adj[a].has(b):
		adj[a].append(b)
	if not adj[b].has(a):
		adj[b].append(a)

func unlink(a: int, b: int) -> void:
	var ia: int = adj[a].find(b)
	if ia >= 0:
		adj[a].remove_at(ia)
	var ib: int = adj[b].find(a)
	if ib >= 0:
		adj[b].remove_at(ib)

## Builds the starting street plan and paints it. Returns nothing.
func generate(terrain: CityTerrain) -> void:
	var noise: FastNoiseLite = FastNoiseLite.new()
	noise.seed = 77
	noise.frequency = 0.03
	# Inner ring round the keep (cobbled).
	var ring: Array[int] = []
	var ring_r: float = 10.0
	var ring_n: int = 16
	for i: int in ring_n:
		var a: float = TAU * float(i) / float(ring_n)
		ring.append(add_node(Vector2(cos(a), sin(a)) * ring_r, MAIN_W))
	for i: int in ring_n:
		link(ring[i], ring[(i + 1) % ring_n])
	# Outer lane ring (dirt).
	var outer: Array[int] = []
	var outer_n: int = 28
	for i: int in outer_n:
		var a: float = TAU * float(i) / float(outer_n) + 0.05
		var rr: float = 31.0 + noise.get_noise_1d(float(i) * 9.0) * 3.0
		outer.append(add_node(Vector2(cos(a), sin(a)) * rr, LANE_W))
	for i: int in outer_n:
		link(outer[i], outer[(i + 1) % outer_n])
	# Four main roads, from the inner ring out into the countryside.
	var dirs: Array[float] = [PI * 0.5, 0.0, PI, -PI * 0.5]   # south(+z), east, west, north(-z)
	for d: float in dirs:
		var prev: int = ring[int(round(fposmod(d, TAU) / TAU * float(ring_n))) % ring_n]
		var r: float = ring_r + 4.0
		var crossed_outer: bool = false
		while r < 118.0:
			var wob: float = noise.get_noise_2d(r * 1.3, d * 40.0) * clampf((r - 14.0) / 25.0, 0.0, 1.0) * 6.0
			var dir: Vector2 = Vector2(cos(d), sin(d))
			var p: Vector2 = dir * r + dir.orthogonal() * wob
			# Northern road ends at the river bank (a ford/bridge).
			if p.y < CityTerrain.river_z(p.x) + 15.0:
				break
			var cur: int = add_node(p, MAIN_W)
			link(prev, cur)
			if not crossed_outer and r >= 31.0:
				crossed_outer = true
				var best: int = _nearest_in(outer, p)
				link(cur, best)
			prev = cur
			r += 5.0
	_paint(terrain)

func _nearest_in(ids: Array[int], p: Vector2) -> int:
	var best: int = ids[0]
	var bd: float = INF
	for i: int in ids:
		var d: float = nodes[i].distance_squared_to(p)
		if d < bd:
			bd = d
			best = i
	return best

func _paint(terrain: CityTerrain) -> void:
	for i: int in nodes.size():
		for j: int in adj[i]:
			if j > i:
				paint_edge(terrain, i, j)
	# Keep courtyard and a small market square.
	terrain.paint_disc(Vector2.ZERO, 12.5, 1, 1.0)
	terrain.commit_mask()

func paint_edge(terrain: CityTerrain, i: int, j: int) -> void:
	var w: float = minf(widths[i], widths[j])
	var a: Vector2 = nodes[i]
	var b: Vector2 = nodes[j]
	var cobble: bool = w >= MAIN_W and a.length() < 24.0 and b.length() < 24.0
	terrain.paint_segment(a, b, w + 0.6, 0, 1.0)
	if cobble:
		terrain.paint_segment(a, b, w, 1, 0.9)

## Closest point on any road edge: {"point": Vector2, "dir": Vector2, "dist": float, "width": float, "a": int, "b": int}
func nearest_edge(p: Vector2) -> Dictionary:
	var best: Dictionary = {}
	var bd: float = INF
	for i: int in nodes.size():
		for j: int in adj[i]:
			if j <= i:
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
				best = {"point": q, "dir": ab.normalized(), "dist": d, "width": minf(widths[i], widths[j]), "a": i, "b": j, "t": t}
	return best

func nearest_node(p: Vector2) -> int:
	var best: int = -1
	var bd: float = INF
	for i: int in nodes.size():
		var d: float = nodes[i].distance_squared_to(p)
		if d < bd:
			bd = d
			best = i
	return best

## Connects a point (e.g. a building's door) to the network with a footpath.
## Returns the new node id at `p`.
func connect_point(p: Vector2, terrain: CityTerrain) -> int:
	var e: Dictionary = nearest_edge(p)
	var door: int = add_node(p, LANE_W)
	if e.is_empty():
		return door
	var a: int = int(e["a"])
	var b: int = int(e["b"])
	var t: float = float(e["t"])
	var join: int
	if t < 0.08:
		join = a
	elif t > 0.92:
		join = b
	else:
		join = add_node(e["point"] as Vector2, minf(widths[a], widths[b]))
		unlink(a, b)
		link(a, join)
		link(join, b)
	link(door, join)
	if terrain != null:
		terrain.paint_segment(p, nodes[join], LANE_W + 0.4, 0, 0.85)
	return door

## Dijkstra over the graph; returns world xz waypoints from a to b (inclusive).
func find_path(from_id: int, to_id: int) -> PackedVector2Array:
	var out: PackedVector2Array = PackedVector2Array()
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
	var open: Array[int] = [from_id]
	while not open.is_empty():
		var bi: int = 0
		for k: int in open.size():
			if dist[open[k]] < dist[open[bi]]:
				bi = k
		var u: int = open[bi]
		open.remove_at(bi)
		if u == to_id:
			break
		if done[u] == 1:
			continue
		done[u] = 1
		for v: int in adj[u]:
			var nd: float = dist[u] + nodes[u].distance_to(nodes[v])
			if nd < dist[v]:
				dist[v] = nd
				prev[v] = u
				open.append(v)
	if from_id != to_id and prev[to_id] == -1:
		return out
	var cur: int = to_id
	var rev: Array[Vector2] = []
	while cur != -1:
		rev.append(nodes[cur])
		if cur == from_id:
			break
		cur = prev[cur]
	rev.reverse()
	for v2: Vector2 in rev:
		out.append(v2)
	return out
