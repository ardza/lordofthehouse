class_name CourtApi
extends RefCounted
## UI-side adapter for "The Docket & The Hall". Reads the simulation's court
## API (get_docket / get_hearing / resolve_hearing / docket_action / get_wit /
## get_chronicle / get_epithet ...) and reshapes it for the screens.
##
## Shapes the screens read:
##   letter  {id, title, sender, seal:{primary, secondary, emblem}, seal_name,
##            urgency:"low"|"normal"|"pressing"|"urgent", days_left, summary, status, portrait}
##   hearing {id, title, petitioner (name), petitioner_house, portrait, companions, seal, lines:[<=3],
##            verdicts:[{label, hint}],
##            council:[{char_id, name, seat, portrait, line, backs, motive}],
##            crowd:[{faction, name, leans:[-1..1 per verdict], silent}],
##            gambits:[{id, label, desc, cost (Royal Wit), cost_text, enabled, reason}], wit, wit_max}
##   result  {ok, message, lines:[...], effects:[{text, good}], effects_text,
##            reactions:[{faction, delta}], crowd, duel:{a:{name, model}, b:{name, model}, winner:"a"|"b"}}

const SEAT_NAMES: Dictionary = {"marshal": "Marshal", "coin": "Master of Coin", "spymaster": "Spymaster", "steward": "Steward"}
const WIT_MAX: int = 3
## Names the realm gives in scorn: the ceremony plays darker for these.
const SHAME_NAMES: Array[String] = ["cruel", "fickle", "absent", "butcher", "craven", "unlucky", "headsman", "gaoler",
	"ungrateful", "betrayer", "usurper", "taxman", "starver", "hated", "stormcrow", "unready", "kinslayer"]

static func has_sim() -> bool:
	return Game.has_method(&"get_docket")

static func wit() -> float:
	return float(Game.call(&"get_wit")) if Game.has_method(&"get_wit") else 0.0

# ------------------------------------------------------------- docket
static func docket() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not has_sim() or not Game.has_campaign():
		return out
	for x: Variant in Game.call(&"get_docket"):
		if not (x is Dictionary):
			continue
		var l: Dictionary = (x as Dictionary).duplicate()
		l["sender"] = UiStyle.s(l, "from")
		l["seal"] = seal(UiStyle.s(l, "seal"))
		if UiStyle.s(l, "urgency") != "urgent" and bool(l.get("major", false)):
			l["urgency"] = "pressing"
		out.append(l)
	return out

## "faction:clergy" / "house:morcant" -> {primary, secondary, emblem} for a wax seal.
static func seal(ref: String) -> Dictionary:
	var parts: PackedStringArray = ref.split(":")
	if parts.size() == 2 and parts[0] == "house" and Game.has_method(&"get_codex"):
		var codex: Dictionary = Game.call(&"get_codex")
		for h: Variant in UiStyle.arr(codex, "houses"):
			if h is Dictionary and UiStyle.s(h as Dictionary, "id") == parts[1]:
				var sg: Dictionary = UiStyle.dict(h as Dictionary, "sigil")
				if not sg.is_empty():
					return sg
	if parts.size() == 2 and parts[0] == "faction":
		var fc: Color = CrowdMeter.faction_color(parts[1])
		return {"primary": fc.darkened(0.45), "secondary": fc.lightened(0.35)}
	return {"primary": Color(0.5, 0.1, 0.1), "secondary": Color(0.9, 0.8, 0.6)}

