class_name CityCitizens
extends Node3D
## The living town: a pool of MRPG townsfolk (peasant men and women, smiths)
## who walk the street graph between their homes and workplaces, keeping to
## the right of the lane, work at their trade outside the workshop door,
## browse the market square, and gather at the tavern in the evening. Every
## segment walked wears the street (CityRoads.add_wear): dirt -> gravel ->
## cobble where the town actually walks.
##
## Cost control: at most MAX_WALKERS (80) bodies; animation players and
## skeletons run in manual mode and advance every 1/2/4 frames by camera
## distance, and walkers beyond HIDE_DIST are hidden (they keep walking, so
## wear and timing stay honest). No physics; heights come from the terrain.

const MAX_WALKERS: int = 80
const MIN_WALKERS: int = 12
const WALK_SPEED: float = 1.3
const SHADOW_DIST: float = 45.0
const HIDE_DIST: float = 135.0
const HOMES: Array[String] = ["hovel", "house", "townhouse"]
const WORK_IDS: Array[String] = ["farm", "lumber_mill", "quarry", "smithy", "market", "barracks", "keep", "tavern", "chapel", "dungeon"]
const VISIT_IDS: Array[String] = ["market", "chapel", "tavern", "keep"]
## Homespun cloth: undyed wool, madder, woad, walnut, weld, moss, russet.
const CLOTH: Array[Color] = [
	Color(0.62, 0.52, 0.40), Color(0.55, 0.30, 0.22), Color(0.36, 0.42, 0.50),
	Color(0.42, 0.33, 0.24), Color(0.60, 0.54, 0.30), Color(0.40, 0.44, 0.30),
	Color(0.52, 0.38, 0.26), Color(0.48, 0.46, 0.42),
]
const LEATHER: Array[Color] = [Color(0.36, 0.27, 0.20), Color(0.28, 0.22, 0.17), Color(0.44, 0.33, 0.24)]
const PERSONAL_SPACE: float = 0.85   ## metres two townsfolk keep between them
static var _cloth_mats: Dictionary = {}   # "src id|colour idx" -> material

enum S { WALK, WORK, INSIDE, IDLE, GATHER }

class Walker:
	extends RefCounted
	var vis: CharacterVisual
	var ap: AnimationPlayer
	var sk: Skeleton3D
	var anim_acc: float = 0.0
	var path: PackedInt32Array = PackedInt32Array()
	var idx: int = 0
	var state: int = 0
	var timer: float = 0.0
	var dest_uid: int = -1
	var home_uid: int = -1
	var work_uid: int = -1
	var lane: float = 0.7
	var speed: float = 1.3
	var pos: Vector2 = Vector2.ZERO
	var face: float = 0.0
	var face_target: float = 0.0
	var stand: Vector2 = Vector2.ZERO
	var smith: bool = false
	var id: int = 0
	var geo: Array[GeometryInstance3D] = []
	var shadow: bool = true

var city: Node
var terrain: CityTerrain
var roads: CityRoads
var evening: bool = false

var _walkers: Array[Walker] = []
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _frame: int = 0
var _next_id: int = 0
var _cam: Camera3D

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

## Read-only view of one walker for companions (dogs, herded geese):
## {pos: Vector2, face: float, walking: bool, visible: bool, market: bool}.
func walker_info(i: int) -> Dictionary:
	if i < 0 or i >= _walkers.size():
		return {}
	var w: Walker = _walkers[i]
	return {"pos": w.pos, "face": w.face, "walking": w.state == S.WALK, "visible": w.state != S.INSIDE, "market": w.dest_uid == -2 and w.state == S.WALK}

func count() -> int:
	return _walkers.size()

func visible_count() -> int:
	var n: int = 0
	for w: Walker in _walkers:
		if w.vis.visible:
			n += 1
	return n

