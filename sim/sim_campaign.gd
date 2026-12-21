class_name SimCampaign
extends RefCounted
## Whole mutable campaign state + shared helpers. Pure logic: no Nodes.
## State `s` is kept JSON-native (numbers, strings, arrays, dictionaries;
## colours as html strings, vectors as arrays) so saving is a deep copy.
## Signals are queued in `events` and flushed to EventBus by the Game autoload.

const STATE_VERSION: int = 1
const DAYS_PER_MONTH: int = 30
const DAYS_PER_SEASON: int = 90
const SEASONS: Array[String] = ["Spring", "Summer", "Autumn", "Winter"]
const RESOURCE_IDS: Array[String] = ["food", "fun", "lumber", "stone", "gold", "iron", "manpower", "order"]
const FACTION_IDS: Array[String] = ["nobles", "commoners", "merchants", "clergy", "army"]
const SEATS: Array[String] = ["marshal", "coin", "spymaster", "steward"]
const SEAT_NAMES: Dictionary = {"marshal": "Marshal", "coin": "Master of Coin", "spymaster": "Spymaster", "steward": "Steward"}
const BASE_RADIUS: float = 40.0
const RADIUS_PER_PROVINCE: float = 15.0

var defs: SimDefs
var s: Dictionary = {}
var rng: RandomNumberGenerator = RandomNumberGenerator.new()
## Queued signals: [{"sig": String, "args": Array}]
var events: Array[Dictionary] = []
## When true, nothing is queued (used for dry-run projections).
var silent: bool = false

func _init(p_defs: SimDefs) -> void:
	defs = p_defs

func active() -> bool:
	return not s.is_empty()

# ------------------------------------------------------------------ events
func emit(sig: String, args: Array = []) -> void:
	if silent:
		return
	events.append({"sig": sig, "args": args})

func notify(text: String, kind: String = "info") -> void:
	emit("notify", [text, StringName(kind)])
	if silent:
		return
	var entries: Array = s.get("log", [])
	entries.append({"day": day(), "text": text, "kind": kind})
	while entries.size() > 40:
		entries.pop_front()
	s["log"] = entries

func hint(hint_id: String) -> void:
	var flags: Dictionary = s["flags"]
	var shown: Array = flags.get("hints", [])
	if shown.has(hint_id):
		return
	shown.append(hint_id)
	flags["hints"] = shown
	emit("tutorial_hint", [hint_id])

func take_events() -> Array[Dictionary]:
	var out: Array[Dictionary] = events
	events = []
	return out

# ------------------------------------------------------------------ rng
func rf() -> float:
	return rng.randf()

func ri(a: int, b: int) -> int:
	return rng.randi_range(a, b)

func chance(p: float) -> bool:
	return rng.randf() < p

func pick(arr: Array) -> Variant:
	if arr.is_empty():
		return null
	return arr[rng.randi_range(0, arr.size() - 1)]

