class_name CityAnimals
extends Node3D
## Farm animals in the town (models via AnimalLibrary):
##  - stock in pens: cows, sheep and pigs in the farm pens and the outskirt
##    paddocks, grazing and drifting; sheep and pigs (no walk clip) shuffle
##    while grazing and hop now and then;
##  - poultry: chickens and geese pecking round the back yards of homes and
##    farms;
##  - dogs: a few trot at a townsman's heel, others doze by a door;
##  - market days: a goose (now and then a pig) driven ahead of a townsman on
##    his way to the square.
##
## Cost control: at most BUDGET bodies, pooled per kind and reused when the
## town changes. Animation players run in manual mode and advance every
## 1/2/4 frames by camera distance; beyond FREEZE_DIST they stop animating
## and beyond HIDE_DIST they are hidden (and stop moving). Only animals near
## the camera cast shadows.

const BUDGET: int = 60
const FREEZE_DIST: float = 70.0
const HIDE_DIST: float = 115.0
const SHADOW_DIST: float = 35.0
const REBUILD_DELAY: float = 1.5

enum Role { PEN, YARD, DOG_FOLLOW, DOG_DOOR, HERD }

class Animal:
	extends RefCounted
	var kind: StringName
	var node: Node3D
	var ap: AnimationPlayer
	var geo: Array[GeometryInstance3D] = []
	var role: int = Role.PEN
	var area_c: Vector2 = Vector2.ZERO   # pen / yard centre
	var area_hs: Vector2 = Vector2.ONE   # half size (local)
	var area_rot: float = 0.0
	var pos: Vector2 = Vector2.ZERO
	var target: Vector2 = Vector2.ZERO
	var face: float = 0.0
	var moving: bool = false
	var timer: float = 0.0
	var hop_t: float = 0.0
	var walker: int = -1
	var anim_acc: float = 0.0
	var clip: String = ""
	var shadow: bool = true
	var id: int = 0

var city: Node
var terrain: CityTerrain
var roads: CityRoads
var citizens: CityCitizens
var nature: CityNature

var _animals: Array[Animal] = []
var _pool: Dictionary = {}   # kind -> Array[Node3D] (hidden, ready for reuse)
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _dirty: bool = true
var _dirty_t: float = 0.0
var _frame: int = 0
var _cam: Camera3D
var _next_id: int = 0

func _ready() -> void:
	_rng.seed = 6061

## Re-plan the herds soon (buildings came or went).
func mark_dirty() -> void:
	_dirty = true
	_dirty_t = REBUILD_DELAY

func count() -> int:
	return _animals.size()

func count_of(kind: StringName) -> int:
	var n: int = 0
	for a: Animal in _animals:
		if a.kind == kind:
			n += 1
	return n

func visible_count() -> int:
	var n: int = 0
	for a: Animal in _animals:
		if a.node.visible:
			n += 1
	return n

## Builds the herds now (used on scene start and by tests).
func rebuild() -> void:
	_dirty = false
	for a: Animal in _animals:
		if a.role == Role.HERD and citizens != null:
			citizens.set_pace(a.walker, 1.0)
		_release(a)
	_animals.clear()
	var plan: Array[Dictionary] = _plan()
	for slot: Dictionary in plan:
		if _animals.size() >= BUDGET:
			break
		_add(slot)

