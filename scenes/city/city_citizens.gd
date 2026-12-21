class_name CityCitizens
extends Node3D
## The living town: a pool of CharacterVisual walkers that follow the road
## graph between homes and workplaces, stop to work at farms / mills /
## quarries, visit the market or chapel, and gather at the tavern in the
## evening. No physics; heights come from the terrain. Pool size follows
## population, capped for performance.

const MAX_WALKERS: int = 36
const MIN_WALKERS: int = 10
const WALK_SPEED: float = 1.45
const WORK_IDS: Array[String] = ["farm", "lumber_mill", "quarry", "smithy", "market", "barracks", "keep", "tavern", "chapel"]
const FIELD_IDS: Array[String] = ["farm", "lumber_mill", "quarry"]
const MODELS: Array[StringName] = [&"rogue_hooded", &"rogue_hooded", &"rogue", &"rogue", &"barbarian", &"mage", &"knight"]

enum S { WALK, WORK, INSIDE, IDLE, GATHER }

class Walker:
	extends RefCounted
	var vis: CharacterVisual
	var path: PackedVector2Array = PackedVector2Array()
	var idx: int = 0
	var state: int = 0
	var timer: float = 0.0
	var dest_uid: int = -1
	var home_uid: int = -1
	var work_uid: int = -1
	var lane: float = 0.0
	var speed: float = 1.45
	var pos: Vector2 = Vector2.ZERO
	var face: float = 0.0
	var face_target: float = 0.0
	var gather_spot: Vector2 = Vector2.ZERO

var city: Node
var terrain: CityTerrain
var roads: CityRoads
var evening: bool = false

var _walkers: Array[Walker] = []
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

func _ready() -> void:
	_rng.seed = 99

## Grow / shrink the pool toward a population-derived target.
func sync_population(total: int) -> void:
	var target: int = clampi(int(float(total) / 3.0), MIN_WALKERS, MAX_WALKERS)
	while _walkers.size() < target:
		_spawn()
	while _walkers.size() > target:
		var w: Walker = _walkers.pop_back()
		w.vis.queue_free()

func count() -> int:
	return _walkers.size()

func _spawn() -> void:
	var w: Walker = Walker.new()
	w.vis = CharacterVisual.new()
	w.vis.model_id = MODELS[_rng.randi() % MODELS.size()]
	w.vis.scale = Vector3.ONE * 0.82
	add_child(w.vis)
	CityLook.tone_tree(w.vis, 0.6)
	_civilian_props(w.vis)
	for gi: Node in w.vis.find_children("*", "GeometryInstance3D", true, false):
		var g: GeometryInstance3D = gi as GeometryInstance3D
		g.visibility_range_end = 140.0
	w.lane = _rng.randf_range(-0.7, 0.7)
	w.speed = WALK_SPEED * _rng.randf_range(0.85, 1.15)
	var uids: Array[int] = _uids_of(["house"])
	if uids.is_empty():
		uids = _uids_of([])
	w.home_uid = uids[_rng.randi() % uids.size()] if not uids.is_empty() else -1
	var works: Array[int] = _uids_of(WORK_IDS)
	w.work_uid = works[_rng.randi() % works.size()] if not works.is_empty() else -1
	# Start somewhere along the road network so the town looks busy at once.
	var start: int = _rng.randi() % maxi(roads.nodes.size(), 1)
	w.pos = roads.nodes[start] if roads.nodes.size() > 0 else Vector2.ZERO
	w.vis.position = Vector3(w.pos.x, terrain.height_at(w.pos.x, w.pos.y), w.pos.y)
	_walkers.append(w)
	_choose_next(w, start)

## Townsfolk carry no arms: hide weapons/shields (guards keep sword + shield).
const ARMS: Array[String] = ["Sword", "Shield", "Axe", "Crossbow", "Knife", "Throwable", "Wand", "Staff", "Spellbook"]
const GUARD_KEEP: Array[String] = ["1H_Sword", "Round_Shield"]

func _civilian_props(vis: CharacterVisual) -> void:
	var guard: bool = vis.model_id == &"knight"
	for c: Node in vis.find_children("*", "MeshInstance3D", true, false):
		var nm: String = String(c.name)
		if guard and GUARD_KEEP.has(nm):
			continue
		for a: String in ARMS:
			if nm.contains(a):
				(c as Node3D).visible = false
				break

func _uids_of(ids: Array[String]) -> Array[int]:
	return city.call(&"uids_of", ids) as Array[int]

func _door_node(uid: int) -> int:
	return int(city.call(&"door_node", uid))

func _def_id(uid: int) -> String:
	return String(city.call(&"def_id_of", uid))

func _choose_next(w: Walker, from_node: int) -> void:
	var dest: int = -1
	if evening:
		var taverns: Array[int] = _uids_of(["tavern"])
		if not taverns.is_empty() and _rng.randf() < 0.75:
			dest = taverns[_rng.randi() % taverns.size()]
	if dest == -1:
		var roll: float = _rng.randf()
		if w.dest_uid == w.work_uid and w.home_uid >= 0:
			dest = w.home_uid
		elif roll < 0.15:
			var visits: Array[int] = _uids_of(["market", "chapel", "tavern", "keep"])
			if not visits.is_empty():
				dest = visits[_rng.randi() % visits.size()]
		if dest == -1:
			dest = w.work_uid if w.work_uid >= 0 else w.home_uid
		if dest == w.dest_uid:
			var any: Array[int] = _uids_of([])
			if not any.is_empty():
				dest = any[_rng.randi() % any.size()]
	if not (city.call(&"has_building", dest) as bool):
		dest = -1
	w.dest_uid = dest
	var target_node: int = _door_node(dest) if dest >= 0 else _rng.randi() % maxi(roads.nodes.size(), 1)
	if from_node < 0:
		from_node = roads.nearest_node(w.pos)
	w.path = roads.find_path(from_node, target_node)
	if w.path.is_empty():
		w.path = PackedVector2Array([w.pos, roads.nodes[target_node] if target_node >= 0 else w.pos])
	w.idx = 0
	w.state = S.WALK
	w.vis.visible = true
	w.vis.play(&"walk")
	w.vis.set_speed_scale(w.speed / WALK_SPEED)

