class_name SimLand
extends RefCounted
## Parcels, fiefs, vassal lords and their castles.
## The realm is made of named parcels (data/parcels.json). Crown land (the
## capital's parcels plus absorbed provinces) can be carved into FIEFS:
## contiguous parcels granted to a lord under a contract (tax and levy shares).
## Lords build a seat over months (staked -> palisade -> keep -> castle) and
## name it; the King approves or renames on the docket. Greedy contracts,
## revocations and ambition breed feuds and rebellion.

const STAGES: Array[String] = ["none", "staked", "palisade", "keep", "castle"]
const STAGE_NAMES: Dictionary = {"none": "Open land", "staked": "Staked ground", "palisade": "Palisade",
	"keep": "Stone keep", "castle": "Castle"}
## Progress points needed to reach each stage.
const STAGE_AT: Dictionary = {"staked": 0.0, "palisade": 3.0, "keep": 8.0, "castle": 16.0}
const GARRISON: Dictionary = {"none": 0, "staked": 0, "palisade": 10, "keep": 25, "castle": 45}
const VALUE: Dictionary = {"gold": 1.0, "food": 0.3, "lumber": 0.5, "stone": 0.8, "iron": 1.0}
## Demesne parcels in absorbed provinces yield half (the rest is already in province income).
const PROVINCE_DEMESNE: float = 0.5
const POOL_DAYS: int = 180

const NAME_PARTS: Dictionary = {
	"grim": ["Grim", "Black", "Gallow", "Raven", "Thorn", "Wolf", "Ash"],
	"pious": ["Saint", "Bell", "Abbot", "Chapel", "Candle", "Lamb"],
	"greedy": ["Gold", "Coin", "Silver", "Penny", "Tithe"],
	"proud": ["Crown", "High", "Eagle", "Lion", "King", "Sovereign"],
	"honest": ["Hart", "True", "Oak", "Shield", "Ward", "Steady"],
	"plain": ["Stone", "Mill", "Brook", "Elder", "Hazel", "Fern", "Moss", "Red", "Grey", "Hollow"],
}
const NAME_SUFFIX: Array[String] = ["watch", "hold", "combe", "keep", "guard", "tower", "mote", "garth", "fast", "crest"]
const COMMONER_FIRST: Array[String] = ["Wat", "Hob", "Jack", "Piers", "Will", "Tom", "Agnes", "Joan", "Hal", "Rafe", "Margery", "Dickon"]
const COMMONER_LAST: Array[String] = ["Miller", "Cooper", "Fletcher", "Smith", "Thatcher", "Brewer", "Carter", "Tanner", "Mason", "Webb"]
const COMMONER_ORIGINS: Array[Array] = [
	["soldier", "A sergeant who held the line when knights ran.", ["veteran", "loyal"], "barbarian"],
	["merchant", "A wool merchant richer than half your nobles.", ["shrewd", "greedy"], "rogue"],
	["yeoman", "A yeoman farmer the villages would follow anywhere.", ["popular", "honest"], "rogue_hooded"],
	["soldier", "An archer who once shot a Morcant banner off its pole.", ["young", "proud"], "rogue"],
]

# ------------------------------------------------------------------ state
static func st(c: SimCampaign) -> Dictionary:
	if not c.s.has("land"):
		c.s["land"] = {"fiefs": {}, "parcel_fief": {}, "next_fief": 1, "pool": [], "pool_day": -9999, "next_lord": 1}
	return c.s["land"]

static func pdef(c: SimCampaign, parcel_id: String) -> Dictionary:
	return c.defs.ref("parcels", parcel_id)

static func parcel_ids(c: SimCampaign) -> Array[String]:
	return c.defs.ids("parcels")

## "player" | "rival" | "independent"
static func parcel_owner(c: SimCampaign, parcel_id: String) -> String:
	var prov: String = String(pdef(c, parcel_id).get("province_id", ""))
	if prov == "capital":
		return "player"
	if prov == "rival_capital":
		return "rival"
	return String(c.prov(prov).get("owner", "independent"))

## Crown land: your capital's parcels and absorbed provinces.
static func is_crown(c: SimCampaign, parcel_id: String) -> bool:
	var prov: String = String(pdef(c, parcel_id).get("province_id", ""))
	if prov == "capital":
		return true
	if prov == "rival_capital" or prov == "":
		return false
	var p: Dictionary = c.prov(prov)
	return String(p.get("owner", "")) == "player" and bool(p.get("absorbed", false))

static func fief_of(c: SimCampaign, parcel_id: String) -> String:
	return String((st(c)["parcel_fief"] as Dictionary).get(parcel_id, ""))

static func fief(c: SimCampaign, fid: String) -> Dictionary:
	return (st(c)["fiefs"] as Dictionary).get(fid, {})

static func fief_ids(c: SimCampaign) -> Array[String]:
	var out: Array[String] = []
	for k: Variant in (st(c)["fiefs"] as Dictionary).keys():
		out.append(String(k))
	out.sort()
	return out

static func fief_of_lord(c: SimCampaign, cid: String) -> String:
	for fid: String in fief_ids(c):
		if String(fief(c, fid).get("lord_id", "")) == cid:
			return fid
	return ""

static func seat_parcel(c: SimCampaign, prov: String) -> String:
	for pid: String in parcel_ids(c):
		var d: Dictionary = pdef(c, pid)
		if String(d.get("province_id", "")) == prov and bool(d.get("seat", false)):
			return pid
	return ""

static func pos(c: SimCampaign, parcel_id: String) -> Vector2:
	var mp: Array = pdef(c, parcel_id).get("map_pos", [50, 50])
	return SimLayout.parcel_pos(c, parcel_id, Vector2(float(mp[0]), float(mp[1])))

static func _value(y: Dictionary) -> float:
	var v: float = 0.0
	for k: String in y:
		v += float(y[k]) * float(VALUE.get(k, 0.0))
	return v

