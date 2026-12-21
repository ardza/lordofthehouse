extends Node3D
## THE LIVING ROYAL CAPITAL. Tropico-style city building around the keep.
##
## Reads/mutates campaign state only through Game.* and redraws on EventBus.
## When Game has no campaign and no buildings (e.g. this scene is run on its
## own, or Simulation is not integrated yet), it runs a local SANDBOX: defs
## come from CityDevBuildingDefs and placements/resources are tracked here.
##
## Controls (DualSense):
##   Left stick pan · Right stick orbit/pitch · R2/L2 zoom
##   Triangle build mode · D-pad ◄ ► choose building · L1/R1 rotate
##   Square / L3 Grid Snap ↔ Free-form · Cross place (hold + move: walls)
##   Circle cancel · Cross on a building: info, then Square: demolish
##   D-pad ▲ Edicts · ◄ Council · ► Throne Room · Options pause · Create/Touchpad realm map

signal build_mode_changed(active: bool)
signal building_spawned(uid: int)

const BUILD_ORDER: Array[String] = ["house", "farm", "lumber_mill", "quarry", "smithy", "market", "tavern", "chapel", "barracks", "dungeon", "wall"]
const DAY_LENGTH: float = 300.0   ## seconds for a full day/evening light cycle

## 0..1 time of day at start (0.25 ≈ late morning, 0.8 ≈ golden evening).
@export var day_phase: float = 0.3
@export var day_cycle: bool = true

var terrain: CityTerrain
var roads: CityRoads
var nature: CityNature
var cam: CityCamera
var builder: CityBuilder
var citizens: CityCitizens
var hud: CityHud
var world_env: WorldEnvironment
var sun: DirectionalLight3D
var _sky_mat: ProceduralSkyMaterial

var defs: Dictionary = {}          ## id -> def
var build_ids: Array[String] = []
var kit_color: String = "blue"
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

func _ready() -> void:
	_load_defs()
	sandbox = not Game.has_campaign() and Game.get_buildings().is_empty()
	if sandbox:
		_sb_resources = {&"gold": 1500.0, &"food": 620.0, &"lumber": 420.0, &"stone": 300.0, &"iron": 45.0, &"manpower": 120.0, &"fun": 55.0, &"order": 64.0}
	var colors: Dictionary = Game.get_house_colors("player")
	kit_color = CityLook.nearest_kit_color(colors.get("primary", Color(0.25, 0.4, 0.75)) as Color)
	if sandbox and not Game.has_campaign():
		kit_color = "blue"

	terrain = CityTerrain.new()
	terrain.name = "Terrain"
	add_child(terrain)
	terrain.build()
	roads = CityRoads.new()
	roads.generate(terrain)
	nature = CityNature.new()
	nature.name = "Nature"
	nature.terrain = terrain
	nature.clear_radius = maxf(buildable_radius() + 4.0, 44.0)
	add_child(nature)
	nature.build()

	_build_environment()

	cam = CityCamera.new()
	cam.name = "CameraRig"
	cam.terrain = terrain
	add_child(cam)
	cam.bounds_radius = buildable_radius() + 30.0
	cam.frame(Vector3(0, terrain.height_at(0, 0), 2.0), 48.0, deg_to_rad(20.0), deg_to_rad(42.0))

	_buildings_root = Node3D.new()
	_buildings_root.name = "Buildings"
	add_child(_buildings_root)
	_build_ring()
	_build_hover()

	builder = CityBuilder.new()
	builder.name = "Builder"
	builder.city = self
	builder.terrain = terrain
	builder.roads = roads
	builder.cam = cam
	add_child(builder)
	builder.state_changed.connect(_on_builder_state)

	citizens = CityCitizens.new()
	citizens.name = "Citizens"
	citizens.city = self
	citizens.terrain = terrain
	citizens.roads = roads
	add_child(citizens)

	hud = CityHud.new()
	hud.name = "Hud"
	add_child(hud)

	if sandbox:
		_seed_sandbox_town()
	else:
		for b: Dictionary in Game.get_buildings():
			_spawn(int(b["uid"]), String(b["def_id"]), b["pos"] as Vector3, float(b["rot_y"]), false)
	terrain.commit_mask()
	citizens.sync_population(_population_total())

	EventBus.building_placed.connect(_on_building_placed)
	EventBus.building_removed.connect(_on_building_removed)
	EventBus.resources_changed.connect(_refresh_resources)

	var house: Dictionary = Game.get_player_house()
	if house.has("name"):
		hud.set_title("Capital of %s" % String(house["name"]))
	_refresh_resources()
	_refresh_prompts()
	_apply_daylight(day_phase)

	AudioDirector.play_music(&"city")
	AudioDirector.set_ambience(&"town")
	Overlays.hint.call_deferred("first_city")
	_make_thumbnails.call_deferred()

