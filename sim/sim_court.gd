class_name SimCourt
extends RefCounted
## Council, characters, King's Actions, plots, secrets, prisoners.

const COURT_ROLES: Array[String] = ["councillor", "general", "noble"]

# ------------------------------------------------------------------ views
static func view(c: SimCampaign, id: String) -> Dictionary:
	var ch: Dictionary = c.ch(id)
	if ch.is_empty():
		return {}
	var sd: Dictionary = c.secret_def(id)
	var known: bool = bool(ch["secret_known"])
	var amb_text: String = ""
	if known:
		for a: Variant in c.defs.doc_ref("characters").get("ambition_pool", []):
			if String((a as Dictionary)["id"]) == String(ch.get("ambition_id", "")):
				amb_text = String((a as Dictionary)["text"])
	var plot: Dictionary = ch.get("plot", {})
	var trait_names: Array[String] = []
	for t: Variant in ch["traits"]:
		trait_names.append(String(c.defs.ref("traits", String(t)).get("name", String(t))))
	var lv: int = SimIntel.person_level(c, id)
	var v: Dictionary = {
		"id": id,
		"name": String(ch["name"]),
		"title": String(ch["title"]),
		"role": String(ch["role"]),
		"side": String(ch["side"]),
		"traits": (ch["traits"] as Array).duplicate(),
		"trait_names": trait_names,
		"loyalty": float(ch["loyalty"]),
		"ambition": float(ch["ambition"]),
		"skill": float(ch["skill"]),
		"status": String(ch["status"]),
		"seat": String(ch["seat"]),
		"doctrine": String(ch["doctrine"]),
		"secret_known": known,
		"secret_text": String(sd.get("text", "")) if known else "",
		"has_secret": not sd.is_empty(),
		"ambition_text": amb_text,
		"plotting": bool(plot.get("known", false)) and bool(plot.get("active", false)),
		"portrait": String(ch["portrait"]),
		"bio": String(ch.get("bio", "")),
		"land": (ch["land"] as Array).duplicate(),
		"titles": (ch.get("titles", []) as Array).duplicate(),
		"friends": (ch["friends"] as Array).duplicate(),
		"rivals": (ch["rivals"] as Array).duplicate(),
		"ransom_value": ransom_value(c, id) if String(ch["status"]) == "dungeon" else 0,
		"house_id": SimIntel.house_of(c, id),
		"intel": lv,
	}
	# Foreigners: never reveal more than the player's intel allows.
	if lv < 3:
		v["loyalty"] = -1.0
		v["secret_text"] = ""
		v["ambition_text"] = ""
		v["plotting"] = false
		v["rivals"] = []
		v["friends"] = []
		v["has_secret"] = false
	if lv < 2:
		v["traits"] = []
		v["trait_names"] = []
		v["ambition"] = -1.0
		v["skill"] = -1.0
		v["bio"] = ""
	return v

