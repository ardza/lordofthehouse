class_name SimTutorial
extends RefCounted
## The guided tutorial's practice realm. A normal campaign with a fixed seed
## and a few safety rails, so nothing can go wrong before the player has
## learned how to deal with it:
##   - no opening crisis, generous stores, Royal Wit full
##   - Morcant's AI sleeps (no marches, no absorbing provinces)
##   - letters only arrive when the tutorial sends them
##   - battles fought here are weighted heavily in the player's favour
## All of it hangs off c.s["tutorial"]; normal campaigns never have that key.

const SEED: int = 1066
const HOUSE_NAME: String = "House Ardane"
const RAIDER_GENERAL: Dictionary = {"id": "", "name": "Captain Wat Harle", "doctrine": "brawler", "skill": 0.15}
const RAIDER_TROOPS: Dictionary = {"levy_spear": 14, "archers": 4}

static func active(c: SimCampaign) -> bool:
	return c.active() and c.s.has("tutorial")

static func new_campaign(c: SimCampaign) -> void:
	var sigil: Dictionary = {"emblem": "stag", "primary": Color("#2f4f8a"), "secondary": Color("#d8c48a")}
	SimSetup.new_campaign(c, HOUSE_NAME, sigil, "coin_charter", SEED)
	c.s["tutorial"] = {"raiders": "", "letters": 0}
	# No opening crisis: undo its plot, drop its toasts.
	var cr: Dictionary = c.s["crisis"]
	var claimant: String = String(cr.get("claimant", ""))
	if claimant != "" and not c.ch(claimant).is_empty():
		c.ch(claimant)["plot"] = {"active": false, "progress": 0.0, "kind": "", "known": false}
		c.ch(claimant)["ambition"] = 40.0
	c.s["crisis"] = {}
	var p: Dictionary = c.prov("greywood")
	if not p.is_empty():
		p["bandits"] = false
	var keep: Array[Dictionary] = []
	for e: Dictionary in c.events:
		if String(e["sig"]) in ["notify", "tutorial_hint"]:
			continue
		keep.append(e)
	c.events = keep
	stock(c)
	(c.s["res"] as Dictionary)["order"] = 70.0
	# Morcant stays home; letters wait for the tutorial.
	var r: Dictionary = c.rival()
	r["aggression"] = 0.0
	r["truce_until"] = 100000
	(SimDocket.st(c))["next_day"] = 100000
	SimDocket.add_wit(c, 3.0)
	c.emit("resources_changed")

## Tops up the stores so every building in the tutorial is affordable.
static func stock(c: SimCampaign) -> void:
	var res: Dictionary = c.s["res"]
	var floor_v: Dictionary = {"food": 400.0, "lumber": 500.0, "stone": 300.0, "gold": 800.0, "iron": 80.0, "fun": 60.0}
	for k: String in floor_v:
		res[k] = maxf(float(res.get(k, 0.0)), float(floor_v[k]))
	c.emit("resources_changed")

## A sealed letter for the Hall chapter. Returns its docket id.
static func send_letter(c: SimCampaign, pid: String) -> String:
	for it: Variant in SimDocket.st(c)["docket"]:
		var itd: Dictionary = it
		if String(itd["petition_id"]) == pid and String(itd["status"]) != "en_route":
			return String(itd["id"])
	SimDocket.add_wit(c, 3.0)
	var t: Dictionary = c.s["tutorial"]
	t["letters"] = int(t.get("letters", 0)) + 1
	return SimDocket.add_letter(c, pid)

## A small, slow raiding party a few days from the capital, marching on it.
## Whatever the player does, it ends in a battle within a couple of weeks:
## either their host meets it on the road, or it reaches the capital.
static func send_raiders(c: SimCampaign) -> String:
	var t: Dictionary = c.s["tutorial"]
	var existing: String = String(t.get("raiders", ""))
	if existing != "" and not SimArmies.get_army(c, existing).is_empty():
		return existing
	# Start on a foreign parcel about three days out, so the raiders arrive in
	# four or five (they loot as they go) whatever this seed's map looks like.
	var best: String = ""
	var best_d: float = INF
	for parcel: String in SimLand.parcel_ids(c):
		var prov: String = String(SimLand.pdef(c, parcel).get("province_id", ""))
		if c.prov(prov).is_empty() or String(c.prov(prov).get("owner", "")) == "player":
			continue
		var d: float = SimRoads.days_between(c, "capital", parcel)
		var score: float = absf(d - 3.0)
		if score < best_d:
			best_d = score
			best = parcel
	if best == "":
		return ""
	var best_prov: String = String(SimLand.pdef(c, best).get("province_id", ""))
	var rec: Dictionary = SimArmies._new(c, "rival", RAIDER_GENERAL, RAIDER_TROOPS, best, "capital", "attack")
	rec["name"] = "Morcant Raiders"
	rec["seen"] = true
	rec["warned"] = true
	rec["always_seen"] = true   # the tutorial points at them on the map
	# Slow: they loot as they go. The player has time to answer.
	rec["speed"] = snappedf(float(rec["speed"]) * 0.7, 0.01)
	t["raiders"] = String(rec["id"])
	c.emit("army_changed", [String(rec["id"])])
	c.notify("Raiders under Morcant colours were seen in %s." % String(c.defs.ref("provinces", best_prov).get("name", best_prov)), "bad")
	return String(rec["id"])

## A battle right now against the raiders (resuming the battle chapter).
static func battle_setup(c: SimCampaign) -> Dictionary:
	var aid: String = send_raiders(c)
	var a: Dictionary = SimArmies.get_army(c, aid)
	var opts: Dictionary = {"enemy_troops": RAIDER_TROOPS.duplicate(), "enemy_general": RAIDER_GENERAL.duplicate(), "kind": "field"}
	if not a.is_empty():
		opts["enemy_army_id"] = aid
		a["state"] = "besieging"
	var prov: String = "capital"
	if not a.is_empty():
		prov = String(SimLand.pdef(c, SimRoads.node_now(a)).get("province_id", "capital"))
	return SimWar.make_setup(c, prov, false, opts)

## Every battle in the practice realm is an easy one: the enemy starts
## shaken and breaks early (but not at first sight: there is a fight to watch). Called by Game before battle_requested is sent.
static func adjust_setup(c: SimCampaign, setup: Dictionary) -> void:
	if not active(c) or setup.is_empty():
		return
	setup["tutorial"] = true
	var e: Dictionary = setup.get("enemy", {})
	e["morale_mod"] = -0.35
	e["rout_mod"] = 0.3
	var g: Dictionary = e.get("general", {})
	if not g.is_empty():
		g["skill"] = minf(float(g.get("skill", 0.5)), 0.2)
	var pl: Dictionary = setup.get("player", {})
	pl["morale_mod"] = maxf(float(pl.get("morale_mod", 0.0)), 0.2)
