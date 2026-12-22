class_name SimSetup
extends RefCounted
## Builds a fresh campaign state. Randomises the opening crisis, province
## loyalties and hidden secrets/ambitions so every campaign opens differently.

const START_CIVILIANS: float = 50.0
const START_ARMY: Dictionary = {"levy_spear": 20, "men_at_arms": 12, "archers": 12}

static func new_campaign(c: SimCampaign, house_name: String, sigil: Dictionary, boon_id: String, seed_value: int, land_name: String = "") -> void:
	if seed_value == 0:
		seed_value = int(Time.get_unix_time_from_system() * 1000.0) ^ randi()
	c.rng = RandomNumberGenerator.new()
	c.rng.seed = seed_value
	c.events.clear()
	if c.defs.ref("boons", boon_id).is_empty():
		boon_id = "coin_charter"
	var b: Dictionary = c.defs.ref("boons", boon_id)
	house_name = house_name.strip_edges()
	if house_name == "":
		house_name = "House Varn"
	land_name = land_name.strip_edges()
	if land_name == "":
		land_name = PlaceNames.for_seed(seed_value)   # own rng: leaves c.rng untouched
	var s: Dictionary = {
		"version": SimCampaign.STATE_VERSION,
		"seed": seed_value,
		"day": 0,
		"next_uid": 1,
		"buildings": [],
		"edicts": [],
		"chars": {},
		"council": {"marshal": "", "coin": "", "spymaster": "", "steward": ""},
		"factions": {},
		"provinces": {},
		"army": {},
		"pop": {"civilians": START_CIVILIANS},
		"res": {"food": 200.0, "fun": 50.0, "lumber": 250.0, "stone": 150.0, "gold": 400.0, "iron": 30.0, "order": 60.0},
		"crisis": {},
		"field_general": "",
		"pending_battle": {},
		"battle_count": 0,
		"game_over": {"over": false, "reason": "", "text": ""},
		"flags": {"hints": [], "victory": false, "traitor_gates": ""},
		"stats": {"months": 0, "battles_won": 0, "battles_lost": 0},
		"log": [],
	}
	c.s = s
	# House
	s["house"] = {
		"name": house_name,
		"land": land_name,
		"sigil": {
			"emblem": String(sigil.get("emblem", "stag")),
			"primary": _col(sigil.get("primary", Color("#2f4f8a"))),
			"secondary": _col(sigil.get("secondary", Color("#d8c48a"))),
		},
		"boon_id": boon_id,
		"ruler_id": "ruler",
		"heir_id": "heir",
	}
	# Resources
	var sr: Dictionary = b.get("start_resources", {})
	for k: String in sr:
		(s["res"] as Dictionary)[k] = float(sr[k])
	# Army
	for t: String in START_ARMY:
		c.add_troops(t, int(START_ARMY[t]))
	var ba: Dictionary = b.get("bonus_army", {})
	for t: String in ba:
		c.add_troops(t, int(ba[t]))
	# Factions
	for fd: Dictionary in c.defs.table("factions"):
		(s["factions"] as Dictionary)[String(fd["id"])] = clampf(float(fd.get("baseline", 50)) + float(c.ri(-6, 6)), 0.0, 100.0)
	var bf: Dictionary = b.get("factions", {})
	for fid: String in bf:
		c.faction_add(fid, float(bf[fid]))
	_make_characters(c, house_name, b)
	_make_provinces(c, b)
	_make_rival(c)
	SimIntel.init(c)
	SimLayout.compute(c)
	SimLand.st(c)
	SimRoads.init(c)
	SimArmies.st(c)
	# Keep at the origin.
	(s["buildings"] as Array).append({"uid": 1, "def_id": "keep", "pos": [0.0, 0.0, 0.0], "rot_y": 0.0})
	s["next_uid"] = 2
	(SimDocket.st(c))["next_day"] = c.ri(8, 14)
	SimEpithets.ledger(c)
	_start_crisis(c)
	c.emit("campaign_started")
	c.emit("resources_changed")
	c.emit("council_changed")
	c.emit("factions_changed")
	c.hint("first_realm")

static func _col(v: Variant) -> String:
	if v is Color:
		return (v as Color).to_html(false)
	return Color(String(v)).to_html(false)

