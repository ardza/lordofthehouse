extends Node
## THE SIMULATION FACADE. Single source of truth for campaign state.
## Scenes and UI read through these methods and mutate ONLY through them.
## All state must round-trip through to_save_dict()/from_save_dict().
##
## CONTRACT (do not rename/remove; implementations may add helpers):
## Every returned Dictionary is a COPY or read-only view; callers never
## mutate it. Colors are stored as Color in memory, as html strings in saves.
##
## Resource ids (StringName): &"food", &"fun", &"lumber", &"stone", &"gold",
##   &"iron", &"manpower", &"order"   (order = Public Mood / Order, 0..100)
## Faction ids: "nobles", "commoners", "merchants", "clergy", "army" (approval 0..100)
## Council seats: "marshal", "coin", "spymaster", "steward"
## Province owners: "player", "rival", "independent"
##
## Implementation: state and rules live in res://sim (SimCampaign + modules).
## This node only forwards calls and flushes queued signals to EventBus.
## See docs/ARCHITECTURE.md "Game API additions" for the extra methods.

## When false, battle_requested is NOT emitted (headless tests). Player
## attacks are parked in last_battle_setup; rival attacks auto-resolve.
var battle_requests_enabled: bool = true
## Last setup produced by an attack/defence (read-only copy for debugging/tests).
var last_battle_setup: Dictionary = {}

var _c: SimCampaign = null

func _ready() -> void:
	_campaign()

func _campaign() -> SimCampaign:
	if _c == null:
		_c = SimCampaign.new(Data.defs if Data.defs != null else SimDefs.load_dir())
	return _c

## Direct access for sim tests. Presentation code must not use this.
func sim() -> SimCampaign:
	return _campaign()

func _flush() -> void:
	var c: SimCampaign = _campaign()
	var guard: int = 0
	while not c.events.is_empty() and guard < 8:
		guard += 1
		var evs: Array[Dictionary] = c.take_events()
		for e: Dictionary in evs:
			var sig: String = String(e["sig"])
			var args: Array = e["args"]
			if sig == "battle_requested":
				var setup: Dictionary = args[0]
				SimTutorial.adjust_setup(c, setup)
				last_battle_setup = setup.duplicate(true)
				if not battle_requests_enabled:
					if not bool(setup.get("player_attacking", true)):
						SimWar.apply_result(c, SimWar.quick_resolve(c, setup))
					continue
			var call_args: Array = [StringName(sig)]
			call_args.append_array(args)
			EventBus.callv("emit_signal", call_args)

# ---------------------------------------------------------------- campaign
func new_campaign(house_name: String, sigil: Dictionary, boon_id: String, seed_value: int = 0, land_name: String = "") -> void:
	## sigil = {"emblem": String (emblem id from data/sigils.json),
	##          "primary": Color, "secondary": Color}
	## land_name = the player's land and seat ("Wexbury"); "" = generated.
	last_battle_setup = {}
	SimSetup.new_campaign(_campaign(), house_name, sigil, boon_id, seed_value, land_name)
	_flush()

func has_campaign() -> bool:
	return _campaign().active()

func is_game_over() -> bool:
	return _campaign().active() and _campaign().is_over()

## {"name": String, "land": String, "sigil": {...}, "boon_id": String, "ruler_id": String, "heir_id": String}
func get_player_house() -> Dictionary:
	var c: SimCampaign = _campaign()
	if not c.active():
		return {}
	var h: Dictionary = c.s["house"]
	var sig: Dictionary = h["sigil"]
	return {"name": String(h["name"]), "land": SimRealm.land_name(c),
		"sigil": {"emblem": String(sig["emblem"]), "primary": Color(String(sig["primary"])), "secondary": Color(String(sig["secondary"]))},
		"boon_id": String(h["boon_id"]), "ruler_id": String(h["ruler_id"]), "heir_id": String(h.get("heir_id", "")),
		"ruler_name": String(c.ch(String(h["ruler_id"])).get("name", "")), "epithet": SimEpithets.display_name(c),
		"display_title": _display_title(c), "reputation": String((SimEpithets.current(c)).get("name", ""))}

