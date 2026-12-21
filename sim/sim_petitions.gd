class_name SimPetitions
extends RefCounted
## Shared effect applier for petition verdicts, rot, gambits and events.
## (The Docket & the Hall flow itself lives in SimDocket.)

## Applies an effects dict scaled by `scale`. Returns short effect strings.
static func apply_effects(c: SimCampaign, fx: Dictionary, scale: float = 1.0) -> Array[String]:
	var parts: Array[String] = []
	var rs: Dictionary = fx.get("resources", {})
	for r: String in rs:
		var v: float = float(rs[r]) * scale
		c.add_res(r, v)
		parts.append("%s%d %s" % ["+" if v >= 0.0 else "", int(round(v)), r.capitalize()])
	var fa: Dictionary = fx.get("factions", {})
	for fid: String in fa:
		var v: float = float(fa[fid]) * scale
		var nm: String = String(c.defs.ref("factions", fid).get("name", fid))
		c.faction_add(fid, v, "%s %s." % [nm, "approve" if v >= 0.0 else "disapprove"], true)
		parts.append("%s %s%d" % [nm, "+" if v >= 0.0 else "", int(round(v))])
	var chs: Dictionary = fx.get("characters", {})
	for key: String in chs:
		var cid: String = key
		if key.begins_with("seat:"):
			cid = c.seat_holder(key.trim_prefix("seat:"))
		if cid == "" or c.ch(cid).is_empty():
			continue
		var v: float = float(chs[key]) * scale
		c.change_loyalty(cid, v)
		parts.append("%s loyalty %s%d" % [String(c.ch(cid)["name"]), "+" if v >= 0.0 else "", int(round(v))])
	var pl: Dictionary = fx.get("province_loyalty", {})
	for pid: String in pl:
		var p: Dictionary = c.prov(pid)
		if not p.is_empty():
			p["loyalty"] = clampf(float(p["loyalty"]) + float(pl[pid]) * scale, 0.0, 100.0)
			c.emit("province_changed", [pid])
	var rl: Dictionary = fx.get("rival_loyalty", {})
	for pid: String in rl:
		var p: Dictionary = c.prov(pid)
		if not p.is_empty():
			p["rival_loyalty"] = clampf(float(p["rival_loyalty"]) + float(rl[pid]) * scale, 0.0, 100.0)
			c.emit("province_changed", [pid])
	if fx.has("rival_aggression"):
		var r: Dictionary = c.rival()
		var v: float = float(fx["rival_aggression"]) * scale
		r["aggression"] = clampf(float(r["aggression"]) + v, 0.0, 100.0)
		if v < -20.0:
			r["truce_until"] = c.day() + 360
		parts.append("Morcant %s" % ("calmer" if v < 0.0 else "angered"))
	if fx.has("population"):
		c.add_civilians(float(fx["population"]) * scale)
	var army: Dictionary = fx.get("army", {})
	for t: String in army:
		var n: int = int(round(float(army[t]) * scale))
		c.add_troops(t, n)
		parts.append("%s%d %s" % ["+" if n >= 0 else "", n, String(c.defs.ref("troops", t).get("name", t))])
	return parts

## Score of an effects dict for the realm as a whole (advisers and delegates).
static func realm_score(fx: Dictionary) -> float:
	var sc: float = 0.0
	var fa: Dictionary = fx.get("factions", {})
	for fid: String in fa:
		sc += float(fa[fid])
	var rs: Dictionary = fx.get("resources", {})
	var w: Dictionary = {"gold": 0.15, "food": 0.1, "lumber": 0.05, "stone": 0.05, "iron": 0.2, "order": 1.0, "fun": 0.4}
	for r: String in rs:
		sc += float(rs[r]) * float(w.get(r, 0.1))
	var chs: Dictionary = fx.get("characters", {})
	for k: String in chs:
		sc += float(chs[k]) * 0.2
	var pl: Dictionary = fx.get("province_loyalty", {})
	for k: String in pl:
		sc += float(pl[k]) * 0.3
	var rl: Dictionary = fx.get("rival_loyalty", {})
	for k: String in rl:
		sc -= float(rl[k]) * 0.3
	sc -= float(fx.get("rival_aggression", 0.0)) * 0.25
	sc += float(fx.get("population", 0.0))
	var army: Dictionary = fx.get("army", {})
	for t: String in army:
		sc += float(army[t])
	return sc
