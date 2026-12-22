class_name RealmLayout
extends RefCounted
## Spreads the noble seats across the realm per campaign seed, and bends the
## whole map to match.
##
## The Simulation keeps fixed league positions (data/provinces.json,
## data/parcels.json) for travel and contiguity. The map shows a smoothly
## warped copy of them: every seat moves out towards its own province's land
## (farthest-point choice among candidates inside the province, weighted
## outwards, never bunched in the middle), and a smooth displacement field
## (Gaussian RBF, pinned at the coast) carries parcels, roads, travellers,
## armies and castles with it. The field is checked to be fold-free, so
## neighbouring parcels stay neighbours.
##
## Spaces: "sim" = the Simulation's map_pos, "view" = what the map draws.
## RealmFiefs converts everything it reads with to_view(); ids (never
## positions) go back to the Simulation.

const MAP_SIZE: float = 100.0
## No two seats closer than this fraction of the map's width.
const MIN_SEAT_FRAC: float = 0.19
## How far a seat may move from its Simulation position (leagues).
const MAX_SHIFT: float = 15.0
const SIGMA: float = 15.0
## Seats stay this far inside the land's rounded-square outline (0..1).
const LAND_LIMIT: float = 0.80
## Field must keep at least this much local area (fold-free, no crushing).
const MIN_JACOBIAN: float = 0.4

var seed_value: int = 0
var seat_from: Dictionary = {}    # key -> Vector2 (sim)
var seat_to: Dictionary = {}      # key -> Vector2 (view)
var _pts: PackedVector2Array = PackedVector2Array()
var _coef: PackedVector2Array = PackedVector2Array()

static func min_seat_dist() -> float:
	return MIN_SEAT_FRAC * MAP_SIZE

## Identity layout (tests / no seats).
static func identity() -> RealmLayout:
	return RealmLayout.new()

## seats: [{key, map_pos (sim), kind}] ; parcels: [{province_id, map_pos (sim), seat}]
static func solve(seed_in: int, seats: Array[Dictionary], parcels: Array[Dictionary]) -> RealmLayout:
	var lay: RealmLayout = RealmLayout.new()
	lay.seed_value = seed_in
	if seats.size() < 2:
		return lay
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = hash("realm_layout_%d" % seed_in)
	var keys: Array[String] = []
	var anchor: Dictionary = {}
	for s: Dictionary in seats:
		var k: String = String(s["key"])
		keys.append(k)
		anchor[k] = s["map_pos"] as Vector2
		lay.seat_from[k] = s["map_pos"] as Vector2
	# Each province's own land: its parcel sites (sim space).
	var land: Dictionary = {}
	for k: String in keys:
		land[k] = PackedVector2Array()
	for p: Dictionary in parcels:
		var pk: String = String(p.get("province_id", ""))
		if land.has(pk) and not bool(p.get("seat", false)):
			(land[pk] as PackedVector2Array).append(p["map_pos"] as Vector2)
	# Capitals first, then the provinces in a seeded order.
	var order: Array[String] = []
	var rest: Array[String] = []
	for s: Dictionary in seats:
		if StringName(s.get("kind", &"")) == &"capital":
			order.append(String(s["key"]))
		else:
			rest.append(String(s["key"]))
	for i: int in range(rest.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var t: String = rest[i]
		rest[i] = rest[j]
		rest[j] = t
	order.append_array(rest)
	var target: Dictionary = {}
	for k: String in order:
		target[k] = _pick(k, anchor, target, land[k] as PackedVector2Array, rng)
	_relax(keys, anchor, target)
	# Fit the field; shrink the moves until it is fold-free.
	var scale: float = 1.0
	for attempt: int in 6:
		lay._fit(keys, anchor, target, scale)
		if lay._min_jacobian() >= MIN_JACOBIAN:
			break
		scale *= 0.8
	for k: String in keys:
		lay.seat_to[k] = lay.to_view(anchor[k] as Vector2)
	return lay

## Farthest-point choice among candidates inside the seat's own province.
static func _pick(k: String, anchor: Dictionary, placed: Dictionary, own: PackedVector2Array, rng: RandomNumberGenerator) -> Vector2:
	var a: Vector2 = anchor[k]
	var best: Vector2 = a
	var best_score: float = -INF
	for i: int in 64:
		var c: Vector2 = a
		if i > 0:
			if own.is_empty():
				c = a + Vector2(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0)) * MAX_SHIFT
			else:
				var q: Vector2 = own[rng.randi_range(0, own.size() - 1)]
				c = a.lerp(q, rng.randf_range(0.2, 0.85)) + Vector2(rng.randf_range(-3.0, 3.0), rng.randf_range(-3.0, 3.0))
		if c.distance_to(a) > MAX_SHIFT:
			c = a + (c - a).normalized() * MAX_SHIFT
		if _se(c) > LAND_LIMIT:
			continue
		# distance to every seat already placed, and to the anchors of the rest
		var dmin: float = INF
		for o: Variant in anchor:
			var ok: String = String(o)
			if ok == k:
				continue
			var op: Vector2 = placed[ok] if placed.has(ok) else anchor[ok]
			dmin = minf(dmin, c.distance_to(op))
		var centre: float = c.distance_to(Vector2(50, 50))
		var score: float = minf(dmin, 34.0) + centre * 0.22 - c.distance_to(a) * 0.12 + rng.randf() * 4.0
		if score > best_score:
			best_score = score
			best = c
	return best

