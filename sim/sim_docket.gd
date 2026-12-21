class_name SimDocket
extends RefCounted
## The Docket & the Hall. Petitions arrive as sealed letters on a docket
## (max 5), each with a deadline. The ruler may HEAR one in the Hall,
## DELEGATE it to a councillor, or LET IT ROT. Hearings show councillors'
## whispered advice, the crowd's mood and Royal Gambits (paid in Royal Wit).
## Verdicts set flags that bring echo petitions back later; a Chronicle
## remembers the memorable ones.

const MAX_DOCKET: int = 5
const MAX_WIT: float = 3.0
const WIT_EVERY_DAYS: int = 45
const URGENCY_DAYS: Dictionary = {"urgent": 15, "normal": 30, "low": 45}
const OPPOSITE: Dictionary = {"mercy": "harsh", "harsh": "mercy", "generous": "thrift", "thrift": "generous"}
const GAMBITS: Array[String] = ["trial_by_combat", "ask_the_crowd", "consult_the_omens", "split_the_difference", "defer", "royal_jest"]
const GAMBIT_INFO: Dictionary = {
	"trial_by_combat": ["Trial by Combat", "Champions duel. The winner's side takes the verdict."],
	"ask_the_crowd": ["Ask the Crowd", "Rule as the Hall cheers. Commoners love it, nobles do not."],
	"consult_the_omens": ["Consult the Omens", "Let the birds decide. They are sometimes uncannily right."],
	"split_the_difference": ["Split the Difference", "Half of everything for everyone. Nobody is happy."],
	"defer": ["Defer", "Push it back thirty days. The Hall grumbles."],
	"royal_jest": ["Royal Jest", "Dismiss it with a quip. Fun rises; the petitioner's people sulk."],
}
const OMENS: Array[String] = [
	"Three crows land on the left battlement. The augur nods gravely.",
	"The candle by the throne gutters out, then relights itself.",
	"A white hare runs through the Hall. Nobody knows how it got in.",
	"The bells of the drowned abbey are heard, though the wind is wrong.",
	"The augur's bones fall in a perfect circle. He looks pale.",
	"A raven drops a ring at your feet. It is not one of yours.",
]
const ADVICE: Dictionary = {
	"marshal": ["%s, Majesty. Soldiers respect a firm hand. Eventually, so do petitioners.",
		"%s. I have buried men for less. Let us not bury more.",
		"%s. Decide quickly. Indecision is a wound that festers."],
	"coin": ["%s. It is the cheapest answer, and cheap answers are usually right.",
		"%s, Majesty. The treasury has feelings too.",
		"%s. I have done the sums. Twice. Once for you, once for me."],
	"spymaster": ["%s. Whatever you decide, I will learn who complains.",
		"%s. Quietly, Majesty. Quiet rulings have long memories.",
		"%s. The petitioner's friends are watching. So am I."],
	"steward": ["%s. The granaries and the ledgers both prefer it.",
		"%s. Think of the harvest, Majesty. I always do.",
		"%s. The people will remember bread longer than speeches."],
}

static func st(c: SimCampaign) -> Dictionary:
	if not c.s.has("court"):
		c.s["court"] = {"docket": [], "next_day": 8, "next_id": 1, "flags": [], "seen": [], "resolved": [],
			"chronicle": [], "wit": 2.0, "delegations": [], "last_tag_by_seal": {}}
	return c.s["court"]

static func chronicle(c: SimCampaign, text: String) -> void:
	var ch: Array = st(c)["chronicle"]
	ch.append({"day": c.day(), "text": text})
	while ch.size() > 80:
		ch.pop_front()

## Text with petition tokens filled ({house}, {ruler}...) plus the letter's own vars ({lord}, {castle}...).
static func _t(c: SimCampaign, it: Dictionary, text: String) -> String:
	var out: String = c.fmt(text)
	var vars: Dictionary = it.get("vars", {})
	for k: Variant in vars:
		out = out.replace("{%s}" % String(k), String(vars[k]))
	return out

## Effects with the letter's vars substituted (e.g. "characters": {"{lord_a_id}": 5}).
static func _fx(it: Dictionary, fx: Dictionary) -> Dictionary:
	var vars: Dictionary = it.get("vars", {})
	if vars.is_empty() or fx.is_empty():
		return fx
	var txt: String = JSON.stringify(fx)
	for k: Variant in vars:
		txt = txt.replace("{%s}" % String(k), String(vars[k]))
	var parsed: Variant = JSON.parse_string(txt)
	return parsed if parsed is Dictionary else fx

static func drop(c: SimCampaign, id: String) -> void:
	_remove(c, id)
	c.emit("petition_resolved", [id, -2])

static func has_flag(c: SimCampaign, f: String) -> bool:
	return (st(c)["flags"] as Array).has(f)

static func _add_flags(c: SimCampaign, flags: Variant) -> void:
	if not (flags is Array):
		return
	var arr: Array = st(c)["flags"]
	for f: Variant in flags:
		if not arr.has(String(f)):
			arr.append(String(f))

static func item(c: SimCampaign, id: String) -> Dictionary:
	for it: Variant in st(c)["docket"]:
		if String((it as Dictionary)["id"]) == id:
			return it
	return {}

