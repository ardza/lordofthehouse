class_name SimIntel
extends RefCounted
## What the player knows about other houses and their people.
## Intel level 0..3: 0 Unknown, 1 Rumoured, 2 Known, 3 Well known (intimate).
## Sources: your own court and your prisoners (3), envoys and friendly
## houses (up to 2), planted spies (up to 3). Intel decays without sources.

const LEVEL_TEXT: Array[String] = ["Unknown", "Rumoured", "Known", "Well known"]
const STANCE_ORDER: Array[String] = ["ally", "friendly", "neutral", "wary", "hostile", "at_war"]
const SPY_COST: float = 80.0
const ENVOY_COST: float = 30.0
const ENVOY_COOLDOWN: int = 60
const ACTION_LABELS: Dictionary = {&"plant_spy": "Plant a Spy", &"recall_spy": "Recall Your Spy", &"send_envoy": "Send an Envoy"}

static func init(c: SimCampaign) -> void:
	var houses: Dictionary = {}
	var bonus: float = 1.0 if String((c.s["house"] as Dictionary).get("boon_id", "")) == "shadows_whispers" else 0.0
	for h: Dictionary in c.defs.table("houses"):
		var hid: String = String(h["id"])
		if hid == "player":
			continue
		houses[hid] = {
			"level": minf(2.0, float(h.get("base_intel", 0)) + bonus),
			"base": float(h.get("base_intel", 0)),
			"spy": false,
			"spy_since": 0,
			"attitude": float(h.get("attitude", 50)),
			"agent_captured": false,
			"envoy_until": 0,
		}
	c.s["intel"] = {"houses": houses, "people": {}, "last_wins": 0}
	if not c.s.has("lore_known"):
		c.s["lore_known"] = []

static func _hs(c: SimCampaign, hid: String) -> Dictionary:
	if not c.s.has("intel"):
		init(c)
	return ((c.s["intel"] as Dictionary)["houses"] as Dictionary).get(hid, {})

static func rival_id(c: SimCampaign) -> String:
	return String(c.rival().get("id", "morcant"))

static func house_of(c: SimCampaign, cid: String) -> String:
	var ch: Dictionary = c.ch(cid)
	match String(ch.get("side", "")):
		"player": return "player"
		"rival": return rival_id(c)
	return String(ch.get("house", ""))

static func level_text(lv: int) -> String:
	return LEVEL_TEXT[clampi(lv, 0, 3)]

static func house_level(c: SimCampaign, hid: String) -> int:
	if hid == "player":
		return 3
	return clampi(int(floor(float(_hs(c, hid).get("level", 0.0)) + 0.001)), 0, 3)

static func person_level(c: SimCampaign, cid: String) -> int:
	var ch: Dictionary = c.ch(cid)
	if ch.is_empty():
		return 0
	if String(ch["side"]) == "player" or String(ch["status"]) == "dungeon":
		return 3
	var own: float = float(((c.s.get("intel", {}) as Dictionary).get("people", {}) as Dictionary).get(cid, 0.0))
	return clampi(maxi(house_level(c, house_of(c, cid)), int(floor(own + 0.001))), 0, 3)

## Hidden people (e.g. a spymaster) are listed only once you know the house well.
static func person_visible(c: SimCampaign, cid: String) -> bool:
	var ch: Dictionary = c.ch(cid)
	if ch.is_empty():
		return false
	return bool(ch.get("public", true)) or person_level(c, cid) >= 2

static func set_person_level(c: SimCampaign, cid: String, lv: float) -> void:
	var people: Dictionary = (c.s["intel"] as Dictionary)["people"]
	people[cid] = maxf(float(people.get(cid, 0.0)), lv)

static func _raise(c: SimCampaign, hid: String, amt: float, cap: float) -> void:
	var h: Dictionary = _hs(c, hid)
	if h.is_empty():
		return
	var lv: float = float(h["level"])
	if lv < cap:
		h["level"] = minf(cap, lv + amt)

# ------------------------------------------------------------------ stance
static func _step(stance: String, steps: int) -> String:
	var i: int = STANCE_ORDER.find(stance)
	if i < 0:
		return stance
	return STANCE_ORDER[clampi(i + steps, 0, STANCE_ORDER.size() - 1)]

static func hostages_of(c: SimCampaign, hid: String) -> Array[String]:
	var out: Array[String] = []
	for cid: String in c.char_ids():
		if String(c.ch(cid)["status"]) == "dungeon" and house_of(c, cid) == hid:
			out.append(cid)
	return out

