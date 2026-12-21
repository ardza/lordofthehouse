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
	return {"name": "Varn", "sigil": {"emblem": "stag", "primary": Color(0.64, 0.09, 0.11), "secondary": Color(0.88, 0.68, 0.20)}, "boon_id": "coin_charter", "ruler_id": "", "heir_id": "",
		"display_title": "Lord Lambert Varn the Unbowed" if fake_epithet else "Lord Lambert Varn"}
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
		{"id": "d1", "title": "The Miller's Goat", "from": "Wat the Miller", "seal": "faction:commoners", "seal_name": "The Commons", "urgency": "normal", "days_left": 6,
			"summary": "A goat, three sacks of flour and a question of God's will.", "status": "new"},
		{"id": "d2", "title": "Tolls on the Greyford Bridge", "from": "The Guild of Salt", "seal": "faction:merchants", "seal_name": "The Merchants", "urgency": "normal", "major": true, "days_left": 2,
			"summary": "The guild asks you to halve the bridge toll. Lord Dunmore objects.", "status": "new"},
		{"id": "d3", "title": "Bones in the Abbey Well", "from": "Abbess Elinor", "seal": "faction:clergy", "seal_name": "The Clergy", "urgency": "urgent", "days_left": 1,
			"summary": "A child's bones were drawn up with the water. The village blames the old lord.", "status": "new"},
		{"id": "d4", "title": "A Letter Without a Name", "from": "Unknown", "seal": "", "urgency": "low", "days_left": 20,
			"summary": "Black wax, no crest. It smells of the sea.", "status": "ignored"},
	]
	return out

func get_wit() -> float:
	return 2.0

func get_hearing(letter_id: String) -> Dictionary:
	return {"id": letter_id, "title": "The Miller's Goat", "petitioner": {"name": "Wat the Miller", "portrait": "rogue_hooded", "house": ""},
		"lines": ["My neighbour's goat ate three sacks of my flour, Majesty.", "He says the goat is a gift from God and cannot be blamed.", "I say God can pay for my flour."],
		"verdicts": [{"label": "The neighbour pays for the flour", "hint": "Fair. The clergy will sniff."},
			{"label": "The goat belongs to the crown", "hint": "One goat richer. Nobody is happy."},
			{"label": "Send them both home", "hint": "Nothing changes. Wat sulks."}],
		"whispers": [
			{"char_id": "c_aldric", "name": "Ser Aldric Thorne", "seat": "marshal", "advice": "A debt is a debt, Majesty. Make the man pay.", "backs_verdict": 0, "motive_text": ""},
			{"char_id": "c_mira", "name": "Lady Mira Coldwell", "seat": "coin", "advice": "A crown goat is still a goat. Take it and be done.", "backs_verdict": 1, "motive_text": "Wants the abbey's favour"},
			{"char_id": "c_osric", "name": "Osric the Quiet", "seat": "spymaster", "advice": "The neighbour is the abbot's cousin. Tread softly.", "backs_verdict": 2, "motive_text": ""},
			{"char_id": "c_bran", "name": "Brother Anselm", "seat": "steward", "advice": "The village is watching, Majesty. Give them justice.", "backs_verdict": 0, "motive_text": ""}],
		"crowd": {"commoners": 0.8, "clergy": -0.5, "nobles": 0.0, "merchants": 0.4, "army": 0.0},
		"crowd_wants": {"commoners": 0, "clergy": 2, "nobles": 1, "merchants": 0, "army": -1},
		"gambits": [{"id": "trial_by_combat", "label": "Trial by Combat", "hint": "Let their champions settle it.", "cost_text": "1 Royal Wit", "enabled": true, "reason": ""},
			{"id": "ask_the_crowd", "label": "Ask the Crowd", "hint": "The hall decides. You take the credit.", "cost_text": "1 Royal Wit", "enabled": true, "reason": ""},
			{"id": "consult_the_omens", "label": "Consult the Omens", "hint": "The abbot reads the entrails.", "cost_text": "1 Royal Wit", "enabled": true, "reason": ""},
			{"id": "split_the_difference", "label": "Split the Difference", "hint": "Half the flour, half the goat.", "cost_text": "1 Royal Wit", "enabled": true, "reason": ""},
			{"id": "defer", "label": "Defer", "hint": "Hear it again next month.", "cost_text": "3 Order", "enabled": true, "reason": ""},
			{"id": "royal_jest", "label": "Royal Jest", "hint": "Make them laugh. Make it go away.", "cost_text": "1 Royal Wit", "enabled": false, "reason": "No Royal Wit left this season."}],
		"wit": 2.0, "urgency": "normal", "days_left": 6}

func resolve_hearing(_item_id: String, choice: Variant) -> Dictionary:
	var r: Dictionary = {"message": "The neighbour pays, in flour and in pride.\nWat bows so low his hat falls off.\nThe abbot's cousin will not forget this.",
		"effects_text": "+5 Gold, Commoners +4, Clergy -3", "verdict": 0}
	if choice is String and str(choice) == "trial_by_combat":
		r["duel"] = {"crown_champion": "Ser Aldric Thorne", "petitioner_champion": "The abbot's man", "winner": "crown"}
	return r

func docket_action(_item_id: String, action: StringName, _char_id: String = "") -> Dictionary:
	if action == &"delegate":
		return {"ok": true, "message": "Lady Mira hears the matter in your stead.\nThe goat goes to the crown.", "effects_text": "+2 Food, Commoners -2", "verdict": 1}
	return {"ok": true, "message": "The letter goes on the pile. It will not stay quiet."}

func get_epithet() -> Dictionary:
	if not fake_epithet:
		return {}
	return {"id": "unbowed", "name": "the Unbowed", "flavor": "Your walls held when all hope said otherwise.",
		"effect_text": "Army +1 a month", "earned_day": 374, "reason": "You held the Greywood against three-to-one odds."}

func get_epithet_progress() -> Array[Dictionary]:
	var out: Array[Dictionary] = [
		{"id": "builder", "name": "the Builder", "hint": "Masons drink to you in every tavern from here to the coast.", "progress": 0.6},
		{"id": "just", "name": "the Just", "hint": "Petitioners speak of your fair rulings.", "progress": 0.4},
		{"id": "headsman", "name": "the Headsman", "hint": "Some remember the gallows more than the bread.", "progress": 0.2}]
	return out

func get_chronicle() -> Array[Dictionary]:
	var out: Array[Dictionary] = [
		{"day": 19, "date": "Spring, Year 1", "text": "Ruled on 'The Miller's Goat': the neighbour pays for the flour."},
		{"day": 131, "date": "Summer, Year 2", "text": "Ser Aldric Thorne judged 'Bones in the Abbey Well' in the crown's name."},
	]
	return out

func is_victory() -> bool:
	return false
func get_crisis() -> Dictionary:
	return {}
