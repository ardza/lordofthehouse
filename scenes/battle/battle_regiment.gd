class_name BattleRegiment
extends RefCounted
## A body of 8-20 men under one banner. Owns formation slots relative to an
## anchor (centre of the front rank) + facing, the current order from its
## General, morale and the banner.

enum Formation { SHIELD_WALL, LINE, SKIRMISH, WEDGE }
enum Order { HOLD, ADVANCE, CHARGE, VOLLEY, FLANK, PULL_BACK, REINFORCE, PURSUE, GUARD }
enum Status { STEADY, WAVERING, ROUTING, BROKEN }

const FORMATION_IDS: Dictionary = {
	"shield_wall": Formation.SHIELD_WALL, "line": Formation.LINE,
	"skirmish": Formation.SKIRMISH, "wedge": Formation.WEDGE,
}
const ORDER_NAMES: Array[String] = ["Holding", "Advancing", "Charging", "Loosing volleys",
	"Flanking", "Pulling back", "Reinforcing", "Pursuing", "Guarding"]

var id: int = 0
var side: int = 0
var troop_id: String = ""
var troop: Dictionary = {}
var role: String = "infantry"
var display_name: String = ""
var wing: String = "center"         # left / center / right / reserve / ranged / general
var allowed_formations: Array[String] = []

var soldiers: Array[BattleSoldier] = []
var start_count: int = 0
var formation: int = Formation.LINE

var anchor: Vector3 = Vector3.ZERO
var facing: float = 0.0
var goal: Vector3 = Vector3.ZERO
var goal_facing: float = 0.0
var waypoints: Array[Vector3] = []
var order: int = Order.HOLD
var order_target: BattleRegiment = null
var stop_dist: float = 0.0
var running: bool = false
var order_age: float = 0.0

var base_morale: float = 60.0
var morale: float = 60.0
var status: int = Status.STEADY
var waver_at: float = 34.0
var rout_at: float = 16.0
var rallies: int = 0
var ammo: int = 0
var volley_cd: float = 0.0
var shot_t: float = 0.0          # recently shot without being able to reply
var engaged: bool = false
var engaged_with: BattleRegiment = null
var contact_t: float = 0.0
var flank_hits: int = 0
var rear_hits: int = 0
var flank_hits_by: Dictionary = {}   # regiment id -> hits
var kills: int = 0
var fired_once: bool = false
var met_enemy: bool = false
var wavered_once: bool = false
var routed_at: Vector3 = Vector3.ZERO
var routed_time: float = -1.0

var banner: Node3D = null
var bannerman: BattleSoldier = null
var banner_tilt: float = 0.0

var _alive_cache: int = -1
var pressure: int = 0            # enemy men fighting us this step
var wind: float = 1.0            # breath: long runs (charges from afar) leave men blown
var n_step: int = 0              # alive count cached for this step
var near_enemy_d: float = INF    # anchor distance to the closest enemy regiment (per step)
var _basis: Basis = Basis.IDENTITY
var _basis_yaw: float = INF

func alive_soldiers() -> Array[BattleSoldier]:
	var out: Array[BattleSoldier] = []
	for s: BattleSoldier in soldiers:
		if s.alive():
			out.append(s)
	return out

func alive_count() -> int:
	var n: int = 0
	for s: BattleSoldier in soldiers:
		if s.alive():
			n += 1
	return n

func present_count() -> int:
	var n: int = 0
	for s: BattleSoldier in soldiers:
		if not s.gone():
			n += 1
	return n

func dead_count() -> int:
	var n: int = 0
	for s: BattleSoldier in soldiers:
		if s.state == BattleSoldier.State.DEAD:
			n += 1
	return n

## Charging or pursuing (men may leave their files to close).
func chasing() -> bool:
	return order == Order.CHARGE or order == Order.PURSUE

func is_fighting_force() -> bool:
	return (status == Status.STEADY or status == Status.WAVERING) and alive_count() > 0

func strength_frac() -> float:
	return float(alive_count()) / float(maxi(1, start_count))

func morale_frac() -> float:
	return clampf(morale / maxf(1.0, base_morale), 0.0, 1.5)

func forward() -> Vector3:
	return Vector3(-sin(facing), 0.0, -cos(facing))

func right() -> Vector3:
	return Vector3(cos(facing), 0.0, -sin(facing))

func centroid() -> Vector3:
	var c := Vector3.ZERO
	var n: int = 0
	for s: BattleSoldier in soldiers:
		if not s.gone():
			c += s.pos
			n += 1
	if n == 0:
		return anchor
	return c / float(n)

## 0 = front, 1 = flank, 2 = rear: where p stands relative to the formation
## box (anchor is the centre of the front rank, local +z = back).
func aspect_of(p: Vector3) -> int:
	var l: Vector3 = Basis(Vector3.UP, facing).inverse() * (p - anchor)
	var hw: float = w_step * 0.5 + 0.8
	if l.z > d_step + 0.6:
		return 2
	if l.z < 0.6 and absf(l.x) < hw:
		return 0
	if absf(l.x) >= hw:
		return 1
	return 0

