class_name CharacterVisual
extends Node3D
## Model-agnostic animated character. Gameplay code only ever asks for
## LOGICAL animations; the per-model mapping lives in MODELS below, so the
## art can be swapped (KayKit -> Quaternius -> ...) without touching battle
## or city code.
##
##   var v := CharacterVisual.new(); v.model_id = &"knight"; add_child(v)
##   v.play(&"walk"); v.play_once(&"attack"); v.set_speed_scale(1.2)
##
## Logical animations: idle, ready_idle, walk, run, rout, attack, attack_alt,
## attack_alt2, thrust, bash, block, block_hit, hit, hit_heavy, death,
## death_alt, death_alt2, shoot, aim, draw, release, cheer, work, sit.
## (KayKit models only map the original subset; missing ones are ignored.)
##
##   var t := v.get_attack_impact_time(v.play_once(&"attack"))  # sync damage/sparks

const MODELS: Dictionary = {
	&"knight": {
		"scene": "res://assets/kaykit/characters/Knight.glb",
		"scale": 0.55,
		"anims": {
			&"idle": "Idle", &"walk": "Walking_A", &"run": "Running_A",
			&"attack": "1H_Melee_Attack_Chop", &"attack_alt": "1H_Melee_Attack_Slice_Diagonal",
			&"block": "Blocking", &"hit": "Hit_A", &"death": "Death_A", &"shoot": "1H_Ranged_Shoot",
			&"aim": "1H_Ranged_Aiming", &"cheer": "Cheer", &"work": "Interact", &"sit": "Sit_Floor_Idle",
		},
	},
	&"barbarian": {
		"scene": "res://assets/kaykit/characters/Barbarian.glb",
		"scale": 0.55,
		"anims": {
			&"idle": "Idle", &"walk": "Walking_A", &"run": "Running_A",
			&"attack": "2H_Melee_Attack_Chop", &"attack_alt": "2H_Melee_Attack_Slice",
			&"block": "Blocking", &"hit": "Hit_B", &"death": "Death_B", &"shoot": "1H_Ranged_Shoot",
			&"aim": "1H_Ranged_Aiming", &"cheer": "Cheer", &"work": "Interact", &"sit": "Sit_Floor_Idle",
		},
	},
	&"rogue": {
		"scene": "res://assets/kaykit/characters/Rogue.glb",
		"scale": 0.55,
		"anims": {
			&"idle": "Idle", &"walk": "Walking_B", &"run": "Running_B",
			&"attack": "1H_Melee_Attack_Stab", &"attack_alt": "Dualwield_Melee_Attack_Slice",
			&"block": "Blocking", &"hit": "Hit_A", &"death": "Death_A", &"shoot": "2H_Ranged_Shoot",
			&"aim": "2H_Ranged_Aiming", &"cheer": "Cheer", &"work": "Interact", &"sit": "Sit_Floor_Idle",
		},
	},
	&"rogue_hooded": {
		"scene": "res://assets/kaykit/characters/Rogue_Hooded.glb",
		"scale": 0.55,
		"anims": {
			&"idle": "Idle", &"walk": "Walking_C", &"run": "Running_B",
			&"attack": "1H_Melee_Attack_Stab", &"attack_alt": "1H_Melee_Attack_Slice_Horizontal",
			&"block": "Blocking", &"hit": "Hit_B", &"death": "Death_B", &"shoot": "2H_Ranged_Shoot",
			&"aim": "2H_Ranged_Aiming", &"cheer": "Cheer", &"work": "PickUp", &"sit": "Sit_Floor_Idle",
		},
	},
	&"mage": {
		"scene": "res://assets/kaykit/characters/Mage.glb",
		"scale": 0.55,
		"anims": {
			&"idle": "Idle", &"walk": "Walking_A", &"run": "Running_A",
			&"attack": "1H_Melee_Attack_Stab", &"attack_alt": "Spellcast_Shoot",
			&"block": "Blocking", &"hit": "Hit_A", &"death": "Death_A", &"shoot": "Spellcast_Shoot",
			&"aim": "Spellcasting", &"cheer": "Cheer", &"work": "Use_Item", &"sit": "Sit_Chair_Idle",
		},
	},
	# ------------------------------------------------------------------------
	# MRPG cast (user-approved direction, wired per troop by the Battle/City
	# engineers). "Modular RPG Characters" by System G6 / Qoma (OpenGameArt,
	# CC0), one GLB per outfit. Animation sources, all retargeted onto one
	# humanoid skeleton (%GeneralSkeleton) by Godot's BoneMap at import:
	#   kk/  KayKit Adventurers (CC0) combat set, hands re-baked so weapons
	#        follow KayKit's authored weapon motion (tools/render_bake_weapon_grips.gd)
	#   q/   Quaternius Ultimate Modular Men (CC0): natural walk, hit reacts
	#   (no prefix) the MRPG rig's own clips: bow, gathering, deaths
	# Weapons: Quaternius Medieval Weapons (CC0), re-tinted to steel and wood.
	&"mrpg_knight": {
		"scene": MRPG_DIR + "mrpg_knight.glb", "scale": MRPG_SCALE, "libs": MRPG_LIBS,
		"anims": SWORD_ANIMS, "props": [P_SWORD, P_HEATER],
	},
	&"mrpg_general": {
		"scene": MRPG_DIR + "mrpg_knight.glb", "scale": MRPG_SCALE * 1.03, "libs": MRPG_LIBS,
		"anims": GREAT_ANIMS, "props": [P_GREATSWORD],
	},
	&"mrpg_man_at_arms": {
		"scene": MRPG_DIR + "mrpg_man_at_arms.glb", "scale": MRPG_SCALE, "libs": MRPG_LIBS,
		"anims": SWORD_ANIMS, "props": [P_SWORD, P_ROUND],
	},
	&"mrpg_levy": {
		"scene": MRPG_DIR + "mrpg_levy.glb", "scale": MRPG_SCALE, "libs": MRPG_LIBS,
		"anims": SPEAR_ANIMS, "props": [P_SPEAR],
	},
	&"mrpg_archer": {
		"scene": MRPG_DIR + "mrpg_archer.glb", "scale": MRPG_SCALE, "libs": MRPG_LIBS,
		"anims": BOW_ANIMS, "props": [P_BOW],
	},
	&"mrpg_peasant": {
		"scene": MRPG_DIR + "mrpg_peasant.glb", "scale": MRPG_SCALE, "libs": MRPG_LIBS,
		"anims": CIVILIAN_ANIMS,
	},
	&"mrpg_peasant_f": {
		"scene": MRPG_DIR + "mrpg_peasant_f.glb", "scale": MRPG_SCALE, "libs": MRPG_LIBS,
		"anims": CIVILIAN_ANIMS,
	},
	&"mrpg_smith": {
		"scene": MRPG_DIR + "mrpg_smith.glb", "scale": MRPG_SCALE, "libs": MRPG_LIBS,
		"anims": SMITH_ANIMS, "props": [P_HAMMER],
	},
	# Rival house: same bodies, darker blood-and-soot cloth/leather (metal kept)
	# and swapped shield shapes so the two lines read apart at a glance.
	&"mrpg_rival_knight": {
		"scene": MRPG_DIR + "mrpg_knight.glb", "scale": MRPG_SCALE, "libs": MRPG_LIBS,
		"anims": SWORD_ANIMS, "props": [P_SWORD, P_ROUND], "tint": RIVAL_TINT, "metal_tint": RIVAL_METAL, "team": RIVAL_TEAM,
	},
	&"mrpg_rival_general": {
		"scene": MRPG_DIR + "mrpg_knight.glb", "scale": MRPG_SCALE * 1.03, "libs": MRPG_LIBS,
		"anims": GREAT_ANIMS, "props": [P_GREATSWORD], "tint": RIVAL_TINT, "metal_tint": RIVAL_METAL, "team": RIVAL_TEAM,
	},
	&"mrpg_rival_man_at_arms": {
		"scene": MRPG_DIR + "mrpg_man_at_arms.glb", "scale": MRPG_SCALE, "libs": MRPG_LIBS,
		"anims": SWORD_ANIMS, "props": [P_SWORD, P_HEATER], "tint": RIVAL_TINT, "metal_tint": RIVAL_METAL, "team": RIVAL_TEAM,
	},
	&"mrpg_rival_levy": {
		"scene": MRPG_DIR + "mrpg_levy.glb", "scale": MRPG_SCALE, "libs": MRPG_LIBS,
		"anims": SPEAR_ANIMS, "props": [P_SPEAR], "tint": RIVAL_TINT, "metal_tint": RIVAL_METAL, "team": RIVAL_TEAM,
	},
	&"mrpg_rival_archer": {
		"scene": MRPG_DIR + "mrpg_archer.glb", "scale": MRPG_SCALE, "libs": MRPG_LIBS,
		"anims": BOW_ANIMS, "props": [P_BOW], "tint": RIVAL_TINT, "metal_tint": RIVAL_METAL, "team": RIVAL_TEAM,
	},
}

