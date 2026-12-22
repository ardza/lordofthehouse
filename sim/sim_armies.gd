class_name SimArmies
extends RefCounted
## Armies are map entities. They march along the parcel graph (SimRoads),
## take days to arrive, can be seen coming (scouting), fight when hostile
## hosts meet or when one reaches a hostile seat, and come home afterwards.
## Also: the King's Royal Progress.

const MEET_LEAGUES: float = 5.0
const SCOUT_BASE: float = 16.0
const RUMOUR_EXTRA: float = 14.0
const PROGRESS_STAY_DAYS: int = 30

# ------------------------------------------------------------------ state
static func st(c: SimCampaign) -> Dictionary:
	if not c.s.has("armies"):
		c.s["armies"] = {"list": [], "next_id": 1}
	return c.s["armies"]

static func all(c: SimCampaign) -> Array:
	return st(c)["list"]

static func get_army(c: SimCampaign, aid: String) -> Dictionary:
	for a: Variant in all(c):
		if String((a as Dictionary)["id"]) == aid:
			return a
	return {}

static func _remove(c: SimCampaign, aid: String) -> void:
	var arr: Array = all(c)
	for i: int in arr.size():
		if String((arr[i] as Dictionary)["id"]) == aid:
			arr.remove_at(i)
			return

static func troop_count(troops: Dictionary) -> int:
	var n: int = 0
	for t: String in troops:
		n += int(troops[t])
	return n

## Slowest troop sets the pace (levy 4.5 = 1.0).
static func army_speed(c: SimCampaign, troops: Dictionary) -> float:
	var slow: float = 99.0
	for t: String in troops:
		if int(troops[t]) > 0:
			slow = minf(slow, float(c.defs.ref("troops", t).get("speed", 4.5)))
	if slow > 90.0:
		slow = 6.0
	return clampf(slow / 4.5, 0.8, 1.25)

static func hostile(a: String, b: String) -> bool:
	if a == b:
		return false
	return a == "player" or b == "player"

static func _dest_name(c: SimCampaign, dest: String) -> String:
	if dest == "capital":
		return String((SimRealm.capitals(c)["player"] as Dictionary).get("name", "your capital"))
	if dest == "rival_capital":
		return String(c.rival()["seat"])
	if not c.defs.ref("provinces", dest).is_empty():
		return String(c.defs.ref("provinces", dest)["name"])
	if dest.begins_with("fief:"):
		return String(SimLand.fief(c, dest.get_slice(":", 1)).get("name", "a fief"))
	return String(SimLand.pdef(c, dest).get("name", dest))

static func _new(c: SimCampaign, owner: String, general: Dictionary, troops: Dictionary, from_id: String, dest: String, intent: String) -> Dictionary:
	var a: String = SimRoads.node_of(c, from_id)
	var b: String = SimRoads.node_of(c, dest)
	var speed: float = army_speed(c, troops)
	var rt: Dictionary = SimRoads.route(c, a, b, speed)
	var path: Array = []
	for p: String in rt["path"]:
		path.append(p)
	if path.is_empty():
		path = [a]
	var arm: Dictionary = st(c)
	var n: int = int(arm["next_id"])
	arm["next_id"] = n + 1
	var gname: String = String(general.get("name", "A captain"))
	var short: String = gname.split(" ")[mini(1, gname.split(" ").size() - 1)] if gname.split(" ").size() > 1 else gname
	var rec: Dictionary = {"id": "a%d" % n, "owner": owner, "general_id": String(general.get("id", "")),
		"general": general.duplicate(), "name": "%s's host" % short if owner != "progress" else "The Royal Progress",
		"troops": troops.duplicate(), "path": path, "seg": 0, "t": 0.0, "speed": snappedf(speed, 0.01), "wear": SimRoads.WEAR["army"],
		"size": troop_count(troops), "dest": dest, "state": "marching", "intent": intent, "supply": 1.0,
		"seen": owner == "player", "warned": owner == "player", "home": from_id, "fief_id": "", "day": c.day(), "stay_until": 0}
	all(c).append(rec)
	return rec

# ------------------------------------------------------------------ player orders
static func general_dict(c: SimCampaign, cid: String) -> Dictionary:
	var ch: Dictionary = c.ch(cid)
	if ch.is_empty():
		return SimWar.player_general(c)
	var sk: float = float(ch["skill"])
	for t: Variant in ch["traits"]:
		sk += float(c.defs.ref("traits", String(t)).get("skill_mod", 0.0))
	var doc: String = String(ch.get("doctrine", ""))
	return {"id": cid, "name": String(ch["name"]), "doctrine": doc if doc != "" else "ridge_holder", "skill": clampf(sk, 0.1, 1.0)}