func _spawn() -> void:
	var w: Walker = Walker.new()
	w.id = _next_id
	_next_id += 1
	var works: Array[int] = _uids_of(WORK_IDS)
	w.work_uid = works[_rng.randi() % works.size()] if not works.is_empty() else -1
	var homes: Array[int] = _uids_of(HOMES)
	w.home_uid = homes[_rng.randi() % homes.size()] if not homes.is_empty() else -1
	w.smith = _def_id(w.work_uid) == "smithy" and _rng.randf() < 0.7
	w.vis = CharacterVisual.new()
	w.vis.speed_jitter = 0.0
	if w.smith:
		w.vis.model_id = &"mrpg_smith"
	else:
		w.vis.model_id = &"mrpg_peasant_f" if _rng.randf() < 0.45 else &"mrpg_peasant"
	w.vis.scale = Vector3.ONE * _rng.randf_range(0.94, 1.04)
	add_child(w.vis)
	w.ap = w.vis.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if w.ap != null:
		w.ap.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		w.ap.advance(_rng.randf() * 1.3)
	var sks: Array[Node] = w.vis.find_children("*", "Skeleton3D", true, false)
	if not sks.is_empty():
		w.sk = sks[0] as Skeleton3D
		w.sk.modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL
	for gi: Node in w.vis.find_children("*", "GeometryInstance3D", true, false):
		(gi as GeometryInstance3D).visibility_range_end = HIDE_DIST + 10.0
		w.geo.append(gi as GeometryInstance3D)
	_dress(w.vis)
	w.lane = _rng.randf_range(0.45, 0.95)
	w.speed = WALK_SPEED * _rng.randf_range(0.85, 1.15)
	# Start somewhere along the network so the town looks busy at once.
	var start: int = roads.nearest_node(Vector2(_rng.randf_range(-30.0, 30.0), _rng.randf_range(-10.0, 45.0)))
	if start < 0:
		start = 0
	w.pos = roads.nodes[start] if roads.nodes.size() > 0 else Vector2.ZERO
	w.vis.position = Vector3(w.pos.x, terrain.height_at(w.pos.x, w.pos.y), w.pos.y)
	_walkers.append(w)
	_choose_next(w, start)
	# Spread arrivals: begin part way along the first path.
	if w.path.size() > 2:
		w.idx = _rng.randi_range(0, w.path.size() - 2)
		w.pos = roads.nodes[w.path[w.idx]]

## Varied earthy clothes. The MRPG cloth textures are pale undyed linen, so
## tunic, skirt and hair surfaces are multiplied by a dye; boots and gloves by
## a leather. Materials are shared per (surface, dye) so the count stays small.
func _dress(vis: CharacterVisual) -> void:
	var dye: int = _rng.randi() % CLOTH.size()
	var dye2: int = (dye + 1 + _rng.randi() % (CLOTH.size() - 1)) % CLOTH.size()
	var hide: int = _rng.randi() % LEATHER.size()
	for n: Node in vis.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = n as MeshInstance3D
		if mi.mesh == null:
			continue
		for i: int in mi.mesh.get_surface_count():
			var src: StandardMaterial3D = mi.get_active_material(i) as StandardMaterial3D
			if src == null:
				continue
			var nm: String = String(mi.mesh.surface_get_material(i).resource_name if mi.mesh.surface_get_material(i) != null else "").to_lower()
			var col: Color
			var idx: int
			if nm.contains("head"):
				continue
			elif nm.contains("hair"):
				idx = 100 + hide
				col = [Color(0.55, 0.42, 0.30), Color(0.35, 0.27, 0.2), Color(0.72, 0.6, 0.42)][hide]
			elif nm.contains("boots") or nm.contains("gloves"):
				idx = 50 + hide
				col = LEATHER[hide]
			elif nm.contains("skirt"):
				idx = dye2
				col = CLOTH[dye2]
			else:
				idx = dye
				col = CLOTH[dye]
			var key: String = "%d|%d" % [src.get_instance_id(), idx]
			var m: StandardMaterial3D = _cloth_mats.get(key) as StandardMaterial3D
			if m == null:
				m = src.duplicate() as StandardMaterial3D
				m.albedo_color = Color(col.r, col.g, col.b) * 1.25
				m.roughness = 0.95
				_cloth_mats[key] = m
			mi.set_surface_override_material(i, m)