## Push any pair closer than the minimum apart (within each seat's limits).
static func _relax(keys: Array[String], anchor: Dictionary, target: Dictionary) -> void:
	var want: float = min_seat_dist() + 1.5
	for it: int in 60:
		var moved: bool = false
		for i: int in keys.size():
			for j: int in range(i + 1, keys.size()):
				var pa: Vector2 = target[keys[i]]
				var pb: Vector2 = target[keys[j]]
				var d: float = pa.distance_to(pb)
				if d >= want:
					continue
				moved = true
				var dir: Vector2 = (pb - pa).normalized() if d > 0.01 else Vector2.RIGHT
				var push: float = (want - d) * 0.5 + 0.1
				target[keys[i]] = _limit(pa - dir * push, anchor[keys[i]] as Vector2)
				target[keys[j]] = _limit(pb + dir * push, anchor[keys[j]] as Vector2)
		if not moved:
			return

static func _limit(c: Vector2, a: Vector2) -> Vector2:
	var out: Vector2 = c
	if out.distance_to(a) > MAX_SHIFT:
		out = a + (out - a).normalized() * MAX_SHIFT
	var tries: int = 0
	while _se(out) > LAND_LIMIT and tries < 20:
		out = out.lerp(Vector2(50, 50), 0.05)
		tries += 1
	return out

## Rounded-square radius (matches the land outline in RealmTerrain).
static func _se(m: Vector2) -> float:
	var d: Vector2 = (m - Vector2(50, 50)) / 50.0
	return pow(pow(absf(d.x), 4.0) + pow(absf(d.y), 4.0), 0.25)

# ------------------------------------------------------------------ field

func _fit(keys: Array[String], anchor: Dictionary, target: Dictionary, scale: float) -> void:
	var pts: PackedVector2Array = PackedVector2Array()
	var disp: PackedVector2Array = PackedVector2Array()
	for k: String in keys:
		pts.append(anchor[k] as Vector2)
		disp.append(((target[k] as Vector2) - (anchor[k] as Vector2)) * scale)
	# Pins: the coast ring stays where it is.
	var ring: int = 28
	for i: int in ring:
		var a: float = TAU * float(i) / float(ring)
		var p: Vector2 = Vector2(50, 50) + Vector2(cos(a), sin(a)) * 62.0
		pts.append(p)
		disp.append(Vector2.ZERO)
	var n: int = pts.size()
	var g: Array[PackedFloat64Array] = []
	for i: int in n:
		var row: PackedFloat64Array = PackedFloat64Array()
		row.resize(n)
		for j: int in n:
			row[j] = _kernel(pts[i].distance_squared_to(pts[j]))
		row[i] += 1e-4
		g.append(row)
	var cx: PackedFloat64Array = _solve(g, disp, 0)
	var cy: PackedFloat64Array = _solve(g, disp, 1)
	_pts = pts
	_coef = PackedVector2Array()
	for i: int in n:
		_coef.append(Vector2(cx[i], cy[i]))