# ------------------------------------------------------------------ planning
## Ordered wish list of animals ({kind, role, c, hs, rot, walker}); the budget
## cuts from the end, so the most telling ones come first.
func _plan() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var foot: Array[Dictionary] = city.call(&"footprints") as Array[Dictionary]
	var farms: Array[Dictionary] = []
	var homes: Array[Dictionary] = []
	for f: Dictionary in foot:
		var did: String = String(f["def_id"])
		if did == "farm":
			farms.append(f)
		elif did == "hovel" or did == "house" or did == "townhouse":
			homes.append(f)
	var population: int = int(city.call(&"_population_total"))
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 4410 + foot.size()
	# Dogs: one per ~45 people (at least one once there are folk), up to 6.
	var dogs: int = clampi(population / 45 + (1 if population > 0 else 0), 0, 6)
	for i: int in dogs:
		if i % 2 == 0 and citizens != null and citizens.count() > 0:
			out.append({"kind": &"dog", "role": Role.DOG_FOLLOW, "walker": (i * 7 + 3) % citizens.count()})
		elif not homes.is_empty():
			var h: Dictionary = homes[rng.randi() % homes.size()]
			out.append(_door_slot(&"dog", h, Role.DOG_DOOR))
	# Stock in the farm pens.
	for f: Dictionary in farms:
		var pen: Dictionary = CityDressing.farm_pen(f["c"] as Vector2, f["fp"] as Vector2, float(f["rot"]), roads, terrain)
		if pen.is_empty():
			continue
		var herd: Array[StringName] = []
		herd.assign([&"cow", &"sheep", &"pig", &"sheep"] if rng.randf() < 0.5 else [&"cow", &"cow", &"pig", &"sheep"])
		for k: StringName in herd:
			out.append(_area_slot(k, Role.PEN, pen["c"] as Vector2, (pen["size"] as Vector2) * 0.5 - Vector2(0.8, 0.8), float(pen["rot"])))
		# Hens scratching about the farmyard.
		for i: int in 3:
			out.append(_area_slot(&"chicken", Role.YARD, (f["c"] as Vector2) + Vector2(sin(float(f["rot"])), cos(float(f["rot"]))) * ((f["fp"] as Vector2).y * 0.5 + 2.0), Vector2(3.0, 1.2), float(f["rot"])))
	# Market-day drover: a goose (or a pig) driven to the square.
	var herders: int = clampi(population / 120 + 1, 1, 2) if population > 20 else 0
	for i: int in herders:
		out.append({"kind": &"goose", "role": Role.HERD, "walker": -1})
	# Poultry in back yards: a flock per few homes, more as the town grows.
	homes.shuffle()
	var flocks: int = clampi(homes.size() / 4, 0, 10)
	for i: int in flocks:
		var h: Dictionary = homes[i]
		var kind: StringName = &"goose" if rng.randf() < 0.35 else &"chicken"
		var c: Vector2 = h["c"]
		var rot: float = float(h["rot"])
		var fp: Vector2 = h["fp"]
		var yard_c: Vector2 = c - Vector2(sin(rot), cos(rot)) * (fp.y * 0.5 + 1.9)
		if not roads.is_clear(yard_c, 0.6):
			continue
		for k: int in (2 if kind == &"goose" else 3):
			out.append(_area_slot(kind, Role.YARD, yard_c, Vector2(fp.x * 0.5 - 0.6, 1.2), rot))
	# Pastures among the outskirts.
	if nature != null:
		for pd: Dictionary in nature.paddocks:
			var key: StringName = StringName(String(pd["key"]))
			var props: CityBatch = city.get(&"props") as CityBatch
			if props != null and not props.has_entry(key):
				continue
			var kinds: Array[StringName] = []
			kinds.assign([&"sheep", &"sheep", &"sheep", &"cow"] if rng.randf() < 0.6 else [&"cow", &"cow", &"pig"])
			for k: StringName in kinds:
				out.append(_area_slot(k, Role.PEN, pd["c"] as Vector2, (pd["size"] as Vector2) * 0.5 - Vector2(0.9, 0.9), float(pd["rot"])))
	return out

func _area_slot(kind: StringName, role: int, c: Vector2, hs: Vector2, rot: float) -> Dictionary:
	return {"kind": kind, "role": role, "c": c, "hs": Vector2(maxf(hs.x, 0.4), maxf(hs.y, 0.4)), "rot": rot, "walker": -1}

func _door_slot(kind: StringName, f: Dictionary, role: int) -> Dictionary:
	var c: Vector2 = f["c"]
	var rot: float = float(f["rot"])
	var fp: Vector2 = f["fp"]
	var ax: Vector2 = Vector2(cos(rot), -sin(rot))
	var az: Vector2 = Vector2(sin(rot), cos(rot))
	var p: Vector2 = c + az * (fp.y * 0.5 + 0.8) + ax * (fp.x * 0.5 - 1.0)
	return {"kind": kind, "role": role, "c": p, "hs": Vector2(0.3, 0.3), "rot": rot, "walker": -1}