func _display_title(c: SimCampaign) -> String:
	var h: Dictionary = c.s["house"]
	var nm: String = String(c.ch(String(h["ruler_id"])).get("name", ""))
	var ep: String = SimEpithets.display_name(c)
	return nm if ep == "" else "%s %s" % [nm, ep]

func get_house_colors(house: String) -> Dictionary:
	## house = "player" | "rival" | "independent" -> {"primary": Color, "secondary": Color}
	var c: SimCampaign = _campaign()
	if c.active():
		if house == "player":
			var sig: Dictionary = (c.s["house"] as Dictionary)["sigil"]
			return {"primary": Color(String(sig["primary"])), "secondary": Color(String(sig["secondary"]))}
		if house == "rival":
			var rc: Dictionary = c.rival()["colors"]
			return {"primary": Color(String(rc["primary"])), "secondary": Color(String(rc["secondary"]))}
	return {"primary": Color(0.42, 0.42, 0.42), "secondary": Color(0.91, 0.89, 0.82)}

# ---------------------------------------------------------------- time
func advance_days(days: int) -> void:
	var c: SimCampaign = _campaign()
	if not c.active() or c.is_over():
		return
	SimTime.advance_days(c, days)
	_flush()

func get_day() -> int:
	return _campaign().day() if _campaign().active() else 0

## e.g. "Spring, Year 1 — Day 12"
func get_date_text() -> String:
	return _campaign().date_text() if _campaign().active() else ""

# ---------------------------------------------------------------- resources
func get_resources() -> Dictionary:
	## StringName -> float
	var out: Dictionary = {}
	if not _campaign().active():
		return out
	for r: String in SimCampaign.RESOURCE_IDS:
		out[StringName(r)] = _campaign().res(r)
	return out

func get_resource(id: StringName) -> float:
	return _campaign().res(String(id)) if _campaign().active() else 0.0

## Projected change per month: StringName -> float
func get_monthly_delta() -> Dictionary:
	if not _campaign().active():
		return {}
	return SimEconomy.monthly_delta(_campaign())

func can_afford(cost: Dictionary) -> bool:
	if not _campaign().active():
		return false
	return SimEconomy.can_afford(_campaign(), cost)

func spend(cost: Dictionary) -> bool:
	if not _campaign().active():
		return false
	var ok: bool = SimEconomy.spend(_campaign(), cost)
	_flush()
	return ok

# ---------------------------------------------------------------- city
## Building defs from data/buildings.json (id, name, desc, icon, cost, model, footprint, effects, ...)
func get_building_defs() -> Array[Dictionary]:
	return _campaign().defs.table("buildings")

## Returns new uid (>0) or -1 if not allowed/affordable. Spends cost.
func place_building(def_id: String, pos: Vector3, rot_y: float) -> int:
	if not _campaign().active() or _campaign().is_over():
		return -1
	var uid: int = SimEconomy.place(_campaign(), def_id, pos, rot_y)
	_flush()
	return uid

func remove_building(uid: int) -> void:
	if not _campaign().active():
		return
	SimEconomy.remove(_campaign(), uid)
	_flush()

## [{uid:int, def_id:String, pos:Vector3, rot_y:float}]
func get_buildings() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not _campaign().active():
		return out
	for b: Variant in _campaign().s["buildings"]:
		var bd: Dictionary = b
		var p: Array = bd["pos"]
		out.append({"uid": int(bd["uid"]), "def_id": String(bd["def_id"]),
			"pos": Vector3(float(p[0]), float(p[1]), float(p[2])), "rot_y": float(bd["rot_y"])})
	return out

## {"total":int, "housing":int, "workers":int, "idle":int, "soldiers":int}
func get_population() -> Dictionary:
	if not _campaign().active():
		return {"total": 0, "housing": 0, "workers": 0, "idle": 0, "soldiers": 0}
	return SimEconomy.population(_campaign())

## Radius (metres, from keep at origin) of buildable land. Grows with absorbed provinces.
func get_buildable_radius() -> float:
	return _campaign().buildable_radius() if _campaign().active() else SimCampaign.BASE_RADIUS

# ---------------------------------------------------------------- edicts
## [{id, name, desc, effects_text, active:bool}]
func get_edicts() -> Array[Dictionary]:
	return SimEconomy.edicts_view(_campaign()) if _campaign().active() else _empty()

