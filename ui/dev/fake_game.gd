extends Node
## DEV ONLY: sample data with the exact Game contract shapes, swapped onto
## the Game autoload by ui/dev/render_ui.gd to render UI screenshots.

var chars: Dictionary = {
	"c_aldric": {"id": "c_aldric", "name": "Ser Aldric Thorne", "title": "Knight of the Ford", "role": "councillor", "traits": ["brave", "proud", "stubborn"], "loyalty": 72.0, "ambition": 41.0, "skill": 0.7, "status": "free", "seat": "marshal", "secret_known": false, "secret_text": "", "land": []},
	"c_mira": {"id": "c_mira", "name": "Lady Mira Coldwell", "title": "Keeper of Ledgers", "role": "councillor", "traits": ["shrewd", "greedy"], "loyalty": 48.0, "ambition": 77.0, "skill": 0.6, "status": "free", "seat": "coin", "secret_known": true, "secret_text": "Skims a tithe from the salt tax into a Varnmouth account.", "land": []},
	"c_osric": {"id": "c_osric", "name": "Osric the Quiet", "title": "Master of Whispers", "role": "councillor", "traits": ["patient", "paranoid"], "loyalty": 61.0, "ambition": 55.0, "skill": 0.8, "status": "free", "seat": "spymaster", "secret_known": false, "secret_text": "", "land": []},
	"c_bran": {"id": "c_bran", "name": "Ser Bran Holloway", "title": "Captain of the Levy", "role": "general", "traits": ["brave", "reckless"], "loyalty": 58.0, "ambition": 35.0, "skill": 0.65, "status": "free", "seat": "", "doctrine": "ridge_holder", "secret_known": false, "secret_text": "", "land": []},
	"c_edda": {"id": "c_edda", "name": "Dame Edda Wolfe", "title": "Lady of the Marches", "role": "general", "traits": ["cunning", "cold"], "loyalty": 39.0, "ambition": 68.0, "skill": 0.75, "status": "free", "seat": "", "doctrine": "fast_riders", "secret_known": false, "secret_text": "", "land": []},
	"c_hugh": {"id": "c_hugh", "name": "Lord Hugh Dunmore", "title": "Baron of Greyford", "role": "noble", "traits": ["pious", "vain"], "loyalty": 22.0, "ambition": 81.0, "skill": 0.4, "status": "dungeon", "seat": "", "secret_known": true, "secret_text": "Wrote to your rival twice before the harvest.", "land": []},
	"c_tam": {"id": "c_tam", "name": "Tamsin Brannock", "title": "Ward of the Crown", "role": "noble", "traits": ["curious"], "loyalty": 66.0, "ambition": 20.0, "skill": 0.3, "status": "free", "seat": "", "secret_known": false, "secret_text": "", "land": []},
}
var edicts: Array[Dictionary] = [
	{"id": "market_peace", "name": "The Market Peace", "desc": "Brawling on market days costs a hand. Merchants approve.", "effects_text": "+15% gold from trade  ·  Order +5  ·  Fun -5", "active": true},
	{"id": "corvee", "name": "Corvée Labour", "desc": "Every village owes the crown ten days of work each season.", "effects_text": "Buildings 20% cheaper  ·  Commoners -10", "active": false},
	{"id": "feast_days", "name": "Feast Days", "desc": "The crown pays for bread and ale on saints' days.", "effects_text": "Fun +15  ·  Food -40 per month", "active": false},
	{"id": "levy", "name": "General Levy", "desc": "One son from every household serves a year under arms.", "effects_text": "Manpower +30 per month  ·  Food -20  ·  Commoners -8", "active": true},
	{"id": "tithe", "name": "Church Tithe", "desc": "A tenth of every harvest to the clergy, as it was in your grandfather's day.", "effects_text": "Clergy +12  ·  Food -10%", "active": false},
]
var petition_index: int = 0
var petitions: Array[Dictionary] = [
	{"id": "p_goat", "title": "The Matter of the Miller's Goat", "petitioner": "Wat the Miller", "lines": ["My neighbour's goat ate my best sacks of flour, sire.", "He says the goat is a gift from God and cannot be blamed.", "I say God can pay for my flour."], "choices": [{"label": "The neighbour pays for the flour.", "hint": "Commoners approve. The clergy sniff."}, {"label": "The goat belongs to the crown now.", "hint": "One goat richer. Nobody is happy."}, {"label": "Send them both home.", "hint": "Nothing changes. Wat sulks."}]},
]