## {"stance", "text"}: how a house stands toward the player. Always visible.
static func stance(c: SimCampaign, hid: String) -> Dictionary:
	if hid == "player":
		return {"stance": "self", "text": "Your own house."}
	var hostages: Array[String] = hostages_of(c, hid)
	if hid == rival_id(c):
		var r: Dictionary = c.rival()
		if bool(r.get("defeated", false)):
			return {"stance": "wary", "text": "Broken, and bitter. They will not forget."}
		var pb: Dictionary = c.s.get("pending_battle", {})
		var last_war: int = int((c.s.get("stats", {}) as Dictionary).get("last_rival_battle_day", -9999))
		if bool(r.get("capital_threat", false)):
			return {"stance": "at_war", "text": "Their host marches on your capital."}
		if not pb.is_empty() and String(pb.get("enemy_source", "")) == "rival":
			return {"stance": "at_war", "text": "Your armies are in the field against them."}
		if c.day() - last_war <= 90:
			return {"stance": "at_war", "text": "Blood was spilled between you this season."}
		if not hostages.is_empty():
			return {"stance": "hostile", "text": "You hold %s in chains." % String(c.ch(hostages[0])["name"])}
		if int(r.get("truce_until", 0)) > c.day():
			return {"stance": "neutral", "text": "A truce holds. For now."}
		var agg: float = float(r.get("aggression", 30.0))
		if agg >= 60.0:
			return {"stance": "hostile", "text": "They claim your crown, and mean to take it."}
		if agg >= 25.0:
			return {"stance": "wary", "text": "They press their claim with envoys, not swords. Yet."}
		return {"stance": "neutral", "text": "Quiet. Licking their wounds."}
	var h: Dictionary = _hs(c, hid)
	var att: float = float(h.get("attitude", 50.0))
	var st: String = "hostile"
	if att >= 80.0:
		st = "ally"
	elif att >= 62.0:
		st = "friendly"
	elif att >= 40.0:
		st = "neutral"
	elif att >= 25.0:
		st = "wary"
	var text: String = {"ally": "Bound to you by envoys, trade and shared enemies.",
		"friendly": "Your envoys are welcome at their table.",
		"neutral": "Distant. They watch which way the wind blows.",
		"wary": "Distant, and suspicious of your ambitions.",
		"hostile": "They want nothing to do with you."}[st]
	if bool(h.get("agent_captured", false)):
		text = "They caught one of your spies, and have not forgotten."
	elif not hostages.is_empty():
		text = "You hold %s. They want them back." % String(c.ch(hostages[0])["name"])
		st = _step(st, 1)
	else:
		var ip: String = String(c.defs.ref("houses", hid).get("interest_province", ""))
		if ip != "" and String(c.prov(ip).get("owner", "")) == "rival" and att >= 40.0:
			text = "Morcant's grip on %s worries them more than you do." % String(c.defs.ref("provinces", ip).get("name", ip))
		elif ip != "" and String(c.prov(ip).get("owner", "")) == "player" and att < 50.0:
			text = "They resent your hold on %s." % String(c.defs.ref("provinces", ip).get("name", ip))
	return {"stance": st, "text": text}