static func _in_field(c: SimCampaign, cid: String) -> bool:
	for a: Variant in all(c):
		if String((a as Dictionary)["general_id"]) == cid:
			return true
	return false

static func dispatch(c: SimCampaign, general_id: String, troops: Dictionary, dest: String, intent: String = "") -> Dictionary:
	if SimRoads.node_of(c, dest) == "":
		return {"ok": false, "message": "No such place on the map.", "eta_days": 0.0}
	var home: Dictionary = c.s["army"]
	var send: Dictionary = {}
	if troops.is_empty():
		for t: String in home:
			if int(home[t]) > 0:
				send[t] = int(home[t])
	else:
		for t: String in troops:
			var n: int = int(troops[t])
			if n < 0 or n > int(home.get(t, 0)):
				return {"ok": false, "message": "You do not have that many men at home.", "eta_days": 0.0}
			if n > 0:
				send[t] = n
	if troop_count(send) < 10:
		return {"ok": false, "message": "You need at least 10 men to march.", "eta_days": 0.0}
	var gid: String = general_id
	if gid == "":
		gid = String(SimWar.player_general(c).get("id", ""))
	var gch: Dictionary = c.ch(gid)
	if gid != "" and (gch.is_empty() or String(gch["side"]) != "player" or String(gch["status"]) != "free"):
		return {"ok": false, "message": "That commander cannot lead your men.", "eta_days": 0.0}
	if gid != "" and _in_field(c, gid):
		return {"ok": false, "message": "%s is already in the field." % String(gch["name"]), "eta_days": 0.0}
	if intent == "":
		intent = "attack" if _hostile_dest(c, dest) else "move"
	if intent == "attack" and _rival_dest(c, dest) and int(c.rival().get("truce_until", 0)) > c.day():
		c.rival()["truce_until"] = 0
		SimEpithets.bump(c, "betrayals")
		SimDocket.chronicle(c, "Broke the truce with %s." % String(c.rival()["name"]))
	for t: String in send:
		c.add_troops(t, -int(send[t]))
	var rec: Dictionary = _new(c, "player", general_dict(c, gid), send, "capital", dest, intent)
	var e: float = SimRoads.eta(c, rec)
	c.emit("army_changed", [String(rec["id"])])
	c.emit("resources_changed")
	return {"ok": true, "message": "%s marches for %s. About %d days on the road." % [String(rec["name"]), _dest_name(c, dest), ceili(e)],
		"eta_days": snappedf(e, 0.1), "army_id": String(rec["id"])}

static func _rival_dest(c: SimCampaign, dest: String) -> bool:
	if dest == "rival_capital":
		return true
	return String(c.prov(dest).get("owner", "")) == "rival"

static func _hostile_dest(c: SimCampaign, dest: String) -> bool:
	if dest == "rival_capital":
		return true
	var p: Dictionary = c.prov(dest)
	return not p.is_empty() and String(p["owner"]) != "player"

static func redirect(c: SimCampaign, aid: String, dest: String) -> Dictionary:
	var a: Dictionary = get_army(c, aid)
	if a.is_empty() or String(a["owner"]) != "player":
		return {"ok": false, "message": "No such host of yours.", "eta_days": 0.0}
	if SimRoads.node_of(c, dest) == "":
		return {"ok": false, "message": "No such place on the map.", "eta_days": 0.0}
	_reroute(c, a, dest)
	a["intent"] = "attack" if _hostile_dest(c, dest) else ("return" if dest == "capital" else "move")
	a["state"] = "marching"
	var e: float = SimRoads.eta(c, a)
	c.emit("army_changed", [aid])
	return {"ok": true, "message": "%s turns toward %s. About %d days." % [String(a["name"]), _dest_name(c, dest), ceili(e)], "eta_days": snappedf(e, 0.1)}

