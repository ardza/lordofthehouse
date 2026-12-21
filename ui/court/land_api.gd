class_name LandApi
extends RefCounted
## UI helpers for fiefs, castles and armies (see ARCHITECTURE.md "Parcels &
## fiefs" and "Roads, travel & armies"). Thin wrappers that also work when
## the sim lacks a call (returns empty data).

const STAGES: Array[String] = ["none", "staked", "palisade", "keep", "castle"]
const STAGE_NAMES: Dictionary = {"none": "Open land", "staked": "Staked ground", "palisade": "Palisade",
	"keep": "Keep", "castle": "Castle"}
## Gold value of a month's yield, as the crown reckons it.
const VALUE: Dictionary = {"gold": 1.0, "food": 0.3, "lumber": 0.5, "stone": 0.8, "iron": 1.0}
const TAX_STEPS: Array = [0.0, 0.05, 0.10, 0.15, 0.20, 0.25, 0.30, 0.35, 0.40, 0.45, 0.50]
const KIND_NAMES: Dictionary = {"council": "Councillor", "general": "General", "noble": "Noble", "heir": "Heir",
	"commoner": "Commoner"}

static func has_land() -> bool:
	return Game.has_method(&"get_fiefs") and Game.has_campaign()

static func _arr(method: StringName, a: Variant = null) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not Game.has_method(method) or not Game.has_campaign():
		return out
	var v: Variant = Game.call(method) if a == null else Game.call(method, a)
	if v is Array:
		for x: Variant in v:
			if x is Dictionary:
				out.append(x)
	return out

static func _call(method: StringName, argv: Array) -> Dictionary:
	if not Game.has_method(method):
		return {"ok": false, "message": "That is not possible yet."}
	var v: Variant = Game.callv(method, argv)
	return v if v is Dictionary else {"ok": false, "message": ""}

static func fiefs() -> Array[Dictionary]:
	return _arr(&"get_fiefs")

static func fief(fid: String) -> Dictionary:
	return _call(&"get_fief", [fid]) if Game.has_method(&"get_fief") and Game.has_campaign() else {}

static func parcels(province_id: String = "") -> Array[Dictionary]:
	return _arr(&"get_parcels", province_id)

## Crown land that may still be carved into a fief.
static func free_crown_parcels() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for p: Dictionary in parcels():
		if bool(p.get("crown", false)) and UiStyle.s(p, "fief_id") == "" and not bool(p.get("seat", false)):
			out.append(p)
	return out

static func candidates(fid: String) -> Array[Dictionary]:
	return _arr(&"get_lord_candidates", fid)

static func armies() -> Array[Dictionary]:
	return _arr(&"get_armies")

