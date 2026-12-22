class_name SimRoads
extends RefCounted
## Travel and emergent roads on the parcel graph.
## Distances are in leagues (1 map unit = 1 league). Every edge between
## neighbouring parcels carries `wear` (0..100): trail >= 15, dirt road >= 45,
## paved king's road >= 85 (paved crown roads cost stone upkeep, else they
## slip back to dirt). Travellers, caravans, convoys, couriers and armies wear
## the roads they use; unused paths grass over. Routing prefers roads, so
## popular routes reinforce themselves.

const BASE_SPEED: float = 8.0          # cost-leagues a day on open ground (tuned to the spread layout)
const LEVEL_AT: Array[float] = [0.0, 15.0, 45.0, 85.0]
const LEVEL_NAMES: Array[String] = ["none", "trail", "road", "king's road"]
const ROAD_SPEED: Array[float] = [1.0, 1.2, 1.45, 1.8]
const TERRAIN_COST: Dictionary = {"farmland": 1.0, "village": 1.0, "river": 1.15, "hills": 1.5, "woods": 1.3,
	"forest": 1.6, "moor": 1.25, "marsh": 1.7, "mountains": 2.2, "valley": 1.1, "plains": 0.95, "coast": 1.1}
const WEAR: Dictionary = {"army": 7.0, "caravan": 3.0, "travelers": 1.5, "convoy": 2.5, "courier": 0.6, "progress": 3.0}
const PAVED_STONE: float = 0.5
const MAX_VISIBLE_TRAVELERS: int = 24

# ------------------------------------------------------------------ state
static func st(c: SimCampaign) -> Dictionary:
	if not c.s.has("roads"):
		c.s["roads"] = {"wear": {}, "old_way": [], "used": {}, "unpaid": [], "travelers": [], "next_id": 1}
	return c.s["roads"]

## Old trails and the Old Way so a new map is not bare.
static func init(c: SimCampaign) -> void:
	var r: Dictionary = st(c)
	var cap: String = SimLand.seat_parcel(c, "capital")
	var rv: String = SimLand.seat_parcel(c, "rival_capital")
	for prov: String in ["horse_plains", "greywood", "saltmere_coast"]:
		_seed_path(c, cap, SimLand.seat_parcel(c, prov), 22.0)
	_seed_path(c, rv, SimLand.seat_parcel(c, "horse_plains"), 20.0)
	_seed_path(c, rv, SimLand.seat_parcel(c, "iron_highlands"), 30.0)
	# The Old Way: older than any house. Nobody mends it. It does not need mending.
	var ow: Array[String] = route(c, cap, SimLand.seat_parcel(c, "iron_highlands"), 1.0)["path"]
	for i: int in ow.size() - 1:
		var k: String = key(ow[i], ow[i + 1])
		(r["wear"] as Dictionary)[k] = 96.0
		(r["old_way"] as Array).append(k)

static func _seed_path(c: SimCampaign, a: String, b: String, w: float) -> void:
	var path: Array[String] = route(c, a, b, 1.0)["path"]
	for i: int in path.size() - 1:
		var k: String = key(path[i], path[i + 1])
		var wd: Dictionary = st(c)["wear"]
		wd[k] = maxf(float(wd.get(k, 0.0)), w)

static func key(a: String, b: String) -> String:
	return "%s|%s" % [a, b] if a < b else "%s|%s" % [b, a]

static func wear(c: SimCampaign, k: String) -> float:
	return float((st(c)["wear"] as Dictionary).get(k, 0.0))

static func level_of(w: float) -> int:
	var lv: int = 0
	for i: int in LEVEL_AT.size():
		if w >= LEVEL_AT[i]:
			lv = i
	return lv

static func level(c: SimCampaign, a: String, b: String) -> int:
	return level_of(wear(c, key(a, b)))

