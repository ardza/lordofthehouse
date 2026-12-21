class_name SimEpithets
extends RefCounted
## Earned names. Each ruler earns exactly ONE epithet, permanently.
## A reputation ledger records the reign. The realm settles on a name only
## after a meaningful reign (12+ months, usually 15-30), picking the entry
## that stands out most against its own threshold, scaled by per-campaign
## random weights. A truly defining deed (data "deed") names the ruler at once.
## NPCs earn simpler names (data "npc"), also permanent.

## Names the realm says behind its hand.
const SHAME: Array[String] = ["cruel", "fickle", "absent", "craven", "unlucky", "ungrateful", "betrayer", "hated",
	"starver", "unready", "kinslayer", "usurper", "butcher", "headsman", "taxman", "penny_pincher", "jester"]
const EARLIEST_MONTH: int = 12
const LIKELY_MONTH: int = 18
const LATEST_MONTH: int = 30

const STAT_LABELS: Dictionary = {
	"tag_just": "fair rulings", "mercy_acts": "acts of mercy", "cruelty": "cruel sentences", "tag_thrift": "thrifty rulings",
	"tag_generous": "generous rulings", "tag_jest": "jests from the throne", "tag_goose": "rulings about geese",
	"contradictions": "reversed rulings", "neglect": "petitions left to others or to rot", "defers": "deferred hearings",
	"advice_followed": "times you heeded your council", "trials": "trials by combat", "edict_changes": "edicts proclaimed",
	"ruler_led_wins": "victories at the front", "won_at_odds": "victories against the odds", "defensive_wins": "defensive victories",
	"butchery": "bloody fields", "sieges_survived": "sieges survived", "routs": "routs", "peace_months": "months of peace",
	"attack_wins": "conquests", "battles_won": "victories", "misfortunes": "misfortunes", "executions": "executions",
	"max_prisoners": "prisoners at once", "favours": "titles and lands granted", "land_grants": "lands granted",
	"loyal_executed": "loyal servants executed", "pardons": "pardons", "secrets_uncovered": "secrets uncovered",
	"betrayals": "broken oaths", "houses_known": "foreign houses laid bare", "claimant_slain": "claimants slain",
	"buildings_built": "buildings raised", "feast_months": "months of feasting", "war_tax_months": "months of war tax",
	"starvation_months": "months of famine", "wealth_months": "months of great wealth", "stonework": "works in stone",
	"provinces_absorbed": "provinces united", "beloved_months": "months beloved", "hated_months": "months hated",
	"rival_capital_taken": "enemy capitals taken", "omens": "ill omens", "eerie": "uncanny encounters",
	"busy_months": "sleepless months", "reign_months": "months on the throne", "succession": "early successions",
	"emergencies": "emergencies", "kin_executed": "kin executed", "won_at_3to1": "victories at three to one",
	"starvation_deaths": "people starved", "famine_peak": "dead in a single famine",
}

static func _st(c: SimCampaign) -> Dictionary:
	if not c.s.has("epithets"):
		c.s["epithets"] = {"ledger": {}, "named": "", "earned_day": 0, "reason": "", "weights": {},
			"inherited": "", "inherited_from": ""}
		roll_weights(c)
	return c.s["epithets"]

## Per-campaign variety: each epithet gets a slight random weight.
static func roll_weights(c: SimCampaign) -> void:
	var w: Dictionary = {}
	for id: String in c.defs.ids("epithets"):
		w[id] = snappedf(c.rng.randf_range(0.8, 1.25), 0.001)
	(c.s["epithets"] as Dictionary)["weights"] = w

static func ledger(c: SimCampaign) -> Dictionary:
	return _st(c)["ledger"]

static func stat(c: SimCampaign, key: String) -> float:
	return float(ledger(c).get(key, 0.0))

static func bump(c: SimCampaign, key: String, n: float = 1.0) -> void:
	var l: Dictionary = ledger(c)
	l[key] = float(l.get(key, 0.0)) + n

static func set_max(c: SimCampaign, key: String, v: float) -> void:
	var l: Dictionary = ledger(c)
	l[key] = maxf(float(l.get(key, 0.0)), v)

static func set_stat(c: SimCampaign, key: String, v: float) -> void:
	ledger(c)[key] = v

static func is_named(c: SimCampaign) -> bool:
	return String(_st(c).get("named", "")) != ""

## Unclamped normalised standing: min over conditions of stat / threshold.
static func standing(c: SimCampaign, d: Dictionary) -> float:
	var conds: Array = d.get("when", [])
	if conds.is_empty():
		return float(d.get("baseline", 0.0))
	var p: float = 999.0
	for w: Variant in conds:
		var wd: Dictionary = w
		p = minf(p, stat(c, String(wd["stat"])) / maxf(0.001, float(wd["gte"])))
	return p

