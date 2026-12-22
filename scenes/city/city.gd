extends Node3D
## THE LIVING ROYAL CAPITAL. Tropico-style city building around the keep.
##
## Reads/mutates campaign state only through Game.* and redraws on EventBus.
## When Game has no campaign and no buildings (e.g. this scene is run on its
## own, or Simulation is not integrated yet), it runs a local SANDBOX: defs
## come from data/buildings.json (or CityDevBuildingDefs) and placements and
## resources are tracked here.
##
## Buildings are the approved MegaKit / Village prefabs at real-world scale,
## drawn through CityBatch MultiMeshes. Streets are never built by hand: every
## building is joined to the network from its door by an auto-routed lane that
## wears from dirt to gravel to cobble as townsfolk use it (CityRoads).
##
## Controls (DualSense):
##   Left stick pan · Right stick orbit/pitch · R2/L2 zoom
##   Triangle build mode (or rebuild the selected home) · D-pad ◄ ► choose building
##   L1/R1 rotate · Square / L3 Grid Snap ↔ Free-form · Cross place (hold + move: walls)
##   Circle cancel · Cross on a building: info, then Square: demolish
##   D-pad ▲ Edicts · ◄ Council · ► Docket · Options pause · Create/Touchpad realm map

signal build_mode_changed(active: bool)
signal building_spawned(uid: int)

const BUILD_ORDER: Array[String] = ["hovel", "house", "townhouse", "farm", "lumber_mill", "quarry", "smithy", "market", "tavern", "chapel", "barracks", "dungeon", "wall"]
const DAY_LENGTH: float = 300.0   ## seconds for a full day/evening light cycle
const YARD_REACH: float = 22.0

## 0..1 time of day at start (0.25 ≈ late morning, 0.8 ≈ golden evening).
@export var day_phase: float = 0.3
@export var day_cycle: bool = true
## Sandbox only: buildable radius (a campaign uses Game.get_buildable_radius()).
@export var sandbox_radius: float = 0.0
@export var sandbox_plan: int = 0   ## CityPlanner.EARLY / MID
## Sandbox only: {count, people, severity} squatters (a campaign uses Game.get_shanties()).
var sandbox_shanties: Dictionary = {}

var terrain: CityTerrain
var roads: CityRoads
var road_mesh: CityRoadMesh
var nature: CityNature
var batch: CityBatch
var props: CityBatch
var shanties: CityShanties
var cam: CityCamera
var builder: CityBuilder
var citizens: CityCitizens
var animals: CityAnimals
var hud: CityHud
var world_env: WorldEnvironment
var sun: DirectionalLight3D

var defs: Dictionary = {}          ## id -> def
var build_ids: Array[String] = []
var sandbox: bool = false
var buildings: Dictionary = {}     ## uid -> {uid, def_id, pos, rot_y, node, door}

var _sb_resources: Dictionary = {}
var _sb_next_uid: int = 1
var _build_index: int = 0
var _selected_uid: int = -1
var _confirming: bool = false
var _buildings_root: Node3D
var _ring: MeshInstance3D
var _ring_mat: ShaderMaterial
var _ring_radius: float = -1.0
var _hover_mesh: MeshInstance3D
var _hover_mat: ShaderMaterial
var _hover_uid: int = -2
var _ring_check_t: float = 0.0
var _pop_check_t: float = 0.0
var _pending_removals: Dictionary = {}
var _yards_dirty: Dictionary = {}   # uid -> true
var _base_sun: Color = Color(1.0, 0.93, 0.84)
var _base_energy: float = 1.75
var _base_ambient: float = 0.62
var _base_fog: Color = Color(0.66, 0.66, 0.64)