const MRPG_DIR: String = "res://assets/candidates/mrpg/"
const MRPG_SCALE: float = 0.43     # source rig is ~4.2 units tall -> ~1.8 m
const MRPG_LIBS: Dictionary = {
	"kk": "res://assets/candidates/anims/kk_mrpg.res",
	"q": "res://assets/candidates/anims/q_anims.glb",
}
const RIVAL_TINT: Color = Color(0.72, 0.42, 0.38)
const RIVAL_METAL: Color = Color(0.8, 0.7, 0.6)
## Default shield paint until Battle calls set_team_colors().
const PLAYER_TEAM: Array[Color] = [Color(0.42, 0.07, 0.06), Color(0.78, 0.6, 0.24)]
const RIVAL_TEAM: Array[Color] = [Color(0.1, 0.16, 0.3), Color(0.82, 0.8, 0.72)]
## The MRPG head textures are near-white; warm them to a weathered skin tone.
const MRPG_SKIN: Color = Color(0.95, 0.74, 0.6)

const SWORD_ANIMS: Dictionary = {
	&"idle": "kk/Idle", &"ready_idle": "kk/Idle", &"walk": "kk/Walking_A", &"run": "kk/Running_A",
	&"rout": "kk/Running_B",
	&"attack": "kk/1H_Melee_Attack_Chop", &"attack_alt": "kk/1H_Melee_Attack_Slice_Diagonal",
	&"attack_alt2": "kk/1H_Melee_Attack_Slice_Horizontal", &"thrust": "kk/1H_Melee_Attack_Stab",
	&"bash": "kk/Block_Attack", &"block": "kk/Blocking", &"block_hit": "kk/Block_Hit",
	&"hit": "kk/Hit_A", &"hit_heavy": "kk/Hit_B",
	&"death": "kk/Death_A", &"death_alt": "kk/Death_B", &"death_alt2": "death",
	&"shoot": "kk/Throw", &"aim": "kk/Blocking", &"draw": "kk/Blocking", &"release": "kk/Throw",
	&"cheer": "kk/Cheer", &"work": "kk/Interact", &"sit": "kk/Sit_Floor_Idle",
}
const GREAT_ANIMS: Dictionary = {
	&"idle": "kk/2H_Melee_Idle", &"ready_idle": "kk/2H_Melee_Idle", &"walk": "kk/Walking_B",
	&"run": "kk/Running_A", &"rout": "kk/Running_B",
	&"attack": "kk/2H_Melee_Attack_Chop", &"attack_alt": "kk/2H_Melee_Attack_Slice",
	&"attack_alt2": "kk/2H_Melee_Attack_Spin", &"thrust": "kk/2H_Melee_Attack_Stab",
	&"bash": "kk/2H_Melee_Attack_Stab", &"block": "kk/2H_Melee_Idle", &"block_hit": "kk/Hit_A",
	&"hit": "kk/Hit_A", &"hit_heavy": "kk/Hit_B",
	&"death": "kk/Death_A", &"death_alt": "kk/Death_B", &"death_alt2": "death",
	&"shoot": "kk/Throw", &"aim": "kk/2H_Melee_Idle", &"draw": "kk/2H_Melee_Idle", &"release": "kk/Throw",
	&"cheer": "kk/Cheer", &"work": "kk/Interact", &"sit": "kk/Sit_Floor_Idle",
}
const SPEAR_ANIMS: Dictionary = {
	&"idle": "kk/Idle", &"ready_idle": "kk/Idle", &"walk": "kk/Walking_A", &"run": "kk/Running_A",
	&"rout": "kk/Running_B",
	&"attack": "kk/1H_Melee_Attack_Stab", &"attack_alt": "kk/2H_Melee_Attack_Stab",
	&"attack_alt2": "kk/1H_Melee_Attack_Chop", &"thrust": "kk/1H_Melee_Attack_Stab",
	&"bash": "kk/2H_Melee_Attack_Stab", &"block": "kk/Blocking", &"block_hit": "kk/Block_Hit",
	&"hit": "kk/Hit_A", &"hit_heavy": "kk/Hit_B",
	&"death": "kk/Death_A", &"death_alt": "kk/Death_B", &"death_alt2": "death",
	&"shoot": "kk/Throw", &"aim": "kk/Idle", &"draw": "kk/Idle", &"release": "kk/Throw",
	&"cheer": "kk/Cheer", &"work": "kk/Interact", &"sit": "kk/Sit_Floor_Idle",
}
const BOW_ANIMS: Dictionary = {
	&"idle": "idle_combat_two_handed_bow", &"ready_idle": "idle_combat_two_handed_bow",
	&"walk": "q/Walk", &"run": "run", &"rout": "q/Run",
	&"attack": "cast_two_handed_bow_2", &"attack_alt": "cast_two_handed_bow_2",
	&"attack_alt2": "cast_two_handed_bow_2", &"thrust": "cast_two_handed_bow_2",
	&"bash": "cast_two_handed_bow_2", &"block": "idle_combat_two_handed_bow", &"block_hit": "q/HitRecieve",
	&"hit": "q/HitRecieve", &"hit_heavy": "q/HitRecieve_2",
	&"death": "death", &"death_alt": "kk/Death_B", &"death_alt2": "kk/Death_A",
	&"shoot": "cast_two_handed_bow", &"aim": "channel_two_handed_bow", &"draw": "channel_two_handed_bow_2",
	&"release": "cast_two_handed_bow",
	&"cheer": "power_up", &"work": "gathering", &"sit": "kk/Sit_Floor_Idle",
}
const CIVILIAN_ANIMS: Dictionary = {
	&"idle": "idle", &"ready_idle": "idle_combat_unarmed", &"walk": "q/Walk", &"run": "run",
	&"rout": "q/Run",
	&"attack": "kk/1H_Melee_Attack_Chop", &"attack_alt": "kk/1H_Melee_Attack_Slice_Diagonal",
	&"attack_alt2": "kk/1H_Melee_Attack_Stab", &"thrust": "kk/1H_Melee_Attack_Stab",
	&"bash": "kk/Block_Attack", &"block": "kk/Blocking", &"block_hit": "kk/Block_Hit",
	&"hit": "q/HitRecieve", &"hit_heavy": "q/HitRecieve_2",
	&"death": "death", &"death_alt": "q/Death", &"death_alt2": "kk/Death_B",
	&"shoot": "kk/Throw", &"aim": "idle", &"draw": "idle", &"release": "kk/Throw",
	&"cheer": "q/Wave", &"work": "gathering", &"sit": "kk/Sit_Floor_Idle",
}
const SMITH_ANIMS: Dictionary = {
	&"idle": "idle", &"ready_idle": "kk/Idle", &"walk": "q/Walk", &"run": "run",
	&"rout": "q/Run",
	&"attack": "kk/1H_Melee_Attack_Chop", &"attack_alt": "kk/1H_Melee_Attack_Slice_Diagonal",
	&"attack_alt2": "kk/1H_Melee_Attack_Stab", &"thrust": "kk/1H_Melee_Attack_Stab",
	&"bash": "kk/Block_Attack", &"block": "kk/Blocking", &"block_hit": "kk/Block_Hit",
	&"hit": "q/HitRecieve", &"hit_heavy": "q/HitRecieve_2",
	&"death": "death", &"death_alt": "q/Death", &"death_alt2": "kk/Death_B",
	&"shoot": "kk/Throw", &"aim": "idle", &"draw": "idle", &"release": "kk/Throw",
	&"cheer": "kk/Cheer", &"work": "kk/1H_Melee_Attack_Chop", &"sit": "kk/Sit_Floor_Idle",
}

# Props. Every prop is placed from the hand bone's ANATOMICAL frame (after the
# humanoid retarget all MRPG hands share it): +Y runs from the wrist to the
# knuckles, +Z is the palm side, +X is the index-finger side on the right hand
# (little-finger side on the left). A closed fist holds a handle along the X
# axis, so blades leave the hand on the thumb/index side, pommel at the little
# finger, edge in line with the knuckles. Fingers are curled procedurally
# (_HandRig) so the fist actually closes around the grip.
#   hand  "R"/"L"           which hand holds it
#   basis                   prop axes expressed in hand space
#   grip                    point in the prop (metres, prop space) that sits in the palm
#   size                    uniform scale
#   kind                    PropMaterials look set
#   mode                    &"" (rigid in hand), &"shield", &"spear", &"bow", &"great"
const PALM_R: Vector3 = Vector3(-0.012, 0.085, 0.03)
const PALM_L: Vector3 = Vector3(0.012, 0.085, 0.03)
const R_BLADE: Basis = Basis(Vector3(0, 1, 0), Vector3(1, 0, 0), Vector3(0, 0, -1))
# Shields are strapped to the left forearm (enarmes): face out of the back
# of the forearm, top toward the thumb, centre a hand-length up the forearm
# from the fist. The guard IK (_HandRig._guard) brings the forearm across the
# chest so the shield squares up to the enemy.
const L_SHIELD: Basis = Basis(Vector3(0, -1, 0), Vector3(-1, 0, 0), Vector3(0, 0, -1))
const L_HEATER: Basis = L_SHIELD
const WEAPON_DIR: String = "res://assets/candidates/weapons/"
const P_SWORD: Dictionary = {"hand": "R", "scene": WEAPON_DIR + "sword.glb", "basis": R_BLADE,
	"grip": Vector3(0, -0.01, 0), "kind": &"blade"}