static func recall(c: SimCampaign, aid: String) -> Dictionary:
	var a: Dictionary = get_army(c, aid)
	if a.is_empty() or String(a["owner"]) != "player":
		return {"ok": false, "message": "No such host of yours.", "eta_days": 0.0}
	_reroute(c, a, "capital")
	a["intent"] = "return"
	a["state"] = "returning"
	var e: float = SimRoads.eta(c, a)
	c.emit("army_changed", [aid])
	return {"ok": true, "message": "%s turns for home. About %d days." % [String(a["name"]), ceili(e)], "eta_days": snappedf(e, 0.1)}

static func _reroute(c: SimCampaign, a: Dictionary, dest: String) -> void:
	var here: String = SimRoads.node_now(a)
	var rt: Dictionary = SimRoads.route(c, here, SimRoads.node_of(c, dest), float(a["speed"]))
	var path: Array = []
	for p: String in rt["path"]:
		path.append(p)
	if path.is_empty():
		path = [here]
	a["path"] = path
	a["seg"] = 0
	a["t"] = 0.0
	a["dest"] = dest

# ------------------------------------------------------------------ rival & rebels
static func rival_in_field(c: SimCampaign) -> bool:
	for a: Variant in all(c):
		if String((a as Dictionary)["owner"]) == "rival":
			return true
	return false

## Morcant sends a host from Blackmere. share = part of its army committed.
static func rival_dispatch(c: SimCampaign, target: String, share: float) -> Dictionary:
	var r: Dictionary = c.rival()
	var pool: Dictionary = r["army"]
	var send: Dictionary = {}
	for t: String in pool:
		var n: int = int(floor(float(pool[t]) * share))
		if n > 0:
			send[t] = n
			pool[t] = int(pool[t]) - n
	if troop_count(send) < 10:
		for t: String in send:
			pool[t] = int(pool[t]) + int(send[t])
		return {}
	var rec: Dictionary = _new(c, "rival", SimWar.rival_general(c), send, "rival_capital", target, "attack")
	if target == "capital":
		r["capital_threat"] = true
	c.emit("army_changed", [String(rec["id"])])
	return rec

static func rebel_host(c: SimCampaign, fid: String) -> void:
	var f: Dictionary = SimLand.fief(c, fid)
	var n: int = (f["parcels"] as Array).size()
	var stage: int = SimLand.stage_index(String((f["castle"] as Dictionary)["stage"]))
	var troops: Dictionary = {"levy_spear": 10 + n * 6 + int(SimLand.GARRISON.get(String((f["castle"] as Dictionary)["stage"]), 0)) / 2,
		"men_at_arms": n * 2 + stage * 3, "archers": n * 2}
	var lord: String = String(f["lord_id"])
	var g: Dictionary = general_dict(c, lord)
	if String(c.ch(lord).get("doctrine", "")) == "":
		g["doctrine"] = "brawler"
	var rec: Dictionary = _new(c, "rebel", g, troops, "fief:" + fid, "capital", "attack")
	rec["fief_id"] = fid
	var h: Dictionary = f.get("house", {})
	rec["house_name"] = String(h.get("name", "Rebels"))
	rec["colors"] = {"primary": String(h.get("primary", "#555555")), "secondary": String(h.get("secondary", "#dddddd"))}
	rec["seen"] = true
	rec["warned"] = true
	c.emit("army_changed", [String(rec["id"])])

# ------------------------------------------------------------------ scouting
static func scout_range(c: SimCampaign) -> float:
	return SCOUT_BASE + c.seat_skill("spymaster") * 16.0 + float(SimIntel.house_level(c, SimIntel.rival_id(c))) * 5.0

static func _watch_points(c: SimCampaign) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for pid: String in SimLand.parcel_ids(c):
		var prov: String = String(SimLand.pdef(c, pid).get("province_id", ""))
		if SimLand.is_crown(c, pid) or (c.prov(prov).size() > 0 and c.is_loyal_to_player(prov)):
			out.append(SimLand.pos(c, pid))
	for a: Variant in all(c):
		if String((a as Dictionary)["owner"]) == "player":
			out.append(SimRoads.pos_now(c, a))
	return out

## "seen" | "rumoured" | "hidden"
static func visibility(c: SimCampaign, a: Dictionary, points: Array[Vector2]) -> String:
	if String(a["owner"]) in ["player", "progress", "rebel"] or bool(a.get("always_seen", false)):
		return "seen"
	var p: Vector2 = SimRoads.pos_now(c, a)
	var best: float = INF
	for w: Vector2 in points:
		best = minf(best, w.distance_to(p))
	var rng: float = scout_range(c)
	if best <= rng:
		return "seen"
	if best <= rng + RUMOUR_EXTRA:
		return "rumoured"
	return "hidden"

