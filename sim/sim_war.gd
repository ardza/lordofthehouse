class_name SimWar
extends RefCounted
## Battle setup/result bridge (docs/ARCHITECTURE.md §6) and a quick
## auto-resolver used when no live battle is fought (tests, background wars).

const MIN_UNITS: int = 40
const MAX_UNITS: int = 80
const TROOP_ORDER: Array[String] = ["levy_spear", "men_at_arms", "archers", "knights"]

static func location_name(c: SimCampaign, pid: String) -> String:
	if pid == "capital":
		return "The Walls of %s" % String((c.s["house"] as Dictionary)["name"]).trim_prefix("House ")
	if pid == "rival_capital":
		return "The Gates of %s" % String(c.rival()["seat"])
	var sites: Array = c.defs.ref("provinces", pid).get("battle_sites", [])
	if sites.is_empty():
		return String(c.defs.ref("provinces", pid).get("name", "the field"))
	return String(c.pick(sites))

## Scales an army dict to the [MIN, MAX] band. Returns {"sent": {...}, "pad": int}.
static func field(army: Dictionary) -> Dictionary:
	var total: int = 0
	for t: String in army:
		total += int(army[t])
	var sent: Dictionary = {}
	if total > MAX_UNITS:
		var f: float = float(MAX_UNITS) / float(total)
		var used: int = 0
		for t: String in TROOP_ORDER:
			if army.has(t):
				var n: int = int(floor(float(army[t]) * f))
				sent[t] = n
				used += n
		total = used
	else:
		for t: String in TROOP_ORDER:
			if int(army.get(t, 0)) > 0:
				sent[t] = int(army[t])
	var pad: int = maxi(0, MIN_UNITS - total)
	return {"sent": sent, "pad": pad}