const P_GREATSWORD: Dictionary = {"hand": "R", "scene": WEAPON_DIR + "sword_big.glb", "basis": R_BLADE,
	"grip": Vector3(0, 0.2, 0), "kind": &"blade", "mode": &"great", "grip2": Vector3(0, 0.05, 0)}
const P_SPEAR: Dictionary = {"hand": "R", "scene": WEAPON_DIR + "spear.glb", "basis": R_BLADE,
	"grip": Vector3(0, 0.3, 0), "kind": &"spear", "mode": &"spear"}
const P_HAMMER: Dictionary = {"hand": "R", "scene": WEAPON_DIR + "hammer_small.glb", "basis": R_BLADE,
	"grip": Vector3(0, -0.02, 0), "kind": &"blade"}
const P_ROUND: Dictionary = {"hand": "L", "scene": WEAPON_DIR + "shield_round.glb", "basis": L_SHIELD,
	"grip": Vector3(-0.13, 0, -0.1), "size": 0.8, "kind": &"shield", "mode": &"shield"}
const P_HEATER: Dictionary = {"hand": "L", "scene": WEAPON_DIR + "shield_heater.glb", "basis": L_HEATER,
	"grip": Vector3(-0.12, 0.06, -0.08), "size": 0.92, "kind": &"shield_heater", "mode": &"shield"}
const P_BOW: Dictionary = {"hand": "L", "scene": WEAPON_DIR + "bow_wooden.glb", "basis": L_SHIELD,
	"grip": Vector3.ZERO, "kind": &"bow", "mode": &"bow"}
const ARROW_SCENE: String = WEAPON_DIR + "arrow.glb"
const LEVELLED: Array[StringName] = [&"attack", &"attack_alt", &"attack_alt2", &"thrust", &"bash"]
const BOW_AIMING: Array[StringName] = [&"draw", &"aim", &"release", &"shoot", &"attack", &"attack_alt",
	&"attack_alt2", &"thrust", &"bash"]
const NOCKED: Array[StringName] = [&"draw", &"aim"]
const GUARDING: Array[StringName] = [&"block", &"block_hit", &"bash"]
## Clips whose arms are pulled in toward the body (the MRPG proportions make
## the KayKit rest/locomotion arms splay out like a gorilla's).
const TUCKED: Array[StringName] = [&"idle", &"ready_idle", &"walk", &"run", &"rout"]
## Fighting stance: pelvis dropped, knees bent, feet a little wider.
const STANCE: Array[StringName] = [&"ready_idle", &"attack", &"attack_alt", &"attack_alt2", &"thrust",
	&"bash", &"block", &"block_hit", &"aim", &"draw", &"release", &"shoot"]
## Clips whose feet travel; foot planting stays off so the heel-toe roll plays.
const UNPLANTED: Array[StringName] = [&"walk", &"run", &"rout", &"cheer", &"sit", &"work",
	&"death", &"death_alt", &"death_alt2", &"hit_heavy"]

## Seconds from the start of a clip to the moment the blow lands (measured from
## the weapon-tip speed peak of the source clip, +40 ms). Keyed by real clip name.
const IMPACT: Dictionary = {
	"kk/1H_Melee_Attack_Chop": 0.64, "kk/1H_Melee_Attack_Slice_Diagonal": 0.47,
	"kk/1H_Melee_Attack_Slice_Horizontal": 0.31, "kk/1H_Melee_Attack_Stab": 0.42,
	"kk/2H_Melee_Attack_Chop": 0.86, "kk/2H_Melee_Attack_Slice": 0.42,
	"kk/2H_Melee_Attack_Stab": 0.42, "kk/2H_Melee_Attack_Spin": 0.77,
	"kk/Block_Attack": 0.39, "kk/Throw": 0.77,
	"cast_two_handed_bow": 0.12, "cast_two_handed_bow_2": 0.2,
}

## play_once(&"attack") / (&"death") / (&"hit") pick a random variant the model has.
const VARIANTS: Dictionary = {
	&"attack": [&"attack", &"attack_alt", &"attack_alt2"],
	&"death": [&"death", &"death_alt", &"death_alt2"],
}
const DEATHS: Array[StringName] = [&"death", &"death_alt", &"death_alt2"]
const LOOPING: Array[StringName] = [&"idle", &"ready_idle", &"walk", &"run", &"rout", &"block", &"aim", &"sit", &"work"]

@export var model_id: StringName = &"knight"
## Per-instance tempo jitter so a line of soldiers never moves in lockstep.
@export var speed_jitter: float = 0.08

var _model: Node3D
var _player: AnimationPlayer
var _anims: Dictionary = {}
var _current: StringName = &""
var _loop_anim: StringName = &"idle"
var _dead: bool = false
var _speed: float = 1.0
var _jitter: float = 1.0

var _skeleton: Skeleton3D
var _slots: Array[_PropSlot] = []
var _painted: Array[GeometryInstance3D] = []
var _team: Array = []
var _arrow: Node3D
var _rig: _HandRig
var _has_shield: bool = false
var _spear: bool = false
var _w_arms: float = 0.0
var _w_block: float = 0.0
var _w_tuck: float = 0.0
var _draw: float = 0.0
var _strike: float = 0.0
var _shoulder_l: int = -1
var _w_level: float = 0.0
var _w_aim: float = 0.0
var _w_dead: float = 0.0
var _w_guard: float = 0.0
var _w_stance: float = 0.0
var _w_plant: float = 1.0

static var _scene_cache: Dictionary = {}
static var _material_cache: Dictionary = {}

func _ready() -> void:
	_jitter = 1.0 + randf_range(-speed_jitter, speed_jitter)
	_build()

func _build() -> void:
	var def: Dictionary = MODELS.get(model_id, MODELS[&"knight"])
	var path: String = def["scene"]
	var ps: PackedScene = _scene_cache.get(path) as PackedScene
	if ps == null:
		ps = load(path) as PackedScene
		_scene_cache[path] = ps
	_model = ps.instantiate() as Node3D
	var sc: float = float(def.get("scale", 1.0))
	_model.scale = Vector3.ONE * sc
	_model.rotation.y = PI   # glTF faces +Z; our convention: forward = -Z
	add_child(_model)
	_anims = def["anims"]
	_player = _model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if _player != null:
		var libs: Dictionary = def.get("libs", {})
		for lib_name: String in libs:
			var lib: AnimationLibrary = _library(String(libs[lib_name]))
			if lib != null and not _player.has_animation_library(lib_name):
				_player.add_animation_library(lib_name, lib)
		for logical: StringName in LOOPING:
			var real: String = String(_anims.get(logical, ""))
			if real != "" and _player.has_animation(real):
				_player.get_animation(real).loop_mode = Animation.LOOP_LINEAR
		_player.playback_default_blend_time = 0.15
		_player.speed_scale = _speed * _jitter
		_player.animation_finished.connect(_on_finished)
	if def.has("tint") or def.has("libs"):
		_apply_tint(def.get("tint", Color.WHITE) as Color, def.get("metal_tint", Color.WHITE) as Color,
			MRPG_SKIN if def.has("libs") else Color.WHITE, String(model_id))
	if _team.is_empty() and def.has("libs"):
		_team = def.get("team", PLAYER_TEAM) as Array
	_setup_props(def.get("props", []) as Array)
	play(&"idle")
	# Desynchronise idles across a formation.
	if _player != null and _player.current_animation != "":
		_player.seek(randf() * _player.current_animation_length, true)

## House colours for painted props (shield faces). Battle calls this once per
## soldier; cheap (per-instance shader uniforms, materials stay shared).
func set_team_colors(primary: Color, secondary: Color) -> void:
	_team = [primary, secondary]
	for g: GeometryInstance3D in _painted:
		if is_instance_valid(g):
			g.set_instance_shader_parameter(&"team_primary", primary)
			g.set_instance_shader_parameter(&"team_secondary", secondary)

func _instance_scene(path: String) -> Node3D:
	var ps: PackedScene = _scene_cache.get(path) as PackedScene
	if ps == null:
		ps = load(path) as PackedScene if ResourceLoader.exists(path) else null
		_scene_cache[path] = ps
	return ps.instantiate() as Node3D if ps != null else null

