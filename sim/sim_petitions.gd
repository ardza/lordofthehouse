class_name SimPetitions
extends RefCounted
## Throne Room petitions: one every 25-40 days, resolved by the player.

static func pending_id(c: SimCampaign) -> String:
	return String((c.s["petition"] as Dictionary).get("pending", ""))

static func is_major(c: SimCampaign, pid: String) -> bool:
	return bool(c.defs.ref("petitions", pid).get("major", false))

static func _eligible(c: SimCampaign, d: Dictionary) -> bool:
	var rf: String = String(d.get("requires_free", ""))
	if rf != "":
		var ch: Dictionary = c.ch(rf)
		if ch.is_empty() or String(ch["status"]) != "free" or String(ch["side"]) != "player":
			return false
	var rs: String = String(d.get("requires_seat", ""))
	if rs != "" and c.seat_holder(rs) == "":
		return false
	return true

## Daily check. Returns true if a petition arrived.
static func daily(c: SimCampaign) -> bool:
	var st: Dictionary = c.s["petition"]
	if String(st.get("pending", "")) != "" or c.day() < int(st.get("next_day", 0)):
		return false
	var seen: Array = st.get("seen", [])
	var fresh: Array = []
	var any: Array = []
	for d: Dictionary in c.defs.table("petitions"):
		if not _eligible(c, d):
			continue
		any.append(String(d["id"]))
		if not seen.has(String(d["id"])):
			fresh.append(String(d["id"]))
	if any.is_empty():
		st["next_day"] = c.day() + 30
		return false
	if fresh.is_empty():
		seen.clear()
		fresh = any
	var pid: String = String(c.pick(fresh))
	st["pending"] = pid
	seen.append(pid)
	st["seen"] = seen
	c.emit("petition_arrived", [pid])
	c.notify("A petitioner waits in the Throne Room.", "info")
	c.hint("throne_room")
	return true

static func pending_view(c: SimCampaign) -> Dictionary:
	var pid: String = pending_id(c)
	if pid == "":
		return {}
	var d: Dictionary = c.defs.ref("petitions", pid)
	var lines: Array[String] = []
	for l: Variant in d.get("lines", []):
		lines.append(c.fmt(String(l)))
	var choices: Array[Dictionary] = []
	for ch: Variant in d.get("choices", []):
		var cd: Dictionary = ch
		choices.append({"label": c.fmt(String(cd["label"])), "hint": c.fmt(String(cd.get("hint", "")))})
	return {"id": pid, "title": c.fmt(String(d.get("title", ""))), "petitioner": c.fmt(String(d.get("petitioner", ""))),
		"portrait": String(d.get("portrait", "rogue_hooded")), "lines": lines, "choices": choices,
		"major": bool(d.get("major", false))}

static func resolve(c: SimCampaign, pid: String, choice_index: int) -> Dictionary:
	if pid == "" or pid != pending_id(c):
		return {"message": "No such petition awaits.", "effects_text": ""}
	var d: Dictionary = c.defs.ref("petitions", pid)
	var choices: Array = d.get("choices", [])
	if choice_index < 0 or choice_index >= choices.size():
		return {"message": "Choose one of the answers offered.", "effects_text": ""}
	var cd: Dictionary = choices[choice_index]
	var fx: Dictionary = cd.get("effects", {})
	var parts: Array[String] = apply_effects(c, fx)
	var lines: Array[String] = []
	for l: Variant in cd.get("result", []):
		lines.append(c.fmt(String(l)))
	var st: Dictionary = c.s["petition"]
	st["pending"] = ""
	st["next_day"] = c.day() + c.ri(25, 40)
	c.emit("petition_resolved", [pid, choice_index])
	c.emit("resources_changed")
	c.emit("factions_changed")
	return {"message": "\n".join(lines.slice(0, 3)), "effects_text": ", ".join(parts)}

## Shared effect applier (petitions, events). Returns short effect strings.
static func apply_effects(c: SimCampaign, fx: Dictionary) -> Array[String]:
	var parts: Array[String] = []
	var rs: Dictionary = fx.get("resources", {})
	for r: String in rs:
		c.add_res(r, float(rs[r]))
		parts.append("%s%d %s" % ["+" if float(rs[r]) >= 0.0 else "", int(rs[r]), r.capitalize()])
	var fa: Dictionary = fx.get("factions", {})
	for fid: String in fa:
		var nm: String = String(c.defs.ref("factions", fid).get("name", fid))
		c.faction_add(fid, float(fa[fid]), "%s %s." % [nm, "approve" if float(fa[fid]) >= 0.0 else "disapprove"], true)
		parts.append("%s %s%d" % [nm, "+" if float(fa[fid]) >= 0.0 else "", int(fa[fid])])
	var chs: Dictionary = fx.get("characters", {})
	for key: String in chs:
		var cid: String = key
		if key.begins_with("seat:"):
			cid = c.seat_holder(key.trim_prefix("seat:"))
		if cid == "" or c.ch(cid).is_empty():
			continue
		c.change_loyalty(cid, float(chs[key]))
		parts.append("%s loyalty %s%d" % [String(c.ch(cid)["name"]), "+" if float(chs[key]) >= 0.0 else "", int(chs[key])])
	var pl: Dictionary = fx.get("province_loyalty", {})
	for pid: String in pl:
		var p: Dictionary = c.prov(pid)
		if not p.is_empty():
			p["loyalty"] = clampf(float(p["loyalty"]) + float(pl[pid]), 0.0, 100.0)
			c.emit("province_changed", [pid])
	var rl: Dictionary = fx.get("rival_loyalty", {})
	for pid: String in rl:
		var p: Dictionary = c.prov(pid)
		if not p.is_empty():
			p["rival_loyalty"] = clampf(float(p["rival_loyalty"]) + float(rl[pid]), 0.0, 100.0)
			c.emit("province_changed", [pid])
	if fx.has("rival_aggression"):
		var r: Dictionary = c.rival()
		r["aggression"] = clampf(float(r["aggression"]) + float(fx["rival_aggression"]), 0.0, 100.0)
		if float(fx["rival_aggression"]) < -20.0:
			r["truce_until"] = c.day() + 360
		parts.append("Morcant %s" % ("calmer" if float(fx["rival_aggression"]) < 0.0 else "angered"))
	if fx.has("population"):
		c.add_civilians(float(fx["population"]))
	var army: Dictionary = fx.get("army", {})
	for t: String in army:
		c.add_troops(t, int(army[t]))
		parts.append("+%d %s" % [int(army[t]), String(c.defs.ref("troops", t).get("name", t))])
	return parts