## House-to-house relations from data, shifted by what has happened in the realm.
static func relations(c: SimCampaign, hid: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var rid: String = rival_id(c)
	for rel: Variant in c.defs.ref("houses", hid).get("relations", []):
		var rd: Dictionary = rel
		var other: String = String(rd["house_id"])
		var st: String = String(rd["stance"])
		var text: String = String(rd["text"])
		var pair_rival: String = other if hid == rid else (hid if other == rid else "")
		if pair_rival != "":
			if bool(c.rival().get("defeated", false)):
				st = "neutral"
				text = "Morcant is broken. Old debts go unpaid."
			else:
				var ip: String = String(c.defs.ref("houses", pair_rival).get("interest_province", ""))
				if ip != "" and String(c.prov(ip).get("owner", "")) == "rival":
					st = _step(st, 1)
					text = "Morcant took %s. It was not forgiven." % String(c.defs.ref("provinces", ip).get("name", ip))
		out.append({"house_id": other, "stance": st, "text": text})
	return out

# ------------------------------------------------------------------ actions
static func _check(c: SimCampaign, hid: String, act: StringName) -> String:
	if hid == "player" or _hs(c, hid).is_empty():
		return "Not a foreign house."
	if c.is_over():
		return "The game is over."
	var h: Dictionary = _hs(c, hid)
	match act:
		&"plant_spy":
			if bool(h["spy"]):
				return "Your spy is already in place."
			if bool(h.get("spy_pending", false)):
				return "Your agent is still on the road."
			if not SimEconomy.can_afford(c, {"gold": SPY_COST}):
				return "Not enough gold."
		&"recall_spy":
			if not bool(h["spy"]):
				return "You have no spy there."
		&"send_envoy":
			if String(stance(c, hid)["stance"]) == "at_war":
				return "No envoy is received in time of war."
			if int(h.get("envoy_until", 0)) > c.day():
				return "Wait %d days." % (int(h["envoy_until"]) - c.day())
			if not SimEconomy.can_afford(c, {"gold": ENVOY_COST}):
				return "Not enough gold."
		_:
			return "Unknown action."
	return ""

static func actions(c: SimCampaign, hid: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if hid == "player":
		return out
	var skill: float = c.seat_skill("spymaster")
	for act: StringName in [&"plant_spy", &"recall_spy", &"send_envoy"]:
		var reason: String = _check(c, hid, act)
		var cost: String = "Free"
		if act == &"plant_spy":
			cost = "%d Gold (%d%% chance)" % [int(SPY_COST), int(spy_chance(skill) * 100.0)]
		elif act == &"send_envoy":
			cost = "%d Gold" % int(ENVOY_COST)
		out.append({"action": act, "label": String(ACTION_LABELS[act]), "cost_text": cost, "enabled": reason == "", "reason": reason})
	return out

static func spy_chance(skill: float) -> float:
	return clampf(0.35 + skill * 0.55, 0.0, 0.9)

static func _house_name(c: SimCampaign, hid: String) -> String:
	if hid == rival_id(c):
		return String(c.rival()["name"])
	return String(c.defs.ref("houses", hid).get("name", hid))

static func _sour(c: SimCampaign, hid: String, amt: float) -> void:
	if hid == rival_id(c):
		var r: Dictionary = c.rival()
		r["aggression"] = clampf(float(r["aggression"]) + amt, 0.0, 100.0)
	else:
		var h: Dictionary = _hs(c, hid)
		h["attitude"] = clampf(float(h["attitude"]) - amt, 0.0, 100.0)

static func action(c: SimCampaign, hid: String, act: StringName) -> Dictionary:
	var reason: String = _check(c, hid, act)
	if reason != "":
		return {"ok": false, "message": reason}
	var h: Dictionary = _hs(c, hid)
	var hn: String = _house_name(c, hid)
	match act:
		&"plant_spy", &"send_envoy":
			SimEconomy.spend(c, {"gold": SPY_COST if act == &"plant_spy" else ENVOY_COST})
			if act == &"send_envoy":
				h["envoy_until"] = c.day() + ENVOY_COOLDOWN
			else:
				h["spy_pending"] = true
			var t: Dictionary = SimRoads.spawn(c, "courier", "player", "capital", _seat(c, hid), 1,
				{"on_arrive": "intel_action", "hid": hid, "act": String(act), "label": hn})
			var days: int = maxi(1, ceili(SimRoads.eta(c, t)))
			c.emit("resources_changed")
			var who: String = "Your agent" if act == &"plant_spy" else "Your envoy"
			return {"ok": true, "message": "%s rides for %s. About %d days on the road." % [who, hn, days],
				"eta_days": float(days), "en_route": true}
		&"recall_spy":
			h["spy"] = false
			c.emit("resources_changed")
			return {"ok": true, "message": "Your agent slips out of %s's household and comes home." % hn}
	return {"ok": false, "message": "Unknown action."}

## Where a house's court sits on the map.
static func _seat(c: SimCampaign, hid: String) -> String:
	if hid == rival_id(c):
		return "rival_capital"
	var ip: String = String(c.defs.ref("houses", hid).get("interest_province", ""))
	return ip if ip != "" else "rival_capital"

## The agent or envoy arrives.
static func deliver(c: SimCampaign, hid: String, act: StringName) -> void:
	var h: Dictionary = _hs(c, hid)
	if h.is_empty():
		return
	var hn: String = _house_name(c, hid)
	var msg: String = ""
	match act:
		&"plant_spy":
			h["spy_pending"] = false
			if c.chance(spy_chance(c.seat_skill("spymaster"))):
				h["spy"] = true
				h["spy_since"] = c.day()
				_raise(c, hid, 0.34, 3.0)
				msg = "Your agent takes service in %s's household.\nReports will follow." % hn
			else:
				_sour(c, hid, 10.0)
				if c.chance(0.4):
					h["agent_captured"] = true
					msg = "Your agent was caught. %s holds them in a dungeon\nand knows exactly who sent them." % hn
				else:
					msg = "Your agent was turned away at the gate.\n%s suspects you, and says so." % hn
				c.notify("A diplomatic incident with %s." % hn, "bad")
		&"send_envoy":
			_raise(c, hid, 0.4, 2.0)
			if hid == rival_id(c):
				_sour(c, hid, -5.0)
				msg = "Your envoy dines at Blackmere. The wine is good.\nThe company is not, but he listened well."
			else:
				_sour(c, hid, -8.0)
				msg = "Your envoy is received at %s's court with gifts and gossip." % hn
	if msg != "":
		c.notify(msg.split("\n")[0], "info")
	c.emit("resources_changed")

## Province diplomacy also gathers a little news from abroad.
static func on_province_action(c: SimCampaign, pid: String, act: StringName) -> void:
	if act == &"envoy":
		_raise(c, rival_id(c), 0.1, 2.0)
	for h: Dictionary in c.defs.table("houses"):
		if String(h.get("interest_province", "")) == pid and act in [&"trade", &"gift", &"envoy"]:
			var hs: Dictionary = _hs(c, String(h["id"]))
			hs["attitude"] = clampf(float(hs["attitude"]) + 1.5, 0.0, 100.0)
			_raise(c, String(h["id"]), 0.1, 2.0)

# ------------------------------------------------------------------ monthly
static func tick_month(c: SimCampaign) -> void:
	if not c.s.has("intel"):
		init(c)
	var intel: Dictionary = c.s["intel"]
	var wins: int = int((c.s["stats"] as Dictionary).get("battles_won", 0))
	var new_wins: int = maxi(0, wins - int(intel.get("last_wins", 0)))
	intel["last_wins"] = wins
	var skill: float = c.seat_skill("spymaster")
	var houses: Dictionary = intel["houses"]
	for hid: String in houses:
		var h: Dictionary = houses[hid]
		var hn: String = _house_name(c, hid)
		if hid != rival_id(c):
			var att: float = float(h["attitude"])
			var base: float = float(c.defs.ref("houses", hid).get("attitude", 50))
			att += (base - att) * 0.03 + 2.0 * float(new_wins)
			var ip: String = String(c.defs.ref("houses", hid).get("interest_province", ""))
			if ip != "":
				var owner: String = String(c.prov(ip).get("owner", ""))
				if owner == "rival":
					att += 0.6
				elif owner == "player":
					att += 0.5 if int(c.prov(ip).get("trade_until", 0)) > c.day() else -0.4
			if c.edict_active("merchant_charter") and hid == "sabine":
				att += 0.5
			h["attitude"] = clampf(att, 0.0, 100.0)
		if bool(h["spy"]):
			_raise(c, hid, 0.34, 3.0)
			if c.chance(0.15 + skill * 0.25):
				_spy_uncovers(c, hid)
			var caught: float = maxf(0.02, 0.05 + (0.04 if float(h["level"]) >= 3.0 else 0.0) - skill * 0.03)
			if c.chance(caught):
				h["spy"] = false
				SimEpithets.bump(c, "misfortunes")
				if String(stance(c, hid)["stance"]) in ["ally", "friendly"]:
					SimEpithets.bump(c, "betrayals")
				_sour(c, hid, 6.0)
				if c.chance(0.5):
					h["agent_captured"] = true
				c.notify("Your spy in %s has been unmasked. The reports stop." % hn, "bad")
		else:
			var target: float = float(h.get("base", 0.0))
			if String(stance(c, hid)["stance"]) in ["ally", "friendly"]:
				target = 2.0
			var lv: float = float(h["level"])
			if lv < target:
				h["level"] = minf(target, lv + 0.1)
			elif lv > target:
				h["level"] = maxf(target, lv - 0.05)
	SimCodex.update_lore(c)

static func _spy_uncovers(c: SimCampaign, hid: String) -> void:
	var cands: Array = []
	for cid: String in c.char_ids():
		var ch: Dictionary = c.ch(cid)
		if house_of(c, cid) == hid and String(ch["status"]) != "dead" and not bool(ch["secret_known"]) and not c.secret_def(cid).is_empty():
			cands.append(cid)
	if cands.is_empty():
		return
	cands.sort()
	var cid: String = String(c.pick(cands))
	c.ch(cid)["secret_known"] = true
	SimEpithets.bump(c, "secrets_uncovered")
	set_person_level(c, cid, 3.0)
	c.notify("Your spy in %s sends word about %s." % [_house_name(c, hid), String(c.ch(cid)["name"])], "omen")
	c.emit("character_changed", [cid])