## Map node for a destination id: parcel id, province id, "capital",
## "rival_capital", or "fief:<id>" (its castle parcel).
static func node_of(c: SimCampaign, dest: String) -> String:
	if not SimLand.pdef(c, dest).is_empty():
		return dest
	if dest.begins_with("fief:") or dest.begins_with("castle:"):
		var f: Dictionary = SimLand.fief(c, dest.get_slice(":", 1))
		return String((f.get("castle", {}) as Dictionary).get("parcel", "")) if not f.is_empty() else ""
	return SimLand.seat_parcel(c, dest)

static func _terrain(c: SimCampaign, pid: String) -> float:
	return float(TERRAIN_COST.get(String(SimLand.pdef(c, pid).get("terrain", "")), 1.2))

## Cost-leagues to cross an edge (terrain and road included).
static func edge_cost(c: SimCampaign, a: String, b: String) -> float:
	var d: float = SimLand.pos(c, a).distance_to(SimLand.pos(c, b))
	return d * (_terrain(c, a) + _terrain(c, b)) * 0.5 / ROAD_SPEED[level(c, a, b)]

static func edge_days(c: SimCampaign, a: String, b: String, speed: float) -> float:
	return edge_cost(c, a, b) / (BASE_SPEED * maxf(0.1, speed))

## Cheapest path. -> {path: [parcel ids], days: float at speed, leagues: float}
static func route(c: SimCampaign, from: String, to: String, speed: float) -> Dictionary:
	var empty: Array[String] = []
	if from == "" or to == "":
		return {"path": empty, "days": 0.0, "leagues": 0.0}
	var dist: Dictionary = {from: 0.0}
	var prev: Dictionary = {}
	var open: Array[String] = [from]
	var done: Dictionary = {}
	while not open.is_empty():
		var bi: int = 0
		for i: int in open.size():
			if float(dist[open[i]]) < float(dist[open[bi]]):
				bi = i
		var u: String = open[bi]
		open.remove_at(bi)
		if done.has(u):
			continue
		done[u] = true
		if u == to:
			break
		for n: Variant in SimLand.pdef(c, u).get("neighbors", []):
			var v: String = String(n)
			if done.has(v):
				continue
			var nd: float = float(dist[u]) + edge_cost(c, u, v)
			if nd < float(dist.get(v, INF)):
				dist[v] = nd
				prev[v] = u
				open.append(v)
	if not dist.has(to):
		return {"path": empty, "days": 0.0, "leagues": 0.0}
	var path: Array[String] = [to]
	while path[path.size() - 1] != from:
		path.append(String(prev[path[path.size() - 1]]))
	path.reverse()
	var leagues: float = 0.0
	for i: int in path.size() - 1:
		leagues += SimLand.pos(c, path[i]).distance_to(SimLand.pos(c, path[i + 1]))
	return {"path": path, "days": float(dist[to]) / (BASE_SPEED * maxf(0.1, speed)), "leagues": leagues}

static func days_between(c: SimCampaign, from_id: String, to_id: String, speed: float = 1.0) -> float:
	return float(route(c, node_of(c, from_id), node_of(c, to_id), speed)["days"])

## Weakest road level along the best route (0 = some stretch has no road).
static func link_level(c: SimCampaign, from_id: String, to_id: String) -> int:
	var path: Array[String] = route(c, node_of(c, from_id), node_of(c, to_id), 1.0)["path"]
	if path.size() < 2:
		return 3
	var lv: int = 3
	for i: int in path.size() - 1:
		lv = mini(lv, level(c, path[i], path[i + 1]))
	return lv

static func avg_level(c: SimCampaign, from_id: String, to_id: String) -> float:
	var path: Array[String] = route(c, node_of(c, from_id), node_of(c, to_id), 1.0)["path"]
	if path.size() < 2:
		return 0.0
	var t: float = 0.0
	for i: int in path.size() - 1:
		t += float(level(c, path[i], path[i + 1]))
	return t / float(path.size() - 1)

## Caravan income bonus for trade with a province: +8% per average road level.
static func trade_bonus(c: SimCampaign, prov: String) -> float:
	return 1.0 + 0.08 * avg_level(c, "capital", prov)