func _ready() -> void:
	Trace.mark("city: _ready begin")
	_load_defs()
	sandbox = not Game.has_campaign() and Game.get_buildings().is_empty()
	if sandbox:
		_sb_resources = {&"gold": 1500.0, &"food": 620.0, &"lumber": 420.0, &"stone": 300.0, &"iron": 45.0, &"manpower": 120.0, &"fun": 55.0, &"order": 64.0}

	terrain = CityTerrain.new()
	terrain.name = "Terrain"
	add_child(terrain)
	Trace.mark("city: add_child(terrain)")
	terrain.build()
	Trace.mark("city: terrain.build()")
	# The keep's mound and the market square are levelled before anything else.
	terrain.flatten_rect(Vector2.ZERO, Vector2(16, 16), 0.0, terrain.pad_height(Vector2.ZERO, Vector2(16, 16), 0.0), 1.2, 4.0)
	terrain.flatten_rect(CityRoads.PLAZA.get_center(), CityRoads.PLAZA.size, 0.0, terrain.pad_height(CityRoads.PLAZA.get_center(), CityRoads.PLAZA.size, 0.0), 1.0, 5.0)
	roads = CityRoads.new()
	roads.generate(terrain)
	Trace.mark("city: roads.generate(terrain)")
	for i: int in roads.nodes.size():
		for j: int in roads.adj[i]:
			if j > i:
				terrain.paint_segment(roads.nodes[i], roads.nodes[j], roads.edge_width(i, j) + 1.6, 0, 0.5)
	terrain.paint_rect(CityRoads.PLAZA.get_center(), CityRoads.PLAZA.size + Vector2(2.5, 2.5), 0.0, 0, 0.7)
	terrain.commit_mask()

	_build_environment()

	nature = CityNature.new()
	nature.name = "Nature"
	nature.terrain = terrain
	nature.roads = roads
	nature.town_radius = buildable_radius()
	add_child(nature)
	Trace.mark("city: add_child(nature)")
	nature.build()
	Trace.mark("city: nature.build()")

	road_mesh = CityRoadMesh.new()
	road_mesh.name = "Roads"
	add_child(road_mesh)
	Trace.mark("city: add_child(road_mesh)")
	road_mesh.setup(roads, terrain)
	Trace.mark("city: road_mesh.setup(roads, terrain)")

	batch = CityBatch.new()
	batch.name = "BuildingBatch"
	add_child(batch)
	Trace.mark("city: add_child(batch)")
	props = CityBatch.new()
	props.name = "PropBatch"
	props.visibility_end = 140.0
	add_child(props)
	Trace.mark("city: add_child(props)")
	props.set_entry(&"market_square", CityDressing.market_square(terrain), Transform3D.IDENTITY)
	for it: Dictionary in nature.fringe:
		props.set_entry(StringName(String(it["key"])), it["pieces"] as Array[Dictionary], Transform3D.IDENTITY)

	cam = CityCamera.new()
	cam.name = "CameraRig"
	cam.terrain = terrain
	add_child(cam)
	Trace.mark("city: add_child(cam)")
	cam.bounds_radius = buildable_radius() + 30.0
	cam.frame(Vector3(0, terrain.height_at(0, 14), 14.0), 60.0, deg_to_rad(20.0), deg_to_rad(42.0))

	_buildings_root = Node3D.new()
	_buildings_root.name = "Buildings"
	add_child(_buildings_root)
	Trace.mark("city: add_child(_buildings_root)")
	_build_ring()
	_build_hover()

	builder = CityBuilder.new()
	builder.name = "Builder"
	builder.city = self
	builder.terrain = terrain
	builder.roads = roads
	builder.road_mesh = road_mesh
	builder.cam = cam
	add_child(builder)
	Trace.mark("city: add_child(builder)")
	builder.state_changed.connect(_on_builder_state)

	shanties = CityShanties.new()
	shanties.name = "Shanties"
	shanties.city = self
	shanties.terrain = terrain
	shanties.roads = roads
	add_child(shanties)
	Trace.mark("city: add_child(shanties)")

	citizens = CityCitizens.new()
	citizens.name = "Citizens"
	citizens.city = self
	citizens.terrain = terrain
	citizens.roads = roads
	add_child(citizens)
	Trace.mark("city: add_child(citizens)")

	animals = CityAnimals.new()
	animals.name = "Animals"
	animals.city = self
	animals.terrain = terrain
	animals.roads = roads
	animals.citizens = citizens
	animals.nature = nature
	add_child(animals)
	Trace.mark("city: add_child(animals)")

	hud = CityHud.new()
	hud.name = "Hud"
	add_child(hud)
	Trace.mark("city: add_child(hud)")

	if sandbox:
		_sb_place("keep", Vector3.ZERO, 0.0, false)
		CityPlanner.seed_town(self, sandbox_plan)
		citizens.prewarm_wear(80 if sandbox_plan == CityPlanner.EARLY else 900)
	else:
		var list: Array[Dictionary] = Game.get_buildings()
		list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["uid"]) < int(b["uid"]))
		for b: Dictionary in list:
			_spawn(int(b["uid"]), String(b["def_id"]), b["pos"] as Vector3, float(b["rot_y"]), false)
		# Streets carry the wear of the months already lived here.
		citizens.prewarm_wear(int(clampf(float(Game.get_day()) / 30.0, 1.0, 36.0) * 40.0))
	_flush_world()
	refresh_shanties()
	citizens.sync_population(_population_total())
	Trace.mark("city: citizens.sync_population(_population_total())")
	animals.rebuild()
	Trace.mark("city: animals.rebuild()")

	EventBus.building_placed.connect(_on_building_placed)
	EventBus.building_removed.connect(_on_building_removed)
	EventBus.resources_changed.connect(_refresh_resources)

	var house: Dictionary = Game.get_player_house()
	if house.has("land"):
		hud.set_title(String(house["land"]))
	_refresh_resources()
	_refresh_prompts()
	_apply_daylight(day_phase)

	AudioDirector.play_music(&"city")
	AudioDirector.set_ambience(&"town")
	Overlays.hint.call_deferred("first_city")
	_make_thumbnails.call_deferred()

# ================================================================== environment
## Shared Atmosphere "city" preset, tuned: warm but not orange daylight, the
## orange tile roofs held back a little by a slightly desaturated grade, no
## volumetric fog (frame cost) but height haze toward the hills.
func _build_environment() -> void:
	world_env = WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	var e: Environment = Atmosphere.make_environment(&"city")
	e.volumetric_fog_enabled = false
	e.adjustment_saturation = 0.84
	e.adjustment_contrast = 1.06
	e.tonemap_exposure = 1.02
	e.fog_density = 0.0011
	e.fog_sky_affect = 0.35
	e.fog_light_color = _base_fog
	e.fog_height = -6.0
	e.fog_height_density = 0.006
	e.fog_aerial_perspective = 0.55
	e.ambient_light_energy = _base_ambient
	e.ssao_radius = 1.0
	e.ssao_intensity = 1.5
	e.glow_intensity = 0.3
	world_env.environment = e
	add_child(world_env)
	sun = Atmosphere.make_sun(&"city")
	sun.light_color = _base_sun
	sun.light_energy = _base_energy
	sun.directional_shadow_max_distance = 150.0
	add_child(sun)

## t: 0..1 cycle. Most of the cycle is daylight; ~0.7..0.95 is an evening
## (citizens gather at the tavern).
func _apply_daylight(t: float) -> void:
	var ev: float = smoothstep(0.6, 0.76, t) * (1.0 - smoothstep(0.9, 0.99, t))
	var elev: float = lerpf(46.0, 14.0, ev)
	var az: float = lerpf(-36.0, -66.0, t)
	sun.rotation_degrees = Vector3(-elev, az, 0.0)
	sun.light_color = _base_sun.lerp(Color(1.0, 0.76, 0.56), ev)
	sun.light_energy = lerpf(_base_energy, 1.3, ev)
	var e: Environment = world_env.environment
	e.fog_light_color = _base_fog.lerp(Color(0.72, 0.6, 0.5), ev)
	e.ambient_light_energy = lerpf(_base_ambient, 0.48, ev)
	if citizens != null:
		var was: bool = citizens.evening
		citizens.evening = ev > 0.5
		if was != citizens.evening and citizens.evening:
			Overlays.toast("Evening falls. The tavern fills.", &"info")

