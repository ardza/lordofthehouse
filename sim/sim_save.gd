class_name SimSave
extends RefCounted
## Campaign state <-> JSON-safe Dictionary. The output of to_dict() is already
## in the exact shape JSON parsing produces (all numbers float), so
## to_dict() -> JSON -> from_dict() -> to_dict() is an identity.

static func to_dict(c: SimCampaign) -> Dictionary:
	if not c.active():
		return {}
	var d: Dictionary = c.s.duplicate(true)
	d["rng_state"] = str(c.rng.state)
	d["rng_seed"] = str(c.rng.seed)
	var parsed: Variant = JSON.parse_string(JSON.stringify(d, "", true, true))
	return parsed if parsed is Dictionary else {}

static func from_dict(c: SimCampaign, d: Dictionary) -> void:
	if d.is_empty():
		c.s = {}
		return
	var s: Dictionary = d.duplicate(true)
	c.rng = RandomNumberGenerator.new()
	c.rng.seed = String(s.get("rng_seed", "0")).to_int()
	c.rng.state = String(s.get("rng_state", "0")).to_int()
	s.erase("rng_state")
	s.erase("rng_seed")
	_ints(s, ["day", "next_uid", "battle_count", "seed"])
	for b: Variant in s.get("buildings", []):
		_ints(b, ["uid"])
	_int_values(s.get("army", {}))
	var r: Dictionary = s.get("rival", {})
	_int_values(r.get("army", {}))
	_ints(r, ["truce_until"])
	for pid: Variant in s.get("provinces", {}):
		var p: Dictionary = (s["provinces"] as Dictionary)[pid]
		_ints(p, ["garrison", "protected_until", "trade_until"])
		_int_values(p.get("cooldowns", {}))
	s.erase("petition")
	var court: Dictionary = s.get("court", {})
	_ints(court, ["next_day", "next_id"])
	for it: Variant in court.get("docket", []):
		_ints(it, ["arrived", "deadline"])
	for e: Variant in court.get("chronicle", []):
		_ints(e, ["day"])
	for e: Variant in court.get("delegations", []):
		_ints(e, ["day", "verdict"])
	_ints(s.get("epithets", {}), ["earned_day"])
	_ints(s.get("crisis", {}), ["ends_day"])
	_ints(s.get("stats", {}), ["months", "battles_won", "battles_lost"])
	var pb: Dictionary = s.get("pending_battle", {})
	_ints(pb, ["militia", "day"])
	_int_values(pb.get("sent", {}))
	_int_values(pb.get("enemy_sent", {}))
	_ints(s.get("stats", {}), ["last_rival_battle_day"])
	var intel: Dictionary = s.get("intel", {})
	_ints(intel, ["last_wins"])
	for hid: Variant in intel.get("houses", {}):
		_ints((intel["houses"] as Dictionary)[hid], ["spy_since", "envoy_until"])
	for it: Variant in court.get("docket", []):
		_ints(it, ["reaches"])
	var land: Dictionary = s.get("land", {})
	_ints(land, ["next_fief", "next_lord", "pool_day"])
	for fid: Variant in land.get("fiefs", {}):
		var f: Dictionary = (land["fiefs"] as Dictionary)[fid]
		_ints(f, ["granted_day", "rebel_since"])
		_ints(f.get("castle", {}), ["stage_day"])
	var roads: Dictionary = s.get("roads", {})
	_ints(roads, ["next_id"])
	for t: Variant in roads.get("travelers", []):
		_ints(t, ["seg", "size", "day"])
	var armies: Dictionary = s.get("armies", {})
	_ints(armies, ["next_id"])
	_ints(armies.get("progress", {}), ["since", "day"])
	for a: Variant in armies.get("list", []):
		_ints(a, ["seg", "size", "day", "stay_until", "warned_day"])
		_int_values((a as Dictionary).get("troops", {}))
	_fill_defaults(s)
	c.s = s
	if not s.has("intel"):
		SimIntel.init(c)
	SimLayout.ensure(c)
	if not s.has("land"):
		SimLand.st(c)
	if not s.has("roads"):
		SimRoads.init(c)
	if not s.has("armies"):
		SimArmies.st(c)
	c.events.clear()

static func _ints(d: Variant, keys: Array) -> void:
	if not (d is Dictionary):
		return
	var dd: Dictionary = d
	for k: Variant in keys:
		if dd.has(k):
			dd[k] = int(dd[k])

static func _int_values(d: Variant) -> void:
	if not (d is Dictionary):
		return
	var dd: Dictionary = d
	for k: Variant in dd.keys():
		dd[k] = int(dd[k])

## Keys added after version 1 get defaults here so older saves keep loading.
static func _fill_defaults(s: Dictionary) -> void:
	var defaults: Dictionary = {"edicts": [], "pending_battle": {}, "field_general": "", "log": [], "lore_known": [],
		"flags": {"hints": [], "victory": false, "traitor_gates": ""},
		"stats": {"months": 0, "battles_won": 0, "battles_lost": 0}}
	for k: String in defaults:
		if not s.has(k):
			s[k] = defaults[k]