# ------------------------------------------------------------------ movement
static func add_wear(c: SimCampaign, a: String, b: String, amt: float) -> void:
	var k: String = key(a, b)
	var wd: Dictionary = st(c)["wear"]
	wd[k] = clampf(float(wd.get(k, 0.0)) + amt, 0.0, 100.0)
	(st(c)["used"] as Dictionary)[k] = true

## Moves anything with {path, seg, t, speed, wear, size} along its path for
## `days`. Returns true once it has arrived at the last node.
static func advance(c: SimCampaign, m: Dictionary, days: float) -> bool:
	var path: Array = m["path"]
	var left: float = days
	while left > 0.0001 and int(m["seg"]) < path.size() - 1:
		var a: String = String(path[int(m["seg"])])
		var b: String = String(path[int(m["seg"]) + 1])
		var sd: float = maxf(0.05, edge_days(c, a, b, float(m.get("speed", 1.0))))
		var need: float = (1.0 - float(m["t"])) * sd
		if left >= need:
			left -= need
			add_wear(c, a, b, float(m.get("wear", 1.0)) * (1.0 + float(m.get("size", 0)) / 120.0))
			m["seg"] = int(m["seg"]) + 1
			m["t"] = 0.0
		else:
			m["t"] = float(m["t"]) + left / sd
			left = 0.0
	return int(m["seg"]) >= path.size() - 1

static func node_now(m: Dictionary) -> String:
	var path: Array = m["path"]
	if path.is_empty():
		return String(m.get("node", ""))
	var i: int = mini(int(m["seg"]), path.size() - 1)
	if float(m["t"]) > 0.5 and i + 1 < path.size():
		i += 1
	return String(path[i])

static func pos_now(c: SimCampaign, m: Dictionary) -> Vector2:
	var path: Array = m["path"]
	if path.is_empty():
		return SimLand.pos(c, String(m.get("node", "")))
	var i: int = mini(int(m["seg"]), path.size() - 1)
	var a: Vector2 = SimLand.pos(c, String(path[i]))
	if i + 1 >= path.size():
		return a
	return a.lerp(SimLand.pos(c, String(path[i + 1])), float(m["t"]))

static func eta(c: SimCampaign, m: Dictionary) -> float:
	var path: Array = m["path"]
	var d: float = 0.0
	for i: int in range(int(m["seg"]), path.size() - 1):
		var sd: float = edge_days(c, String(path[i]), String(path[i + 1]), float(m.get("speed", 1.0)))
		d += sd * ((1.0 - float(m["t"])) if i == int(m["seg"]) else 1.0)
	return d

static func path_points(c: SimCampaign, m: Dictionary) -> Array[Vector2]:
	var out: Array[Vector2] = [pos_now(c, m)]
	var path: Array = m["path"]
	for i: int in range(int(m["seg"]) + 1, path.size()):
		out.append(SimLand.pos(c, String(path[i])))
	return out

# ------------------------------------------------------------------ travellers
## Spawns a traveller. payload["on_arrive"] (optional) is handled in _arrive.
static func spawn(c: SimCampaign, kind: String, owner: String, from_id: String, to_id: String, size: int, payload: Dictionary) -> Dictionary:
	var a: String = node_of(c, from_id)
	var b: String = node_of(c, to_id)
	var speed: float = 1.4 if kind == "courier" else (0.8 if kind in ["caravan", "convoy"] else 1.0)
	var rt: Dictionary = route(c, a, b, speed)
	var r: Dictionary = st(c)
	var n: int = int(r["next_id"])
	r["next_id"] = n + 1
	var path: Array = []
	for p: String in rt["path"]:
		path.append(p)
	if path.is_empty():
		path = [a]
	var t: Dictionary = {"id": "t%d" % n, "kind": kind, "owner": owner, "path": path, "seg": 0, "t": 0.0, "speed": speed,
		"size": size, "wear": float(WEAR.get(kind, 1.0)), "from_id": from_id, "to_id": to_id, "payload": payload,
		"day": c.day()}
	(r["travelers"] as Array).append(t)
	return t