func _process(delta: float) -> void:
	Trace.tick("city proc")
	if day_cycle:
		day_phase = fposmod(day_phase + delta / DAY_LENGTH, 1.0)
		_apply_daylight(day_phase)
	_ring_check_t -= delta
	if _ring_check_t <= 0.0:
		_ring_check_t = 1.0
		if absf(buildable_radius() - _ring_radius) > 0.1:
			_build_ring()
	var pulse: float = 0.55 + 0.15 * sin(Time.get_ticks_msec() * 0.003)
	_ring_mat.set_shader_parameter(&"strength", pulse if builder.active else 0.16)
	if not builder.active and not _confirming:
		_update_hover()
	_pop_check_t -= delta
	if _pop_check_t <= 0.0:
		_pop_check_t = 4.0
		citizens.sync_population(_population_total())
		refresh_shanties()
	_flush_world()

## Applies batched terrain, yard and street changes once per frame.
func _flush_world() -> void:
	if not _yards_dirty.is_empty():
		for uid: int in _yards_dirty:
			_rebuild_yard(uid)
		_yards_dirty.clear()
	terrain.commit_mask()
	road_mesh.refresh()

# ================================================================== data / game facade
func _load_defs() -> void:
	var list: Array[Dictionary] = Game.get_building_defs()
	if list.is_empty():
		list = CityDevBuildingDefs.defs()
	defs.clear()
	for d: Dictionary in list:
		defs[String(d.get("id", ""))] = d
	build_ids.clear()
	for id: String in BUILD_ORDER:
		if defs.has(id):
			build_ids.append(id)
	for id: String in defs:
		if not build_ids.has(id) and id != "keep":
			build_ids.append(id)

func get_def(id: String) -> Dictionary:
	return defs.get(id, {}) as Dictionary

func buildable_radius() -> float:
	if sandbox and sandbox_radius > 0.0:
		return sandbox_radius
	return Game.get_buildable_radius()

func resources() -> Dictionary:
	return _sb_resources if sandbox else Game.get_resources()

func can_afford(cost: Dictionary) -> bool:
	if not sandbox:
		return Game.can_afford(cost)
	return missing_resource(cost) == ""

## "" if affordable, else the first missing resource's name (lower case).
func missing_resource(cost: Dictionary) -> String:
	var res: Dictionary = resources()
	for k: Variant in cost:
		var need: float = float(cost[k])
		if need <= 0.0:
			continue
		var have: float = float(res.get(StringName(str(k)), res.get(str(k), 0.0)))
		if have + 0.001 < need:
			return str(k)
	return ""

## Simulation's own placement rules (campaign only). "" = allowed.
func sim_check(def_id: String, pos: Vector3, rot_y: float) -> String:
	if sandbox or not Game.has_method(&"can_place_building"):
		return ""
	var r: Dictionary = Game.call(&"can_place_building", def_id, pos, rot_y) as Dictionary
	if bool(r.get("ok", true)):
		return ""
	return String(r.get("reason", "Not allowed here"))

func is_removable(uid: int) -> bool:
	var def: Dictionary = get_def(def_id_of(uid))
	return def_id_of(uid) != "keep" and bool(def.get("removable", true))

func _population_total() -> int:
	if not sandbox:
		return int(Game.get_population().get("total", 0))
	var total: int = 0
	for uid: int in buildings:
		total += int(get_def(String((buildings[uid] as Dictionary)["def_id"])).get("housing", 0))
	return total

## Housing overflow: {count, people, severity}.
func shanty_state() -> Dictionary:
	if sandbox:
		return sandbox_shanties if not sandbox_shanties.is_empty() else {"count": 0, "people": 0, "severity": 0.0}
	if Game.has_method(&"get_shanties"):
		return Game.call(&"get_shanties") as Dictionary
	return {"count": 0, "people": 0, "severity": 0.0}

func refresh_shanties() -> void:
	var s: Dictionary = shanty_state()
	shanties.show_state(int(s.get("count", 0)), float(s.get("severity", 0.0)))

## Build-mode placement request (from CityBuilder). Returns uid or -1.
func request_place(def_id: String, pos: Vector3, rot_y: float) -> int:
	var uid: int = -1
	if sandbox:
		uid = _sb_place(def_id, pos, rot_y, true)
	else:
		uid = Game.place_building(def_id, pos, rot_y)
		if uid > 0 and not buildings.has(uid):
			_spawn(uid, def_id, pos, rot_y, true)
	if uid > 0:
		Haptics.pulse(&"snap")
		AudioDirector.ui(&"snap")
		AudioDirector.sfx(&"build", pos, self)
		_refresh_resources()
		_refresh_build_bar()
	else:
		placement_refused("The stewards refuse: not allowed here")
	return uid

func _sb_place(def_id: String, pos: Vector3, rot_y: float, pay: bool) -> int:
	var def: Dictionary = get_def(def_id)
	if def.is_empty():
		return -1
	var cost: Dictionary = def.get("cost", {}) as Dictionary
	if pay:
		if not can_afford(cost):
			return -1
		for k: Variant in cost:
			var key: StringName = StringName(str(k))
			_sb_resources[key] = float(_sb_resources.get(key, 0.0)) - float(cost[k])
	var uid: int = _sb_next_uid
	_sb_next_uid += 1
	_spawn(uid, def_id, pos, rot_y, pay)
	if pay:
		EventBus.resources_changed.emit()
	return uid

## Outskirt gardens and paddocks give way when the town grows over them.
func _clear_fringe(c: Vector2, fp: Vector2) -> void:
	var reach: float = fp.length() * 0.5 + 1.0
	for it: Dictionary in nature.fringe:
		var key: StringName = StringName(String(it["key"]))
		if props.has_entry(key) and (it["c"] as Vector2).distance_to(c) < reach + float(it["r"]):
			props.remove(key)

