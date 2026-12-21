class_name BattleSoldier
extends Node3D
## One man on the field. Lightweight: no physics body. The simulation moves
## `pos`/`yaw` at a fixed step; the node itself is interpolated every frame.
## Visual = CharacterVisual (logical animations only) driven in MANUAL
## animation mode so distant men can update at a reduced rate.

enum State { FORMED, FIGHTING, ROUTING, DEAD, FLED }

const VISUAL_SCALE: float = 1.38

var uid: int = 0
var side: int = 0
var regiment: BattleRegiment
var troop_id: String = ""
var role: String = "infantry"
var model_id: StringName = &"knight"
var is_general: bool = false

var max_hp: float = 100.0
var hp: float = 100.0
var attack: float = 10.0
var defense: float = 5.0
var walk_speed: float = 1.4
var run_speed: float = 3.6

var state: int = State.FORMED
var pos: Vector3 = Vector3.ZERO
var prev_pos: Vector3 = Vector3.ZERO
var yaw: float = 0.0
var prev_yaw: float = 0.0
var vel: Vector3 = Vector3.ZERO
var slot: int = 0
var target: BattleSoldier = null
var swing_cd: float = 0.0
var shoot_cd: float = 0.0
var lock: float = 0.0
var charge_t: float = 0.0
var death_t: float = 0.0
var flee_target: Vector3 = Vector3.ZERO
var killed_by_side: int = -1
var ground_n: Vector3 = Vector3.ZERO

var visual: CharacterVisual = null
var _ap: AnimationPlayer = null
var _anim_acc: float = 0.0
var anim_stride: int = 1
var _cur: StringName = &""

func init_from(troop: Dictionary, p_side: int, p_model: StringName) -> void:
	side = p_side
	troop_id = String(troop.get("id", ""))
	role = String(troop.get("role", "infantry"))
	model_id = p_model
	max_hp = float(troop.get("hp", 100.0))
	hp = max_hp
	attack = float(troop.get("attack", 10.0))
	defense = float(troop.get("defense", 5.0))
	walk_speed = walk_of(troop)
	run_speed = walk_speed * (2.9 if role == "shock" else 2.5)

func build_visual(primary: Color, secondary: Color) -> void:
	visual = CharacterVisual.new()
	visual.model_id = model_id
	visual.scale = Vector3.ONE * VISUAL_SCALE
	add_child(visual)
	BattleLook.dress(visual, model_id, "general" if is_general else role, side, primary, secondary)
	speed_jitter = 0.9 + float(absi(hash(uid * 31337)) % 1000) / 1000.0 * 0.22
	visual.set_speed_scale(speed_jitter)
	_ap = visual.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if _ap != null:
		_ap.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		# Desync identical men so a formation doesn't move like clockwork.
		_ap.advance(float(uid % 17) * 0.047)

func alive() -> bool:
	return state == State.FORMED or state == State.FIGHTING

func gone() -> bool:
	return state == State.DEAD or state == State.FLED

func forward() -> Vector3:
	return Vector3(-sin(yaw), 0.0, -cos(yaw))

## data/troops.json "speed" is a game-scale number (4 = men-at-arms,
## 8 = knights); convert to a walking pace in m/s. Small values are m/s already.
static func walk_of(troop: Dictionary) -> float:
	var sp: float = float(troop.get("speed", 1.4))
	return sp * 0.33 if sp > 3.0 else sp

static func yaw_of(dir: Vector3) -> float:
	return atan2(-dir.x, -dir.z)

## Looping logical anim (ignored while a one-shot is playing).
func anim(logical: StringName) -> void:
	if visual == null or lock > 0.0 or _cur == logical:
		return
	_cur = logical
	visual.play(logical, 0.25)

## Plays a one-shot logical anim (silently skipped if the model lacks it).
func one_shot(logical: StringName, dur: float) -> void:
	if visual == null or not has_anim(logical):
		return
	_cur = logical
	lock = dur
	visual.play_once(logical, 0.12)

# ---- animation variety (logical names only; missing ones fall back) ----