## Props live directly under this node and are re-placed from the final
## (animated + IK) skeleton pose every frame, see _place_props().
func _setup_props(props: Array) -> void:
	var sks: Array[Node] = _model.find_children("*", "Skeleton3D", true, false)
	if sks.is_empty() or props.is_empty():
		return
	_skeleton = sks[0] as Skeleton3D
	var held: Dictionary = {}
	var great: Dictionary = {}
	for prop: Dictionary in props:
		var side: String = String(prop.get("hand", "R"))
		var bone: int = _skeleton.find_bone("RightHand" if side == "R" else "LeftHand")
		if bone < 0:
			continue
		var node: Node3D = _instance_scene(String(prop["scene"]))
		if node == null:
			continue
		add_child(node)
		_painted.append_array(PropMaterials.apply(node, prop.get("kind", &"blade") as StringName))
		var slot := _PropSlot.new()
		slot.node = node
		slot.def = prop
		slot.bone = bone
		slot.palm = PALM_R if side == "R" else PALM_L
		slot.mode = prop.get("mode", &"") as StringName
		slot.size = float(prop.get("size", 1.0))
		_slots.append(slot)
		held[side] = true
		if slot.mode == &"shield":
			_has_shield = true
		if slot.mode == &"great":
			held["L"] = true
			great = prop
		if slot.mode == &"spear":
			held["L"] = true   # two-handed: the lead hand closes on the shaft
			_spear = true
		if slot.mode == &"bow":
			_arrow = _instance_scene(ARROW_SCENE)
			if _arrow != null:
				add_child(_arrow)
				PropMaterials.apply(_arrow, &"arrow")
				_arrow.visible = false
			_shoulder_l = _skeleton.find_bone("LeftUpperArm")
	if _slots.is_empty():
		return
	var rig := _HandRig.new()
	rig.name = "HandRig"
	_skeleton.add_child(rig)
	rig.setup(_skeleton, held.has("R"), held.has("L"))
	_rig = rig
	rig.spine = _skeleton.find_bone("Spine")
	rig.setup_legs(_skeleton)
	# Skeleton units per metre: undo the model scale and any armature scale.
	var sk_scale: float = 1.0
	var n: Node = _skeleton
	while n != null and n != self:
		if n is Node3D:
			sk_scale *= (n as Node3D).scale.x
		n = n.get_parent()
	rig.metre = 1.0 / maxf(sk_scale, 0.0001)
	rig.ik_chain = PackedInt32Array([_skeleton.find_bone("LeftUpperArm"),
		_skeleton.find_bone("LeftLowerArm"), _skeleton.find_bone("LeftHand")])
	rig.ik_chain_r = PackedInt32Array([_skeleton.find_bone("RightUpperArm"),
		_skeleton.find_bone("RightLowerArm"), _skeleton.find_bone("RightHand")])
	rig.ik_palm = PALM_L / maxf(_model.scale.x, 0.001)
	rig.ik_palm_r = PALM_R / maxf(_model.scale.x, 0.001)
	rig.arm_mode = &"spear" if _spear else &""
	rig.ik_weight = 0.0
	if not great.is_empty():
		rig.ik_weight = 1.0
		rig.ik_bone = _skeleton.find_bone("RightHand")
		# Left palm closes on the long grip one hand-width below the right fist.
		var g2: Vector3 = (great.get("grip2", Vector3.ZERO) as Vector3) - (great["grip"] as Vector3)
		rig.ik_offset = (PALM_R + (great["basis"] as Basis) * g2) / maxf(_model.scale.x, 0.001)
	_skeleton.skeleton_updated.connect(_place_props)
	if _team.size() == 2:
		set_team_colors(_team[0] as Color, _team[1] as Color)

func _process(delta: float) -> void:
	Trace.tick("charvis proc")
	if _slots.is_empty():
		return
	var k: float = clampf(delta / 0.18, 0.0, 1.0)
	_w_level = move_toward(_w_level, 1.0 if LEVELLED.has(_current) else 0.0, k)
	_w_aim = move_toward(_w_aim, 1.0 if BOW_AIMING.has(_current) else 0.0, k)
	_w_dead = move_toward(_w_dead, 1.0 if _dead else 0.0, k * 0.6)
	_w_guard = move_toward(_w_guard, 1.0 if GUARDING.has(_current) else 0.0, k)
	_w_stance = move_toward(_w_stance, 1.0 if STANCE.has(_current) else 0.0, k * 0.7)
	_w_plant = move_toward(_w_plant, 0.0 if UNPLANTED.has(_current) else 1.0, k)
	if _rig != null:
		_rig.stance_weight = _w_stance
		_rig.plant_weight = _w_plant
		_update_action(k)
		var want: float = 0.0 if (_dead or _current in [&"cheer", &"hit", &"hit_heavy", &"work"]) else 1.0
		_rig.ik_weight = move_toward(_rig.ik_weight, want, k)
		_w_arms = move_toward(_w_arms, 1.0 if (_spear and STANCE.has(_current) and not _dead) else 0.0, k)
		_w_block = move_toward(_w_block, 1.0 if _current in [&"block", &"block_hit", &"bash"] else 0.0, k)
		_w_tuck = move_toward(_w_tuck, 1.0 if TUCKED.has(_current) else 0.0, k)
		_push_arms()
		if _has_shield:
			# Shield up in a fight; carried low in front of the belly at ready.
			var ready: bool = _current == &"ready_idle"
			_rig.guard_weight = maxf(_w_guard, 0.9 if ready else 0.0) if not _dead else _w_guard
			_rig.guard_low = move_toward(_rig.guard_low, 1.0 if ready else 0.0, k)
			_rig.guard_reach = 0.3 if _current == &"bash" else 0.0

func _place_props() -> void:
	if not is_inside_tree():
		return
	var to_local: Transform3D = global_transform.affine_inverse() * _skeleton.global_transform
	for slot: _PropSlot in _slots:
		var hand: Transform3D = to_local * _skeleton.get_bone_global_pose(slot.bone)
		hand.basis = hand.basis.orthonormalized()
		var palm: Vector3 = hand.origin + hand.basis * slot.palm
		var grip: Vector3 = slot.def.get("grip", Vector3.ZERO) as Vector3
		var held_b: Basis = hand.basis * (slot.def.get("basis", Basis.IDENTITY) as Basis)
		var t: Transform3D = _held(held_b, palm, grip, slot.size)
		match slot.mode:
			&"shield":
				pass   # rigid on the forearm; the guard IK moves the arm
			&"spear":
				# Grounded and upright at rest, levelled at the enemy to strike.
				var up_b := Basis(Vector3.RIGHT, -0.1)
				var rest := Transform3D(up_b, Vector3(palm.x, 0.53, palm.z))
				var lvl_b := Basis(Vector3.RIGHT, -PI * 0.5 - 0.06)
				var fight: Transform3D = _held(lvl_b, palm, grip, slot.size)
				if _rig != null and _rig.arm_mode == &"spear" and _rig.spear_dir != Vector3.ZERO:
					# The arm layer owns the shaft line: tip along it, rear fist at the grip.
					var dl: Vector3 = (to_local.basis * _rig.spear_dir).normalized()
					var side: Vector3 = dl.cross(Vector3.UP)
					side = side.normalized() if side.length() > 0.01 else Vector3.RIGHT
					fight = _held(Basis(side, dl, side.cross(dl)), palm, grip, slot.size)
				var stance: Transform3D = rest.interpolate_with(fight, maxf(_w_level, _w_arms))
				t = stance.interpolate_with(t, _w_dead)
			&"bow":
				# Bow vertical in the left fist, string toward the archer, in the
				# plane of the bow arm while aiming.
				var aim := Vector3(0.0, 0.0, -1.0)
				if _shoulder_l >= 0:
					var sh: Vector3 = to_local * _skeleton.get_bone_global_pose(_shoulder_l).origin
					var arm := Vector3(palm.x - sh.x, 0.0, palm.z - sh.z)
					if arm.length() > 0.05:
						aim = aim.slerp(arm.normalized(), _w_aim) if aim.dot(arm.normalized()) > -0.95 else arm.normalized()
				var bx: Vector3 = -aim.normalized()
				var bow_b := Basis(bx, Vector3.UP, bx.cross(Vector3.UP)).rotated(bx.cross(Vector3.UP).normalized(), 0.12 * _w_aim)
				t = _held(bow_b, palm, grip, slot.size).interpolate_with(t, _w_dead)
				if _arrow != null:
					_place_arrow(to_local, palm)
		slot.node.transform = t

func _held(b: Basis, palm: Vector3, grip: Vector3, size: float) -> Transform3D:
	var sb: Basis = b.scaled(Vector3.ONE * size)
	return Transform3D(sb, palm - sb * grip)

func _place_arrow(to_local: Transform3D, bow_palm: Vector3) -> void:
	var show: bool = NOCKED.has(_current) and not _dead
	_arrow.visible = show
	if not show:
		return
	var rh: int = _skeleton.find_bone("RightHand")
	var hand: Transform3D = to_local * _skeleton.get_bone_global_pose(rh)
	hand.basis = hand.basis.orthonormalized()
	var nock: Vector3 = hand.origin + hand.basis * PALM_R
	var dir: Vector3 = bow_palm - nock
	if dir.length() < 0.05:
		_arrow.visible = false
		return
	_arrow.transform = Transform3D(Basis.looking_at(-dir.normalized(), Vector3.UP), nock)

class _PropSlot extends RefCounted:
	var node: Node3D
	var def: Dictionary
	var bone: int = -1
	var palm: Vector3 = Vector3.ZERO
	var mode: StringName = &""
	var size: float = 1.0