func _process(delta: float) -> void:
	for w: Walker in _walkers:
		match w.state:
			S.WALK:
				_step_walk(w, delta)
			S.WORK, S.IDLE, S.GATHER:
				w.timer -= delta
				w.face = lerp_angle(w.face, w.face_target, 1.0 - exp(-delta * 6.0))
				w.vis.rotation.y = w.face + PI
				if w.state == S.GATHER and _rng.randf() < delta * 0.05:
					w.vis.play_once(&"cheer")
				if w.timer <= 0.0 or (w.state == S.GATHER and not evening):
					_choose_next(w, roads.nearest_node(w.pos))
			S.INSIDE:
				w.timer -= delta
				if w.timer <= 0.0:
					_choose_next(w, roads.nearest_node(w.pos))

func _step_walk(w: Walker, delta: float) -> void:
	if w.idx >= w.path.size():
		_arrive(w)
		return
	var target: Vector2 = w.path[w.idx]
	# Offset each walker into its own "lane" so crowds don't overlap.
	var seg_dir: Vector2 = (target - w.pos)
	var dist: float = seg_dir.length()
	if dist > 0.001:
		seg_dir /= dist
	var lane_off: Vector2 = seg_dir.orthogonal() * w.lane if w.idx < w.path.size() - 1 else Vector2.ZERO
	var goal: Vector2 = target + lane_off
	var to_goal: Vector2 = goal - w.pos
	var step: float = w.speed * delta
	if to_goal.length() <= step + 0.05:
		w.pos = goal
		w.idx += 1
	else:
		w.pos += to_goal.normalized() * step
		w.face_target = atan2(to_goal.x, to_goal.y)
	w.face = lerp_angle(w.face, w.face_target, 1.0 - exp(-delta * 8.0))
	w.vis.position = Vector3(w.pos.x, terrain.height_at(w.pos.x, w.pos.y), w.pos.y)
	# CharacterVisual's model is turned to face -Z; rotate the rig so that
	# our facing angle (atan2(x, z) = +Z forward) matches.
	w.vis.rotation.y = w.face + PI

func _arrive(w: Walker) -> void:
	var did: String = _def_id(w.dest_uid) if w.dest_uid >= 0 else ""
	if did == "":
		_set_idle(w, _rng.randf_range(2.0, 5.0))
		return
	var info: Dictionary = city.call(&"building_info", w.dest_uid) as Dictionary
	var c: Vector2 = info.get("c", w.pos)
	if evening and did == "tavern":
		var a: float = _rng.randf() * TAU
		var spot: Vector2 = w.pos + Vector2(cos(a), sin(a)) * _rng.randf_range(1.2, 3.2)
		w.pos = spot
		w.vis.position = Vector3(spot.x, terrain.height_at(spot.x, spot.y), spot.y)
		w.state = S.GATHER
		w.timer = _rng.randf_range(12.0, 25.0)
		var to_c: Vector2 = c - spot
		w.face_target = atan2(to_c.x, to_c.y)
		w.vis.play(&"idle")
		return
	if FIELD_IDS.has(did) or (WORK_IDS.has(did) and w.dest_uid == w.work_uid):
		if did == "farm":
			# Work out in the field itself.
			var fp: Vector2 = info.get("fp", Vector2(4, 4))
			var rot: float = float(info.get("rot", 0.0))
			var ax: Vector2 = Vector2(cos(rot), -sin(rot))
			var az: Vector2 = Vector2(sin(rot), cos(rot))
			w.pos = c + ax * _rng.randf_range(-0.35, 0.35) * fp.x + az * _rng.randf_range(-0.35, 0.35) * fp.y
			w.vis.position = Vector3(w.pos.x, terrain.height_at(w.pos.x, w.pos.y), w.pos.y)
		w.state = S.WORK
		w.timer = _rng.randf_range(5.0, 11.0)
		var tc: Vector2 = c - w.pos
		w.face_target = atan2(tc.x, tc.y)
		w.vis.play_once(&"work")
		return
	if did == "house":
		w.state = S.INSIDE
		w.timer = _rng.randf_range(4.0, 10.0)
		w.vis.visible = false
		return
	_set_idle(w, _rng.randf_range(3.0, 7.0))

func _set_idle(w: Walker, t: float) -> void:
	w.state = S.IDLE
	w.timer = t
	w.vis.play(&"idle")
	w.face_target = w.face

## A building disappeared: walkers heading there re-plan.
func building_removed(uid: int) -> void:
	for w: Walker in _walkers:
		if w.home_uid == uid:
			w.home_uid = -1
		if w.work_uid == uid:
			w.work_uid = -1
		if w.dest_uid == uid:
			_choose_next(w, roads.nearest_node(w.pos))

## New building: some idle walkers adopt it as home or work.
func building_added(uid: int) -> void:
	var did: String = _def_id(uid)
	for w: Walker in _walkers:
		if did == "house" and (w.home_uid < 0 or _rng.randf() < 0.2):
			w.home_uid = uid
		elif WORK_IDS.has(did) and (w.work_uid < 0 or _rng.randf() < 0.25):
			w.work_uid = uid