# ------------------------------------------------------------------ pool
func _add(slot: Dictionary) -> void:
	var kind: StringName = slot["kind"]
	var node: Node3D = _take(kind)
	if node == null:
		return
	var a: Animal = Animal.new()
	a.id = _next_id
	_next_id += 1
	a.kind = kind
	a.node = node
	a.role = int(slot["role"])
	a.walker = int(slot.get("walker", -1))
	a.ap = node.find_child("AnimationPlayer", true, false) as AnimationPlayer
	for gi: Node in node.find_children("*", "GeometryInstance3D", true, false):
		a.geo.append(gi as GeometryInstance3D)
	a.shadow = true
	if slot.has("c"):
		a.area_c = slot["c"]
		a.area_hs = slot["hs"]
		a.area_rot = float(slot["rot"])
		a.pos = _random_in_area(a)
	elif a.role == Role.DOG_FOLLOW and citizens != null:
		a.pos = (citizens.walker_info(a.walker).get("pos", Vector2.ZERO) as Vector2) + Vector2(1.0, 0.5)
	else:
		a.pos = CityRoads.PLAZA.get_center()
	a.target = a.pos
	a.face = _rng.randf() * TAU
	if a.role == Role.DOG_DOOR:
		a.face = a.area_rot + _rng.randf_range(-0.6, 0.6)
	a.timer = _rng.randf_range(0.5, 6.0)
	node.visible = true
	_play_idle(a)
	if a.ap != null:
		a.ap.advance(_rng.randf() * 2.0)
	_place(a)
	_animals.append(a)

func _take(kind: StringName) -> Node3D:
	var list: Array = _pool.get(kind, []) as Array
	if not list.is_empty():
		return list.pop_back() as Node3D
	var n: Node3D = AnimalLibrary.instance(kind)
	if n == null:
		return null
	var holder: Node3D = Node3D.new()
	holder.name = String(kind).capitalize()
	holder.add_child(n)
	add_child(holder)
	var ap: AnimationPlayer = n.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if ap != null:
		ap.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		var sp: Dictionary = AnimalLibrary.spec(kind)
		var loops: Array = (sp["idle"] as Array).duplicate()
		if String(sp["walk"]) != "":
			loops.append(sp["walk"])
		for clip: Variant in loops:
			if ap.has_animation(String(clip)):
				ap.get_animation(String(clip)).loop_mode = Animation.LOOP_LINEAR
	for gi: Node in holder.find_children("*", "GeometryInstance3D", true, false):
		(gi as GeometryInstance3D).visibility_range_end = HIDE_DIST + 10.0
	return holder

func _release(a: Animal) -> void:
	a.node.visible = false
	if not _pool.has(a.kind):
		_pool[a.kind] = []
	(_pool[a.kind] as Array).append(a.node)

# ------------------------------------------------------------------ behaviour
func _process(delta: float) -> void:
	Trace.tick("animals proc")
	_frame += 1
	if _dirty:
		_dirty_t -= delta
		if _dirty_t <= 0.0:
			rebuild()
	if _cam == null or not is_instance_valid(_cam):
		_cam = get_viewport().get_camera_3d()
	var cam_pos: Vector3 = _cam.global_position if _cam != null else Vector3.ZERO
	for a: Animal in _animals:
		var d: float = Vector2(a.pos.x - cam_pos.x, a.pos.y - cam_pos.z).length()
		# A drover's goose waits out of sight until it has a drover.
		var show: bool = d < HIDE_DIST and not (a.role == Role.HERD and a.walker < 0)
		if a.role == Role.HERD and a.walker < 0:
			_follow(a, delta, true)
		if show != a.node.visible:
			a.node.visible = show
		if not show:
			continue
		match a.role:
			Role.PEN, Role.YARD:
				_graze(a, delta)
			Role.DOG_DOOR:
				if citizens != null:
					_avoid_crowd(a, delta)
			Role.DOG_FOLLOW:
				_follow(a, delta, false)
			Role.HERD:
				_follow(a, delta, true)
			_:
				pass
		_animate(a, delta, d)

func _graze(a: Animal, delta: float) -> void:
	var sp: Dictionary = AnimalLibrary.spec(a.kind)
	var speed: float = float(sp["speed"])
	a.timer -= delta
	if a.hop_t > 0.0:
		# A hop: cover a little ground while the jump clip plays.
		a.hop_t -= delta
		_step_toward(a, a.target, 0.9, delta)
		if a.hop_t <= 0.0:
			_play_idle(a)
		return
	if a.moving:
		if _step_toward(a, a.target, speed, delta):
			a.moving = false
			_play_idle(a)
			a.timer = _rng.randf_range(4.0, 12.0)
		return
	if speed <= 0.0:
		# No walk clip: shuffle very slowly while grazing.
		_step_toward(a, a.target, 0.08, delta)
	if a.timer > 0.0:
		return
	a.target = _random_in_area(a)
	if speed > 0.0:
		a.moving = true
		_play(a, String(sp["walk"]))
	elif String(sp["hop"]) != "" and _rng.randf() < 0.18:
		var to: Vector2 = a.target - a.pos
		a.target = a.pos + to.limit_length(0.7)
		a.hop_t = _clip_len(a, String(sp["hop"]), 0.9)
		_play(a, String(sp["hop"]), false)
	a.timer = _rng.randf_range(5.0, 14.0)