func set_formation_by_name(fname: String) -> void:
	if not allowed_formations.is_empty() and not allowed_formations.has(fname):
		return
	if FORMATION_IDS.has(fname):
		formation = int(FORMATION_IDS[fname])

func formation_name() -> String:
	for k: String in FORMATION_IDS.keys():
		if int(FORMATION_IDS[k]) == formation:
			return k
	return "line"

## Lateral spacing / rank depth / ranks for the current formation.
func _dims(n: int) -> Vector3:
	match formation:
		Formation.SHIELD_WALL:
			return Vector3(1.15, 1.2, 3.0 if n >= 15 else 2.0)
		Formation.SKIRMISH:
			return Vector3(3.0, 3.2, 2.0)
		Formation.WEDGE:
			return Vector3(1.5, 1.4, 0.0)
		_:
			return Vector3(1.75, 2.0, 2.0)

var c_step: Vector3 = Vector3.ZERO
var w_step: float = 1.0
var d_step: float = 1.0

## Caches count / centroid / size once per sim step (hot loops use these).
func cache_step() -> void:
	var n: int = 0
	var c := Vector3.ZERO
	var present: int = 0
	for s: BattleSoldier in soldiers:
		if s.state == BattleSoldier.State.FORMED or s.state == BattleSoldier.State.FIGHTING:
			n += 1
		if s.state != BattleSoldier.State.DEAD and s.state != BattleSoldier.State.FLED:
			c += s.pos
			present += 1
	n_step = n
	c_step = c / float(present) if present > 0 else anchor
	var d: Vector3 = _dims(maxi(1, n))
	if formation == Formation.WEDGE:
		w_step = sqrt(float(maxi(1, n)) * 2.0) * d.x
		d_step = sqrt(float(maxi(1, n)) * 2.0) * d.y
	else:
		w_step = ceilf(float(maxi(1, n)) / maxf(1.0, d.z)) * d.x
		d_step = d.z * d.y

func width() -> float:
	var n: int = maxi(1, alive_count())
	var d: Vector3 = _dims(n)
	if formation == Formation.WEDGE:
		return sqrt(float(n) * 2.0) * d.x
	return ceilf(float(n) / maxf(1.0, d.z)) * d.x

func depth() -> float:
	var n: int = maxi(1, alive_count())
	var d: Vector3 = _dims(n)
	if formation == Formation.WEDGE:
		return sqrt(float(n) * 2.0) * d.y
	return d.z * d.y

## Local slot offset (x = right, z = back) for index i of n.
func slot_local(i: int, n: int) -> Vector3:
	var d: Vector3 = _dims(n)
	if formation == Formation.WEDGE:
		var row: int = 0
		var start: int = 0
		while start + row + 1 <= i:
			start += row + 1
			row += 1
		var k: int = i - start
		return Vector3((float(k) - float(row) * 0.5) * d.x, 0.0, float(row) * d.y)
	var ranks: int = int(d.z)
	var w: int = int(ceil(float(n) / float(ranks)))
	var rank: int = i / w
	var file: int = i % w
	var in_rank: int = w if rank < ranks - 1 else n - w * (ranks - 1)
	in_rank = maxi(1, in_rank)
	var x: float = (float(file) - float(in_rank - 1) * 0.5) * d.x
	var z: float = float(rank) * d.y
	if formation == Formation.SKIRMISH:
		var h: int = (i * 7919 + id * 131) % 1000
		x += (float(h % 100) / 100.0 - 0.5) * 1.2
		z += (float(h / 100) / 10.0 - 0.5) * 1.2
	elif rank % 2 == 1 and formation == Formation.LINE:
		x += d.x * 0.5
	return Vector3(x, 0.0, z)

func slot_world(i: int, n: int) -> Vector3:
	if facing != _basis_yaw:
		_basis_yaw = facing
		_basis = Basis(Vector3.UP, facing)
	return anchor + _basis * slot_local(i, n)

## Re-pack slot indices after casualties (front rank refilled from behind).
func repack() -> void:
	var n: int = alive_count()
	if n == _alive_cache:
		return
	_alive_cache = n
	var alive: Array[BattleSoldier] = alive_soldiers()
	alive.sort_custom(func(a: BattleSoldier, b: BattleSoldier) -> bool: return a.slot < b.slot)
	# Keep the banner man near the middle of the second rank.
	for k: int in alive.size():
		alive[k].slot = k

func command(p_order: int, p_goal: Vector3, p_facing: float, target: BattleRegiment = null,
		p_waypoints: Array[Vector3] = [], run: bool = false, p_stop: float = 0.0) -> void:
	if p_order != order or target != order_target:
		order_age = 0.0
	order = p_order
	goal = p_goal
	goal_facing = p_facing
	order_target = target
	waypoints = p_waypoints.duplicate()
	running = run
	stop_dist = p_stop

func order_text() -> String:
	if status == Status.ROUTING:
		return "Routing!"
	if status == Status.BROKEN:
		return "Broken"
	if status == Status.WAVERING:
		return "Wavering"
	if engaged:
		return "Fighting"
	return ORDER_NAMES[order] if order < ORDER_NAMES.size() else "Holding"
