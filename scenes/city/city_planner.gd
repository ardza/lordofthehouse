class_name CityPlanner
extends RefCounted
## Grows a believable town in the sandbox (and for renders) the way a player
## would: civic and trade buildings set back from the streets first (their
## auto-routed lanes become the back streets), then homes packed shoulder to
## shoulder along every street, doors to the road, with the odd alley. Plots
## go through the same validity checks and auto roads as the build mode.

enum { EARLY, MID }

## [def id, x, z, facing x, facing z] anchors (facing = a point the door looks at).
const ANCHORS_EARLY: Array[Array] = [
	["tavern", 20.0, 42.0, 20.0, 30.0],
	["farm", -8.0, 66.0, -8.0, 40.0],
	["lumber_mill", -58.0, 12.0, -30.0, 28.0],
]
const ANCHORS_MID: Array[Array] = [
	["chapel", -26.0, 4.0, 0.0, 6.0],
	["market", 25.0, 15.0, 0.0, 16.0],
	["tavern", 18.0, 42.0, 18.0, 30.0],
	["smithy", -24.0, 42.0, -24.0, 30.0],
	["dungeon", -13.0, -9.0, 0.0, 0.0],
	["barracks", 31.0, -14.0, 10.0, -4.0],
	["house", -10.0, -24.0, -10.0, 0.0],
	["house", 12.0, -26.0, 12.0, 0.0],
	["townhouse", -36.0, 20.0, -10.0, 26.0],
	["house", 42.0, 54.0, 30.0, 34.0],
	["house", -40.0, 58.0, -30.0, 34.0],
	["lumber_mill", -66.0, 6.0, -40.0, 24.0],
	["quarry", 56.0, -40.0, 30.0, -10.0],
	["farm", 6.0, 70.0, 6.0, 40.0],
	["farm", -58.0, 64.0, -30.0, 40.0],
	["house", 58.0, 14.0, 40.0, 30.0],
	["hovel", -52.0, -26.0, -30.0, -10.0],
]

static func seed_town(city: Node, level: int) -> void:
	var anchors: Array[Array] = ANCHORS_MID if level == MID else ANCHORS_EARLY
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 2024 + level
	for a: Array in anchors:
		_place_near(city, String(a[0]), Vector2(float(a[1]), float(a[2])), Vector2(float(a[3]), float(a[4])), rng)
		_flush(city)
	var passes: int = 3 if level == MID else 1
	var budget: int = 140 if level == MID else 9
	for pass_i: int in passes:
		budget -= _frontage(city, rng, budget, level, pass_i)
		_flush(city)
		if budget <= 0:
			break

static func _flush(city: Node) -> void:
	city.call(&"_flush_world")

static func _builder(city: Node) -> CityBuilder:
	return city.get(&"builder") as CityBuilder

static var rejects: Dictionary = {}

static func _try(city: Node, id: String, c: Vector2, rot: float) -> int:
	var b: CityBuilder = _builder(city)
	var why: String = b.check_def(id, c, rot)
	if why != "" and not why.begins_with("Not enough"):
		rejects[why] = int(rejects.get(why, 0)) + 1
		return -1
	var route: Dictionary = b.plan_def(id, c, rot)
	if not bool(route.get("ok", false)):
		var r2: String = "route: " + String(route.get("reason", "?"))
		rejects[r2] = int(rejects.get(r2, 0)) + 1
		return -1
	return int(city.call(&"_sb_place", id, Vector3(c.x, 0.0, c.y), rot, false))

static func _place_near(city: Node, id: String, at: Vector2, look: Vector2, rng: RandomNumberGenerator) -> int:
	if (city.call(&"get_def", id) as Dictionary).is_empty():
		return -1
	for attempt: int in 40:
		var r: float = float(attempt) * 0.9
		var a: float = rng.randf() * TAU
		var c: Vector2 = at + Vector2(cos(a), sin(a)) * r
		var to: Vector2 = look - c
		var rot: float = snappedf(atan2(to.x, to.y), PI / 12.0)
		var uid: int = _try(city, id, c, rot)
		if uid > 0:
			return uid
	return -1

static func _home_for(d: float, level: int, rng: RandomNumberGenerator) -> String:
	var x: float = rng.randf()
	if level == EARLY:
		return "house" if x < 0.6 else "hovel"
	if d < 34.0:
		return "townhouse" if x < 0.55 else "house"
	if d < 56.0:
		return "house" if x < 0.6 else ("townhouse" if x < 0.72 else "hovel")
	return "hovel" if x < 0.55 else "house"

