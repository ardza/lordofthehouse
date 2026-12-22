class_name RealmFiefs
extends RefCounted
## Data adapter for parcels, fiefs, castles, roads, travelers and armies.
## In a campaign it reads the Simulation (Game.get_parcels / get_fiefs /
## get_castle / create_fief / edit_fief / get_roads / get_travelers /
## get_armies / dispatch_army / redirect_army / travel_days, see
## ARCHITECTURE.md "Parcels & fiefs" and "Roads, travel & armies").
## Without one (dev scene, tests, screenshots) it uses data/parcels.json and a
## small local model so the map and its editors still work.
## Normalised shapes handed to the map:
##   fief:     {id, name, parcel_ids: Array, lord_id, lord_name, colors{primary, secondary}, castle{name, stage, ...}}
##   road:     {key, a, b, a_pos: Vector2, b_pos: Vector2, wear 0..100 (absolute), level 0..3, old_way}
##   traveler: {id, kind caravan|travelers|convoy|courier, owner, path: PackedVector2Array, progress 0..1, size}
##   army:     {id, name, owner, pos: Vector2, path: PackedVector2Array, dest, eta_days, state, size,
##              visibility seen|rumoured, parcel_id}

const MARCH_SPEED: float = 6.0   # leagues per day (local fallback only)
const PARCELS_JSON: String = "res://data/parcels.json"

var local_fiefs: Array[Dictionary] = []
var local_armies: Array[Dictionary] = []
var local_roads: Dictionary = {}
var local_travelers: Array[Dictionary] = []
var _next_id: int = 1
## Sim -> map positions (seats spread per seed). Only positions read from the
## Simulation (or data/parcels.json) are converted; ids go back unchanged.
var layout: RealmLayout = null

func _v(p: Vector2) -> Vector2:
	return layout.to_view(p) if layout != null else p

func _vp(pts: PackedVector2Array) -> PackedVector2Array:
	return layout.path_to_view(pts) if layout != null else pts

func live() -> bool:
	return Game.has_campaign()

func live_armies() -> bool:
	return live()

# ------------------------------------------------------------- parcels & fiefs

func parcels() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var src: Array = []
	if live():
		src = Game.get_parcels()
	else:
		var f: FileAccess = FileAccess.open(PARCELS_JSON, FileAccess.READ)
		if f != null:
			var j: Variant = JSON.parse_string(f.get_as_text())
			if j is Dictionary:
				src = (j as Dictionary).get("items", []) as Array
	for v: Variant in src:
		var d: Dictionary = (v as Dictionary).duplicate()
		d["map_pos"] = _v(_vec(d.get("map_pos", Vector2.ZERO)))
		if not d.has("fief_id"):
			d["fief_id"] = ""
		if not d.has("crown"):
			d["crown"] = String(d.get("province_id", "")) == "capital"
		out.append(d)
	if out.size() > RealmParcels.MAX_PARCELS:
		push_warning("RealmFiefs: %d parcels, the map shows %d" % [out.size(), RealmParcels.MAX_PARCELS])
		out.resize(RealmParcels.MAX_PARCELS)
	return out

func fiefs() -> Array[Dictionary]:
	if not live():
		return local_fiefs.duplicate(true)
	var out: Array[Dictionary] = []
	for v: Variant in Game.get_fiefs():
		var f: Dictionary = (v as Dictionary).duplicate()
		if not f.has("parcel_ids"):
			f["parcel_ids"] = f.get("parcels", [])
		var house: Dictionary = f.get("house", {}) if f.get("house", {}) is Dictionary else {}
		if String(house.get("name", "")) != "" and house.has("primary"):
			f["colors"] = {"primary": house["primary"], "secondary": house.get("secondary", Color.WHITE)}
		var c: Variant = f.get("castle", null)
		if not (c is Dictionary):
			c = Game.get_castle(String(f.get("id", "")))
		if c is Dictionary and (c as Dictionary).has("map_pos"):
			c = (c as Dictionary).duplicate()
			(c as Dictionary)["map_pos"] = _v(_vec((c as Dictionary)["map_pos"]))
		f["castle"] = c
		out.append(f)
	return out

