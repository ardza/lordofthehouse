extends Node
## Global signal hub. Simulation (Game) emits; presentation (scenes/UI/audio)
## listens. Presentation never mutates simulation state except through the
## Game API. Keep payloads plain (Dictionary / StringName / numbers) so they
## survive save/load and are trivially testable.

# --- Campaign lifecycle ---------------------------------------------------
signal campaign_started
signal campaign_loaded
signal game_over(reason: StringName, text: String)

# --- Time -------------------------------------------------------------------
signal day_passed(day: int)
signal month_passed(month: int)                 # economy ticks here
signal speed_changed(speed: int)                # 0 = paused, 1, 2, 4

# --- Economy / city -----------------------------------------------------------
signal resources_changed                        # read Game.get_resources()
signal building_placed(uid: int, def_id: String)
signal building_removed(uid: int)
signal edict_changed(edict_id: String, active: bool)

# --- Court ----------------------------------------------------------------------
signal council_changed
signal character_changed(char_id: String)
signal factions_changed
signal faction_reaction(faction_id: String, delta: float, text: String)
signal petition_arrived(petition_id: String)
signal petition_resolved(petition_id: String, choice: int)
signal plot_uncovered(char_id: String, text: String)

# --- Realm ------------------------------------------------------------------------
signal province_changed(province_id: String)
signal province_absorbed(province_id: String, by_house: String)
signal rival_action(text: String)
signal battle_requested(setup: Dictionary)      # realm -> router opens battle
signal battle_finished(result: Dictionary)      # battle -> Game.apply_battle_result

# --- Presentation helpers -------------------------------------------------------------
signal notify(text: String, kind: StringName)   # toast: &"info", &"good", &"bad", &"omen"
signal tutorial_hint(hint_id: String)           # UI shows hint if not yet seen

# --- Earned names (appended by sim) --------------------------------------------------
signal epithet_earned(char_id: String, epithet_id: String, forced: bool)  # forced = named by a defining deed
signal army_changed(army_id: String)            # an army marched, arrived, fought or went home
signal fiefs_changed(fief_id: String)           # fief carved, granted, revoked, castle grew

# --- Guided tutorial hooks (TutorialDirector listens; nothing else needs them) ------
signal overlay_opened(key: StringName)          # Overlays.open() showed a screen
signal scene_changed(key: StringName)           # SceneRouter swapped the main scene
## A player action with no sim signal of its own, e.g. &"camera_pan", &"camera_zoom",
## &"camera_orbit", &"select" (detail = seat key / "army:<id>"), &"jump_capital",
## &"divide_mode", &"parcel_marked", &"march_mode", &"build_mode" ("on"/"off"),
## &"gambit" (detail = gambit id), &"battle_start", &"battle_speed",
## &"follow_general", &"cycle_regiment", &"auto_camera".
signal player_action(action: StringName, detail: String)