# ================================================================== environment
## ALL lighting / environment setup lives here (a shared Atmosphere helper may
## replace this at integration).
func _build_environment() -> void:
	world_env = WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	var e: Environment = Environment.new()
	_sky_mat = ProceduralSkyMaterial.new()
	_sky_mat.sky_top_color = Color(0.30, 0.42, 0.58)
	_sky_mat.sky_horizon_color = Color(0.70, 0.69, 0.64)
	_sky_mat.ground_horizon_color = Color(0.55, 0.53, 0.48)
	_sky_mat.ground_bottom_color = Color(0.22, 0.21, 0.18)
	_sky_mat.sky_curve = 0.12
	_sky_mat.sun_angle_max = 25.0
	_sky_mat.sun_curve = 0.08
	var sky: Sky = Sky.new()
	sky.sky_material = _sky_mat
	e.background_mode = Environment.BG_SKY
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.ambient_light_sky_contribution = 1.0
	e.ambient_light_energy = 0.75
	e.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	e.tonemap_mode = Environment.TONE_MAPPER_AGX
	e.tonemap_exposure = 1.05
	e.ssao_enabled = true
	e.ssao_radius = 1.4
	e.ssao_intensity = 1.6
	e.ssao_power = 1.4
	e.ssao_detail = 0.6
	e.ssao_light_affect = 0.15
	e.glow_enabled = true
	e.glow_intensity = 0.35
	e.glow_strength = 0.9
	e.glow_bloom = 0.04
	e.glow_hdr_threshold = 1.1
	e.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	e.fog_enabled = true
	e.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	e.fog_light_color = Color(0.66, 0.68, 0.70)
	e.fog_light_energy = 1.0
	e.fog_density = 0.0028
	e.fog_sun_scatter = 0.12
	e.fog_aerial_perspective = 0.25
	e.fog_sky_affect = 0.15
	e.fog_height = 6.0
	e.fog_height_density = 0.006
	e.adjustment_enabled = true
	e.adjustment_brightness = 1.0
	e.adjustment_contrast = 1.1
	e.adjustment_saturation = 0.8
	world_env.environment = e
	add_child(world_env)

	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.light_color = Color(1.0, 0.91, 0.78)
	sun.light_energy = 1.45
	sun.light_angular_distance = 0.6
	sun.shadow_enabled = true
	sun.shadow_blur = 1.4
	sun.shadow_bias = 0.04
	sun.shadow_normal_bias = 1.2
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 170.0
	sun.directional_shadow_blend_splits = true
	add_child(sun)

## t: 0..1 cycle. Most of the cycle is warm daylight; ~0.7..0.95 is a golden
## evening (citizens gather at the tavern).
func _apply_daylight(t: float) -> void:
	var ev: float = smoothstep(0.6, 0.76, t) * (1.0 - smoothstep(0.9, 0.99, t))
	var elev: float = lerpf(44.0, 13.0, ev)
	var az: float = lerpf(-38.0, -68.0, t)
	sun.rotation_degrees = Vector3(-elev, az, 0.0)
	sun.light_color = Color(1.0, 0.91, 0.78).lerp(Color(1.0, 0.64, 0.38), ev)
	sun.light_energy = lerpf(1.45, 1.15, ev)
	_sky_mat.sky_top_color = Color(0.30, 0.42, 0.58).lerp(Color(0.24, 0.30, 0.45), ev)
	_sky_mat.sky_horizon_color = Color(0.70, 0.69, 0.64).lerp(Color(0.86, 0.62, 0.44), ev)
	var e: Environment = world_env.environment
	e.fog_light_color = Color(0.66, 0.68, 0.70).lerp(Color(0.74, 0.58, 0.46), ev)
	e.ambient_light_energy = lerpf(0.75, 0.6, ev)
	if citizens != null:
		var was: bool = citizens.evening
		citizens.evening = ev > 0.5
		if was != citizens.evening and citizens.evening:
			Overlays.toast("Evening falls. The tavern fills.", &"info")