func create(parcel_ids: Array[String]) -> Dictionary:
	if live():
		return Game.create_fief(parcel_ids)
	var id: String = "fief_local_%d" % _next_id
	_next_id += 1
	local_fiefs.append({"id": id, "name": "New Fief", "parcel_ids": parcel_ids.duplicate(), "lord_id": "",
		"lord_name": "", "colors": {}, "castle": {}})
	return {"ok": true, "fief_id": id, "message": "The lands are marked out."}

func edit(fief_id: String, parcel_ids: Array[String]) -> Dictionary:
	if live():
		return Game.edit_fief(fief_id, parcel_ids)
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

func roads() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not live():
		for k: Variant in local_roads:
			out.append((local_roads[k] as Dictionary).duplicate())
		return out
	for v: Variant in Game.get_roads():
		var d: Dictionary = (v as Dictionary).duplicate()
		d["a_pos"] = _v(_vec(d.get("a_pos", Vector2.ZERO)))
		d["b_pos"] = _v(_vec(d.get("b_pos", Vector2.ZERO)))
		if not d.has("key"):
			d["key"] = "%s|%s" % [String(d.get("a", "")), String(d.get("b", ""))]
		out.append(d)
	return out

func travelers() -> Array[Dictionary]:
	if not live():
		return local_travelers.duplicate(true)
	var out: Array[Dictionary] = []
	var i: int = 0
	for v: Variant in Game.get_travelers():
		var d: Dictionary = (v as Dictionary).duplicate()
		i += 1
		# Hosts (and the King's progress) are drawn from get_armies().
		if String(d.get("kind", "")) in ["army", "progress"]:
			continue
		var path: PackedVector2Array = _path(d.get("path", []))
		if path.size() < 2:
			path = PackedVector2Array([_vec(d.get("from_pos", Vector2.ZERO)), _vec(d.get("to_pos", Vector2.ZERO))])
		d["path"] = _vp(path)
		if not d.has("id"):
			d["id"] = "t%d" % i
		out.append(d)
	return out

# ------------------------------------------------------------- armies

func armies() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var src: Array = local_armies.duplicate(true) if not live() else Game.get_armies()
	for v: Variant in src:
		var d: Dictionary = (v as Dictionary).duplicate()
		d["pos"] = _vec(d.get("pos", Vector2.ZERO))
		d["path"] = _path(d.get("path", []))
		if live():
			d["pos"] = _v(d["pos"] as Vector2)
			d["path"] = _vp(d["path"] as PackedVector2Array)
		if String(d.get("visibility", "seen")) == "visible":
			d["visibility"] = "seen"
		# The garrison camps beside the capital so it can be picked out.
		if String(d.get("state", "")) == "garrison":
			d["pos"] = (d["pos"] as Vector2) + Vector2(3.0, 1.8)
		if String(d.get("owner", "")) == "progress" and String(d.get("name", "")) == "":
			d["name"] = "The King's Progress"
		out.append(d)
	return out

## Orders a host to dest_id (seat / province / parcel id). "home" (the capital
## garrison) is dispatched; field hosts are redirected. dest_pos is used by the
## local fallback only.
func dispatch(army_id: String, dest_id: String, dest_pos: Vector2) -> Dictionary:
	if live():
		if army_id == "home":
			return Game.dispatch_army("", {}, dest_id)
		return Game.redirect_army(army_id, dest_id)
	for a: Dictionary in local_armies:
		if a["id"] == army_id:
			var from: Vector2 = a["pos"]
			a["path"] = PackedVector2Array([from, dest_pos])
			a["dest"] = dest_id
			a["state"] = "marching"
			a["eta_days"] = int(ceil(from.distance_to(dest_pos) / MARCH_SPEED))
			return {"ok": true, "message": "%s marches." % String(a.get("name", "The host")),
				"eta_days": a["eta_days"], "army_id": army_id}
	return {"ok": false, "message": "No such army."}

## Days of travel. In a campaign: Game.travel_days(from_id, to_id).
func eta_days(from_id: String, to_id: String, from: Vector2, to: Vector2) -> int:
	if live() and from_id != "" and to_id != "":
		return maxi(1, int(ceil(Game.travel_days(from_id, to_id))))
	return maxi(1, int(ceil(from.distance_to(to) / MARCH_SPEED)))