static func _remove(c: SimCampaign, id: String) -> void:
	var arr: Array = st(c)["docket"]
	for i: int in arr.size():
		if String((arr[i] as Dictionary)["id"]) == id:
			arr.remove_at(i)
			return

## Accepts a docket item id or a petition id.
static func resolve_id(c: SimCampaign, id: String) -> String:
	if not item(c, id).is_empty():
		return id
	for it: Variant in st(c)["docket"]:
		if String((it as Dictionary)["petition_id"]) == id:
			return String((it as Dictionary)["id"])
	return ""

static func pdef(c: SimCampaign, it: Dictionary) -> Dictionary:
	return c.defs.ref("petitions", String(it.get("petition_id", "")))

static func wit(c: SimCampaign) -> float:
	return float(st(c).get("wit", 0.0))

static func add_wit(c: SimCampaign, n: float) -> void:
	st(c)["wit"] = clampf(wit(c) + n, 0.0, MAX_WIT)

# ------------------------------------------------------------------ arrivals
static func _eligible(c: SimCampaign, d: Dictionary) -> bool:
	var req: Dictionary = d.get("requires", {})
	var free: String = String(req.get("free", ""))
	if free != "":
		var ch: Dictionary = c.ch(free)
		if ch.is_empty() or String(ch["status"]) != "free" or String(ch["side"]) != "player":
			return false
	var seat: String = String(req.get("seat", ""))
	if seat != "" and c.seat_holder(seat) == "":
		return false
	for f: Variant in req.get("flags", []):
		if not has_flag(c, String(f)):
			return false
	if bool(d.get("dynamic", false)):
		return false   # only raised by the sim (castle names, feuds)
	if req.has("shanties") and SimEconomy.shanties(c)["severity"] < float(req["shanties"]):
		return false
	if req.has("fiefs") and SimLand.fief_ids(c).size() < int(req["fiefs"]):
		return false
	var anyf: Array = req.get("any_flags", [])
	if not anyf.is_empty():
		var ok: bool = false
		for f: Variant in anyf:
			ok = ok or has_flag(c, String(f))
		if not ok:
			return false
	return true

static func _on_docket(c: SimCampaign, pid: String) -> bool:
	for it: Variant in st(c)["docket"]:
		if String((it as Dictionary)["petition_id"]) == pid:
			return true
	return false

static func daily(c: SimCampaign) -> void:
	var court: Dictionary = st(c)
	if c.day() % WIT_EVERY_DAYS == 0:
		add_wit(c, 1.0)
	# Letters riding to a travelling King; expiry
	for it: Variant in (court["docket"] as Array).duplicate():
		var itd: Dictionary = it
		if String(itd["status"]) == "en_route" and c.day() >= int(itd.get("reaches", 0)):
			deliver_letter(c, String(itd["id"]))
		if int(itd["deadline"]) <= c.day():
			_rot(c, itd)
	# Arrival
	if (court["docket"] as Array).size() >= MAX_DOCKET or c.day() < int(court["next_day"]):
		return
	var seen: Array = court["seen"]
	var echoes: Array = []
	var fresh: Array = []
	var any: Array = []
	for d: Dictionary in c.defs.table("petitions"):
		var pid: String = String(d["id"])
		if _on_docket(c, pid) or not _eligible(c, d):
			continue
		if bool(d.get("echo", false)):
			if not seen.has(pid):
				echoes.append(pid)
			continue
		any.append(pid)
		if not seen.has(pid):
			fresh.append(pid)
	var pick_from: Array = []
	if not echoes.is_empty() and (fresh.is_empty() or c.chance(0.7)):
		pick_from = echoes
	elif not fresh.is_empty():
		pick_from = fresh
	else:
		pick_from = any
	var rate: float = maxf(0.5, SimEpithets.effect_mult(c, "petition_rate"))
	court["next_day"] = c.day() + int(round(float(c.ri(12, 22)) / rate))
	if pick_from.is_empty():
		return
	pick_from.sort()
	add_letter(c, String(c.pick(pick_from)))

## Puts a sealed letter for petition `pid` on the docket. Returns its docket id.
## vars fill {tokens} in the letter's text and effects (dynamic letters).
static func add_letter(c: SimCampaign, pid: String, vars: Dictionary = {}) -> String:
	var court: Dictionary = st(c)
	var seen: Array = court["seen"]
	var d: Dictionary = c.defs.ref("petitions", pid)
	if d.is_empty():
		return ""
	var n: int = int(court["next_id"])
	court["next_id"] = n + 1
	var urgency: String = String(d.get("urgency", "normal"))
	var days: int = int(d.get("deadline_days", URGENCY_DAYS.get(urgency, 30)))
	var it: Dictionary = {"id": "d%d" % n, "petition_id": pid, "arrived": c.day(), "deadline": c.day() + days,
		"urgency": urgency, "status": "new", "deferred": false, "vars": vars.duplicate(), "reaches": 0}
	(court["docket"] as Array).append(it)
	if not seen.has(pid):
		seen.append(pid)
	var delay: int = SimArmies.letter_delay(c)
	if delay > 0:
		# The King is on progress: the letter must ride to him first.
		it["status"] = "en_route"
		it["reaches"] = c.day() + delay
		return String(it["id"])
	_announce(c, it)
	return String(it["id"])

