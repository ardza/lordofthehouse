class_name SimCodex
extends RefCounted
## The Royal Codex: houses, people, provinces and legends, filtered by intel.
## Nothing above the player's intel level is ever put in the output.

const PUBLIC_KINDS: Array[String] = ["kin", "spouse", "sworn"]
const KNOWN_KINDS: Array[String] = ["kin", "spouse", "sworn", "friend", "rival", "enemy"]

static func loyalty_band(v: float) -> String:
	if v >= 85.0:
		return "Devoted"
	if v >= 65.0:
		return "Loyal"
	if v >= 40.0:
		return "Wavering"
	if v >= 20.0:
		return "Disloyal"
	return "Treacherous"

static func ambition_band(v: float) -> String:
	if v >= 75.0:
		return "Hungry for power"
	if v >= 50.0:
		return "Ambitious"
	if v >= 25.0:
		return "Restless"
	return "Content"

static func _house_ids(c: SimCampaign) -> Array[String]:
	var out: Array[String] = ["player"]
	for h: Dictionary in c.defs.table("houses"):
		if String(h["id"]) != "player":
			out.append(String(h["id"]))
	return out

static func head_of(c: SimCampaign, hid: String) -> String:
	if hid == "player":
		return String((c.s["house"] as Dictionary)["ruler_id"])
	var want: String = String(c.defs.ref("houses", hid).get("head_id", ""))
	if want != "" and String(c.ch(want).get("status", "dead")) != "dead" and SimIntel.house_of(c, want) == hid:
		return want
	for cid: String in _members(c, hid):
		if String(c.ch(cid)["status"]) != "dead":
			return cid
	return want

static func _members(c: SimCampaign, hid: String) -> Array[String]:
	var out: Array[String] = []
	var ids: Array[String] = c.char_ids()
	ids.sort()
	for cid: String in ids:
		if SimIntel.house_of(c, cid) == hid:
			out.append(cid)
	return out

# ------------------------------------------------------------------ build
static func build(c: SimCampaign) -> Dictionary:
	update_lore(c)
	var houses: Array[Dictionary] = []
	var people: Array[Dictionary] = []
	for hid: String in _house_ids(c):
		houses.append(_house(c, hid))
		for cid: String in _members(c, hid):
			if SimIntel.person_visible(c, cid):
				people.append(_person(c, cid))
	houses.append_array(SimLand.codex_houses(c))
	var provinces: Array[Dictionary] = []
	for pid: String in c.province_ids():
		var v: Dictionary = SimRealm.view(c, pid)
		provinces.append({"id": pid, "name": v["name"], "owner": v["owner"], "loyalty": v["loyalty"],
			"rival_loyalty": v["rival_loyalty"], "specialty_text": v["specialty_text"],
			"warden_name": v["warden_name"], "lore": v["lore"]})
	var lore: Array[Dictionary] = []
	var known: Array = c.s.get("lore_known", [])
	for ld: Dictionary in c.defs.table("lore"):
		var id: String = String(ld["id"])
		if bool(ld.get("known", false)) or known.has(id):
			var lines: Array[String] = []
			for l: Variant in ld.get("lines", []):
				lines.append(String(l))
			lore.append({"id": id, "title": String(ld["title"]), "lines": lines.slice(0, 3), "known": true})
		else:
			var none: Array[String] = []
			lore.append({"id": id, "title": "An Untold Tale", "lines": none, "known": false})
	return {"houses": houses, "people": people, "provinces": provinces, "lore": lore}