static func view(c: SimCampaign, a: Dictionary, vis: String) -> Dictionary:
	var path: Array = a["path"]
	var dest_node: String = String(path[path.size() - 1]) if not path.is_empty() else ""
	var p: Vector2 = SimRoads.pos_now(c, a)
	var troops: Dictionary = (a["troops"] as Dictionary).duplicate()
	var pts: Array[Vector2] = SimRoads.path_points(c, a)
	if vis == "rumoured":
		# Uncertain: rounded position, no path, a guess at numbers.
		p = Vector2(roundf(p.x / 10.0) * 10.0, roundf(p.y / 10.0) * 10.0)
		pts = [p]
		troops = {}
	return {"id": String(a["id"]), "owner": String(a["owner"]), "general_id": String(a["general_id"]), "name": String(a["name"]),
		"troops": troops, "size": troop_count(a["troops"]) if vis == "seen" else int(round(float(troop_count(a["troops"])) / 25.0) * 25.0),
		"pos": p, "path": pts, "dest": String(a["dest"]), "dest_name": _dest_name(c, String(a["dest"])),
		"dest_pos": SimLand.pos(c, dest_node) if dest_node != "" else p, "eta_days": snappedf(SimRoads.eta(c, a), 0.1),
		"state": String(a["state"]), "supply": snappedf(float(a["supply"]), 0.01), "visibility": vis,
		"parcel_id": SimRoads.node_now(a), "intent": String(a["intent"])}

static func visible_armies(c: SimCampaign) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var pts: Array[Vector2] = _watch_points(c)
	for a: Variant in all(c):
		var vis: String = visibility(c, a, pts)
		if vis != "hidden":
			out.append(view(c, a, vis))
	return out

## The home garrison as a map entity, plus field hosts.
static func armies_view(c: SimCampaign) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var home: Dictionary = (c.s["army"] as Dictionary).duplicate()
	var cap: String = SimLand.seat_parcel(c, "capital")
	out.append({"id": "home", "owner": "player", "general_id": String(c.seat_holder("marshal")), "name": "The Capital Garrison",
		"troops": home, "size": troop_count(home), "pos": SimLand.pos(c, cap), "path": [SimLand.pos(c, cap)], "dest": "capital",
		"dest_name": _dest_name(c, "capital"), "dest_pos": SimLand.pos(c, cap), "eta_days": 0.0, "state": "garrison",
		"supply": 1.0, "visibility": "seen", "parcel_id": cap, "intent": "garrison"})
	out.append_array(visible_armies(c))
	return out

static func hostile_near(c: SimCampaign, node: String, to_owner: String) -> Dictionary:
	var p: Vector2 = SimLand.pos(c, node)
	for a: Variant in all(c):
		var ad: Dictionary = a
		if String(ad["owner"]) == "progress" or not hostile(String(ad["owner"]), to_owner):
			continue
		if SimRoads.pos_now(c, ad).distance_to(p) <= MEET_LEAGUES:
			return ad
	return {}

# ------------------------------------------------------------------ daily
static func daily(c: SimCampaign) -> void:
	var pts: Array[Vector2] = _watch_points(c)
	# Half-day steps so fast hosts cannot slip past each other unseen.
	for step: int in 2:
		for a: Variant in all(c).duplicate():
			var ad: Dictionary = a
			if get_army(c, String(ad["id"])).is_empty():
				continue
			if String(ad["state"]) in ["marching", "returning", "retreating"]:
				if SimRoads.advance(c, ad, 0.5):
					_arrive(c, ad)
		_meetings(c)
	for a: Variant in all(c).duplicate():
		var ad: Dictionary = a
		if get_army(c, String(ad["id"])).is_empty():
			continue
		if String(ad["state"]) in ["marching", "returning", "retreating"]:
			_supply(c, ad)
		elif String(ad["state"]) == "visiting" and c.day() >= int(ad["stay_until"]):
			_reroute(c, ad, "capital")
			ad["state"] = "returning"
			ad["intent"] = "return"
		_warn(c, ad, pts)