static func _army_list(sent: Dictionary, pad: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for t: String in TROOP_ORDER:
		var n: int = int(sent.get(t, 0)) + (pad if t == "levy_spear" else 0)
		if n > 0:
			out.append({"troop_id": t, "count": n})
	return out

static func _troop_models(c: SimCampaign, house_id: String) -> Dictionary:
	var out: Dictionary = {}
	var over: Dictionary = {}
	for h: Dictionary in c.defs.table("houses"):
		if String(h["id"]) == house_id:
			over = h.get("troop_models", {})
	for t: String in TROOP_ORDER:
		out[t] = String(over.get(t, c.defs.ref("troops", t).get("model", "knight")))
	return out

static func _colors(primary: String, secondary: String) -> Dictionary:
	return {"primary": Color(primary), "secondary": Color(secondary)}

## Player general: assigned field general, else Marshal, else any free general, else the ruler.
static func player_general(c: SimCampaign) -> Dictionary:
	var cands: Array[String] = [String(c.s.get("field_general", "")), c.seat_holder("marshal")]
	for id: String in c.char_ids():
		var ch: Dictionary = c.ch(id)
		if String(ch["role"]) == "general" and String(ch["side"]) == "player":
			cands.append(id)
	cands.append(String((c.s["house"] as Dictionary)["ruler_id"]))
	for id: String in cands:
		var ch: Dictionary = c.ch(id)
		if not ch.is_empty() and String(ch["status"]) == "free" and String(ch["side"]) == "player":
			var doc: String = String(ch.get("doctrine", ""))
			if doc == "":
				doc = "ridge_holder"
			var sk: float = float(ch["skill"])
			for t: Variant in ch["traits"]:
				sk += float(c.defs.ref("traits", String(t)).get("skill_mod", 0.0))
			return {"id": id, "name": String(ch["name"]), "doctrine": doc, "skill": clampf(sk, 0.1, 1.0)}
	return {"id": "", "name": "A Sergeant", "doctrine": "ridge_holder", "skill": 0.3}

static func rival_general(c: SimCampaign) -> Dictionary:
	var cands: Array[String] = [String(c.rival().get("general_id", ""))]
	for id: String in c.char_ids():
		var ch: Dictionary = c.ch(id)
		if String(ch["side"]) == "rival" and String(ch["role"]) in ["general", "rival_lord"]:
			cands.append(id)
	for id: String in cands:
		var ch: Dictionary = c.ch(id)
		if not ch.is_empty() and String(ch["status"]) == "free" and String(ch["side"]) == "rival":
			return {"id": id, "name": String(ch["name"]), "doctrine": String(ch["doctrine"]) if String(ch["doctrine"]) != "" else "brawler", "skill": float(ch["skill"])}
	return {"id": "", "name": "A Morcant Captain", "doctrine": "brawler", "skill": 0.4}

const DESERTION: float = 0.3

## opts (all optional, used by map armies): player_troops, player_general_id,
## army_id, enemy_troops, enemy_general, enemy_army_id, enemy_source,
## enemy_house_name, enemy_colors, kind ("field"|"rebellion"), fief_id,
## player_fatigue / enemy_fatigue (0..1, lowers morale).
static func make_setup(c: SimCampaign, pid: String, player_attacking: bool, opts: Dictionary = {}) -> Dictionary:
	var kind: String = "province"
	if pid == "capital" or pid == "rival_capital":
		kind = pid
	elif c.prov(pid).is_empty():
		return {}
	if opts.has("kind"):
		kind = String(opts["kind"])
	var h: Dictionary = c.s["house"]
	var sig: Dictionary = h["sigil"]
	var pf: Dictionary = field(opts.get("player_troops", c.s["army"]))
	var pad: int = int(pf["pad"])
	var modifiers: Array[String] = []
	# Defending an absorbed province: its garrison fights with you.
	if kind == "province" and not player_attacking:
		var p: Dictionary = c.prov(pid)
		if String(p["owner"]) == "player" or int(p.get("protected_until", 0)) > c.day():
			pad += 10
			modifiers.append("garrison")
	if kind == "capital":
		pad += 10 + mini(10, c.building_count("wall"))
		modifiers.append("walls" if c.has_building("wall") else "no_walls")
	var player_total: int = int(pad)
	for t: String in pf["sent"]:
		player_total += int((pf["sent"] as Dictionary)[t])
	if player_total > MAX_UNITS:
		pad = maxi(0, pad - (player_total - MAX_UNITS))
	# Enemy side
	var enemy_house: String = "independent"
	var enemy_name: String = ""
	var enemy_cols: Dictionary = {}
	var enemy_general: Dictionary = {}
	var enemy_army: Dictionary = {}
	var enemy_source: String = "garrison"
	var owner: String = "rival" if kind != "province" else String(c.prov(pid)["owner"])
	if opts.has("enemy_troops"):
		enemy_source = String(opts.get("enemy_source", "rival"))
		enemy_army = (opts["enemy_troops"] as Dictionary).duplicate()
		enemy_general = (opts.get("enemy_general", rival_general(c)) as Dictionary).duplicate()
		if enemy_source == "rival":
			enemy_house = String(c.rival()["id"])
			enemy_name = String(c.rival()["name"])
			var rc0: Dictionary = c.rival()["colors"]
			enemy_cols = _colors(String(rc0["primary"]), String(rc0["secondary"]))
		else:
			enemy_name = String(opts.get("enemy_house_name", "Rebels"))
			var ec: Dictionary = opts.get("enemy_colors", {})
			enemy_cols = _colors(String(ec.get("primary", "#555555")), String(ec.get("secondary", "#dddddd")))
	elif kind != "province" or owner == "rival" or not player_attacking:
		enemy_source = "rival"
		enemy_house = String(c.rival()["id"])
		enemy_name = String(c.rival()["name"])
		var rc: Dictionary = c.rival()["colors"]
		enemy_cols = _colors(String(rc["primary"]), String(rc["secondary"]))
		enemy_general = rival_general(c)
		enemy_army = (c.rival()["army"] as Dictionary).duplicate()
	else:
		var pd: Dictionary = c.defs.ref("provinces", pid)
		var cap: Dictionary = pd.get("captain", {})
		enemy_name = String(pd.get("name", pid))
		enemy_cols = _colors("#6b6b6b", "#e8e2d0")
		enemy_general = {"id": "captain_" + pid, "name": String(cap.get("name", "A Provincial Captain")),
			"doctrine": String(cap.get("doctrine", "ridge_holder")), "skill": float(cap.get("skill", 0.5))}
		var g: int = int(c.prov(pid)["garrison"])
		var mix: Dictionary = pd.get("garrison_mix", {"levy_spear": 1.0})
		var used: int = 0
		for t: String in mix:
			var n: int = int(floor(float(g) * float(mix[t])))
			enemy_army[t] = n
			used += n
		enemy_army["levy_spear"] = int(enemy_army.get("levy_spear", 0)) + (g - used)
		if bool(c.prov(pid).get("bandits", false)):
			enemy_name = "Red Robin's Outlaws"
			enemy_general = {"id": "bandit_lord", "name": "Red Robin", "doctrine": "tactician", "skill": 0.55}
	var ef: Dictionary = field(enemy_army)
	if kind == "rival_capital":
		var esum: int = 0
		for t: String in ef["sent"]:
			esum += int((ef["sent"] as Dictionary)[t])
		ef["pad"] = mini(int(ef["pad"]) + 15, MAX_UNITS - esum)
	var gates: String = String((c.s["flags"] as Dictionary).get("traitor_gates", ""))
	var traitor: bool = false
	if kind == "capital":
		if gates != "" or c.res("order") < 20.0 or c.approval("commoners") < 15.0:
			traitor = true
			modifiers.append("traitor_gates")
			pad = maxi(0, pad - 10)
	var day: int = c.day()
	var bc: int = int(c.s.get("battle_count", 0)) + 1
	c.s["battle_count"] = bc
	var pgen: Dictionary = player_general(c) if String(opts.get("player_general_id", "")) == "" else SimArmies.general_dict(c, String(opts["player_general_id"]))
	var setup: Dictionary = {
		"id": "battle_%d_%d" % [day, bc],
		"location_name": location_name(c, pid),
		"province_id": pid,
		"terrain_seed": c.ri(1, 999999),
		"player_attacking": player_attacking,
		"player": {
			"house_name": String(h["name"]),
			"colors": _colors(String(sig["primary"]), String(sig["secondary"])),
			"general": pgen,
			"army": _army_list(pf["sent"], pad),
			"troop_models": _troop_models(c, "player"),
		},
		"enemy": {
			"house_name": enemy_name,
			"colors": enemy_cols,
			"general": enemy_general,
			"army": _army_list(ef["sent"], int(ef["pad"])),
			"troop_models": _troop_models(c, enemy_house),
		},
		"kind": kind,
		"army_id": String(opts.get("army_id", "")),
		"enemy_army_id": String(opts.get("enemy_army_id", "")),
		"fief_id": String(opts.get("fief_id", "")),
		"modifiers": modifiers,
		"traitor_gates": traitor,
	}
	# Reputation: an earned name steadies your men or unnerves theirs.
	# morale_mod: fraction added to starting morale; rout_mod: fraction added to rout threshold.
	# Long marches on short supply tell on the men.
	(setup["player"] as Dictionary)["morale_mod"] = SimEpithets.effect(c, "morale_player") - 0.15 * float(opts.get("player_fatigue", 0.0))
	(setup["enemy"] as Dictionary)["morale_mod"] = -SimEpithets.effect(c, "morale_enemy") - 0.15 * float(opts.get("enemy_fatigue", 0.0))
	(setup["enemy"] as Dictionary)["rout_mod"] = SimEpithets.effect(c, "rout_enemy")
	var ppow: float = _strength(c, setup["player"])
	var epow: float = _strength(c, setup["enemy"])
	c.s["pending_battle"] = {
		"id": String(setup["id"]), "province_id": pid, "kind": kind, "player_attacking": player_attacking,
		"sent": (pf["sent"] as Dictionary).duplicate(), "militia": pad,
		"enemy_sent": (ef["sent"] as Dictionary).duplicate(), "enemy_source": enemy_source,
		"general_id": String(pgen["id"]), "enemy_general_id": String(enemy_general.get("id", "")), "day": day,
		"army_id": String(opts.get("army_id", "")), "enemy_army_id": String(opts.get("enemy_army_id", "")),
		"fief_id": String(opts.get("fief_id", "")),
		"player_power": snappedf(ppow, 0.01), "enemy_power": snappedf(epow, 0.01),
	}
	if traitor:
		var tn: String = String(c.ch(gates).get("name", "A hungry guard"))
		c.notify("Treachery! %s has opened a postern gate." % tn, "bad")
		c.emit("rival_action", ["A traitor opened the gates of the capital."])
		(c.s["flags"] as Dictionary)["traitor_gates"] = ""
	c.hint("dispatch_general")
	return setup

static func _strength(c: SimCampaign, side: Dictionary) -> float:
	var total: float = 0.0
	for e: Variant in side.get("army", []):
		var ed: Dictionary = e
		var td: Dictionary = c.defs.ref("troops", String(ed["troop_id"]))
		total += float(ed["count"]) * (float(td.get("attack", 10)) + float(td.get("defense", 10))) * float(td.get("hp", 100)) / 100.0
	var g: Dictionary = side.get("general", {})
	return total * (0.8 + float(g.get("skill", 0.5)) * 0.4)

## Resolves a battle without the 3D scene. Deterministic given the campaign RNG.
static func quick_resolve(c: SimCampaign, setup: Dictionary) -> Dictionary:
	var ps: float = _strength(c, setup["player"]) * c.rng.randf_range(0.85, 1.15)
	var es: float = _strength(c, setup["enemy"]) * c.rng.randf_range(0.85, 1.15)
	if not bool(setup.get("player_attacking", true)):
		ps *= 1.1
	else:
		es *= 1.1
	if bool(setup.get("traitor_gates", false)):
		ps *= 0.8
	var pside: Dictionary = setup["player"]
	var eside: Dictionary = setup["enemy"]
	ps *= 1.0 + float(pside.get("morale_mod", 0.0))
	es *= 1.0 + float(eside.get("morale_mod", 0.0)) - float(eside.get("rout_mod", 0.0)) * 0.5
	var player_won: bool = ps >= es
	var pl: Dictionary = {}
	var el: Dictionary = {}
	for e: Variant in (setup["player"] as Dictionary)["army"]:
		var ed: Dictionary = e
		var f: float = c.rng.randf_range(0.1, 0.3) if player_won else c.rng.randf_range(0.35, 0.6)
		pl[String(ed["troop_id"])] = int(round(float(ed["count"]) * f))
	for e: Variant in (setup["enemy"] as Dictionary)["army"]:
		var ed: Dictionary = e
		var f: float = c.rng.randf_range(0.35, 0.6) if player_won else c.rng.randf_range(0.1, 0.3)
		el[String(ed["troop_id"])] = int(round(float(ed["count"]) * f))
	var loc: String = String(setup.get("location_name", "the field"))
	return {
		"battle_id": String(setup.get("id", "")),
		"province_id": String(setup.get("province_id", "")),
		"winner": "player" if player_won else "enemy",
		"player_losses": pl,
		"enemy_losses": el,
		"player_general_fell": (not player_won) and c.chance(0.1),
		"enemy_general_fell": player_won and c.chance(0.1),
		"summary_lines": ["The field at %s is ours." % loc if player_won else "We were broken at %s." % loc],
		"includes_deserters": true,
	}

static func apply_result(c: SimCampaign, result: Dictionary) -> void:
	var pb: Dictionary = c.s.get("pending_battle", {})
	var pid: String = String(result.get("province_id", pb.get("province_id", "")))
	if pb.is_empty():
		pb = {"province_id": pid, "kind": pid if pid in ["capital", "rival_capital"] else "province",
			"player_attacking": true, "sent": (c.s["army"] as Dictionary).duplicate(), "militia": 0,
			"enemy_sent": {}, "enemy_source": "rival", "general_id": c.seat_holder("marshal"), "enemy_general_id": ""}
	c.s["pending_battle"] = {}
	var kind: String = String(pb.get("kind", "province"))
	var attacking: bool = bool(pb.get("player_attacking", true))
	var won: bool = String(result.get("winner", "enemy")) == "player"
	var stats: Dictionary = c.s["stats"]
	stats["battles_won" if won else "battles_lost"] = int(stats.get("battles_won" if won else "battles_lost", 0)) + 1
	if String(pb.get("enemy_source", "")) == "rival":
		stats["last_rival_battle_day"] = c.day()
	# --- Player losses: regulars from the army, militia from the townsfolk.
	var sent: Dictionary = pb.get("sent", {})
	var militia: int = int(pb.get("militia", 0))
	var lost_regular: int = 0
	var lost_militia: int = 0
	var pl: Dictionary = result.get("player_losses", {})
	for t: Variant in pl:
		var tid: String = String(t)
		var n: int = maxi(0, int(pl[t]))
		var reg: int = int(sent.get(tid, 0))
		var mil: int = militia if tid == "levy_spear" else 0
		var reg_loss: int = n
		var mil_loss: int = 0
		if mil > 0 and reg + mil > 0:
			mil_loss = mini(mil, int(round(float(n) * float(mil) / float(reg + mil))))
			reg_loss = n - mil_loss
		if String(pb.get("army_id", "")) != "":
			reg_loss = SimArmies.take_losses(c, String(pb["army_id"]), tid, reg_loss + mil_loss)
			mil_loss = 0
		else:
			reg_loss = mini(reg_loss, c.army_count(tid))
			c.add_troops(tid, -reg_loss)
		lost_regular += reg_loss
		lost_militia += mil_loss
	if lost_militia > 0:
		c.add_civilians(-float(lost_militia))
	# --- Deserters: the battle reports the dead only. Of the losing side's
	# survivors who routed and escaped, ~30% never return to the colours.
	# Uses result.player_fled/enemy_fled ({troop: n}) when given, else assumes
	# every survivor of the beaten side ran.
	var deserters: int = 0
	var enemy_deserters: Dictionary = {}
	if not bool(result.get("includes_deserters", false)):
		var lose_key: String = "enemy" if won else "player"
		var fled: Dictionary = result.get(lose_key + "_fled", {})
		var sent_side: Dictionary = pb.get("enemy_sent", {}) if won else sent
		var dead_side: Dictionary = result.get(lose_key + "_losses", {})
		for t: Variant in sent_side:
			var tid: String = String(t)
			var escaped: int = int(fled.get(tid, maxi(0, int(sent_side[t]) - int(dead_side.get(tid, 0)))))
			var d: int = int(round(float(escaped) * DESERTION))
			if d <= 0:
				continue
			if won:
				enemy_deserters[tid] = d
			elif String(pb.get("army_id", "")) != "":
				deserters += SimArmies.take_losses(c, String(pb["army_id"]), tid, d)
			else:
				d = mini(d, c.army_count(tid))
				c.add_troops(tid, -d)
				deserters += d
	# --- Enemy losses
	var el: Dictionary = result.get("enemy_losses", {})
	var enemy_lost: int = 0
	for t: Variant in el:
		var n: int = maxi(0, int(el[t]))
		enemy_lost += n
		if String(pb.get("enemy_army_id", "")) != "":
			SimArmies.take_losses(c, String(pb["enemy_army_id"]), String(t), n)
		elif String(pb.get("enemy_source", "rival")) == "rival":
			c.add_troops_rival(String(t), -mini(n, int((pb.get("enemy_sent", {}) as Dictionary).get(String(t), n))))
	for t: String in enemy_deserters:
		if String(pb.get("enemy_army_id", "")) != "":
			SimArmies.take_losses(c, String(pb["enemy_army_id"]), t, int(enemy_deserters[t]))
		elif String(pb.get("enemy_source", "rival")) == "rival":
			c.add_troops_rival(t, -int(enemy_deserters[t]))
		else:
			enemy_lost += int(enemy_deserters[t])
	if String(pb.get("enemy_source", "")) == "garrison" and c.prov(pid).size() > 0:
		var p: Dictionary = c.prov(pid)
		p["garrison"] = maxi(10, int(p["garrison"]) - enemy_lost)
	_reputation(c, pb, result, won, kind, attacking, lost_regular + lost_militia + deserters, enemy_lost)
	# --- Generals
	var gid: String = String(pb.get("general_id", ""))
	if bool(result.get("player_general_fell", false)) and gid != "":
		var g: Dictionary = c.ch(gid)
		if not g.is_empty() and String(g["status"]) == "free":
			if String(g["role"]) == "ruler":
				SimCourt.ruler_dies(c, "You fell in the press at %s." % SimWar.location_name(c, pid))
			else:
				SimEpithets.give_npc(c, gid, "the_fallen")
				g["status"] = "dead"
				c.clear_seat_of(gid)
				SimCourt._revoke_land(c, gid)
				c.faction_add("army", -5.0, "Army mourns %s." % String(g["name"]), true)
				c.notify("%s fell on the field." % String(g["name"]), "bad")
				for f: Variant in g["friends"]:
					c.change_loyalty(String(f), -5.0)
				c.emit("character_changed", [gid])
	var egid: String = String(pb.get("enemy_general_id", ""))
	if not c.ch(egid).is_empty() and String(c.ch(egid)["status"]) == "free":
		var eg: Dictionary = c.ch(egid)
		if bool(result.get("enemy_general_fell", false)):
			eg["status"] = "dead"
			if String(c.rival()["general_id"]) == egid:
				c.rival()["general_id"] = ""
			c.notify("%s is slain." % String(eg["name"]), "good")
			c.emit("character_changed", [egid])
		elif won and c.chance(0.35):
			eg["status"] = "dungeon"
			c.notify("%s is taken alive. A valuable guest." % String(eg["name"]), "good")
			c.emit("character_changed", [egid])
	# --- Outcome
	match kind:
		"capital":
			if won:
				c.faction_add("army", 12.0, "Army: 'The walls held!'", true)
				for fid: String in SimCampaign.FACTION_IDS:
					c.faction_add(fid, 3.0)
				var r: Dictionary = c.rival()
				r["aggression"] = clampf(float(r["aggression"]) - 25.0, 0.0, 100.0)
				r["capital_threat"] = false
				c.notify("The siege is broken. %s limps home." % String(r["name"]), "good")
			else:
				c.set_game_over("capital_fallen", "%s storms your capital.\nYour banners burn on the walls of your own keep." % String(c.rival()["name"]))
		"rival_capital":
			if won:
				c.rival()["defeated"] = true
				c.rival()["aggression"] = 0.0
				(c.s["flags"] as Dictionary)["victory"] = true
				for p_id: String in c.province_ids():
					var p: Dictionary = c.prov(p_id)
					if String(p["owner"]) == "rival":
						p["owner"] = "independent"
						p["absorbed"] = false
						p["rival_loyalty"] = 0.0
						c.emit("province_changed", [p_id])
				c.faction_add("army", 15.0, "Army: 'Blackmere has fallen!'", true)
				c.faction_add("nobles", 10.0, "Nobles hurry to swear anew.", true)
				c.notify("Blackmere falls. The ravens leave their tower.", "good")
				c.emit("rival_action", ["%s is broken." % String(c.rival()["name"])])
			else:
				c.faction_add("army", -10.0, "Army: 'We bled on their walls for nothing.'", true)
				c.notify("The assault on Blackmere has failed.", "bad")
		"rebellion":
			SimLand.rebellion_result(c, String(pb.get("fief_id", "")), won)
		"field":
			var r2: Dictionary = c.rival()
			r2["aggression"] = clampf(float(r2["aggression"]) + (-8.0 if won else 4.0), 0.0, 100.0)
			c.faction_add("army", 5.0 if won else -4.0)
		_:
			_province_outcome(c, pid, attacking, won)
	SimArmies.after_battle(c, pb, won)
	c.add_res("order", 5.0 if won else -5.0)
	for line: Variant in (result.get("summary_lines", []) as Array).slice(0, 2):
		c.notify(String(line), "good" if won else "bad")
	if lost_regular + lost_militia > 0:
		c.notify("%d of our men will not come home." % (lost_regular + lost_militia), "info")
	if deserters > 0:
		c.notify("%d more slipped away in the rout and did not come back." % deserters, "bad")
	SimEpithets.check_deeds(c)
	SimCodex.update_lore(c)
	c.emit("resources_changed")
	c.emit("factions_changed")
	c.emit("council_changed")

## Reputation ledger and NPC names from a battle.
static func _reputation(c: SimCampaign, pb: Dictionary, result: Dictionary, won: bool, kind: String,
		attacking: bool, player_lost: int, enemy_lost: int) -> void:
	var pp: float = float(pb.get("player_power", 0.0))
	var ep: float = float(pb.get("enemy_power", 0.0))
	var loc: String = location_name(c, String(pb.get("province_id", "")))
	var gid: String = String(pb.get("general_id", ""))
	var ruler_led: bool = gid != "" and gid == String((c.s["house"] as Dictionary)["ruler_id"])
	var sent_n: int = int(pb.get("militia", 0))
	for t: Variant in pb.get("sent", {}):
		sent_n += int((pb["sent"] as Dictionary)[t])
	var enemy_n: int = 0
	for t: Variant in pb.get("enemy_sent", {}):
		enemy_n += int((pb["enemy_sent"] as Dictionary)[t])
	if won:
		SimEpithets.bump(c, "battles_won")
		SimEpithets.bump(c, "attack_wins" if attacking else "defensive_wins")
		if ruler_led:
			SimEpithets.bump(c, "ruler_led_wins")
		if pp > 0.0 and ep >= pp * 1.5:
			SimEpithets.bump(c, "won_at_odds")
			SimDocket.chronicle(c, "Won at %s against heavy odds." % loc)
		if pp > 0.0 and ep >= pp * 3.0:
			SimEpithets.bump(c, "won_at_3to1")
		if enemy_n > 0 and float(enemy_lost) >= float(enemy_n) * 0.5:
			SimEpithets.bump(c, "butchery")
		if kind == "capital":
			SimEpithets.bump(c, "sieges_survived")
			SimDocket.chronicle(c, "Held the capital against %s." % String(c.rival()["name"]))
		elif kind == "rival_capital":
			SimEpithets.bump(c, "rival_capital_taken")
			SimDocket.chronicle(c, "Took Blackmere. The ravens left their tower.")
		var g: Dictionary = c.ch(gid)
		if not g.is_empty() and not ruler_led:
			g["wins"] = int(g.get("wins", 0)) + 1
			if int(g["wins"]) >= 3:
				SimEpithets.give_npc(c, gid, "the_victorious")
	else:
		if sent_n > 0 and float(player_lost) >= float(sent_n) * 0.4:
			SimEpithets.bump(c, "routs")
		if ep > 0.0 and pp >= ep * 1.2:
			SimEpithets.bump(c, "misfortunes")
		SimDocket.chronicle(c, "Beaten at %s." % loc)
		var egid: String = String(pb.get("enemy_general_id", ""))
		if not c.ch(egid).is_empty() and not bool(result.get("enemy_general_fell", false)):
			SimEpithets.give_npc(c, egid, "the_bloody")

static func _province_outcome(c: SimCampaign, pid: String, attacking: bool, won: bool) -> void:
	var p: Dictionary = c.prov(pid)
	if p.is_empty():
		return
	var pname: String = String(c.defs.ref("provinces", pid).get("name", pid))
	if attacking:
		if won:
			var was_rival: bool = String(p["owner"]) == "rival"
			p["owner"] = "player"
			p["absorbed"] = true
			p["conquered"] = true
			p["loyalty"] = maxf(float(p["loyalty"]), 40.0)
			p["rival_loyalty"] = minf(float(p["rival_loyalty"]), 20.0)
			p["unrest"] = 50.0
			p["warden"] = ""
			if bool(p.get("bandits", false)):
				p["bandits"] = false
				var cr: Dictionary = c.s["crisis"]
				if String(cr.get("id", "")) == "bandit_lord":
					cr["active"] = false
				c.notify("Red Robin hangs from his own oak. The roads are safe.", "good")
			var r: Dictionary = c.rival()
			r["aggression"] = clampf(float(r["aggression"]) + (6.0 if was_rival else 12.0), 0.0, 100.0)
			c.faction_add("army", 8.0, "Army: 'Victory!'", true)
			c.faction_add("nobles", 4.0, "Nobles eye the new lands.", true)
			c.notify("%s is yours by the sword." % pname, "good")
			c.emit("province_absorbed", [pid, "player"])
		else:
			p["loyalty"] = clampf(float(p["loyalty"]) - 10.0, 0.0, 100.0)
			c.faction_add("army", -6.0, "Army: 'A bloody waste.'", true)
			c.faction_add("nobles", -4.0, "Nobles question your judgement.", true)
	else:
		if won:
			p["loyalty"] = clampf(float(p["loyalty"]) + 12.0, 0.0, 100.0)
			p["rival_loyalty"] = clampf(float(p["rival_loyalty"]) - 10.0, 0.0, 100.0)
			var r: Dictionary = c.rival()
			r["aggression"] = clampf(float(r["aggression"]) - 10.0, 0.0, 100.0)
			c.faction_add("army", 8.0, "Army: 'They ran!'", true)
			c.notify("%s is defended. Its people will remember." % pname, "good")
		else:
			p["owner"] = "rival"
			p["absorbed"] = true
			p["warden"] = ""
			p["loyalty"] = clampf(float(p["loyalty"]) - 15.0, 0.0, 100.0)
			p["rival_loyalty"] = maxf(float(p["rival_loyalty"]), 60.0)
			c.faction_add("nobles", -6.0, "Nobles: 'We lose land and you lose sleep?'", true)
			c.faction_add("army", -4.0, "Army: 'We were outnumbered.'", true)
			c.notify("%s falls to %s." % [pname, String(c.rival()["name"])], "bad")
			c.emit("province_absorbed", [pid, "rival"])
	c.emit("province_changed", [pid])