## Returns a short player-facing result line.
func set_edict_active(edict_id: String, active: bool) -> String:
	if not _campaign().active():
		return ""
	var r: String = SimEconomy.set_edict(_campaign(), edict_id, active)
	_flush()
	return r

# ---------------------------------------------------------------- court
## seat -> char_id ("" if empty)
func get_council() -> Dictionary:
	if not _campaign().active():
		return {}
	return (_campaign().s["council"] as Dictionary).duplicate()

## {id, name, title, role ("councillor"|"general"|"noble"|"heir"|"ruler"),
##  traits:[String], loyalty:float, ambition:float, skill:float,
##  status ("free"|"dungeon"|"exiled"|"dead"), seat:String, doctrine:String (generals),
##  secret_known:bool, secret_text:String (only if known), portrait:String, land:[province ids]}
func get_character(char_id: String) -> Dictionary:
	return SimCourt.view(_campaign(), char_id) if _campaign().active() else {}

## filter: "all" | "council" | "generals" | "available" | "dungeon" | "court"
func get_characters(filter: String = "all") -> Array[Dictionary]:
	return SimCourt.list(_campaign(), filter) if _campaign().active() else _empty()

## King's Actions. action: &"appoint" (arg = seat), &"retire", &"imprison",
## &"execute", &"exile", &"pardon" (release from dungeon), &"grant_land" (arg = province_id),
## &"grant_title" (arg = title text), &"ransom".
## Returns {"ok": bool, "message": String, "reactions": [{faction, delta, text}]}
func king_action(action: StringName, char_id: String, arg: String = "") -> Dictionary:
	if not _campaign().active():
		return {"ok": false, "message": "", "reactions": []}
	var r: Dictionary = SimCourt.action(_campaign(), action, char_id, arg)
	_flush()
	return r

## Lists actions valid for a character right now: [{action:StringName, label:String, args:[String]}]
func get_available_actions(char_id: String) -> Array[Dictionary]:
	return SimCourt.available_actions(_campaign(), char_id) if _campaign().active() else _empty()

## faction_id -> {"name": String, "approval": float, "mood_text": String}
func get_factions() -> Dictionary:
	var out: Dictionary = {}
	var c: SimCampaign = _campaign()
	if not c.active():
		return out
	for fd: Dictionary in c.defs.table("factions"):
		var fid: String = String(fd["id"])
		var a: float = c.approval(fid)
		var moods: Array = fd.get("moods", [])
		var mood: String = ""
		if not moods.is_empty():
			mood = String(moods[clampi(int(a / 20.0), 0, moods.size() - 1)])
		out[fid] = {"name": String(fd.get("name", fid)), "approval": a, "mood_text": mood}
	return out

# ---------------------------------------------------------------- petitions
## Old single-petition API, kept as a thin wrapper over the Docket.
func has_pending_petition() -> bool:
	var c: SimCampaign = _campaign()
	if not c.active():
		return false
	for it: Dictionary in SimDocket.docket_view(c):
		if String(it["status"]) != "ignored":
			return true
	return false

## {id (docket item id), title, petitioner, portrait, lines:[String] (<=3), choices:[{label, hint}]}
func get_pending_petition() -> Dictionary:
	var c: SimCampaign = _campaign()
	if not c.active():
		return {}
	for it: Dictionary in SimDocket.docket_view(c):
		if String(it["status"]) == "ignored":
			continue
		var h: Dictionary = SimDocket.hearing(c, String(it["id"]))
		return {"id": String(h["id"]), "petition_id": String(h["petition_id"]), "title": String(h["title"]),
			"petitioner": String(h["petitioner"]),
			"portrait": String(h["portrait"]), "lines": h["lines"], "choices": h["verdicts"]}
	return {}

## Returns {"message": String (<=3 lines), "effects_text": String}
func resolve_petition(petition_id: String, choice_index: int) -> Dictionary:
	var r: Dictionary = resolve_hearing(petition_id, choice_index)
	return {"message": String(r.get("full_message", r.get("message", ""))), "effects_text": String(r.get("effects_text", ""))}

# ---------------------------------------------------------------- docket & hall
## Sealed letters awaiting judgement (max 5):
## [{id, petition_id, title, from, seal, seal_name, urgency, days_left, summary, status, major, echo, portrait}]
func get_docket() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if _campaign().active():
		out = SimDocket.docket_view(_campaign())
	return out