static func travelers_view(c: SimCampaign) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for t: Variant in st(c)["travelers"]:
		var td: Dictionary = t
		var path: Array = td["path"]
		out.append({"id": String(td["id"]), "kind": String(td["kind"]), "owner": String(td["owner"]),
			"from_pos": SimLand.pos(c, String(path[0])), "to_pos": SimLand.pos(c, String(path[path.size() - 1])),
			"pos": pos_now(c, td), "path": path_points(c, td), "progress": _progress(c, td), "size": int(td["size"]),
			"eta_days": snappedf(eta(c, td), 0.1), "label": String((td["payload"] as Dictionary).get("label", ""))})
	for a: Dictionary in SimArmies.visible_armies(c):
		out.append({"id": String(a["id"]), "kind": "army", "owner": String(a["owner"]), "from_pos": a["pos"], "to_pos": a["dest_pos"],
			"pos": a["pos"], "path": a["path"], "progress": 0.0, "size": int(a["size"]), "eta_days": a["eta_days"], "label": String(a["name"])})
	return out

static func _progress(c: SimCampaign, td: Dictionary) -> float:
	var path: Array = td["path"]
	if path.size() < 2:
		return 1.0
	var total: float = 0.0
	var done: float = 0.0
	for i: int in path.size() - 1:
		var l: float = SimLand.pos(c, String(path[i])).distance_to(SimLand.pos(c, String(path[i + 1])))
		total += l
		if i < int(td["seg"]):
			done += l
		elif i == int(td["seg"]):
			done += l * float(td["t"])
	return clampf(done / maxf(0.01, total), 0.0, 1.0)

static func daily(c: SimCampaign) -> void:
	var r: Dictionary = st(c)
	var keep: Array = []
	for t: Variant in r["travelers"]:
		var td: Dictionary = t
		if String(td["kind"]) == "caravan" and String(td["owner"]) == "player":
			var raider: Dictionary = SimArmies.hostile_near(c, node_now(td), "player")
			if not raider.is_empty():
				var loss: float = float((td["payload"] as Dictionary).get("value", 20.0))
				c.add_res("gold", -minf(loss, c.res("gold")))
				c.notify("%s fell on the caravan from %s. %d gold lost." % [String(raider["name"]), String((td["payload"] as Dictionary).get("label", "the road")), int(loss)], "bad")
				SimEpithets.bump(c, "misfortunes", 0.5)
				continue
		if advance(c, td, 1.0):
			_arrive(c, td)
		else:
			keep.append(td)
	r["travelers"] = keep

static func _arrive(c: SimCampaign, td: Dictionary) -> void:
	var p: Dictionary = td["payload"]
	match String(p.get("on_arrive", "")):
		"province_action":
			SimRealm.deliver(c, String(p["pid"]), StringName(String(p["act"])))
		"intel_action":
			SimIntel.deliver(c, String(p["hid"]), StringName(String(p["act"])))
		"letter":
			SimDocket.deliver_letter(c, String(p["item_id"]))
		_:
			pass

# ------------------------------------------------------------------ monthly
static func convoy(c: SimCampaign, fid: String) -> void:
	if c.chance(0.6):
		spawn(c, "convoy", "player", "capital", "fief:" + fid, 10, {"label": "Masons for %s" % String(SimLand.fief(c, fid).get("name", ""))})

static func tick_month(c: SimCampaign) -> void:
	_traffic(c)
	_decay(c)
	_loyalty(c)

