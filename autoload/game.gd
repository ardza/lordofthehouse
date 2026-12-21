extends Node
## THE SIMULATION FACADE. Single source of truth for campaign state.
## Scenes and UI read through these methods and mutate ONLY through them.
## All state must round-trip through to_save_dict()/from_save_dict().
##
## CONTRACT (do not rename/remove; implementations may add helpers):
## Every returned Dictionary is a COPY or read-only view; callers never
## mutate it. Colors are stored as Color in memory, as html strings in saves.
##
## Resource ids (StringName): &"food", &"fun", &"lumber", &"stone", &"gold",
##   &"iron", &"manpower", &"order"   (order = Public Mood / Order, 0..100)
## Faction ids: "nobles", "commoners", "merchants", "clergy", "army" (approval 0..100)
## Council seats: "marshal", "coin", "spymaster", "steward"
## Province owners: "player", "rival", "independent"
##
## STUB: replaced by the Simulation agent. Signatures are final.

# ---------------------------------------------------------------- campaign
func new_campaign(house_name: String, sigil: Dictionary, boon_id: String, seed_value: int = 0) -> void:
	## sigil = {"emblem": String (emblem id from data/sigils.json),
	##          "primary": Color, "secondary": Color}
	pass

func has_campaign() -> bool:
	return false

func is_game_over() -> bool:
	return false

## {"name": String, "sigil": {...}, "boon_id": String, "ruler_id": String, "heir_id": String}
func get_player_house() -> Dictionary:
	return {}

func get_house_colors(house: String) -> Dictionary:
	## house = "player" | "rival" | "independent" -> {"primary": Color, "secondary": Color}
	return {"primary": Color.GRAY, "secondary": Color.WHITE}

# ---------------------------------------------------------------- time
func advance_days(days: int) -> void:
	pass

func get_day() -> int:
	return 0

## e.g. "Spring, Year 1 — Day 12"
func get_date_text() -> String:
	return ""

# ---------------------------------------------------------------- resources
func get_resources() -> Dictionary:
	## StringName -> float
	return {}

func get_resource(id: StringName) -> float:
	return 0.0

## Projected change per month: StringName -> float
func get_monthly_delta() -> Dictionary:
	return {}

func can_afford(cost: Dictionary) -> bool:
	return false

func spend(cost: Dictionary) -> bool:
	return false

# ---------------------------------------------------------------- city
## Building defs from data/buildings.json (id, name, desc, icon, cost, model, footprint, effects, ...)
func get_building_defs() -> Array[Dictionary]:
	return []

## Returns new uid (>0) or -1 if not allowed/affordable. Spends cost.
func place_building(def_id: String, pos: Vector3, rot_y: float) -> int:
	return -1

func remove_building(uid: int) -> void:
	pass

## [{uid:int, def_id:String, pos:Vector3, rot_y:float}]
func get_buildings() -> Array[Dictionary]:
	return []

## {"total":int, "housing":int, "workers":int, "idle":int, "soldiers":int}
func get_population() -> Dictionary:
	return {}

## Radius (metres, from keep at origin) of buildable land. Grows with absorbed provinces.
func get_buildable_radius() -> float:
	return 40.0

# ---------------------------------------------------------------- edicts
## [{id, name, desc, effects_text, active:bool}]
func get_edicts() -> Array[Dictionary]:
	return []

## Returns a short player-facing result line.
func set_edict_active(edict_id: String, active: bool) -> String:
	return ""

# ---------------------------------------------------------------- court
## seat -> char_id ("" if empty)
func get_council() -> Dictionary:
	return {}

## {id, name, title, role ("councillor"|"general"|"noble"|"heir"|"ruler"),
##  traits:[String], loyalty:float, ambition:float, skill:float,
##  status ("free"|"dungeon"|"exiled"|"dead"), seat:String, doctrine:String (generals),
##  secret_known:bool, secret_text:String (only if known), portrait:String, land:[province ids]}
func get_character(char_id: String) -> Dictionary:
	return {}

## filter: "all" | "council" | "generals" | "available" | "dungeon" | "court"
func get_characters(filter: String = "all") -> Array[Dictionary]:
	return []

## King's Actions. action: &"appoint" (arg = seat), &"retire", &"imprison",
## &"execute", &"exile", &"pardon" (release from dungeon), &"grant_land" (arg = province_id),
## &"grant_title" (arg = title text), &"ransom".
## Returns {"ok": bool, "message": String, "reactions": [{faction, delta, text}]}
func king_action(action: StringName, char_id: String, arg: String = "") -> Dictionary:
	return {"ok": false, "message": "", "reactions": []}

## Lists actions valid for a character right now: [{action:StringName, label:String, args:[String]}]
func get_available_actions(char_id: String) -> Array[Dictionary]:
	return []

## faction_id -> {"name": String, "approval": float, "mood_text": String}
func get_factions() -> Dictionary:
	return {}

# ---------------------------------------------------------------- petitions
func has_pending_petition() -> bool:
	return false

## {id, title, petitioner, portrait, lines:[String] (<=3), choices:[{label, hint}]}
func get_pending_petition() -> Dictionary:
	return {}

## Returns {"message": String (<=3 lines), "effects_text": String}
func resolve_petition(petition_id: String, choice_index: int) -> Dictionary:
	return {}

# ---------------------------------------------------------------- realm
## [{id, name, owner, absorbed:bool, loyalty:float (to player 0..100), rival_loyalty:float,
##   specialty:String, specialty_text:String, map_pos:Vector2, garrison:int, unrest:float, warden:String}]
func get_provinces() -> Array[Dictionary]:
	return []

func get_province(province_id: String) -> Dictionary:
	return {}

## action: &"trade", &"gift", &"envoy", &"protect", &"absorb", &"demand", &"attack"
## Returns {"ok": bool, "message": String}. &"attack" emits EventBus.battle_requested.
func province_action(province_id: String, action: StringName) -> Dictionary:
	return {"ok": false, "message": ""}

## [{action:StringName, label:String, cost_text:String, enabled:bool, reason:String}]
func get_province_actions(province_id: String) -> Array[Dictionary]:
	return []

## {name, house_name, colors, strength, stance_text, claimant:bool}
func get_rival() -> Dictionary:
	return {}

# ---------------------------------------------------------------- war
## Builds a battle setup dict (see docs/ARCHITECTURE.md "Battle contract").
func make_battle_setup(province_id: String, player_attacking: bool) -> Dictionary:
	return {}

func apply_battle_result(result: Dictionary) -> void:
	pass

# ---------------------------------------------------------------- persistence
func to_save_dict() -> Dictionary:
	return {}

func from_save_dict(d: Dictionary) -> void:
	pass