## Closes the fists that hold something (relaxes the others) and, for
## two-handed weapons, pulls the left hand onto the grip with an analytic
## two-bone IK that keeps the animated elbow plane.
class _HandRig extends SkeletonModifier3D:
	const FINGERS: Array[String] = ["Index", "Middle", "Ring", "Little"]
	var ik_bone: int = -1
	var ik_chain: PackedInt32Array = PackedInt32Array()
	var ik_chain_r: PackedInt32Array = PackedInt32Array()
	var ik_offset: Vector3 = Vector3.ZERO
	var ik_palm: Vector3 = Vector3.ZERO
	var ik_weight: float = 1.0
	var guard_weight: float = 0.0
	var guard_reach: float = 0.0
	## 1 = shield carried low in front of the belly (ready), sword arm left free.
	var guard_low: float = 0.0
	var spine: int = -1
	var ik_palm_r: Vector3 = Vector3.ZERO
	## Authored arms (&"spear": two-handed spear). Inputs from CharacterVisual.
	var arm_mode: StringName = &""
	var arm_weight: float = 0.0
	var arm_draw: float = 0.0
	var arm_strike: float = 0.0
	var arm_block: float = 0.0
	var arm_target: int = 0
	var tuck_weight: float = 0.0
	## Output: shaft direction (skeleton space, butt -> tip) the prop follows.
	var spear_dir: Vector3 = Vector3.ZERO
	## Debug: palms after the arm pass (skeleton space).
	var dbg_rear: Vector3 = Vector3.ZERO
	var dbg_lead: Vector3 = Vector3.ZERO
	var stance_weight: float = 0.0
	var plant_weight: float = 1.0
	var _hips: int = -1
	var _legs: Array[PackedInt32Array] = []
	var _ankle_y: Array[float] = []
	var _hip_h: float = 1.0
	var _hips_rest_y: float = 1.0
	var _foot_rest: Array[Basis] = []
	const MIN_KNEE: float = 0.245
	## Skeleton units per metre (the model is scaled down to human size).
	var metre: float = 1.0
	var stance_kind: StringName = &"guard"
	var action: float = 0.0
	## Authored stances in metres / degrees, character frame (+Z fwd, +X left =
	## lead side). Feet are ankle positions relative to the stance centre.
	const STANCES: Dictionary = {
		&"guard": {"lead": Vector3(0.1, 0, 0.36), "rear": Vector3(-0.2, 0, -0.3),
			"lead_yaw": 10.0, "rear_yaw": -38.0, "drop": 0.075, "pelvis": Vector3(0, 0, 0.0),
			"hip_yaw": -22.0, "lean": 4.0, "counter": 0.6},
		&"lunge": {"lead": Vector3(0.12, 0, 0.48), "rear": Vector3(-0.2, 0, -0.41),
			"lead_yaw": 5.0, "rear_yaw": -40.0, "drop": 0.16, "pelvis": Vector3(0, 0, 0.17),
			"hip_yaw": -12.0, "lean": 20.0, "counter": 0.3, "heel_lift": 0.04, "heel_deg": 14.0},
		&"swing": {"lead": Vector3(0.12, 0, 0.5), "rear": Vector3(-0.2, 0, -0.26),
			"lead_yaw": 8.0, "rear_yaw": -35.0, "drop": 0.12, "pelvis": Vector3(0, 0, 0.04),
			"hip_yaw": 14.0, "lean": 12.0, "counter": 0.25, "heel_lift": 0.02, "heel_deg": 8.0},
		&"bash": {"lead": Vector3(0.12, 0, 0.44), "rear": Vector3(-0.2, 0, -0.4),
			"lead_yaw": 5.0, "rear_yaw": -40.0, "drop": 0.13, "pelvis": Vector3(0, 0, 0.14),
			"hip_yaw": -30.0, "lean": 12.0, "counter": 0.2, "heel_lift": 0.04, "heel_deg": 14.0},
	}
	var _bones: PackedInt32Array = PackedInt32Array()
	var _rots: Array[Quaternion] = []

	func setup(sk: Skeleton3D, fist_r: bool, fist_l: bool) -> void:
		for side: String in ["Right", "Left"]:
			var hand: int = sk.find_bone(side + "Hand")
			if hand < 0:
				continue
			var fist: bool = fist_r if side == "Right" else fist_l
			var axis_g: Vector3 = sk.get_bone_global_rest(hand).basis.orthonormalized() * Vector3.RIGHT
			var angles: Array[float] = [0.2, 0.3, 0.18]
			if fist:
				angles = [1.25, 1.45, 1.0]
			for f: String in FINGERS:
				var segs: Array[String] = ["Proximal", "Intermediate", "Distal"]
				for s: int in segs.size():
					_add(sk, sk.find_bone(side + f + segs[s]), axis_g, angles[s])
			for s: String in ["Metacarpal", "Proximal", "Distal"]:
				_add(sk, sk.find_bone(side + "Thumb" + s), axis_g, 0.45 if fist else 0.1)

	func _add(sk: Skeleton3D, b: int, axis_g: Vector3, angle: float) -> void:
		if b < 0:
			return
		var axis: Vector3 = (sk.get_bone_global_rest(b).basis.orthonormalized().inverse() * axis_g).normalized()
		_bones.append(b)
		_rots.append(sk.get_bone_rest(b).basis.get_rotation_quaternion() * Quaternion(axis, angle))

	## Legs: UpperLeg, LowerLeg, Foot, Toes per side (left first).
	func setup_legs(sk: Skeleton3D) -> void:
		_hips = sk.find_bone("Hips")
		for side: String in ["Left", "Right"]:
			var c := PackedInt32Array([sk.find_bone(side + "UpperLeg"), sk.find_bone(side + "LowerLeg"),
				sk.find_bone(side + "Foot"), sk.find_bone(side + "Toes")])
			if c.has(-1) or _hips < 0:
				_legs.clear()
				return
			_legs.append(c)
			_ankle_y.append(sk.get_bone_global_rest(c[2]).origin.y)
			_foot_rest.append(sk.get_bone_global_rest(c[2]).basis.orthonormalized())
		_hip_h = maxf(sk.get_bone_global_rest(_hips).origin.y, 0.01)
		_hips_rest_y = _hip_h

	func _process_modification_with_delta(_delta: float) -> void:
		var sk: Skeleton3D = get_skeleton()
		if sk == null:
			return
		if _legs.size() == 2 and (stance_weight > 0.001 or plant_weight > 0.001):
			_plant_legs(sk)
		for i: int in _bones.size():
			sk.set_bone_pose_rotation(_bones[i], _rots[i])
		if tuck_weight > 0.001 and ik_chain.size() == 3 and ik_chain_r.size() == 3 and spine >= 0:
			_tuck(sk, ik_chain, 1.0, tuck_weight)
			_tuck(sk, ik_chain_r, -1.0, tuck_weight)
		spear_dir = Vector3.ZERO
		if arm_mode == &"spear" and arm_weight > 0.001 and ik_chain.size() == 3 and ik_chain_r.size() == 3 and spine >= 0:
			_spear(sk)
		if ik_bone >= 0 and ik_chain.size() == 3 and ik_weight > 0.001:
			var hand: Transform3D = sk.get_bone_global_pose(ik_bone)
			hand.basis = hand.basis.orthonormalized()
			# Left fist stacked under the right one on the same handle: same
			# knuckle direction, palm and index side mirrored.
			var lh := Basis(-hand.basis.x, hand.basis.y, -hand.basis.z)
			var wrist: Vector3 = hand.origin + hand.basis * ik_offset - lh * ik_palm
			# KayKit's 2H clips carry the hilt far out to the right for its
			# chibi bodies; if the left arm cannot reach, bring both fists in.
			var sh: Vector3 = sk.get_bone_global_pose(ik_chain[0]).origin
			var reach: float = (sh.distance_to(sk.get_bone_global_pose(ik_chain[1]).origin)
				+ sk.get_bone_global_pose(ik_chain[1]).origin.distance_to(sk.get_bone_global_pose(ik_chain[2]).origin)) * 0.96
			var over: float = sh.distance_to(wrist) - reach
			if over > 0.0 and ik_chain_r.size() == 3:
				var shift: Vector3 = (wrist - sh).normalized() * over
				_solve(sk, ik_chain_r, hand.origin - shift, hand.basis, ik_weight)
				wrist -= shift
			_solve(sk, ik_chain, wrist, lh, ik_weight)
		if guard_weight > 0.001 and ik_chain.size() == 3 and ik_chain_r.size() == 3 and spine >= 0:
			_guard(sk)

	## Fighting stance and foot planting.
	##
	## The KayKit source clips keep the feet side by side and tip the whole body
	## forward from the ankles. In combat the leg pass replaces that with an
	## authored stance in the character's own frame (skeleton space: +Z forward,
	## +X the character's left, which leads for these right-handed fighters):
	##   guard  - staggered feet, both knees bent, pelvis centred, torso upright;
	##   lunge  - (thrust) lead foot steps far forward, deep front knee, long
	##            rear leg, pelvis drops and travels, lean only from the hip;
	##   swing  - step in with the lead foot, hips rotate into the blow;
	##   bash   - short driving step, shoulder behind the shield.
	## `action` (0..1) is the clip's wind-up -> impact -> recover envelope.
	## The source tilt of hips and spine is removed so lean comes from the hip.
	## Out of combat (stance_weight 0) feet are only planted flat near the floor.
	func _plant_legs(sk: Skeleton3D) -> void:
		var ankles: Array[Vector3] = []
		var feet: Array[Basis] = []
		var toes: Array[Vector3] = []
		for c: PackedInt32Array in _legs:
			var f: Transform3D = sk.get_bone_global_pose(c[2])
			ankles.append(f.origin)
			feet.append(f.basis.orthonormalized())
			toes.append(sk.get_bone_global_pose(c[3]).origin)
		var sw: float = stance_weight
		var act: float = action * sw
		var u: float = metre
		var pose: Dictionary = STANCES.get(stance_kind, STANCES[&"guard"]) as Dictionary
		var guard: Dictionary = STANCES[&"guard"] as Dictionary
		# Anchor: midpoint of the animated feet on the floor.
		var centre: Vector3 = (ankles[0] + ankles[1]) * 0.5
		centre.y = 0.0
		var targets: Array[Vector3] = []
		var yaws: Array[float] = []
		for i: int in 2:
			var key: String = "lead" if i == 0 else "rear"
			var g: Vector3 = guard[key] as Vector3
			var a: Vector3 = pose[key] as Vector3
			var local: Vector3 = g.lerp(a, action) * u
			var t: Vector3 = centre + local
			t.y = _ankle_y[i] + (float(pose.get("heel_lift", 0.0)) * u * action if i == 1 else 0.0)
			targets.append(t)
			yaws.append(deg_to_rad(lerpf(float(guard[key + "_yaw"]), float(pose[key + "_yaw"]), action)))
		# Pelvis: level it (drop the source's forward tilt), centre it over the
		# stance, lower it, and turn it (lead hip forward in guard, into the blow
		# on a swing).
		var hp: Transform3D = sk.get_bone_global_pose(_hips)
		var hb: Basis = hp.basis.orthonormalized()
		var level_h := Basis(Quaternion(hb.y, Vector3.UP))
		var drop: float = lerpf(float(guard["drop"]), float(pose["drop"]), action) * u
		var shift: Vector3 = (guard["pelvis"] as Vector3).lerp(pose["pelvis"] as Vector3, action) * u
		var hip_yaw: float = deg_to_rad(lerpf(float(guard["hip_yaw"]), float(pose["hip_yaw"]), action))
		var mid_feet: Vector3 = (targets[0] + targets[1]) * 0.5
		var want_origin := Vector3(mid_feet.x + shift.x, _hips_rest_y - drop, mid_feet.z + shift.z)
		var want_basis: Basis = Basis(Vector3.UP, hip_yaw) * level_h * hb
		hp = Transform3D(hb.slerp(want_basis.orthonormalized(), sw), hp.origin.lerp(want_origin, sw))
		sk.set_bone_global_pose(_hips, hp)
		# Torso: upright plus an authored hip-hinge lean, and a counter-turn so
		# the chest stays more square to the enemy than the hips.
		if spine >= 0:
			var sp: Transform3D = sk.get_bone_global_pose(spine)
			var sb: Basis = sp.basis.orthonormalized()
			var lean: float = deg_to_rad(lerpf(float(guard["lean"]), float(pose["lean"]), action))
			var fwd_h := Vector3(sb.z.x, 0.0, sb.z.z)
			fwd_h = fwd_h.normalized() if fwd_h.length() > 0.001 else Vector3.BACK
			var side: Vector3 = Vector3.UP.cross(fwd_h).normalized()
			var want_up: Vector3 = Vector3.UP.rotated(side, lean)
			var counter: float = -hip_yaw * float(pose.get("counter", 0.6))
			var want_s: Basis = Basis(Vector3.UP, counter) * Basis(Quaternion(sb.y, want_up)) * sb
			sk.set_bone_global_pose(spine, Transform3D(sb.slerp(want_s.orthonormalized(), sw), sp.origin))
		for i: int in 2:
			var c: PackedInt32Array = _legs[i]
			var anim_t: Vector3 = ankles[i]
			var lift: float = anim_t.y - _ankle_y[i]
			# Out of combat: full plant within 6% of hip height of the floor.
			var plant: float = plant_weight * clampf(1.0 - (lift - 0.06 * _hip_h) / (0.08 * _hip_h), 0.0, 1.0)
			anim_t.y = lerpf(anim_t.y, _ankle_y[i], plant)
			var target: Vector3 = anim_t.lerp(targets[i], sw)
			# Never lock the knee: keep >= MIN_KNEE by sliding the foot toward the hip.
			var hip: Vector3 = sk.get_bone_global_pose(c[0]).origin
			var la: float = hip.distance_to(sk.get_bone_global_pose(c[1]).origin)
			var lb: float = sk.get_bone_global_pose(c[1]).origin.distance_to(sk.get_bone_global_pose(c[2]).origin)
			var max_d: float = sqrt(la * la + lb * lb + 2.0 * la * lb * cos(MIN_KNEE))
			var to_t: Vector3 = target - hip
			if to_t.length() > max_d:
				var dy: float = clampf(to_t.y, -max_d, max_d)
				var h := Vector3(to_t.x, 0.0, to_t.z)
				var hl: float = sqrt(maxf(max_d * max_d - dy * dy, 0.0))
				if h.length() > 0.0001:
					target = hip + h.normalized() * hl + Vector3(0, dy, 0)
			# Sole: the animated foot levelled, or the authored foot (rest
			# orientation turned by its stance yaw, rear heel lifted in a lunge).
			var d: Vector3 = (toes[i] - ankles[i]).normalized()
			var flat := Vector3(d.x, 0.0, d.z)
			var basis: Basis = feet[i]
			if flat.length() > 0.001:
				basis = Basis(Quaternion.IDENTITY.slerp(Quaternion(d, flat.normalized()), plant)) * feet[i]
			var authored: Basis = Basis(Vector3.UP, yaws[i]) * _foot_rest[i]
			if i == 1 and act > 0.0:
				var lat_axis: Vector3 = (Basis(Vector3.UP, yaws[i]) * Vector3.RIGHT)
				authored = Basis(lat_axis, deg_to_rad(float(pose.get("heel_deg", 0.0))) * action) * authored
			basis = basis.slerp(authored, sw)
			var toe_dir: Vector3 = basis * (_foot_rest[i].inverse() * Vector3.BACK)
			var pole := Vector3(toe_dir.x, 0.0, toe_dir.z)
			pole = pole.normalized() if pole.length() > 0.001 else Vector3.BACK
			_solve(sk, PackedInt32Array([c[0], c[1], c[2]]), target, basis, 1.0, pole)

	## Shield guard: left forearm brought across the front of the chest (the
	## strapped shield squares up to the enemy), sword hand drawn back and up
	## ready to strike over the rim. Torso frame from the Spine bone:
	## +X = character's left, +Y = up, +Z = forward.
	func _guard(sk: Skeleton3D) -> void:
		var t: Basis = sk.get_bone_global_pose(spine).basis.orthonormalized()
		var left: Vector3 = t.x
		var up_v: Vector3 = t.y
		var fwd: Vector3 = t.z
		var sh_l: Vector3 = sk.get_bone_global_pose(ik_chain[0]).origin
		var sh_r: Vector3 = sk.get_bone_global_pose(ik_chain_r[0]).origin
		var width: float = sh_l.distance_to(sh_r)
		var chest: Vector3 = (sh_l + sh_r) * 0.5 - up_v * width * 0.35
		# Left: fist in front of the sternum, knuckles toward the right side,
		# thumb up, palm to the chest, so the back of the forearm faces out.
		var lb := Basis(-up_v, -left, -fwd)
		var lw: Vector3 = chest + fwd * width * (0.9 + guard_reach - 0.3 * guard_low) - left * width * 0.05 \
			- up_v * width * 0.75 * guard_low
		_solve(sk, ik_chain, lw - lb * ik_palm, lb, guard_weight, left * 0.6 - up_v)
		if guard_low >= 0.999:
			return
		# Right: fist high over the sword shoulder, blade raked back at ~45
		# degrees and angled slightly outward so it clears the helmet.
		# Uses world up and the level facing so a forward lean in the block
		# animation doesn't tip the blade over the head.
		var fwd_h: Vector3 = Vector3(fwd.x, 0.0, fwd.z).normalized()
		var left_h: Vector3 = Vector3.UP.cross(fwd_h)
		var blade: Vector3 = (Vector3.UP * 0.7 - fwd_h * 0.7 - left_h * 0.22).normalized()
		var kn: Vector3 = (fwd_h - blade * fwd_h.dot(blade)).normalized()
		var rb := Basis(blade, kn, blade.cross(kn))
		var rw: Vector3 = sh_r - left_h * width * 0.3 + Vector3.UP * width * 0.3 - fwd_h * width * 0.15
		_solve(sk, ik_chain_r, rw, rb, guard_weight * (1.0 - guard_low), -left - up_v * 0.5 - fwd * 0.5)

	## Pulls a splayed arm in toward the body: the upper arm to at most ~9
	## degrees out from the torso's vertical and the hand to hang under the
	## elbow, without touching its swing forward and back. side: +1 left arm.
	func _tuck(sk: Skeleton3D, chain: PackedInt32Array, side: float, w: float) -> void:
		var out: Vector3 = sk.get_bone_global_pose(spine).basis.orthonormalized().x * side
		for j: int in 2:
			var p: Transform3D = sk.get_bone_global_pose(chain[j])
			var v: Vector3 = sk.get_bone_global_pose(chain[j + 1]).origin - p.origin
			var l: float = v.length()
			if l < 0.0001:
				continue
			var lat: float = v.dot(out)
			var lim: float = sin(deg_to_rad(9.0 if j == 0 else 3.0)) * l
			if lat <= lim:
				continue
			var v2: Vector3 = (v - out * (lat - lim) * w).normalized()
			var q := Quaternion(v / l, v2)
			sk.set_bone_global_pose(chain[j], Transform3D(Basis(q) * p.basis, p.origin))

	## Two-handed spear, authored in metres in the character frame relative to
	## the shoulder midpoint (+Z forward, +X the character's left, +Y up).
	## "rear" is the right palm on the butt third of the shaft; the left palm
	## closes SPEAR_GAP further up the shaft. "dir" is the shaft, butt -> tip.
	##   guard  - rear fist at the right hip, tip forward ~20 degrees up;
	##   draw   - wind-up: rear fist drawn back to the ribs, tip level at the
	##            enemy's chest, elbows tucked;
	##   strike - both hands driven forward along the shaft, lead arm long, the
	##            tip at chest / face / belly height (attack / alt / alt2);
	##   block  - shaft held across the body in both fists.
	const SPEAR_GAP: float = 0.44
	const SPEAR_KEYS: Dictionary = {
		&"guard": {"rear": Vector3(-0.17, -0.42, -0.14), "dir": Vector3(0.3, 0.36, 1.0), "twist": 0.0},
		&"draw": {"rear": Vector3(-0.17, -0.34, -0.26), "dir": Vector3(0.25, 0.08, 1.0), "twist": -10.0},
		&"strike0": {"rear": Vector3(-0.17, -0.36, 0.02), "dir": Vector3(0.28, 0.16, 1.0), "twist": 10.0},
		&"strike1": {"rear": Vector3(-0.17, -0.38, 0.0), "dir": Vector3(0.28, 0.3, 1.0), "twist": 10.0},
		&"strike2": {"rear": Vector3(-0.17, -0.28, 0.02), "dir": Vector3(0.28, -0.05, 1.0), "twist": 8.0},
		&"block": {"rear": Vector3(-0.26, -0.36, 0.2), "dir": Vector3(1.0, 0.75, 0.12), "twist": 0.0},
	}

	func _spear(sk: Skeleton3D) -> void:
		var g: Dictionary = SPEAR_KEYS[&"guard"]
		var dr: Dictionary = SPEAR_KEYS[&"draw"]
		var st: Dictionary = SPEAR_KEYS[StringName("strike%d" % clampi(arm_target, 0, 2))]
		var bl: Dictionary = SPEAR_KEYS[&"block"]
		var e_w: float = arm_strike * (1.0 - arm_block)
		var d_w: float = arm_draw * (1.0 - arm_block)
		var rear: Vector3 = g["rear"] as Vector3
		var dir: Vector3 = (g["dir"] as Vector3).normalized()
		var twist: float = 0.0
		rear += ((dr["rear"] as Vector3) - (g["rear"] as Vector3)) * d_w + ((st["rear"] as Vector3) - (g["rear"] as Vector3)) * e_w
		dir += ((dr["dir"] as Vector3).normalized() - (g["dir"] as Vector3).normalized()) * d_w \
			+ ((st["dir"] as Vector3).normalized() - (g["dir"] as Vector3).normalized()) * e_w
		twist += float(dr["twist"]) * d_w + float(st["twist"]) * e_w
		rear = rear.lerp(bl["rear"] as Vector3, arm_block) + Vector3(0.04, 0.03, 0.2) * arm_strike * arm_block
		dir = dir.normalized().lerp((bl["dir"] as Vector3).normalized(), arm_block).normalized()
		# Chest turns into the thrust (rear shoulder drives forward), coils on
		# the draw.
		var sp: Transform3D = sk.get_bone_global_pose(spine)
		if absf(twist) > 0.01:
			var tq := Basis(Vector3.UP, deg_to_rad(twist) * arm_weight)
			sk.set_bone_global_pose(spine, Transform3D(tq * sp.basis, sp.origin))
		var sh_l: Vector3 = sk.get_bone_global_pose(ik_chain[0]).origin
		var sh_r: Vector3 = sk.get_bone_global_pose(ik_chain_r[0]).origin
		var mid: Vector3 = (sh_l + sh_r) * 0.5
		var u: float = metre
		var fwd := Vector3.BACK
		var left := Vector3.RIGHT
		var down := Vector3.DOWN
		# Fists: thumbs toward the tip, knuckles down (forward in the block),
		# palms facing each other across the shaft.
		var kr: Vector3 = (down - left * 0.35).lerp(fwd, arm_block)
		kr = (kr - dir * kr.dot(dir)).normalized()
		var kl: Vector3 = down.lerp(fwd, arm_block)
		kl = (kl - dir * kl.dot(dir)).normalized()
		var rb := Basis(dir, kr, dir.cross(kr))
		var lb := Basis(-dir, kl, -dir.cross(kl))
		var p_r: Vector3 = mid + rear * u
		var p_l: Vector3 = p_r + dir * SPEAR_GAP * u
		# Short arms: if a wrist can't be reached, slide the whole grip toward
		# that shoulder (the shaft keeps its angle).
		var reach_l: float = _arm_len(sk, ik_chain) * 0.97
		var reach_r: float = _arm_len(sk, ik_chain_r) * 0.97
		for _it: int in 3:
			var wl: Vector3 = p_l - lb * ik_palm
			var over_l: float = sh_l.distance_to(wl) - reach_l
			if over_l > 0.0:
				var s: Vector3 = (sh_l - wl).normalized() * over_l
				p_l += s
				p_r += s
			var wr: Vector3 = p_r - rb * ik_palm_r
			var over_r: float = sh_r.distance_to(wr) - reach_r
			if over_r > 0.0:
				var s2: Vector3 = (sh_r - wr).normalized() * over_r
				p_l += s2
				p_r += s2
		var w: float = arm_weight
		_solve(sk, ik_chain_r, p_r - rb * ik_palm_r, rb, w, -fwd * 0.9 + down * 0.8 + left * 0.1)
		_solve(sk, ik_chain, p_l - lb * ik_palm, lb, w, down + left * 0.35 - fwd * 0.15)
		spear_dir = dir
		var hr: Transform3D = sk.get_bone_global_pose(ik_chain_r[2])
		var hl: Transform3D = sk.get_bone_global_pose(ik_chain[2])
		dbg_rear = (hr.origin + hr.basis.orthonormalized() * ik_palm_r - mid) / u
		dbg_lead = (hl.origin + hl.basis.orthonormalized() * ik_palm - mid) / u

	func _arm_len(sk: Skeleton3D, chain: PackedInt32Array) -> float:
		var a: Vector3 = sk.get_bone_global_pose(chain[0]).origin
		var b: Vector3 = sk.get_bone_global_pose(chain[1]).origin
		var c: Vector3 = sk.get_bone_global_pose(chain[2]).origin
		return a.distance_to(b) + b.distance_to(c)

	func _solve(sk: Skeleton3D, chain: PackedInt32Array, target: Vector3, hand_basis: Basis,
			w: float, pole: Vector3 = Vector3.ZERO) -> void:
		var up: Transform3D = sk.get_bone_global_pose(chain[0])
		var lo: Transform3D = sk.get_bone_global_pose(chain[1])
		var en: Transform3D = sk.get_bone_global_pose(chain[2])
		var a_pos: Vector3 = up.origin
		var la: float = a_pos.distance_to(lo.origin)
		var lb: float = lo.origin.distance_to(en.origin)
		var to_t: Vector3 = target - a_pos
		var d: float = clampf(to_t.length(), absf(la - lb) + 0.001, la + lb - 0.001)
		var u: Vector3 = to_t.normalized()
		# Elbow stays on the side it was animated on (or toward `pole`).
		var bend_ref: Vector3 = pole if pole != Vector3.ZERO else lo.origin - a_pos
		var bend: Vector3 = bend_ref - u * bend_ref.dot(u)
		if bend.length() < 0.0001:
			bend = Vector3.DOWN - u * Vector3.DOWN.dot(u)
		var v: Vector3 = bend.normalized()
		var cos_a: float = clampf((la * la + d * d - lb * lb) / (2.0 * la * d), -1.0, 1.0)
		var elbow: Vector3 = a_pos + u * (la * cos_a) + v * (la * sqrt(1.0 - cos_a * cos_a))
		var goal: Vector3 = a_pos + u * d
		var q1: Quaternion = Quaternion((lo.origin - a_pos).normalized(), (elbow - a_pos).normalized())
		q1 = Quaternion.IDENTITY.slerp(q1, w)
		var up_new := Transform3D(Basis(q1) * up.basis, a_pos)
		var lo_new_origin: Vector3 = a_pos + q1 * (lo.origin - a_pos)
		var en_after: Vector3 = lo_new_origin + q1 * (en.origin - lo.origin)
		var goal_w: Vector3 = en_after.lerp(goal, w)
		var q2: Quaternion = Quaternion((en_after - lo_new_origin).normalized(), (goal_w - lo_new_origin).normalized())
		var hand_now: Quaternion = (Basis(q2 * q1) * en.basis).orthonormalized().get_rotation_quaternion()
		var hand_q: Quaternion = hand_now.slerp(hand_basis.get_rotation_quaternion(), w)
		sk.set_bone_global_pose(chain[0], up_new)
		sk.set_bone_global_pose(chain[1], Transform3D(Basis(q2 * q1) * lo.basis, lo_new_origin))
		sk.set_bone_global_pose(chain[2], Transform3D(Basis(hand_q), goal_w))