func new_campaign(_house_name: String, _sigil: Dictionary, _boon_id: String, _seed_value: int = 0) -> void:
	pass
func has_campaign() -> bool:
	return true
func is_game_over() -> bool:
	return false
func get_player_house() -> Dictionary:
	return {"name": "Varn", "sigil": {"emblem": "stag", "primary": Color(0.64, 0.09, 0.11), "secondary": Color(0.88, 0.68, 0.20)}, "boon_id": "coin_charter", "ruler_id": "", "heir_id": ""}
func get_house_colors(house: String) -> Dictionary:
	match house:
		"player":
			return {"primary": Color(0.64, 0.09, 0.11), "secondary": Color(0.88, 0.68, 0.20)}
		"rival":
			return {"primary": Color(0.11, 0.27, 0.62), "secondary": Color(0.90, 0.90, 0.86)}
	return {"primary": Color(0.35, 0.33, 0.30), "secondary": Color(0.85, 0.82, 0.75)}
func advance_days(_days: int) -> void:
	pass
func get_day() -> int:
	return 42
func get_date_text() -> String:
	return "Spring, Year 1 — Day 12"
func get_resources() -> Dictionary:
	return {&"food": 1240.0, &"fun": 62.0, &"lumber": 410.0, &"stone": 185.0, &"gold": 2350.0, &"iron": 64.0, &"manpower": 320.0, &"order": 71.0}
func get_resource(id: StringName) -> float:
	return float(get_resources().get(id, 0.0))
func get_monthly_delta() -> Dictionary:
	return {&"food": 35.0, &"fun": -4.0, &"lumber": 60.0, &"stone": 12.0, &"gold": -120.0, &"iron": 0.0, &"manpower": 18.0, &"order": -2.0}
func can_afford(_cost: Dictionary) -> bool:
	return true
func spend(_cost: Dictionary) -> bool:
	return true
func get_building_defs() -> Array[Dictionary]:
	return []
func place_building(_def_id: String, _pos: Vector3, _rot_y: float) -> int:
	return -1
func remove_building(_uid: int) -> void:
	pass
func get_buildings() -> Array[Dictionary]:
	return []
func get_population() -> Dictionary:
	return {}
func get_buildable_radius() -> float:
	return 40.0
func get_edicts() -> Array[Dictionary]:
	return edicts
func set_edict_active(edict_id: String, active: bool) -> String:
	for e: Dictionary in edicts:
		if e["id"] == edict_id:
			e["active"] = active
			return "%s is %s. The commoners grumble, the merchants nod." % [e["name"], "proclaimed" if active else "repealed"]
	return ""
func get_council() -> Dictionary:
	return {"marshal": "c_aldric", "coin": "c_mira", "spymaster": "c_osric", "steward": ""}
func get_character(char_id: String) -> Dictionary:
	return chars.get(char_id, {})
func get_characters(filter: String = "all") -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for c: Dictionary in chars.values():
		var ok: bool = false
		match filter:
			"all":
				ok = true
			"council":
				ok = c["seat"] != ""
			"generals":
				ok = c["role"] == "general" and c["status"] == "free"
			"dungeon":
				ok = c["status"] == "dungeon"
			"court":
				ok = c["status"] == "free"
			"available":
				ok = c["status"] == "free" and c["seat"] == ""
		if ok:
			out.append(c)
	return out