func _process(delta: float) -> void:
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
		terrain.commit_mask()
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

## Lays out a small starting town for the sandbox: keep at the centre, homes
## and trades in rings facing the keep, fields and mills further out.
func _seed_sandbox_town() -> void:
	_sb_place("keep", Vector3.ZERO, 0.0, false)
	var plan: Array[Array] = [
		["house", 15.0, 21.0], ["house", 15.0, 21.0], ["house", 15.0, 21.0], ["tavern", 15.0, 20.0],
		["house", 15.0, 22.0], ["market", 16.0, 22.0], ["house", 15.0, 22.0], ["chapel", 16.0, 23.0],
		["smithy", 16.0, 24.0], ["house", 20.0, 27.0], ["house", 20.0, 27.0], ["house", 20.0, 28.0],
		["farm", 26.0, 36.0], ["farm", 26.0, 36.0], ["lumber_mill", 30.0, 38.0], ["quarry", 30.0, 38.0],
		["barracks", 22.0, 30.0], ["house", 22.0, 30.0], ["house", 22.0, 30.0],
	]
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 2024
	var golden: float = PI * (3.0 - sqrt(5.0))
	var k: int = 0
	for item: Array in plan:
		var id: String = item[0]
		if not defs.has(id):
			continue
		var fp: Vector2 = CityBuildings.footprint_of(get_def(id))
		for attempt: int in 90:
			k += 1
			var a: float = float(k) * golden + rng.randf_range(-0.1, 0.1)
			var r: float = rng.randf_range(float(item[1]), float(item[2]))
			var c: Vector2 = Vector2(cos(a), sin(a)) * r
			var rot: float = snappedf(atan2(-c.x, -c.y), PI / 8.0)
			if not _clear_of_roads(c, fp, rot):
				continue
			if builder.check_def(id, c, rot) != "" and not builder.check_def(id, c, rot).begins_with("Not enough"):
				continue
			_sb_place(id, Vector3(c.x, 0.0, c.y), rot, false)
			break

func _clear_of_roads(c: Vector2, fp: Vector2, rot: float) -> bool:
	var pts: Array[Vector2] = CityBuilder.corners(c, fp, rot)
	pts.append(c)
	for p: Vector2 in pts:
		if terrain.mask_at(p.x, p.y, 0) > 0.3 or terrain.mask_at(p.x, p.y, 1) > 0.3:
			return false
	return true

func placement_refused(why: String) -> void:
	hud.flash(why, CityHud.BAD)
	Haptics.pulse(&"bad", 0.4)
	AudioDirector.ui(&"error")

# ================================================================== buildings
func _spawn(uid: int, def_id: String, pos: Vector3, rot_y: float, animate: bool) -> void:
	if buildings.has(uid):
		return
	var def: Dictionary = get_def(def_id)
	if def.is_empty():
		push_warning("City: unknown building def " + def_id)
		return
	var fp: Vector2 = CityBuildings.footprint_of(def)
	var c: Vector2 = Vector2(pos.x, pos.z)
	var base: float = terrain.height_at(c.x, c.y)
	for k: Vector2 in CityBuilder.corners(c, fp, rot_y):
		base = minf(base, terrain.height_at(k.x, k.y))
	var node: Node3D = CityBuildings.make(def, kit_color, uid)
	node.position = Vector3(c.x, base - 0.05, c.y)
	node.rotation.y = rot_y
	_buildings_root.add_child(node)
	if animate:
		CityBuildings.play_construct(node, fp)
	# Ground it: trampled yard, cleared trees/grass, a footpath to the road.
	if def_id != "wall":
		_paint_apron(c, fp, rot_y, uid, node.has_meta(&"field"))
		nature.clear_rect(c, fp, rot_y, 0.6)
	else:
		nature.clear_rect(c, fp, rot_y, 0.2)
	var door: int = -1
	if def_id != "wall":
		var az: Vector2 = Vector2(sin(rot_y), cos(rot_y))
		var door_p: Vector2 = c + az * (fp.y * 0.5 + 0.9)
		if def_id == "keep":
			door = roads.nearest_node(door_p + az * 4.0)
		else:
			door = roads.connect_point(door_p, terrain)
	buildings[uid] = {"uid": uid, "def_id": def_id, "pos": node.position, "rot_y": rot_y, "node": node, "door": door}
	if animate:
		terrain.commit_mask()
	if citizens != null:
		citizens.building_added(uid)
	building_spawned.emit(uid)

