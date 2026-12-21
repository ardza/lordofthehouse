class_name CourtApi
extends RefCounted
## UI-side adapter for "The Docket & The Hall". Calls the simulation's court
## API when it exists and otherwise builds the same shapes from the older
## petition API, so the screens work before and after the sim lands.
##
## Shapes the screens read (all fields optional unless noted):
##   letter  {id*, title*, sender, house_id, faction, seal:{primary, secondary, emblem},
##            urgency:"low"|"normal"|"pressing"|"urgent", days_left:int (-1 = none),
##            summary, delegates:[{char_id, name, hint}]}
##   hearing {id*, letter_id, title, petitioner, portrait (CharacterVisual id), lines:[<=3],
##            verdicts*:[{label, hint}],
##            council:[{char_id, name, seat, portrait, line, backs:int, motive}],
##            crowd:[{faction, name, model, leans:[-1..1 per verdict]}],
##            gambits:[{id, label, desc, cost:int, enabled, reason}], wit:int, wit_max:int}
##   result  {ok, message, lines:[...], reactions:[{faction, delta, text}],
##            crowd:"cheer"|"murmur"|"jeer", duel:{a:{name, model}, b:{name, model}, winner:"a"|"b"},
##            chronicle_text, epithet, continue:bool, hearing:{...} (when the hearing goes on)}

const SEAT_FACTION: Dictionary = {"marshal": "nobles", "coin": "merchants", "steward": "commoners", "spymaster": "clergy"}
const SEAT_NAMES: Dictionary = {"marshal": "Marshal", "coin": "Master of Coin", "spymaster": "Spymaster", "steward": "Steward"}

static func has_sim() -> bool:
	return Game.has_method(&"get_docket")

# ------------------------------------------------------------- docket
static func docket() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if has_sim():
		var v: Variant = Game.call(&"get_docket")
		if v is Array:
			for x: Variant in v:
				if x is Dictionary:
					out.append(x)
		return out
	if not Game.has_campaign() or not Game.has_pending_petition():
		return out
	var p: Dictionary = Game.get_pending_petition()
	if p.is_empty():
		return out
	var lines: Array = UiStyle.arr(p, "lines")
	var hc: Dictionary = Game.get_house_colors("independent")
	out.append({"id": UiStyle.s(p, "id"), "title": UiStyle.s(p, "title", "A Petition"),
		"sender": UiStyle.s(p, "petitioner"), "urgency": "pressing" if bool(p.get("major", false)) else "normal",
		"days_left": -1, "summary": str(lines[0]) if not lines.is_empty() else "",
		"seal": {"primary": hc.get("primary", Color(0.5, 0.1, 0.1)), "secondary": hc.get("secondary", Color(0.9, 0.8, 0.6))}})
	return out