func king_action(action: StringName, char_id: String, _arg: String = "") -> Dictionary:
	var c: Dictionary = chars.get(char_id, {})
	if action == &"imprison":
		c["status"] = "dungeon"
		c["seat"] = ""
	return {"ok": true, "message": "%s is dragged to the dungeon in front of the whole court." % c.get("name", "?"),
		"reactions": [{"faction": "nobles", "delta": -8.0, "text": "Who is next, they whisper."}, {"faction": "commoners", "delta": 4.0, "text": "The tavern cheers."}]}
func get_available_actions(char_id: String) -> Array[Dictionary]:
	var c: Dictionary = chars.get(char_id, {})
	if c.get("status") == "dungeon":
		return [{"action": &"pardon", "label": "Pardon and release", "args": []}, {"action": &"ransom", "label": "Ransom to his family", "args": []}, {"action": &"execute", "label": "Execute", "args": []}]
	return [{"action": &"appoint", "label": "Appoint to a seat", "args": ["marshal", "coin", "spymaster", "steward"]},
		{"action": &"grant_land", "label": "Grant land", "args": ["iron_highlands", "greyford"]},
		{"action": &"retire", "label": "Retire from the council", "args": []},
		{"action": &"imprison", "label": "Imprison", "args": []},
		{"action": &"execute", "label": "Execute", "args": []}]
func get_factions() -> Dictionary:
	return {"nobles": {"name": "Nobles", "approval": 44.0, "mood_text": "Uneasy. They remember the last king who smiled this much."},
		"commoners": {"name": "Commoners", "approval": 68.0, "mood_text": "Fed and mostly content."},
		"merchants": {"name": "Merchants", "approval": 73.0, "mood_text": "The Market Peace has been good for business."},
		"clergy": {"name": "Clergy", "approval": 27.0, "mood_text": "Displeased. The tithe has not been paid in a year."},
		"army": {"name": "Army", "approval": 55.0, "mood_text": "Paid, but bored."}}
func has_pending_petition() -> bool:
	return petition_index < petitions.size()
func get_pending_petition() -> Dictionary:
	return petitions[petition_index] if has_pending_petition() else {}
func resolve_petition(_petition_id: String, _choice_index: int) -> Dictionary:
	petition_index += 1
	return {"message": "The neighbour pays, loudly and at length.\nWat bakes you a loaf. It is slightly goaty.", "effects_text": "Commoners +5  ·  Clergy -3"}
func get_provinces() -> Array[Dictionary]:
	return [get_province("iron_highlands")]
func get_province(province_id: String) -> Dictionary:
	if province_id == "":
		return {}
	return {"id": province_id, "name": "The Iron Highlands", "owner": "independent", "absorbed": false, "loyalty": 46.0, "rival_loyalty": 28.0,
		"specialty": "iron", "specialty_text": "Deep mines and hard people. Holding it adds +40 iron a month and toughens your levies.",
		"map_pos": Vector2.ZERO, "garrison": 120, "unrest": 22.0, "warden": ""}
func province_action(_province_id: String, _action: StringName) -> Dictionary:
	return {"ok": true, "message": "Your envoy is received with bread and suspicion."}
func get_province_actions(_province_id: String) -> Array[Dictionary]:
	return [{"action": &"trade", "label": "Open trade", "cost_text": "100 gold", "enabled": true, "reason": ""},
		{"action": &"gift", "label": "Send gifts", "cost_text": "200 gold", "enabled": true, "reason": ""},
		{"action": &"envoy", "label": "Send an envoy", "cost_text": "50 gold", "enabled": true, "reason": ""},
		{"action": &"absorb", "label": "Absorb peacefully", "cost_text": "Loyalty 75", "enabled": false, "reason": "Their loyalty must reach 75 first."},
		{"action": &"attack", "label": "Attack", "cost_text": "War", "enabled": true, "reason": ""}]
