class_name RealmFiefs
extends RefCounted
## Data adapter for parcels, fiefs, castles, roads, travelers and armies.
## Uses the Simulation API when present (Game.get_parcels / get_fiefs /
## create_fief / edit_fief / get_castle / get_roads / get_travelers /
## get_armies / dispatch_army), else a local store so the map, the editors
## and the tests work standalone. Shapes:
##   fief:     {id, name, parcel_ids: Array, lord_id, lord_name, colors{primary, secondary}, castle{name, stage}}
##   road:     {key, a, b, a_pos: Vector2, b_pos: Vector2, wear 0..100, level 0..3}
##   traveler: {id?, kind army|caravan|travelers|convoy|envoy|spy, owner, path: PackedVector2Array, progress 0..1, size}
##   army:     {id, name, owner, pos: Vector2, path: PackedVector2Array, dest, eta_days, state, size, visibility visible|rumoured|hidden}

const MARCH_SPEED: float = 5.4   # map units per day (fallback ETA estimate)

var local_fiefs: Array[Dictionary] = []
var local_armies: Array[Dictionary] = []
var local_roads: Dictionary = {}               # key -> road dict (fallback traffic model)
var local_travelers: Array[Dictionary] = []
var _next_id: int = 1

func _game(method: StringName) -> bool:
	return Game.has_campaign() and Game.has_method(method)

func live_fiefs() -> bool:
	return _game(&"get_fiefs")

func live_armies() -> bool:
	return _game(&"get_armies")

func parcels() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if _game(&"get_parcels"):
		for v: Variant in (Game.call(&"get_parcels") as Array):
			var d: Dictionary = (v as Dictionary).duplicate()
			d["map_pos"] = _vec(d.get("map_pos", Vector2.ZERO))
			out.append(d)
	return out

func fiefs() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if live_fiefs():
		for v: Variant in (Game.call(&"get_fiefs") as Array):
			var f: Dictionary = (v as Dictionary).duplicate()
			if not f.has("castle") and Game.has_method(&"get_castle"):
				var c: Variant = Game.call(&"get_castle", String(f.get("id", "")))
				f["castle"] = c if c is Dictionary else {}
			out.append(f)
		return out
	return local_fiefs.duplicate()

func create(parcel_ids: Array[String]) -> Dictionary:
	if _game(&"create_fief"):
		var r: Variant = Game.call(&"create_fief", parcel_ids)
		if r is Dictionary:
			var d: Dictionary = r
			if not d.has("fief_id") and d.has("id"):
				d["fief_id"] = d["id"]
			return d
		return {"ok": String(r) != "", "fief_id": String(r), "message": ""}
	var id: String = "fief_local_%d" % _next_id
	_next_id += 1
	local_fiefs.append({"id": id, "name": "New Fief", "parcel_ids": parcel_ids.duplicate(), "lord_id": "",
		"lord_name": "", "colors": {}, "castle": {}})
	return {"ok": true, "fief_id": id, "message": "The lands are marked out."}

func edit(fief_id: String, parcel_ids: Array[String]) -> Dictionary:
	if _game(&"edit_fief"):
		var r: Variant = Game.call(&"edit_fief", fief_id, parcel_ids)
		return r if r is Dictionary else {"ok": bool(r), "message": ""}
	for f: Dictionary in local_fiefs:
		if f["id"] == fief_id:
			f["parcel_ids"] = parcel_ids.duplicate()
			return {"ok": true, "message": ""}
	return {"ok": false, "message": "No such fief."}

## Seeds a granted fief for the dev fixture so castles show in screenshots.
func seed_demo(parcel_ids: Array[String], fief_name: String, lord: String, castle_name: String, stage: int, colors: Dictionary) -> void:
	local_fiefs.append({"id": "fief_demo_%d" % _next_id, "name": fief_name, "parcel_ids": parcel_ids.duplicate(),
		"lord_id": "demo_lord", "lord_name": lord, "colors": colors,
		"castle": {"name": castle_name, "stage": stage}})
	_next_id += 1

# ------------------------------------------------------------- roads & travelers

func live_roads() -> bool:
	return _game(&"get_roads")