func placement_refused(why: String) -> void:
	hud.flash(why, CityHud.BAD)
	Haptics.pulse(&"bad", 0.4)
	AudioDirector.ui(&"error")

# ================================================================== buildings
static func door_point(c: Vector2, fp: Vector2, rot: float, out: float) -> Vector2:
	return c + Vector2(sin(rot), cos(rot)) * (fp.y * 0.5 + out)

func _spawn(uid: int, def_id: String, pos: Vector3, rot_y: float, animate: bool) -> void:
	if buildings.has(uid):
		return
	var def: Dictionary = get_def(def_id)
	if def.is_empty():
		push_warning("City: unknown building def " + def_id)
		return
	var fp: Vector2 = CityBuildings.footprint_of(def)
	var c: Vector2 = Vector2(pos.x, pos.z)
	var h: float = _seat(uid, def_id, c, fp, rot_y)
	var xf: Transform3D = Transform3D(Basis(Vector3.UP, rot_y), Vector3(c.x, h, c.y))
	batch.set_entry(uid, CityBuildings.def_pieces(def, uid), xf)
	var node: Node3D = Node3D.new()
	node.name = "Building_%d" % uid
	node.transform = xf
	_buildings_root.add_child(node)
	_add_smoke(node, def, uid)
	# Join the street network from the door (the keep's gate already is).
	var door: int = -1
	if def_id == "keep":
		door = roads.nearest_node(door_point(c, fp, rot_y, 0.6))
	elif def_id != "wall":
		var route: Dictionary = roads.plan_route(door_point(c, fp, rot_y, 0.15), door_point(c, fp, rot_y, 1.7), -1, c, fp, rot_y)
		if bool(route.get("ok", false)):
			door = roads.build_route(route)
			var pts: PackedVector2Array = route["points"]
			for i: int in range(1, pts.size()):
				terrain.paint_segment(pts[i - 1], pts[i], CityRoads.LANE_W + 1.2, 0, 0.45)
				nature.clear_segment(pts[i - 1], pts[i], CityRoads.LANE_W + 0.8)
		else:
			door = roads.connect_point(door_point(c, fp, rot_y, 0.15))
	roads.mark_building(uid, c, fp, rot_y)
	buildings[uid] = {"uid": uid, "def_id": def_id, "pos": Vector3(c.x, h, c.y), "rot_y": rot_y, "node": node, "door": door}
	_touch_yards(c)
	if animate:
		batch.set_hidden(uid, true)
		var temp: Node3D = CityBuildings.make(def, uid)
		temp.transform = xf
		add_child(temp)
		CityBuildings.play_construct(temp, fp, func() -> void:
			if is_instance_valid(temp):
				temp.queue_free()
			batch.set_hidden(uid, false))
	if citizens != null:
		citizens.building_added(uid)
	if animals != null:
		animals.mark_dirty()
	building_spawned.emit(uid)

## Levels the pad, clears trees/grass and wears the yard. Returns pad height.
func _seat(uid: int, def_id: String, c: Vector2, fp: Vector2, rot_y: float) -> float:
	var h: float = terrain.pad_height(c, fp, rot_y)
	if def_id == "keep":
		h = terrain.height_at(0.0, 0.0)
	elif def_id == "wall":
		terrain.flatten_rect(c, fp, rot_y, h, 0.3, 1.6)
	else:
		terrain.flatten_rect(c, fp, rot_y, h, 0.9, 3.2)
	roads.version += 1   # ribbons re-drape over the new ground
	if def_id != "wall":
		_paint_apron(c, fp, rot_y, uid)
		nature.clear_rect(c, fp, rot_y, 1.8)
		_clear_fringe(c, fp)
	else:
		nature.clear_rect(c, fp, rot_y, 0.4)
	return h

func _add_smoke(node: Node3D, def: Dictionary, uid: int) -> void:
	var spot: Vector3 = CityBuildings.smoke_spot(def, uid)
	if spot == Vector3.INF:
		return
	var smoke: GPUParticles3D = CityBuildings.make_smoke()
	smoke.position = spot
	node.add_child(smoke)

## Trampled, irregular earth round a building so it sits in the ground.
func _paint_apron(c: Vector2, fp: Vector2, rot_y: float, uid: int) -> void:
	terrain.paint_rect(c, fp + Vector2(1.4, 1.4), rot_y, 0, 0.55, 1.4)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = uid * 977 + 13
	var ax: Vector2 = Vector2(cos(rot_y), -sin(rot_y))
	var az: Vector2 = Vector2(sin(rot_y), cos(rot_y))
	for i: int in 7:
		var u: float = rng.randf_range(-0.6, 0.6) * fp.x
		var v: float = rng.randf_range(-0.6, 0.6) * fp.y
		if i % 2 == 0:
			u = signf(u) * fp.x * rng.randf_range(0.45, 0.62)
		else:
			v = signf(v) * fp.y * rng.randf_range(0.45, 0.62)
		terrain.paint_disc(c + ax * u + az * v, rng.randf_range(0.7, 1.5), 0, rng.randf_range(0.3, 0.5))

## Marks yards near a change for regeneration (end of frame).
func _touch_yards(c: Vector2) -> void:
	for uid: int in buildings:
		var p: Vector3 = (buildings[uid] as Dictionary)["pos"]
		if Vector2(p.x, p.z).distance_to(c) < YARD_REACH:
			_yards_dirty[uid] = true

func _rebuild_yard(uid: int) -> void:
	var key: String = "yard_%d" % uid
	if not buildings.has(uid):
		props.remove(key)
		return
	var b: Dictionary = buildings[uid]
	var p: Vector3 = b["pos"]
	var did: String = String(b["def_id"])
	var pieces: Array[Dictionary] = CityDressing.yard(did, uid, Vector2(p.x, p.z), CityBuildings.footprint_of(get_def(did)), float(b["rot_y"]), roads, terrain, buildable_radius())
	if pieces.is_empty():
		props.remove(key)
	else:
		props.set_entry(key, pieces, Transform3D.IDENTITY)