## action: &"hear" | &"delegate" (needs char_id of a seated councillor) | &"ignore"
## -> {ok, message, effects_text?}
func docket_action(item_id: String, action: StringName, char_id: String = "") -> Dictionary:
	if not _campaign().active():
		return {"ok": false, "message": ""}
	var r: Dictionary = SimDocket.action(_campaign(), item_id, action, char_id)
	_flush()
	return r

## Full hearing view (see ARCHITECTURE.md "Docket & Hall"). {} if no such letter.
func get_hearing(item_id: String) -> Dictionary:
	return SimDocket.hearing(_campaign(), item_id) if _campaign().active() else {}

## choice: verdict index (int) or gambit id (String/StringName). The UI form
## resolve_hearing(id, -1, "trial_by_combat") also works (gambit wins when given).
## -> {ok, message (first line), lines (rest, <=2), effects_text, reactions:[{faction, delta, text}],
##     crowd: "cheer"|"murmur"|"jeer", chronicle_text, epithet (name if just earned), verdict?,
##     duel?: {a:{name, model} (petitioner's man), b:{name, model} (crown's), winner "a"|"b", crown_won}}
func resolve_hearing(item_id: String, choice: Variant, gambit: String = "") -> Dictionary:
	var c: SimCampaign = _campaign()
	if not c.active():
		return {"ok": false, "message": "", "effects_text": ""}
	var ch: Variant = choice
	if gambit != "":
		ch = gambit
	elif choice is StringName:
		ch = String(choice)
	var iid: String = SimDocket.resolve_id(c, item_id)
	if iid != "" and str(ch) != "defer":
		var d: Dictionary = SimDocket.pdef(c, SimDocket.item(c, iid))
		if bool(d.get("major", false)):
			SaveSystem.autosave("Before: %s" % c.fmt(String(d.get("title", "a judgement"))))
	var before: Dictionary = {}
	for fid: String in SimCampaign.FACTION_IDS:
		before[fid] = c.approval(fid)
	var chron_n: int = (SimDocket.st(c)["chronicle"] as Array).size()
	var was_named: bool = SimEpithets.is_named(c)
	var r: Dictionary = SimDocket.resolve(c, item_id, ch)
	if ch is String:
		EventBus.player_action.emit(&"gambit", String(ch))
	var ok: bool = iid != "" and (SimDocket.item(c, iid).is_empty() or bool(SimDocket.item(c, iid).get("deferred", false)))
	var reactions: Array[Dictionary] = []
	var total: float = 0.0
	for fid: String in SimCampaign.FACTION_IDS:
		var dv: float = c.approval(fid) - float(before[fid])
		total += dv
		if absf(dv) >= 0.5:
			reactions.append({"faction": fid, "delta": snappedf(dv, 0.1), "text": ""})
	var lines: PackedStringArray = String(r.get("message", "")).split("\n", false)
	r["full_message"] = String(r.get("message", ""))
	r["message"] = lines[0] if not lines.is_empty() else ""
	r["lines"] = Array(lines.slice(1, 3))
	r["ok"] = ok
	r["reactions"] = reactions
	r["crowd"] = "cheer" if total >= 3.0 else ("jeer" if total <= -3.0 else "murmur")
	var chron: Array = SimDocket.st(c)["chronicle"]
	r["chronicle_text"] = String((chron[chron.size() - 1] as Dictionary)["text"]) if chron.size() > chron_n else ""
	r["epithet"] = String(SimEpithets.current(c).get("name", "")) if not was_named and SimEpithets.is_named(c) else ""
	_flush()
	return r

## Royal Wit (0..3): spent on gambits, +1 every 45 days.
func get_wit() -> float:
	return SimDocket.wit(_campaign()) if _campaign().active() else 0.0

## Memorable rulings and deeds, newest last: [{day, date, text}]
func get_chronicle() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var c: SimCampaign = _campaign()
	if not c.active():
		return out
	for e: Variant in SimDocket.st(c)["chronicle"]:
		var ed: Dictionary = e
		var dt: String = _date_of(int(ed["day"]))
		out.append({"id": "ch%d" % out.size(), "day": int(ed["day"]), "date": dt, "date_text": dt,
			"text": String(ed["text"]), "title": "", "lines": [String(ed["text"])]})
	return out