static func _supply(c: SimCampaign, a: Dictionary) -> void:
	var node: String = SimRoads.node_now(a)
	var own: bool = false
	match String(a["owner"]):
		"player", "progress":
			var prov: String = String(SimLand.pdef(c, node).get("province_id", ""))
			own = SimLand.is_crown(c, node) or (c.prov(prov).size() > 0 and c.is_loyal_to_player(prov))
		"rival":
			own = SimLand.parcel_owner(c, node) == "rival"
		_:
			own = true
	a["supply"] = clampf(float(a["supply"]) + (0.1 if own else -0.03), 0.0, 1.0)
	if float(a["supply"]) < 0.3:
		var tr: Dictionary = a["troops"]
		for t: String in tr:
			if int(tr[t]) > 0 and c.chance(0.3):
				tr[t] = int(tr[t]) - 1

static func _warn(c: SimCampaign, a: Dictionary, pts: Array[Vector2]) -> void:
	if bool(a.get("warned", false)) or String(a["owner"]) != "rival":
		return
	if visibility(c, a, pts) != "seen":
		return
	a["warned"] = true
	a["seen"] = true
	var where: String = String(SimLand.pdef(c, SimRoads.node_now(a)).get("name", "the border"))
	var days: int = ceili(SimRoads.eta(c, a))
	var txt: String = "%s's host was seen near %s, %d days from %s." % [String(c.rival()["name"]).trim_prefix("House "), where, days, _dest_name(c, String(a["dest"]))]
	c.notify(txt, "bad")
	c.emit("rival_action", [txt])

static func _meetings(c: SimCampaign) -> void:
	if not (c.s["pending_battle"] as Dictionary).is_empty():
		return
	var list: Array = all(c)
	for i: int in list.size():
		for j: int in range(i + 1, list.size()):
			var a: Dictionary = list[i]
			var b: Dictionary = list[j]
			if "progress" in [String(a["owner"]), String(b["owner"])] or not hostile(String(a["owner"]), String(b["owner"])):
				continue
			if SimRoads.pos_now(c, a).distance_to(SimRoads.pos_now(c, b)) <= MEET_LEAGUES:
				var mine: Dictionary = a if String(a["owner"]) == "player" else b
				var theirs: Dictionary = b if String(a["owner"]) == "player" else a
				_battle(c, mine, theirs, SimRoads.node_now(theirs), String(mine["intent"]) == "attack")
				return

## A battle between a field host of yours (or the home garrison if `mine` is
## empty) and an enemy host, at a parcel.
static func _battle(c: SimCampaign, mine: Dictionary, theirs: Dictionary, node: String, player_attacking: bool) -> void:
	var prov: String = String(SimLand.pdef(c, node).get("province_id", "capital"))
	var opts: Dictionary = {"enemy_troops": theirs["troops"], "enemy_general": theirs["general"], "enemy_army_id": String(theirs["id"]),
		"kind": "field", "enemy_fatigue": 1.0 - float(theirs["supply"])}
	if not mine.is_empty():
		opts["player_troops"] = mine["troops"]
		opts["player_general_id"] = String(mine["general_id"])
		opts["army_id"] = String(mine["id"])
		opts["player_fatigue"] = 1.0 - float(mine["supply"])
	if String(theirs["owner"]) == "rebel":
		opts["kind"] = "rebellion"
		opts["fief_id"] = String(theirs["fief_id"])
		opts["enemy_house_name"] = String(theirs.get("house_name", "Rebels"))
		opts["enemy_colors"] = theirs.get("colors", {})
		opts["enemy_source"] = "rebels"
	var setup: Dictionary = SimWar.make_setup(c, prov, player_attacking, opts)
	if setup.is_empty():
		return
	theirs["state"] = "besieging"
	if not mine.is_empty():
		mine["state"] = "besieging"
	c.emit("battle_requested", [setup])