## Small separation steering so townsfolk don't stand inside one another:
## walkers sidestep, standing folk shuffle apart (never into a building).
func _separate(delta: float) -> void:
	var grid: Dictionary = {}
	for w: Walker in _walkers:
		if w.state == S.INSIDE:
			continue
		var k: Vector2i = Vector2i(floori(w.pos.x), floori(w.pos.y))
		if not grid.has(k):
			grid[k] = [] as Array[Walker]
		(grid[k] as Array[Walker]).append(w)
	for w: Walker in _walkers:
		if w.state == S.INSIDE:
			continue
		var k: Vector2i = Vector2i(floori(w.pos.x), floori(w.pos.y))
		var push: Vector2 = Vector2.ZERO
		for dj: int in range(-1, 2):
			for di: int in range(-1, 2):
				var cell: Variant = grid.get(k + Vector2i(di, dj))
				if cell == null:
					continue
				for o: Walker in cell as Array[Walker]:
					if o == w:
						continue
					var d: Vector2 = w.pos - o.pos
					var l: float = d.length()
					if l >= PERSONAL_SPACE:
						continue
					if l < 0.01:
						d = Vector2(cos(float(w.id)), sin(float(w.id)))
						l = 0.01
					push += d / l * (PERSONAL_SPACE - l)
		if push == Vector2.ZERO:
			continue
		var rate: float = 2.2 if w.state == S.WALK else 1.4
		var np: Vector2 = w.pos + push.limit_length(0.5) * rate * delta
		if roads.cell_at(np) == CityRoads.Cell.BUILDING or roads.cell_at(np) == CityRoads.Cell.WATER:
			continue
		w.pos = np
		if w.state != S.WALK:
			w.vis.position = Vector3(np.x, terrain.height_at(np.x, np.y), np.y)

## A standing spot near `p` that nobody else already occupies.
func _free_spot(p: Vector2, spread: float) -> Vector2:
	var best: Vector2 = p
	for attempt: int in 8:
		var q: Vector2 = p if attempt == 0 else p + Vector2(_rng.randf_range(-spread, spread), _rng.randf_range(-spread, spread))
		if roads.cell_at(q) == CityRoads.Cell.BUILDING:
			continue
		var ok: bool = true
		for o: Walker in _walkers:
			if o.state != S.WALK and o.state != S.INSIDE and o.pos.distance_squared_to(q) < PERSONAL_SPACE * PERSONAL_SPACE * 1.4:
				ok = false
				break
		if ok:
			return q
		best = q
	return best

func _uids_of(ids: Array[String]) -> Array[int]:
	return city.call(&"uids_of", ids) as Array[int]

func _door_node(uid: int) -> int:
	return int(city.call(&"door_node", uid))

func _def_id(uid: int) -> String:
	return String(city.call(&"def_id_of", uid)) if uid >= 0 else ""

func _choose_next(w: Walker, from_node: int) -> void:
	var dest: int = -1
	if evening:
		var taverns: Array[int] = _uids_of(["tavern"])
		if not taverns.is_empty() and _rng.randf() < 0.7:
			dest = taverns[_rng.randi() % taverns.size()]
	if dest == -1:
		var roll: float = _rng.randf()
		if w.dest_uid == w.work_uid and w.home_uid >= 0 and roll < 0.6:
			dest = w.home_uid
		elif roll < 0.3:
			dest = -2   # the market square
		elif roll < 0.42:
			var visits: Array[int] = _uids_of(VISIT_IDS)
			if not visits.is_empty():
				dest = visits[_rng.randi() % visits.size()]
		if dest == -1:
			dest = w.work_uid if w.work_uid >= 0 else w.home_uid
	if dest >= 0 and not (city.call(&"has_building", dest) as bool):
		dest = -1
	w.dest_uid = dest
	var target_node: int = -1
	if dest == -2:
		var spots: Array[Vector2] = CityDressing.market_spots()
		w.stand = spots[_rng.randi() % spots.size()]
		target_node = roads.nearest_node(w.stand)
	elif dest >= 0:
		target_node = _door_node(dest)
	if target_node < 0:
		target_node = _rng.randi() % maxi(roads.nodes.size(), 1)
		if roads.adj[target_node].is_empty():
			target_node = roads.nearest_node(roads.nodes[target_node])
	if from_node < 0:
		from_node = roads.nearest_node(w.pos)
	w.path = roads.find_path_ids(from_node, target_node)
	if w.path.is_empty():
		w.path = PackedInt32Array([target_node])
	w.idx = 0
	w.state = S.WALK
	w.vis.play(&"walk")
	w.vis.set_speed_scale(w.speed / WALK_SPEED)