func _date_of(day: int) -> String:
	var season: String = SimCampaign.SEASONS[(day / SimCampaign.DAYS_PER_SEASON) % 4]
	return "%s, Year %d" % [season, day / (SimCampaign.DAYS_PER_SEASON * 4) + 1]

# ---------------------------------------------------------------- epithets
## The ruler's one permanent earned name: {} until named, else
## {id, name, flavor, effect_text, earned_day, reason}.
func get_epithet() -> Dictionary:
	var c: SimCampaign = _campaign()
	if not c.active():
		return {}
	var e: Dictionary = SimEpithets.current(c)
	if e.is_empty():
		return e
	e["date_text"] = _date_of(int(e["earned_day"]))
	e["effects"] = [String(e["effect_text"])] if String(e["effect_text"]) != "" else []
	e["styled"] = _display_title(c)
	return e

## All names earned by the current ruler (at most one).
func get_epithets_earned() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var e: Dictionary = get_epithet()
	if not e.is_empty():
		out.append(e)
	return out

## What the realm is starting to call you: [{id, name, hint, progress 0..1}] (2-3, [] once named).
func get_epithet_progress() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if _campaign().active():
		out = SimEpithets.whispers(_campaign())
	return out

# ---------------------------------------------------------------- realm
## [{id, name, owner, absorbed:bool, loyalty:float (to player 0..100), rival_loyalty:float,
##   specialty:String, specialty_text:String, map_pos:Vector2, garrison:int, unrest:float, warden:String}]
func get_provinces() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not _campaign().active():
		return out
	for pid: String in _campaign().province_ids():
		out.append(SimRealm.view(_campaign(), pid))
	return out

func get_province(province_id: String) -> Dictionary:
	return SimRealm.view(_campaign(), province_id) if _campaign().active() else {}

## action: &"trade", &"gift", &"envoy", &"protect", &"absorb", &"demand", &"attack"
## Returns {"ok", "message", "eta_days"?, "en_route"?}. Envoys/gifts/trade/demands/protection
## ride there first (effect lands on arrival). &"attack" dispatches an army (get_armies()).
func province_action(province_id: String, action: StringName) -> Dictionary:
	if not _campaign().active():
		return {"ok": false, "message": ""}
	var r: Dictionary
	if province_id == "rival_capital" and action == &"attack":
		r = SimRealm.attack_rival_capital(_campaign())
	else:
		r = SimRealm.action(_campaign(), province_id, action)
	_flush()
	return r

## [{action:StringName, label:String, cost_text:String, enabled:bool, reason:String}]
func get_province_actions(province_id: String) -> Array[Dictionary]:
	return SimRealm.actions(_campaign(), province_id) if _campaign().active() else _empty()

## {name, house_name, colors, strength, stance_text, claimant:bool}
func get_rival() -> Dictionary:
	return SimRealm.rival_view(_campaign()) if _campaign().active() else {}

# ---------------------------------------------------------------- war
## Builds a battle setup dict (see docs/ARCHITECTURE.md "Battle contract").
func make_battle_setup(province_id: String, player_attacking: bool) -> Dictionary:
	if not _campaign().active():
		return {}
	var s: Dictionary = SimWar.make_setup(_campaign(), province_id, player_attacking)
	_flush()
	return s

func apply_battle_result(result: Dictionary) -> void:
	if not _campaign().active():
		return
	SimWar.apply_result(_campaign(), result)
	_flush()

# ---------------------------------------------------------------- persistence
func to_save_dict() -> Dictionary:
	return SimSave.to_dict(_campaign())

func from_save_dict(d: Dictionary) -> void:
	SimSave.from_dict(_campaign(), d)
	last_battle_setup = {}

# ================================================================ additions
# Documented in docs/ARCHITECTURE.md "Game API additions".

## Can a building go here? {"ok": bool, "reason": String} (for ghost tinting).
func can_place_building(def_id: String, pos: Vector3, rot_y: float = 0.0) -> Dictionary:
	if not _campaign().active():
		return {"ok": false, "reason": "No campaign."}
	return SimEconomy.can_place(_campaign(), def_id, pos, rot_y)

