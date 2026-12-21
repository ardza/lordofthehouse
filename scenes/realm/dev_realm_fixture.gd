class_name RealmDevFixture
extends RefCounted
## Fallback realm data used ONLY when Game.has_campaign() is false (the
## simulation is still a stub, or the scene is opened directly for dev /
## tests / screenshots). Shapes match the Game contract exactly.

const PLAYER_PRIMARY: Color = Color(0.16, 0.30, 0.58)
const PLAYER_SECONDARY: Color = Color(0.86, 0.72, 0.36)
const RIVAL_PRIMARY: Color = Color(0.58, 0.12, 0.12)
const RIVAL_SECONDARY: Color = Color(0.12, 0.10, 0.10)
const INDEP_PRIMARY: Color = Color(0.46, 0.42, 0.34)
const INDEP_SECONDARY: Color = Color(0.85, 0.82, 0.74)

static func provinces() -> Array[Dictionary]:
	var out: Array[Dictionary] = [
		{
			"id": "iron_highlands", "name": "Iron Highlands", "owner": "independent",
			"absorbed": false, "loyalty": 34.0, "rival_loyalty": 41.0,
			"specialty": "iron", "specialty_text": "Heavy armour & iron ore",
			"map_pos": Vector2(50, 20), "garrison": 120, "unrest": 22.0, "warden": "Lady Brenna Holt",
		},
		{
			"id": "horse_plains", "name": "Horse Plains", "owner": "independent",
			"absorbed": false, "loyalty": 58.0, "rival_loyalty": 30.0,
			"specialty": "cavalry", "specialty_text": "Cavalry & grain",
			"map_pos": Vector2(52, 62), "garrison": 90, "unrest": 12.0, "warden": "Ser Odo Marrow",
		},
		{
			"id": "saltmere_coast", "name": "Saltmere Coast", "owner": "independent",
			"absorbed": false, "loyalty": 45.0, "rival_loyalty": 52.0,
			"specialty": "trade", "specialty_text": "Sea trade & gold",
			"map_pos": Vector2(82, 72), "garrison": 70, "unrest": 18.0, "warden": "Master Ilse Varga",
		},
		{
			"id": "greywood", "name": "Greywood", "owner": "independent",
			"absorbed": false, "loyalty": 40.0, "rival_loyalty": 38.0,
			"specialty": "lumber", "specialty_text": "Lumber & archers",
			"map_pos": Vector2(18, 30), "garrison": 80, "unrest": 30.0, "warden": "Warden Cole Ashby",
		},
	]
	return out

static func house_colors(house: String) -> Dictionary:
	match house:
		"player":
			return {"primary": PLAYER_PRIMARY, "secondary": PLAYER_SECONDARY}
		"rival":
			return {"primary": RIVAL_PRIMARY, "secondary": RIVAL_SECONDARY}
		_:
			return {"primary": INDEP_PRIMARY, "secondary": INDEP_SECONDARY}

static func player_house() -> Dictionary:
	return {"name": "House Varn", "sigil": {"emblem": "stag", "primary": PLAYER_PRIMARY,
		"secondary": PLAYER_SECONDARY}, "boon_id": "", "ruler_id": "", "heir_id": ""}

static func capitals() -> Dictionary:
	return {"player": {"id": "capital", "name": "The Royal Seat", "map_pos": Vector2(30, 60)},
		"rival": {"id": "rival_capital", "name": "Blackmere", "map_pos": Vector2(75, 30), "defeated": false}}

static func rival() -> Dictionary:
	return {"name": "Lord Aldous Morcant", "house_name": "House Morcant",
		"colors": house_colors("rival"), "strength": 60.0,
		"stance_text": "Watching your borders.", "claimant": true}

static func date_text() -> String:
	return "Spring, Year 1 — Day 1"

static func resources() -> Dictionary:
	return {&"gold": 250.0, &"food": 180.0, &"lumber": 120.0, &"stone": 80.0,
		&"iron": 30.0, &"manpower": 60.0, &"order": 62.0}