static func _kernel(d2: float) -> float:
	return exp(-d2 / (2.0 * SIGMA * SIGMA))

## Gaussian elimination with partial pivoting.
static func _solve(g: Array[PackedFloat64Array], rhs: PackedVector2Array, axis: int) -> PackedFloat64Array:
	var n: int = g.size()
	var a: Array[PackedFloat64Array] = []
	var b: PackedFloat64Array = PackedFloat64Array()
	b.resize(n)
	for i: int in n:
		a.append(g[i].duplicate())
		b[i] = rhs[i].x if axis == 0 else rhs[i].y
	for c: int in n:
		var piv: int = c
		for r: int in range(c + 1, n):
			if absf(a[r][c]) > absf(a[piv][c]):
				piv = r
		if piv != c:
			var tr: PackedFloat64Array = a[c]
			a[c] = a[piv]
			a[piv] = tr
			var tb: float = b[c]
			b[c] = b[piv]
			b[piv] = tb
		var d: float = a[c][c]
		if absf(d) < 1e-12:
			continue
		for r: int in range(c + 1, n):
			var f: float = a[r][c] / d
			if f == 0.0:
				continue
			var row: PackedFloat64Array = a[r]
			for k: int in range(c, n):
				row[k] -= f * a[c][k]
			a[r] = row
			b[r] -= f * b[c]
	var x: PackedFloat64Array = PackedFloat64Array()
	x.resize(n)
	for r: int in range(n - 1, -1, -1):
		var s: float = b[r]
		for k: int in range(r + 1, n):
			s -= a[r][k] * x[k]
		x[r] = s / a[r][r] if absf(a[r][r]) > 1e-12 else 0.0
	return x

func displacement(m: Vector2) -> Vector2:
	var d: Vector2 = Vector2.ZERO
	for i: int in _pts.size():
		d += _coef[i] * _kernel(m.distance_squared_to(_pts[i]))
	return d

## Sim position -> map (view) position.
func to_view(m: Vector2) -> Vector2:
	if _pts.is_empty():
		return m
	return m + displacement(m)

## Map (view) position -> sim position (fixed-point inverse).
func to_sim(v: Vector2) -> Vector2:
	if _pts.is_empty():
		return v
	var m: Vector2 = v
	for i: int in 12:
		m = v - displacement(m)
	return m

func path_to_view(pts: PackedVector2Array) -> PackedVector2Array:
	var out: PackedVector2Array = PackedVector2Array()
	for p: Vector2 in pts:
		out.append(to_view(p))
	return out

## Smallest determinant of the warp's Jacobian over the map.
func _min_jacobian() -> float:
	var worst: float = INF
	var h: float = 0.5
	for gy: int in 26:
		for gx: int in 26:
			var m: Vector2 = Vector2(float(gx) * 4.0, float(gy) * 4.0)
			var dx: Vector2 = (to_view(m + Vector2(h, 0)) - to_view(m - Vector2(h, 0))) / (2.0 * h)
			var dy: Vector2 = (to_view(m + Vector2(0, h)) - to_view(m - Vector2(0, h))) / (2.0 * h)
			worst = minf(worst, dx.x * dy.y - dx.y * dy.x)
	return worst

func min_jacobian() -> float:
	return _min_jacobian() if not _pts.is_empty() else 1.0

## Closest pair of seats in view space.
func min_pair_distance() -> float:
	var best: float = INF
	var ks: Array = seat_to.keys()
	for i: int in ks.size():
		for j: int in range(i + 1, ks.size()):
			best = minf(best, (seat_to[ks[i]] as Vector2).distance_to(seat_to[ks[j]] as Vector2))
	return best