func get_rival() -> Dictionary:
	return {"name": "Lord Corwyn", "house_name": "House Corwyn", "colors": get_house_colors("rival"), "strength": 0.6, "stance_text": "Watchful", "claimant": true}
func make_battle_setup(_province_id: String, _player_attacking: bool) -> Dictionary:
	return {}
func apply_battle_result(_result: Dictionary) -> void:
	pass
func to_save_dict() -> Dictionary:
	return {}
func from_save_dict(_d: Dictionary) -> void:
	pass

# ---------------------------------------------------------------- court (Docket & Hall), epithets
var fake_epithet: bool = false

func get_docket() -> Array[Dictionary]:
	var out: Array[Dictionary] = [
		{"id": "l_goat", "title": "The Miller's Goat", "sender": "Wat the Miller", "faction": "commoners", "urgency": "normal", "days_left": 6,
			"summary": "A goat, three sacks of flour and a question of God's will.", "seal": {"primary": Color(0.45, 0.33, 0.18), "secondary": Color(0.9, 0.8, 0.6)}},
		{"id": "l_toll", "title": "Tolls on the Greyford Bridge", "sender": "The Guild of Salt", "faction": "merchants", "urgency": "pressing", "days_left": 2,
			"summary": "The guild asks you to halve the bridge toll. Lord Dunmore objects.", "seal": {"primary": Color(0.12, 0.38, 0.40), "secondary": Color(0.9, 0.86, 0.7), "emblem": "key"}},
		{"id": "l_bones", "title": "Bones in the Abbey Well", "sender": "Abbess Elinor", "faction": "clergy", "urgency": "urgent", "days_left": 1,
			"summary": "A child's bones were drawn up with the water. The village blames the old lord.", "seal": {"primary": Color(0.85, 0.83, 0.76), "secondary": Color(0.4, 0.1, 0.1), "emblem": "rose"}},
		{"id": "l_raven", "title": "A Letter Without a Name", "sender": "Unknown", "urgency": "normal", "days_left": -1,
			"summary": "Black wax, no crest. It smells of the sea.", "seal": {"primary": Color(0.08, 0.07, 0.07), "secondary": Color(0.7, 0.7, 0.7), "emblem": "raven"}},
	]
	return out

func get_hearing(letter_id: String) -> Dictionary:
	return {"id": "h_" + letter_id, "letter_id": letter_id, "title": "The Miller's Goat", "petitioner": "Wat the Miller", "portrait": "rogue_hooded",
		"lines": ["My neighbour's goat ate three sacks of my flour, Majesty.", "He says the goat is a gift from God and cannot be blamed.", "I say God can pay for my flour."],
		"verdicts": [{"label": "The neighbour pays for the flour", "hint": "Fair. The clergy will sniff."},
			{"label": "The goat belongs to the crown", "hint": "One goat richer. Nobody is happy."},
			{"label": "Send them both home", "hint": "Nothing changes. Wat sulks."}],
		"council": [
			{"char_id": "c_aldric", "name": "Ser Aldric Thorne", "seat": "marshal", "portrait": "knight", "line": "A debt is a debt, Majesty. Make the man pay.", "backs": 0},
			{"char_id": "c_mira", "name": "Lady Mira Coldwell", "seat": "coin", "portrait": "mage", "line": "A crown goat is still a goat. Take it and be done.", "backs": 1, "motive": "Wants the abbey's favour"},
			{"char_id": "c_osric", "name": "Osric the Quiet", "seat": "spymaster", "portrait": "rogue", "line": "The neighbour is the abbot's cousin. Tread softly.", "backs": 2, "motive": "Owes the abbot"},
			{"char_id": "c_bran", "name": "Brother Anselm", "seat": "steward", "portrait": "barbarian", "line": "The village is watching, Majesty. Give them justice.", "backs": 0}],
		"crowd": [{"faction": "commoners", "name": "Commoners", "leans": [0.8, -0.6, -0.2], "model": "rogue_hooded"},
			{"faction": "clergy", "name": "Clergy", "leans": [-0.5, 0.2, 0.3], "model": "mage"},
			{"faction": "nobles", "name": "Nobles", "leans": [0.0, 0.5, 0.1], "model": "knight"},
			{"faction": "merchants", "name": "Merchants", "leans": [0.4, -0.3, 0.0], "model": "rogue"}],
		"gambits": [{"id": "trial_by_combat", "label": "Trial by Combat", "desc": "Let their champions settle it.", "cost": 2},
			{"id": "ask_crowd", "label": "Ask the Crowd", "desc": "The hall decides. You take the credit.", "cost": 1},
			{"id": "omens", "label": "Consult the Omens", "desc": "The abbot reads the entrails.", "cost": 1},
			{"id": "split", "label": "Split the Difference", "desc": "Half the flour, half the goat.", "cost": 1},
			{"id": "defer", "label": "Defer", "desc": "Hear it again next month.", "cost": 0},
			{"id": "jest", "label": "Royal Jest", "desc": "Make them laugh. Make it go away.", "cost": 3, "enabled": false, "reason": "Needs 3 Royal Wit"}],
		"wit": 2, "wit_max": 3}