func _process(delta: float) -> void:
	Trace.tick("citizens proc")
	_frame += 1
	if _cam == null or not is_instance_valid(_cam):
		_cam = get_viewport().get_camera_3d()
	var cam_pos: Vector3 = _cam.global_position if _cam != null else Vector3.ZERO
	for w: Walker in _walkers:
		match w.state:
			S.WALK:
				_step_walk(w, delta)
			S.WORK, S.IDLE, S.GATHER:
				w.timer -= delta
				w.face = lerp_angle(w.face, w.face_target, 1.0 - exp(-delta * 6.0))
				w.vis.rotation.y = w.face + PI
				if w.state == S.GATHER and _rng.randf() < delta * 0.04:
					w.vis.play_once(&"cheer")
				if w.timer <= 0.0 or (w.state == S.GATHER and not evening):
					_choose_next(w, roads.nearest_node(w.pos))
			S.INSIDE:
				w.timer -= delta
				if w.timer <= 0.0:
					w.vis.visible = true
					_choose_next(w, _door_node(w.dest_uid) if w.dest_uid >= 0 else roads.nearest_node(w.pos))
		_animate(w, delta, cam_pos)
	_separate(delta)

## Distance LOD: hide far walkers, advance animation every 1/2/4 frames.
func _animate(w: Walker, delta: float, cam_pos: Vector3) -> void:
	if w.state == S.INSIDE:
		return
	var d: float = w.vis.position.distance_to(cam_pos)
	var show: bool = d < HIDE_DIST
	if w.vis.visible != show:
		w.vis.visible = show
	w.anim_acc += delta
	if not show or w.ap == null:
		return
	var stride: int = 1 if d < 28.0 else (2 if d < 55.0 else 4)
	# Only nearby townsfolk cast shadows (each skinned body is a shadow draw).
	var want_shadow: bool = d < SHADOW_DIST
	if want_shadow != w.shadow:
		w.shadow = want_shadow
		for gi: GeometryInstance3D in w.geo:
			gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if want_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var near: bool = stride < 4
	if near != w.vis.is_processing():
		w.vis.set_process(near)
	if stride == 1 or (_frame + w.id) % stride == 0:
		w.ap.advance(w.anim_acc)
		if w.sk != null:
			w.sk.advance(w.anim_acc)
		w.anim_acc = 0.0

func _step_walk(w: Walker, delta: float) -> void:
	if w.idx >= w.path.size():
		_arrive(w)
		return
	var nid: int = w.path[w.idx]
	var target: Vector2 = roads.nodes[nid]
	var last: bool = w.idx >= w.path.size() - 1
	var seg_dir: Vector2 = target - w.pos
	var dist: float = seg_dir.length()
	if dist > 0.001:
		seg_dir /= dist
	# Keep to the right of the lane so passers-by don't walk through each other.
	var half: float = roads.widths[nid] * 0.5
	var lane_off: Vector2 = Vector2(-seg_dir.y, seg_dir.x) * minf(w.lane, maxf(half - 0.35, 0.0)) if not last else Vector2.ZERO
	var goal: Vector2 = target + lane_off
	var to_goal: Vector2 = goal - w.pos
	var step: float = w.speed * delta
	if to_goal.length() <= step + 0.05:
		w.pos = goal
		if w.idx > 0:
			roads.add_wear(w.path[w.idx - 1], nid, CityRoads.WEAR_PER_PASS)
		w.idx += 1
	else:
		w.pos += to_goal.normalized() * step
		w.face_target = atan2(to_goal.x, to_goal.y)
	w.face = lerp_angle(w.face, w.face_target, 1.0 - exp(-delta * 8.0))
	w.vis.position = Vector3(w.pos.x, terrain.height_at(w.pos.x, w.pos.y), w.pos.y)
	# CharacterVisual's model is turned to face -Z; our facing angle uses +Z.
	w.vis.rotation.y = w.face + PI

func _place(w: Walker, p: Vector2) -> void:
	w.pos = p
	w.vis.position = Vector3(p.x, terrain.height_at(p.x, p.y), p.y)