const ATTACKS: Array[StringName] = [&"attack", &"attack_alt", &"attack_thrust", &"attack_heavy", &"shield_bash"]
const HEAVY_ATTACKS: Array[StringName] = [&"attack_heavy", &"shield_bash"]
const HIT_LIGHT: Array[StringName] = [&"stagger", &"hit"]
const HIT_HEAVY: Array[StringName] = [&"stagger_heavy", &"stagger", &"hit"]
const BLOCK_HIT: Array[StringName] = [&"block_hit", &"block"]
const DEATHS: Array[StringName] = [&"death", &"death_alt", &"death_b", &"death_c", &"death_back", &"death_forward"]
const DRAW: Array[StringName] = [&"draw", &"aim"]
const RELEASE: Array[StringName] = [&"release", &"shoot"]
const ROUT_RUN: Array[StringName] = [&"rout_run", &"run"]

static var _avail_cache: Dictionary = {}

var speed_jitter: float = 1.0
var strike_target: BattleSoldier = null
var strike_t: float = -1.0
var strike_heavy: bool = false
var _pick_n: int = 0

func has_anim(logical: StringName) -> bool:
	if visual == null:
		return false
	if visual.has_method("has_logical"):
		return bool(visual.call("has_logical", logical))
	var def: Dictionary = CharacterVisual.MODELS.get(model_id, {}) as Dictionary
	return (def.get("anims", {}) as Dictionary).has(logical)

func _available(list: Array[StringName]) -> Array[StringName]:
	var key: String = "%s|%s" % [model_id, ",".join(PackedStringArray(list))]
	if _avail_cache.has(key):
		return _avail_cache[key] as Array[StringName]
	var out: Array[StringName] = []
	for l: StringName in list:
		if has_anim(l):
			out.append(l)
	if visual != null:
		_avail_cache[key] = out
	return out

## Random pick among the variants this model has (deterministic per man).
func pick_random(list: Array[StringName]) -> StringName:
	var av: Array[StringName] = _available(list)
	if av.is_empty():
		return list[0]
	_pick_n += 1
	var h: int = absi(hash(uid * 7919 + _pick_n * 104729))
	return av[h % av.size()]

## First variant in priority order that this model has.
func pick_first(list: Array[StringName]) -> StringName:
	var av: Array[StringName] = _available(list)
	return av[0] if not av.is_empty() else list[list.size() - 1]

func impact_time(logical: StringName) -> float:
	if visual != null and visual.has_method("get_attack_impact_time"):
		var t: float = float(visual.call("get_attack_impact_time", logical))
		if t > 0.0:
			return t / speed_jitter
	return 0.42 / speed_jitter

## Wind-up: start a swing at t; damage lands at the anim's impact moment.
func begin_attack(t: BattleSoldier) -> void:
	var l: StringName = pick_random(ATTACKS)
	strike_heavy = HEAVY_ATTACKS.has(l)
	strike_target = t
	strike_t = impact_time(l)
	one_shot(l, maxf(strike_t + 0.35, 0.85 / speed_jitter))

func react_block() -> void:
	one_shot(pick_first(BLOCK_HIT), 0.4)

func react_hit(heavy: bool) -> void:
	one_shot(pick_first(HIT_HEAVY if heavy else HIT_LIGHT), 0.55 if heavy else 0.4)

func die() -> void:
	state = State.DEAD
	target = null
	strike_target = null
	strike_t = -1.0
	vel = Vector3.ZERO
	if visual != null:
		var l: StringName = pick_random(DEATHS)
		lock = 999.0
		_cur = l
		visual.play_once(l, 0.1)

func tick_visual(delta: float, frame: int, alpha: float, anim_rate: float) -> void:
	if state == State.FLED:
		return
	position = prev_pos.lerp(pos, alpha)
	rotation.y = lerp_angle(prev_yaw, yaw, alpha)
	if _ap == null:
		return
	if state == State.DEAD and death_t > 2.5:
		return
	_anim_acc += delta * anim_rate
	if anim_stride <= 1 or (frame + uid) % anim_stride == 0:
		_ap.advance(_anim_acc)
		_anim_acc = 0.0