func roads() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not live_roads():
		for k: Variant in local_roads:
			out.append((local_roads[k] as Dictionary).duplicate())
		return out
	if live_roads():
		for v: Variant in (Game.call(&"get_roads") as Array):
			var d: Dictionary = (v as Dictionary).duplicate()
			d["a_pos"] = _vec(d.get("a_pos", Vector2.ZERO))
			d["b_pos"] = _vec(d.get("b_pos", Vector2.ZERO))
			if not d.has("key"):
				d["key"] = "%s|%s" % [String(d.get("a", "")), String(d.get("b", ""))]
			out.append(d)
	return out

func travelers() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not _game(&"get_travelers"):
		return local_travelers.duplicate(true)
	if _game(&"get_travelers"):
		var i: int = 0
		for v: Variant in (Game.call(&"get_travelers") as Array):
			var d: Dictionary = (v as Dictionary).duplicate()
			d["path"] = _path(d.get("path", []))
			if not d.has("id"):
				d["id"] = "t%d" % i
			i += 1
			out.append(d)
	return out

# ------------------------------------------------------------- armies

func armies() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if live_armies():
		for v: Variant in (Game.call(&"get_armies") as Array):
			var d: Dictionary = (v as Dictionary).duplicate()
			d["pos"] = _vec(d.get("pos", Vector2.ZERO))
			d["path"] = _path(d.get("path", []))
			out.append(d)
		return out
	return local_armies.duplicate(true)

## dest: a seat/province id (String) or a map position (Vector2); dest_pos is
## its map position (used by the local fallback).
func dispatch(army_id: String, dest: Variant, dest_pos: Vector2) -> Dictionary:
	if _game(&"dispatch_army"):
		var r: Variant = Game.call(&"dispatch_army", army_id, dest)
		return r if r is Dictionary else {"ok": bool(r), "message": ""}
	for a: Dictionary in local_armies:
		if a["id"] == army_id:
			var to: Vector2 = dest_pos
			a["path"] = PackedVector2Array([a["pos"] as Vector2, to])
			a["dest"] = dest
			a["state"] = "marching"
			a["eta_days"] = int(ceil((a["pos"] as Vector2).distance_to(to) / MARCH_SPEED))
			return {"ok": true, "message": "%s marches." % String(a.get("name", "The host"))}
	return {"ok": false, "message": "No such army."}

func eta_days(from: Vector2, to: Vector2) -> int:
	if _game(&"estimate_travel_days"):
		return int(Game.call(&"estimate_travel_days", from, to))
	return maxi(1, int(ceil(from.distance_to(to) / MARCH_SPEED)))

## Fallback world for dev / tests: starting trails (an MST between seats; the
## Capital - Horse Plains stretch is the well-worn "Old Way"), a little traffic
## that wears them in, your host at the capital and a rumoured rival column.
func seed_fallback(seats: Array[Dictionary]) -> void:
	local_roads.clear()
	local_travelers.clear()
	local_armies.clear()
	var pos: Dictionary = {}
	for st: Dictionary in seats:
		pos[String(st["key"])] = st["map_pos"] as Vector2
	var keys: Array[String] = []
	for k: Variant in pos:
		keys.append(String(k))
	if keys.is_empty():
		return
	var inside: Array[String] = [keys[0]]
	while inside.size() < keys.size():
		var best: Array[String] = ["", ""]
		var bd: float = INF
		for a: String in inside:
			for b: String in keys:
				if inside.has(b):
					continue
				var d: float = (pos[a] as Vector2).distance_to(pos[b] as Vector2)
				if d < bd:
					bd = d
					best = [a, b]
		inside.append(best[1])
		_add_local_road(best[0], best[1], pos, 1, 35.0)
	if pos.has("capital") and pos.has("horse_plains"):
		_add_local_road("capital", "horse_plains", pos, 2, 40.0)
	var demo: Array[Array] = [
		["caravan", "capital", "horse_plains", "independent", 0.35],
		["travelers", "greywood", "capital", "independent", 0.6],
		["convoy", "iron_highlands", "capital", "player", 0.2],
		["envoy", "capital", "rival_capital", "player", 0.45],
	]
	for d: Array in demo:
		var a: String = d[1]
		var b: String = d[2]
		if not pos.has(a) or not pos.has(b):
			continue
		var road: String = _road_key_between(a, b)
		local_travelers.append({"id": "demo_%s" % String(d[0]), "kind": d[0], "owner": d[3],
			"path": PackedVector2Array([pos[a] as Vector2, pos[b] as Vector2]), "progress": float(d[4]),
			"size": 1, "road": road, "from": a, "to": b})
	if pos.has("capital"):
		local_armies.append({"id": "host_royal", "name": "The Royal Host", "owner": "player",
			"pos": (pos["capital"] as Vector2) + Vector2(2.5, 1.5), "path": PackedVector2Array(), "dest": "",
			"eta_days": 0, "state": "camped", "size": 640, "visibility": "visible"})
	if pos.has("rival_capital") and pos.has("iron_highlands"):
		var rp: Vector2 = (pos["rival_capital"] as Vector2).lerp(pos["iron_highlands"] as Vector2, 0.35)
		local_armies.append({"id": "host_morcant", "name": "Morcant's Vanguard", "owner": "rival",
			"pos": rp, "path": PackedVector2Array([rp, pos["iron_highlands"] as Vector2]), "dest": "iron_highlands",
			"eta_days": eta_days(rp, pos["iron_highlands"] as Vector2), "state": "marching", "size": 900,
			"visibility": "rumoured"})