static func score(c: SimCampaign, d: Dictionary) -> float:
	var w: float = float((_st(c)["weights"] as Dictionary).get(String(d["id"]), 1.0))
	if String(d["id"]) == "stripling" and stat(c, "succession") <= 0.0:
		return 0.0
	return standing(c, d) * w

static func _deed_met(c: SimCampaign, d: Dictionary) -> bool:
	var deed: Array = d.get("deed", [])
	if deed.is_empty():
		return false
	for w: Variant in deed:
		var wd: Dictionary = w
		if stat(c, String(wd["stat"])) < float(wd["gte"]):
			return false
	return true

static func _ranked(c: SimCampaign) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for d: Dictionary in c.defs.table("epithets"):
		out.append({"id": String(d["id"]), "score": score(c, d)})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["score"]) > float(b["score"]))
	return out

# ------------------------------------------------------------------ naming
## Checks for a defining deed (any time). Monthly checks happen in tick_month.
static func check_deeds(c: SimCampaign) -> void:
	if is_named(c):
		return
	for d: Dictionary in c.defs.table("epithets"):
		if _deed_met(c, d):
			_name(c, String(d["id"]), true)
			return

static func _monthly_naming(c: SimCampaign) -> void:
	if is_named(c):
		return
	var months: int = int(stat(c, "reign_months"))
	if months < EARLIEST_MONTH:
		return
	var ranked: Array[Dictionary] = _ranked(c)
	if ranked.is_empty():
		return
	var best: Dictionary = ranked[0]
	var sc: float = float(best["score"])
	var p: float = 0.0
	if months >= LATEST_MONTH:
		p = 1.0
	elif months >= LIKELY_MONTH:
		p = 0.12 + clampf(sc - 0.8, 0.0, 1.0) * 0.4
	elif sc >= 1.3:
		p = 0.15
	if p > 0.0 and c.chance(p):
		_name(c, String(best["id"]), false)

static func _reason(c: SimCampaign, d: Dictionary, deed: bool) -> String:
	var conds: Array = d.get("deed" if deed else "when", [])
	if conds.is_empty():
		return String(d.get("flavor", ""))
	var key: String = String((conds[0] as Dictionary)["stat"])
	return "After %d %s." % [int(stat(c, key)), String(STAT_LABELS.get(key, key.replace("_", " ")))]

static func _name(c: SimCampaign, id: String, deed: bool) -> void:
	var st: Dictionary = _st(c)
	var d: Dictionary = c.defs.ref("epithets", id)
	st["named"] = id
	st["earned_day"] = c.day()
	st["by_deed"] = deed
	st["reason"] = _reason(c, d, deed)
	st["inherited"] = ""
	st["inherited_from"] = ""
	var rid: String = String((c.s["house"] as Dictionary)["ruler_id"])
	var ruler: Dictionary = c.ch(rid)
	ruler["epithet"] = String(d["name"])
	c.notify("The realm has named you %s." % String(d["name"]), "omen")
	SimDocket.chronicle(c, "Became known, for all time, as %s." % String(d["name"]))
	c.emit("epithet_earned", [rid, id, deed])
	c.emit("character_changed", [rid])

# ------------------------------------------------------------------ effects
static func active_def(c: SimCampaign) -> Dictionary:
	var id: String = String(_st(c).get("named", ""))
	return c.defs.ref("epithets", id) if id != "" else {}

## Active effect value (an inherited reputation counts half until the heir is named).
static func effect(c: SimCampaign, key: String) -> float:
	var d: Dictionary = active_def(c)
	if not d.is_empty():
		return float((d.get("effects", {}) as Dictionary).get(key, 0.0))
	var inh: String = String(_st(c).get("inherited_from", ""))
	if inh != "":
		return float((c.defs.ref("epithets", inh).get("effects", {}) as Dictionary).get(key, 0.0)) * 0.5
	return 0.0

static func effect_mult(c: SimCampaign, key: String) -> float:
	var d: Dictionary = active_def(c)
	if d.is_empty():
		return 1.0
	return float((d.get("effects", {}) as Dictionary).get(key, 1.0))

static func display_name(c: SimCampaign) -> String:
	var d: Dictionary = active_def(c)
	if not d.is_empty():
		return String(d["name"])
	return String(_st(c).get("inherited", ""))

# ------------------------------------------------------------------ views
static func current(c: SimCampaign) -> Dictionary:
	var d: Dictionary = active_def(c)
	if d.is_empty():
		return {}
	var st: Dictionary = _st(c)
	return {"id": String(d["id"]), "name": String(d["name"]), "flavor": String(d.get("flavor", "")),
		"effect_text": String(d.get("effect_text", "")), "earned_day": int(st.get("earned_day", 0)),
		"reason": String(st.get("reason", "")), "forced": bool(st.get("by_deed", false)),
		"tone": "shame" if SHAME.has(String(d["id"])) else "glory"}