static func list(c: SimCampaign, filter: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if filter == "council":
		for seat: String in SimCampaign.SEATS:
			var id: String = c.seat_holder(seat)
			if id != "":
				out.append(view(c, id))
		return out
	var ids: Array[String] = c.char_ids()
	ids.sort()
	for id: String in ids:
		var ch: Dictionary = c.ch(id)
		var side: String = String(ch["side"])
		var status: String = String(ch["status"])
		var role: String = String(ch["role"])
		var ok: bool = false
		match filter:
			"all": ok = true
			"generals": ok = side == "player" and status == "free" and role == "general"
			"available": ok = side == "player" and status == "free" and role in COURT_ROLES and String(ch["seat"]) == ""
			"dungeon": ok = status == "dungeon"
			"court": ok = side == "player" and status == "free"
			_: ok = true
		if ok:
			out.append(view(c, id))
	return out

static func ransom_value(c: SimCampaign, id: String) -> int:
	var ch: Dictionary = c.ch(id)
	var v: float = 60.0 + float(ch.get("skill", 0.5)) * 120.0
	if String(ch.get("side", "")) == "rival":
		v += 120.0
	return int(v)

static func is_just(c: SimCampaign, id: String) -> bool:
	var ch: Dictionary = c.ch(id)
	if String(ch.get("side", "")) == "rival":
		return true
	var sd: Dictionary = c.secret_def(id)
	var plot: Dictionary = ch.get("plot", {})
	if bool(plot.get("known", false)):
		return true
	if bool(ch.get("corruption_known", false)):
		return true
	return bool(ch.get("secret_known", false)) and int(sd.get("severity", 0)) >= 2

# ------------------------------------------------------------------ actions
static func available_actions(c: SimCampaign, id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var ch: Dictionary = c.ch(id)
	if ch.is_empty() or c.is_over():
		return out
	var role: String = String(ch["role"])
	var status: String = String(ch["status"])
	var side: String = String(ch["side"])
	var royal: bool = role in ["ruler", "heir"]
	if status == "free" and side == "player" and not royal:
		var seats: Array[String] = []
		for seat: String in SimCampaign.SEATS:
			if c.seat_holder(seat) != id:
				seats.append(seat)
		if role in COURT_ROLES and not seats.is_empty():
			out.append({"action": &"appoint", "label": "Appoint to the Council", "args": seats})
		if String(ch["seat"]) != "":
			out.append({"action": &"retire", "label": "Retire from the Council", "args": []})
		if c.has_building("dungeon"):
			out.append({"action": &"imprison", "label": "Throw in the Dungeon", "args": []})
		out.append({"action": &"execute", "label": "Execute", "args": []})
		out.append({"action": &"exile", "label": "Exile", "args": []})
		var lands: Array[String] = []
		for pid: String in c.player_absorbed():
			if String(c.prov(pid)["warden"]) == "":
				lands.append(pid)
		if not lands.is_empty():
			out.append({"action": &"grant_land", "label": "Grant Land", "args": lands})
		out.append({"action": &"grant_title", "label": "Grant a Title", "args": ["Lord Protector", "Knight of the Realm", "Keeper of the Seal", "Warden of the Marches"]})
	elif status == "dungeon":
		out.append({"action": &"pardon", "label": "Pardon and Release", "args": []})
		out.append({"action": &"ransom", "label": "Ransom (%d gold)" % ransom_value(c, id), "args": []})
		out.append({"action": &"execute", "label": "Execute", "args": []})
		if side == "player":
			out.append({"action": &"exile", "label": "Exile", "args": []})
	return out

static func action(c: SimCampaign, act: StringName, id: String, arg: String) -> Dictionary:
	var fail: Dictionary = {"ok": false, "message": "", "reactions": []}
	var ch: Dictionary = c.ch(id)
	if ch.is_empty():
		fail["message"] = "No such person at court."
		return fail
	var valid: bool = false
	for a: Dictionary in available_actions(c, id):
		if StringName(a["action"]) == act:
			var args: Array = a["args"]
			valid = args.is_empty() or act == &"grant_title" or args.has(arg)
			if act == &"grant_title" and arg.strip_edges() == "":
				valid = false
	if not valid:
		fail["message"] = "That cannot be done."
		return fail
	var reactions: Array = []
	var msg: String = ""
	var nm: String = String(ch["name"])
	match act:
		&"appoint":
			var prev: String = c.seat_holder(arg)
			if prev != "":
				c.clear_seat_of(prev)
				c.change_loyalty(prev, -8.0 * c.trait_mult(prev, "reaction_mult"))
			c.clear_seat_of(id)
			(c.s["council"] as Dictionary)[arg] = id
			ch["seat"] = arg
			c.change_loyalty(id, 10.0)
			c.change_ambition(id, 3.0)
			for r: Variant in ch["rivals"]:
				if String(c.ch(String(r)).get("seat", "")) != "":
					c.change_loyalty(String(r), -5.0)
			msg = "%s is named %s." % [nm, String(SimCampaign.SEAT_NAMES[arg])]
			if prev != "":
				msg += "\n%s steps down, unsmiling." % String(c.ch(prev)["name"])
			c.emit("council_changed")
		&"retire":
			var seat: String = c.clear_seat_of(id)
			c.change_loyalty(id, -8.0 * c.trait_mult(id, "reaction_mult"))
			msg = "%s leaves the %s's chair. Graciously, in public." % [nm, String(SimCampaign.SEAT_NAMES.get(seat, "council"))]
		&"imprison":
			var just: bool = is_just(c, id)
			c.clear_seat_of(id)
			_revoke_land(c, id)
			ch["status"] = "dungeon"
			ch["imprisoned_unjustly"] = not just
			if not just:
				SimEpithets.bump(c, "cruelty")
			if just:
				reactions.append(c.faction_add("nobles", -1.0, "Nobles: 'He had it coming.'", true))
				msg = "%s is taken below in chains. Few protest." % nm
			else:
				reactions.append(c.faction_add("nobles", -8.0, "Nobles: 'On what charge?'", true))
				_friends_react(c, id, -12.0)
				msg = "%s is dragged to the dungeon. The court goes very quiet." % nm
		&"execute":
			msg = _execute(c, id, reactions)
		&"exile":
			msg = _exile(c, id, reactions)
		&"pardon":
			var unjust: bool = bool(ch.get("imprisoned_unjustly", false))
			SimEpithets.bump(c, "pardons")
			SimEpithets.bump(c, "mercy_acts")
			SimEpithets.give_npc(c, id, "the_spared")
			SimDocket.chronicle(c, "Pardoned %s." % nm)
			if String(ch["side"]) == "rival":
				ch["status"] = "free"
				c.rival()["aggression"] = clampf(float(c.rival()["aggression"]) - 10.0, 0.0, 100.0)
				reactions.append(c.faction_add("clergy", 5.0, "Clergy: 'Mercy becomes a king.'", true))
				reactions.append(c.faction_add("army", -3.0, "Army: 'We bled to take him.'", true))
				msg = "%s rides home to %s, alive and owing you." % [nm, String(c.rival()["name"])]
			else:
				ch["status"] = "free"
				c.change_loyalty(id, 12.0 if unjust else 5.0)
				reactions.append(c.faction_add("nobles", 4.0 if unjust else 1.0, "Nobles: 'The crown can admit a wrong.'", true))
				reactions.append(c.faction_add("clergy", 3.0, "Clergy praise your mercy.", true))
				msg = "%s walks free, blinking at the light." % nm
		&"ransom":
			var v: int = ransom_value(c, id)
			c.add_res("gold", float(v))
			ch["status"] = "free"
			if String(ch["side"]) == "rival":
				c.rival()["treasury"] = maxf(0.0, float(c.rival()["treasury"]) - float(v))
				msg = "%s pays %d gold for %s. The coins are counted twice." % [String(c.rival()["name"]), v, nm]
			else:
				c.change_loyalty(id, -10.0)
				reactions.append(c.faction_add("nobles", -2.0, "Nobles: 'Justice, for a price.'", true))
				msg = "%s's kin pay %d gold. %s returns to court, bitter." % [nm, v, nm]
			c.emit("resources_changed")
		&"grant_land":
			var p: Dictionary = c.prov(arg)
			p["warden"] = id
			SimEpithets.bump(c, "land_grants")
			SimEpithets.bump(c, "favours")
			(ch["land"] as Array).append(arg)
			c.change_loyalty(id, 25.0)
			c.change_ambition(id, 15.0)
			reactions.append(c.faction_add("nobles", 3.0, "Nobles: 'Service is rewarded.'", true))
			for r: Variant in ch["rivals"]:
				c.change_loyalty(String(r), -10.0)
			msg = "%s is made Warden of %s.\nGrateful now. Ambition grows with land." % [nm, String(c.defs.ref("provinces", arg).get("name", arg))]
			c.emit("province_changed", [arg])
		&"grant_title":
			var title: String = arg.strip_edges().substr(0, 40)
			SimEpithets.bump(c, "favours")
			(ch["titles"] as Array).append(title)
			ch["title"] = title
			c.change_loyalty(id, 8.0)
			c.change_ambition(id, 4.0)
			if (ch["titles"] as Array).size() > 1:
				reactions.append(c.faction_add("nobles", -2.0, "Nobles: 'Titles grow cheap.'", true))
			msg = "%s is styled %s, and stands a little taller." % [nm, title]
	c.emit("character_changed", [id])
	c.emit("factions_changed")
	var clean: Array = []
	for r: Variant in reactions:
		if not (r as Dictionary).is_empty():
			clean.append(r)
	return {"ok": true, "message": msg, "reactions": clean}

static func _execute(c: SimCampaign, id: String, reactions: Array) -> String:
	var ch: Dictionary = c.ch(id)
	var nm: String = String(ch["name"])
	var just: bool = is_just(c, id)
	c.clear_seat_of(id)
	_revoke_land(c, id)
	ch["status"] = "dead"
	(ch["plot"] as Dictionary)["active"] = false
	SimEpithets.bump(c, "executions")
	var h: Dictionary = c.s["house"]
	if id == String(h.get("heir_id", "")) or String(ch.get("role", "")) == "heir":
		SimEpithets.bump(c, "kin_executed")
		SimDocket.chronicle(c, "Sent %s, blood of your blood, to the block." % nm)
	elif id == String(c.rival().get("claimant_id", "")):
		SimEpithets.bump(c, "claimant_slain")
		SimDocket.chronicle(c, "Took the head of %s, and with it his claim." % nm)
	else:
		SimDocket.chronicle(c, "Executed %s." % nm)
	if String(ch["side"]) == "rival":
		SimEpithets.bump(c, "butchery", 2.0)
		SimEpithets.bump(c, "cruelty")
		c.rival()["aggression"] = clampf(float(c.rival()["aggression"]) + 20.0, 0.0, 100.0)
		reactions.append(c.faction_add("army", 5.0, "Army: 'One less Morcant.'", true))
		reactions.append(c.faction_add("nobles", -5.0, "Nobles: 'Captives are not slaughtered.'", true))
		if String(c.rival()["general_id"]) == id:
			c.rival()["general_id"] = ""
		return "%s dies on the block. Blackmere will want blood for it." % nm
	if just:
		reactions.append(c.faction_add("nobles", -3.0, "Nobles: 'Grim, but earned.'", true))
		reactions.append(c.faction_add("clergy", -2.0, "Clergy pray for the traitor's soul.", true))
		reactions.append(c.faction_add("commoners", 3.0, "Commoners: 'Justice for the great as well.'", true))
		reactions.append(c.faction_add("army", 2.0, "Army: 'Traitors hang.'", true))
		return "%s is executed for their crimes.\nThe court watches, and approves, quietly." % nm
	var mult: float = 1.0
	SimEpithets.bump(c, "cruelty")
	if float(ch["loyalty"]) > 65.0:
		mult = 1.4
		SimEpithets.bump(c, "loyal_executed")
	reactions.append(c.faction_add("nobles", -15.0 * mult, "Nobles: 'Who is next?'", true))
	reactions.append(c.faction_add("clergy", -10.0 * mult, "Clergy: 'Blood without judgement.'", true))
	if c.has_trait(id, "popular") or String(ch["role"]) == "general":
		reactions.append(c.faction_add("army", -10.0, "Army: 'He led us. You killed him.'", true))
	else:
		reactions.append(c.faction_add("commoners", -4.0, "Commoners whisper of a tyrant.", true))
	c.add_res("order", -5.0)
	var friend_moved: String = _friends_react(c, id, -25.0)
	var extra: String = ""
	if friend_moved != "":
		extra = "\n%s has left court in the night." % String(c.ch(friend_moved)["name"])
	return "%s is beheaded without trial.%s" % [nm, extra]

static func _exile(c: SimCampaign, id: String, reactions: Array) -> String:
	var ch: Dictionary = c.ch(id)
	var nm: String = String(ch["name"])
	var just: bool = is_just(c, id)
	c.clear_seat_of(id)
	_revoke_land(c, id)
	ch["status"] = "exiled"
	(ch["plot"] as Dictionary)["active"] = false
	reactions.append(c.faction_add("nobles", -1.0 if just else -6.0, "Nobles: 'Exile, for that?'" if not just else "Nobles shrug.", true))
	if float(ch["ambition"]) > 50.0:
		_join_rival(c, id)
		return "%s rides into exile. Toward Blackmere, the scouts say." % nm
	return "%s leaves the realm with one horse and many opinions." % nm

## Friends of a wronged character lose loyalty; one may defect. Returns id of a defector or "".
static func _friends_react(c: SimCampaign, id: String, delta: float) -> String:
	var moved: String = ""
	for f: Variant in c.ch(id)["friends"]:
		var fid: String = String(f)
		var fc: Dictionary = c.ch(fid)
		if fc.is_empty() or String(fc["status"]) != "free" or String(fc["side"]) != "player":
			continue
		c.change_loyalty(fid, delta * c.trait_mult(fid, "reaction_mult"))
		if moved == "" and float(fc["loyalty"]) < 30.0 and c.chance(0.4):
			c.clear_seat_of(fid)
			_revoke_land(c, fid)
			fc["status"] = "exiled"
			_join_rival(c, fid)
			moved = fid
		elif float(fc["loyalty"]) < 40.0 and not bool((fc["plot"] as Dictionary).get("active", false)):
			fc["plot"] = {"active": true, "progress": 10.0, "kind": "defect", "known": false}
	return moved

static func _join_rival(c: SimCampaign, id: String) -> void:
	var ch: Dictionary = c.ch(id)
	ch["side"] = "rival"
	ch["status"] = "free"
	ch["loyalty"] = 60.0   # now measured toward their new liege
	c.add_troops_rival("levy_spear", 8)
	c.rival()["aggression"] = clampf(float(c.rival()["aggression"]) + 5.0, 0.0, 100.0)
	c.emit("rival_action", ["%s has joined %s." % [String(ch["name"]), String(c.rival()["name"])]])

static func _revoke_land(c: SimCampaign, id: String) -> void:
	var ch: Dictionary = c.ch(id)
	for pid: Variant in ch["land"]:
		var p: Dictionary = c.prov(String(pid))
		if not p.is_empty() and String(p["warden"]) == id:
			p["warden"] = ""
			c.emit("province_changed", [String(pid)])
	ch["land"] = []

static func release(c: SimCampaign, id: String) -> void:
	var ch: Dictionary = c.ch(id)
	ch["status"] = "free"
	c.emit("character_changed", [id])

# ------------------------------------------------------------------ monthly
static func tick_month(c: SimCampaign) -> void:
	for id: String in c.char_ids():
		var ch: Dictionary = c.ch(id)
		if String(ch["side"]) != "player" or String(ch["status"]) != "free" or String(ch["role"]) in ["ruler"]:
			continue
		var ld: float = 0.0
		var ad: float = 0.0
		for t: Variant in ch["traits"]:
			var td: Dictionary = c.defs.ref("traits", String(t))
			ld += float(td.get("loyalty_drift", 0.0))
			ad += float(td.get("ambition_drift", 0.0))
			var fac: String = String(td.get("faction", ""))
			if fac != "":
				ld += (c.approval(fac) - 50.0) * 0.04
		ld += (c.approval("nobles") - 50.0) * 0.03
		if String(ch["seat"]) != "":
			ld += 0.5
		if (ch["land"] as Array).size() > 0:
			ad += 2.0
		c.change_loyalty(id, ld)
		c.change_ambition(id, ad)
		_plot_step(c, id)
		if c.is_over():
			return
	_spymaster(c)
	_prisoners(c)

static func _plot_step(c: SimCampaign, id: String) -> void:
	var ch: Dictionary = c.ch(id)
	var plot: Dictionary = ch["plot"]
	var loyalty: float = float(ch["loyalty"])
	var ambition: float = float(ch["ambition"])
	if not bool(plot.get("active", false)):
		if String(ch["role"]) == "heir":
			return
		var start_p: float = 0.0
		if loyalty < 30.0 and ambition > 55.0:
			start_p = 0.25
		if (ch["land"] as Array).size() > 0 and ambition > 85.0 and loyalty < 45.0:
			start_p = 0.5
		if c.approval("nobles") < 25.0 and loyalty < 45.0:
			start_p += 0.1
		if SimArmies.king_away(c):
			start_p *= 1.5
		if start_p > 0.0 and c.chance(start_p):
			var kind: String = "defect"
			if (ch["land"] as Array).size() > 0 or String(ch.get("ambition_id", "")) == "wants_crown":
				kind = "usurp"
			ch["plot"] = {"active": true, "progress": 5.0, "kind": kind, "known": false}
		return
	var speed: float = 6.0 + ambition * 0.08 + maxf(0.0, 50.0 - loyalty) * 0.15
	if c.approval("nobles") < 30.0:
		speed += 4.0
	speed -= c.edict_sum("plot_suppression") * 30.0
	if bool(plot.get("known", false)):
		speed *= 0.5
	if loyalty > 70.0:
		# Loyalty bought back. The plot withers.
		plot["active"] = false
		return
	plot["progress"] = float(plot.get("progress", 0.0)) + maxf(1.0, speed)
	if float(plot["progress"]) >= 100.0:
		_plot_fires(c, id)

static func _plot_fires(c: SimCampaign, id: String) -> void:
	var ch: Dictionary = c.ch(id)
	var plot: Dictionary = ch["plot"]
	plot["active"] = false
	var nm: String = String(ch["name"])
	SimEpithets.bump(c, "emergencies")
	match String(plot.get("kind", "defect")):
		"assassinate":
			if c.chance(0.4):
				ruler_dies(c, "%s poisoned your wine. It was a good vintage." % nm)
			else:
				c.notify("Poison in your cup! You retch, and live. The taster does not.", "bad")
				ch["secret_known"] = true
				plot["known"] = true
				c.emit("plot_uncovered", [id, "%s tried to poison you." % nm])
		"gates":
			(c.s["flags"] as Dictionary)["traitor_gates"] = id
			c.notify("A postern key has gone missing from the gatehouse.", "omen")
		"usurp":
			var lands: Array = (ch["land"] as Array).duplicate()
			if not lands.is_empty():
				var pid: String = String(lands[0])
				var p: Dictionary = c.prov(pid)
				p["owner"] = "independent"
				p["absorbed"] = false
				p["loyalty"] = 20.0
				p["warden"] = ""
				p["unrest"] = 0.0
				ch["land"] = []
				ch["status"] = "exiled"
				c.clear_seat_of(id)
				c.notify("%s declares %s free of your crown!" % [nm, String(c.defs.ref("provinces", pid)["name"])], "bad")
				c.emit("province_changed", [pid])
				c.faction_add("nobles", -6.0, "Nobles: 'If he can, why not I?'", true)
			else:
				c.add_res("order", -20.0)
				c.faction_add("nobles", -10.0, "Nobles take sides in %s's revolt." % nm, true)
				c.clear_seat_of(id)
				ch["status"] = "exiled"
				_join_rival(c, id)
				c.notify("%s raises a revolt in the capital, then flees to Blackmere." % nm, "bad")
		_:
			c.clear_seat_of(id)
			_revoke_land(c, id)
			_join_rival(c, id)
			c.notify("%s has fled to %s with his retinue." % [nm, String(c.rival()["name"])], "bad")
	c.emit("character_changed", [id])

static func ruler_dies(c: SimCampaign, cause: String) -> void:
	var h: Dictionary = c.s["house"]
	var rid: String = String(h["ruler_id"])
	var ruler: Dictionary = c.ch(rid)
	ruler["status"] = "dead"
	var heir_id: String = String(h.get("heir_id", ""))
	var heir: Dictionary = c.ch(heir_id)
	if heir.is_empty() or String(heir["status"]) != "free":
		c.set_game_over("ruler_dead", "%s\n%s has no heir. The house ends with you." % [cause, String(h["name"])])
		return
	heir["role"] = "ruler"
	heir["title"] = "Head of %s" % String(h["name"])
	heir["name"] = String(heir["name"]).replace("Young Lord ", "Lord ").replace("Young Lady ", "Lady ")
	h["ruler_id"] = heir_id
	h["heir_id"] = ""
	SimEpithets.on_succession(c)
	c.faction_add("nobles", -8.0, "Nobles weigh the new ruler.", true)
	c.add_res("order", -10.0)
	c.notify("%s\n%s now rules. There is no heir." % [cause, String(heir["name"])], "bad")
	c.emit("character_changed", [heir_id])
	c.emit("council_changed")

static func _spymaster(c: SimCampaign) -> void:
	var skill: float = c.seat_skill("spymaster")
	var p: float = 0.08 + skill * 0.35 + c.edict_sum("plot_suppression")
	if not c.chance(p):
		return
	var plotters: Array = []
	var hidden: Array = []
	for id: String in c.char_ids():
		var ch: Dictionary = c.ch(id)
		if String(ch["side"]) != "player" or String(ch["status"]) == "dead" or String(ch["role"]) == "ruler":
			continue
		if c.seat_holder("spymaster") == id:
			continue
		var plot: Dictionary = ch["plot"]
		if bool(plot.get("active", false)) and not bool(plot.get("known", false)):
			plotters.append(id)
		elif String(ch["secret_id"]) != "" and not bool(ch["secret_known"]):
			hidden.append(id)
	var target: String = ""
	if not plotters.is_empty() and (hidden.is_empty() or c.chance(0.7)):
		target = String(c.pick(plotters))
	elif not hidden.is_empty():
		target = String(c.pick(hidden))
	if target == "":
		return
	var ch: Dictionary = c.ch(target)
	ch["secret_known"] = true
	SimEpithets.bump(c, "secrets_uncovered")
	var plot: Dictionary = ch["plot"]
	var spy: String = String(c.seat_holder_char("spymaster").get("name", "Your agents"))
	if bool(plot.get("active", false)):
		plot["known"] = true
		var what: String = {"defect": "means to flee to Blackmere", "assassinate": "plans to poison you",
			"gates": "will open a gate to Morcant", "usurp": "plots to seize power"}.get(String(plot["kind"]), "is plotting")
		var text: String = "%s %s." % [String(ch["name"]), what]
		c.emit("plot_uncovered", [target, text])
		c.notify("%s brings proof: %s" % [spy, text], "omen")
		if String(plot["kind"]) == "defect":
			SimEpithets.give_npc(c, target, "turncloak")
	else:
		c.notify("%s has learned a secret about %s." % [spy, String(ch["name"])], "info")
	c.emit("character_changed", [target])

static func _prisoners(c: SimCampaign) -> void:
	for id: String in c.char_ids():
		var ch: Dictionary = c.ch(id)
		if String(ch["status"]) != "dungeon":
			continue
		var p: float = 0.0
		if String(ch["side"]) == "rival":
			p = 0.12
		else:
			for f: Variant in ch["friends"]:
				var fc: Dictionary = c.ch(String(f))
				if not fc.is_empty() and String(fc["status"]) == "free" and float(fc["loyalty"]) < 50.0:
					p += 0.06
		if p <= 0.0 or not c.chance(p):
			continue
		var success: float = 0.5 - c.seat_skill("spymaster") * 0.3 - (0.1 if c.edict_active("martial_law") else 0.0)
		if c.chance(success):
			ch["status"] = "free"
			if String(ch["side"]) == "player":
				ch["side"] = "rival"
			c.add_res("order", -4.0)
			c.notify("Masked men broke into the dungeon. %s is gone." % String(ch["name"]), "bad")
			c.emit("rival_action", ["%s was rescued from your dungeon." % String(ch["name"])])
		else:
			c.add_res("order", 2.0)
			c.notify("A rescue attempt for %s failed. The rescuers hang at dawn." % String(ch["name"]), "good")
		c.emit("character_changed", [id])
