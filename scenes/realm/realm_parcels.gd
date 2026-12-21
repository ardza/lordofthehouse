class_name RealmParcels
extends RefCounted
## Parcels: the small named pieces of land that provinces (and fiefs) are made
## of. Territory is a warped Voronoi diagram over parcel sites (map space,
## 0..100). The SAME warp is implemented in realm_terrain.gdshader so border
## lines drawn on the GPU match the CPU assignment exactly.
##
## Parcel: {id, name, province_id, map_pos: Vector2, fief_id: String}
## Uses Game.get_parcels() when the Simulation provides it, else generates a
## deterministic fallback layout around the seats.

const MAX_PARCELS: int = 64
const WARP_AMP: float = 3.2

const NAMES: Array[String] = [
	"Ashford", "Kettle Moor", "Wrenfield", "Hollowmere", "Stonebridge", "Briarwatch",
	"Cold Harrow", "Eldmoor", "Fallowgate", "Greyhollow", "Hartsend", "Ironbrook",
	"Larkspur Vale", "Mirefen", "Northcombe", "Oakenshaw", "Pellmire", "Quarrytop",
	"Ravensholt", "Saltmarsh", "Thornbury", "Underfell", "Vexley", "Whitlow",
	"Yarrowdown", "Amberleigh", "Blackrill", "Crowsfoot", "Dunmere", "Embersby",
	"Foxhallow", "Gallowmead", "Hearthwick", "Ivydale", "Juniper Rise", "Kingsmoot",
	"Lowmarsh", "Merrowby", "Nettlecombe", "Oxley Downs", "Pikesend", "Redwater",
	"Sedgemoor", "Tallow Hill", "Umberhide", "Wealdstone", "Wyvernstead", "Yewmarch",
	"Barrowfield", "Candlemoor", "Deepdene", "Elderholt", "Fernwick", "Glenhallow",
	"Highmoor", "Inkwell", "Kestrel Fold", "Longbarrow", "Millstream", "Nightford",
	"Oldcastle", "Pinehurst", "Rookhaven", "Silverlea",
]

static func warp(m: Vector2) -> Vector2:
	return Vector2(
		sin(m.y * 0.09 + 1.3) + 0.5 * sin(m.y * 0.23 + m.x * 0.05 + 0.7),
		sin(m.x * 0.08 + 0.4) + 0.5 * sin(m.x * 0.21 - m.y * 0.06 + 2.1)) * WARP_AMP

## Index of the nearest parcel (warped space) or -1.
static func nearest(parcels: Array[Dictionary], m: Vector2) -> int:
	var p: Vector2 = m + warp(m)
	var best: int = -1
	var bd: float = INF
	for i: int in parcels.size():
		var d: float = p.distance_squared_to(parcels[i]["map_pos"] as Vector2)
		if d < bd:
			bd = d
			best = i
	return best

## Fallback parcels: one at every seat, plus a jittered grid over the land,
## each assigned to the nearest seat. land_fn(map_pos) -> bool.
static func generate(seats: Array[Dictionary], land_fn: Callable) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var counters: Dictionary = {}
	for s: Dictionary in seats:
		var key: String = s["key"]
		out.append({"id": "%s_p0" % key, "name": "", "province_id": key,
			"map_pos": s["map_pos"] as Vector2, "fief_id": "", "seat": true})
		counters[key] = 1
	var step: float = 11.5
	var gy: float = 3.0
	var row: int = 0
	while gy < 98.0:
		var gx: float = 3.0 + (step * 0.5 if row % 2 == 1 else 0.0)
		while gx < 98.0:
			var j: Vector2 = Vector2(_hashf(row * 131 + int(gx), 1), _hashf(row * 131 + int(gx), 2)) - Vector2(0.5, 0.5)
			var m: Vector2 = Vector2(gx, gy) + j * step * 0.6
			gx += step
			if not bool(land_fn.call(m)):
				continue
			var too_close: bool = false
			for p: Dictionary in out:
				if (p["map_pos"] as Vector2).distance_to(m) < step * 0.62:
					too_close = true
					break
			if too_close or out.size() >= MAX_PARCELS:
				continue
			var best_key: String = ""
			var bd: float = INF
			for s: Dictionary in seats:
				var d: float = (s["map_pos"] as Vector2).distance_to(m + warp(m))
				if d < bd:
					bd = d
					best_key = s["key"]
			var n: int = counters[best_key]
			counters[best_key] = n + 1
			out.append({"id": "%s_p%d" % [best_key, n], "name": "", "province_id": best_key,
				"map_pos": m, "fief_id": "", "seat": false})
		gy += step * 0.866
		row += 1
	# Names: deterministic by order.
	for i: int in out.size():
		out[i]["name"] = NAMES[(i * 7 + 3) % NAMES.size()]
	return out

static func _hashf(n: int, salt: int) -> float:
	var h: int = (n * 73856093) ^ (salt * 19349663) ^ 1187
	h = (h ^ (h >> 13)) * 1274126177
	return float(absi(h ^ (h >> 16)) % 10000) / 10000.0

## Adjacency from a raster of parcel indices (row-major, w x h).
static func adjacency(raster: PackedInt32Array, w: int, h: int, count: int) -> Array[PackedInt32Array]:
	var sets: Array[Dictionary] = []
	for i: int in count:
		sets.append({})
	for y: int in h:
		for x: int in w:
			var a: int = raster[y * w + x]
			if a < 0:
				continue
			if x + 1 < w:
				var b: int = raster[y * w + x + 1]
				if b >= 0 and b != a:
					sets[a][b] = true
					sets[b][a] = true
			if y + 1 < h:
				var c: int = raster[(y + 1) * w + x]
				if c >= 0 and c != a:
					sets[a][c] = true
					sets[c][a] = true
	var out: Array[PackedInt32Array] = []
	for i: int in count:
		var arr: PackedInt32Array = PackedInt32Array()
		for k: Variant in sets[i]:
			arr.append(int(k))
		out.append(arr)
	return out

## True if the parcel indices form one connected group under adjacency.
static func is_contiguous(ids: Array[int], adj: Array[PackedInt32Array]) -> bool:
	if ids.size() <= 1:
		return true
	var inset: Dictionary = {}
	for i: int in ids:
		inset[i] = true
	var seen: Dictionary = {ids[0]: true}
	var stack: Array[int] = [ids[0]]
	while not stack.is_empty():
		var cur: int = stack.pop_back()
		for n: int in adj[cur]:
			if inset.has(n) and not seen.has(n):
				seen[n] = true
				stack.append(n)
	return seen.size() == ids.size()