## What the realm is starting to call you (2-3 whispers). Empty once named.
static func whispers(c: SimCampaign) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if is_named(c):
		return out
	for r: Dictionary in _ranked(c):
		if out.size() >= 3:
			break
		var d: Dictionary = c.defs.ref("epithets", String(r["id"]))
		if float(r["score"]) < 0.3 or String(d.get("hint", "")) == "":
			continue
		out.append({"id": String(d["id"]), "name": String(d["name"]), "hint": String(d["hint"]), "text": String(d["hint"]),
			"progress": snappedf(clampf(float(r["score"]), 0.0, 1.0), 0.01)})
	return out

# ------------------------------------------------------------------ monthly
static func tick_month(c: SimCampaign) -> void:
	bump(c, "reign_months")
	var stt: Dictionary = c.s["stats"]
	var battles: int = int(stt.get("battles_won", 0)) + int(stt.get("battles_lost", 0))
	if battles == int(stat(c, "_battles_seen")):
		bump(c, "peace_months")
	else:
		set_stat(c, "peace_months", 0.0)
	set_stat(c, "_battles_seen", float(battles))
	if c.edict_active("feast_day") or c.res("fun") >= 85.0:
		bump(c, "feast_months")
	if c.edict_active("war_tax"):
		bump(c, "war_tax_months")
	if c.edict_active("merchant_charter") or c.res("gold") >= 1500.0:
		bump(c, "wealth_months")
	if c.approval("commoners") >= 80.0:
		bump(c, "beloved_months")
	if c.avg_approval() < 25.0:
		bump(c, "hated_months")
	var prisoners: int = 0
	for cid: String in c.char_ids():
		if String(c.ch(cid)["status"]) == "dungeon":
			prisoners += 1
	set_max(c, "max_prisoners", float(prisoners))
	var known: int = 0
	for h: Dictionary in c.defs.table("houses"):
		if String(h["id"]) != "player" and SimIntel.house_level(c, String(h["id"])) >= 3:
			known += 1
	set_max(c, "houses_known", float(known))
	if stat(c, "_hearings_this_month") >= 3.0:
		bump(c, "busy_months")
	set_stat(c, "_hearings_this_month", 0.0)
	_apply_effects(c)
	check_deeds(c)
	_monthly_naming(c)

static func _apply_effects(c: SimCampaign) -> void:
	var d: Dictionary = active_def(c)
	var fx: Dictionary = d.get("effects", {})
	var scale: float = 1.0
	if d.is_empty():
		var inh: String = String(_st(c).get("inherited_from", ""))
		if inh == "":
			return
		fx = c.defs.ref("epithets", inh).get("effects", {})
		scale = 0.5
	var mf: Dictionary = fx.get("monthly_factions", {})
	for fid: String in mf:
		c.faction_add(fid, float(mf[fid]) * scale)
	var mr: Dictionary = fx.get("monthly_resources", {})
	for r: String in mr:
		c.add_res(r, float(mr[r]) * scale)
	var cl: float = float(fx.get("council_loyalty", 0.0)) * scale
	if cl != 0.0:
		for seat: String in SimCampaign.SEATS:
			var hid: String = c.seat_holder(seat)
			if hid != "":
				c.change_loyalty(hid, cl)
	var ra: float = float(fx.get("rival_aggression", 0.0)) * scale
	if ra != 0.0:
		var r: Dictionary = c.rival()
		r["aggression"] = clampf(float(r["aggression"]) + ra, 0.0, 100.0)

## The heir starts unnamed with a fresh ledger, under the shadow of a famous parent.
static func on_succession(c: SimCampaign) -> void:
	var st: Dictionary = _st(c)
	var prev: Dictionary = active_def(c)
	var battles_seen: float = stat(c, "_battles_seen")
	st["named"] = ""
	st["earned_day"] = 0
	st["reason"] = ""
	st["inherited"] = ""
	st["inherited_from"] = ""
	st["ledger"] = {"succession": 1.0, "_battles_seen": battles_seen}
	roll_weights(c)
	if not prev.is_empty() and prev.has("heir_name"):
		var heir: Dictionary = c.ch(String((c.s["house"] as Dictionary)["ruler_id"]))
		var female: bool = String(heir.get("name", "")).begins_with("Lady")
		st["inherited"] = String(prev["heir_name"]).replace("Child", "Daughter" if female else "Son")
		st["inherited_from"] = String(prev["id"])

# ------------------------------------------------------------------ NPCs
static func give_npc(c: SimCampaign, cid: String, npc_id: String) -> void:
	var ch: Dictionary = c.ch(cid)
	if ch.is_empty() or String(ch.get("epithet", "")) != "":
		return
	for n: Variant in c.defs.doc_ref("epithets").get("npc", []):
		var nd: Dictionary = n
		if String(nd["id"]) == npc_id:
			ch["epithet"] = String(nd["name"])
			c.emit("epithet_earned", [cid, npc_id, false])
			c.emit("character_changed", [cid])
			return
