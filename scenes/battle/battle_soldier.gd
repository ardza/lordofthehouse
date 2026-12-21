class_name BattleSoldier
extends Node3D
## One man on the field. Lightweight: no physics body. The simulation moves
## `pos`/`yaw` at a fixed step; the node itself is interpolated every frame.
## Visual = CharacterVisual (logical animations only) driven in MANUAL
## animation mode so distant men can update at a reduced rate.
##
## Timing that matters to the fight (when a blow lands, how long a man is
## busy) is read from CharacterVisual's static tables, so the headless
## simulation and the rendered one agree to the frame: damage lands on the
## impact frame of the clip that is actually playing.

enum State { FORMED, FIGHTING, ROUTING, DEAD, FLED }
enum Kit { SWORD_SHIELD, SPEAR, GREAT, BOW, OTHER }

## MRPG bodies are authored at real scale (~1.8 m); legacy chibi ids need a boost.
const VISUAL_SCALE: float = 1.0
const LEGACY_SCALE: float = 1.38

## Natural ground speed (m/s) of each locomotion clip at scale 1, measured
## from the planted foot. Walk/run playback is scaled to the man's real speed
## so feet stay planted (no skating).
const GAIT_SPEED: Dictionary = {
	"kk/Walking_A": 1.45, "kk/Walking_B": 1.3, "kk/Walking_C": 1.3,
	"kk/Running_A": 3.6, "kk/Running_B": 2.9,
	"q/Walk": 1.15, "q/Run": 3.0, "run": 3.2,
	"Walking_A": 1.45, "Walking_B": 1.3, "Walking_C": 1.3, "Running_A": 3.6, "Running_B": 2.9,
}
## Clip lengths (s) for one-shots, so headless runs know how long a man is busy.
const CLIP_LEN: Dictionary = {
	"kk/1H_Melee_Attack_Chop": 1.04, "kk/1H_Melee_Attack_Slice_Diagonal": 1.0,
	"kk/1H_Melee_Attack_Slice_Horizontal": 1.04, "kk/1H_Melee_Attack_Stab": 1.58,
	"kk/2H_Melee_Attack_Chop": 1.62, "kk/2H_Melee_Attack_Slice": 1.08, "kk/2H_Melee_Attack_Spin": 2.38,
	"kk/2H_Melee_Attack_Stab": 1.58, "kk/Block_Attack": 1.04, "kk/Block_Hit": 1.04,
	"kk/Hit_A": 0.67, "kk/Hit_B": 0.83, "q/HitRecieve": 0.54, "q/HitRecieve_2": 0.54,
	"kk/Death_A": 0.79, "kk/Death_B": 2.62, "death": 0.83, "q/Death": 1.2,
	"cast_two_handed_bow": 0.42, "cast_two_handed_bow_2": 0.42,
	"channel_two_handed_bow": 0.79, "channel_two_handed_bow_2": 0.79,
	"kk/Cheer": 1.67, "power_up": 0.42, "kk/Throw": 1.33,
}

var uid: int = 0
var side: int = 0
var regiment: BattleRegiment
var troop_id: String = ""
var role: String = "infantry"
var model_id: StringName = &"mrpg_man_at_arms"
var is_general: bool = false
var kit: int = Kit.SWORD_SHIELD
var has_shield: bool = false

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
## Small fixed offset from the formation slot (local x = right, z = back) and
## facing, so a line looks like men, not a grid.
var jit: Vector3 = Vector3.ZERO
var yaw_jit: float = 0.0
var target: BattleSoldier = null
var swing_cd: float = 0.0
var shoot_cd: float = 0.0
var lock: float = 0.0
var charge_t: float = 0.0
var death_t: float = 0.0
var death_len: float = 1.0
var flee_target: Vector3 = Vector3.ZERO
var flee_delay: float = 0.0
var killed_by_side: int = -1
var ground_n: Vector3 = Vector3.ZERO
var aim_at: Vector3 = Vector3.ZERO
var aim_t: float = 0.0
var cheer_cd: float = 0.0
var corpse_sink: float = -1.0