static func _announce(c: SimCampaign, it: Dictionary) -> void:
	c.emit("petition_arrived", [String(it["id"])])
	c.notify("A sealed letter arrives: %s." % _t(c, it, String(pdef(c, it).get("title", ""))), "info")
	c.hint("throne_room")

static func deliver_letter(c: SimCampaign, id: String) -> void:
	var it: Dictionary = item(c, id)
	if it.is_empty() or String(it["status"]) != "en_route":
		return
	it["status"] = "new"
	_announce(c, it)

static func _rot(c: SimCampaign, it: Dictionary) -> void:
	var d: Dictionary = pdef(c, it)
	var rot: Dictionary = d.get("rot", {})
	SimPetitions.apply_effects(c, _fx(it, rot.get("effects", {})))
	_add_flags(c, rot.get("flags", []))
	_remove(c, String(it["id"]))
	SimLand.on_letter(c, it, -1)
	_mark_resolved(c, String(it["petition_id"]))
	SimEpithets.bump(c, "neglect")
	if String(it.get("urgency", "")) == "urgent":
		SimEpithets.bump(c, "emergencies")
	var lines: Array = rot.get("result", [])
	var first: String = String(lines[0]) if not lines.is_empty() else "The matter rots."
	c.notify("Left to rot, %s: %s" % [_t(c, it, String(d.get("title", ""))), first], "bad")
	chronicle(c, "Let '%s' rot. %s" % [_t(c, it, String(d.get("title", ""))), first])
	c.emit("petition_resolved", [String(it["id"]), -1])
	c.emit("resources_changed")
	c.emit("factions_changed")

static func _mark_resolved(c: SimCampaign, pid: String) -> void:
	var r: Array = st(c)["resolved"]
	if not r.has(pid):
		r.append(pid)

# ------------------------------------------------------------------ views
static func _seal_name(c: SimCampaign, seal: String) -> String:
	var parts: PackedStringArray = seal.split(":")
	if parts.size() < 2:
		return ""
	if parts[0] == "house":
		return String(c.defs.ref("houses", parts[1]).get("name", parts[1]))
	return String(c.defs.ref("factions", parts[1]).get("name", parts[1]))

static func docket_view(c: SimCampaign) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for it: Variant in st(c)["docket"]:
		var itd: Dictionary = it
		if String(itd["status"]) == "en_route":
			continue
		var d: Dictionary = pdef(c, itd)
		out.append({"id": String(itd["id"]), "petition_id": String(itd["petition_id"]),
			"title": _t(c, itd, String(d.get("title", ""))), "from": _t(c, itd, String(d.get("from", ""))),
			"seal": String(d.get("seal", "")), "seal_name": _seal_name(c, String(d.get("seal", ""))),
			"urgency": String(itd["urgency"]), "days_left": maxi(0, int(itd["deadline"]) - c.day()),
			"summary": _t(c, itd, String(d.get("summary", ""))), "status": String(itd["status"]),
			"major": bool(d.get("major", false)), "echo": bool(d.get("echo", false)),
			"portrait": String(d.get("portrait", "rogue_hooded")),
			"sender": _t(c, itd, String(d.get("from", ""))), "seal_id": String(d.get("seal", "")),
			"faction": _seal_faction(String(d.get("seal", ""))), "house_id": _seal_house(String(d.get("seal", ""))),
			"seal_colors": _seal_colors(c, String(d.get("seal", ""))), "delegates": _delegates(c, itd)})
		out[out.size() - 1]["seal"] = _seal_colors(c, String(d.get("seal", "")))
	return out

static func _seal_faction(seal: String) -> String:
	return seal.trim_prefix("faction:") if seal.begins_with("faction:") else ""

static func _seal_house(seal: String) -> String:
	return seal.trim_prefix("house:") if seal.begins_with("house:") else ""

const SEAL_COLORS: Dictionary = {
	"nobles": ["#5b1f2a", "#d8c48a", "crown"], "commoners": ["#6b4a26", "#e6d6a8", "wheat"],
	"merchants": ["#1f5c60", "#e6dcb8", "key"], "clergy": ["#d9d4c4", "#5a1414", "rose"],
	"army": ["#3b3f45", "#c9b27a", "sword"],
}

## Wax seal for the UI: {primary: Color, secondary: Color, emblem}.
static func _seal_colors(c: SimCampaign, seal: String) -> Dictionary:
	var fid: String = _seal_faction(seal)
	if SEAL_COLORS.has(fid):
		var a: Array = SEAL_COLORS[fid]
		return {"primary": Color(String(a[0])), "secondary": Color(String(a[1])), "emblem": String(a[2])}
	var hid: String = _seal_house(seal)
	if hid != "":
		var hd: Dictionary = c.defs.ref("houses", hid)
		var cols: Dictionary = hd.get("colors", {})
		return {"primary": Color(String(cols.get("primary", "#2a2626"))), "secondary": Color(String(cols.get("secondary", "#b8b0a0"))),
			"emblem": String(hd.get("sigil", "raven"))}
	return {"primary": Color("#4a3a2a"), "secondary": Color("#d8c8a0"), "emblem": ""}