## Walks every street (both sides) placing homes flush with it. Returns placed.
static func _frontage(city: Node, rng: RandomNumberGenerator, budget: int, level: int, pass_i: int) -> int:
	var roads: CityRoads = city.get(&"roads") as CityRoads
	var radius: float = float(city.call(&"buildable_radius"))
	var lines: Array[Array] = _street_lines(roads)
	# Nearest streets first so the core fills before the outskirts.
	lines.sort_custom(func(a: Array, b: Array) -> bool: return _line_dist(a) < _line_dist(b))
	var placed: int = 0
	var plaza_c: Vector2 = CityRoads.PLAZA.get_center()
	for line: Array in lines:
		var pts: Array[Vector2] = []
		pts.assign(line[0])
		var half_w: float = float(line[1]) * 0.5
		for side: float in [1.0, -1.0]:
			var s: float = rng.randf_range(0.0, 3.0)
			var total: float = _length(pts)
			var run: int = 0
			while s < total and placed < budget:
				var at: Dictionary = _at(pts, s)
				var q: Vector2 = at["p"]
				var dir: Vector2 = at["d"]
				var nrm: Vector2 = Vector2(-dir.y, dir.x) * side
				var d: float = q.distance_to(plaza_c)
				if q.length() > radius - 3.0:
					s += 3.0
					continue
				var id: String = _home_for(d, level, rng)
				var fp: Vector2 = CityBuildings.footprint_of(city.call(&"get_def", id) as Dictionary)
				var c: Vector2 = q + nrm * (half_w + CityBuilder.ROAD_GAP + fp.y * 0.5) + dir * fp.x * 0.5
				var front: Vector2 = -nrm
				var rot: float = atan2(front.x, front.y)
				var uid: int = _try(city, id, c, rot)
				if uid > 0:
					placed += 1
					run += 1
					s += fp.x + CityBuilder.SIDE_GAP + rng.randf_range(0.0, 0.5)
					# An alley every few houses keeps the back plots reachable.
					if run >= 3 + rng.randi_range(0, 2) and pass_i < 2:
						run = 0
						s += 4.2
				else:
					s += 1.0
	return placed

static func _line_dist(line: Array) -> float:
	var pts: Array = line[0]
	var best: float = INF
	for p: Variant in pts:
		best = minf(best, (p as Vector2).distance_to(CityRoads.PLAZA.get_center()))
	return best

## Street polylines (chains of lane / highway edges, no door paths, no plaza).
static func _street_lines(roads: CityRoads) -> Array[Array]:
	var out: Array[Array] = []
	var seen: Dictionary = {}
	for s: int in roads.nodes.size():
		for nb: int in roads.adj[s]:
			var k: Vector2i = CityRoads.ekey(s, nb)
			if seen.has(k):
				continue
			if roads.edge_width(s, nb) < CityRoads.LANE_W - 0.1:
				continue
			if roads.plaza_nodes.has(s) and roads.plaza_nodes.has(nb):
				continue
			seen[k] = true
			out.append([[roads.nodes[s], roads.nodes[nb]] as Array[Vector2], roads.edge_width(s, nb)])
	# Merge consecutive collinear-ish edges into longer lines.
	return _merge(out)

static func _merge(edges: Array[Array]) -> Array[Array]:
	var lines: Array[Array] = []
	var used: Array[bool] = []
	used.resize(edges.size())
	used.fill(false)
	for i: int in edges.size():
		if used[i]:
			continue
		used[i] = true
		var pts: Array[Vector2] = []
		pts.assign(edges[i][0])
		var w: float = float(edges[i][1])
		var grown: bool = true
		while grown:
			grown = false
			for j: int in edges.size():
				if used[j] or absf(float(edges[j][1]) - w) > 0.2:
					continue
				var e: Array = edges[j][0]
				var a: Vector2 = e[0]
				var b: Vector2 = e[1]
				var tail: Vector2 = pts[pts.size() - 1]
				if tail.distance_to(a) < 0.05:
					pts.append(b)
				elif tail.distance_to(b) < 0.05:
					pts.append(a)
				else:
					continue
				used[j] = true
				grown = true
		lines.append([pts, w])
	return lines

static func _length(pts: Array[Vector2]) -> float:
	var l: float = 0.0
	for i: int in range(1, pts.size()):
		l += pts[i - 1].distance_to(pts[i])
	return l

static func _at(pts: Array[Vector2], s: float) -> Dictionary:
	var acc: float = 0.0
	for i: int in range(1, pts.size()):
		var seg: float = pts[i - 1].distance_to(pts[i])
		if acc + seg >= s or i == pts.size() - 1:
			var t: float = clampf((s - acc) / maxf(seg, 0.001), 0.0, 1.0)
			return {"p": pts[i - 1].lerp(pts[i], t), "d": (pts[i] - pts[i - 1]).normalized()}
		acc += seg
	return {"p": pts[0], "d": Vector2.RIGHT}