static func _house(c: SimCampaign, hid: String) -> Dictionary:
	var hd: Dictionary = c.defs.ref("houses", hid)
	var lv: int = SimIntel.house_level(c, hid)
	var name: String = String(hd.get("name", hid))
	var seat: String = String(hd.get("seat", ""))
	var sigil: Dictionary = {}
	var cols: Dictionary = hd.get("colors", {})
	var lore_v: Variant = hd.get("lore", [])
	var lore: Array[String] = []
	if lore_v is Array:
		for l: Variant in lore_v:
			lore.append(String(l))
	elif String(lore_v) != "":
		lore.append(String(lore_v))
	var active: bool = false
	var claimant: bool = false
	var provinces: Array[String] = []
	var strength: String = "Unknown."
	if hid == "player":
		var h: Dictionary = c.s["house"]
		var sg: Dictionary = h["sigil"]
		name = String(h["name"])
		seat = String((SimRealm.capitals(c)["player"] as Dictionary)["name"])
		sigil = {"emblem": String(sg["emblem"]), "primary": Color(String(sg["primary"])), "secondary": Color(String(sg["secondary"]))}
		active = true
		provinces = c.player_absorbed()
		strength = "%d soldiers under arms." % c.all_soldiers()
		lore = ["Your house. Its story is still being written."]
	else:
		sigil = {"emblem": String(hd.get("sigil", "crown")), "primary": Color(String(cols.get("primary", "#666666"))),
			"secondary": Color(String(cols.get("secondary", "#dddddd")))}
		if hid == SimIntel.rival_id(c):
			var r: Dictionary = c.rival()
			active = true
			var cl: Dictionary = c.ch(String(r.get("claimant_id", "")))
			claimant = not cl.is_empty() and String(cl["status"]) != "dead"
			for pid: String in c.province_ids():
				if String(c.prov(pid)["owner"]) == "rival":
					provinces.append(pid)
			strength = _rival_strength_text(c, lv, String(hd.get("strength_text", "")))
		elif lv >= 1:
			strength = String(hd.get("strength_text", "Unknown."))
	var st: Dictionary = SimIntel.stance(c, hid)
	var rels: Array[Dictionary] = []
	if hid == "player":
		for other: String in _house_ids(c):
			if other != "player":
				var os: Dictionary = SimIntel.stance(c, other)
				rels.append({"house_id": other, "stance": String(os["stance"]), "text": String(os["text"])})
	elif lv >= 2:
		rels = SimIntel.relations(c, hid)
	else:
		for rel: Variant in hd.get("relations", []):
			rels.append({"house_id": String((rel as Dictionary)["house_id"]), "stance": "unknown", "text": "Unknown"})
	var people: Array[String] = []
	for cid: String in _members(c, hid):
		if SimIntel.person_visible(c, cid):
			people.append(cid)
	var hs: Dictionary = ((c.s.get("intel", {}) as Dictionary).get("houses", {}) as Dictionary).get(hid, {})
	return {
		"id": hid, "name": name, "seat": seat, "sigil": sigil, "lore": lore.slice(0, 3),
		"active": active, "distant": not active, "claimant": claimant,
		"head_id": head_of(c, hid), "people": people, "provinces": provinces,
		"stance_to_player": String(st["stance"]), "stance_text": String(st["text"]),
		"relations": rels, "strength_text": strength,
		"intel": lv, "intel_text": SimIntel.level_text(lv),
		"spy": bool(hs.get("spy", false)),
	}

static func _rival_strength_text(c: SimCampaign, lv: int, rumour: String) -> String:
	var n: int = c.rival_strength()
	match lv:
		0: return "Unknown."
		1: return rumour if rumour != "" else "A large host, they say."
		2: return "About %d men under arms." % int(round(float(n) / 10.0) * 10.0)
	var a: Dictionary = c.rival()["army"]
	return "%d men: %d levies, %d men-at-arms, %d archers, %d knights." % [n, int(a.get("levy_spear", 0)),
		int(a.get("men_at_arms", 0)), int(a.get("archers", 0)), int(a.get("knights", 0))]

static func _person(c: SimCampaign, cid: String) -> Dictionary:
	var ch: Dictionary = c.ch(cid)
	var hid: String = SimIntel.house_of(c, cid)
	var lv: int = SimIntel.person_level(c, cid)
	var own: bool = hid == "player"
	var status: String = String(ch["status"])
	var traits: Array[String] = []
	if lv >= 2:
		for t: Variant in ch["traits"]:
			traits.append(String(c.defs.ref("traits", String(t)).get("name", String(t))))
	elif lv == 1:
		var tr: Array = ch["traits"]
		for i: int in mini(2, tr.size()):
			traits.append("Rumoured: %s?" % String(c.defs.ref("traits", String(tr[i])).get("name", String(tr[i]))))
	var loyalty: float = -1.0
	var loyalty_text: String = "Unknown"
	var plot: Dictionary = ch.get("plot", {})
	var plot_known: bool = bool(plot.get("known", false)) and bool(plot.get("active", false))
	if lv >= 2:
		loyalty_text = "Treacherous" if (lv >= 3 and plot_known) else loyalty_band(float(ch["loyalty"]))
	if lv >= 3:
		loyalty = float(ch["loyalty"])
	var amb: String = "Unknown"
	if lv >= 2:
		amb = ambition_band(float(ch["ambition"]))
		if lv >= 3 and bool(ch["secret_known"]):
			for a: Variant in c.defs.doc_ref("characters").get("ambition_pool", []):
				if String((a as Dictionary)["id"]) == String(ch.get("ambition_id", "")):
					amb = "%s. %s" % [amb, String((a as Dictionary)["text"])]
	var head: String = head_of(c, hid)
	var liege: String = hid if (cid == head or head == "") else head
	var rels: Array[Dictionary] = []
	if lv >= 1:
		for r: Dictionary in _all_relations(c, cid):
			var kind: String = String(r["kind"])
			var secret: bool = bool(r.get("secret", false)) or kind == "lover"
			var ok: bool = false
			if lv >= 3:
				ok = true
			elif lv == 2:
				ok = not secret and KNOWN_KINDS.has(kind)
			else:
				ok = not secret and PUBLIC_KINDS.has(kind)
			var other: String = String(r["char_id"])
			if ok and SimIntel.person_visible(c, other):
				rels.append({"char_id": other, "kind": kind, "text": String(r["text"])})
	var secret_text: String = ""
	if lv >= 3 and bool(ch["secret_known"]):
		secret_text = String(c.secret_def(cid).get("text", ""))
	return {
		"id": cid, "name": String(ch["name"]), "title": String(ch["title"]), "house_id": hid,
		"role": String(ch["role"]), "status": status, "portrait": String(ch["portrait"]),
		"traits": traits, "loyalty_text": loyalty_text, "loyalty": loyalty, "liege": liege,
		"ambition_text": amb, "relations": rels, "known_secret_text": secret_text,
		"notes": _notes(c, cid, own), "intel": lv, "intel_text": SimIntel.level_text(lv),
	}