static func _arrive(c: SimCampaign, a: Dictionary) -> void:
	var dest: String = String(a["dest"])
	match String(a["owner"]):
		"player":
			if String(a["intent"]) == "return" or (dest == "capital" and String(a["intent"]) != "attack"):
				_merge_home(c, a)
				return
			if String(a["intent"]) == "attack" and (c.s["pending_battle"] as Dictionary).is_empty():
				if dest == "rival_capital" and not bool(c.rival()["defeated"]):
					a["state"] = "besieging"
					var setup: Dictionary = SimWar.make_setup(c, "rival_capital", true, {"player_troops": a["troops"],
						"player_general_id": String(a["general_id"]), "army_id": String(a["id"]), "player_fatigue": 1.0 - float(a["supply"])})
					c.emit("battle_requested", [setup])
					return
				if _hostile_dest(c, dest):
					a["state"] = "besieging"
					var setup2: Dictionary = SimWar.make_setup(c, dest, true, {"player_troops": a["troops"],
						"player_general_id": String(a["general_id"]), "army_id": String(a["id"]), "player_fatigue": 1.0 - float(a["supply"])})
					c.emit("battle_requested", [setup2])
					return
			a["state"] = "garrison"
		"progress":
			if String(a["intent"]) == "return":
				_remove(c, String(a["id"]))
				c.notify("The Royal Progress is home. The court has missed you, mostly.", "info")
				c.emit("army_changed", [String(a["id"])])
				return
			a["state"] = "visiting"
			a["stay_until"] = c.day() + PROGRESS_STAY_DAYS
			c.notify("The King holds court in %s. The whole province turns out." % _dest_name(c, dest), "good")
			SimEpithets.bump(c, "provinces_visited")
			var vp: Dictionary = c.prov(dest)
			if not vp.is_empty():
				vp["loyalty"] = clampf(float(vp["loyalty"]) + 5.0, 0.0, 100.0)
				c.emit("province_changed", [dest])
			SimDocket.chronicle(c, "Held court in %s on royal progress." % _dest_name(c, dest))
		"rival", "rebel":
			if String(a["intent"]) == "return":
				_merge_rival(c, a)
				return
			if not (c.s["pending_battle"] as Dictionary).is_empty():
				return
			var target_ok: bool = dest == "capital" or String(c.prov(dest).get("owner", "")) == "player" or c.is_loyal_to_player(dest)
			if not target_ok and String(a["owner"]) == "rival":
				_head_home(c, a)
				return
			var local: Dictionary = {}
			for o: Variant in all(c):
				var od: Dictionary = o
				if String(od["owner"]) == "player" and SimRoads.node_now(od) == SimRoads.node_now(a):
					local = od
			if String(a["owner"]) == "rebel":
				_battle(c, local, a, SimRoads.node_now(a), false)
				return
			a["state"] = "besieging"
			var opts: Dictionary = {"enemy_troops": a["troops"], "enemy_general": a["general"], "enemy_army_id": String(a["id"]),
				"enemy_fatigue": 1.0 - float(a["supply"])}
			if not local.is_empty():
				opts["player_troops"] = local["troops"]
				opts["player_general_id"] = String(local["general_id"])
				opts["army_id"] = String(local["id"])
			if dest == "capital":
				c.notify("%s lays siege to your capital!" % String(c.rival()["name"]), "bad")
				c.emit("rival_action", ["%s besieges your capital." % String(c.rival()["name"])])
			else:
				c.notify("%s falls on %s!" % [String(c.rival()["name"]), _dest_name(c, dest)], "bad")
			var setup3: Dictionary = SimWar.make_setup(c, dest, false, opts)
			c.emit("battle_requested", [setup3])

static func _merge_home(c: SimCampaign, a: Dictionary) -> void:
	for t: String in a["troops"]:
		c.add_troops(t, int((a["troops"] as Dictionary)[t]))
	_remove(c, String(a["id"]))
	c.notify("%s is home." % String(a["name"]), "info")
	c.emit("army_changed", [String(a["id"])])
	c.emit("resources_changed")

static func _merge_rival(c: SimCampaign, a: Dictionary) -> void:
	for t: String in a["troops"]:
		c.add_troops_rival(t, int((a["troops"] as Dictionary)[t]))
	_remove(c, String(a["id"]))
	c.emit("army_changed", [String(a["id"])])

static func _head_home(c: SimCampaign, a: Dictionary) -> void:
	var home: String = "capital" if String(a["owner"]) == "player" else ("rival_capital" if String(a["owner"]) == "rival" else String(a["home"]))
	_reroute(c, a, home)
	a["intent"] = "return"
	a["state"] = "returning"

## After SimWar.apply_result: survivors go home; empty hosts vanish.
static func after_battle(c: SimCampaign, pb: Dictionary, won: bool) -> void:
	for key: String in ["army_id", "enemy_army_id"]:
		var aid: String = String(pb.get(key, ""))
		var a: Dictionary = get_army(c, aid)
		if a.is_empty():
			continue
		if troop_count(a["troops"]) <= 0 or String(a["owner"]) == "rebel":
			# A rebellion is settled by one battle either way.
			_remove(c, aid)
			c.emit("army_changed", [aid])
			continue
		var mine: bool = String(a["owner"]) == "player"
		var beaten: bool = (mine and not won) or (not mine and won)
		_head_home(c, a)
		a["state"] = "retreating" if beaten else "returning"
		a["supply"] = maxf(float(a["supply"]), 0.5)
	if String(pb.get("kind", "")) == "capital":
		c.rival()["capital_threat"] = false