## Councillors who could rule in the King's stead, each with a likely-verdict hint.
static func delegates(letter: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for d: Variant in UiStyle.arr(letter, "delegates"):
		if d is Dictionary:
			out.append(d)
	if not out.is_empty() or has_sim():
		return out
	var h: Dictionary = hearing(UiStyle.s(letter, "id"))
	var verdicts: Array = UiStyle.arr(h, "verdicts")
	for c: Variant in UiStyle.arr(h, "council"):
		var cd: Dictionary = c
		var b: int = int(cd.get("backs", -1))
		var hint: String = ""
		if b >= 0 and b < verdicts.size():
			hint = "Would likely rule: " + UiStyle.s(verdicts[b] as Dictionary, "label")
		out.append({"char_id": UiStyle.s(cd, "char_id"), "name": UiStyle.s(cd, "name"), "hint": hint})
	return out

static func delegate(letter_id: String, char_id: String) -> Dictionary:
	if Game.has_method(&"docket_action"):
		return _dict(Game.call(&"docket_action", letter_id, &"delegate", char_id))
	# Before the sim: the delegate rules the way they said they would.
	var h: Dictionary = hearing(letter_id)
	var pick: int = 0
	var who: String = "Your councillor"
	for c: Variant in UiStyle.arr(h, "council"):
		if UiStyle.s(c as Dictionary, "char_id") == char_id:
			pick = maxi(0, int((c as Dictionary).get("backs", 0)))
			who = UiStyle.s(c as Dictionary, "name", who)
	var r: Dictionary = Game.resolve_petition(letter_id, pick)
	return {"ok": true, "message": "%s hears the matter in your stead." % who, "lines": [UiStyle.s(r, "message")],
		"effects_text": UiStyle.s(r, "effects_text")}

static func let_rot(letter_id: String) -> Dictionary:
	if Game.has_method(&"docket_action"):
		return _dict(Game.call(&"docket_action", letter_id, &"rot", ""))
	return {"ok": false, "message": "This matter cannot be ignored. Not yet."}

# ------------------------------------------------------------- hearing
static func hearing(letter_id: String) -> Dictionary:
	if Game.has_method(&"get_hearing"):
		return _dict(Game.call(&"get_hearing", letter_id))
	if not Game.has_campaign() or not Game.has_pending_petition():
		return {}
	var p: Dictionary = Game.get_pending_petition()
	if p.is_empty() or (letter_id != "" and UiStyle.s(p, "id") != letter_id):
		return {}
	var def: Dictionary = Data.get_def("petitions", UiStyle.s(p, "id"))
	var raw: Array = UiStyle.arr(def, "choices")
	var verdicts: Array = UiStyle.arr(p, "choices")
	var fx: Array = []   # faction -> delta, per verdict
	for i: int in verdicts.size():
		var e: Dictionary = UiStyle.dict(UiStyle.dict(raw[i] as Dictionary, "effects"), "factions") if i < raw.size() else {}
		fx.append(e)
	var factions: Dictionary = Game.get_factions()
	var crowd: Array = []
	for fid: Variant in factions.keys():
		var leans: Array = []
		var any: bool = false
		for e2: Variant in fx:
			var dv: float = float((e2 as Dictionary).get(fid, 0.0))
			any = any or dv != 0.0
			leans.append(clampf(dv / 5.0, -1.0, 1.0))
		crowd.append({"faction": str(fid), "name": UiStyle.s(factions[fid] as Dictionary, "name", UiStyle.humanize(str(fid))), "leans": leans, "silent": not any})
	var council: Array = []
	var seats: Dictionary = Game.get_council()
	for seat: String in ["marshal", "coin", "spymaster", "steward"]:
		var cid: String = UiStyle.s(seats, seat)
		if cid == "":
			continue
		var ch: Dictionary = Game.get_character(cid)
		var fac: String = str(SEAT_FACTION.get(seat, ""))
		var best: int = 0
		var best_v: float = -INF
		for i2: int in fx.size():
			var score: float = float((fx[i2] as Dictionary).get(fac, 0.0)) * 2.0
			for v2: Variant in (fx[i2] as Dictionary).values():
				score += float(v2) * 0.25
			if score > best_v:
				best_v = score
				best = i2
		var hint: String = UiStyle.s(verdicts[best] as Dictionary, "hint") if best < verdicts.size() else ""
		council.append({"char_id": cid, "name": UiStyle.s(ch, "name"), "seat": seat, "portrait": UiStyle.s(ch, "portrait"),
			"line": hint if hint != "" else "I would choose this, Majesty.", "backs": best})
	return {"id": UiStyle.s(p, "id"), "letter_id": UiStyle.s(p, "id"), "title": UiStyle.s(p, "title"),
		"petitioner": UiStyle.s(p, "petitioner"), "portrait": UiStyle.s(p, "portrait"), "lines": UiStyle.arr(p, "lines"),
		"verdicts": verdicts, "council": council, "crowd": crowd}

static func resolve(hearing_id: String, verdict: int, gambit: String = "") -> Dictionary:
	if Game.has_method(&"resolve_hearing"):
		return _dict(Game.call(&"resolve_hearing", hearing_id, verdict, gambit))
	if gambit != "":
		return {"ok": false, "message": "Your wit fails you today."}
	var r: Dictionary = Game.resolve_petition(hearing_id, verdict)
	var lines: Array = Array(UiStyle.s(r, "message").split("\n", false))
	return {"ok": true, "message": "", "lines": lines, "effects_text": UiStyle.s(r, "effects_text")}

# ------------------------------------------------------------- chronicle
static func chronicle() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if Game.has_method(&"get_chronicle"):
		var v: Variant = Game.call(&"get_chronicle")
		if v is Array:
			for x: Variant in v:
				if x is Dictionary:
					out.append(x)
	return out

# ------------------------------------------------------------- epithets
## The ruler's one permanent name, once the realm has given it (else {}).
## Normalised to {name ("the Unbowed"), styled ("Lord Varn the Unbowed"),
## reason, date_text, effects:[String], forced:bool, tone:"glory"|"shame"}.
static func epithet_info() -> Dictionary:
	if not Game.has_method(&"get_epithet") or not Game.has_campaign():
		return {}
	var v: Variant = Game.call(&"get_epithet")
	var d: Dictionary = {}
	if v is Dictionary:
		d = (v as Dictionary).duplicate()
	elif v is String and str(v) != "":
		d = {"name": str(v)}
	if UiStyle.s(d, "name") == "":
		return {}
	if UiStyle.s(d, "styled") == "":
		var ruler: Dictionary = Game.get_character(UiStyle.s(Game.get_player_house(), "ruler_id"))
		var rn: String = UiStyle.s(ruler, "name")
		d["styled"] = (rn + " " + UiStyle.s(d, "name")) if rn != "" else UiStyle.s(d, "name")
	var fx: Variant = d.get("effects", [])
	if fx is String:
		d["effects"] = [fx] if str(fx) != "" else []
	elif not (fx is Array):
		d["effects"] = []
	if UiStyle.s(d, "effects_text") != "" and (d["effects"] as Array).is_empty():
		d["effects"] = Array(UiStyle.s(d, "effects_text").split("  ·  ", false))
	if not d.has("tone"):
		d["tone"] = "shame" if bool(d.get("forced", false)) else "glory"
	return d

## An effect as a chip: "Nobles +5" or {text, good}. Without a flag, a lone
## minus sign reads as bad (wrong for e.g. "Rival aggression -5": send `good`).
static func effect_chip(e: Variant) -> PanelContainer:
	var t: String = str(e)
	var good: bool = not (t.contains("-") and not t.contains("+"))
	if e is Dictionary:
		t = UiStyle.s(e as Dictionary, "text")
		good = bool((e as Dictionary).get("good", good))
	return UiStyle.chip(t, UiStyle.GOOD if good else UiStyle.BAD)

## "" until the ruler has been named.
static func styled_ruler_name() -> String:
	return UiStyle.s(epithet_info(), "styled")

## What people are starting to call the ruler: [{name, text}] (2-3, uncertain).
static func epithet_whispers() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not Game.has_method(&"get_epithet_progress") or not Game.has_campaign():
		return out
	var v: Variant = Game.call(&"get_epithet_progress")
	if v is Array:
		for x: Variant in v:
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