## Fiefs whose land lies (at least partly) in a province.
static func fiefs_in(province_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var ids: Dictionary = {}
	for p: Dictionary in parcels(province_id):
		if UiStyle.s(p, "fief_id") != "":
			ids[UiStyle.s(p, "fief_id")] = true
	for f: Dictionary in fiefs():
		if ids.has(UiStyle.s(f, "id")):
			out.append(f)
	return out

# ------------------------------------------------------------- numbers
static func value_of(yields: Dictionary) -> float:
	var v: float = 0.0
	for k: Variant in yields.keys():
		v += float(yields[k]) * float(VALUE.get(str(k), 0.0))
	return v

static func sum_yields(parcel_list: Array) -> Dictionary:
	var y: Dictionary = {}
	for p: Variant in parcel_list:
		var py: Dictionary = UiStyle.dict(p as Dictionary, "yields")
		for k: Variant in py.keys():
			y[k] = float(y.get(k, 0.0)) + float(py[k])
	return y

## "3 food · 2 gold · 1 manpower" (per month).
static func yields_text(y: Dictionary) -> String:
	var parts: PackedStringArray = []
	for k: Variant in y.keys():
		var v: float = float(y[k])
		if absf(v) >= 0.05:
			parts.append("%s %s" % [UiStyle.fmt_num(v), str(k)])
	return "  ·  ".join(parts) if not parts.is_empty() else "Nothing of note"

## What a contract means: {tax (gold/month), levy (men/month), loyalty_now, loyalty_settles}.
static func project(yields: Dictionary, tax_share: float, levy_share: float, loyalty: float, kind: String = "") -> Dictionary:
	var generous: float = (0.25 - tax_share) * 40.0 + (0.25 - levy_share) * 20.0
	var start: float = clampf(loyalty + 15.0 + generous, 0.0, 100.0)
	var target: float = 58.0 + (0.25 - tax_share) * 80.0 + (0.25 - levy_share) * 50.0
	if kind == "commoner":
		target += 10.0
	return {"tax": value_of(yields) * tax_share, "levy": float(yields.get("manpower", 0.0)) * levy_share * 2.0,
		"loyalty_now": start, "loyalty_settles": clampf(target, 0.0, 100.0)}

static func loyalty_word(v: float) -> String:
	if v >= 75.0:
		return "devoted"
	if v >= 55.0:
		return "loyal"
	if v >= 35.0:
		return "dutiful"
	if v >= 20.0:
		return "resentful"
	return "bitter"

static func loyalty_color(v: float) -> Color:
	return UiStyle.GOOD if v >= 55.0 else (UiStyle.GOLD if v >= 35.0 else UiStyle.BAD)

## One line on how a candidate would take the land (for the lord picker).
static func take_text(c: Dictionary) -> String:
	var loy: float = UiStyle.f(c, "loyalty", 50.0)
	var amb: float = UiStyle.f(c, "ambition", 30.0)
	var mood: String = "Would kneel gladly" if loy >= 65.0 else ("Would accept, and remember the debt" if loy >= 40.0 else "Would take it, and want more")
	if amb >= 65.0:
		mood += ". Ambitious: land feeds that"
	return mood + "."

# ------------------------------------------------------------- castles
static func stage_index(stage: String) -> int:
	return maxi(0, STAGES.find(stage))

## Five small towers, lit up to the castle's stage.
static func stage_row(castle: Dictionary, px: int = 28) -> HBoxContainer:
	var row := UiStyle.hbox(8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var idx: int = stage_index(UiStyle.s(castle, "stage", "none"))
	for i: int in range(1, STAGES.size()):
		var c := ColorRect.new()
		c.custom_minimum_size = Vector2(px * 0.8, px * (0.6 + 0.2 * i))
		c.size_flags_vertical = Control.SIZE_SHRINK_END
		c.color = UiStyle.GOLD if i <= idx else Color(0.3, 0.26, 0.2)
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(c)
	var name: String = UiStyle.s(castle, "stage_name", str(STAGE_NAMES.get(UiStyle.s(castle, "stage", "none"), "")))
	var lab := UiStyle.label(name, &"", UiStyle.INK, 30)
	lab.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(lab)
	if UiStyle.s(castle, "next_stage") != "":
		var pct := UiStyle.label("%d%% to %s" % [roundi(UiStyle.f(castle, "progress") * 100.0),
			str(STAGE_NAMES.get(UiStyle.s(castle, "next_stage"), UiStyle.humanize(UiStyle.s(castle, "next_stage"))))], &"", UiStyle.INK_DIM, 28)
		pct.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(pct)
	return row

static func castle_title(castle: Dictionary, fief_name: String) -> String:
	var n: String = UiStyle.s(castle, "name")
	if n != "":
		return n
	if UiStyle.s(castle, "name_status") == "proposed":
		return "Unnamed (the lord asks for %s)" % UiStyle.s(castle, "proposed")
	return "The seat at " + fief_name

# ------------------------------------------------------------- armies
## Where an army can be sent: [{id, name, hint}] with ETA from `from_id`.
static func destinations(from_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not Game.has_campaign():
		return out
	var add := func(id: String, name: String, sub: String) -> void:
		var eta: float = float(Game.call(&"travel_days", from_id, id)) if Game.has_method(&"travel_days") else 0.0
		out.append({"id": id, "name": name, "hint": ("%s  ·  about %s days" % [sub, UiStyle.fmt_num(eta)]) if eta > 0.0 else sub, "eta": eta})
	if from_id != "capital":
		add.call("capital", "Home to the capital", "Your seat")
	for p: Dictionary in Game.get_provinces():
		var owner: String = UiStyle.s(p, "owner")
		add.call(UiStyle.s(p, "id"), UiStyle.s(p, "name", "?"), "Rival land" if owner == "rival" else ("Your land" if bool(p.get("absorbed", false)) else "Independent"))
	add.call("rival_capital", "The seat of %s" % UiStyle.s(Game.get_rival(), "house_name", "your rival"), "March on the rival")
	for f: Dictionary in fiefs():
		add.call("fief:" + UiStyle.s(f, "id"), UiStyle.s(f, "name"), "Fief of " + UiStyle.s(f, "lord_name", "no one"))
	return out

static func troops_text(troops: Dictionary) -> String:
	var parts: PackedStringArray = []
	for k: Variant in troops.keys():
		if int(troops[k]) > 0:
			parts.append("%d %s" % [int(troops[k]), UiStyle.humanize(str(k))])
	return ", ".join(parts)