static func _all_relations(c: SimCampaign, cid: String) -> Array[Dictionary]:
	var ch: Dictionary = c.ch(cid)
	var out: Array[Dictionary] = []
	for f: Variant in ch.get("friends", []):
		out.append({"char_id": String(f), "kind": "friend", "text": "A trusted friend."})
	for r: Variant in ch.get("rivals", []):
		out.append({"char_id": String(r), "kind": "rival", "text": "An old rivalry.", "secret": String(ch["side"]) != "player"})
	for r: Variant in ch.get("relations", []):
		out.append((r as Dictionary).duplicate())
	var h: Dictionary = c.s["house"]
	if cid == String(h["ruler_id"]) and String(h.get("heir_id", "")) != "":
		out.append({"char_id": String(h["heir_id"]), "kind": "kin", "text": "Your heir."})
	elif cid == String(h.get("heir_id", "")):
		out.append({"char_id": String(h["ruler_id"]), "kind": "kin", "text": "Your parent and liege."})
	return out

static func _notes(c: SimCampaign, cid: String, own: bool) -> Array[String]:
	var ch: Dictionary = c.ch(cid)
	var out: Array[String] = []
	match String(ch["status"]):
		"dungeon": out.append("In your dungeon. Ransom: %d gold." % SimCourt.ransom_value(c, cid))
		"dead": out.append("Dead.")
		"exiled": out.append("In exile.")
	if own and String(ch["seat"]) != "":
		out.append("Sits on your council as %s." % String(SimCampaign.SEAT_NAMES.get(String(ch["seat"]), "councillor")))
	for pid: Variant in ch.get("land", []):
		out.append("Holds %s as Warden." % String(c.defs.ref("provinces", String(pid)).get("name", String(pid))))
	if String(ch.get("public_note", "")) != "":
		out.append(String(ch["public_note"]))
	return out.slice(0, 2)

# ------------------------------------------------------------------ lore
static func update_lore(c: SimCampaign) -> void:
	if not c.s.has("lore_known"):
		c.s["lore_known"] = []
	var known: Array = c.s["lore_known"]
	for ld: Dictionary in c.defs.table("lore"):
		var id: String = String(ld["id"])
		if bool(ld.get("known", false)) or known.has(id):
			continue
		var un: String = String(ld.get("unlock", ""))
		var ok: bool = false
		match un:
			"first_battle":
				var st: Dictionary = c.s["stats"]
				ok = int(st.get("battles_won", 0)) + int(st.get("battles_lost", 0)) > 0
			"morcant_intimate":
				ok = SimIntel.house_level(c, SimIntel.rival_id(c)) >= 3
			"lights_in_the_mill":
				ok = (SimDocket.st(c)["resolved"] as Array).has(un)
			_:
				var p: Dictionary = c.prov(un)
				ok = not p.is_empty() and (String(p["owner"]) == "player" or float(p["loyalty"]) >= 60.0)
		if ok:
			known.append(id)
			SimEpithets.bump(c, "eerie", 0.5)
			c.notify("A new tale enters the Royal Codex: %s." % String(ld["title"]), "omen")