static func _traffic(c: SimCampaign) -> void:
	# Caravans to the capital from trading and loyal lands.
	for pid: String in c.province_ids():
		var p: Dictionary = c.prov(pid)
		var trading: bool = int(p.get("trade_until", 0)) > c.day()
		var loyal: bool = c.is_loyal_to_player(pid) and float(p["loyalty"]) >= 60.0
		var ours: bool = String(p["owner"]) == "player"
		if trading or loyal or ours:
			spawn(c, "caravan", "player", pid, "capital", 8, {"label": String(c.defs.ref("provinces", pid).get("name", pid)), "value": 15.0 + (10.0 if trading else 0.0)})
		elif String(p["owner"]) == "rival":
			spawn(c, "caravan", "rival", pid, "rival_capital", 8, {"label": String(c.defs.ref("provinces", pid).get("name", pid)), "value": 15.0})
	if c.edict_active("merchant_charter"):
		spawn(c, "caravan", "player", "saltmere_coast", "capital", 10, {"label": "The Saltmere Coast", "value": 25.0})
	# Folk on the move: light wear between settlements, proportional to people.
	var hubs: Array[String] = ["capital"]
	for pid: String in c.province_ids():
		if String(c.prov(pid)["owner"]) != "rival":
			hubs.append(pid)
	for fid: String in SimLand.fief_ids(c):
		if SimLand.stage_index(String((SimLand.fief(c, fid)["castle"] as Dictionary)["stage"])) >= 2:
			hubs.append("fief:" + fid)
	for i: int in range(1, hubs.size()):
		var path: Array[String] = route(c, node_of(c, hubs[0]), node_of(c, hubs[i]), 1.0)["path"]
		var amt: float = 0.8 + float(SimLand.pdef(c, node_of(c, hubs[i])).get("population", 30)) / 60.0
		for j: int in path.size() - 1:
			add_wear(c, path[j], path[j + 1], amt)
	if hubs.size() > 1:
		spawn(c, "travelers", "player", String(c.pick(hubs.slice(1))), "capital", 4, {"label": String(c.pick(["Pilgrims", "Drovers", "A tinker", "Wedding guests", "Pedlars"]))})
	var r: Dictionary = st(c)
	while (r["travelers"] as Array).size() > MAX_VISIBLE_TRAVELERS * 2:
		(r["travelers"] as Array).pop_front()

static func _decay(c: SimCampaign) -> void:
	var r: Dictionary = st(c)
	var wd: Dictionary = r["wear"]
	var used: Dictionary = r["used"]
	var old_way: Array = r["old_way"]
	var paved_crown: Array[String] = []
	for k: Variant in wd.keys():
		var ks: String = String(k)
		var w: float = float(wd[k])
		if old_way.has(ks):
			wd[k] = maxf(w, 90.0)
			continue
		if not used.has(ks):
			w -= 3.0 if w < 45.0 else 1.5
		if w >= 85.0:
			var ends: PackedStringArray = ks.split("|")
			if SimLand.is_crown(c, ends[0]) or SimLand.is_crown(c, ends[1]):
				paved_crown.append(ks)
		if w <= 0.0:
			wd.erase(k)
		else:
			wd[k] = w
	var cost: float = PAVED_STONE * float(paved_crown.size())
	if cost > 0.0:
		if c.res("stone") >= cost:
			c.add_res("stone", -cost)
		else:
			for ks: String in paved_crown:
				wd[ks] = minf(float(wd[ks]), 84.0)
			c.notify("No stone for the king's roads. The paving is being carted off.", "info")
	r["used"] = {}

static func _loyalty(c: SimCampaign) -> void:
	for pid: String in c.province_ids():
		var p: Dictionary = c.prov(pid)
		if String(p["owner"]) == "rival":
			continue
		var lv: int = link_level(c, "capital", pid)
		if lv > 0:
			p["loyalty"] = clampf(float(p["loyalty"]) + 0.4 * float(lv), 0.0, 100.0)

static func roads_view(c: SimCampaign) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var r: Dictionary = st(c)
	var ks: Array = (r["wear"] as Dictionary).keys()
	ks.sort()
	for k: Variant in ks:
		var w: float = float((r["wear"] as Dictionary)[k])
		if w < 1.0:
			continue
		var ends: PackedStringArray = String(k).split("|")
		var lv: int = level_of(w)
		out.append({"a": ends[0], "b": ends[1], "a_pos": SimLand.pos(c, ends[0]), "b_pos": SimLand.pos(c, ends[1]),
			"wear": snappedf(w, 0.1), "level": lv, "level_name": LEVEL_NAMES[lv], "old_way": (r["old_way"] as Array).has(String(k))})
	return out
