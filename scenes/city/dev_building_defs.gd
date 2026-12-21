class_name CityDevBuildingDefs
extends RefCounted
## DEV FALLBACK ONLY. Used by the city scene when Game.get_building_defs()
## returns nothing (Simulation not integrated yet). Mirrors the shape of
## data/buildings.json. The integrator may delete this file once real data
## flows; city.gd only calls CityDevBuildingDefs.defs() as a fallback.

const B: String = "res://assets/kaykit/medieval/buildings/{color}/building_%s_{color}.gltf"
const N: String = "res://assets/kaykit/medieval/buildings/neutral/%s.gltf"
const P: String = "res://assets/kaykit/medieval/decoration/props/%s.gltf"

static func defs() -> Array[Dictionary]:
	var out: Array[Dictionary] = [
		{
			"id": "keep", "name": "Royal Keep",
			"desc": "Seat of your house. Houses the court and the treasury.",
			"cost": {"gold": 0, "lumber": 0, "stone": 0, "iron": 0},
			"model": B % "castle", "model_scale": 3.0, "footprint": [8.0, 8.0],
			"workers": 4, "housing": 6, "produces": {"gold": 20.0, "order": 2.0}, "upkeep": {"gold": 5.0},
			"unique": true, "decor": [P % "flag_{color}"],
		},
		{
			"id": "house", "name": "House",
			"desc": "Homes for your commoners. More people, more hands.",
			"cost": {"gold": 30, "lumber": 20, "stone": 0, "iron": 0},
			"model": B % "home_A", "model_variants": [B % "home_A", B % "home_B"], "model_scale": 3.0,
			"footprint": [3.4, 3.4], "workers": 0, "housing": 8, "produces": {"gold": 2.0},
			"upkeep": {"food": 4.0}, "unique": false, "decor": [P % "barrel"],
		},
		{
			"id": "farm", "name": "Farm",
			"desc": "Fields of grain to feed the capital.",
			"cost": {"gold": 40, "lumber": 30, "stone": 0, "iron": 0},
			"model": N % "building_grain", "model_scale": 3.0, "footprint": [6.0, 6.4],
			"workers": 6, "housing": 0, "produces": {"food": 30.0}, "upkeep": {"gold": 2.0},
			"unique": false, "decor": [P % "sack", P % "wheelbarrow"],
		},
		{
			"id": "lumber_mill", "name": "Lumber Mill",
			"desc": "Fells timber from the nearby woods.",
			"cost": {"gold": 50, "lumber": 10, "stone": 10, "iron": 0},
			"model": B % "lumbermill", "model_scale": 3.0, "footprint": [4.4, 4.0],
			"workers": 5, "housing": 0, "produces": {"lumber": 25.0}, "upkeep": {"gold": 3.0},
			"unique": false, "decor": [P % "resource_lumber"],
		},
		{
			"id": "quarry", "name": "Quarry",
			"desc": "Cuts stone for walls and great halls.",
			"cost": {"gold": 60, "lumber": 30, "stone": 0, "iron": 0},
			"model": B % "mine", "model_scale": 3.0, "footprint": [5.0, 6.0],
			"workers": 6, "housing": 0, "produces": {"stone": 18.0}, "upkeep": {"gold": 4.0},
			"unique": false, "decor": [P % "resource_stone"],
		},
		{
			"id": "smithy", "name": "Smithy",
			"desc": "Forges iron into tools and arms.",
			"cost": {"gold": 80, "lumber": 30, "stone": 30, "iron": 0},
			"model": B % "blacksmith", "model_scale": 3.0, "footprint": [4.2, 4.0],
			"workers": 3, "housing": 0, "produces": {"iron": 8.0}, "upkeep": {"gold": 5.0},
			"unique": false, "decor": [P % "crate_A_big"],
		},
		{
			"id": "tavern", "name": "Tavern",
			"desc": "Ale and song. Raises the public mood.",
			"cost": {"gold": 90, "lumber": 40, "stone": 10, "iron": 0},
			"model": B % "tavern", "model_scale": 3.0, "footprint": [3.8, 4.2],
			"workers": 3, "housing": 0, "produces": {"fun": 12.0, "gold": 6.0}, "upkeep": {"food": 6.0},
			"unique": false, "decor": [P % "barrel", P % "crate_open"],
		},
		{
			"id": "barracks", "name": "Barracks",
			"desc": "Trains men-at-arms for your host.",
			"cost": {"gold": 120, "lumber": 40, "stone": 40, "iron": 10},
			"model": B % "barracks", "model_scale": 3.0, "footprint": [4.6, 5.0],
			"workers": 4, "housing": 0, "produces": {"manpower": 10.0}, "upkeep": {"gold": 8.0, "food": 6.0},
			"unique": false, "decor": [P % "weaponrack"],
		},
		{
			"id": "dungeon", "name": "Dungeon",
			"desc": "Cells for traitors and troublesome lords.",
			"cost": {"gold": 100, "lumber": 10, "stone": 60, "iron": 10},
			"model": B % "tower_base", "model_scale": 3.0, "footprint": [3.6, 3.6],
			"workers": 2, "housing": 0, "produces": {"order": 3.0}, "upkeep": {"gold": 4.0},
			"unique": true, "decor": [],
		},
		{
			"id": "wall", "name": "Stone Wall",
			"desc": "A length of curtain wall. Hold Cross and drag to lay a line.",
			"cost": {"gold": 5, "lumber": 0, "stone": 12, "iron": 0},
			"model": N % "wall_straight", "model_scale": 3.0, "footprint": [6.0, 2.4],
			"workers": 0, "housing": 0, "produces": {"order": 0.5}, "upkeep": {},
			"unique": false, "decor": [],
		},
		{
			"id": "market", "name": "Market",
			"desc": "Stalls and coin. Merchants grow content.",
			"cost": {"gold": 100, "lumber": 50, "stone": 20, "iron": 0},
			"model": B % "market", "model_scale": 3.0, "footprint": [5.6, 4.2],
			"workers": 4, "housing": 0, "produces": {"gold": 25.0}, "upkeep": {"food": 2.0},
			"unique": false, "decor": [P % "crate_long_A", P % "sack"],
		},
		{
			"id": "chapel", "name": "Chapel",
			"desc": "Prayer and comfort. The clergy approve.",
			"cost": {"gold": 120, "lumber": 30, "stone": 50, "iron": 0},
			"model": B % "church", "model_scale": 3.0, "footprint": [3.4, 3.8],
			"workers": 2, "housing": 0, "produces": {"order": 4.0, "fun": 3.0}, "upkeep": {"gold": 3.0},
			"unique": false, "decor": [],
		},
	]
	return out