static func parcel_yield(c: SimCampaign, parcel_id: String) -> Dictionary:
	var out: Dictionary = {}
	var y: Dictionary = pdef(c, parcel_id).get("yields", {})
	var fid: String = fief_of(c, parcel_id)
	var unrest: float = float(fief(c, fid).get("unrest", 0.0)) if fid != "" else 0.0
	var f: float = 1.0 - clampf(unrest / 200.0, 0.0, 0.5)
	for k: String in y:
		out[k] = float(y[k]) * f
	return out

# ------------------------------------------------------------------ views
static func parcel_view(c: SimCampaign, parcel_id: String) -> Dictionary:
	var d: Dictionary = pdef(c, parcel_id)
	var fid: String = fief_of(c, parcel_id)
	var f: Dictionary = fief(c, fid)
	var nb: Array[String] = []
	for n: Variant in d.get("neighbors", []):
		nb.append(String(n))
	return {"id": parcel_id, "name": String(d.get("name", parcel_id)), "province_id": String(d.get("province_id", "")),
		"map_pos": pos(c, parcel_id), "neighbors": nb, "terrain": String(d.get("terrain", "")),
		"yields": (d.get("yields", {}) as Dictionary).duplicate(), "population": int(d.get("population", 0)),
		"seat": bool(d.get("seat", false)), "owner": parcel_owner(c, parcel_id), "crown": is_crown(c, parcel_id),
		"fief_id": fid, "fief_name": String(f.get("name", "")), "lord_id": String(f.get("lord_id", ""))}

