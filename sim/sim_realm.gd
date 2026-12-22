class_name SimRealm
extends RefCounted
## Provinces (loyalty vs absorption), province actions, and the rival House AI.

const COOLDOWN_DAYS: int = 30
const ABSORB_LOYALTY: float = 75.0
const RIVAL_GRACE_DAYS: int = 120
const ACTIONS: Array[StringName] = [&"trade", &"gift", &"envoy", &"protect", &"absorb", &"demand", &"attack"]
const LABELS: Dictionary = {&"trade": "Open Trade", &"gift": "Send Gifts", &"envoy": "Send an Envoy",
	&"protect": "Offer Protection", &"absorb": "Absorb", &"demand": "Demand Tribute", &"attack": "Attack"}

# ------------------------------------------------------------------ views
static func view(c: SimCampaign, pid: String) -> Dictionary:
	var p: Dictionary = c.prov(pid)
	if p.is_empty():
		return {}
	var pd: Dictionary = c.defs.ref("provinces", pid)
	var mp: Array = pd.get("map_pos", [50, 50])
	var warden: String = String(p["warden"])
	return {
		"id": pid,
		"name": String(pd.get("name", pid)),
		"lore": String(pd.get("lore", "")),
		"owner": String(p["owner"]),
		"absorbed": bool(p["absorbed"]),
		"loyalty": float(p["loyalty"]),
		"rival_loyalty": float(p["rival_loyalty"]),
		"specialty": String(pd.get("specialty", "")),
		"specialty_text": String(pd.get("specialty_text", "")),
		"benefits_text": String(pd.get("benefits_text", "")),
		"map_pos": SimLayout.seat_pos(c, pid, Vector2(float(mp[0]), float(mp[1]))),
		"garrison": int(p["garrison"]),
		"unrest": float(p["unrest"]),
		"warden": warden,
		"warden_name": String(c.ch(warden).get("name", "")) if warden != "" else "",
		"protected": int(p.get("protected_until", 0)) > c.day(),
		"bandits": bool(p.get("bandits", false)),
		"loyal": c.is_loyal_to_player(pid),
		"status_text": status_text(c, pid),
	}

static func status_text(c: SimCampaign, pid: String) -> String:
	var p: Dictionary = c.prov(pid)
	match String(p["owner"]):
		"player":
			if float(p["unrest"]) > 50.0:
				return "Yours, and seething."
			return "Yours. Taxed in full."
		"rival":
			return "Held by %s." % String(c.rival()["name"])
	if bool(p.get("bandits", false)):
		return "Outlaws rule the roads."
	if float(p["loyalty"]) >= ABSORB_LOYALTY:
		return "Ready to swear fealty."
	if c.is_loyal_to_player(pid):
		return "Friendly. Pays tariffs."
	if float(p["rival_loyalty"]) > float(p["loyalty"]):
		return "Leaning toward Morcant."
	return "Undecided."

## The player's land and seat, chosen at setup. Saves from before the land
## had its own name get a stable generated one (never "<House>hold").
static func land_name(c: SimCampaign) -> String:
	var house: Dictionary = c.s.get("house", {})
	var n: String = String(house.get("land", "")).strip_edges()
	if n == "":
		n = PlaceNames.for_seed(int(c.s.get("seed", 0)))
	return n

static func capitals(c: SimCampaign) -> Dictionary:
	var caps: Dictionary = c.defs.doc_ref("provinces").get("capitals", {})
	var pc: Dictionary = caps.get("player", {"map_pos": [30, 60]})
	var rc: Dictionary = caps.get("rival", {"map_pos": [75, 30]})
	var pm: Array = pc.get("map_pos", [30, 60])
	var rm: Array = rc.get("map_pos", [75, 30])
	return {
		"player": {"id": "capital", "name": land_name(c), "map_pos": SimLayout.seat_pos(c, "capital", Vector2(float(pm[0]), float(pm[1])))},
		"rival": {"id": "rival_capital", "name": String(c.rival()["seat"]), "map_pos": SimLayout.seat_pos(c, "rival_capital", Vector2(float(rm[0]), float(rm[1]))), "defeated": bool(c.rival()["defeated"])},
	}