## Faction tint: multiplies cloth/leather by `tint`, metal by `metal_tint`,
## faces (materials named *head*) by `skin` only.
## Materials are duplicated once per model id and shared by every instance.
func _apply_tint(tint: Color, metal_tint: Color, skin: Color, key: String) -> void:
	for n: Node in _model.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null:
			continue
		for i: int in mi.mesh.get_surface_count():
			var src: StandardMaterial3D = mi.mesh.surface_get_material(i) as StandardMaterial3D
			if src == null:
				continue
			var ck: String = "%s|%d" % [key, src.get_instance_id()]
			var m: StandardMaterial3D = _material_cache.get(ck) as StandardMaterial3D
			if m == null:
				m = src.duplicate() as StandardMaterial3D
				var mul: Color = metal_tint if src.metallic > 0.3 else tint
				if String(src.resource_name).contains("_head"):
					mul = skin
				m.albedo_color = src.albedo_color * mul
				_material_cache[ck] = m
			mi.set_surface_override_material(i, m)

## Shared AnimationLibrary (a saved .res, or the library of a retargeted scene).
static func _library(path: String) -> AnimationLibrary:
	var key: String = "lib:" + path
	if _scene_cache.has(key):
		return _scene_cache[key] as AnimationLibrary
	var lib: AnimationLibrary = null
	var res: Resource = load(path) if ResourceLoader.exists(path) else null
	var ps: PackedScene = res as PackedScene
	if res is AnimationLibrary:
		lib = res as AnimationLibrary
	elif ps != null:
		var inst: Node = ps.instantiate()
		var ap: AnimationPlayer = inst.find_child("AnimationPlayer", true, false) as AnimationPlayer
		if ap != null and ap.has_animation_library(""):
			lib = ap.get_animation_library("")
		inst.free()
	_scene_cache[key] = lib
	return lib