func _despawn(uid: int) -> void:
	if not buildings.has(uid):
		return
	var b: Dictionary = buildings[uid]
	var node: Node3D = b["node"]
	var did: String = String(b["def_id"])
	var def: Dictionary = get_def(did)
	var fp: Vector2 = CityBuildings.footprint_of(def)
	var p: Vector3 = b["pos"]
	var c: Vector2 = Vector2(p.x, p.z)
	buildings.erase(uid)
	batch.remove(uid)
	props.remove("yard_%d" % uid)
	roads.unmark_building(uid, c, fp, float(b["rot_y"]))
	terrain.unlock_rect(c, fp, float(b["rot_y"]))
	_touch_yards(c)
	if is_instance_valid(node):
		var temp: Node3D = CityBuildings.make(def, uid)
		temp.transform = node.transform
		add_child(temp)
		var tw: Tween = temp.create_tween()
		tw.tween_property(temp, ^"scale", Vector3(1.05, 0.02, 1.05), 0.45).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
		tw.tween_callback(temp.queue_free)
		var dust: GPUParticles3D = CityBuildings.make_dust(fp)
		dust.position = node.position + Vector3(0, 0.3, 0)
		add_child(dust)
		dust.emitting = true
		dust.finished.connect(dust.queue_free)
		node.queue_free()
	if citizens != null:
		citizens.building_removed(uid)
	if animals != null:
		animals.mark_dirty()
	if _selected_uid == uid:
		_deselect()

## Upgrade in place: same plot, door and street; new prefab rises.
func _swap(uid: int, new_def_id: String) -> void:
	var b: Dictionary = buildings[uid]
	var old_def: Dictionary = get_def(String(b["def_id"]))
	var def: Dictionary = get_def(new_def_id)
	if def.is_empty():
		return
	var p: Vector3 = b["pos"]
	var c: Vector2 = Vector2(p.x, p.z)
	var rot: float = float(b["rot_y"])
	roads.unmark_building(uid, c, CityBuildings.footprint_of(old_def), rot)
	var fp: Vector2 = CityBuildings.footprint_of(def)
	terrain.unlock_rect(c, CityBuildings.footprint_of(old_def), rot)
	var h: float = _seat(uid, new_def_id, c, fp, rot)
	h = p.y if absf(h - p.y) < 0.4 else h
	var xf: Transform3D = Transform3D(Basis(Vector3.UP, rot), Vector3(c.x, h, c.y))
	roads.mark_building(uid, c, fp, rot)
	batch.set_entry(uid, CityBuildings.def_pieces(def, uid), xf)
	b["def_id"] = new_def_id
	b["pos"] = Vector3(c.x, h, c.y)
	var node: Node3D = b["node"]
	for ch: Node in node.get_children():
		ch.queue_free()
	node.transform = xf
	_add_smoke(node, def, uid)
	_touch_yards(c)
	batch.set_hidden(uid, true)
	var temp: Node3D = CityBuildings.make(def, uid)
	temp.transform = xf
	add_child(temp)
	CityBuildings.play_construct(temp, fp, func() -> void:
		if is_instance_valid(temp):
			temp.queue_free()
		batch.set_hidden(uid, false))
	if citizens != null:
		citizens.building_added(uid)
	if animals != null:
		animals.mark_dirty()
	if _selected_uid == uid:
		_select(uid)

## Would the plot of `uid` rebuilt as `to_id` fit where it stands? "" if so,
## else a player-facing reason. Homes share one plot size so they always fit;
## this guards any def whose footprint grows (it keeps the sim's centre).
func upgrade_blocker(uid: int, to_id: String) -> String:
	var b: Dictionary = buildings[uid]
	var old_fp: Vector2 = CityBuildings.footprint_of(get_def(String(b["def_id"])))
	var fp: Vector2 = CityBuildings.footprint_of(get_def(to_id))
	if fp.x <= old_fp.x + 0.01 and fp.y <= old_fp.y + 0.01:
		return ""
	var p: Vector3 = b["pos"]
	var c: Vector2 = Vector2(p.x, p.z)
	var rot: float = float(b["rot_y"])
	var nm: String = String(get_def(to_id).get("name", to_id)).to_lower()
	for k: Vector2 in CityBuilder.corners(c, fp, rot):
		if k.length() > buildable_radius() or terrain.is_water(k.x, k.y):
			return "No room for a %s here: it would reach past your lands." % nm
	for f: Dictionary in footprints():
		if int(f["uid"]) == uid:
			continue
		if CityBuilder.rects_overlap(c, fp - Vector2(0.2, 0.2), rot, f["c"] as Vector2, (f["fp"] as Vector2) - Vector2(0.2, 0.2), float(f["rot"])):
			return "No room for a %s here: it would crowd the %s next door." % [nm, String(f["name"]).to_lower()]
	# Its own door path may run into the bigger plot; a street may not.
	var door: Vector2 = door_point(c, old_fp, rot, 0.15)
	var hits: bool = false
	for cc: Vector2 in roads.road_cells_in(c, fp, rot):
		if cc.distance_to(door) > 2.4:
			hits = true
			break
	if hits:
		return "No room for a %s here: it would block the street." % nm
	return ""