var visual: CharacterVisual = null
var _ap: AnimationPlayer = null
var _sk: Skeleton3D = null
var _anim_acc: float = 0.0
var anim_stride: int = 1
var _cur: StringName = &""
var _anims: Dictionary = {}
var _gait_scale: float = 1.0
var _corpse_done: bool = false

var speed_jitter: float = 1.0
var strike_target: BattleSoldier = null
var strike_t: float = -1.0
var strike_heavy: bool = false
var _pick_n: int = 0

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
	run_speed = run_of(troop)
	var h: int = absi(hash(uid * 7349 + 17))
	speed_jitter = 0.93 + float(h % 1000) / 1000.0 * 0.14
	jit = Vector3(float(h / 1000 % 100) / 100.0 - 0.5, 0.0, float(h / 100000 % 100) / 100.0 - 0.5) * Vector3(0.36, 0.0, 0.44)
	yaw_jit = (float(h / 10000000 % 100) / 100.0 - 0.5) * 0.2
	var def: Dictionary = CharacterVisual.MODELS.get(model_id, {}) as Dictionary
	_anims = def.get("anims", {}) as Dictionary
	kit = Kit.OTHER
	has_shield = false
	for p_v: Variant in (def.get("props", []) as Array):
		var p: Dictionary = p_v as Dictionary
		match p.get("mode", &"") as StringName:
			&"shield": has_shield = true
			&"spear": kit = Kit.SPEAR
			&"great": kit = Kit.GREAT
			&"bow": kit = Kit.BOW
	if kit == Kit.OTHER and (has_shield or not def.has("props")):
		kit = Kit.SWORD_SHIELD

func build_visual(primary: Color, secondary: Color) -> void:
	visual = CharacterVisual.new()
	visual.model_id = model_id
	visual.speed_jitter = 0.0   # we drive tempo ourselves (deterministic per man)
	var legacy: bool = not String(model_id).begins_with("mrpg")
	visual.scale = Vector3.ONE * (LEGACY_SCALE if legacy else VISUAL_SCALE)
	add_child(visual)
	visual.set_team_colors(primary, secondary)
	visual.set_speed_scale(speed_jitter)
	_ap = visual.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if _ap != null:
		_ap.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		# Desync identical men so a formation doesn't move like clockwork.
		_ap.advance(float(uid % 17) * 0.047)
	# The hand/guard rig (a skeleton modifier) runs only on frames where this
	# man's animation advanced, so distant men cost a fraction of near ones.
	var sks: Array[Node] = visual.find_children("*", "Skeleton3D", true, false)
	if not sks.is_empty():
		_sk = sks[0] as Skeleton3D
		_sk.modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL
		_sk.advance(0.0)

func alive() -> bool:
	return state == State.FORMED or state == State.FIGHTING

func gone() -> bool:
	return state == State.DEAD or state == State.FLED

func forward() -> Vector3:
	return Vector3(-sin(yaw), 0.0, -cos(yaw))

## data/troops.json "speed" is a game-scale number (4 = men-at-arms,
## 8 = knights); converted to a walking pace in m/s. These are men on foot
## in armour, so the range is narrow (1.3 - 1.7 m/s). Small values are m/s.
static func walk_of(troop: Dictionary) -> float:
	var sp: float = float(troop.get("speed", 1.4))
	return 0.9 + sp * 0.1 if sp > 3.0 else sp

static func run_of(troop: Dictionary) -> float:
	var shock: bool = String(troop.get("role", "")) == "shock"
	return minf(walk_of(troop) * (2.7 if shock else 2.4), 4.6)

static func yaw_of(dir: Vector3) -> float:
	return atan2(-dir.x, -dir.z)

func _real(logical: StringName) -> String:
	return String(_anims.get(logical, ""))

func has_anim(logical: StringName) -> bool:
	return _real(logical) != ""