## Raised troops: [{troop_id, name, role, count, model}]
func get_army() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not _campaign().active():
		return out
	for t: String in SimWar.TROOP_ORDER:
		var td: Dictionary = _campaign().defs.ref("troops", t)
		out.append({"troop_id": t, "name": String(td.get("name", t)), "role": String(td.get("role", "")),
			"count": _campaign().army_count(t), "model": String(td.get("model", "knight"))})
	return out

## [{troop_id, name, cost:{gold,iron,manpower}, cost_text, unlocked:bool, reason}]
func get_recruit_options() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var c: SimCampaign = _campaign()
	if not c.active():
		return out
	for t: String in SimWar.TROOP_ORDER:
		var cost: Dictionary = SimEconomy.troop_cost(c, t)
		var parts: Array[String] = []
		for k: String in cost:
			if float(cost[k]) > 0.0:
				parts.append("%s %s" % [str(snappedf(float(cost[k]), 0.1)), k.capitalize()])
		var unlocked: bool = SimEconomy.troop_unlocked(c, t)
		out.append({"troop_id": t, "name": String(c.defs.ref("troops", t).get("name", t)), "cost": cost,
			"cost_text": ", ".join(parts), "unlocked": unlocked,
			"reason": "" if unlocked else "Absorb the Horse Plains to breed warhorses."})
	return out

## Raise troops: spends gold/iron and takes able men off their jobs. {"ok","message"}
func recruit(troop_id: String, count: int) -> Dictionary:
	if not _campaign().active():
		return {"ok": false, "message": ""}
	var r: Dictionary = SimEconomy.recruit(_campaign(), troop_id, count)
	_flush()
	return r

## Send soldiers home; they rejoin the workforce. {"ok","message"}
func dismiss_troops(troop_id: String, count: int) -> Dictionary:
	if not _campaign().active():
		return {"ok": false, "message": ""}
	var r: Dictionary = SimEconomy.dismiss(_campaign(), troop_id, count)
	_flush()
	return r

## Choose who leads the next battle ("" = the Marshal). Returns false if not a free general.
func set_field_general(char_id: String) -> bool:
	var c: SimCampaign = _campaign()
	if not c.active():
		return false
	if char_id != "":
		var ch: Dictionary = c.ch(char_id)
		if ch.is_empty() or String(ch["status"]) != "free" or String(ch["side"]) != "player":
			return false
	c.s["field_general"] = char_id
	return true

## {id, name, doctrine, skill} of whoever would lead the next battle.
func get_field_general() -> Dictionary:
	return SimWar.player_general(_campaign()) if _campaign().active() else {}

## {"player": {id:"capital", name, map_pos:Vector2}, "rival": {id:"rival_capital", name, map_pos, defeated}}
## Province actions accept "rival_capital" with &"attack" to besiege Blackmere.
func get_capitals() -> Dictionary:
	return SimRealm.capitals(_campaign()) if _campaign().active() else {}

## {id, name, lines:[String], active:bool, days_left:int} or {} if none.
func get_crisis() -> Dictionary:
	var c: SimCampaign = _campaign()
	if not c.active():
		return {}
	var cr: Dictionary = c.s["crisis"]
	if cr.is_empty():
		return {}
	var cd: Dictionary = c.defs.ref("crises", String(cr["id"]))
	return {"id": String(cr["id"]), "name": String(cd.get("name", "")), "lines": (cd.get("lines", []) as Array).duplicate(),
		"active": bool(cr.get("active", false)), "days_left": maxi(0, int(cr.get("ends_day", 0)) - c.day())}

## Recent notification log, newest last: [{day, text, kind}]
func get_log() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if _campaign().active():
		for e: Variant in _campaign().s.get("log", []):
			out.append((e as Dictionary).duplicate())
	return out

## True once the rival's capital has fallen.
func is_victory() -> bool:
	return _campaign().active() and bool((_campaign().s["flags"] as Dictionary).get("victory", false))

## Resolves a battle setup without the 3D scene (auto-resolve button, tests).
## Returns a result dict in the §6 shape; does NOT apply it.
func quick_resolve_battle(setup: Dictionary) -> Dictionary:
	if not _campaign().active():
		return {}
	return SimWar.quick_resolve(_campaign(), setup)