## Seated councillors who could judge in the King's stead.
static func _delegates(c: SimCampaign, it: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var d: Dictionary = pdef(c, it)
	var vs: Array = _verdicts(d)
	for seat: String in SimCampaign.SEATS:
		var cid: String = c.seat_holder(seat)
		if cid == "" or String(c.ch(cid)["status"]) != "free":
			continue
		var a: Dictionary = advice(c, d, seat, cid)
		var b: int = int(a["backs"])
		var hint: String = "Would likely rule: %s" % c.fmt(String((vs[b] as Dictionary)["label"])) if b >= 0 and b < vs.size() else ""
		out.append({"char_id": cid, "name": String(c.ch(cid)["name"]), "seat": seat, "hint": hint})
	return out

const CROWD_MODELS: Dictionary = {"nobles": "knight", "commoners": "rogue_hooded", "merchants": "rogue", "clergy": "mage", "army": "barbarian"}

static func _verdicts(d: Dictionary) -> Array:
	return d.get("verdicts", [])

static func _seat_score(c: SimCampaign, seat: String, cid: String, fx: Dictionary, tags: Array) -> float:
	var fa: Dictionary = fx.get("factions", {})
	var rs: Dictionary = fx.get("resources", {})
	var sc: float = SimPetitions.realm_score(fx) * 0.3
	match seat:
		"marshal": sc += float(fa.get("army", 0)) * 3.0 + float(rs.get("order", 0)) * 1.5
		"coin": sc += float(rs.get("gold", 0)) * 0.5 + float(fa.get("merchants", 0)) * 2.0
		"spymaster": sc += float(rs.get("order", 0)) * 2.0 + float(fa.get("nobles", 0)) - float(fx.get("rival_aggression", 0)) * 0.3
		"steward": sc += float(rs.get("food", 0)) * 0.3 + float(fa.get("commoners", 0)) * 2.0 + float(fa.get("clergy", 0))
	if c.has_trait(cid, "greedy"):
		sc += float(rs.get("gold", 0)) * 0.3
	if c.has_trait(cid, "pious"):
		sc += float(fa.get("clergy", 0)) * 2.0
	if c.has_trait(cid, "cruel") and tags.has("harsh"):
		sc += 5.0
	if c.has_trait(cid, "honest") and tags.has("just"):
		sc += 5.0
	return sc

static func _disloyal(c: SimCampaign, cid: String) -> bool:
	var ch: Dictionary = c.ch(cid)
	return float(ch.get("loyalty", 50)) < 35.0 or bool((ch.get("plot", {}) as Dictionary).get("active", false))

static func _motive(d: Dictionary, cid: String) -> Dictionary:
	for m: Variant in d.get("motives", []):
		if String((m as Dictionary)["char_id"]) == cid:
			return m
	return {}

## Which verdict a councillor backs, and why (motive text only if your intel reveals it).
static func advice(c: SimCampaign, d: Dictionary, seat: String, cid: String) -> Dictionary:
	var vs: Array = _verdicts(d)
	var best: int = 0
	var best_sc: float = -INF
	var worst: int = 0
	var worst_sc: float = INF
	for i: int in vs.size():
		var vd: Dictionary = vs[i]
		var sc: float = _seat_score(c, seat, cid, vd.get("effects", {}), vd.get("tags", []))
		if sc > best_sc:
			best_sc = sc
			best = i
		var rsc: float = SimPetitions.realm_score(vd.get("effects", {}))
		if rsc < worst_sc:
			worst_sc = rsc
			worst = i
	var backs: int = best
	var motive_text: String = ""
	var ch: Dictionary = c.ch(cid)
	var spy: float = c.seat_skill("spymaster") if c.seat_holder("spymaster") != cid else 0.0
	var m: Dictionary = _motive(d, cid)
	if not m.is_empty():
		backs = clampi(int(m.get("verdict", best)), 0, vs.size() - 1)
		if spy >= 0.45 or bool(ch.get("secret_known", false)) or bool(ch.get("corruption_known", false)):
			motive_text = String(m.get("text", ""))
	elif _disloyal(c, cid):
		backs = worst
		var plot_known: bool = bool((ch.get("plot", {}) as Dictionary).get("known", false))
		if plot_known or spy >= 0.6:
			motive_text = "%s's loyalty is in doubt. This advice may be poison." % String(ch["name"])
	var lines: Array = ADVICE.get(seat, ["%s."])
	var idx: int = absi(hash(String(d.get("id", "")) + seat)) % lines.size()
	var label: String = String((vs[backs] as Dictionary)["label"]) if not vs.is_empty() else "As you will"
	return {"backs": backs, "line": String(lines[idx]) % label, "motive_text": motive_text}

static func crowd(c: SimCampaign, d: Dictionary) -> Dictionary:
	var vs: Array = _verdicts(d)
	var lean: Dictionary = {}
	var wants: Dictionary = {}
	if vs.is_empty():
		return {"lean": lean, "wants": wants}
	var first: Dictionary = (vs[0] as Dictionary).get("effects", {}).get("factions", {})
	var last: Dictionary = (vs[vs.size() - 1] as Dictionary).get("effects", {}).get("factions", {})
	for fid: String in SimCampaign.FACTION_IDS:
		lean[fid] = snappedf(clampf((float(first.get(fid, 0)) - float(last.get(fid, 0))) / 10.0, -1.0, 1.0), 0.01)
		var bi: int = -1
		var bv: float = 0.0
		for i: int in vs.size():
			var v: float = float(((vs[i] as Dictionary).get("effects", {}) as Dictionary).get("factions", {}).get(fid, 0))
			if v > bv:
				bv = v
				bi = i
		wants[fid] = bi
	return {"lean": lean, "wants": wants}

static func _champion(c: SimCampaign) -> Dictionary:
	var cands: Array[String] = [c.seat_holder("marshal")]
	for cid: String in c.char_ids():
		var ch: Dictionary = c.ch(cid)
		if String(ch["role"]) == "general" and String(ch["side"]) == "player":
			cands.append(cid)
	for cid: String in cands:
		var ch: Dictionary = c.ch(cid)
		if not ch.is_empty() and String(ch["status"]) == "free" and String(ch["side"]) == "player":
			return {"id": cid, "name": String(ch["name"]), "skill": float(ch["skill"])}
	return {"id": "", "name": "The captain of your guard", "skill": 0.5}

static func gambits(c: SimCampaign, it: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for g: String in GAMBITS:
		var info: Array = GAMBIT_INFO[g]
		var reason: String = ""
		var cost: String = "1 Royal Wit"
		if g == "defer":
			cost = "3 Order"
			if bool(it.get("deferred", false)):
				reason = "Already deferred once."
		elif wit(c) < 1.0:
			reason = "No Royal Wit left this season."
		if g == "split_the_difference" and _verdicts(pdef(c, it)).size() < 2:
			reason = "Nothing to split."
		out.append({"id": g, "label": String(info[0]), "hint": String(info[1]), "desc": String(info[1]), "cost_text": cost,
			"cost": 0 if g == "defer" else 1, "enabled": reason == "", "reason": reason})
	return out

static func hearing(c: SimCampaign, id: String) -> Dictionary:
	var iid: String = resolve_id(c, id)
	if iid == "":
		return {}
	var it: Dictionary = item(c, iid)
	var d: Dictionary = pdef(c, it)
	var lines: Array[String] = []
	for l: Variant in d.get("lines", []):
		lines.append(_t(c, it, String(l)))
	var verdicts: Array[Dictionary] = []
	for v: Variant in _verdicts(d):
		var vd: Dictionary = v
		var vf: Dictionary = {}
		var fa: Dictionary = ((vd.get("effects", {}) as Dictionary).get("factions", {}) as Dictionary)
		for fid: String in fa:
			vf[fid] = float(fa[fid])
		verdicts.append({"label": _t(c, it, String(vd["label"])), "hint": _t(c, it, String(vd.get("hint", ""))), "factions": vf})
	var whispers: Array[Dictionary] = []
	for seat: String in SimCampaign.SEATS:
		var cid: String = c.seat_holder(seat)
		if cid == "" or String(c.ch(cid)["status"]) != "free":
			continue
		var a: Dictionary = advice(c, d, seat, cid)
		whispers.append({"char_id": cid, "name": String(c.ch(cid)["name"]), "seat": seat,
			"advice": String(a["line"]), "backs_verdict": int(a["backs"]), "motive_text": String(a["motive_text"])})
	var seal: String = String(d.get("seal", ""))
	var cr: Dictionary = crowd(c, d)
	var council: Array[Dictionary] = []
	for w: Dictionary in whispers:
		council.append({"char_id": w["char_id"], "name": w["name"], "seat": w["seat"],
			"portrait": String(c.ch(String(w["char_id"])).get("portrait", "knight")), "line": w["advice"],
			"backs": w["backs_verdict"], "motive": w["motive_text"]})
	var crowd_rows: Array[Dictionary] = []
	for fid: String in SimCampaign.FACTION_IDS:
		var leans: Array[float] = []
		var any: bool = false
		for v: Variant in _verdicts(d):
			var dv: float = float((((v as Dictionary).get("effects", {}) as Dictionary).get("factions", {}) as Dictionary).get(fid, 0.0))
			any = any or dv != 0.0
			leans.append(clampf(dv / 6.0, -1.0, 1.0))
		crowd_rows.append({"faction": fid, "name": String(c.defs.ref("factions", fid).get("name", fid.capitalize())),
			"model": String(CROWD_MODELS.get(fid, "rogue_hooded")), "leans": leans, "silent": not any})
	return {"id": iid, "petition_id": String(it["petition_id"]), "title": _t(c, it, String(d.get("title", ""))),
		"petitioner": _t(c, it, String(d.get("from", ""))), "portrait": String(d.get("portrait", "rogue_hooded")),
		"petitioner_house": _seal_name(c, seal) if seal.begins_with("house:") else "", "letter_id": iid,
		"council": council, "crowd_lean": cr["lean"], "wit_max": int(MAX_WIT),
		"lines": lines.slice(0, 3), "verdicts": verdicts, "whispers": whispers,
		"crowd": crowd_rows, "crowd_wants": cr["wants"], "gambits": gambits(c, it),
		"castle_name": {"fief_id": String((it.get("vars", {}) as Dictionary).get("fief_id", "")),
			"proposed": String((it.get("vars", {}) as Dictionary).get("castle", ""))} if String(it["petition_id"]) == "castle_name" else {},
		"major": bool(d.get("major", false)), "wit": int(wit(c)), "urgency": String(it["urgency"]),
		"days_left": maxi(0, int(it["deadline"]) - c.day())}

# ------------------------------------------------------------------ actions
static func action(c: SimCampaign, id: String, act: StringName, cid: String) -> Dictionary:
	var iid: String = resolve_id(c, id)
	if iid == "":
		return {"ok": false, "message": "No such letter on the docket."}
	var it: Dictionary = item(c, iid)
	match act:
		&"hear":
			it["status"] = "heard"
			return {"ok": true, "message": "The Hall is summoned. The petitioner is shown in."}
		&"rot":
			_rot(c, it)
			return {"ok": true, "message": "The letter curls in the damp. What it asked for, it will now demand."}
		&"ignore":
			it["status"] = "ignored"
			return {"ok": true, "message": "The letter goes on the pile. It will not stay quiet."}
		&"delegate":
			return _delegate(c, it, cid)
	return {"ok": false, "message": "Unknown action."}

static func _delegate(c: SimCampaign, it: Dictionary, cid: String) -> Dictionary:
	var ch: Dictionary = c.ch(cid)
	if ch.is_empty() or String(ch["side"]) != "player" or String(ch["status"]) != "free" or String(ch["seat"]) == "":
		return {"ok": false, "message": "Only a sitting councillor can judge in your name."}
	var d: Dictionary = pdef(c, it)
	var vs: Array = _verdicts(d)
	if vs.is_empty():
		return {"ok": false, "message": "There is nothing to judge."}
	var seat: String = String(ch["seat"])
	var m: Dictionary = _motive(d, cid)
	var bent: bool = not m.is_empty() or _disloyal(c, cid) or (float(ch["ambition"]) > 65.0 and c.has_trait(cid, "greedy"))
	var choice: int = 0
	var scale: float = 1.0
	if bent:
		if not m.is_empty():
			choice = clampi(int(m.get("verdict", 0)), 0, vs.size() - 1)
		else:
			choice = int(advice(c, d, seat, cid)["backs"])
		c.change_ambition(cid, 3.0)
		if c.has_trait(cid, "greedy"):
			c.add_res("gold", -10.0)
	else:
		var best_sc: float = -INF
		for i: int in vs.size():
			var sc: float = SimPetitions.realm_score((vs[i] as Dictionary).get("effects", {}))
			if sc > best_sc:
				best_sc = sc
				choice = i
		scale = 0.8 + c.seat_skill(seat) * 0.4
	var vd: Dictionary = vs[choice]
	var parts: Array[String] = SimPetitions.apply_effects(c, _fx(it, vd.get("effects", {})), scale)
	_add_flags(c, vd.get("flags", []))
	(st(c)["delegations"] as Array).append({"day": c.day(), "char_id": cid, "petition_id": String(it["petition_id"]),
		"verdict": choice, "bent": bent, "known": false})
	SimEpithets.bump(c, "neglect")
	_finish(c, it, choice)
	var res: Array = vd.get("result", [])
	var first: String = _t(c, it, String(res[0])) if not res.is_empty() else ""
	var tail: String = "He seems pleased with himself." if bent and c.has_trait(cid, "greedy") else first
	chronicle(c, "%s judged '%s' in the crown's name." % [String(ch["name"]), _t(c, it, String(d.get("title", "")))])
	return {"ok": true, "message": "%s hears the matter in your stead.\n%s" % [String(ch["name"]), tail],
		"effects_text": ", ".join(parts), "verdict": choice}

static func _finish(c: SimCampaign, it: Dictionary, verdict: int = 0) -> void:
	_remove(c, String(it["id"]))
	SimLand.on_letter(c, it, verdict)
	_mark_resolved(c, String(it["petition_id"]))
	c.emit("petition_resolved", [String(it["id"]), 0])
	c.emit("resources_changed")
	c.emit("factions_changed")
	SimEpithets.check_deeds(c)

## choice: int verdict index, or a gambit id (String / StringName).
static func resolve(c: SimCampaign, id: String, choice: Variant) -> Dictionary:
	var iid: String = resolve_id(c, id)
	if iid == "":
		return {"message": "No such letter on the docket.", "effects_text": ""}
	var it: Dictionary = item(c, iid)
	var d: Dictionary = pdef(c, it)
	var vs: Array = _verdicts(d)
	if choice is int:
		var i: int = int(choice)
		if i < 0 or i >= vs.size():
			return {"message": "Choose one of the verdicts offered.", "effects_text": ""}
		return _verdict(c, it, i, 1.0, [], "")
	var g: String = String(choice)
	if not GAMBITS.has(g):
		return {"message": "No such gambit.", "effects_text": ""}
	for gd: Dictionary in gambits(c, it):
		if String(gd["id"]) == g and not bool(gd["enabled"]):
			return {"message": String(gd["reason"]), "effects_text": ""}
	if g != "defer":
		add_wit(c, -1.0)
	SimEpithets.bump(c, "_gambits")
	match g:
		"trial_by_combat":
			var champ: Dictionary = _champion(c)
			var p: float = clampf(0.5 + (float(champ["skill"]) - 0.5) * 0.8, 0.15, 0.85)
			var crown_wins: bool = c.chance(p)
			var foe: String = String(d.get("champion", "the petitioner's hired sword"))
			var idx: int = vs.size() - 1 if crown_wins else 0
			c.faction_add("army", 3.0)
			c.add_res("fun", 6.0)
			c.faction_add("clergy", -2.0)
			SimEpithets.bump(c, "trials")
			var line: String = "%s defeats %s." % [String(champ["name"]), foe] if crown_wins else "%s falls to %s." % [String(champ["name"]), foe]
			if not crown_wins and String(champ["id"]) != "" and c.chance(0.08):
				var cc: Dictionary = c.ch(String(champ["id"]))
				cc["status"] = "dead"
				c.clear_seat_of(String(champ["id"]))
				line = "%s dies on the sand. %s stands over him." % [String(champ["name"]), foe]
				c.emit("character_changed", [String(champ["id"])])
			var r: Dictionary = _verdict(c, it, idx, 1.0, [line], "trial")
			var cm: String = String(c.ch(String(champ["id"])).get("portrait", "knight")) if String(champ["id"]) != "" else "knight"
			r["duel"] = {"crown_champion": String(champ["name"]), "petitioner_champion": foe, "crown_won": crown_wins,
				"a": {"name": foe.capitalize() if foe.begins_with("the ") else foe, "model": "barbarian"},
				"b": {"name": String(champ["name"]), "model": cm}, "winner": "b" if crown_wins else "a"}
			return r
		"ask_the_crowd":
			var best: int = 0
			var bv: float = -INF
			for i: int in vs.size():
				var fa: Dictionary = ((vs[i] as Dictionary).get("effects", {}) as Dictionary).get("factions", {})
				var v: float = float(fa.get("commoners", 0)) * 1.5 + float(fa.get("merchants", 0)) + float(fa.get("clergy", 0)) + float(fa.get("army", 0)) * 0.5
				if v > bv:
					bv = v
					best = i
			c.faction_add("commoners", 4.0, "Commoners: 'The king listens!'", true)
			c.faction_add("nobles", -3.0, "Nobles: 'Ruling by mob.'", true)
			return _verdict(c, it, best, 1.0, ["You turn to the crowd. The crowd roars its answer."], "crowd")
		"consult_the_omens":
			var omen: String = String(c.pick(OMENS))
			SimEpithets.bump(c, "eerie")
			var best_i: int = 0
			var worst_i: int = 0
			var bs: float = -INF
			var ws: float = INF
			for i: int in vs.size():
				var sc: float = SimPetitions.realm_score((vs[i] as Dictionary).get("effects", {}))
				if sc > bs:
					bs = sc
					best_i = i
				if sc < ws:
					ws = sc
					worst_i = i
			var uncanny: bool = c.chance(0.35 + SimEpithets.effect(c, "omen_bonus"))
			var idx2: int = best_i if uncanny else c.ri(0, vs.size() - 1)
			if idx2 == worst_i and not uncanny:
				SimEpithets.bump(c, "omens")
			c.faction_add("clergy", 2.0)
			var extra: Array[String] = [omen]
			if uncanny:
				extra.append("Later, everyone agrees: the omens were uncannily right.")
			return _verdict(c, it, idx2, 1.25 if uncanny else 1.0, extra, "omens")
		"split_the_difference":
			var avg: Dictionary = {"resources": {}, "factions": {}, "characters": {}}
			var n: float = float(vs.size())
			for v: Variant in vs:
				var fx: Dictionary = (v as Dictionary).get("effects", {})
				for k: String in ["resources", "factions", "characters"]:
					var src: Dictionary = fx.get(k, {})
					var dst: Dictionary = avg[k]
					for kk: String in src:
						var val: float = float(src[kk]) / n
						if k == "factions" and val > 0.0:
							val *= 0.5
						dst[kk] = float(dst.get(kk, 0.0)) + val
			var parts: Array[String] = SimPetitions.apply_effects(c, avg)
			c.add_res("order", -1.0)
			_tag(c, d, ["split"])
			SimEpithets.bump(c, "heard")
			SimEpithets.bump(c, "_hearings_this_month")
			chronicle(c, "Split the difference on '%s'. Nobody was pleased." % _t(c, it, String(d.get("title", ""))))
			_finish(c, it)
			return {"message": "Everyone gets half. Nobody is pleased.\nThat, your councillors say, is the point.", "effects_text": ", ".join(parts)}
		"defer":
			it["deadline"] = int(it["deadline"]) + 30
			it["deferred"] = true
			it["status"] = "new"
			c.add_res("order", -3.0)
			SimEpithets.bump(c, "defers")
			c.emit("resources_changed")
			return {"message": "The matter is deferred thirty days.\nThe petitioner bows, very slowly.", "effects_text": "-3 Order"}
		"royal_jest":
			c.add_res("fun", 8.0)
			var seal: String = String(d.get("seal", ""))
			var txt: Array[String] = ["+8 Fun"]
			if seal.begins_with("faction:"):
				var fid: String = seal.trim_prefix("faction:")
				c.faction_add(fid, -6.0, "%s do not find it funny." % String(c.defs.ref("factions", fid).get("name", fid)), true)
				txt.append("%s -6" % String(c.defs.ref("factions", fid).get("name", fid)))
			elif seal.begins_with("house:"):
				var r: Dictionary = c.rival()
				r["aggression"] = clampf(float(r["aggression"]) + 5.0, 0.0, 100.0)
				txt.append("Morcant angered")
			_tag(c, d, ["jest"])
			_add_flags(c, ["jested_" + String(d.get("id", ""))])
			SimEpithets.bump(c, "heard")
			SimEpithets.bump(c, "_hearings_this_month")
			chronicle(c, "Dismissed '%s' with a jest. The court laughed." % _t(c, it, String(d.get("title", ""))))
			_finish(c, it)
			return {"message": "You answer with a jest so sharp the Hall gasps, then laughs.\nThe petitioner leaves with nothing but the story.", "effects_text": ", ".join(txt)}
	return {"message": "", "effects_text": ""}

static func _tag(c: SimCampaign, d: Dictionary, tags: Array) -> void:
	var seal: String = String(d.get("seal", ""))
	var last: Dictionary = st(c)["last_tag_by_seal"]
	for t: Variant in tags:
		var tg: String = String(t)
		SimEpithets.bump(c, "tag_" + tg)
		if tg == "mercy":
			SimEpithets.bump(c, "mercy_acts")
		if tg == "harsh":
			SimEpithets.bump(c, "cruelty")
		if OPPOSITE.has(tg) and String(last.get(seal, "")) == String(OPPOSITE[tg]):
			SimEpithets.bump(c, "contradictions")
		if OPPOSITE.has(tg):
			last[seal] = tg

static func _verdict(c: SimCampaign, it: Dictionary, i: int, scale: float, pre: Array[String], via: String) -> Dictionary:
	var d: Dictionary = pdef(c, it)
	var vd: Dictionary = _verdicts(d)[i]
	var parts: Array[String] = SimPetitions.apply_effects(c, _fx(it, vd.get("effects", {})), scale)
	_add_flags(c, vd.get("flags", []))
	_tag(c, d, vd.get("tags", []))
	# Councillors who backed this verdict gain standing; those who argued otherwise sulk.
	if via == "":
		var followed_best: bool = false
		for seat: String in SimCampaign.SEATS:
			var cid: String = c.seat_holder(seat)
			if cid == "" or String(c.ch(cid)["status"]) != "free":
				continue
			var a: Dictionary = advice(c, d, seat, cid)
			if int(a["backs"]) == i:
				c.change_loyalty(cid, 3.0)
				if not _disloyal(c, cid) and _motive(d, cid).is_empty():
					followed_best = true
			else:
				c.change_loyalty(cid, -1.5)
		if followed_best:
			SimEpithets.bump(c, "advice_followed")
	if String(d.get("id", "")) == "lights_in_the_mill":
		SimEpithets.bump(c, "eerie")
	for f: Variant in vd.get("flags", []):
		if String(f) in ["promise_kept", "widow_late_paid"]:
			SimEpithets.bump(c, "promises_kept")
	SimEpithets.bump(c, "heard")
	SimEpithets.bump(c, "_hearings_this_month")
	var lines: Array[String] = pre.duplicate()
	for l: Variant in vd.get("result", []):
		lines.append(_t(c, it, String(l)))
	var chron: String = String(vd.get("chronicle", ""))
	if chron != "":
		chronicle(c, _t(c, it, chron))
	_finish(c, it, i)
	return {"message": "\n".join(lines.slice(0, 3)), "effects_text": ", ".join(parts), "verdict": i}

# ------------------------------------------------------------------ monthly
## Your spymaster may learn that a delegate bent a ruling for their own gain.
static func tick_month(c: SimCampaign) -> void:
	var spy: float = c.seat_skill("spymaster")
	for dl: Variant in st(c)["delegations"]:
		var dd: Dictionary = dl
		if not bool(dd.get("bent", false)) or bool(dd.get("known", false)):
			continue
		if c.seat_holder("spymaster") == String(dd["char_id"]):
			continue
		if c.chance(0.1 + spy * 0.4):
			dd["known"] = true
			var ch: Dictionary = c.ch(String(dd["char_id"]))
			if ch.is_empty():
				continue
			ch["corruption_known"] = true
			var title: String = c.fmt(String(c.defs.ref("petitions", String(dd["petition_id"])).get("title", "a ruling")))
			var spy_name: String = String(c.seat_holder_char("spymaster").get("name", "Your agents"))
			c.notify("%s reports: %s bent your ruling on '%s'." % [spy_name, String(ch["name"]), title], "omen")
			chronicle(c, "Learned that %s bent the ruling on '%s'." % [String(ch["name"]), title])
			SimEpithets.bump(c, "secrets_uncovered")
			SimEpithets.give_npc(c, String(dd["char_id"]), "the_crooked")
			c.emit("character_changed", [String(dd["char_id"])])