## Seconds from the start of `logical` to its impact frame at this man's tempo.
func impact_time(logical: StringName) -> float:
	var real: String = _real(logical)
	var t: float = float(CharacterVisual.IMPACT.get(real, float(CLIP_LEN.get(real, 1.0)) * 0.45))
	return t / speed_jitter

func clip_time(logical: StringName) -> float:
	return float(CLIP_LEN.get(_real(logical), 1.0)) / speed_jitter

# ---------------------------------------------------------------- animation

## Looping logical anim (ignored while a one-shot is playing).
func anim(logical: StringName) -> void:
	if visual == null or lock > 0.0 or _cur == logical:
		return
	_cur = logical
	if logical != &"walk" and logical != &"run" and logical != &"rout":
		_set_tempo(1.0)
	visual.play(logical, 0.25)

## Locomotion with playback scaled to ground speed (no foot sliding).
## Picks walk or run by which clip needs less stretching.
func move_anim(speed: float, routing: bool = false) -> void:
	if visual == null or lock > 0.0:
		return
	var walk_nat: float = float(GAIT_SPEED.get(_real(&"walk"), 1.4))
	var gait: StringName = &"rout" if routing else &"run"
	var run_nat: float = float(GAIT_SPEED.get(_real(gait), 3.2))
	var use_run: bool = speed > walk_nat * (1.45 if _cur != &"walk" and _cur != &"run" and _cur != &"rout" else (1.55 if _cur == &"walk" else 1.35))
	var l: StringName = gait if use_run else &"walk"
	var nat: float = run_nat if use_run else walk_nat
	var sc: float = clampf(speed / nat, 0.55, 1.5)
	if absf(sc - _gait_scale) > 0.04:
		_gait_scale = sc
		visual.set_speed_scale(sc)
	if _cur != l:
		_cur = l
		visual.play(l, 0.3)

func _set_tempo(t: float) -> void:
	_gait_scale = -1.0
	if visual != null:
		visual.set_speed_scale(speed_jitter * t)

## Plays a one-shot logical anim (silently skipped if the model lacks it).
func one_shot(logical: StringName, dur: float) -> void:
	lock = dur
	if visual == null or not has_anim(logical):
		return
	_cur = logical
	_set_tempo(1.0)
	visual.play_once(logical, 0.12)

## Deterministic pick (per man and per call) from a weighted list
## [[logical, weight], ...].
func _pick(options: Array) -> StringName:
	_pick_n += 1
	var tot: float = 0.0
	for o: Variant in options:
		tot += float((o as Array)[1])
	var h: int = absi(hash(uid * 7919 + _pick_n * 104729))
	var r: float = float(h % 10000) / 10000.0 * tot
	for o: Variant in options:
		r -= float((o as Array)[1])
		if r <= 0.0:
			return (o as Array)[0] as StringName
	return (options[0] as Array)[0] as StringName

## The blow for this weapon: spears thrust, shieldmen mix cuts with the odd
## shield bash at close quarters, the General swings his greatsword.
func choose_attack(close: bool) -> StringName:
	match kit:
		Kit.SPEAR:
			return _pick([[&"thrust", 6.0], [&"attack_alt", 3.0], [&"attack_alt2", 0.6]])
		Kit.GREAT:
			return _pick([[&"attack", 3.0], [&"attack_alt", 3.0], [&"thrust", 1.5], [&"attack_alt2", 0.7]])
		Kit.BOW:
			return &"attack"
		_:
			if close and has_shield:
				return _pick([[&"attack", 3.0], [&"attack_alt", 3.0], [&"attack_alt2", 2.0], [&"thrust", 1.5], [&"bash", 1.6]])
			return _pick([[&"attack", 3.0], [&"attack_alt", 3.0], [&"attack_alt2", 2.0], [&"thrust", 1.5]])

## Reach (m between bodies) at which this man swings / holds his ground.
func reach() -> float:
	match kit:
		Kit.SPEAR: return 2.25
		Kit.GREAT: return 2.0
		_: return 1.75