static func rival_view(c: SimCampaign) -> Dictionary:
	var r: Dictionary = c.rival()
	var agg: float = float(r["aggression"])
	var stance: String = "Watchful. Counting your soldiers."
	if bool(r["defeated"]):
		stance = "Broken. Their banners are ash."
	elif bool(r.get("capital_threat", false)):
		stance = "Marching on your capital!"
	elif agg >= 75.0:
		stance = "Sharpening swords. War is near."
	elif agg >= 50.0:
		stance = "Hostile. Raiding at the edges."
	elif agg < 25.0:
		stance = "Quiet. For now."
	var claimant: Dictionary = c.ch(String(r["claimant_id"]))
	var lore: String = ""
	for h: Dictionary in c.defs.table("houses"):
		if String(h["id"]) == String(r["id"]):
			var l: Variant = h.get("lore", "")
			lore = "\n".join(l as Array) if l is Array else String(l)
	return {
		"id": String(r["id"]),
		"name": String(r["name"]),
		"house_name": String(r["name"]),
		"seat": String(r["seat"]),
		"sigil": String(r.get("sigil", "raven")),
		"colors": {"primary": Color(String((r["colors"] as Dictionary)["primary"])), "secondary": Color(String((r["colors"] as Dictionary)["secondary"]))},
		"strength": c.rival_strength(),
		"aggression": agg,
		"stance_text": stance,
		"claimant": not claimant.is_empty() and String(claimant["status"]) != "dead",
		"claimant_name": String(claimant.get("name", "")),
		"lore": lore,
		"defeated": bool(r["defeated"]),
	}

# ------------------------------------------------------------------ actions
static func _cost(c: SimCampaign, pid: String, act: StringName) -> Dictionary:
	var p: Dictionary = c.prov(pid)
	match act:
		&"trade": return {"gold": 20.0}
		&"gift": return {"gold": 60.0}
		&"envoy": return {"gold": 15.0 * (1.0 - float(c.boon().get("envoy_discount", 0.0)))}
		&"protect": return {"gold": 40.0}
		&"absorb": return {"gold": 50.0}
	if pid != "" and act == &"demand" and String(p.get("owner", "")) == "player":
		return {}
	return {}

static func _cost_text(cost: Dictionary) -> String:
	var parts: Array[String] = []
	for k: String in cost:
		parts.append("%d %s" % [int(cost[k]), k.capitalize()])
	return ", ".join(parts) if not parts.is_empty() else "Free"

static func _cooldown_left(c: SimCampaign, pid: String, act: StringName) -> int:
	var cd: Dictionary = c.prov(pid).get("cooldowns", {})
	return maxi(0, int(cd.get(String(act), 0)) - c.day())

static func check(c: SimCampaign, pid: String, act: StringName) -> String:
	var p: Dictionary = c.prov(pid)
	if p.is_empty():
		return "Unknown province."
	if c.is_over():
		return "The war is over."
	var owner: String = String(p["owner"])
	var left: int = _cooldown_left(c, pid, act)
	match act:
		&"trade", &"gift":
			if owner != "independent":
				return "Only for provinces not yet sworn."
		&"envoy":
			if owner == "player":
				return "Already yours."
		&"protect":
			if owner == "rival":
				return "Morcant holds it."
			if int(p.get("protected_until", 0)) > c.day() and owner == "independent":
				return "Already under your protection."
		&"absorb":
			if owner != "independent":
				return "Only free provinces can be absorbed."
			if float(p["loyalty"]) < ABSORB_LOYALTY:
				return "Needs %d loyalty (now %d)." % [int(ABSORB_LOYALTY), int(p["loyalty"])]
		&"demand":
			if owner == "rival":
				return "Morcant holds it."
		&"attack":
			if owner == "player":
				return "Already yours."
			if c.soldiers() < 20:
				return "You need at least 20 soldiers at home."
			if not (c.s["pending_battle"] as Dictionary).is_empty():
				return "A battle is already being fought."
		_:
			return "Unknown action."
	if left > 0:
		return "Wait %d days." % left
	if not SimEconomy.can_afford(c, _cost(c, pid, act)):
		return "Not enough gold."
	return ""