# ------------------------------------------------------------- local fallback world

## Starting trails between neighbouring seats (the capital -> Iron Highlands
## stretch is the paved Old Way), a little traffic that wears them in, the
## royal garrison and a rumoured rival column.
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
		_add_local_road(best[0], best[1], pos, 25.0, false)
	if pos.has("capital") and pos.has("horse_plains"):
		_add_local_road("capital", "horse_plains", pos, 55.0, false)
	if pos.has("capital") and pos.has("iron_highlands"):
		_add_local_road("capital", "iron_highlands", pos, 100.0, true)
	var demo: Array[Array] = [
		["caravan", "capital", "horse_plains", "independent", 0.35],
		["travelers", "greywood", "capital", "independent", 0.6],
		["convoy", "iron_highlands", "capital", "player", 0.2],
		["courier", "capital", "rival_capital", "player", 0.45],
	]
	for d: Array in demo:
		var a: String = d[1]
		var b: String = d[2]
		if not pos.has(a) or not pos.has(b):
			continue
		local_travelers.append({"id": "demo_%s" % String(d[0]), "kind": d[0], "owner": d[3],
			"path": PackedVector2Array([pos[a] as Vector2, pos[b] as Vector2]), "progress": float(d[4]),
			"size": 1, "road": _road_key_between(a, b)})
	if pos.has("capital"):
		local_armies.append({"id": "home", "name": "The Royal Garrison", "owner": "player",
			"pos": pos["capital"] as Vector2, "path": PackedVector2Array(), "dest": "",
			"eta_days": 0, "state": "garrison", "size": 640, "visibility": "seen", "parcel_id": "capital"})
	if pos.has("rival_capital") and pos.has("iron_highlands"):
		var rp: Vector2 = (pos["rival_capital"] as Vector2).lerp(pos["iron_highlands"] as Vector2, 0.35)
		local_armies.append({"id": "rival_1", "name": "Morcant's Vanguard", "owner": "rival",
			"pos": rp, "path": PackedVector2Array([rp, pos["iron_highlands"] as Vector2]), "dest": "iron_highlands",
			"eta_days": eta_days("", "", rp, pos["iron_highlands"] as Vector2), "state": "marching", "size": 900,
			"visibility": "rumoured"})

func _add_local_road(a: String, b: String, pos: Dictionary, wear: float, old_way: bool) -> void:
	var key: String = _road_key_between(a, b)
	if key == "":
		key = "%s|%s" % [a, b]
	local_roads[key] = {"key": key, "a": a, "b": b, "a_pos": pos[a], "b_pos": pos[b],
		"level": _level(wear), "wear": wear, "old_way": old_way}

func _road_key_between(a: String, b: String) -> String:
	for k: Variant in local_roads:
		var r: Dictionary = local_roads[k]
		if (r["a"] == a and r["b"] == b) or (r["a"] == b and r["b"] == a):
			return String(k)
	return ""

static func _level(wear: float) -> int:
	return 3 if wear >= 85.0 else (2 if wear >= 45.0 else (1 if wear >= 15.0 else 0))

## Traffic wears a local road in (same thresholds as the Simulation).
func wear_road(key: String, amount: float) -> void:
	if not local_roads.has(key):
		return
	var r: Dictionary = local_roads[key]
	r["wear"] = clampf(float(r["wear"]) + amount, 0.0, 100.0)
	r["level"] = _level(float(r["wear"]))

## Advances the local fallback one day.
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
		wear_road(String(t.get("road", "")), 0.6)
	for a: Dictionary in local_armies:
		var path: PackedVector2Array = a.get("path", PackedVector2Array())
		if a.get("state", "") != "marching" or path.size() < 2:
			continue
		var to: Vector2 = path[path.size() - 1]
		var nxt: Vector2 = (a["pos"] as Vector2).move_toward(to, MARCH_SPEED)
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
	if v is PackedVector2Array:
		return v
	var out: PackedVector2Array = PackedVector2Array()
	if v is Array:
		for p: Variant in (v as Array):
			out.append(_vec(p))
	return out