## Field-army losses (SimWar.apply_result).
static func take_losses(c: SimCampaign, aid: String, troop: String, n: int) -> int:
	var a: Dictionary = get_army(c, aid)
	if a.is_empty():
		return 0
	var tr: Dictionary = a["troops"]
	var k: int = mini(n, int(tr.get(troop, 0)))
	tr[troop] = int(tr.get(troop, 0)) - k
	a["size"] = troop_count(tr)
	return k

# ------------------------------------------------------------------ royal progress
static func progress(c: SimCampaign) -> Dictionary:
	for a: Variant in all(c):
		if String((a as Dictionary)["owner"]) == "progress":
			return a
	return {}

static func king_away(c: SimCampaign) -> bool:
	return not progress(c).is_empty()

static func start_progress(c: SimCampaign, dest: String) -> Dictionary:
	if king_away(c):
		return {"ok": false, "message": "The King is already on the road.", "eta_days": 0.0}
	var p: Dictionary = c.prov(dest)
	if p.is_empty() or String(p["owner"]) == "rival":
		return {"ok": false, "message": "The King can only progress through friendly lands.", "eta_days": 0.0}
	var rid: String = String((c.s["house"] as Dictionary)["ruler_id"])
	var rec: Dictionary = _new(c, "progress", general_dict(c, rid), {"men_at_arms": 0}, "capital", dest, "progress")
	rec["troops"] = {}
	rec["speed"] = 1.1
	rec["wear"] = SimRoads.WEAR["progress"]
	c.add_res("gold", -30.0)
	var e: float = SimRoads.eta(c, rec)
	c.emit("army_changed", [String(rec["id"])])
	return {"ok": true, "message": "The Royal Progress sets out for %s with banners and wagons.\nAbout %d days on the road. Letters will be slow." % [_dest_name(c, dest), ceili(e)],
		"eta_days": snappedf(e, 0.1)}

static func end_progress(c: SimCampaign) -> Dictionary:
	var a: Dictionary = progress(c)
	if a.is_empty():
		return {"ok": false, "message": "The King is at home."}
	_reroute(c, a, "capital")
	a["state"] = "returning"
	a["intent"] = "return"
	return {"ok": true, "message": "The Royal Progress turns for home.", "eta_days": snappedf(SimRoads.eta(c, a), 0.1)}

static func progress_view(c: SimCampaign) -> Dictionary:
	var a: Dictionary = progress(c)
	if a.is_empty():
		return {"active": false}
	return {"active": true, "state": String(a["state"]), "dest": String(a["dest"]), "dest_name": _dest_name(c, String(a["dest"])),
		"pos": SimRoads.pos_now(c, a), "eta_days": snappedf(SimRoads.eta(c, a), 0.1),
		"days_left": maxi(0, int(a["stay_until"]) - c.day()) if String(a["state"]) == "visiting" else 0,
		"letter_delay_days": letter_delay(c)}

## Days a letter from the capital needs to reach the travelling King.
static func letter_delay(c: SimCampaign) -> int:
	var a: Dictionary = progress(c)
	if a.is_empty():
		return 0
	return ceili(float(SimRoads.route(c, SimLand.seat_parcel(c, "capital"), SimRoads.node_now(a), 1.4)["days"]))

static func tick_month(c: SimCampaign) -> void:
	var a: Dictionary = progress(c)
	if a.is_empty():
		return
	SimEpithets.bump(c, "progress_months")
	if String(a["state"]) == "visiting":
		var p: Dictionary = c.prov(String(a["dest"]))
		if not p.is_empty():
			p["loyalty"] = clampf(float(p["loyalty"]) + 6.0, 0.0, 100.0)
			p["unrest"] = maxf(0.0, float(p.get("unrest", 0.0)) - 8.0)
			p["rival_loyalty"] = clampf(float(p["rival_loyalty"]) - 3.0, 0.0, 100.0)
			c.emit("province_changed", [String(a["dest"])])
		c.faction_add("commoners", 1.0)