func _add_local_road(a: String, b: String, pos: Dictionary, level: int, wear: float) -> void:
	var key: String = _road_key_between(a, b)
	if key == "":
		key = "%s|%s" % [a, b]
	local_roads[key] = {"key": key, "a": a, "b": b, "a_pos": pos[a], "b_pos": pos[b], "level": level, "wear": wear}

func _road_key_between(a: String, b: String) -> String:
	for k: Variant in local_roads:
		var r: Dictionary = local_roads[k]
		if (r["a"] == a and r["b"] == b) or (r["a"] == b and r["b"] == a):
			return String(k)
	return ""

## Adds wear to a local road (traffic). Wear 0..100 within a level; a road
## that fills its wear grows a level (trail -> dirt road -> king's road).
func wear_road(key: String, amount: float) -> void:
	if not local_roads.has(key):
		return
	var r: Dictionary = local_roads[key]
	var w: float = float(r["wear"]) + amount
	var lv: int = int(r["level"])
	while w >= 100.0 and lv < 3:
		w -= 100.0
		lv += 1
	r["wear"] = minf(w, 100.0)
	r["level"] = lv

## Advances local (fallback) armies, travelers and road wear one day.
func tick_local_day() -> void:
	for t: Dictionary in local_travelers:
		var path: PackedVector2Array = t["path"]
		var length: float = maxf(path[0].distance_to(path[path.size() - 1]), 1.0)
		var p: float = float(t["progress"]) + MARCH_SPEED * 0.8 / length
		if p >= 1.0:
			p = 0.0
			path.reverse()
			t["path"] = path
		t["progress"] = p
		wear_road(String(t.get("road", "")), 1.5)
	for a: Dictionary in local_armies:
		var path: PackedVector2Array = a.get("path", PackedVector2Array())
		if a.get("state", "") != "marching" or path.size() < 2:
			continue
		var to: Vector2 = path[path.size() - 1]
		var pos: Vector2 = a["pos"]
		var nxt: Vector2 = pos.move_toward(to, MARCH_SPEED)
		a["pos"] = nxt
		a["path"] = PackedVector2Array([nxt, to])
		a["eta_days"] = int(ceil(nxt.distance_to(to) / MARCH_SPEED))
		if nxt.distance_to(to) < 0.01:
			a["state"] = "camped"
			a["path"] = PackedVector2Array()

static func _vec(v: Variant) -> Vector2:
	if v is Vector2:
		return v
	if v is Array and (v as Array).size() >= 2:
		return Vector2(float((v as Array)[0]), float((v as Array)[1]))
	return Vector2.ZERO

static func _path(v: Variant) -> PackedVector2Array:
	var out: PackedVector2Array = PackedVector2Array()
	if v is PackedVector2Array:
		return v
	if v is Array:
		for p: Variant in (v as Array):
			out.append(_vec(p))
	return out