static func actions(c: SimCampaign, pid: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for act: StringName in ACTIONS:
		var reason: String = check(c, pid, act)
		var label: String = String(LABELS[act])
		if act == &"protect" and String(c.prov(pid).get("owner", "")) == "player":
			label = "Reinforce Garrison"
		if act == &"demand" and String(c.prov(pid).get("owner", "")) == "player":
			label = "Levy Extra Taxes"
		out.append({"action": act, "label": label, "cost_text": _cost_text(_cost(c, pid, act)),
			"enabled": reason == "", "reason": reason})
	return out

static func action(c: SimCampaign, pid: String, act: StringName) -> Dictionary:
	var reason: String = check(c, pid, act)
	if reason != "":
		return {"ok": false, "message": reason}
	var p: Dictionary = c.prov(pid)
	var pname: String = String(c.defs.ref("provinces", pid).get("name", pid))
	SimEconomy.spend(c, _cost(c, pid, act))
	var cds: Dictionary = p["cooldowns"]
	cds[String(act)] = c.day() + COOLDOWN_DAYS
	if act == &"attack":
		cds.erase(String(act))
		var r0: Dictionary = SimArmies.dispatch(c, "", {}, pid, "attack")
		c.emit("province_changed", [pid])
		return {"ok": bool(r0["ok"]), "message": String(r0["message"]), "eta_days": r0.get("eta_days", 0.0), "army_id": r0.get("army_id", "")}
	if act in [&"trade", &"gift", &"envoy", &"protect", &"demand"]:
		# Envoys, gifts and tax-men ride there first.
		var t: Dictionary = SimRoads.spawn(c, "courier", "player", "capital", pid, 2,
			{"on_arrive": "province_action", "pid": pid, "act": String(act), "label": String(LABELS.get(act, ""))})
		var days: int = maxi(1, ceili(SimRoads.eta(c, t)))
		c.emit("province_changed", [pid])
		c.emit("resources_changed")
		return {"ok": true, "message": "%s set out for %s. Word should arrive in about %d days." % [_rider(act), pname, days],
			"eta_days": float(days), "en_route": true}
	return deliver(c, pid, act)

static func _rider(act: StringName) -> String:
	match act:
		&"trade": return "Your merchants have"
		&"gift": return "Your gift-wagons have"
		&"protect": return "Your soldiers have"
		&"demand": return "Your tax-men have"
	return "Your envoy has"

## En-route couriers (in_transit) for the UI: [{pid, act, eta_days}]
static func in_transit(c: SimCampaign, pid: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for t: Variant in SimRoads.st(c)["travelers"]:
		var td: Dictionary = t
		var pl: Dictionary = td["payload"]
		if String(pl.get("on_arrive", "")) == "province_action" and (pid == "" or String(pl["pid"]) == pid):
			out.append({"pid": String(pl["pid"]), "act": String(pl["act"]), "eta_days": snappedf(SimRoads.eta(c, td), 0.1)})
	return out

## The effect of a province action, once its riders arrive.
static func deliver(c: SimCampaign, pid: String, act: StringName) -> Dictionary:
	var p: Dictionary = c.prov(pid)
	if p.is_empty():
		return {"ok": false, "message": ""}
	var pname: String = String(c.defs.ref("provinces", pid).get("name", pid))
	var cds: Dictionary = p["cooldowns"]
	var msg: String = ""
	var spy: float = c.seat_skill("spymaster")
	var steward: float = c.seat_skill("steward")
	match act:
		&"trade":
			p["trade_until"] = c.day() + 90
			_loy(p, 5.0 + steward * 3.0)
			c.faction_add("merchants", 2.0)
			msg = "Caravans roll to %s. Coin and goodwill follow." % pname
		&"gift":
			_loy(p, 10.0)
			msg = "Your gifts are received in %s with loud thanks." % pname
		&"envoy":
			if String(p["owner"]) == "rival":
				p["rival_loyalty"] = clampf(float(p["rival_loyalty"]) - 8.0 - spy * 10.0, 0.0, 100.0)
				_loy(p, 3.0)
				msg = "Your envoy stirs old grudges against Morcant in %s." % pname
				if float(p["rival_loyalty"]) < 40.0:
					p["owner"] = "independent"
					p["absorbed"] = false
					msg = "%s throws off Morcant's yoke!" % pname
					c.emit("rival_action", ["%s has cast off Morcant rule." % pname])
			else:
				_loy(p, 3.0 + spy * 6.0)
				p["rival_loyalty"] = clampf(float(p["rival_loyalty"]) - 4.0 - spy * 6.0, 0.0, 100.0)
				msg = "Your envoy dines well in %s, and listens better." % pname
		&"protect":
			if String(p["owner"]) == "player":
				p["unrest"] = maxf(0.0, float(p["unrest"]) - 15.0)
				p["garrison"] = int(p["garrison"]) + 10
				msg = "Fresh soldiers march into %s. Unrest quiets." % pname
			else:
				p["protected_until"] = c.day() + 180
				_loy(p, 6.0)
				msg = "Your banners fly over %s's watchtowers. Morcant takes note." % pname
				var r: Dictionary = c.rival()
				r["aggression"] = clampf(float(r["aggression"]) + 3.0, 0.0, 100.0)
		&"absorb":
			p["owner"] = "player"
			p["absorbed"] = true
			p["unrest"] = 25.0
			var r: Dictionary = c.rival()
			r["aggression"] = clampf(float(r["aggression"]) + 12.0, 0.0, 100.0)
			c.faction_add("nobles", 4.0, "Nobles: 'New lands to grant!'", true)
			c.emit("province_absorbed", [pid, "player"])
			SimEpithets.bump(c, "provinces_absorbed")
			SimDocket.chronicle(c, "%s swore fealty to the crown." % pname)
			msg = "%s swears fealty. Full taxes, and new worries.\nBlackmere's ravens fly that night." % pname
		&"demand":
			if String(p["owner"]) == "player":
				var g: float = 40.0
				c.add_res("gold", g)
				p["unrest"] = clampf(float(p["unrest"]) + 15.0, 0.0, 100.0)
				msg = "Tax-men squeeze %d gold from %s. They will not be thanked." % [int(g), pname]
			else:
				var g2: float = 30.0 + float(p["loyalty"]) * 0.6
				c.add_res("gold", g2)
				_loy(p, -12.0)
				p["rival_loyalty"] = clampf(float(p["rival_loyalty"]) + 5.0, 0.0, 100.0)
				cds[String(act)] = c.day() + 60
				msg = "%s pays %d gold, through gritted teeth." % [pname, int(g2)]
	SimIntel.on_province_action(c, pid, act)
	if msg != "" and act != &"absorb":
		c.notify(msg.split("\n")[0], "info")
	c.emit("province_changed", [pid])
	c.emit("resources_changed")
	return {"ok": true, "message": msg}

static func _loy(p: Dictionary, d: float) -> void:
	p["loyalty"] = clampf(float(p["loyalty"]) + d, 0.0, 100.0)

## Attack on the rival capital (Blackmere). Not a province, so handled separately.
static func attack_rival_capital(c: SimCampaign) -> Dictionary:
	if bool(c.rival()["defeated"]):
		return {"ok": false, "message": "Blackmere has already fallen."}
	if c.soldiers() < 40:
		return {"ok": false, "message": "You need at least 40 soldiers at home to march on Blackmere."}
	return SimArmies.dispatch(c, "", {}, "rival_capital", "attack")

# ------------------------------------------------------------------ monthly
static func tick_month(c: SimCampaign) -> void:
	var backing: float = 0.0
	for pid: String in c.province_ids():
		var p: Dictionary = c.prov(pid)
		var pd: Dictionary = c.defs.ref("provinces", pid)
		match String(p["owner"]):
			"player":
				var u: float = float(p["unrest"])
				u -= 4.0 + c.seat_skill("steward") * 4.0
				if float(p["loyalty"]) < 40.0:
					u += 6.0
				if String(p["warden"]) != "":
					u -= 3.0
				if c.edict_active("war_tax"):
					u += 2.0
				p["unrest"] = clampf(u, 0.0, 100.0)
				_loy(p, 1.0 if float(p["unrest"]) < 30.0 else -1.0)
				if float(p["unrest"]) >= 90.0 and c.chance(0.3):
					p["owner"] = "independent"
					p["absorbed"] = false
					p["unrest"] = 0.0
					p["loyalty"] = 25.0
					if String(p["warden"]) != "":
						var w: Dictionary = c.ch(String(p["warden"]))
						(w["land"] as Array).erase(pid)
						p["warden"] = ""
					c.notify("%s rises in revolt and casts off your rule!" % String(pd["name"]), "bad")
			"independent":
				# Slow drift toward the middle; protection and trade hold it up.
				var target: float = 45.0
				if int(p.get("protected_until", 0)) > c.day():
					target = 65.0
				if int(p.get("trade_until", 0)) > c.day():
					target += 5.0
				_loy(p, (target - float(p["loyalty"])) * 0.05)
				if c.is_loyal_to_player(pid):
					var lb: Dictionary = pd.get("loyalty_benefits", {})
					backing += float(lb.get("backing", 0))
					if float(p["loyalty"]) >= 60.0:
						var aux: Dictionary = lb.get("auxiliaries", {})
						for t: String in aux:
							if c.all_soldiers() < SimEconomy.ARMY_CAP:
								c.add_troops(t, int(aux[t]))
				if float(p["rival_loyalty"]) >= 80.0 and float(p["rival_loyalty"]) > float(p["loyalty"]) + 10.0 and not bool(c.rival()["defeated"]):
					p["owner"] = "rival"
					p["absorbed"] = true
					c.emit("province_absorbed", [pid, "rival"])
					c.emit("rival_action", ["%s bends the knee to %s." % [String(pd["name"]), String(c.rival()["name"])]])
					c.notify("%s has sworn to %s." % [String(pd["name"]), String(c.rival()["name"])], "bad")
			"rival":
				p["rival_loyalty"] = clampf(float(p["rival_loyalty"]) - 1.0, 0.0, 100.0)
		c.emit("province_changed", [pid])
	_rival_tick(c, backing)

# ------------------------------------------------------------------ rival AI
static func _rival_tick(c: SimCampaign, backing: float) -> void:
	var r: Dictionary = c.rival()
	if bool(r["defeated"]) or SimTutorial.active(c):
		return
	var held: int = 0
	for pid: String in c.province_ids():
		if String(c.prov(pid)["owner"]) == "rival":
			held += 1
	r["treasury"] = float(r["treasury"]) + 70.0 + 35.0 * float(held)
	# Recruit
	var str_now: int = c.rival_strength()
	while float(r["treasury"]) >= 60.0 and str_now < 140:
		var t: String = String(c.pick(["levy_spear", "levy_spear", "men_at_arms", "archers", "knights"]))
		var n: int = 6 if t == "levy_spear" else (2 if t == "knights" else 4)
		c.add_troops_rival(t, n)
		r["treasury"] = float(r["treasury"]) - 60.0
		str_now += n
	# Court a province
	var cands: Array[String] = []
	for pid: String in c.province_ids():
		if String(c.prov(pid)["owner"]) == "independent":
			cands.append(pid)
	if not cands.is_empty():
		var pid: String = String(c.pick(cands))
		var p: Dictionary = c.prov(pid)
		var gain: float = float(c.ri(3, 7))
		if int(p.get("protected_until", 0)) > c.day():
			gain *= 0.5
		p["rival_loyalty"] = clampf(float(p["rival_loyalty"]) + gain, 0.0, 100.0)
		_loy(p, -1.0)
		if c.chance(0.4):
			c.emit("rival_action", ["Morcant envoys feast in %s." % String(c.defs.ref("provinces", pid)["name"])])
		c.emit("province_changed", [pid])
	# Aggression
	var agg: float = float(r["aggression"])
	agg += 3.0 * float(c.player_absorbed().size())
	if float(c.all_soldiers()) < float(str_now) * 0.6:
		agg += 3.0
	agg -= backing * 0.5
	agg += 1.5
	if int(r.get("truce_until", 0)) > c.day():
		agg = minf(agg, 40.0)
	r["aggression"] = clampf(agg, 0.0, 100.0)
	if c.day() < RIVAL_GRACE_DAYS or not (c.s["pending_battle"] as Dictionary).is_empty():
		return
	if int(r.get("truce_until", 0)) > c.day() or SimArmies.rival_in_field(c):
		return
	# A paved road to your gates makes the march tempting.
	var road_pull: float = float(SimRoads.link_level(c, "rival_capital", "capital")) * 3.0
	var weak: bool = float(c.soldiers()) < float(str_now) * 0.5 or held >= 3
	if float(r["aggression"]) + road_pull >= 85.0 and weak and c.day() >= RIVAL_GRACE_DAYS * 2:
		r["aggression"] = clampf(float(r["aggression"]) - 30.0, 0.0, 100.0)
		SimArmies.rival_dispatch(c, "capital", 0.85)
		c.emit("rival_action", ["%s masses its host and marches." % String(r["name"])])
		return
	if float(r["aggression"]) >= 55.0 and str_now >= 50 and c.chance((float(r["aggression"]) - 45.0) / 100.0):
		var targets: Array[String] = []
		for pid: String in c.province_ids():
			if String(c.prov(pid)["owner"]) == "player" or c.is_loyal_to_player(pid):
				targets.append(pid)
		if targets.is_empty():
			return
		var target: String = String(c.pick(targets))
		r["aggression"] = clampf(float(r["aggression"]) - 20.0, 0.0, 100.0)
		SimArmies.rival_dispatch(c, target, 0.6)
