class_name BattleDevData
extends RefCounted
## Fallback troop + doctrine tables (a copy of data/*.json at the time of writing), used ONLY when Data.table("troops") /
## Data.table("doctrines") are empty (e.g. running battle.tscn straight from
## the editor before data/*.json exists). Also provides test_setup().

const TROOPS: Dictionary = {
	"levy_spear": {"id": "levy_spear", "name": "Levy Spearmen", "role": "infantry", "model": "mrpg_levy", "hp": 80.0, "attack": 8.0, "defense": 7.0, "range": 2.2, "speed": 4.5, "morale": 45.0, "formations": ["shield_wall", "line"]},
	"men_at_arms": {"id": "men_at_arms", "name": "Men-at-Arms", "role": "infantry", "model": "mrpg_man_at_arms", "hp": 120.0, "attack": 14.0, "defense": 14.0, "range": 2.0, "speed": 4.0, "morale": 70.0, "formations": ["shield_wall", "line", "wedge"]},
	"archers": {"id": "archers", "name": "Archers", "role": "ranged", "model": "mrpg_archer", "hp": 70.0, "attack": 10.0, "defense": 5.0, "range": 45.0, "speed": 4.8, "morale": 50.0, "formations": ["line", "skirmish"]},
	"knights": {"id": "knights", "name": "Knights", "role": "shock", "model": "mrpg_knight", "hp": 160.0, "attack": 20.0, "defense": 16.0, "range": 2.5, "speed": 8.0, "morale": 85.0, "formations": ["wedge", "line"]},
}

const DOCTRINES: Dictionary = {
	"ridge_holder": {"id": "ridge_holder", "name": "Ridge Holder", "aggression": 0.2, "flank_bias": 0.15, "ranged_patience": 0.7, "hold_high_ground": 0.95, "discipline": 0.85, "rout_threshold_mod": -0.1, "preferred_formation": "shield_wall", "style_text": "Takes the high ground, digs in, and lets the enemy climb to him.", "flaw_text": "Slow to seize a chance. Can be starved out or outflanked."},
	"flanker": {"id": "flanker", "name": "Flanker", "aggression": 0.65, "flank_bias": 0.9, "ranged_patience": 0.35, "hold_high_ground": 0.3, "discipline": 0.65, "rout_threshold_mod": 0.0, "preferred_formation": "wedge", "style_text": "Pins the centre and sends his wings wide to strike the rear.", "flaw_text": "Thins his centre. A hard push through the middle can break him."},
	"tactician": {"id": "tactician", "name": "Tactician", "aggression": 0.3, "flank_bias": 0.45, "ranged_patience": 0.95, "hold_high_ground": 0.6, "discipline": 0.75, "rout_threshold_mod": 0.05, "preferred_formation": "skirmish", "style_text": "Fights from treelines and dead ground. Volleys first, steel only when you are worn.", "flaw_text": "Hates melee. Fast cavalry that closes the distance unsettles him."},
	"brawler": {"id": "brawler", "name": "Brawler", "aggression": 0.95, "flank_bias": 0.1, "ranged_patience": 0.1, "hold_high_ground": 0.1, "discipline": 0.35, "rout_threshold_mod": 0.1, "melee_bonus": 0.2, "preferred_formation": "line", "style_text": "Charges straight in. Hits like a falling tower.", "flaw_text": "Poor discipline. Feints and ambushes drag his men out of line."},
}

static func _table(name: String, fallback: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var rows: Array[Dictionary] = Data.table(name)
	for r: Dictionary in rows:
		if r.has("id"):
			out[String(r["id"])] = r
	if out.is_empty():
		return fallback.duplicate(true)
	# Fill any id the real data is missing (keeps fixed ids working).
	for k: String in fallback.keys():
		if not out.has(k):
			out[k] = fallback[k]
	return out

static func troops() -> Dictionary:
	return _table("troops", TROOPS)

static func doctrines() -> Dictionary:
	return _table("doctrines", DOCTRINES)

## Full setup dict (docs/ARCHITECTURE.md §6) for running the scene directly.
static func test_setup(player_doctrine: String = "ridge_holder", enemy_doctrine: String = "flanker",
		seed_value: int = 1234) -> Dictionary:
	return {
		"id": "battle_dev",
		"location_name": "Greyford Crossing",
		"province_id": "iron_highlands",
		"terrain_seed": seed_value,
		"player_attacking": false,
		"player": {
			"house_name": "House Varn",
			"colors": {"primary": Color(0.16, 0.26, 0.55), "secondary": Color(0.86, 0.72, 0.32)},
			"general": {"id": "gen_aldric", "name": "Ser Aldric Thorne", "doctrine": player_doctrine, "skill": 0.7},
			"army": [
				{"troop_id": "men_at_arms", "count": 24},
				{"troop_id": "levy_spear", "count": 14},
				{"troop_id": "archers", "count": 14},
				{"troop_id": "knights", "count": 8},
			],
		},
		"enemy": {
			"house_name": "House Mordane",
			"colors": {"primary": Color(0.58, 0.11, 0.09), "secondary": Color(0.12, 0.10, 0.10)},
			"general": {"id": "gen_harrow", "name": "Lord Harrow Mordane", "doctrine": enemy_doctrine, "skill": 0.65},
			"army": [
				{"troop_id": "men_at_arms", "count": 22},
				{"troop_id": "levy_spear", "count": 16},
				{"troop_id": "archers", "count": 12},
				{"troop_id": "knights", "count": 10},
			],
			"troop_models": {"levy_spear": "mrpg_rival_levy", "men_at_arms": "mrpg_rival_man_at_arms",
				"archers": "mrpg_rival_archer", "knights": "mrpg_rival_knight"},
		},
		"kind": "province",
		"modifiers": [],
		"traitor_gates": false,
	}

## Seeded setups of three sizes (per side ~40 / ~80 / ~120) for pacing and
## performance measurements (tests/test_battle_pacing.gd, dev_perf.gd).
static func sized_setup(size: String, seed_value: int = 4242, p_doc: String = "ridge_holder", e_doc: String = "brawler") -> Dictionary:
	var s: Dictionary = test_setup(p_doc, e_doc, seed_value)
	var k: float = {"small": 0.67, "medium": 1.34, "large": 2.0}.get(size, 1.0)
	for side: String in ["player", "enemy"]:
		var army: Array = (s[side] as Dictionary)["army"] as Array
		for e_v: Variant in army:
			var e: Dictionary = e_v as Dictionary
			e["count"] = maxi(2, int(round(float(e["count"]) * k)))
	s["id"] = "battle_%s" % size
	return s