static func _make_characters(c: SimCampaign, house_name: String, b: Dictionary) -> void:
	var chars: Dictionary = c.s["chars"]
	var names: Dictionary = c.defs.doc_ref("names")
	var surname: String = house_name.trim_prefix("House ").strip_edges()
	# Ruler and heir
	var ruler_female: bool = c.chance(0.35)
	var ruler_first: String = String(c.pick(names.get("first_names_female" if ruler_female else "first_names_male", ["Edmund"])))
	var ruler_title: String = String((names.get("ruler_titles", {}) as Dictionary).get("female" if ruler_female else "male", "Lord"))
	chars["ruler"] = _char_state({
		"id": "ruler", "name": "%s %s %s" % [ruler_title, ruler_first, surname], "title": "Head of %s" % house_name,
		"role": "ruler", "side": "player", "traits": ["proud"] if c.chance(0.3) else ["shrewd"],
		"loyalty": 100, "ambition": 0, "skill": 0.6, "doctrine": "ridge_holder",
		"portrait": "knight", "bio": "You. Mostly sensible, occasionally beloved."})
	var heir_female: bool = c.chance(0.5)
	var heir_first: String = String(c.pick(names.get("first_names_female" if heir_female else "first_names_male", ["Hugh"])))
	var heir_title: String = String((names.get("heir_titles", {}) as Dictionary).get("female" if heir_female else "male", "Young Lord"))
	chars["heir"] = _char_state({
		"id": "heir", "name": "%s %s %s" % [heir_title, heir_first, surname], "title": "Heir of %s" % house_name,
		"role": "heir", "side": "player", "traits": ["young"], "loyalty": 85, "ambition": 30, "skill": 0.3,
		"portrait": "rogue", "bio": "Your heir. Bright, bored, and listening at doors."})
	# Data characters
	var bonus_id: String = String(b.get("bonus_character", ""))
	for d: Dictionary in c.defs.table("characters"):
		if bool(d.get("boon_only", false)) and String(d["id"]) != bonus_id:
			continue
		var st: Dictionary = _char_state(d)
		if String(st["side"]) == "player":
			st["loyalty"] = clampf(float(st["loyalty"]) + float(c.ri(-8, 8)), 5.0, 95.0)
			st["ambition"] = clampf(float(st["ambition"]) + float(c.ri(-8, 8)), 0.0, 100.0)
		chars[String(st["id"])] = st
		if String(d.get("seat", "")) != "":
			(c.s["council"] as Dictionary)[String(d["seat"])] = String(d["id"])
	# Boon character takes his seat; the displaced holder sulks at court.
	if bonus_id != "" and chars.has(bonus_id):
		var seat: String = String(b.get("bonus_seat", ""))
		if seat != "":
			var prev: String = c.seat_holder(seat)
			if prev != "":
				(chars[prev] as Dictionary)["seat"] = ""
				c.change_loyalty(prev, -10)
			(c.s["council"] as Dictionary)[seat] = bonus_id
			(chars[bonus_id] as Dictionary)["seat"] = seat
	# Secrets and ambitions from pools.
	var doc: Dictionary = c.defs.doc_ref("characters")
	var secrets: Array = c.shuffled(doc.get("secret_pool", []))
	var ambitions: Array = doc.get("ambition_pool", [])
	var candidates: Array = []
	for id: String in chars:
		var ch: Dictionary = chars[id]
		if String(ch["side"]) == "player" and String(ch["role"]) in ["councillor", "general", "noble"]:
			candidates.append(id)
	candidates.sort()
	candidates = c.shuffled(candidates)
	# One traitor is guaranteed: the least loyal / most ambitious gets a treason secret.
	var traitor: String = ""
	var worst: float = -999.0
	for id: Variant in candidates:
		var ch: Dictionary = chars[String(id)]
		var score: float = float(ch["ambition"]) - float(ch["loyalty"]) + c.rf() * 30.0
		if score > worst:
			worst = score
			traitor = String(id)
	var treason: Array = []
	var other: Array = []
	for sd: Variant in secrets:
		if String((sd as Dictionary)["kind"]) == "treason":
			treason.append(sd)
		else:
			other.append(sd)
	for id: Variant in candidates:
		var ch: Dictionary = chars[String(id)]
		ch["ambition_id"] = String((c.pick(ambitions) as Dictionary).get("id", "wants_gold")) if not ambitions.is_empty() else ""
		if String(id) == traitor and not treason.is_empty():
			_give_secret(c, ch, treason.pop_back())
		elif c.chance(0.6) and not other.is_empty():
			_give_secret(c, ch, other.pop_back())
	var known: int = int(b.get("start_secrets_known", 0))
	for id: Variant in candidates:
		if known <= 0:
			break
		var ch: Dictionary = chars[String(id)]
		if String(ch["secret_id"]) != "" and String(id) != traitor:
			ch["secret_known"] = true
			known -= 1

static func _give_secret(c: SimCampaign, ch: Dictionary, sd: Dictionary) -> void:
	ch["secret_id"] = String(sd["id"])
	if bool(sd.get("plot", false)):
		var kind: String = "defect"
		match String(sd["id"]):
			"poison_cup": kind = "assassinate"
			"gate_key": kind = "gates"
		ch["plot"] = {"active": true, "progress": float(c.ri(0, 25)), "kind": kind, "known": false}

