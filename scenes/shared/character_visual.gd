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
## Logical animations: idle, walk, run, attack, attack_alt, block, hit,
## death, shoot, aim, cheer, work, sit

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
}

const LOOPING: Array[StringName] = [&"idle", &"walk", &"run", &"block", &"aim", &"sit", &"work"]

@export var model_id: StringName = &"knight"

var _model: Node3D
var _player: AnimationPlayer
var _anims: Dictionary = {}
var _current: StringName = &""
var _dead: bool = false

static var _scene_cache: Dictionary = {}

func _ready() -> void:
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
		for logical: StringName in LOOPING:
			var real: String = String(_anims.get(logical, ""))
			if real != "" and _player.has_animation(real):
				_player.get_animation(real).loop_mode = Animation.LOOP_LINEAR
		_player.animation_finished.connect(_on_finished)
	play(&"idle")

## Loop a logical animation (no restart if already playing).
func play(logical: StringName, blend: float = 0.2) -> void:
	if _dead or _player == null or _current == logical:
		return
	var real: String = String(_anims.get(logical, ""))
	if real == "" or not _player.has_animation(real):
		return
	_current = logical
	_player.play(real, blend)

## One-shot (attack, hit, death, shoot, cheer). Returns to idle unless death.
func play_once(logical: StringName, blend: float = 0.1) -> void:
	if _dead or _player == null:
		return
	var real: String = String(_anims.get(logical, ""))
	if real == "" or not _player.has_animation(real):
		return
	_current = logical
	_player.stop()
	_player.play(real, blend)
	if logical == &"death":
		_dead = true

func set_speed_scale(s: float) -> void:
	if _player != null:
		_player.speed_scale = s

func is_dead() -> bool:
	return _dead

func current() -> StringName:
	return _current

func _on_finished(_name: StringName) -> void:
	if _dead:
		return
	if not LOOPING.has(_current):
		_current = &""
		play(&"idle")