## Dogs at heel / a goose driven ahead of its owner. A herder picks a
## townsman bound for the market and walks with him until he gets there.
## When the owner stops, the animal settles a couple of metres off rather
## than standing in among the folk he stops with; it is also nudged out of
## any crowd it wanders into.
func _follow(a: Animal, delta: float, herd: bool) -> void:
	if citizens == null:
		return
	var info: Dictionary = citizens.walker_info(a.walker)
	if herd and (info.is_empty() or not bool(info.get("market", false))):
		a.timer -= delta
		# Find a new drover only after a while, and only off-camera, so the
		# goose never pops from one man to another in view.
		if a.timer < 0.0 and (a.walker < 0 or not _in_view(a.pos)):
			var i: int = _find_market_walker()
			var ni: Dictionary = citizens.walker_info(i)
			if not ni.is_empty():
				var np: Vector2 = (ni["pos"] as Vector2) + Vector2(sin(float(ni["face"])), cos(float(ni["face"]))) * 1.6
				if not _in_view(np):
					citizens.set_pace(a.walker, 1.0)
					a.walker = i
					citizens.set_pace(i, 0.72)
					a.pos = np
					_place(a)
					a.timer = 15.0
					return
		_settle(a, delta)
		return
	if info.is_empty() or not bool(info.get("visible", true)):
		_settle(a, delta)
		return
	var wp: Vector2 = info["pos"]
	var wf: float = float(info["face"])
	var fwd: Vector2 = Vector2(sin(wf), cos(wf))
	var side: Vector2 = Vector2(-fwd.y, fwd.x)
	var sp: Dictionary = AnimalLibrary.spec(a.kind)
	var goal: Vector2
	if bool(info.get("walking", false)):
		goal = wp + (fwd * 1.6 + side * 0.3 if herd else -fwd * 1.2 + side * 0.7)
		a.target = Vector2.INF
	else:
		# Owner stopped: pick (once) a spot 2-3 m off, away from the crowd.
		if a.target == Vector2.INF or a.target.distance_to(wp) > 4.0:
			var away: Vector2 = citizens.crowd_push(wp, 3.0, a.walker)
			var dir: Vector2 = away.normalized() if away.length() > 0.05 else (a.pos - wp).normalized()
			if dir == Vector2.ZERO:
				dir = -fwd
			a.target = wp + dir * _rng.randf_range(2.2, 3.0)
		goal = a.target
	var dist: float = a.pos.distance_to(goal)
	if dist > 18.0 and not _in_view(a.pos) and not _in_view(goal):
		a.pos = goal
		_place(a)
		return
	if dist > 0.45:
		if not a.moving:
			a.moving = true
			var walk: String = String(sp["walk"])
			_play(a, walk if walk != "" else String(sp["hop"]))
		var pace: float = (1.0 if herd else float(sp["speed"])) * clampf(dist / 1.5, 0.7, 1.5)
		_step_toward(a, goal, pace, delta)
		if a.ap != null:
			# Tie the gait to ground speed so paws/feet don't skate.
			a.ap.speed_scale = clampf(pace / maxf(float(sp["speed"]), 0.5), 0.7, 1.5)
	elif a.moving:
		a.moving = false
		if a.ap != null:
			a.ap.speed_scale = 1.0
		_play_idle(a)
		var to_w: Vector2 = wp - a.pos
		a.face = atan2(to_w.x, to_w.y)
		_place(a)
	_avoid_crowd(a, delta)

## Owner gone or lost: stand / peck where it is, out of the way.
func _settle(a: Animal, delta: float) -> void:
	if a.moving:
		a.moving = false
		if a.ap != null:
			a.ap.speed_scale = 1.0
		_play_idle(a)
	_avoid_crowd(a, delta)

## Eases an animal out from among townsfolk (keeps 1.1 m clear).
func _avoid_crowd(a: Animal, delta: float) -> void:
	var push: Vector2 = citizens.crowd_push(a.pos, 1.1, a.walker)
	if push.length() < 0.02:
		return
	var np: Vector2 = a.pos + push.limit_length(0.8) * 2.0 * delta
	if roads.cell_at(np) == CityRoads.Cell.BUILDING or terrain.is_water(np.x, np.y):
		return
	a.pos = np
	_place(a)