## Seated, free councillors who could judge in the crown's name, each with
## the verdict they argued for in the Hall.
static func delegates(letter: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var h: Dictionary = hearing(UiStyle.s(letter, "id"))
	var verdicts: Array = UiStyle.arr(h, "verdicts")
	for c: Variant in UiStyle.arr(h, "council"):
		var cd: Dictionary = c
		var b: int = int(cd.get("backs", -1))
		var hint: String = str(SEAT_NAMES.get(UiStyle.s(cd, "seat"), ""))
		if b >= 0 and b < verdicts.size():
			hint += ". Argues: " + UiStyle.s(verdicts[b] as Dictionary, "label")
		out.append({"char_id": UiStyle.s(cd, "char_id"), "name": UiStyle.s(cd, "name"), "hint": hint})
	return out

static func delegate(letter_id: String, char_id: String) -> Dictionary:
	return _result(_dict(Game.call(&"docket_action", letter_id, &"delegate", char_id)))

## Set a letter aside unanswered. It stays on the docket until it rots.
static func ignore(letter_id: String) -> Dictionary:
	return _result(_dict(Game.call(&"docket_action", letter_id, &"ignore", "")))

static func hear(letter_id: String) -> Dictionary:
	return _dict(Game.call(&"docket_action", letter_id, &"hear", ""))

# ------------------------------------------------------------- hearing
static func hearing(letter_id: String) -> Dictionary:
	if not has_sim() or not Game.has_campaign():
		return {}
	var h: Dictionary = _dict(Game.call(&"get_hearing", letter_id))
	if h.is_empty():
		return {}
	var p: Variant = h.get("petitioner", "")
	if p is Dictionary:
		h["petitioner"] = UiStyle.s(p as Dictionary, "name")
		h["petitioner_house"] = UiStyle.s(p as Dictionary, "house")
		h["portrait"] = UiStyle.s(p as Dictionary, "portrait")
	var verdicts: Array = UiStyle.arr(h, "verdicts")
	var council: Array = []
	for w: Variant in UiStyle.arr(h, "whispers"):
		var wd: Dictionary = w
		var ch: Dictionary = Game.get_character(UiStyle.s(wd, "char_id"))
		council.append({"char_id": UiStyle.s(wd, "char_id"), "name": UiStyle.s(wd, "name"), "seat": UiStyle.s(wd, "seat"),
			"portrait": UiStyle.s(ch, "portrait"), "line": clean_advice(UiStyle.s(wd, "advice"), verdicts), "backs": int(wd.get("backs_verdict", -1)),
			"motive": UiStyle.s(wd, "motive_text")})
	h["council"] = council
	# Staging extras from the petition's own data: who else comes (animals)
	# and its seal (clergy petitioners come robed).
	var pdef: Dictionary = Data.get_def("petitions", UiStyle.s(h, "petition_id")) if UiStyle.s(h, "petition_id") != "" else {}
	if not h.has("companions"):
		h["companions"] = UiStyle.arr(pdef, "companions")
	if not h.has("seal"):
		h["seal"] = UiStyle.s(pdef, "seal")
	if not (h.get("crowd") is Array):
		# Older sims sent a {faction: lean} summary; newer ones send ready rows.
		h["crowd"] = crowd_entries(UiStyle.dict(h, "crowd"), UiStyle.dict(h, "crowd_wants"), verdicts.size(),
			verdict_factions(UiStyle.s(h, "petition_id"), verdicts.size(), verdicts))
	var gambits: Array = []
	for g: Variant in UiStyle.arr(h, "gambits"):
		var gd: Dictionary = (g as Dictionary).duplicate()
		var ct: String = UiStyle.s(gd, "cost_text")
		gd["desc"] = UiStyle.s(gd, "hint")
		gd["cost"] = int(ct.to_int()) if ct.contains("Wit") else 0
		gambits.append(gd)
	h["gambits"] = gambits
	h["wit"] = UiStyle.f(h, "wit", wit())
	h["wit_max"] = WIT_MAX
	return h

## The bubble adds its own quotation marks: drop the sim's quotes around
## verdict names and around the whole line.
static func clean_advice(line: String, verdicts: Array) -> String:
	var t: String = line
	for v: Variant in verdicts:
		var lb: String = UiStyle.s(v as Dictionary, "label")
		if lb != "":
			for q: Array in [["'", "'"], ["\"", "\""], ["\u2018", "\u2019"], ["\u201c", "\u201d"]]:
				t = t.replace(str(q[0]) + lb + str(q[1]), lb)
	t = t.strip_edges()
	for q2: String in ["\"", "\u201c", "\u201d"]:
		if t.begins_with(q2):
			t = t.substr(1)
		if t.ends_with(q2):
			t = t.left(t.length() - 1)
	return t.strip_edges()

## Each verdict's faction effects from the petition data: [{faction: delta}]
## (empty when the data can't be found).
static func verdict_factions(petition_id: String, n: int, sim_verdicts: Array = []) -> Array:
	# Prefer the sim's own per-verdict faction map when it supplies one.
	if sim_verdicts.size() == n and n > 0 and (sim_verdicts[0] as Dictionary).has("factions"):
		var own: Array = []
		for sv: Variant in sim_verdicts:
			own.append(UiStyle.dict(sv as Dictionary, "factions"))
		return own
	var out: Array = []
	var vs: Array = UiStyle.arr(Data.get_def("petitions", petition_id), "verdicts") if petition_id != "" else []
	if vs.size() != n:
		return out
	for v: Variant in vs:
		out.append(UiStyle.dict(UiStyle.dict(v as Dictionary, "effects"), "factions"))
	return out

## How each faction takes each verdict, -1 (against) .. +1 (for). Read from
## the verdicts' own faction effects when known; otherwise from the sim's
## summary (lean: + favours the first verdict, - the last; wants: best verdict).
static func crowd_entries(lean: Dictionary, wants: Dictionary, n: int, fx: Array = []) -> Array:
	var out: Array = []
	var factions: Dictionary = Game.get_factions()
	for fid: Variant in lean.keys():
		var l: float = float(lean[fid])
		var want: int = int(wants.get(fid, -1))
		var leans: Array = []
		var any: bool = false
		for i: int in n:
			var v: float = 0.0
			if fx.size() == n:
				var d: float = float((fx[i] as Dictionary).get(fid, 0.0))
				any = any or d != 0.0
				v = d / 8.0
			else:
				var t: float = float(i) / float(n - 1) if n > 1 else 0.0
				v = l * (1.0 - 2.0 * t)
				if i == want:
					v = maxf(v, maxf(absf(l), 0.3))
			leans.append(clampf(v, -1.0, 1.0))
		var silent: bool = not any if fx.size() == n else (absf(l) < 0.05 and want < 0)
		out.append({"faction": str(fid), "name": UiStyle.s(UiStyle.dict(factions, str(fid)), "name", UiStyle.humanize(str(fid))),
			"leans": leans, "silent": silent})
	return out

## choice: verdict index, or a gambit id (when `gambit` is set).
static func resolve(hearing_id: String, verdict: int, gambit: String = "") -> Dictionary:
	var h: Dictionary = hearing(hearing_id)
	var choice: Variant = gambit if gambit != "" else verdict
	var r: Dictionary = _result(_dict(Game.call(&"resolve_hearing", hearing_id, choice)))
	var duel: Dictionary = UiStyle.dict(r, "duel")
	if not duel.is_empty():
		r["duel"] = {"a": {"name": UiStyle.s(duel, "crown_champion"), "model": _champion_model()},
			"b": {"name": UiStyle.s(duel, "petitioner_champion"), "model": UiStyle.s(h, "portrait", "rogue_hooded")},
			"winner": "a" if UiStyle.s(duel, "winner") == "crown" else "b"}
	return r

static func _champion_model() -> String:
	var mid: String = UiStyle.s(Game.get_council(), "marshal")
	var m: String = UiStyle.s(Game.get_character(mid), "portrait") if mid != "" else ""
	return m if m != "" else "knight"

## Sim result {message, effects_text, verdict?, ok?} -> screen result.
## A hearing result without verdict or effects is a refusal ("No Royal Wit left").
static func _result(r: Dictionary) -> Dictionary:
	var out: Dictionary = r.duplicate()
	var fx: String = UiStyle.s(r, "effects_text")
	if not r.has("ok"):
		out["ok"] = r.has("verdict") or fx != "" or r.has("duel")
	var msg: String = UiStyle.s(r, "message")
	out["message"] = ""
	out["lines"] = Array(msg.split("\n", false))
	var fxl: Array[Dictionary] = effects(fx)
	out["effects"] = fxl
	var reactions: Array = []
	var factions: Dictionary = Game.get_factions()
	for e: Dictionary in fxl:
		for fid: Variant in factions.keys():
			var nm: String = UiStyle.s(factions[fid] as Dictionary, "name", UiStyle.humanize(str(fid)))
			var t: String = UiStyle.s(e, "text")
			if t.begins_with(nm + " "):
				reactions.append({"faction": str(fid), "delta": float(t.substr(nm.length() + 1).to_int())})
	out["reactions"] = reactions
	return out

## "+5 Gold, Commoners -3, Morcant angered" -> [{text, good}].
static func effects(text: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for part: String in text.split(",", false):
		var t: String = part.strip_edges()
		if t == "":
			continue
		var good: bool = true
		var m: RegEx = RegEx.create_from_string("(^|\\s)([+-])\\d")
		var hit: RegExMatch = m.search(t)
		if hit != null:
			good = hit.get_string(2) == "+"
		elif t.ends_with("angered") or t.ends_with("worse"):
			good = false
		# Rival or threat measures read the other way round.
		if t.to_lower().contains("aggression") or t.to_lower().contains("unrest"):
			good = not good
		out.append({"text": t, "good": good})
	return out

## Effect chips in a wrapping row.
static func effect_flow(fx: Array) -> HFlowContainer:
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override(&"h_separation", 10)
	flow.add_theme_constant_override(&"v_separation", 8)
	flow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for e: Variant in fx:
		flow.add_child(effect_chip(e))
	return flow

# ------------------------------------------------------------- chronicle
## [{id, title, date_text, text}], newest last.
static func chronicle() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not Game.has_method(&"get_chronicle") or not Game.has_campaign():
		return out
	var i: int = 0
	for x: Variant in Game.call(&"get_chronicle"):
		if x is Dictionary:
			var e: Dictionary = (x as Dictionary).duplicate()
			e["id"] = "chron:%d" % i
			e["date_text"] = UiStyle.s(e, "date")
			e["title"] = _headline(UiStyle.s(e, "text"))
			out.append(e)
		i += 1
	return out

static func _headline(text: String) -> String:
	var q: int = text.find("'")
	if q >= 0:
		var q2: int = text.find("'", q + 1)
		if q2 > q:
			return text.substr(q + 1, q2 - q - 1)
	var cut: int = text.find(".")
	var head: String = text.substr(0, cut) if cut > 0 else text
	return head if head.length() <= 48 else head.substr(0, 45) + "..."

# ------------------------------------------------------------- epithets
## The ruler's one permanent name, once the realm has given it (else {}):
## {name ("the Unbowed"), styled ("Lord Aldric Varn the Unbowed"), flavor,
##  reason, date_text, effects:[String], tone:"glory"|"shame"}.
static func epithet_info() -> Dictionary:
	if not Game.has_method(&"get_epithet") or not Game.has_campaign():
		return {}
	var d: Dictionary = _dict(Game.call(&"get_epithet")).duplicate()
	if UiStyle.s(d, "name") == "":
		return {}
	var styled: String = UiStyle.s(Game.get_player_house(), "display_title")
	d["styled"] = styled if styled.contains(UiStyle.s(d, "name")) else UiStyle.s(d, "name")
	d["effects"] = [UiStyle.s(d, "effect_text")] if UiStyle.s(d, "effect_text") != "" else []
	if d.has("earned_day"):
		d["date_text"] = _date_of(int(d["earned_day"]))
	d["tone"] = "shame" if SHAME_NAMES.has(UiStyle.s(d, "id")) else "glory"
	return d

static func _date_of(day: int) -> String:
	var season: String = SimCampaign.SEASONS[(day / SimCampaign.DAYS_PER_SEASON) % 4]
	return "%s, Year %d" % [season, day / (SimCampaign.DAYS_PER_SEASON * 4) + 1]

## An effect as a chip: "+5 Gold" or {text, good}.
static func effect_chip(e: Variant) -> PanelContainer:
	var d: Dictionary = e if e is Dictionary else (effects(str(e))[0] if str(e) != "" else {"text": "", "good": true})
	return UiStyle.chip(UiStyle.s(d, "text"), UiStyle.GOOD if bool(d.get("good", true)) else UiStyle.BAD)

## "" until the ruler has been named.
static func styled_ruler_name() -> String:
	return UiStyle.s(epithet_info(), "styled")

## What people are starting to call the ruler: [{name, hint, progress}] (2-3).
static func epithet_whispers() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not Game.has_method(&"get_epithet_progress") or not Game.has_campaign():
		return out
	for x: Variant in Game.call(&"get_epithet_progress"):
		if x is Dictionary and UiStyle.s(x as Dictionary, "name") != "":
			out.append(x)
	return out

## Every CharacterVisual model id the data uses for people (crowd extras).
static func people_models() -> Array[String]:
	var out: Array[String] = []
	for ch: Dictionary in Game.get_characters("all"):
		var m: String = UiStyle.s(ch, "portrait")
		if m != "" and not out.has(m):
			out.append(m)
	return out

static func _dict(v: Variant) -> Dictionary:
	return v if v is Dictionary else {}