func _arrive(w: Walker) -> void:
	if w.dest_uid == -2:
		# Browsing the market: stand at a stall, look about.
		_place(w, _free_spot(w.stand, 1.4))
		var to_c: Vector2 = CityRoads.PLAZA.get_center() - w.pos
		w.face_target = atan2(to_c.x, to_c.y) + _rng.randf_range(-1.2, 1.2)
		_set_idle(w, _rng.randf_range(6.0, 14.0))
		return
	var did: String = _def_id(w.dest_uid)
	if did == "":
		_set_idle(w, _rng.randf_range(2.0, 5.0))
		return
	var info: Dictionary = city.call(&"building_info", w.dest_uid) as Dictionary
	var c: Vector2 = info.get("c", w.pos)
	var fp: Vector2 = info.get("fp", Vector2(4, 4))
	var rot: float = float(info.get("rot", 0.0))
	var ax: Vector2 = Vector2(cos(rot), -sin(rot))
	var az: Vector2 = Vector2(sin(rot), cos(rot))
	if evening and did == "tavern":
		var a: float = _rng.randf() * TAU
		_place(w, _free_spot(w.pos + Vector2(cos(a), sin(a)) * _rng.randf_range(1.0, 3.0), 1.5))
		w.state = S.GATHER
		w.timer = _rng.randf_range(12.0, 25.0)
		var to_c: Vector2 = c - w.pos
		w.face_target = atan2(to_c.x, to_c.y)
		w.vis.play(&"idle")
		return
	if HOMES.has(did) and w.dest_uid == w.home_uid:
		w.state = S.INSIDE
		w.timer = _rng.randf_range(5.0, 12.0)
		w.vis.visible = false
		return
	if WORK_IDS.has(did) and w.dest_uid == w.work_uid:
		# Work along the front wall (or out in the yard), facing the job.
		var lx: float = _rng.randf_range(-0.4, 0.4) * fp.x
		var spot: Vector2 = c + ax * lx + az * (fp.y * 0.5 + 0.9)
		if did == "farm" or did == "lumber_mill" or did == "quarry":
			spot = c + ax * (fp.x * 0.5 + 1.2) * (1.0 if _rng.randf() < 0.5 else -1.0) + az * _rng.randf_range(-0.3, 0.3) * fp.y
		spot = _free_spot(spot, 1.2)
		if roads.cell_at(spot) != CityRoads.Cell.BUILDING:
			_place(w, spot)
		var tc: Vector2 = c - w.pos
		w.face_target = atan2(tc.x, tc.y) + _rng.randf_range(-0.4, 0.4)
		w.state = S.WORK
		w.timer = _rng.randf_range(7.0, 15.0)
		w.vis.play(&"work")
		return
	# A visit: loiter by the door a while.
	_place(w, _free_spot(w.pos + az * 0.9 + ax * _rng.randf_range(-1.8, 1.8), 1.5))
	w.face_target = atan2(az.x, az.y) + _rng.randf_range(-1.0, 1.0)
	_set_idle(w, _rng.randf_range(3.0, 8.0))

func _set_idle(w: Walker, t: float) -> void:
	w.state = S.IDLE
	w.timer = t
	w.vis.play(&"idle")

## A building disappeared: walkers heading there re-plan.
func building_removed(uid: int) -> void:
	for w: Walker in _walkers:
		if w.home_uid == uid:
			w.home_uid = -1
		if w.work_uid == uid:
			w.work_uid = -1
		if w.dest_uid == uid:
			w.vis.visible = true
			_choose_next(w, roads.nearest_node(w.pos))

## New building: some walkers adopt it as home or work.
func building_added(uid: int) -> void:
	var did: String = _def_id(uid)
	for w: Walker in _walkers:
		if HOMES.has(did) and (w.home_uid < 0 or _rng.randf() < 0.15):
			w.home_uid = uid
		elif WORK_IDS.has(did) and (w.work_uid < 0 or _rng.randf() < 0.2):
			w.work_uid = uid

## Fast-forwards foot traffic: `trips` home <-> work / market journeys wear
## the streets as if walked (used when the scene opens on a lived-in town).
func prewarm_wear(trips: int) -> void:
	var homes: Array[int] = _uids_of(HOMES)
	var works: Array[int] = _uids_of(WORK_IDS)
	if homes.is_empty():
		homes = _uids_of([])
	if homes.is_empty() or roads.nodes.is_empty():
		return
	var market: int = roads.nearest_node(CityRoads.PLAZA.get_center())
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 5150
	var cache: Dictionary = {}
	for t: int in trips:
		var a: int = _door_node(homes[rng.randi() % homes.size()])
		var b: int = market
		var roll: float = rng.randf()
		if roll < 0.6 and not works.is_empty():
			b = _door_node(works[rng.randi() % works.size()])
		elif roll < 0.75:
			b = _door_node(homes[rng.randi() % homes.size()])
		if a < 0 or b < 0 or a == b:
			continue
		var key: Vector2i = Vector2i(a, b)
		if not cache.has(key):
			cache[key] = roads.find_path_ids(a, b)
		roads.wear_path(cache[key] as PackedInt32Array, CityRoads.WEAR_PER_PASS * 2.0)