static func parcels_view(c: SimCampaign, prov: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for pid: String in parcel_ids(c):
		if prov == "" or String(pdef(c, pid).get("province_id", "")) == prov:
			out.append(parcel_view(c, pid))
	return out

static func totals(c: SimCampaign, f: Dictionary) -> Dictionary:
	var y: Dictionary = {}
	var popn: int = 0
	for p: Variant in f.get("parcels", []):
		var py: Dictionary = parcel_yield(c, String(p))
		for k: String in py:
			y[k] = float(y.get(k, 0.0)) + float(py[k])
		popn += int(pdef(c, String(p)).get("population", 0))
	return {"yields": y, "population": popn}

## Gold-equivalent the crown takes from the fief each month.
static func fief_tax(c: SimCampaign, f: Dictionary) -> float:
	if String(f.get("lord_id", "")) == "" or bool(f.get("rebel", false)):
		return 0.0
	var y: Dictionary = totals(c, f)["yields"]
	var share: float = float((f["contract"] as Dictionary).get("tax_share", 0.25))
	return _value(y) * share

## Men a month the lord owes the crown.
static func fief_levy(c: SimCampaign, f: Dictionary) -> float:
	if String(f.get("lord_id", "")) == "" or bool(f.get("rebel", false)):
		return 0.0
	var y: Dictionary = totals(c, f)["yields"]
	return float(y.get("manpower", 0.0)) * float((f["contract"] as Dictionary).get("levy_share", 0.25)) * 2.0

static func stage_index(stage: String) -> int:
	return maxi(0, STAGES.find(stage))

static func castle_view(c: SimCampaign, fid: String) -> Dictionary:
	var f: Dictionary = fief(c, fid)
	if f.is_empty():
		return {}
	var cs: Dictionary = f["castle"]
	var stage: String = String(cs["stage"])
	var i: int = stage_index(stage)
	var nxt: String = STAGES[i + 1] if i + 1 < STAGES.size() else ""
	var prog: float = 1.0
	if nxt != "":
		var lo: float = float(STAGE_AT.get(stage, 0.0))
		prog = clampf((float(cs["progress"]) - lo) / maxf(0.1, float(STAGE_AT[nxt]) - lo), 0.0, 1.0)
	var pid: String = String(cs.get("parcel", ""))
	return {"fief_id": fid, "stage": stage, "stage_name": String(STAGE_NAMES[stage]), "next_stage": nxt,
		"progress": snappedf(prog, 0.01), "name": String(cs.get("name", "")), "name_status": String(cs.get("name_status", "none")),
		"proposed": String(cs.get("proposed", "")), "parcel_id": pid, "map_pos": pos(c, pid) if pid != "" else Vector2.ZERO,
		"garrison": int(GARRISON.get(stage, 0)), "defense": snappedf(0.25 * float(maxi(0, i - 1)), 0.01)}

static func fief_view(c: SimCampaign, fid: String) -> Dictionary:
	var f: Dictionary = fief(c, fid)
	if f.is_empty():
		return {}
	var t: Dictionary = totals(c, f)
	var lord: Dictionary = c.ch(String(f.get("lord_id", "")))
	var centre: Vector2 = Vector2.ZERO
	var ps: Array[String] = []
	for p: Variant in f["parcels"]:
		ps.append(String(p))
		centre += pos(c, String(p))
	if not ps.is_empty():
		centre /= float(ps.size())
	var h: Dictionary = f.get("house", {})
	return {"id": fid, "name": String(f["name"]), "parcels": ps, "lord_id": String(f.get("lord_id", "")),
		"lord_name": String(lord.get("name", "")), "castle": castle_view(c, fid),
		"contract": (f["contract"] as Dictionary).duplicate(), "loyalty": float(lord.get("loyalty", 0.0)),
		"ambition": float(lord.get("ambition", 0.0)), "unrest": snappedf(float(f.get("unrest", 0.0)), 0.1),
		"levy": snappedf(fief_levy(c, f), 0.01), "tax": snappedf(fief_tax(c, f), 0.01),
		"yields": t["yields"], "population": t["population"], "map_pos": centre, "rebel": bool(f.get("rebel", false)),
		"house": {"name": String(h.get("name", "")), "emblem": String(h.get("emblem", "")),
			"primary": Color(String(h.get("primary", "#666666"))), "secondary": Color(String(h.get("secondary", "#dddddd")))},
		"granted_day": int(f.get("granted_day", 0))}

static func fiefs_view(c: SimCampaign) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for fid: String in fief_ids(c):
		out.append(fief_view(c, fid))
	return out

# ------------------------------------------------------------------ carving
## "" if ok, else the reason. `own` = the fief being edited (its parcels are allowed).
static func check_parcels(c: SimCampaign, parcels: Array, own: String) -> String:
	if parcels.is_empty():
		return "Choose at least one parcel of land."
	var seen: Dictionary = {}
	for p: Variant in parcels:
		var pid: String = String(p)
		if pdef(c, pid).is_empty():
			return "There is no such land."
		if seen.has(pid):
			return "The same land was chosen twice."
		seen[pid] = true
		if not is_crown(c, pid):
			return "%s is not crown land." % String(pdef(c, pid)["name"])
		if bool(pdef(c, pid).get("seat", false)) and String(pdef(c, pid).get("province_id", "")) == "capital":
			return "The King's own seat cannot be given away."
		var fid: String = fief_of(c, pid)
		if fid != "" and fid != own:
			return "%s already belongs to %s." % [String(pdef(c, pid)["name"]), String(fief(c, fid)["name"])]
	if not contiguous(c, parcels):
		return "A fief must be one piece of land, every parcel touching another."
	return ""

static func contiguous(c: SimCampaign, parcels: Array) -> bool:
	if parcels.is_empty():
		return false
	var want: Dictionary = {}
	for p: Variant in parcels:
		want[String(p)] = true
	var start: String = String(parcels[0])
	var seen: Dictionary = {start: true}
	var stack: Array[String] = [start]
	while not stack.is_empty():
		var cur: String = stack.pop_back()
		for n: Variant in pdef(c, cur).get("neighbors", []):
			var nid: String = String(n)
			if want.has(nid) and not seen.has(nid):
				seen[nid] = true
				stack.append(nid)
	return seen.size() == want.size()

static func _set_parcels(c: SimCampaign, fid: String, parcels: Array) -> void:
	var pf: Dictionary = st(c)["parcel_fief"]
	for k: Variant in pf.keys():
		if String(pf[k]) == fid:
			pf.erase(k)
	var arr: Array = []
	for p: Variant in parcels:
		pf[String(p)] = fid
		arr.append(String(p))
	arr.sort()
	var f: Dictionary = fief(c, fid)
	if not f.is_empty():
		f["parcels"] = arr

static func _biggest(c: SimCampaign, parcels: Array) -> String:
	var best: String = String(parcels[0])
	for p: Variant in parcels:
		if int(pdef(c, String(p)).get("population", 0)) > int(pdef(c, best).get("population", 0)):
			best = String(p)
	return best

static func create(c: SimCampaign, parcels: Array) -> Dictionary:
	var why: String = check_parcels(c, parcels, "")
	if why != "":
		return {"ok": false, "message": why, "fief_id": ""}
	var land: Dictionary = st(c)
	var n: int = int(land["next_fief"])
	land["next_fief"] = n + 1
	var fid: String = "f%d" % n
	var main: String = _biggest(c, parcels)
	(land["fiefs"] as Dictionary)[fid] = {"id": fid, "name": String(pdef(c, main)["name"]), "parcels": [], "lord_id": "",
		"contract": {"tax_share": 0.25, "levy_share": 0.25, "title": ""},
		"castle": {"stage": "none", "progress": 0.0, "name": "", "name_status": "none", "proposed": "", "parcel": main},
		"unrest": 0.0, "rebel": false, "house": {}, "wealth": 0.0, "granted_day": 0, "levy_acc": 0.0}
	_set_parcels(c, fid, parcels)
	c.emit("fiefs_changed", [fid])
	return {"ok": true, "message": "New borders are drawn around %s." % String(pdef(c, main)["name"]), "fief_id": fid}

static func edit(c: SimCampaign, fid: String, parcels: Array) -> Dictionary:
	var f: Dictionary = fief(c, fid)
	if f.is_empty():
		return {"ok": false, "message": "No such fief."}
	if bool(f.get("rebel", false)):
		return {"ok": false, "message": "The fief is in revolt. Its borders are drawn in blood now."}
	var why: String = check_parcels(c, parcels, fid)
	if why != "":
		return {"ok": false, "message": why}
	var before: int = (f["parcels"] as Array).size()
	var castle_parcel: String = String((f["castle"] as Dictionary).get("parcel", ""))
	if stage_index(String((f["castle"] as Dictionary)["stage"])) > 1 and not parcels.has(castle_parcel):
		return {"ok": false, "message": "The lord's castle stands on %s. That land stays his." % String(pdef(c, castle_parcel)["name"])}
	_set_parcels(c, fid, parcels)
	if not parcels.has(castle_parcel):
		(f["castle"] as Dictionary)["parcel"] = _biggest(c, parcels)
	var lord: String = String(f.get("lord_id", ""))
	var msg: String = "The boundary stones of %s are moved." % String(f["name"])
	if lord != "":
		var diff: int = parcels.size() - before
		if diff < 0:
			c.change_loyalty(lord, 6.0 * float(diff))
			msg += "\n%s counts every furlong you took." % String(c.ch(lord)["name"])
		elif diff > 0:
			c.change_loyalty(lord, 3.0 * float(diff))
			c.change_ambition(lord, 2.0 * float(diff))
			SimEpithets.bump(c, "land_grants")
		c.emit("character_changed", [lord])
	c.emit("fiefs_changed", [fid])
	return {"ok": true, "message": msg}

static func dissolve(c: SimCampaign, fid: String) -> Dictionary:
	var f: Dictionary = fief(c, fid)
	if f.is_empty():
		return {"ok": false, "message": "No such fief."}
	if String(f.get("lord_id", "")) != "":
		return {"ok": false, "message": "%s holds it. Revoke the grant first." % String(c.ch(String(f["lord_id"])).get("name", "A lord"))}
	_set_parcels(c, fid, [])
	(st(c)["fiefs"] as Dictionary).erase(fid)
	c.emit("fiefs_changed", [fid])
	return {"ok": true, "message": "The borders are rubbed out. It is all crown land again."}

# ------------------------------------------------------------------ lords
## Commoners the King could raise to lordship; refreshed twice a year.
static func commoner_pool(c: SimCampaign) -> Array:
	var land: Dictionary = st(c)
	if c.day() - int(land.get("pool_day", -9999)) >= POOL_DAYS or (land["pool"] as Array).is_empty():
		var pool: Array = []
		var base: int = int(land["next_lord"])
		for i: int in 3:
			var o: Array = c.pick(COMMONER_ORIGINS)
			pool.append({"id": "commoner:%d" % (base * 10 + i), "name": "%s %s" % [String(c.pick(COMMONER_FIRST)), String(c.pick(COMMONER_LAST))],
				"origin": String(o[0]), "bio": String(o[1]), "traits": (o[2] as Array).duplicate(), "portrait": String(o[3]),
				"skill": snappedf(c.rng.randf_range(0.35, 0.7), 0.01)})
		land["pool"] = pool
		land["pool_day"] = c.day()
	return land["pool"]

static func candidates(c: SimCampaign, _fid: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var rid: String = String((c.s["house"] as Dictionary)["ruler_id"])
	var ids: Array[String] = c.char_ids()
	ids.sort()
	for cid: String in ids:
		var ch: Dictionary = c.ch(cid)
		if cid == rid or String(ch["side"]) != "player" or String(ch["status"]) != "free":
			continue
		var kind: String = "noble"
		if String(ch.get("seat", "")) != "":
			kind = "council"
		elif String(ch["role"]) == "general":
			kind = "general"
		elif String(ch["role"]) == "heir":
			kind = "heir"
		var held: String = fief_of_lord(c, cid)
		var hint: String = "Loyal, and likely to stay so." if float(ch["loyalty"]) >= 65.0 else (
			"Hungry for land. Feed him and watch him." if float(ch["ambition"]) >= 60.0 else "A steady pair of hands.")
		if held != "":
			hint = "Already Lord of %s. Two fiefs make a little kingdom." % String(fief(c, held)["name"])
		out.append({"char_id": cid, "name": String(ch["name"]), "kind": kind, "role": String(ch["role"]),
			"loyalty": float(ch["loyalty"]), "ambition": float(ch["ambition"]), "hint": hint, "portrait": String(ch.get("portrait", "knight"))})
	for p: Variant in commoner_pool(c):
		var pd: Dictionary = p
		out.append({"char_id": String(pd["id"]), "name": String(pd["name"]), "kind": "commoner", "role": String(pd["origin"]),
			"loyalty": 75.0, "ambition": 30.0, "hint": String(pd["bio"]) + " The nobles will hate it.", "portrait": String(pd["portrait"])})
	return out

static func _raise_commoner(c: SimCampaign, pool_id: String, fief_name: String) -> String:
	var land: Dictionary = st(c)
	var pool: Array = commoner_pool(c)
	for i: int in pool.size():
		var pd: Dictionary = pool[i]
		if String(pd["id"]) != pool_id:
			continue
		var n: int = int(land["next_lord"])
		land["next_lord"] = n + 1
		var cid: String = "lord_%d" % n
		var first: String = String(pd["name"]).split(" ")[0]
		var female: bool = first in ["Agnes", "Joan", "Margery"]
		var ch: Dictionary = SimSetup._char_state({"id": cid, "name": "%s %s of %s" % ["Dame" if female else "Ser", first, fief_name],
			"role": "noble", "side": "player", "traits": pd["traits"], "loyalty": 75, "ambition": 30, "skill": float(pd["skill"]),
			"portrait": String(pd["portrait"]), "bio": String(pd["bio"])})
		ch["raised"] = true
		(c.s["chars"] as Dictionary)[cid] = ch
		pool.remove_at(i)
		return cid
	return ""

static func _surname(nm: String) -> String:
	var parts: PackedStringArray = nm.split(" ", false)
	if parts.size() >= 3 and parts[parts.size() - 2] == "of":
		return parts[parts.size() - 1]
	return parts[parts.size() - 1] if not parts.is_empty() else "Nobody"

static func _make_house(c: SimCampaign, cid: String) -> Dictionary:
	var sig: Dictionary = (c.s["house"] as Dictionary)["sigil"]
	var emblems: Array[String] = c.defs.ids("sigils")
	var em: String = emblems[absi(hash(cid)) % emblems.size()] if not emblems.is_empty() else "tower"
	if em == String(sig["emblem"]) and emblems.size() > 1:
		em = emblems[(emblems.find(em) + 1) % emblems.size()]
	# Cadet colours: the liege's colours reversed.
	return {"name": "House %s" % _surname(String(c.ch(cid)["name"])), "emblem": em,
		"primary": String(sig["secondary"]), "secondary": String(sig["primary"])}

static func _contract(d: Dictionary, old: Dictionary) -> Dictionary:
	return {"tax_share": clampf(float(d.get("tax_share", old.get("tax_share", 0.25))), 0.0, 0.5),
		"levy_share": clampf(float(d.get("levy_share", old.get("levy_share", 0.25))), 0.0, 0.5),
		"title": String(d.get("title", old.get("title", ""))).strip_edges().substr(0, 40)}

static func grant(c: SimCampaign, fid: String, cid: String, contract: Dictionary) -> Dictionary:
	var f: Dictionary = fief(c, fid)
	if f.is_empty():
		return {"ok": false, "message": "No such fief."}
	if String(f.get("lord_id", "")) != "":
		return {"ok": false, "message": "%s already has a lord." % String(f["name"])}
	var raised: bool = cid.begins_with("commoner:")
	if raised:
		cid = _raise_commoner(c, cid, String(f["name"]))
		if cid == "":
			return {"ok": false, "message": "That commoner has gone home."}
	var ch: Dictionary = c.ch(cid)
	if ch.is_empty() or String(ch["side"]) != "player" or String(ch["status"]) != "free" or cid == String((c.s["house"] as Dictionary)["ruler_id"]):
		return {"ok": false, "message": "Only a free subject of the crown can hold land."}
	f["lord_id"] = cid
	f["contract"] = _contract(contract, f["contract"])
	f["granted_day"] = c.day()
	f["house"] = _make_house(c, cid)
	f["unrest"] = 0.0
	var cs: Dictionary = f["castle"]
	if String(cs["stage"]) == "none":
		cs["stage"] = "staked"
	var female: bool = String(ch["name"]).begins_with("Lady") or String(ch["name"]).begins_with("Dame")
	var ct: Dictionary = f["contract"]
	var title: String = String(ct["title"])
	if title == "":
		title = "%s of %s" % ["Lady" if female else "Lord", String(f["name"])]
	ch["title"] = title
	(ch["titles"] as Array).append(title)
	ch["fief_id"] = fid
	var generous: float = (0.25 - float(ct["tax_share"])) * 40.0 + (0.25 - float(ct["levy_share"])) * 20.0
	c.change_loyalty(cid, 15.0 + generous)
	c.change_ambition(cid, 6.0 + 2.0 * float((f["parcels"] as Array).size()))
	var reactions: Array = []
	if raised:
		reactions.append(c.faction_add("nobles", -8.0, "Nobles: 'A churl in a lord's hall?'", true))
		reactions.append(c.faction_add("commoners", 5.0, "Commoners: 'One of us!'", true))
		SimEpithets.bump(c, "commoners_raised")
	else:
		reactions.append(c.faction_add("nobles", 3.0, "Nobles: 'Land for service. As it should be.'", true))
	for r: Variant in ch.get("rivals", []):
		c.change_loyalty(String(r), -6.0)
	SimEpithets.bump(c, "land_grants")
	SimEpithets.bump(c, "fiefs_granted")
	SimEpithets.bump(c, "favours")
	SimDocket.chronicle(c, "Made %s %s." % [String(ch["name"]), title])
	c.emit("character_changed", [cid])
	c.emit("fiefs_changed", [fid])
	c.emit("factions_changed")
	return {"ok": true, "message": "%s kneels and rises %s.\nThe stakes for a seat go in the next morning." % [String(ch["name"]), title],
		"reactions": _clean(reactions), "lord_id": cid}

static func set_contract(c: SimCampaign, fid: String, contract: Dictionary) -> Dictionary:
	var f: Dictionary = fief(c, fid)
	if f.is_empty():
		return {"ok": false, "message": "No such fief."}
	var old: Dictionary = f["contract"]
	var nw: Dictionary = _contract(contract, old)
	var lord: String = String(f.get("lord_id", ""))
	if lord != "":
		var harsher: float = (float(nw["tax_share"]) - float(old["tax_share"])) * 60.0 + (float(nw["levy_share"]) - float(old["levy_share"])) * 30.0
		c.change_loyalty(lord, -harsher)
		c.emit("character_changed", [lord])
	f["contract"] = nw
	c.emit("fiefs_changed", [fid])
	return {"ok": true, "message": "The new terms are read out in the hall of %s." % String(f["name"])}

static func revoke(c: SimCampaign, fid: String) -> Dictionary:
	var f: Dictionary = fief(c, fid)
	if f.is_empty() or String(f.get("lord_id", "")) == "":
		return {"ok": false, "message": "There is no lord to dispossess.", "reactions": []}
	var cid: String = String(f["lord_id"])
	var ch: Dictionary = c.ch(cid)
	var nm: String = String(ch.get("name", "The lord"))
	var reactions: Array = []
	reactions.append(c.faction_add("nobles", -10.0, "Nobles: 'No lord's land is safe.'", true))
	c.change_loyalty(cid, -35.0)
	c.change_ambition(cid, 10.0)
	for other: String in fief_ids(c):
		var ol: String = String(fief(c, other).get("lord_id", ""))
		if ol != "" and ol != cid:
			c.change_loyalty(ol, -8.0)
	SimEpithets.bump(c, "revocations")
	var stage: int = stage_index(String((f["castle"] as Dictionary)["stage"]))
	if stage >= 3 and float(ch.get("loyalty", 50.0)) < 45.0 and c.chance(0.5):
		SimDocket.chronicle(c, "Tried to take back %s. %s barred the gates." % [String(f["name"]), nm])
		rebel(c, fid)
		return {"ok": true, "message": "%s refuses to yield %s.\nBanners go up on the walls." % [nm, String(f["name"])],
			"reactions": _clean(reactions), "rebellion": true}
	_strip_lord(c, f)
	SimDocket.chronicle(c, "Took %s back from %s." % [String(f["name"]), nm])
	c.emit("character_changed", [cid])
	c.emit("fiefs_changed", [fid])
	return {"ok": true, "message": "%s hands over the keys of %s.\nThe eyes do not meet yours." % [nm, String(f["name"])],
		"reactions": _clean(reactions), "rebellion": false}

static func _clean(reactions: Array) -> Array:
	var out: Array = []
	for r: Variant in reactions:
		if not (r as Dictionary).is_empty():
			out.append(r)
	return out

static func _strip_lord(c: SimCampaign, f: Dictionary) -> void:
	var ch: Dictionary = c.ch(String(f.get("lord_id", "")))
	if not ch.is_empty():
		ch["fief_id"] = ""
		if String(ch.get("title", "")).ends_with(" of " + String(f["name"])) or String(ch.get("title", "")) == String((f["contract"] as Dictionary).get("title", "")):
			ch["title"] = ""
	f["lord_id"] = ""
	f["rebel"] = false
	f["unrest"] = 0.0
	f["house"] = {}
	(f["contract"] as Dictionary)["title"] = ""

## The lord rises in revolt: his host marches on the capital.
static func rebel(c: SimCampaign, fid: String) -> void:
	var f: Dictionary = fief(c, fid)
	if f.is_empty() or bool(f.get("rebel", false)):
		return
	f["rebel"] = true
	var nm: String = String(c.ch(String(f["lord_id"])).get("name", "A lord"))
	c.notify("%s rises in revolt! The levies of %s march on you." % [nm, String(f["name"])], "bad")
	c.emit("rival_action", ["%s has rebelled." % nm])
	SimEpithets.bump(c, "emergencies")
	c.emit("fiefs_changed", [fid])
	SimArmies.rebel_host(c, fid)

## Called by SimWar.apply_result for kind "rebellion".
static func rebellion_result(c: SimCampaign, fid: String, won: bool) -> void:
	var f: Dictionary = fief(c, fid)
	if f.is_empty():
		return
	var cid: String = String(f.get("lord_id", ""))
	var ch: Dictionary = c.ch(cid)
	var nm: String = String(ch.get("name", "The rebel"))
	if won:
		if not ch.is_empty() and String(ch["status"]) == "free":
			ch["status"] = "dungeon"
			ch["imprisoned_unjustly"] = false
			(ch["plot"] as Dictionary)["known"] = true
		_strip_lord(c, f)
		SimEpithets.bump(c, "rebellions_crushed")
		c.notify("%s is dragged to your dungeon. %s is crown land again." % [nm, String(f["name"])], "good")
		SimDocket.chronicle(c, "Crushed the rebellion of %s." % nm)
	else:
		f["rebel"] = false
		f["contract"] = {"tax_share": 0.0, "levy_share": 0.0, "title": String((f["contract"] as Dictionary).get("title", ""))}
		if not ch.is_empty():
			ch["loyalty"] = 45.0
		c.add_res("order", -10.0)
		c.faction_add("nobles", -6.0, "Nobles: 'The crown can be beaten.'", true)
		c.notify("%s keeps %s and owes you nothing now." % [nm, String(f["name"])], "bad")
		SimDocket.chronicle(c, "Lost to the rebel %s. %s pays no tax." % [nm, String(f["name"])])
	if not ch.is_empty():
		c.emit("character_changed", [cid])
	c.emit("fiefs_changed", [fid])

# ------------------------------------------------------------------ castles
static func gen_castle_name(c: SimCampaign, fid: String) -> String:
	var f: Dictionary = fief(c, fid)
	var cid: String = String(f.get("lord_id", ""))
	var key: String = "plain"
	if c.has_trait(cid, "cruel") or c.has_trait(cid, "stubborn"):
		key = "grim"
	elif c.has_trait(cid, "pious"):
		key = "pious"
	elif c.has_trait(cid, "greedy"):
		key = "greedy"
	elif c.has_trait(cid, "proud") or c.has_trait(cid, "pompous") or c.has_trait(cid, "ambitious"):
		key = "proud"
	elif c.has_trait(cid, "honest") or c.has_trait(cid, "loyal"):
		key = "honest"
	var parts: Array = NAME_PARTS[key]
	var pre: String = String(c.pick(parts))
	var suf: String = String(c.pick(NAME_SUFFIX))
	var place: String = String(f.get("name", "the Hill"))
	var sur: String = _surname(String(c.ch(cid).get("name", "")))
	var roll: float = c.rf()
	if (c.has_trait(cid, "pompous") or c.has_trait(cid, "drunkard")) and roll < 0.5:
		return "%s's Folly" % sur
	if roll < 0.45:
		return pre + suf
	if roll < 0.65:
		return "%s %s" % [pre + String(c.pick(["combe", "ford", "mere", "ley"])), String(c.pick(["Hold", "Keep", "Tower"]))]
	if roll < 0.85:
		return "%s %s" % [place, String(c.pick(["Castle", "Hold", "Keep"]))]
	return "%s's %s" % [sur, String(c.pick(["Rest", "Watch", "Pride", "Hall"]))]

static func _crown_name(c: SimCampaign, f: Dictionary) -> String:
	return String(c.pick(["King's %s" % String(c.pick(NAME_SUFFIX)).capitalize(), "%s Castle" % String(f["name"]),
		"Crown%s" % String(c.pick(NAME_SUFFIX))]))

static func _advance_castle(c: SimCampaign, fid: String) -> void:
	var f: Dictionary = fief(c, fid)
	var cid: String = String(f.get("lord_id", ""))
	if cid == "" or bool(f.get("rebel", false)):
		return
	var cs: Dictionary = f["castle"]
	if String(cs["stage"]) == "castle":
		return
	var y: Dictionary = totals(c, f)["yields"]
	var share: float = 1.0 - float((f["contract"] as Dictionary)["tax_share"])
	f["wealth"] = float(f.get("wealth", 0.0)) + _value(y) * share
	var spend: float = minf(float(f["wealth"]), 30.0)
	f["wealth"] = float(f["wealth"]) - spend
	cs["progress"] = float(cs["progress"]) + 0.6 + spend / 30.0 + float(c.ch(cid).get("ambition", 30.0)) / 100.0
	var before: String = String(cs["stage"])
	for s: String in ["palisade", "keep", "castle"]:
		if float(cs["progress"]) >= float(STAGE_AT[s]) and stage_index(s) > stage_index(String(cs["stage"])):
			cs["stage"] = s
	SimRoads.convoy(c, fid)
	if String(cs["stage"]) == before:
		return
	var nm: String = String(cs.get("name", ""))
	var where: String = nm if nm != "" else "the seat at %s" % String(f["name"])
	c.notify("%s: a %s now stands at %s." % [String(c.ch(cid)["name"]), String(STAGE_NAMES[cs["stage"]]).to_lower(), where], "info")
	c.change_ambition(cid, 4.0)
	if String(cs["name_status"]) == "none":
		_propose_name(c, fid)
	if String(cs["stage"]) == "castle":
		SimDocket.chronicle(c, "%s finished the castle at %s." % [String(c.ch(cid)["name"]), where])
	c.emit("fiefs_changed", [fid])

static func _propose_name(c: SimCampaign, fid: String) -> void:
	var f: Dictionary = fief(c, fid)
	var cs: Dictionary = f["castle"]
	var proposed: String = gen_castle_name(c, fid)
	cs["proposed"] = proposed
	cs["name_status"] = "proposed"
	var lord: Dictionary = c.ch(String(f["lord_id"]))
	SimDocket.add_letter(c, "castle_name", {"lord": String(lord["name"]), "lord_id": String(f["lord_id"]),
		"castle": proposed, "fief": String(f["name"]), "fief_id": fid})

static func approve_name(c: SimCampaign, fid: String, accept: bool, new_name: String) -> Dictionary:
	var f: Dictionary = fief(c, fid)
	if f.is_empty():
		return {"ok": false, "message": "No such fief."}
	var cs: Dictionary = f["castle"]
	if String(cs.get("name_status", "none")) != "proposed":
		return {"ok": false, "message": "No name waits for your leave."}
	var lord: String = String(f.get("lord_id", ""))
	var lname: String = String(c.ch(lord).get("name", "The lord"))
	var msg: String = ""
	if accept:
		cs["name"] = String(cs["proposed"])
		if lord != "":
			c.change_loyalty(lord, 4.0)
		msg = "%s it is. %s has it carved over the gate." % [String(cs["name"]), lname]
	else:
		var nn: String = new_name.strip_edges().substr(0, 32)
		if nn == "":
			nn = _crown_name(c, f)
		cs["name"] = nn
		if lord != "":
			c.change_loyalty(lord, -3.0)
		msg = "The crown names it %s.\n%s smiles thinly and says it has a ring to it." % [nn, lname]
	cs["name_status"] = "approved"
	_drop_letter(c, fid)
	SimDocket.chronicle(c, "The seat of %s was named %s." % [String(f["name"]), String(cs["name"])])
	c.emit("fiefs_changed", [fid])
	return {"ok": true, "message": msg, "name": String(cs["name"])}

## The crown renames a castle (or answers a pending request with its own name).
static func rename_castle(c: SimCampaign, fid: String, nm: String) -> Dictionary:
	var f: Dictionary = fief(c, fid)
	if f.is_empty() or stage_index(String((f["castle"] as Dictionary)["stage"])) < 2:
		return {"ok": false, "message": "There is no castle to name yet."}
	if String((f["castle"] as Dictionary).get("name_status", "none")) == "proposed":
		return approve_name(c, fid, false, nm)
	var nn: String = nm.strip_edges().substr(0, 32)
	if nn == "":
		return {"ok": false, "message": "A castle needs a name."}
	(f["castle"] as Dictionary)["name"] = nn
	(f["castle"] as Dictionary)["name_status"] = "approved"
	var lord: String = String(f.get("lord_id", ""))
	if lord != "":
		c.change_loyalty(lord, -3.0)
	c.emit("fiefs_changed", [fid])
	return {"ok": true, "message": "Masons chisel %s over the gate." % nn, "name": nn}

static func _drop_letter(c: SimCampaign, fid: String) -> void:
	for it: Variant in (SimDocket.st(c)["docket"] as Array).duplicate():
		var itd: Dictionary = it
		if String((itd.get("vars", {}) as Dictionary).get("fief_id", "")) == fid and String(itd["petition_id"]) == "castle_name":
			SimDocket.drop(c, String(itd["id"]))

## Docket hook: a letter carrying fief vars was settled (verdict -1 = rotted).
static func on_letter(c: SimCampaign, it: Dictionary, verdict: int) -> void:
	var vars: Dictionary = it.get("vars", {})
	var fid: String = String(vars.get("fief_id", ""))
	if fid == "" or fief(c, fid).is_empty() or String(it["petition_id"]) != "castle_name":
		return
	var cs: Dictionary = fief(c, fid)["castle"]
	if String(cs["name_status"]) != "proposed":
		return
	if verdict == 1:
		cs["name"] = _crown_name(c, fief(c, fid))
	else:
		cs["name"] = String(cs["proposed"])
	cs["name_status"] = "approved"
	SimDocket.chronicle(c, "The seat of %s was named %s." % [String(fief(c, fid)["name"]), String(cs["name"])])
	c.emit("fiefs_changed", [fid])

# ------------------------------------------------------------------ monthly
static func tick_month(c: SimCampaign) -> void:
	_drop_lost_land(c)
	var order_hit: float = 0.0
	for fid: String in fief_ids(c):
		var f: Dictionary = fief(c, fid)
		var cid: String = String(f.get("lord_id", ""))
		if cid == "":
			continue
		var ch: Dictionary = c.ch(cid)
		if ch.is_empty() or String(ch["status"]) != "free" or String(ch["side"]) != "player":
			# Dead, jailed or fled lords leave the land to the crown.
			_strip_lord(c, f)
			c.emit("fiefs_changed", [fid])
			continue
		if bool(f.get("rebel", false)):
			continue
		var ct: Dictionary = f["contract"]
		var tax: float = float(ct["tax_share"])
		var levy: float = float(ct["levy_share"])
		var target: float = 58.0 + (0.25 - tax) * 80.0 + (0.25 - levy) * 50.0
		if c.has_trait(cid, "loyal"):
			target += 10.0
		if c.has_trait(cid, "ambitious"):
			target -= 10.0
		if c.has_trait(cid, "greedy"):
			target -= tax * 30.0
		c.change_loyalty(cid, (target - float(ch["loyalty"])) * 0.08)
		var stage: int = stage_index(String((f["castle"] as Dictionary)["stage"]))
		c.change_ambition(cid, 0.12 * float((f["parcels"] as Array).size()) + 0.15 * float(stage))
		var ut: float = tax * 60.0 + levy * 40.0 + (8.0 if c.has_trait(cid, "cruel") else 0.0) - (8.0 if c.has_trait(cid, "popular") else 0.0) - float(stage) * 1.5
		f["unrest"] = clampf(float(f.get("unrest", 0.0)) + (ut - float(f.get("unrest", 0.0))) * 0.15, 0.0, 100.0)
		order_hit += float(f["unrest"]) / 200.0
		# Taxes reach the treasury through SimEconomy; levies arrive here.
		if float(ch["loyalty"]) < 30.0:
			if c.chance(0.5):
				c.notify("%s sends excuses instead of the levy." % String(ch["name"]), "bad")
		else:
			f["levy_acc"] = float(f.get("levy_acc", 0.0)) + fief_levy(c, f)
			var men: int = int(floor(float(f["levy_acc"])))
			if men > 0 and c.all_soldiers() < SimEconomy.ARMY_CAP:
				f["levy_acc"] = float(f["levy_acc"]) - float(men)
				c.add_troops("levy_spear", men)
		_advance_castle(c, fid)
		# Rebellion: big, fortified, ambitious and resentful.
		var power: int = (f["parcels"] as Array).size() + stage * 2
		if float(ch["loyalty"]) < 25.0 and float(ch["ambition"]) > 55.0 and power >= 5 and c.chance(0.15):
			rebel(c, fid)
	if order_hit > 0.0:
		c.add_res("order", -order_hit)
	_feuds(c)

## Parcels that are no longer crown land (province lost) leave their fief.
static func _drop_lost_land(c: SimCampaign) -> void:
	for fid: String in fief_ids(c):
		var f: Dictionary = fief(c, fid)
		var keep: Array = []
		for p: Variant in f["parcels"]:
			if is_crown(c, String(p)):
				keep.append(String(p))
		if keep.size() == (f["parcels"] as Array).size():
			continue
		var lord: String = String(f.get("lord_id", ""))
		if keep.is_empty():
			if lord != "":
				c.change_loyalty(lord, -20.0)
				c.notify("%s has lost every field of %s to the enemy." % [String(c.ch(lord)["name"]), String(f["name"])], "bad")
				_strip_lord(c, f)
			_set_parcels(c, fid, [])
			(st(c)["fiefs"] as Dictionary).erase(fid)
		else:
			_set_parcels(c, fid, keep)
			if lord != "":
				c.change_loyalty(lord, -8.0)
		c.emit("fiefs_changed", [fid])

static func _adjacent(c: SimCampaign, a: Dictionary, b: Dictionary) -> bool:
	for p: Variant in a["parcels"]:
		for n: Variant in pdef(c, String(p)).get("neighbors", []):
			if (b["parcels"] as Array).has(String(n)):
				return true
	return false

static func _feuds(c: SimCampaign) -> void:
	var ids: Array[String] = fief_ids(c)
	for i: int in ids.size():
		for j: int in range(i + 1, ids.size()):
			var a: Dictionary = fief(c, ids[i])
			var b: Dictionary = fief(c, ids[j])
			var la: String = String(a.get("lord_id", ""))
			var lb: String = String(b.get("lord_id", ""))
			if la == "" or lb == "" or la == lb or not _adjacent(c, a, b):
				continue
			var p: float = 0.03
			if (c.ch(la).get("rivals", []) as Array).has(lb) or (c.ch(lb).get("rivals", []) as Array).has(la):
				p = 0.1
			if c.chance(p):
				SimDocket.add_letter(c, "boundary_stones", {"lord_a": String(c.ch(la)["name"]), "lord_a_id": la,
					"lord_b": String(c.ch(lb)["name"]), "lord_b_id": lb, "fief_a": String(a["name"]), "fief_b": String(b["name"]),
					"fief_id": ids[i]})
				return

# ------------------------------------------------------------------ economy hook
## Crown income from parcels this month: demesne in full (half in provinces)
## plus fief taxes. Pure.
static func crown_income(c: SimCampaign) -> Dictionary:
	var inc: Dictionary = {}
	for pid: String in parcel_ids(c):
		if not is_crown(c, pid):
			continue
		var fid: String = fief_of(c, pid)
		var y: Dictionary = parcel_yield(c, pid)
		var f: Dictionary = fief(c, fid)
		var mult: float = 1.0 if String(pdef(c, pid).get("province_id", "")) == "capital" else PROVINCE_DEMESNE
		if fid != "" and String(f.get("lord_id", "")) != "":
			if bool(f.get("rebel", false)):
				continue
			mult = float((f["contract"] as Dictionary)["tax_share"])
		for k: String in y:
			if k == "manpower":
				continue
			inc[k] = float(inc.get(k, 0.0)) + float(y[k]) * mult
	return inc

# ------------------------------------------------------------------ codex
## Vassal houses for the Royal Codex (same shape as other houses).
static func codex_houses(c: SimCampaign) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for fid: String in fief_ids(c):
		var f: Dictionary = fief(c, fid)
		var cid: String = String(f.get("lord_id", ""))
		if cid == "":
			continue
		var h: Dictionary = f.get("house", {})
		var cs: Dictionary = f["castle"]
		var loy: float = float(c.ch(cid).get("loyalty", 50.0))
		var rebel_now: bool = bool(f.get("rebel", false))
		var people: Array[String] = [cid]
		var provs: Array[String] = []
		var rels: Array[Dictionary] = [{"house_id": "player", "stance": "liege", "text": "Liege lord"}]
		out.append({"id": "vassal:" + fid, "name": String(h.get("name", "A vassal house")),
			"seat": String(cs.get("name", "")) if String(cs.get("name", "")) != "" else String(f["name"]),
			"sigil": {"emblem": String(h.get("emblem", "tower")), "primary": Color(String(h.get("primary", "#666666"))),
				"secondary": Color(String(h.get("secondary", "#dddddd")))},
			"lore": ["Sworn to you for the lands of %s." % String(f["name"])], "active": true, "distant": false, "claimant": false,
			"head_id": cid, "people": people, "provinces": provs, "kind": "vassal", "liege": "player", "fief_id": fid,
			"stance_to_player": "rebel" if rebel_now else ("vassal" if loy >= 35.0 else "restless"),
			"stance_text": "In open revolt." if rebel_now else ("Sworn vassal. %s." % SimCodex.loyalty_band(loy)),
			"relations": rels,
			"strength_text": "%s, %d souls." % [String(STAGE_NAMES[cs["stage"]]), int(totals(c, f)["population"])],
			"intel": 3, "intel_text": SimIntel.level_text(3), "spy": false})
	return out