func _real(logical: StringName) -> String:
	var real: String = String(_anims.get(logical, ""))
	if real == "" or _player == null or not _player.has_animation(real):
		return ""
	return real

## Loop a logical animation (no restart if already playing). One-shots return
## to the last looped animation (idle, walk, block, ready_idle...).
func play(logical: StringName, blend: float = 0.2) -> void:
	if _dead or _player == null or _current == logical:
		return
	var real: String = _real(logical)
	if real == "":
		return
	var phase: float = _player.current_animation_position if _player.current_animation != "" else 0.0
	_current = logical
	_loop_anim = logical
	_player.play(real, blend)
	# Keep stride phase when switching between gaits so feet don't pop.
	if logical in [&"walk", &"run", &"rout"] and phase > 0.0:
		_player.seek(fmod(phase, maxf(_player.current_animation_length, 0.01)), false)

## One-shot (attack, hit, death, shoot, cheer...). Group names (&"attack",
## &"death") pick a random variant. Returns the logical animation actually
## played (use it with get_attack_impact_time), or &"" if none.
func play_once(logical: StringName, blend: float = 0.1) -> StringName:
	if _dead or _player == null:
		return &""
	var chosen: StringName = _pick_variant(logical)
	var real: String = _real(chosen)
	if real == "":
		return &""
	_current = chosen
	if _player.current_animation == real:
		_player.stop()
		_player.play(real)
	else:
		_player.play(real, blend)
	if DEATHS.has(chosen):
		_dead = true
	return chosen