static func _char_state(d: Dictionary) -> Dictionary:
	return {
		"id": String(d["id"]),
		"name": String(d.get("name", "")),
		"title": String(d.get("title", "")),
		"role": String(d.get("role", "noble")),
		"side": String(d.get("side", "player")),
		"traits": (d.get("traits", []) as Array).duplicate(),
		"loyalty": float(d.get("loyalty", 50)),
		"ambition": float(d.get("ambition", 30)),
		"skill": float(d.get("skill", 0.5)),
		"doctrine": String(d.get("doctrine", "")),
		"portrait": String(d.get("portrait", "knight")),
		"bio": String(d.get("bio", "")),
		"status": "free",
		"seat": String(d.get("seat", "")),
		"friends": (d.get("friends", []) as Array).duplicate(),
		"rivals": (d.get("rivals", []) as Array).duplicate(),
		"land": [],
		"titles": [],
		"secret_id": "",
		"secret_known": false,
		"ambition_id": "",
		"plot": {"active": false, "progress": 0.0, "kind": "", "known": false},
		"imprisoned_unjustly": false,
		"house": String(d.get("house", "")),
		"relations": (d.get("relations", []) as Array).duplicate(true),
		"public": bool(d.get("public", true)),
		"public_note": String(d.get("public_note", "")),
		"own_secret": (d.get("secret", {}) as Dictionary).duplicate(),
		"epithet": String(d.get("epithet", "")),
	}

static func _make_provinces(c: SimCampaign, b: Dictionary) -> void:
	var bonus: float = float(b.get("province_loyalty_bonus", 0))
	for pd: Dictionary in c.defs.table("provinces"):
		var id: String = String(pd["id"])
		(c.s["provinces"] as Dictionary)[id] = {
			"owner": "independent",
			"absorbed": false,
			"loyalty": clampf(float(pd.get("start_loyalty", 40)) + float(c.ri(-12, 12)) + bonus, 5.0, 70.0),
			"rival_loyalty": clampf(float(pd.get("start_rival_loyalty", 40)) + float(c.ri(-12, 12)), 5.0, 70.0),
			"garrison": int(pd.get("garrison", 40)),
			"unrest": 0.0,
			"warden": "",
			"protected_until": 0,
			"trade_until": 0,
			"cooldowns": {},
			"bandits": false,
			"conquered": false,
		}

static func _make_rival(c: SimCampaign) -> void:
	var hd: Dictionary = {}
	for h: Dictionary in c.defs.table("houses"):
		if bool(h.get("rival", false)) and bool(h.get("active", false)):
			hd = h
			break
	var cols: Dictionary = hd.get("colors", {})
	c.s["rival"] = {
		"id": String(hd.get("id", "rival")),
		"name": String(hd.get("name", "House Morcant")),
		"seat": String(hd.get("seat", "Blackmere")),
		"sigil": String(hd.get("sigil", "raven")),
		"colors": {"primary": String(cols.get("primary", "#7a1f24")), "secondary": String(cols.get("secondary", "#1c1a1a"))},
		"claimant_id": String(hd.get("claimant_id", "")),
		"general_id": String(hd.get("general_id", "")),
		"army": (hd.get("start_army", {"levy_spear": 30, "men_at_arms": 18, "archers": 12}) as Dictionary).duplicate(),
		"treasury": float(hd.get("start_treasury", 400)),
		"aggression": clampf(float(hd.get("start_aggression", 30)) + float(c.ri(-5, 10)), 0.0, 100.0),
		"capital_threat": false,
		"defeated": false,
		"truce_until": 0,
	}
	var a: Dictionary = (c.s["rival"] as Dictionary)["army"]
	for t: String in a:
		a[t] = int(a[t])

static func _start_crisis(c: SimCampaign) -> void:
	var ids: Array[String] = c.defs.ids("crises")
	if ids.is_empty():
		return
	var id: String = String(c.pick(ids))
	var cd: Dictionary = c.defs.ref("crises", id)
	c.s["crisis"] = {"id": id, "active": true, "ends_day": int(cd.get("duration_days", 90)), "claimant": ""}
	var sm: Dictionary = cd.get("start_mult", {})
	for r: String in sm:
		c.set_res(r, c.res(r) * float(sm[r]))
	var fa: Dictionary = cd.get("factions", {})
	for fid: String in fa:
		c.faction_add(fid, float(fa[fid]))
	c.add_res("order", float(cd.get("order", 0)))
	if cd.has("province"):
		var p: Dictionary = c.prov(String(cd["province"]))
		p["loyalty"] = clampf(float(p["loyalty"]) + float(cd.get("province_loyalty", 0)), 0.0, 100.0)
		if id == "bandit_lord":
			p["bandits"] = true
	if bool(cd.get("claimant_noble", false)):
		var best: String = ""
		var best_amb: float = -1.0
		for cid: String in c.char_ids():
			var ch: Dictionary = c.ch(cid)
			if String(ch["role"]) == "noble" and String(ch["side"]) == "player" and float(ch["ambition"]) > best_amb:
				best_amb = float(ch["ambition"])
				best = cid
		if best != "":
			var ch: Dictionary = c.ch(best)
			ch["ambition"] = 95.0
			ch["ambition_id"] = "wants_crown"
			ch["plot"] = {"active": true, "progress": 20.0, "kind": "usurp", "known": false}
			(c.s["crisis"] as Dictionary)["claimant"] = best
	for line: Variant in cd.get("lines", []):
		c.notify(String(line), "bad")