# ---------------------------------------------------------------- tutorial
## The guided tutorial's practice realm (fixed seed, Morcant asleep, easy
## battles). See sim/sim_tutorial.gd.
func new_tutorial_campaign() -> void:
	last_battle_setup = {}
	SimTutorial.new_campaign(_campaign())
	_flush()

func is_tutorial_campaign() -> bool:
	return SimTutorial.active(_campaign())

## Scripted tutorial beats: &"letter" (arg = petition id), &"raiders",
## &"battle" (emits battle_requested now), &"stock". Practice realm only.
func tutorial_event(event: StringName, arg: String = "") -> Dictionary:
	var c: SimCampaign = _campaign()
	if not SimTutorial.active(c):
		return {"ok": false}
	var out: Dictionary = {"ok": true}
	match event:
		&"letter":
			out["id"] = SimTutorial.send_letter(c, arg)
		&"raiders":
			out["id"] = SimTutorial.send_raiders(c)
		&"battle":
			var setup: Dictionary = SimTutorial.battle_setup(c)
			out["ok"] = not setup.is_empty()
			if out["ok"]:
				c.emit("battle_requested", [setup])
		&"stock":
			SimTutorial.stock(c)
		_:
			out["ok"] = false
	_flush()
	return out

## Ends the current campaign (back to main menu). Does not delete saves.
func clear_campaign() -> void:
	_campaign().s = {}
	_campaign().events.clear()
	last_battle_setup = {}

## The Royal Codex: {"houses": [...], "people": [...], "provinces": [...], "lore": [...]}.
## Filtered by intel: nothing the player has not learned is included. Re-read on open.
func get_codex() -> Dictionary:
	if not _campaign().active():
		return {"houses": [], "people": [], "provinces": [], "lore": []}
	var d: Dictionary = SimCodex.build(_campaign())
	_flush()
	return d

## Intelligence actions on a foreign house: [{action, label, cost_text, enabled, reason}]
## actions: &"plant_spy", &"recall_spy", &"send_envoy".
func get_intel_actions(house_id: String) -> Array[Dictionary]:
	return SimIntel.actions(_campaign(), house_id) if _campaign().active() else _empty()

## Performs an intel action. Returns {"ok": bool, "message": String}.
func intel_action(house_id: String, action: StringName) -> Dictionary:
	if not _campaign().active():
		return {"ok": false, "message": ""}
	var r: Dictionary = SimIntel.action(_campaign(), house_id, action)
	_flush()
	return r

# ---------------------------------------------------------------- land: parcels & fiefs
## Parcels of the realm (province_id "" = all). See ARCHITECTURE.md "Parcels & fiefs".
func get_parcels(province_id: String = "") -> Array[Dictionary]:
	return SimLand.parcels_view(_campaign(), province_id) if _campaign().active() else _empty()

func get_fiefs() -> Array[Dictionary]:
	return SimLand.fiefs_view(_campaign()) if _campaign().active() else _empty()

func get_fief(fief_id: String) -> Dictionary:
	return SimLand.fief_view(_campaign(), fief_id) if _campaign().active() else {}

## Carve crown parcels into a new, lordless fief. {ok, message, fief_id}
func create_fief(parcel_ids: Array) -> Dictionary:
	return _land_call(func() -> Dictionary: return SimLand.create(_campaign(), parcel_ids))

func edit_fief(fief_id: String, parcel_ids: Array) -> Dictionary:
	return _land_call(func() -> Dictionary: return SimLand.edit(_campaign(), fief_id, parcel_ids))

## Only a fief without a lord can be dissolved.
func dissolve_fief(fief_id: String) -> Dictionary:
	return _land_call(func() -> Dictionary: return SimLand.dissolve(_campaign(), fief_id))

## Who could hold it: [{id, name, kind council|general|noble|commoner, traits, loyalty, ambition, text, portrait}]
func get_lord_candidates(fief_id: String = "") -> Array[Dictionary]:
	return SimLand.candidates(_campaign(), fief_id) if _campaign().active() else _empty()

## contract {tax_share 0..0.5, levy_share 0..0.5, title}. char_id may be "commoner:N". {ok, message, reactions}
func grant_fief(fief_id: String, char_id: String, contract: Dictionary = {}) -> Dictionary:
	return _land_call(func() -> Dictionary: return SimLand.grant(_campaign(), fief_id, char_id, contract))