func shuffled(arr: Array) -> Array:
	var a: Array = arr.duplicate()
	for i: int in range(a.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var t: Variant = a[i]
		a[i] = a[j]
		a[j] = t
	return a

# ------------------------------------------------------------------ time
func day() -> int:
	return int(s.get("day", 0))

func month() -> int:
	return day() / DAYS_PER_MONTH

func date_text() -> String:
	var d: int = day()
	var season: String = SEASONS[(d / DAYS_PER_SEASON) % 4]
	var year: int = d / (DAYS_PER_SEASON * 4) + 1
	return "%s, Year %d — Day %d" % [season, year, d % DAYS_PER_SEASON + 1]

# ------------------------------------------------------------------ resources
func res(id: String) -> float:
	if id == "manpower":
		return float(manpower())
	var r: Dictionary = s["res"]
	return float(r.get(id, 0.0))

func set_res(id: String, v: float) -> void:
	if id == "manpower":
		return
	var r: Dictionary = s["res"]
	if id == "order" or id == "fun":
		v = clampf(v, 0.0, 100.0)
	r[id] = maxf(0.0, snappedf(v, 0.01))

func add_res(id: String, amt: float) -> void:
	if id == "manpower":
		# Men taken for service (or returned): comes out of the civilian population.
		add_civilians(amt)
		return
	set_res(id, res(id) + amt)

func civilians() -> float:
	return float((s["pop"] as Dictionary).get("civilians", 0.0))

func add_civilians(amt: float) -> void:
	var p: Dictionary = s["pop"]
	p["civilians"] = maxf(0.0, snappedf(civilians() + amt, 0.01))

func soldiers() -> int:
	var total: int = 0
	var a: Dictionary = s["army"]
	for t: String in a:
		total += int(a[t])
	return total

## Player troops marching on the map (not at home), by troop id.
func field_troops() -> Dictionary:
	var out: Dictionary = {}
	for a: Variant in (s.get("armies", {}) as Dictionary).get("list", []):
		var ad: Dictionary = a
		if String(ad["owner"]) != "player":
			continue
		var tr: Dictionary = ad["troops"]
		for t: String in tr:
			out[t] = int(out.get(t, 0)) + int(tr[t])
	return out

## Every soldier the crown pays: at home plus in the field.
func all_soldiers() -> int:
	var total: int = soldiers()
	var ft: Dictionary = field_troops()
	for t: String in ft:
		total += int(ft[t])
	return total

## Able men who could be raised without emptying the town entirely.
func manpower() -> int:
	return int(floor(civilians() * 0.3))

func army_count(troop_id: String) -> int:
	return int((s["army"] as Dictionary).get(troop_id, 0))

func add_troops(troop_id: String, n: int) -> void:
	var a: Dictionary = s["army"]
	a[troop_id] = maxi(0, army_count(troop_id) + n)

# ------------------------------------------------------------------ factions
func approval(fid: String) -> float:
	return float((s["factions"] as Dictionary).get(fid, 50.0))

## Changes approval; returns a reaction dict and (optionally) emits faction_reaction.
func faction_add(fid: String, delta: float, text: String = "", react: bool = false) -> Dictionary:
	var f: Dictionary = s["factions"]
	if not f.has(fid) or is_zero_approx(delta):
		return {}
	f[fid] = clampf(snappedf(approval(fid) + delta, 0.01), 0.0, 100.0)
	var r: Dictionary = {"faction": fid, "delta": delta, "text": text}
	if react:
		emit("faction_reaction", [fid, delta, text])
	return r

func avg_approval() -> float:
	var t: float = 0.0
	for fid: String in FACTION_IDS:
		t += approval(fid)
	return t / float(FACTION_IDS.size())

# ------------------------------------------------------------------ characters
func ch(id: String) -> Dictionary:
	return (s["chars"] as Dictionary).get(id, {})

func char_ids() -> Array[String]:
	var out: Array[String] = []
	for id: String in s["chars"]:
		out.append(id)
	return out

func seat_holder(seat: String) -> String:
	return String((s["council"] as Dictionary).get(seat, ""))

func seat_holder_char(seat: String) -> Dictionary:
	var id: String = seat_holder(seat)
	return ch(id) if id != "" else {}

## Effective skill of a seat holder (0 if empty). Disloyal servants underperform.
func seat_skill(seat: String) -> float:
	var c: Dictionary = seat_holder_char(seat)
	if c.is_empty() or String(c["status"]) != "free":
		return 0.0
	var sk: float = float(c["skill"])
	for t: Variant in c["traits"]:
		sk += float(defs.ref("traits", String(t)).get("skill_mod", 0.0))
	var loyal_factor: float = 0.6 + clampf(float(c["loyalty"]), 0.0, 100.0) / 250.0
	return clampf(sk * loyal_factor, 0.0, 1.0)

func change_loyalty(id: String, delta: float) -> void:
	var c: Dictionary = ch(id)
	if c.is_empty():
		return
	c["loyalty"] = clampf(snappedf(float(c["loyalty"]) + delta, 0.01), 0.0, 100.0)
	emit("character_changed", [id])

func change_ambition(id: String, delta: float) -> void:
	var c: Dictionary = ch(id)
	if c.is_empty():
		return
	c["ambition"] = clampf(snappedf(float(c["ambition"]) + delta, 0.01), 0.0, 100.0)
	emit("character_changed", [id])

func clear_seat_of(id: String) -> String:
	var council: Dictionary = s["council"]
	for seat: String in SEATS:
		if String(council.get(seat, "")) == id:
			council[seat] = ""
			var c: Dictionary = ch(id)
			if not c.is_empty():
				c["seat"] = ""
			emit("council_changed")
			return seat
	return ""

func has_trait(id: String, trait_id: String) -> bool:
	var c: Dictionary = ch(id)
	return not c.is_empty() and (c["traits"] as Array).has(trait_id)

func trait_mult(id: String, key: String) -> float:
	var m: float = 1.0
	var c: Dictionary = ch(id)
	if c.is_empty():
		return m
	for t: Variant in c["traits"]:
		m *= float(defs.ref("traits", String(t)).get(key, 1.0))
	return m

func secret_def(id: String) -> Dictionary:
	var c: Dictionary = ch(id)
	if c.is_empty():
		return {}
	if String(c.get("secret_id", "")) == "":
		var own: Dictionary = c.get("own_secret", {})
		if own.has("text"):
			return {"id": "own", "kind": "scandal", "severity": int(own.get("severity", 1)), "plot": false, "text": String(own["text"])}
		return {}
	for sd: Variant in defs.doc_ref("characters").get("secret_pool", []):
		if String((sd as Dictionary)["id"]) == String(c["secret_id"]):
			return sd
	return {}

# ------------------------------------------------------------------ buildings
func building_count(def_id: String) -> int:
	var n: int = 0
	for b: Variant in s["buildings"]:
		if String((b as Dictionary)["def_id"]) == def_id:
			n += 1
	return n

func has_building(def_id: String) -> bool:
	return building_count(def_id) > 0

# ------------------------------------------------------------------ provinces & edicts
func prov(id: String) -> Dictionary:
	return (s["provinces"] as Dictionary).get(id, {})

func province_ids() -> Array[String]:
	var out: Array[String] = []
	for id: String in defs.ids("provinces"):
		if (s["provinces"] as Dictionary).has(id):
			out.append(id)
	return out

func player_absorbed() -> Array[String]:
	var out: Array[String] = []
	for id: String in province_ids():
		if String(prov(id)["owner"]) == "player":
			out.append(id)
	return out

func is_loyal_to_player(id: String) -> bool:
	var p: Dictionary = prov(id)
	return String(p["owner"]) == "independent" and float(p["loyalty"]) >= 50.0 and float(p["loyalty"]) > float(p["rival_loyalty"])

func buildable_radius() -> float:
	return BASE_RADIUS + RADIUS_PER_PROVINCE * float(player_absorbed().size())

func edict_active(id: String) -> bool:
	return (s["edicts"] as Array).has(id)

func edict_sum(key: String) -> float:
	var t: float = 0.0
	for e: Variant in s["edicts"]:
		t += float(defs.ref("edicts", String(e)).get(key, 0.0))
	return t

func edict_mult(key: String) -> float:
	var m: float = 1.0
	for e: Variant in s["edicts"]:
		m *= float(defs.ref("edicts", String(e)).get(key, 1.0))
	return m

func boon() -> Dictionary:
	return defs.ref("boons", String((s["house"] as Dictionary)["boon_id"]))

func crisis_def() -> Dictionary:
	var cr: Dictionary = s.get("crisis", {})
	if cr.is_empty() or not bool(cr.get("active", false)):
		return {}
	return defs.ref("crises", String(cr["id"]))

func trade_mult() -> float:
	var m: float = float(boon().get("trade_mult", 1.0)) * edict_mult("trade_mult")
	for pid: String in player_absorbed():
		m += float(defs.ref("provinces", pid).get("absorption_benefits", {}).get("trade_bonus", 0.0))
	if approval("merchants") < 25.0:
		m *= 0.8
	return m

func rival() -> Dictionary:
	return s["rival"]

func add_troops_rival(troop_id: String, n: int) -> void:
	var a: Dictionary = rival()["army"]
	a[troop_id] = maxi(0, int(a.get(troop_id, 0)) + n)

func rival_strength() -> int:
	var total: int = 0
	var a: Dictionary = rival()["army"]
	for t: String in a:
		total += int(a[t])
	return total

func is_over() -> bool:
	return bool((s.get("game_over", {}) as Dictionary).get("over", false))

func set_game_over(reason: String, text: String) -> void:
	if is_over():
		return
	s["game_over"] = {"over": true, "reason": reason, "text": text}
	emit("game_over", [StringName(reason), text])

## Fills {tokens} in player-facing text.
func fmt(text: String) -> String:
	var h: Dictionary = s["house"]
	var marshal: Dictionary = seat_holder_char("marshal")
	return text.format({
		"house": String(h["name"]),
		"rival_house": String(rival().get("name", "")),
		"ruler": String(ch(String(h["ruler_id"])).get("name", "the Lord")),
		"marshal_name": String(marshal.get("name", "Your Marshal")),
	})