## Wind-up: start a swing; damage lands at the clip's impact moment.
func begin_attack(t: BattleSoldier, close: bool) -> void:
	var l: StringName = choose_attack(close)
	strike_heavy = l == &"bash" or (kit == Kit.GREAT and l != &"attack_alt") or l == &"attack"
	strike_target = t
	strike_t = impact_time(l)
	one_shot(l, maxf(clip_time(l) * 0.82, strike_t + 0.25))

## A blow turned aside: the shield takes it (or the haft, or a flinch).
func react_block() -> void:
	if kit == Kit.BOW or not has_anim(&"block_hit"):
		react_hit(false)
		return
	one_shot(&"block_hit", clip_time(&"block_hit") * 0.6)

func react_hit(heavy: bool) -> void:
	var l: StringName = &"hit_heavy" if heavy else &"hit"
	one_shot(l, clip_time(l) * (0.85 if heavy else 0.7))

## Archer: nock and draw now, hold at full draw, loose when the arrow leaves.
func begin_draw(target_p: Vector3, hold: float) -> void:
	aim_at = target_p
	aim_t = hold + 0.8
	if visual == null or lock > 0.0:
		return
	_cur = &"aim"
	_set_tempo(1.0)
	# Hold at full draw (looped) once the draw clip has played.
	visual.play(&"aim", 0.15)
	visual.play_once(&"draw", 0.15)

func release() -> void:
	aim_t = minf(aim_t, 0.5)
	if visual != null:
		visual.play(&"idle", 0.1)   # what we return to after the loose
	_cur = &""
	one_shot(&"release", clip_time(&"release") + 0.1)

func cheer() -> void:
	if visual == null:
		return
	lock = 0.0
	one_shot(&"cheer", clip_time(&"cheer") * 1.0)

func die() -> void:
	state = State.DEAD
	target = null
	strike_target = null
	strike_t = -1.0
	vel *= 0.3
	var l: StringName = _pick([[&"death", 3.0], [&"death_alt", 2.0], [&"death_alt2", 3.0]])
	death_len = clip_time(l)
	if visual != null:
		lock = 999.0
		_cur = l
		_set_tempo(1.0)
		visual.play_once(l, 0.1)

## Corpse past the cap: sinks into the trampled ground and is hidden.
func start_sink() -> void:
	if corpse_sink < 0.0:
		corpse_sink = 0.0

func tick_visual(delta: float, frame: int, alpha: float, anim_rate: float) -> void:
	if state == State.FLED:
		return
	if state == State.DEAD:
		if _corpse_done:
			if corpse_sink >= 0.0 and visible:
				corpse_sink += delta
				position.y = pos.y - corpse_sink * 0.25
				if corpse_sink > 4.0:
					visible = false
			return
		position = prev_pos.lerp(pos, alpha)
		rotation.y = lerp_angle(prev_yaw, yaw, alpha)
		if death_t > death_len + 0.4 and _ap != null:
			# The body stays where it fell; its pose is frozen for good, so stop
			# paying for animation on it.
			_ap.advance(_anim_acc + delta)
			if _sk != null:
				_sk.advance(_anim_acc + delta)
			_corpse_done = true
			visual.set_process(false)
			return
	else:
		position = prev_pos.lerp(pos, alpha)
		rotation.y = lerp_angle(prev_yaw, yaw, alpha)
	if _ap == null:
		return
	# Far men (stride 4) skip the rig's per-frame weight blending; their pose
	# still animates, just without the stance/guard fades nobody can see.
	var near: bool = anim_stride < 4
	if near != visual.is_processing():
		visual.set_process(near)
	_anim_acc += delta * anim_rate
	if anim_stride <= 1 or (frame + uid) % anim_stride == 0:
		_ap.advance(_anim_acc)
		if _sk != null:
			_sk.advance(_anim_acc)
		_anim_acc = 0.0