## Opening layout for the local sandbox (no campaign): keep plus a small town.
static func sandbox_layout() -> Array[Dictionary]:
	var out: Array[Dictionary] = [
		{"def_id": "keep", "pos": Vector3(0, 0, 0), "rot_y": 0.0},
		{"def_id": "house", "pos": Vector3(-12, 0, 10), "rot_y": PI * 0.5},
		{"def_id": "house", "pos": Vector3(-12, 0, 15), "rot_y": PI * 0.5},
		{"def_id": "house", "pos": Vector3(12, 0, 11), "rot_y": -PI * 0.5},
		{"def_id": "house", "pos": Vector3(-10, 0, -12), "rot_y": 0.0},
		{"def_id": "house", "pos": Vector3(-15, 0, -8), "rot_y": PI * 0.5},
		{"def_id": "tavern", "pos": Vector3(12, 0, 17), "rot_y": -PI * 0.5},
		{"def_id": "market", "pos": Vector3(-5, 0, 22), "rot_y": PI},
		{"def_id": "chapel", "pos": Vector3(13, 0, -10), "rot_y": -PI * 0.5},
		{"def_id": "smithy", "pos": Vector3(18, 0, 3), "rot_y": -PI * 0.5},
		{"def_id": "farm", "pos": Vector3(-26, 0, 6), "rot_y": 0.0},
		{"def_id": "farm", "pos": Vector3(-26, 0, -4), "rot_y": 0.0},
		{"def_id": "lumber_mill", "pos": Vector3(25, 0, -18), "rot_y": -PI * 0.25},
		{"def_id": "quarry", "pos": Vector3(-20, 0, -24), "rot_y": PI * 0.25},
	]
	return out