func resolve_hearing(_hearing_id: String, verdict: int, gambit: String = "") -> Dictionary:
	var r: Dictionary = {"ok": true, "message": "The neighbour pays, in flour and in pride.",
		"lines": ["Wat bows so low his hat falls off.", "The abbot's cousin will not forget this."],
		"reactions": [{"faction": "commoners", "delta": 4.0, "text": "Justice for the little man!"}, {"faction": "clergy", "delta": -3.0, "text": "The abbot frowns."}],
		"crowd": "cheer", "chronicle_text": "The Goat of Greyford, judged in the spring of the first year."}
	if gambit == "trial_by_combat":
		r["duel"] = {"a": {"name": "Wat's nephew", "model": "barbarian"}, "b": {"name": "The abbot's man", "model": "knight"}, "winner": "a"}
	elif verdict < 0:
		r = {"ok": true, "continue": true, "message": "The crowd roars for the miller.", "hearing": get_hearing("l_goat")}
	return r

func docket_action(_letter_id: String, action: StringName, _arg: String = "") -> Dictionary:
	return {"ok": true, "message": "Lady Mira hears it in your stead." if action == &"delegate" else "The letter curls in the damp."}

func get_epithet() -> Dictionary:
	if not fake_epithet:
		return {}
	return {"name": "the Unbowed", "styled": "Lord Lambert Varn the Unbowed", "reason": "You held the Greywood against three-to-one odds.",
		"date_text": "Autumn, Year 2 — Day 14", "effects": ["Army morale +10%", "Nobles +5", {"text": "Rival aggression -5", "good": true}], "forced": false}

func get_epithet_progress() -> Array[Dictionary]:
	var out: Array[Dictionary] = [
		{"name": "the Builder", "text": "Masons drink to you in every tavern from here to the coast."},
		{"name": "the Just", "text": "They say you once judged a goat fairly."},
		{"name": "the Bloody", "text": "Some remember the gallows more than the bread."}]
	return out

func get_chronicle() -> Array[Dictionary]:
	var out: Array[Dictionary] = [
		{"id": "ch1", "title": "The Goat of Greyford", "date_text": "Spring, Year 1 — Day 19", "lines": ["The King made a neighbour pay for a goat's appetite.", "The village still tells it, with the goat as the hero."]},
		{"id": "ch2", "title": "The Bones in the Well", "date_text": "Summer, Year 1 — Day 41", "lines": ["The King ordered the old lord's tomb opened.", "What they found there is not spoken of."]},
	]
	return out

func is_victory() -> bool:
	return false
func get_crisis() -> Dictionary:
	return {}