## Trampled, irregular earth round a building (or tilled soil under a field)
## so it sits in the ground: a soft rectangle plus scattered blobs on its edge.
func _paint_apron(c: Vector2, fp: Vector2, rot_y: float, uid: int, field: bool) -> void:
	if field:
		terrain.paint_rect(c, fp, rot_y, 0, 0.9)
	else:
		terrain.paint_rect(c, fp * 0.8 + Vector2(0.6, 0.6), rot_y, 0, 0.62)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = uid * 977 + 13
	var ax: Vector2 = Vector2(cos(rot_y), -sin(rot_y))
	var az: Vector2 = Vector2(sin(rot_y), cos(rot_y))
	for i: int in 9:
		var u: float = rng.randf_range(-0.6, 0.6) * fp.x
		var v: float = rng.randf_range(-0.6, 0.6) * fp.y
		if i % 2 == 0:
			u = signf(u) * fp.x * rng.randf_range(0.4, 0.62)
		else:
			v = signf(v) * fp.y * rng.randf_range(0.4, 0.62)
		terrain.paint_disc(c + ax * u + az * v, rng.randf_range(0.7, 1.6), 0, rng.randf_range(0.35, 0.6))

func _despawn(uid: int) -> void:
	if not buildings.has(uid):
		return
	var b: Dictionary = buildings[uid]
	var node: Node3D = b["node"]
	buildings.erase(uid)
	if is_instance_valid(node):
		var tw: Tween = node.create_tween()
		tw.tween_property(node, ^"scale", Vector3(1.05, 0.02, 1.05), 0.45).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
		tw.tween_callback(node.queue_free)
		var dust: GPUParticles3D = CityBuildings.make_dust(CityBuildings.footprint_of(get_def(String(b["def_id"]))))
		dust.position = node.position + Vector3(0, 0.3, 0)
		add_child(dust)
		dust.emitting = true
		dust.finished.connect(dust.queue_free)
	if citizens != null:
		citizens.building_removed(uid)
	if _selected_uid == uid:
		_deselect()

func _on_building_placed(uid: int, def_id: String) -> void:
	if buildings.has(uid) or sandbox:
		return
	for b: Dictionary in Game.get_buildings():
		if int(b["uid"]) == uid:
			_spawn(uid, def_id, b["pos"] as Vector3, float(b["rot_y"]), true)
			terrain.commit_mask()
			return

func _on_building_removed(uid: int) -> void:
	if not sandbox:
		_despawn(uid)

func demolish(uid: int) -> void:
	if not buildings.has(uid):
		return
	if sandbox:
		_despawn(uid)
	else:
		Game.remove_building(uid)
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
	return {"c": Vector2(p.x, p.z), "fp": CityBuildings.footprint_of(get_def(String(b["def_id"]))), "rot": float(b["rot_y"])}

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
		if out < 1.5 and out < bd:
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
	var segs: int = 320
	var w: float = 0.28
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

func _view_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"action_triangle"):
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
		Overlays.open(&"throne_room")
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

func exit_build_mode() -> void:
	builder.exit()
	hud.show_build_bar(false)
	hud.show_reticle(true)
	_refresh_prompts()
	build_mode_changed.emit(false)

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
	hud.show_info(String(def.get("name", did)), "\n".join(lines), is_removable(uid))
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
		else:
			p.append([&"cross", "Inspect"])
		p.append([&"triangle", "Build"])
		p.append([&"dpad_up", "Edicts"])
		p.append([&"dpad_left", "Council"])
		p.append([&"dpad_right", "Throne Room"])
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
	light.light_color = Color(1.0, 0.93, 0.82)
	stage.add_child(light)
	var we: WorldEnvironment = WorldEnvironment.new()
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.62, 0.62, 0.66)
	env.ambient_light_energy = 0.8
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	we.environment = env
	stage.add_child(we)
	var c3: Camera3D = Camera3D.new()
	c3.fov = 32.0
	stage.add_child(c3)
	for id: String in build_ids:
		if not is_instance_valid(vp):
			return
		var def: Dictionary = get_def(id)
		var b: Node3D = CityBuildings.make(def, kit_color, 1)
		var smoke: Node = b.get_node_or_null(^"Smoke")
		if smoke != null:
			smoke.queue_free()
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