## Rebuilds a home as the next housing tier. {ok, message}
func upgrade(uid: int) -> Dictionary:
	if not buildings.has(uid):
		return {"ok": false, "message": "No such building."}
	var did: String = def_id_of(uid)
	var to: String = String(get_def(did).get("upgrades_to", ""))
	if to == "":
		return {"ok": false, "message": "It cannot be improved further."}
	var blocked: String = upgrade_blocker(uid, to)
	if blocked != "":
		return {"ok": false, "message": blocked}
	if not sandbox:
		var r: Dictionary = Game.upgrade_building(uid)
		if bool(r.get("ok", false)) and def_id_of(uid) != to:
			# Signals normally swap it already; make sure the scene follows.
			_swap(uid, to)
		return r
	var cost: Dictionary = {}
	var nc: Dictionary = get_def(to).get("cost", {}) as Dictionary
	var oc: Dictionary = get_def(did).get("cost", {}) as Dictionary
	for k: Variant in nc:
		var diff: float = float(nc[k]) - float(oc.get(k, 0.0))
		if diff > 0.0:
			cost[k] = diff
	if not can_afford(cost):
		return {"ok": false, "message": "Not enough materials."}
	for k: Variant in cost:
		var key: StringName = StringName(str(k))
		_sb_resources[key] = float(_sb_resources.get(key, 0.0)) - float(cost[k])
	_swap(uid, to)
	EventBus.resources_changed.emit()
	return {"ok": true, "message": "Rebuilt as a %s." % String(get_def(to).get("name", to)).to_lower()}

func _on_building_placed(uid: int, def_id: String) -> void:
	if sandbox:
		return
	if buildings.has(uid):
		if _pending_removals.has(uid):
			_pending_removals.erase(uid)
			if def_id_of(uid) != def_id:
				_swap(uid, def_id)
		return
	for b: Dictionary in Game.get_buildings():
		if int(b["uid"]) == uid:
			_spawn(uid, def_id, b["pos"] as Vector3, float(b["rot_y"]), true)
			return

func _on_building_removed(uid: int) -> void:
	if sandbox or not buildings.has(uid):
		return
	# An upgrade arrives as removed + placed with the same uid: wait a frame.
	_pending_removals[uid] = true
	_finish_removals.call_deferred()

func _finish_removals() -> void:
	for uid: int in _pending_removals.keys():
		_despawn(uid)
	_pending_removals.clear()

func demolish(uid: int) -> void:
	if not buildings.has(uid):
		return
	if not sandbox:
		Game.remove_building(uid)
	_pending_removals.erase(uid)
	_despawn(uid)
	Haptics.pulse(&"confirm")
	AudioDirector.sfx(&"build", Vector3.ZERO, self)
	_refresh_resources()

## Footprints of every building, for overlap / snapping.
func footprints() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for uid: int in buildings:
		var b: Dictionary = buildings[uid]
		var def: Dictionary = get_def(String(b["def_id"]))
		var p: Vector3 = b["pos"]
		out.append({"uid": uid, "def_id": String(b["def_id"]), "name": String(def.get("name", "")), "c": Vector2(p.x, p.z), "fp": CityBuildings.footprint_of(def), "rot": float(b["rot_y"])})
	return out

func count_of(def_id: String) -> int:
	var n: int = 0
	for uid: int in buildings:
		if String((buildings[uid] as Dictionary)["def_id"]) == def_id:
			n += 1
	return n

func building_count() -> int:
	return buildings.size()

func uids_of(ids: Array[String]) -> Array[int]:
	var out: Array[int] = []
	for uid: int in buildings:
		var did: String = String((buildings[uid] as Dictionary)["def_id"])
		if did == "wall":
			continue
		if ids.is_empty() or ids.has(did):
			out.append(uid)
	return out

func has_building(uid: int) -> bool:
	return buildings.has(uid)

func door_node(uid: int) -> int:
	if not buildings.has(uid):
		return -1
	return int((buildings[uid] as Dictionary)["door"])

func def_id_of(uid: int) -> String:
	if not buildings.has(uid):
		return ""
	return String((buildings[uid] as Dictionary)["def_id"])

func building_info(uid: int) -> Dictionary:
	if not buildings.has(uid):
		return {}
	var b: Dictionary = buildings[uid]
	var p: Vector3 = b["pos"]
	return {"c": Vector2(p.x, p.z), "fp": CityBuildings.footprint_of(get_def(String(b["def_id"]))), "rot": float(b["rot_y"]), "h": p.y}

func _building_at(p: Vector2) -> int:
	var best: int = -1
	var bd: float = INF
	for f: Dictionary in footprints():
		var c: Vector2 = f["c"]
		var fp: Vector2 = f["fp"]
		var rot: float = f["rot"]
		var d: Vector2 = p - c
		var lx: float = absf(d.dot(Vector2(cos(rot), -sin(rot))))
		var lz: float = absf(d.dot(Vector2(sin(rot), cos(rot))))
		var out: float = maxf(lx - fp.x * 0.5, lz - fp.y * 0.5)
		if out < 1.0 and out < bd:
			bd = out
			best = int(f["uid"])
	return best

# ================================================================== boundary ring / hover
func _build_ring() -> void:
	_ring_radius = buildable_radius()
	if _ring == null:
		_ring = MeshInstance3D.new()
		_ring.name = "BuildableRing"
		_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_ring_mat = ShaderMaterial.new()
		_ring_mat.shader = load("res://scenes/city/ring.gdshader") as Shader
		_ring.material_override = _ring_mat
		add_child(_ring)
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	var segs: int = 360
	var w: float = 0.22
	for i: int in segs + 1:
		var a: float = TAU * float(i) / float(segs)
		var d: Vector2 = Vector2(cos(a), sin(a))
		for side: int in 2:
			var r: float = _ring_radius + (w if side == 1 else -w)
			var p: Vector2 = d * r
			st.set_uv(Vector2(float(i) / float(segs), float(side)))
			st.add_vertex(Vector3(p.x, terrain.height_at(p.x, p.y) + 0.12, p.y))
	_ring.mesh = st.commit()
	cam.bounds_radius = _ring_radius + 30.0

func _build_hover() -> void:
	_hover_mat = ShaderMaterial.new()
	_hover_mat.shader = load("res://scenes/city/footprint.gdshader") as Shader
	_hover_mat.set_shader_parameter(&"show_grid", 0.0)
	_hover_mesh = MeshInstance3D.new()
	_hover_mesh.name = "Hover"
	_hover_mesh.material_override = _hover_mat
	_hover_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_hover_mesh.visible = false
	add_child(_hover_mesh)