func revoke_fief(fief_id: String) -> Dictionary:
	return _land_call(func() -> Dictionary: return SimLand.revoke(_campaign(), fief_id))

func set_fief_contract(fief_id: String, contract: Dictionary) -> Dictionary:
	return _land_call(func() -> Dictionary: return SimLand.set_contract(_campaign(), fief_id, contract))

func get_castle(fief_id: String) -> Dictionary:
	return SimLand.castle_view(_campaign(), fief_id) if _campaign().active() else {}

## The King names (or renames) a castle directly.
func name_castle(fief_id: String, castle_name: String) -> Dictionary:
	return _land_call(func() -> Dictionary: return SimLand.rename_castle(_campaign(), fief_id, castle_name))

## Answer the lord's proposed name. accept=false + new_name = the crown names it.
func approve_castle_name(fief_id: String, accept: bool, new_name: String = "") -> Dictionary:
	return _land_call(func() -> Dictionary: return SimLand.approve_name(_campaign(), fief_id, accept, new_name))

func _land_call(f: Callable) -> Dictionary:
	if not _campaign().active():
		return {"ok": false, "message": ""}
	var r: Dictionary = f.call()
	_flush()
	return r

# ---------------------------------------------------------------- housing
## hovel -> house (Cottage) -> townhouse. Pays the cost difference. {ok, message}
func upgrade_building(uid: int) -> Dictionary:
	return _land_call(func() -> Dictionary: return SimEconomy.upgrade(_campaign(), uid))

## Squatters beyond housing: {count:int (shacks), people:int, severity:0..1}
func get_shanties() -> Dictionary:
	if not _campaign().active():
		return {"count": 0, "people": 0, "severity": 0.0}
	return SimEconomy.shanties(_campaign())

# ---------------------------------------------------------------- roads & travel
## [{a, b, a_pos, b_pos, wear 0..100, level 0..3, level_name, old_way}]
func get_roads() -> Array[Dictionary]:
	return SimRoads.roads_view(_campaign()) if _campaign().active() else _empty()

## Visible movers: [{id, kind army|caravan|travelers|convoy|courier|progress, owner, from_pos, to_pos,
##   pos, path:[Vector2], progress 0..1, size}]
func get_travelers() -> Array[Dictionary]:
	return SimRoads.travelers_view(_campaign()) if _campaign().active() else _empty()

## Days to travel between two places (province ids, "capital", "rival_capital", parcel ids, "fief:<id>").
func travel_days(from_id: String, to_id: String) -> float:
	if not _campaign().active():
		return 0.0
	return snappedf(SimRoads.days_between(_campaign(), from_id, to_id), 0.1)

## Armies on the map (yours, seen/rumoured enemies, your home garrison). See ARCHITECTURE.md.
func get_armies() -> Array[Dictionary]:
	return SimArmies.armies_view(_campaign()) if _campaign().active() else _empty()

## troops {} = everyone at home. {ok, message, eta_days, army_id}
func dispatch_army(general_id: String, troops: Dictionary, dest_id: String) -> Dictionary:
	return _land_call(func() -> Dictionary: return SimArmies.dispatch(_campaign(), general_id, troops, dest_id))

func redirect_army(army_id: String, dest_id: String) -> Dictionary:
	return _land_call(func() -> Dictionary: return SimArmies.redirect(_campaign(), army_id, dest_id))

func recall_army(army_id: String) -> Dictionary:
	return _land_call(func() -> Dictionary: return SimArmies.recall(_campaign(), army_id))

## The King tours a friendly province. {ok, message, eta_days}
func royal_progress(province_id: String) -> Dictionary:
	return _land_call(func() -> Dictionary: return SimArmies.start_progress(_campaign(), province_id))

func end_progress() -> Dictionary:
	return _land_call(func() -> Dictionary: return SimArmies.end_progress(_campaign()))

## {active:false} or {active, state, dest, dest_name, pos, eta_days, days_left, letter_delay_days}
func get_progress() -> Dictionary:
	return SimArmies.progress_view(_campaign()) if _campaign().active() else {"active": false}

func _empty() -> Array[Dictionary]:
	var a: Array[Dictionary] = []
	return a