func _in_view(p: Vector2) -> bool:
	if _cam == null:
		return false
	var p3: Vector3 = Vector3(p.x, terrain.height_at(p.x, p.y) + 0.4, p.y)
	return _cam.global_position.distance_to(p3) < HIDE_DIST and not _cam.is_position_behind(p3) and get_viewport().get_visible_rect().has_point(_cam.unproject_position(p3))

func _find_market_walker() -> int:
	var n: int = citizens.count()
	if n == 0:
		return -1
	var start: int = _rng.randi() % n
	for k: int in n:
		var i: int = (start + k) % n
		if bool(citizens.walker_info(i).get("market", false)):
			var taken: bool = false
			for o: Animal in _animals:
				if o.role == Role.HERD and o.walker == i:
					taken = true
			if not taken:
				return i
	return -1

## Moves toward p; true on arrival. Turns to face the way it goes.
func _step_toward(a: Animal, p: Vector2, speed: float, delta: float) -> bool:
	var to: Vector2 = p - a.pos
	var l: float = to.length()
	if l < 0.05:
		return true
	var step: float = speed * delta
	a.face = lerp_angle(a.face, atan2(to.x, to.y), 1.0 - exp(-delta * 4.0))
	if l <= step:
		a.pos = p
		_place(a)
		return true
	a.pos += to / l * step
	_place(a)
	return false

## A free spot in the animal's pen/yard, keeping clear of its pen-mates.
func _random_in_area(a: Animal) -> Vector2:
	var ax: Vector2 = Vector2(cos(a.area_rot), -sin(a.area_rot))
	var az: Vector2 = Vector2(sin(a.area_rot), cos(a.area_rot))
	var room: float = 2.6 if a.kind == &"cow" else (1.7 if a.kind == &"pig" or a.kind == &"sheep" else 0.6)
	var best: Vector2 = a.area_c
	var best_gap: float = -1.0
	for attempt: int in 14:
		var p: Vector2 = a.area_c + ax * _rng.randf_range(-a.area_hs.x, a.area_hs.x) + az * _rng.randf_range(-a.area_hs.y, a.area_hs.y)
		if terrain.is_water(p.x, p.y):
			continue
		var gap: float = 99.0
		for o: Animal in _animals:
			if o != a and o.area_c == a.area_c:
				gap = minf(gap, o.target.distance_to(p))
		if gap > best_gap:
			best_gap = gap
			best = p
		if gap >= room:
			break
	return best

func _place(a: Animal) -> void:
	a.node.position = Vector3(a.pos.x, terrain.height_at(a.pos.x, a.pos.y), a.pos.y)
	a.node.rotation.y = a.face + float(AnimalLibrary.spec(a.kind)["yaw"])

# ------------------------------------------------------------------ animation
func _play_idle(a: Animal) -> void:
	var idles: Array = AnimalLibrary.spec(a.kind)["idle"] as Array
	_play(a, String(idles[_rng.randi() % idles.size()]))

func _play(a: Animal, clip: String, loop: bool = true) -> void:
	if a.ap == null or clip == "" or not a.ap.has_animation(clip):
		return
	if a.clip == clip and loop:
		return
	a.clip = clip
	a.ap.play(clip, 0.25)
	if not loop:
		a.ap.seek(0.0, true)

func _clip_len(a: Animal, clip: String, fallback: float) -> float:
	if a.ap != null and a.ap.has_animation(clip):
		return a.ap.get_animation(clip).length
	return fallback

## Distance LOD: every frame up close, every 2nd / 4th further out, frozen
## beyond FREEZE_DIST; shadows only near the camera.
func _animate(a: Animal, delta: float, d: float) -> void:
	var want_shadow: bool = d < SHADOW_DIST
	if want_shadow != a.shadow:
		a.shadow = want_shadow
		for gi: GeometryInstance3D in a.geo:
			gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if want_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if a.ap == null or d > FREEZE_DIST:
		return
	a.anim_acc += delta
	var stride: int = 1 if d < 25.0 else (2 if d < 45.0 else 4)
	if stride == 1 or (_frame + a.id) % stride == 0:
		a.ap.advance(a.anim_acc)
		a.anim_acc = 0.0