func _update_hover() -> void:
	var c: Vector3 = cam.cursor()
	var uid: int = _selected_uid if _selected_uid >= 0 else _building_at(Vector2(c.x, c.z))
	if uid == _hover_uid:
		return
	_hover_uid = uid
	if uid < 0 or not buildings.has(uid):
		_hover_mesh.visible = false
		return
	var info: Dictionary = building_info(uid)
	var fp: Vector2 = (info["fp"] as Vector2) + Vector2(1.0, 1.0)
	_hover_mat.set_shader_parameter(&"size", fp)
	_hover_mat.set_shader_parameter(&"color", Color(0.9, 0.66, 0.3) if uid == _selected_uid else Color(0.42, 0.34, 0.2))
	_hover_mesh.mesh = builder.drape_rect(info["c"] as Vector2, fp, float(info["rot"]))
	_hover_mesh.visible = true

# ================================================================== input
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		return
	if Overlays.is_open():
		return
	if event.is_action_pressed(&"menu"):
		Overlays.open(&"pause")
		_handled()
		return
	if event.is_action_pressed(&"map"):
		_handled()
		exit_to_realm()
		return
	if _confirming:
		if event.is_action_pressed(&"confirm"):
			var uid: int = _selected_uid
			_close_confirm()
			demolish(uid)
			_handled()
		elif event.is_action_pressed(&"back"):
			_close_confirm()
			AudioDirector.ui(&"back")
			_handled()
		return
	if builder.active:
		_build_input(event)
	else:
		_view_input(event)

func _handled() -> void:
	get_viewport().set_input_as_handled()

func _build_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"confirm"):
		builder.press_confirm()
		_handled()
	elif event.is_action_released(&"confirm"):
		builder.release_confirm()
		_handled()
	elif event.is_action_pressed(&"back") or event.is_action_pressed(&"action_triangle"):
		exit_build_mode()
		AudioDirector.ui(&"back")
		_handled()
	elif event.is_action_pressed(&"action_square") or event.is_action_pressed(&"stick_l3"):
		builder.toggle_snap()
		AudioDirector.ui(&"page")
		Haptics.pulse(&"tick")
		_handled()
	elif event.is_action_pressed(&"dpad_left"):
		cycle_building(-1)
		_handled()
	elif event.is_action_pressed(&"dpad_right"):
		cycle_building(1)
		_handled()
	elif event.is_action_pressed(&"tab_prev"):
		builder.rotate_tap(-1)
		_handled()
	elif event.is_action_pressed(&"tab_next"):
		builder.rotate_tap(1)
		_handled()
	elif event.is_action_released(&"tab_prev"):
		builder.rotate_release(-1)
	elif event.is_action_released(&"tab_next"):
		builder.rotate_release(1)

func _upgrade_target(uid: int) -> String:
	return String(get_def(def_id_of(uid)).get("upgrades_to", "")) if uid >= 0 else ""

func _view_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"action_triangle"):
		if _selected_uid >= 0 and _upgrade_target(_selected_uid) != "":
			var r: Dictionary = upgrade(_selected_uid)
			if bool(r.get("ok", false)):
				hud.flash(String(r.get("message", "")), CityHud.GOOD)
				Haptics.pulse(&"snap")
				AudioDirector.sfx(&"build", Vector3.ZERO, self)
			else:
				placement_refused(String(r.get("message", "Not now")))
			_handled()
			return
		_deselect()
		enter_build_mode()
		_handled()
	elif event.is_action_pressed(&"confirm"):
		var c: Vector3 = cam.cursor()
		var uid: int = _building_at(Vector2(c.x, c.z))
		if uid >= 0:
			_select(uid)
		else:
			_deselect()
		_handled()
	elif event.is_action_pressed(&"back"):
		if _selected_uid >= 0:
			_deselect()
			AudioDirector.ui(&"back")
			_handled()
	elif event.is_action_pressed(&"action_square") and _selected_uid >= 0:
		if not is_removable(_selected_uid):
			placement_refused("The keep cannot be torn down")
		else:
			_confirming = true
			hud.show_confirm("Demolish the %s?" % String(get_def(def_id_of(_selected_uid)).get("name", "building")))
			AudioDirector.ui(&"move")
			_refresh_prompts()
		_handled()
	elif event.is_action_pressed(&"dpad_up"):
		Overlays.open(&"edicts")
		_handled()
	elif event.is_action_pressed(&"dpad_left"):
		Overlays.open(&"council")
		_handled()
	elif event.is_action_pressed(&"dpad_right"):
		Overlays.open(&"docket")
		_handled()

func exit_to_realm() -> void:
	if ResourceLoader.exists(String(SceneRouter.SCENES[&"realm"])):
		SceneRouter.exit_city()
	else:
		hud.flash("The realm map is not available yet")

# ================================================================== modes
func enter_build_mode(def_id: String = "") -> void:
	if build_ids.is_empty():
		return
	if def_id != "" and build_ids.has(def_id):
		_build_index = build_ids.find(def_id)
	builder.enter(build_ids[_build_index])
	hud.show_build_bar(true)
	hud.show_reticle(false)
	_hover_mesh.visible = false
	_hover_uid = -2
	_refresh_build_bar()
	_refresh_prompts()
	AudioDirector.ui(&"confirm")
	Overlays.hint("build_snap")
	build_mode_changed.emit(true)
	EventBus.player_action.emit(&"build_mode", "on")

func exit_build_mode() -> void:
	builder.exit()
	hud.show_build_bar(false)
	hud.show_reticle(true)
	_refresh_prompts()
	build_mode_changed.emit(false)
	EventBus.player_action.emit(&"build_mode", "off")

func cycle_building(dir: int) -> void:
	_build_index = posmod(_build_index + dir, build_ids.size())
	builder.set_def(build_ids[_build_index])
	AudioDirector.ui(&"move")
	Haptics.pulse(&"tick")
	_refresh_build_bar()