func _pick_variant(logical: StringName) -> StringName:
	var group: Array = VARIANTS.get(logical, [])
	if group.is_empty():
		return logical
	var options: Array[StringName] = []
	var seen: Dictionary = {}
	for v: StringName in group:
		var r: String = _real(v)
		if r != "" and not seen.has(r):
			seen[r] = true
			options.append(v)
	if options.is_empty():
		return logical
	return options[randi() % options.size()]

## Seconds from play_once(logical) to the moment the blow/arrow lands, at the
## current speed. Battle code uses it to sync damage, sparks and clash sounds.
func get_attack_impact_time(logical: StringName) -> float:
	var real: String = _real(logical)
	if real == "":
		return 0.4
	var t: float = float(IMPACT.get(real, _player.get_animation(real).length * 0.45))
	return t / maxf(_player.speed_scale, 0.01)

## Length in seconds of a logical clip at the current speed (0 if missing).
func get_anim_length(logical: StringName) -> float:
	var real: String = _real(logical)
	if real == "":
		return 0.0
	return _player.get_animation(real).length / maxf(_player.speed_scale, 0.01)

func has_anim(logical: StringName) -> bool:
	return _real(logical) != ""

func set_speed_scale(s: float) -> void:
	_speed = s
	if _player != null:
		_player.speed_scale = s * _jitter

## Tools/tests only: hold a logical clip at time `t` seconds (t < 0: at its
## impact time) with props and stances snapped, for screenshots.
func freeze_pose(logical: StringName, t: float) -> void:
	var real: String = _real(logical)
	if real == "":
		return
	_current = logical
	_dead = DEATHS.has(logical)
	_w_level = 1.0 if LEVELLED.has(logical) else 0.0
	_w_aim = 1.0 if BOW_AIMING.has(logical) else 0.0
	_w_dead = 1.0 if _dead else 0.0
	_w_guard = 1.0 if GUARDING.has(logical) else 0.0
	_w_stance = 1.0 if STANCE.has(logical) else 0.0
	_w_plant = 0.0 if UNPLANTED.has(logical) else 1.0
	_w_arms = 1.0 if (_spear and STANCE.has(logical) and not _dead) else 0.0
	_w_block = 1.0 if logical in [&"block", &"block_hit", &"bash"] else 0.0
	_w_tuck = 1.0 if TUCKED.has(logical) else 0.0
	if _rig != null:
		_rig.stance_weight = _w_stance
		_rig.plant_weight = _w_plant
		_rig.ik_weight = 0.0 if (_dead or logical in [&"cheer", &"hit", &"hit_heavy", &"work"]) else 1.0
		if _has_shield:
			_rig.guard_weight = 0.9 if logical == &"ready_idle" else _w_guard
			_rig.guard_low = 1.0 if logical == &"ready_idle" else 0.0
	_player.speed_scale = 1.0
	_player.play(real, 0.0)
	var len: float = _player.get_animation(real).length
	_player.seek(clampf(get_attack_impact_time(logical) if t < 0.0 else t, 0.0, len), true)
	_player.speed_scale = 0.0
	if _rig != null:
		_update_action(1.0)
		_push_arms()

## Stance kind for the current clip and its wind-up -> impact -> recover
## envelope (0 at guard, 1 fully committed), from the clip's normalised time.
func _update_action(k: float) -> void:
	var real: String = _real(_current)
	var kind: StringName = &"guard"
	if _current in [&"thrust", &"attack", &"attack_alt", &"attack_alt2", &"bash"]:
		if real.contains("Stab") or (_spear and _current != &"bash"):
			kind = &"lunge"
		elif _current == &"bash" or real.contains("Block_Attack"):
			kind = &"bash"
		else:
			kind = &"swing"
	var want: float = 0.0
	_draw = 0.0
	_strike = 0.0
	if kind != &"guard" and _player != null and _player.current_animation != "":
		var length: float = maxf(_player.current_animation_length, 0.01)
		var t: float = clampf(_player.current_animation_position / length, 0.0, 1.0)
		# Clip-time impact (not divided by speed_scale, which is 0 when frozen).
		var imp_s: float = float(IMPACT.get(real, length * 0.45))
		var imp: float = clampf(imp_s / length, 0.15, 0.85)
		var rec: float = imp + (1.0 - imp) * 0.35
		want = smoothstep(0.0, imp, t) * (1.0 - smoothstep(rec, 1.0, t))
		# Arms: draw back over the first half of the wind-up, drive through
		# the impact, hold briefly, then settle back to guard.
		_draw = smoothstep(0.0, imp * 0.5, t) * (1.0 - smoothstep(imp * 0.55, imp * 0.95, t))
		_strike = smoothstep(imp * 0.55, imp, t) * (1.0 - smoothstep(rec, 1.0, t))
	if kind != _rig.stance_kind:
		if _rig.action < 0.05 or k >= 1.0:
			_rig.stance_kind = kind
		else:
			want = 0.0   # ease out of the old action before switching kind
	_rig.action = want if k >= 1.0 else move_toward(_rig.action, want, maxf(k * 1.5, 0.0))

## Hands the authored-arm inputs to the rig (spear fighters).
func _push_arms() -> void:
	if _rig == null:
		return
	_rig.arm_weight = _w_arms
	_rig.arm_draw = _draw
	_rig.arm_strike = _strike
	_rig.arm_block = _w_block
	_rig.tuck_weight = _w_tuck * (1.0 - _w_arms)
	var target: int = 0
	if _current == &"attack_alt":
		target = 1
	elif _current == &"attack_alt2":
		target = 2
	_rig.arm_target = target

func is_dead() -> bool:
	return _dead

func current() -> StringName:
	return _current

func _on_finished(_name: StringName) -> void:
	if _dead:
		return
	if not LOOPING.has(_current):
		_current = &""
		play(_loop_anim if _loop_anim != &"" else &"idle")