func _select(uid: int) -> void:
	_selected_uid = uid
	_hover_uid = -2
	var did: String = def_id_of(uid)
	var def: Dictionary = get_def(did)
	var lines: Array[String] = [String(def.get("desc", ""))]
	var workers: int = int(def.get("workers", 0))
	var housing: int = int(def.get("housing", 0))
	if workers > 0:
		lines.append("Workers: %d" % workers)
	if housing > 0:
		lines.append("Houses: %d people" % housing)
	var out: Array[String] = []
	var prod: Dictionary = def.get("produces", {}) as Dictionary
	for k: Variant in prod:
		out.append("+%s %s" % [str(snappedf(float(prod[k]), 0.1)), str(k).capitalize()])
	if not out.is_empty():
		lines.append("Output: " + ", ".join(out) + " / month")
	var up: Array[String] = []
	var upkeep: Dictionary = def.get("upkeep", {}) as Dictionary
	for k: Variant in upkeep:
		up.append("%s %s" % [str(snappedf(float(upkeep[k]), 0.1)), str(k).capitalize()])
	if not up.is_empty():
		lines.append("Upkeep: " + ", ".join(up))
	var to: String = _upgrade_target(uid)
	var label: String = ""
	if to != "" and upgrade_blocker(uid, to) == "":
		label = "Rebuild as %s" % String(get_def(to).get("name", to))
	elif to != "":
		lines.append(upgrade_blocker(uid, to))
	hud.show_info(String(def.get("name", did)), "\n".join(lines), is_removable(uid), label)
	AudioDirector.ui(&"confirm")
	Haptics.pulse(&"tick")
	_refresh_prompts()

func _deselect() -> void:
	if _selected_uid < 0 and not hud.info_visible():
		return
	_selected_uid = -1
	_hover_uid = -2
	hud.hide_info()
	_refresh_prompts()

func _close_confirm() -> void:
	_confirming = false
	hud.hide_confirm()
	_refresh_prompts()

# ================================================================== HUD sync
func _refresh_resources() -> void:
	hud.set_resources(resources())
	if builder != null and builder.active:
		_refresh_build_bar()

func _refresh_build_bar() -> void:
	if not builder.active:
		return
	var afford: Dictionary = {}
	var res: Dictionary = resources()
	for id: String in build_ids:
		var ok: Dictionary = {}
		var cost: Dictionary = get_def(id).get("cost", {}) as Dictionary
		for k: Variant in cost:
			var have: float = float(res.get(StringName(str(k)), res.get(str(k), 0.0)))
			ok[str(k)] = have + 0.001 >= float(cost[k])
		afford[id] = ok
	hud.set_build_bar(build_ids, defs, _build_index, afford)
	hud.set_mode_badge(builder.snap)
	hud.set_reason(builder.reason)

func _on_builder_state() -> void:
	if builder.active:
		hud.set_mode_badge(builder.snap)
		hud.set_reason(builder.reason)
		_refresh_prompts()

func _refresh_prompts() -> void:
	var p: Array = []
	if _confirming:
		p = [[&"cross", "Demolish"], [&"circle", "Keep it"]]
	elif builder != null and builder.active:
		p.append([&"cross", "Hold: lay wall" if builder.is_wall() else "Place"])
		p.append([&"circle", "Cancel"])
		p.append([&"square", "Free-form" if builder.snap else "Grid Snap"])
		p.append([&"dpad_lr", "Building"])
		p.append([&"l1", ""])
		p.append([&"r1", "Rotate"])
	else:
		if _selected_uid >= 0:
			p.append([&"circle", "Close"])
			if _upgrade_target(_selected_uid) != "":
				p.append([&"triangle", "Rebuild"])
			else:
				p.append([&"triangle", "Build"])
		else:
			p.append([&"cross", "Inspect"])
			p.append([&"triangle", "Build"])
		p.append([&"dpad_up", "Edicts"])
		p.append([&"dpad_left", "Council"])
		p.append([&"dpad_right", "Docket"])
		p.append([&"options", "Menu"])
		p.append([&"create", "Back to Realm"])
	if hud != null:
		hud.set_prompts(p)

# ================================================================== thumbnails
## Renders each building model once into a small texture for the build cards.
func _make_thumbnails() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var vp: SubViewport = SubViewport.new()
	vp.size = Vector2i(320, 208)
	vp.own_world_3d = true
	vp.transparent_bg = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(vp)
	var stage: Node3D = Node3D.new()
	vp.add_child(stage)
	var light: DirectionalLight3D = DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-40, -35, 0)
	light.light_energy = 1.5
	light.light_color = Color(1.0, 0.95, 0.88)
	stage.add_child(light)
	var we: WorldEnvironment = WorldEnvironment.new()
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.62, 0.62, 0.66)
	env.ambient_light_energy = 0.8
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.adjustment_enabled = true
	env.adjustment_saturation = 0.85
	we.environment = env
	stage.add_child(we)
	var c3: Camera3D = Camera3D.new()
	c3.fov = 32.0
	stage.add_child(c3)
	for id: String in build_ids:
		if not is_instance_valid(vp):
			return
		var def: Dictionary = get_def(id)
		var b: Node3D = CityBuildings.make(def, 1)
		b.rotation.y = deg_to_rad(-30.0)
		stage.add_child(b)
		var fp: Vector2 = CityBuildings.footprint_of(def)
		var h: float = float(b.get_meta(&"height", 3.0))
		var ext: float = maxf(maxf(fp.x, fp.y), h * 1.1)
		var target: Vector3 = Vector3(0, h * 0.42, 0)
		c3.look_at_from_position(target + Vector3(0, ext * 0.75, ext * 1.75), target, Vector3.UP)
		vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		if not is_instance_valid(vp):
			return
		var img: Image = vp.get_texture().get_image()
		if img != null and not img.is_empty():
			hud.set_thumbnail(id, ImageTexture.create_from_image(img))
		b.queue_free()
		await get_tree().process_frame
	vp.queue_free()
