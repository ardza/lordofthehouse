extends Node3D
## The Realm Map: a sculpted, continuous landscape of the realm (no hexes):
## provinces made of named parcels with glowing borders, granted fiefs with
## their lords' castles, roads worn in by traffic, travelers and armies.
##
## CONTROLS (DualSense / keyboard fallback)
##   NORMAL
##   Left stick (WASD)     pan; selection snaps to seats / your hosts nearby
##   R2 / L2 (R / T)       zoom in / out (whole realm .. a marching column)
##   Right stick (IJKL)    orbit slightly / tilt
##   D-pad left/right      cycle provinces & capitals
##   Cross (Enter)         province: open it   capital: Muster a Host
##                         your host: March (pick a destination)
##   Square (F)            crown land: Divide Lands   elsewhere: Royal Codex
##   Triangle (Tab)        Enter Capital
##   L1 (Q)                jump back to your capital
##   R1 (E)                The Docket
##   L3 (G)                Royal Codex
##   D-pad up / down       Council / Edicts
##   Create (M)            speed  Paused > 1x > 2x > 4x       R3 (H) pause
##   Options (P)           pause menu
##   DIVIDE LANDS (crown land only)
##   Left stick            move over parcels      Cross  add / remove parcel
##   L1 / R1               previous / next fief   Triangle  Grant Lordship
##   Circle                done
##   MARCH
##   Left stick            choose destination (snaps to seats), live route + ETA
##   Cross                 confirm march          Circle  cancel
##
## SceneRouter parks this node (removed from the tree, not freed) while in the
## City or a Battle. Camera and selection live in member variables and survive;
## _enter_tree refreshes everything from Game.

const PLAYER_CAPITAL_KEY: String = "capital"
const RIVAL_CAPITAL_KEY: String = "rival_capital"
const ARMY_PREFIX: String = "army:"

const SNAP_RADIUS: float = 9.0
const CURSOR_SPEED: float = 46.0          # world units / s at ZOOM_DEFAULT; scales with zoom
const ZOOM_MIN: float = 10.0
const ZOOM_MAX: float = 240.0
## Below this camera distance the canopy near the camera fades out.
const CANOPY_FADE_ZOOM: float = 34.0
const ZOOM_DEFAULT: float = 70.0
const PITCH_DEFAULT: float = 54.0
const YAW_LIMIT: float = 35.0
const PARCEL_LABEL_ZOOM: float = 52.0
const CASTLE_SCALE: float = 2.4

enum Mode { NORMAL, DIVIDE, MARCH }

const VARIANT_HUES: Dictionary = {
	"blue": Color(0.20, 0.40, 0.80), "red": Color(0.78, 0.18, 0.18),
	"green": Color(0.22, 0.60, 0.30), "yellow": Color(0.90, 0.72, 0.22),
}
## Colours for fiefs whose lord has none yet (and for the draft).
const FIEF_PALETTE: Array[Color] = [
	Color(0.86, 0.62, 0.22), Color(0.36, 0.66, 0.52), Color(0.70, 0.38, 0.62), Color(0.38, 0.56, 0.84),
	Color(0.84, 0.44, 0.30), Color(0.56, 0.70, 0.30), Color(0.62, 0.52, 0.86), Color(0.86, 0.80, 0.40),
]

const DIVIDE_FOOTER: Array[Array] = [
	[&"cross", "Add / Remove Parcel"], [&"L1", "Prev Fief"], [&"R1", "Next Fief"],
	[&"triangle", "Grant Lordship"], [&"circle", "Done"],
]
const MARCH_FOOTER: Array[Array] = [
	[&"cross", "Confirm March"], [&"circle", "Cancel"], [&"R2", "Zoom"],
]

# --- state that survives parking -------------------------------------------
var selected_key: String = ""
var focus: Vector3 = Vector3.ZERO
var zoom: float = ZOOM_DEFAULT
var yaw: float = 0.0
var pitch: float = PITCH_DEFAULT
var mode: Mode = Mode.NORMAL

# --- nodes -----------------------------------------------------------------
var terrain: RealmTerrain
var camera: Camera3D
var hud: RealmHUD
var fx: RealmFx
var fiefs: RealmFiefs
var cursor: MeshInstance3D
var _cursor_mat: ShaderMaterial
var _env: Environment
var _sun: DirectionalLight3D

var seats: Array[Dictionary] = []
var cycle_order: Array[String] = []
var province_index: Dictionary = {}        # seat key -> province slot in the terrain shader
var fief_list: Array[Dictionary] = []      # latest fiefs (adapter shape)
var fief_index: Dictionary = {}            # fief id -> slot
var castles: Dictionary = {}               # fief id -> RealmCastle
var _labels: Dictionary = {}               # key -> {"name", "sub", "meter", "ring"}
var _parcel_labels: Array[Label3D] = []
var _banners: Dictionary = {}              # key -> Array[RealmBanner]
## Landscape seed; 0 = the campaign's own seed. Set before the map enters the tree.
var world_seed: int = 0
var layout: RealmLayout
var _owners: Dictionary = {}
var _provinces: Dictionary = {}
var _built: bool = false
var _dirty: bool = false
var _glide: bool = false
var _hinted_loyalty: bool = false
var _hinted_dispatch: bool = false
var _seen_enter: int = 0

# --- Divide Lands editor -------------------------------------------------------
var edit_fief_id: String = ""              # "" = drawing a new fief
var draft: Array[int] = []                 # parcel indices of the fief being drawn
var hover_parcel: int = -1
var _flash: Dictionary = {}                # parcel index -> seconds of red flash left
var _editor_dirty: bool = true

# --- March ---------------------------------------------------------------------
var march_army_id: String = ""
var march_dest_key: String = ""            # seat key the marker snapped to
var march_dest_id: String = ""             # seat key or parcel id sent to the Simulation
var march_eta: int = 0
var _march_last: Vector3 = Vector3.INF
## Seconds of stick / trigger use not yet reported to the tutorial (pan, zoom, orbit).
var _tut_use: Vector3 = Vector3.ZERO

# ============================================================ lifecycle

func _ready() -> void:
	_build_environment()
	_build_world()
	_connect_bus()
	_built = true
	_on_entered()
	if selected_key == "":
		select(PLAYER_CAPITAL_KEY, false)
		focus = _seat_pos(PLAYER_CAPITAL_KEY)
	_update_camera(1.0)
	Overlays.hint("first_realm")

func _enter_tree() -> void:
	if _built:
		_on_entered.call_deferred()

func _on_entered() -> void:
	if not is_inside_tree():
		return
	_seen_enter += 1
	if camera != null:
		camera.make_current()
	refresh()
	_dirty = false
	AudioDirector.play_music(&"realm")
	AudioDirector.set_ambience(&"wind")

func _connect_bus() -> void:
	EventBus.speed_changed.connect(_on_speed_changed)
	EventBus.day_passed.connect(_on_day_passed)
	EventBus.province_changed.connect(_on_province_changed)
	EventBus.province_absorbed.connect(_on_province_absorbed)
	EventBus.campaign_loaded.connect(_on_campaign_loaded)
	EventBus.campaign_started.connect(_on_campaign_loaded)
	EventBus.petition_arrived.connect(_on_petition_arrived)
	EventBus.petition_resolved.connect(_on_petition_resolved)
	EventBus.rival_action.connect(_on_rival_action)
	EventBus.battle_requested.connect(_on_battle_requested)
	EventBus.resources_changed.connect(_on_resources_changed)
	# Signals the Simulation may add later (fiefs / roads / armies).
	var names: Array[StringName] = [&"fiefs_changed", &"army_changed", &"roads_changed"]
	for d: Dictionary in EventBus.get_signal_list():
		var sig: StringName = StringName(String(d["name"]))
		if not names.has(sig):
			continue
		var argc: int = (d["args"] as Array).size()
		EventBus.connect(sig, _on_living_changed if argc == 0 else _on_living_changed.unbind(argc))

# ============================================================ data access

func _has_campaign() -> bool:
	return Game.has_campaign()

func _get_provinces() -> Array[Dictionary]:
	return Game.get_provinces() if _has_campaign() else RealmDevFixture.provinces()

func _colors(house: String) -> Dictionary:
	var c: Dictionary = Game.get_house_colors(house) if _has_campaign() else RealmDevFixture.house_colors(house)
	if not c.has("primary"):
		c = RealmDevFixture.house_colors(house)
	return c

func _player_house() -> Dictionary:
	return Game.get_player_house() if _has_campaign() else RealmDevFixture.player_house()

func _rival() -> Dictionary:
	return Game.get_rival() if _has_campaign() else RealmDevFixture.rival()

func _capitals() -> Dictionary:
	var c: Dictionary = Game.get_capitals() if _has_campaign() else {}
	if not c.has("player") or not c.has("rival"):
		c = RealmDevFixture.capitals()
	return c

func _capital_pos(side: String) -> Vector2:
	var d: Dictionary = _capitals().get(side, {})
	return RealmFiefs._vec(d.get("map_pos", Vector2(30, 60) if side == "player" else Vector2(75, 30)))

func _date_text() -> String:
	return Game.get_date_text() if _has_campaign() else RealmDevFixture.date_text()

func _resources() -> Dictionary:
	return Game.get_resources() if _has_campaign() else RealmDevFixture.resources()

static func terrain_for(p: Dictionary) -> StringName:
	var s: String = ("%s %s %s" % [p.get("id", ""), p.get("specialty", ""), p.get("specialty_text", "")]).to_lower()
	for w: String in ["iron", "mount", "highland", "mine", "ore"]:
		if w in s:
			return &"mountain"
	for w: String in ["wood", "forest", "lumber", "archer"]:
		if w in s:
			return &"forest"
	for w: String in ["coast", "sea", "salt", "port", "harbour", "harbor", "fish"]:
		if w in s:
			return &"coast"
	return &"plains"

# ============================================================ building

## All lighting / environment lives here.
func _build_environment() -> void:
	var we: WorldEnvironment = WorldEnvironment.new()
	we.name = "WorldEnvironment"
	var env: Environment = Environment.new()
	var sky: Sky = Sky.new()
	var sm: ProceduralSkyMaterial = ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.20, 0.24, 0.30)
	sm.sky_horizon_color = Color(0.62, 0.55, 0.46)
	sm.ground_horizon_color = Color(0.40, 0.36, 0.30)
	sm.ground_bottom_color = Color(0.10, 0.09, 0.08)
	sm.sun_angle_max = 18.0
	sm.sky_energy_multiplier = 0.9
	sky.sky_material = sm
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.6
	env.ambient_light_sky_contribution = 0.85
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.05
	# The compatibility renderer lights the same albedos noticeably darker.
	if RenderingServer.get_current_rendering_method() == "gl_compatibility":
		env.tonemap_exposure = 1.4
	env.tonemap_white = 6.0
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_light_color = Color(0.50, 0.47, 0.43)
	env.fog_light_energy = 0.9
	env.fog_depth_curve = 1.5
	env.fog_sky_affect = 0.35
	env.fog_sun_scatter = 0.25
	# Glow only for real highlights (sun on water, banners): with a low
	# threshold Forward+ bloomed sunlit fields to near-white at close zoom.
	env.glow_enabled = true
	env.glow_intensity = 0.3
	env.glow_bloom = 0.0
	env.glow_hdr_threshold = 1.6
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.ssao_enabled = true
	env.ssao_radius = 2.0
	env.ssao_intensity = 1.4
	env.adjustment_enabled = true
	env.adjustment_saturation = 0.94
	env.adjustment_contrast = 1.05
	we.environment = env
	_env = env
	add_child(we)

	_sun = DirectionalLight3D.new()
	_sun.name = "Sun"
	_sun.rotation_degrees = Vector3(-30.0, -62.0, 0.0)
	_sun.light_color = Color(1.0, 0.87, 0.70)
	_sun.light_energy = 1.35
	_sun.shadow_enabled = true
	_sun.shadow_bias = 0.05
	_sun.shadow_normal_bias = 1.4
	_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	_sun.shadow_blur = 1.2
	add_child(_sun)
	var fill: DirectionalLight3D = DirectionalLight3D.new()
	fill.name = "SkyFill"
	fill.rotation_degrees = Vector3(-55.0, 120.0, 0.0)
	fill.light_color = Color(0.55, 0.62, 0.75)
	fill.light_energy = 0.22
	fill.shadow_enabled = false
	add_child(fill)
	_scale_atmosphere()

## Fog and shadow range follow the zoom so both overview and close-ups work.
func _scale_atmosphere() -> void:
	if _env == null:
		return
	_env.fog_depth_begin = zoom * 1.4
	_env.fog_depth_end = zoom * 4.5 + 60.0
	_sun.directional_shadow_max_distance = clampf(zoom * 2.4, 40.0, 420.0)

func _build_world() -> void:
	seats.clear()
	cycle_order.clear()
	var provinces: Array[Dictionary] = _get_provinces()
	var region: int = 0
	seats.append(_make_seat(PLAYER_CAPITAL_KEY, &"capital", "player", &"heartland", _capital_pos("player"), region))
	region += 1
	seats.append(_make_seat(RIVAL_CAPITAL_KEY, &"capital", "rival", &"heartland_rival", _capital_pos("rival"), region))
	region += 1
	for p: Dictionary in provinces:
		if region >= RealmTerrain.MAX_PROVINCES:
			push_warning("Realm map: more provinces than supported slots")
			break
		var mp: Vector2 = RealmFiefs._vec(p.get("map_pos", Vector2(50, 50)))
		seats.append(_make_seat(String(p["id"]), &"province", String(p.get("owner", "independent")), terrain_for(p), mp, region))
		_provinces[String(p["id"])] = p
		region += 1
	for s: Dictionary in seats:
		province_index[String(s["key"])] = int(s["region"])
	_assign_variants()

	fiefs = RealmFiefs.new()
	var seed_v: int = _world_seed()
	if _has_campaign():
		# The Simulation already spread the seats for this seed (SimLayout) and
		# hands out final positions: the map draws them as they are.
		layout = RealmLayout.identity()
		layout.seed_value = seed_v
		fiefs.layout = null
	else:
		# Dev scene / no campaign: spread the template seats here.
		var sim_parcels: Array[Dictionary] = fiefs.parcels()
		layout = RealmLayout.solve(seed_v, seats, sim_parcels)
		fiefs.layout = layout
	for s: Dictionary in seats:
		s["sim_pos"] = s["map_pos"]
		s["map_pos"] = layout.seat_to.get(String(s["key"]), s["map_pos"])
	terrain = RealmTerrain.new()
	terrain.name = "Terrain"
	terrain.set_world_seed(seed_v)
	add_child(terrain)
	var parcel_list: Array[Dictionary] = fiefs.parcels()
	terrain.build(seats, parcel_list)
	_normalize_parcels()

	fx = RealmFx.new()
	fx.name = "Fx"
	fx.terrain = terrain
	fx.colors_fn = _colors
	add_child(fx)

	for s: Dictionary in seats:
		var key: String = s["key"]
		_owners[key] = s["house"]
		_build_seat_dressing(s)
	_build_parcel_labels()

	var sorted: Array[Dictionary] = seats.duplicate()
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var pa: Vector2 = a["map_pos"]
		var pb: Vector2 = b["map_pos"]
		return pa.x < pb.x)
	for s: Dictionary in sorted:
		cycle_order.append(String(s["key"]))

	if not _has_campaign():
		_seed_fallback()

	_build_cursor()
	camera = Camera3D.new()
	camera.name = "Camera"
	camera.fov = 40.0
	camera.near = 0.3
	camera.far = 1400.0
	add_child(camera)
	camera.make_current()

	hud = RealmHUD.new()
	add_child(hud)

	var bi: int = 0
	for s: Dictionary in seats:
		if s["terrain"] == &"forest" or s["terrain"] == &"coast":
			fx.add_birds(_seat_pos(String(s["key"])) + Vector3(4.0, 9.0, -4.0), 5, bi)
			bi += 1
	_refresh_living(true)

## The campaign's seed drives the landscape; dev scenes use world_seed (or 7).
func _world_seed() -> int:
	if world_seed != 0:
		return world_seed
	if _has_campaign():
		var c: Object = Game.call("sim")
		if c != null:
			var st: Dictionary = c.get("s") as Dictionary
			var v: int = int(st.get("seed", 0))
			if v != 0:
				return v
	return 7

func _make_seat(key: String, kind: StringName, house: String, terr: StringName, mp: Vector2, region: int) -> Dictionary:
	return {"key": key, "kind": kind, "house": house, "terrain": terr, "map_pos": mp, "region": region, "variant": "yellow"}

## Parcels whose province is unknown to the map join the nearest seat's province.
func _normalize_parcels() -> void:
	for p: Dictionary in terrain.parcels:
		if province_index.has(String(p.get("province_id", ""))):
			continue
		var best: String = PLAYER_CAPITAL_KEY
		var bd: float = INF
		for s: Dictionary in seats:
			var d: float = (s["map_pos"] as Vector2).distance_to(p["map_pos"] as Vector2)
			if d < bd:
				bd = d
				best = s["key"]
		p["province_id"] = best

## Dev/test world (no campaign): starting trails, traffic, hosts and two lords'
## seats on crown land so castles show.
func _seed_fallback() -> void:
	fiefs.seed_fallback(seats)
	var crown: Array[int] = []
	for i: int in terrain.parcels.size():
		var p: Dictionary = terrain.parcels[i]
		if String(p["province_id"]) == PLAYER_CAPITAL_KEY and not bool(p.get("seat", false)):
			crown.append(i)
	if crown.size() < 3:
		return
	# Two contiguous demo fiefs: a keep and a staked claim.
	var a: int = crown[0]
	var group: Array[int] = [a]
	for n: int in terrain.parcel_adj[a]:
		if crown.has(n) and group.size() < 2:
			group.append(n)
	var ids: Array[String] = []
	for i: int in group:
		ids.append(String(terrain.parcels[i]["id"]))
	fiefs.seed_demo(ids, "Thornwatch March", "Ser Aldric Venn", "Thornwatch", 2,
		{"primary": Color(0.62, 0.30, 0.18), "secondary": Color(0.92, 0.84, 0.62)})
	for i: int in crown:
		if not group.has(i):
			var one: Array[String] = [String(terrain.parcels[i]["id"])]
			fiefs.seed_demo(one, "Wrenfield", "Dame Isolde Crane", "Crane's Rest", 0,
				{"primary": Color(0.24, 0.46, 0.36), "secondary": Color(0.90, 0.88, 0.80)})
			break

func _assign_variants() -> void:
	var pv: String = _variant_for(_colors("player")["primary"] as Color, "")
	var rv: String = _variant_for(_colors("rival")["primary"] as Color, pv)
	var used: Array[String] = [pv, rv]
	var iv: String = "yellow"
	for v: String in ["yellow", "green", "blue", "red"]:
		if not used.has(v):
			iv = v
			break
	for s: Dictionary in seats:
		match String(s["house"]):
			"player":
				s["variant"] = pv
			"rival":
				s["variant"] = rv
			_:
				s["variant"] = iv

func _variant_for(c: Color, avoid: String) -> String:
	var best: String = "blue"
	var bd: float = INF
	for v: String in VARIANT_HUES:
		if v == avoid:
			continue
		var h: Color = VARIANT_HUES[v]
		var dh: float = absf(h.h - c.h)
		dh = minf(dh, 1.0 - dh)
		var d: float = dh + absf(h.s - c.s) * 0.15
		if d < bd:
			bd = d
			best = v
	return best

func _make_label(font: Font, size: int, outline: int) -> Label3D:
	var l: Label3D = Label3D.new()
	l.font = font
	l.font_size = size
	l.outline_size = outline
	l.outline_modulate = Color(0.05, 0.04, 0.03, 0.95)
	l.pixel_size = 0.0115
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.render_priority = 2
	l.outline_render_priority = 1
	return l

func _build_seat_dressing(s: Dictionary) -> void:
	var key: String = s["key"]
	var base: Vector3 = _seat_pos(key)
	var capital: bool = s["kind"] == &"capital"
	var arr: Array[RealmBanner] = []
	var points: Array[Vector3] = terrain.seat_banner_points(key)
	if points.is_empty():
		points = [base + Vector3(2.4, 0, 1.4)]
	for bp: Vector3 in points:
		var b: RealmBanner = RealmBanner.new()
		b.position = bp
		b.position.y = terrain.surface_at(Vector2(b.position.x, b.position.z))
		b.scale = Vector3.ONE * (1.05 if capital else 0.9)
		terrain.add_child(b)
		var col: Dictionary = _colors(String(s["house"]))
		b.set_colors(col["primary"] as Color, col["secondary"] as Color)
		arr.append(b)
	_banners[key] = arr

	var name_l: Label3D = _make_label(preload("res://assets/fonts/Cinzel_700Bold.ttf"), 104, 26)
	name_l.modulate = Color(0.97, 0.92, 0.80)
	name_l.position = base + Vector3(0, 7.2 if capital else 4.8, 0)
	terrain.add_child(name_l)
	var sub: Label3D = _make_label(preload("res://assets/fonts/AlegreyaSans_800ExtraBold.ttf"), 64, 18)
	sub.position = name_l.position
	sub.offset = Vector2(0, -118)
	terrain.add_child(sub)
	var entry: Dictionary = {"name": name_l, "sub": sub}
	if s["kind"] == &"province":
		var meter: MeshInstance3D = MeshInstance3D.new()
		var qm: QuadMesh = QuadMesh.new()
		qm.size = Vector2(3.2, 0.32)
		meter.mesh = qm
		var mm: ShaderMaterial = ShaderMaterial.new()
		mm.shader = preload("res://scenes/realm/shaders/realm_meter.gdshader")
		mm.render_priority = 3
		meter.material_override = mm
		meter.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		meter.position = name_l.position
		terrain.add_child(meter)
		entry["meter"] = meter
		var ring: MeshInstance3D = MeshInstance3D.new()
		var pm: PlaneMesh = PlaneMesh.new()
		pm.size = Vector2(15.0, 15.0)
		ring.mesh = pm
		var rm: ShaderMaterial = ShaderMaterial.new()
		rm.shader = preload("res://scenes/realm/shaders/realm_ring.gdshader")
		rm.set_shader_parameter(&"inner", 0.90)
		rm.set_shader_parameter(&"outer", 0.95)
		rm.set_shader_parameter(&"brightness", 1.1)
		ring.material_override = rm
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ring.position = base + Vector3(0, 0.12, 0)
		terrain.add_child(ring)
		entry["ring"] = ring
	_labels[key] = entry
	for sp: Vector3 in terrain.seat_smoke_points(key):
		fx.add_smoke(sp)

func _build_parcel_labels() -> void:
	var font: Font = preload("res://assets/fonts/Cinzel_700Bold.ttf")
	for i: int in terrain.parcels.size():
		var p: Dictionary = terrain.parcels[i]
		var l: Label3D = _make_label(font, 44, 12)
		l.modulate = Color(0.93, 0.88, 0.74, 0.0)
		l.outline_modulate = Color(0.05, 0.04, 0.03, 0.0)
		l.text = "" if bool(p.get("seat", false)) else String(p.get("name", ""))
		l.position = terrain.parcel_world(i) + Vector3(0, 0.8, 0)
		l.visible = false
		terrain.add_child(l)
		_parcel_labels.append(l)

func _build_cursor() -> void:
	cursor = MeshInstance3D.new()
	cursor.name = "Cursor"
	var pm: PlaneMesh = PlaneMesh.new()
	pm.size = Vector2(2.4, 2.4)
	cursor.mesh = pm
	_cursor_mat = ShaderMaterial.new()
	_cursor_mat.shader = preload("res://scenes/realm/shaders/realm_ring.gdshader")
	_cursor_mat.set_shader_parameter(&"fill", 1.0)
	_cursor_mat.set_shader_parameter(&"inner", 0.86)
	_cursor_mat.set_shader_parameter(&"outer", 0.93)
	_cursor_mat.set_shader_parameter(&"dashes", 8.0)
	_cursor_mat.set_shader_parameter(&"spin", 0.08)
	_cursor_mat.set_shader_parameter(&"fill_color", Color(0.95, 0.80, 0.45, 0.95))
	_cursor_mat.set_shader_parameter(&"back_color", Color(0, 0, 0, 0))
	_cursor_mat.set_shader_parameter(&"brightness", 1.2)
	cursor.material_override = _cursor_mat
	cursor.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(cursor)

func _seat_pos(key: String) -> Vector3:
	if terrain == null or not terrain.seat_world.has(key):
		return Vector3.ZERO
	return terrain.seat_world[key]

func _seat(key: String) -> Dictionary:
	for s: Dictionary in seats:
		if s["key"] == key:
			return s
	return {}

func _owner_of(key: String) -> String:
	return String(_owners.get(key, "independent"))

# ============================================================ refresh

func refresh() -> void:
	if terrain == null:
		return
	var provinces: Array[Dictionary] = _get_provinces()
	for p: Dictionary in provinces:
		_provinces[String(p["id"])] = p
	var house: Dictionary = _player_house()
	var rival: Dictionary = _rival()
	var pc: Dictionary = _colors("player")
	var rc: Dictionary = _colors("rival")
	for s: Dictionary in seats:
		var key: String = s["key"]
		var entry: Dictionary = _labels.get(key, {})
		if entry.is_empty():
			continue
		var name_l: Label3D = entry["name"]
		var sub: Label3D = entry["sub"]
		var owner: String = String(s["house"])
		if s["kind"] == &"capital":
			var caps: Dictionary = _capitals()
			if key == PLAYER_CAPITAL_KEY:
				name_l.text = String((caps["player"] as Dictionary).get("name", "Your Capital"))
				sub.text = "Your Capital · %s" % String(house.get("name", "Your House"))
				sub.modulate = (pc["secondary"] as Color).lerp(Color.WHITE, 0.3)
			else:
				var rcap: Dictionary = caps["rival"]
				name_l.text = String(rcap.get("name", "Rival Seat"))
				var fallen: bool = bool(rcap.get("defeated", false))
				sub.text = ("Fallen · %s" if fallen else "Seat of %s") % String(rival.get("house_name", "the Rival"))
				sub.modulate = Color(0.95, 0.55, 0.45)
		else:
			var p: Dictionary = _provinces.get(key, {})
			name_l.text = String(p.get("name", key))
			owner = String(p.get("owner", owner))
			match owner:
				"player":
					sub.text = "Crown land" if bool(p.get("absorbed", false)) else "Under your banner"
					sub.modulate = Color(0.70, 0.85, 1.0).lerp(pc["primary"] as Color, 0.25)
				"rival":
					sub.text = "Held by %s" % String(rival.get("house_name", "the Rival"))
					sub.modulate = Color(0.95, 0.55, 0.45)
				_:
					sub.text = "Independent"
					sub.modulate = Color(0.85, 0.80, 0.68)
			var loy: float = clampf(float(p.get("loyalty", 0.0)) / 100.0, 0.0, 1.0)
			var rloy: float = clampf(float(p.get("rival_loyalty", 0.0)) / 100.0, 0.0, 1.0)
			var meter: MeshInstance3D = entry["meter"]
			var mm: ShaderMaterial = meter.material_override as ShaderMaterial
			mm.set_shader_parameter(&"fill", loy)
			mm.set_shader_parameter(&"fill_color", (pc["primary"] as Color).lightened(0.35))
			mm.set_shader_parameter(&"rival_fill", rloy * 0.5)
			mm.set_shader_parameter(&"rival_color", (rc["primary"] as Color).lightened(0.15))
			var ring: MeshInstance3D = entry["ring"]
			var rm: ShaderMaterial = ring.material_override as ShaderMaterial
			rm.set_shader_parameter(&"fill", loy)
			rm.set_shader_parameter(&"fill_color", (pc["primary"] as Color).lightened(0.4))
		_apply_owner(s, owner)
	_refresh_fiefs(true)
	_refresh_living(false)
	hud.set_date(_date_text())
	hud.set_speed(RealmClock.chosen_speed())
	hud.set_resources_fallback(_resources())
	hud.show_petition(_has_campaign() and Game.has_pending_petition())
	_update_card()

## Applies owner colours to a seat; animates banners + rebuilds buildings when it changed.
func _apply_owner(s: Dictionary, owner: String) -> void:
	var key: String = s["key"]
	var changed: bool = String(_owners.get(key, owner)) != owner
	_owners[key] = owner
	var col: Dictionary = _colors(owner)
	var prim: Color = col["primary"]
	var sec: Color = col["secondary"]
	if changed:
		s["house"] = owner
		_assign_variants()
		terrain.build_seat_buildings(s)
		_editor_dirty = true
	for b: RealmBanner in (_banners.get(key, [] as Array[RealmBanner]) as Array[RealmBanner]):
		b.set_colors(prim, sec, changed)
	var strength: float = 0.0 if owner == "independent" else (0.20 if owner == "player" else 0.16)
	var line: Color = prim.lightened(0.45) if owner != "independent" else Color(0.70, 0.62, 0.44)
	terrain.set_province_style(int(s["region"]), prim, strength, line)

## Re-reads fiefs, pushes parcel → province / fief data to the terrain shader
## and grows / names the lords' castles.
func _refresh_fiefs(animate: bool) -> void:
	fief_list = fiefs.fiefs()
	fief_index.clear()
	var owner_of_parcel: Dictionary = {}
	for i: int in fief_list.size():
		if i >= RealmTerrain.MAX_FIEFS:
			break
		var f: Dictionary = fief_list[i]
		var id: String = String(f.get("id", ""))
		fief_index[id] = i
		terrain.set_fief_color(i, _fief_color(f, i))
		for pid: Variant in (f.get("parcel_ids", []) as Array):
			owner_of_parcel[String(pid)] = id
	for p: Dictionary in terrain.parcels:
		p["fief_id"] = String(owner_of_parcel.get(String(p["id"]), ""))
	terrain.set_parcel_data(province_index, fief_index)
	var seen: Dictionary = {}
	for f: Dictionary in fief_list:
		var id: String = String(f.get("id", ""))
		var castle: Dictionary = f.get("castle", {}) if f.get("castle", {}) is Dictionary else {}
		var granted: bool = String(f.get("lord_id", "")) != ""
		if not granted or (f.get("parcel_ids", []) as Array).is_empty() or str(castle.get("stage", "staked")) == "none":
			continue
		seen[id] = true
		var c: RealmCastle = castles.get(id, null)
		if c == null:
			c = RealmCastle.new(terrain)
			c.name = "Castle_" + id.validate_node_name()
			c.scale = Vector3.ONE * CASTLE_SCALE
			terrain.add_child(c)
			castles[id] = c
			animate = false
		var was: Vector3 = c.position
		c.position = _fief_center(f)
		if castle.has("map_pos"):
			var cw: Vector2 = terrain.map_to_world(RealmFiefs._vec(castle["map_pos"]))
			c.position = Vector3(cw.x, terrain.surface_at(cw), cw.y)
		if not c.has_meta(&"ground") or was.distance_to(c.position) > 0.5:
			# castle ground: packed gravel bailey, trodden earth round it, no crops or trees
			c.set_meta(&"ground", true)
			terrain.add_ground(Vector2(c.position.x, c.position.z), CASTLE_SCALE * RealmCastle.STONE_R * 1.6, CASTLE_SCALE * RealmCastle.STONE_R * 1.05)
		var col: Dictionary = f.get("colors", {}) if f.get("colors", {}) is Dictionary else {}
		if not col.has("primary"):
			col = {"primary": _fief_color(f, int(fief_index.get(id, 0))), "secondary": Color(0.92, 0.86, 0.70)}
		var cname: String = String(castle.get("name", ""))
		if cname == "" and String(castle.get("name_status", "")) == "proposed":
			cname = "\"%s\"?" % String(castle.get("proposed", ""))
		c.setup({"name": cname,
			"stage": castle.get("stage", 0), "lord_name": String(f.get("lord_name", "")),
			"variant": String(_seat(PLAYER_CAPITAL_KEY).get("variant", "blue"))}, col, animate)
	for id: Variant in castles.keys():
		if not seen.has(id):
			(castles[id] as Node).queue_free()
			castles.erase(id)
	_editor_dirty = true

func _fief_color(f: Dictionary, i: int) -> Color:
	var col: Variant = f.get("colors", {})
	if col is Dictionary and (col as Dictionary).has("primary"):
		return (col as Dictionary)["primary"] as Color
	return FIEF_PALETTE[i % FIEF_PALETTE.size()]

## The castle stands on the fief parcel nearest the middle of the fief.
func _fief_center(f: Dictionary) -> Vector3:
	var idx: Array[int] = _parcel_indices(f.get("parcel_ids", []) as Array)
	if idx.is_empty():
		return Vector3.ZERO
	var avg: Vector3 = Vector3.ZERO
	for i: int in idx:
		avg += terrain.parcel_world(i)
	avg /= float(idx.size())
	var best: int = idx[0]
	var bd: float = INF
	for i: int in idx:
		var d: float = terrain.parcel_world(i).distance_to(avg)
		if d < bd:
			bd = d
			best = i
	return terrain.parcel_world(best)

func _parcel_indices(ids: Array) -> Array[int]:
	var out: Array[int] = []
	for i: int in terrain.parcels.size():
		if ids.has(terrain.parcels[i]["id"]):
			out.append(i)
	return out

## Roads, travelers and armies from the Simulation (or the local fallback).
func _refresh_living(snap: bool) -> void:
	if terrain == null:
		return
	terrain.set_roads(fiefs.roads())
	if snap:
		terrain.settle_roads()
	fx.sync_travelers(fiefs.travelers(), snap)
	fx.sync_armies(fiefs.armies(), snap)

# ============================================================ selection

func select(key: String, feedback: bool = true) -> void:
	if key == selected_key:
		return
	selected_key = key
	var s: Dictionary = _seat(key)
	terrain.set_selected_region(int(s.get("region", -1)) if not s.is_empty() else -1)
	if feedback and key != "":
		Haptics.pulse(&"tick")
		AudioDirector.ui(&"move")
	if key != "":
		EventBus.player_action.emit(&"select", key)
	if key != "" and _provinces.has(key):
		if not _hinted_loyalty:
			_hinted_loyalty = true
			Overlays.hint("province_loyalty")
		var p: Dictionary = _provinces[key]
		if String(p.get("owner", "")) == "rival" and not _hinted_dispatch:
			_hinted_dispatch = true
			Overlays.hint("dispatch_general")
	_update_card()

func cycle(step: int) -> void:
	if cycle_order.is_empty():
		return
	var idx: int = cycle_order.find(selected_key)
	if idx < 0:
		var near: String = _nearest_seat(focus, INF)
		idx = cycle_order.find(near)
		if step > 0:
			idx -= 1
		else:
			idx += 1
	idx = posmod(idx + step, cycle_order.size())
	select(cycle_order[idx])
	_glide = true

func jump_to_capital() -> void:
	select(PLAYER_CAPITAL_KEY)
	EventBus.player_action.emit(&"jump_capital", PLAYER_CAPITAL_KEY)
	_glide = true
	zoom = minf(zoom, ZOOM_DEFAULT)
	AudioDirector.ui(&"page")

func _nearest_seat(p: Vector3, radius: float) -> String:
	var best: String = ""
	var bd: float = radius
	for s: Dictionary in seats:
		var sp: Vector3 = _seat_pos(String(s["key"]))
		var d: float = Vector2(sp.x - p.x, sp.z - p.z).length()
		if d < bd:
			bd = d
			best = s["key"]
	return best

## Seats or your own (visible) hosts near p.
func _nearest_selectable(p: Vector3, radius: float) -> String:
	var best: String = _nearest_seat(p, radius)
	var bd: float = radius
	if best != "":
		var sp: Vector3 = _seat_pos(best)
		bd = Vector2(sp.x - p.x, sp.z - p.z).length()
	for id: Variant in fx.hosts:
		var a: Dictionary = (fx.hosts[id] as Dictionary).get("data", {})
		if String(a.get("owner", "")) != "player":
			continue
		var hp: Vector3 = fx.host_position(String(id))
		var d: float = Vector2(hp.x - p.x, hp.z - p.z).length()
		if d < bd * 0.9:
			bd = d
			best = ARMY_PREFIX + String(id)
	return best

func _selected_pos() -> Vector3:
	if selected_key.begins_with(ARMY_PREFIX):
		var hp: Vector3 = fx.host_position(selected_key.trim_prefix(ARMY_PREFIX))
		return hp if hp != Vector3.INF else focus
	return _seat_pos(selected_key)

func _army(id: String) -> Dictionary:
	for a: Dictionary in fiefs.armies():
		if String(a.get("id", "")) == id:
			return a
	return {}

## Crown land: your capital's province and provinces you hold.
func is_crown(key: String) -> bool:
	return key == PLAYER_CAPITAL_KEY or (_provinces.has(key) and _owner_of(key) == "player")

func _update_card() -> void:
	if hud == null:
		return
	if mode != Mode.NORMAL:
		hud.show_card({})
		return
	if selected_key == "":
		hud.show_card({})
		return
	var info: Dictionary = {}
	if selected_key.begins_with(ARMY_PREFIX):
		var a: Dictionary = _army(selected_key.trim_prefix(ARMY_PREFIX))
		if a.is_empty():
			hud.show_card({})
			return
		var marching: bool = String(a.get("state", "")) == "marching"
		info = {"name": String(a.get("name", "Your Host")), "owner_text": "%d men" % int(a.get("size", 0)),
			"owner_color": _colors("player")["primary"], "loyalty": -1.0,
			"specialty": ("Marching · %d days to go" % int(a.get("eta_days", 0))) if marching else "Camped and awaiting orders.",
			"action_glyph": &"cross", "action_text": "March"}
		info["action2_glyph"] = &"square"
		info["action2_text"] = "Orders"
		hud.show_card(info)
		return
	var s: Dictionary = _seat(selected_key)
	if s.is_empty():
		hud.show_card({})
		return
	if selected_key == PLAYER_CAPITAL_KEY:
		var house: Dictionary = _player_house()
		info = {"name": String((_capitals()["player"] as Dictionary).get("name", "Your Capital")),
			"owner_text": String(house.get("name", "Your House")),
			"owner_color": _colors("player")["primary"], "loyalty": -1.0,
			"specialty": "The keep, the court and your city.  Triangle: Enter Capital",
			"action_glyph": &"cross", "action_text": "Muster a Host",
			"action2_glyph": &"square", "action2_text": "Divide Lands"}
	elif selected_key == RIVAL_CAPITAL_KEY:
		var rival: Dictionary = _rival()
		info = {"name": String((_capitals()["rival"] as Dictionary).get("name", "Rival Seat")),
			"owner_text": String(rival.get("house_name", "The Rival")),
			"owner_color": _colors("rival")["primary"], "loyalty": -1.0,
			"specialty": String(rival.get("stance_text", "")),
			"action_glyph": &"cross", "action_text": "Rival Seat: Siege & Diplomacy",
			"action2_glyph": &"square", "action2_text": "Codex"}
	else:
		var p: Dictionary = _provinces.get(selected_key, {})
		var owner: String = String(p.get("owner", "independent"))
		var owner_text: String = "Independent"
		if owner == "player":
			owner_text = "Crown land"
		elif owner == "rival":
			owner_text = String(_rival().get("house_name", "Rival"))
		info = {"name": String(p.get("name", selected_key)), "owner_text": owner_text,
			"owner_color": _colors(owner)["primary"], "loyalty": float(p.get("loyalty", 0.0)),
			"specialty": String(p.get("specialty_text", "")),
			"action_glyph": &"cross", "action_text": "Open Province",
			"action2_glyph": &"square", "action2_text": "Divide Lands" if owner == "player" else "Codex"}
	hud.show_card(info)

# ============================================================ input

func _blocked() -> bool:
	return Overlays.is_open() or not is_inside_tree()

func _unhandled_input(event: InputEvent) -> void:
	if _blocked() or event.is_echo():
		return
	var handled: bool = true
	match mode:
		Mode.DIVIDE:
			handled = _divide_input(event)
		Mode.MARCH:
			handled = _march_input(event)
		_:
			handled = _normal_input(event)
	if not handled:
		if event.is_action_pressed(&"map"):
			RealmClock.cycle_speed()
			AudioDirector.ui(&"page")
		elif event.is_action_pressed(&"stick_r3"):
			RealmClock.toggle_pause()
			Haptics.pulse(&"tick")
		elif event.is_action_pressed(&"menu"):
			_open(&"pause")
		else:
			return
	if is_inside_tree():
		get_viewport().set_input_as_handled()

func _normal_input(event: InputEvent) -> bool:
	if event.is_action_pressed(&"dpad_right"):
		cycle(1)
	elif event.is_action_pressed(&"dpad_left"):
		cycle(-1)
	elif event.is_action_pressed(&"dpad_up"):
		_open(&"council")
	elif event.is_action_pressed(&"dpad_down"):
		_open(&"edicts")
	elif event.is_action_pressed(&"confirm"):
		activate_selected()
	elif event.is_action_pressed(&"action_square"):
		if selected_key.begins_with(ARMY_PREFIX):
			AudioDirector.ui(&"confirm")
			Overlays.open(&"army_orders", {"army_id": selected_key.trim_prefix(ARMY_PREFIX)})
		elif is_crown(selected_key):
			enter_divide()
		else:
			_open(&"codex")
	elif event.is_action_pressed(&"action_triangle"):
		enter_capital()
	elif event.is_action_pressed(&"tab_prev"):
		jump_to_capital()
	elif event.is_action_pressed(&"stick_l3"):
		_open(&"codex")
	elif event.is_action_pressed(&"tab_next"):
		_open(&"docket")
	else:
		return false
	return true

func _open(key: StringName) -> void:
	AudioDirector.ui(&"confirm")
	Overlays.open(key)

func activate_selected() -> void:
	if selected_key == "":
		return
	if selected_key.begins_with(ARMY_PREFIX):
		enter_march(selected_key.trim_prefix(ARMY_PREFIX))
	elif selected_key == PLAYER_CAPITAL_KEY:
		_open(&"army")
	else:
		AudioDirector.ui(&"confirm")
		Haptics.pulse(&"confirm")
		Overlays.open(&"province", {"province_id": selected_key})

func enter_capital() -> void:
	AudioDirector.ui(&"confirm")
	SceneRouter.enter_city()

# ============================================================ Divide Lands

func _crown_parcel(i: int) -> bool:
	if i < 0 or i >= terrain.parcels.size():
		return false
	var p: Dictionary = terrain.parcels[i]
	if p.has("crown") and fiefs.live():
		return bool(p["crown"])
	return is_crown(String(p["province_id"]))

## Fief ids on crown land, in a stable order (for L1 / R1).
func crown_fiefs() -> Array[String]:
	var out: Array[String] = []
	for f: Dictionary in fief_list:
		for i: int in _parcel_indices(f.get("parcel_ids", []) as Array):
			if _crown_parcel(i):
				out.append(String(f["id"]))
				break
	return out

func enter_divide() -> void:
	mode = Mode.DIVIDE
	_glide = false
	selected_key = ""
	edit_fief_id = ""
	draft.clear()
	hover_parcel = terrain.parcel_at_world(Vector2(focus.x, focus.z))
	zoom = minf(zoom, 60.0)
	_flash.clear()
	hud.set_footer(DIVIDE_FOOTER)
	hud.show_card({})
	_editor_dirty = true
	_update_divide_banner("Move over your crown lands and mark out a new fief.")
	EventBus.player_action.emit(&"divide_mode", "")
	AudioDirector.ui(&"page")
	Haptics.pulse(&"confirm")

func exit_mode() -> void:
	mode = Mode.NORMAL
	draft.clear()
	edit_fief_id = ""
	march_army_id = ""
	terrain.set_editor(false, Color.WHITE)
	terrain.set_parcel_states(PackedFloat32Array())
	fx.hide_preview()
	hud.show_mode("", "")
	hud.set_footer(RealmHUD.NORMAL_FOOTER)
	hud.show_petition(_has_campaign() and Game.has_pending_petition())
	AudioDirector.ui(&"back")
	_update_card()

func _draft_color() -> Color:
	if edit_fief_id != "" and fief_index.has(edit_fief_id):
		return _fief_color(fief_list[int(fief_index[edit_fief_id])], int(fief_index[edit_fief_id]))
	return FIEF_PALETTE[fief_list.size() % FIEF_PALETTE.size()]

func _update_divide_banner(status: String, bad: bool = false) -> void:
	var title: String = "Divide Lands · New Fief"
	if edit_fief_id != "" and fief_index.has(edit_fief_id):
		var f: Dictionary = fief_list[int(fief_index[edit_fief_id])]
		title = "Divide Lands · %s" % String(f.get("name", "Fief"))
	hud.show_mode(title, "Cross marks or unmarks a parcel; a fief must be one connected piece of crown land. "
		+ "L1 / R1 switch fiefs, Triangle grants lordship.", _draft_color().lightened(0.25))
	var n: int = draft.size()
	hud.set_mode_status(status if status != "" else "%d parcel%s marked" % [n, "" if n == 1 else "s"], bad)

func _divide_input(event: InputEvent) -> bool:
	if event.is_action_pressed(&"back"):
		exit_mode()
	elif event.is_action_pressed(&"confirm"):
		toggle_parcel(hover_parcel)
	elif event.is_action_pressed(&"tab_next"):
		cycle_fief(1)
	elif event.is_action_pressed(&"tab_prev"):
		cycle_fief(-1)
	elif event.is_action_pressed(&"action_triangle"):
		grant_lordship()
	else:
		return false
	return true

## Adds / removes a parcel from the fief being drawn. Returns false (and
## flashes the parcel red) when the change is not allowed.
func toggle_parcel(i: int) -> bool:
	if i < 0:
		return _reject(i, "That is open water.")
	var p: Dictionary = terrain.parcels[i]
	if not _crown_parcel(i):
		return _reject(i, "Only crown land can be granted.")
	if bool(p.get("seat", false)):
		return _reject(i, "The seat itself stays with the crown.")
	var other: String = String(p.get("fief_id", ""))
	if draft.has(i):
		var rest: Array[int] = draft.duplicate()
		rest.erase(i)
		if not RealmParcels.is_contiguous(rest, terrain.parcel_adj):
			return _reject(i, "That would split the fief in two.")
		draft = rest
	else:
		if other != "" and other != edit_fief_id:
			return _reject(i, "Already held by another lord.")
		if not draft.is_empty():
			var touches: bool = false
			for n: int in terrain.parcel_adj[i]:
				if draft.has(n):
					touches = true
					break
			if not touches:
				return _reject(i, "A fief must be one connected piece of land.")
		draft.append(i)
	AudioDirector.ui(&"snap")
	Haptics.pulse(&"snap")
	_editor_dirty = true
	_update_divide_banner("")
	EventBus.player_action.emit(&"parcel_marked", String(p.get("id", "")))
	return true

func _reject(i: int, why: String) -> bool:
	if i >= 0:
		_flash[i] = 0.6
	_editor_dirty = true
	AudioDirector.ui(&"error")
	Haptics.pulse(&"bad")
	_update_divide_banner(why, true)
	return false

func cycle_fief(step: int) -> void:
	var ids: Array[String] = crown_fiefs()
	ids.push_front("")      # the "new fief" slot
	var idx: int = posmod(ids.find(edit_fief_id) + step, ids.size())
	edit_fief_id = ids[idx]
	draft.clear()
	if edit_fief_id != "":
		var f: Dictionary = fief_list[int(fief_index[edit_fief_id])]
		draft = _parcel_indices(f.get("parcel_ids", []) as Array)
		if not draft.is_empty():
			var c: Vector3 = _fief_center(f)
			focus = Vector3(c.x, focus.y, c.z)
	_editor_dirty = true
	AudioDirector.ui(&"move")
	_update_divide_banner("")

## Saves the drawn borders and opens the grant ceremony for the fief.
func grant_lordship() -> String:
	if draft.is_empty():
		_reject(-1, "Mark at least one parcel first.")
		return ""
	if not RealmParcels.is_contiguous(draft, terrain.parcel_adj):
		_reject(draft[0], "A fief must be one connected piece of land.")
		return ""
	var ids: Array[String] = []
	for i: int in draft:
		ids.append(String(terrain.parcels[i]["id"]))
	# In a campaign the Grant a Fief overlay carves and invests new land itself.
	if fiefs.live() and edit_fief_id == "":
		Haptics.pulse(&"decree")
		AudioDirector.ui(&"decree")
		_update_divide_banner("Choose a lord and the terms.")
		Overlays.open(&"grant_fief", {"parcel_ids": ids, "on_done": _on_fief_granted})
		return "grant_fief"
	var res: Dictionary
	var id: String = edit_fief_id
	if id == "":
		res = fiefs.create(ids)
		id = String(res.get("fief_id", ""))
	else:
		res = fiefs.edit(id, ids)
	if not bool(res.get("ok", id != "")) or id == "":
		_reject(-1, String(res.get("message", "The lands could not be granted.")))
		return ""
	Haptics.pulse(&"decree")
	AudioDirector.ui(&"decree")
	edit_fief_id = id
	_refresh_fiefs(true)
	_update_divide_banner("Borders sealed. Choose a lord.")
	if fiefs.live():
		Overlays.open(&"grant_fief", {"fief_id": id, "on_done": _on_fief_granted})
	else:
		Overlays.toast("The lands are marked out.", &"info")
	return id

func _on_fief_granted(fief_id: String) -> void:
	edit_fief_id = fief_id
	_refresh_fiefs(true)
	if mode == Mode.DIVIDE:
		draft.clear()
		if fief_index.has(fief_id):
			draft = _parcel_indices(fief_list[int(fief_index[fief_id])].get("parcel_ids", []) as Array)
		_editor_dirty = true
		_update_divide_banner("Lordship granted.")

func _update_editor_visuals(delta: float) -> void:
	for k: Variant in _flash.keys():
		var t: float = float(_flash[k]) - delta
		if t <= 0.0:
			_flash.erase(k)
		else:
			_flash[k] = t
		_editor_dirty = true
	var hv: int = terrain.parcel_at_world(Vector2(focus.x, focus.z))
	if hv != hover_parcel:
		hover_parcel = hv
		_editor_dirty = true
		if hv >= 0:
			Haptics.pulse(&"tick", 0.5)
	if not _editor_dirty:
		return
	_editor_dirty = false
	var st: PackedFloat32Array = PackedFloat32Array()
	st.resize(terrain.parcels.size())
	for i: int in draft:
		st[i] = 1.0
	if hover_parcel >= 0:
		st[hover_parcel] = 4.0 if draft.has(hover_parcel) else 2.0
	for k: Variant in _flash:
		# Flash blinks between invalid and its normal state.
		if fmod(float(_flash[k]), 0.2) > 0.08:
			st[int(k)] = 3.0
	terrain.set_parcel_states(st)
	terrain.set_editor(true, _draft_color())

# ============================================================ March

func enter_march(army_id: String) -> void:
	var a: Dictionary = _army(army_id)
	if a.is_empty() or String(a.get("owner", "")) != "player":
		return
	mode = Mode.MARCH
	march_army_id = army_id
	march_dest_key = ""
	_march_last = Vector3.INF
	_glide = false
	hud.set_footer(MARCH_FOOTER)
	hud.show_card({})
	hud.show_mode("March · %s" % String(a.get("name", "Your Host")),
		"Move the marker to a destination. Seats pull the marker in.", Color(1.0, 0.86, 0.5))
	hud.set_mode_status("Choose a destination")
	AudioDirector.ui(&"page")
	Haptics.pulse(&"confirm")
	EventBus.player_action.emit(&"march_mode", army_id)

func _march_input(event: InputEvent) -> bool:
	if event.is_action_pressed(&"back"):
		exit_mode()
	elif event.is_action_pressed(&"confirm"):
		confirm_march()
	else:
		return false
	return true

func _march_target() -> Vector2:
	if march_dest_key != "":
		var sp: Vector3 = _seat_pos(march_dest_key)
		return terrain.world_to_map(Vector2(sp.x, sp.z))
	return terrain.world_to_map(Vector2(focus.x, focus.z))

func _update_march_preview() -> void:
	if focus.distance_to(_march_last) < 0.5:
		return
	_march_last = focus
	var a: Dictionary = _army(march_army_id)
	if a.is_empty():
		exit_mode()
		return
	march_dest_key = _nearest_seat(focus, SNAP_RADIUS)
	var from: Vector2 = a.get("pos", Vector2.ZERO) as Vector2
	var to: Vector2 = _march_target()
	var parcel: int = terrain.parcel_at_world(terrain.map_to_world(to))
	var land: bool = terrain.height_at(terrain.map_to_world(to)) > 0.05 and (march_dest_key != "" or parcel >= 0)
	march_dest_id = march_dest_key if march_dest_key != "" else (String(terrain.parcels[parcel]["id"]) if parcel >= 0 else "")
	var route: PackedVector3Array = terrain.world_path(PackedVector2Array([from, to]))
	var from_id: String = String(a.get("parcel_id", ""))
	if from_id == "" and String(a.get("state", "")) == "garrison":
		from_id = PLAYER_CAPITAL_KEY
	march_eta = fiefs.eta_days(from_id, march_dest_id, from, to)
	var where: String = ""
	if march_dest_key != "":
		where = String((_labels[march_dest_key]["name"] as Label3D).text)
	elif parcel >= 0:
		where = String(terrain.parcels[parcel].get("name", ""))
	var eta_text: String = "%d day%s" % [march_eta, "" if march_eta == 1 else "s"]
	fx.show_preview(route, Color(1.0, 0.86, 0.5) if land else Color(0.95, 0.4, 0.35), eta_text if land else "")
	if not land:
		hud.set_mode_status("The host cannot march into the sea.", true)
	else:
		hud.set_mode_status(("To %s · %s" % [where, eta_text]) if where != "" else ("Open country · %s" % eta_text))

func confirm_march() -> bool:
	var a: Dictionary = _army(march_army_id)
	if a.is_empty():
		exit_mode()
		return false
	_march_last = Vector3.INF
	_update_march_preview()
	var to: Vector2 = _march_target()
	if march_dest_id == "" or terrain.height_at(terrain.map_to_world(to)) <= 0.05:
		AudioDirector.ui(&"error")
		Haptics.pulse(&"bad")
		return false
	if fiefs.live():
		# Army Orders confirms troops / general and sends the host.
		var dest: String = march_dest_id
		var aid: String = march_army_id
		exit_mode()
		Overlays.open(&"army_orders", {"army_id": aid, "dest_id": dest})
		return true
	var res: Dictionary = fiefs.dispatch(march_army_id, march_dest_id, to)
	if not bool(res.get("ok", false)):
		AudioDirector.ui(&"error")
		hud.set_mode_status(String(res.get("message", "The host will not march.")), true)
		return false
	Haptics.pulse(&"horn", 0.6)
	AudioDirector.ui(&"decree")
	var msg: String = String(res.get("message", ""))
	Overlays.toast(msg if msg != "" else "%s marches." % String(a.get("name", "The host")), &"info")
	exit_mode()
	_refresh_living(false)
	return true

# ============================================================ per-frame

func _process(delta: float) -> void:
	if terrain == null:
		return
	terrain.update_clouds(delta)
	if not _blocked():
		var mv: Vector2 = InputSetup.move_vector()
		if mv.length() > 0.05:
			_glide = false
			var basis_yaw: Basis = Basis(Vector3.UP, deg_to_rad(yaw))
			var dir: Vector3 = basis_yaw * Vector3(mv.x, 0, mv.y)
			# Response curve: precise near the centre, fast at full tilt.
			var speed: float = CURSOR_SPEED * (zoom / ZOOM_DEFAULT) * (0.35 + 0.65 * mv.length() * mv.length())
			focus += dir.normalized() * minf(mv.length(), 1.0) * speed * delta
			var half: Vector2 = terrain.extent() * 0.5 - Vector2(6, 6)
			focus.x = clampf(focus.x, -half.x, half.x)
			focus.z = clampf(focus.z, -half.y, half.y)
			if mode == Mode.NORMAL:
				var near: String = _nearest_selectable(focus, SNAP_RADIUS)
				if near != selected_key:
					select(near)
		elif selected_key != "" and mode == Mode.NORMAL:
			_glide = true
		var z: float = InputSetup.zoom_axis()
		if absf(z) > 0.05:
			# Exponential zoom feels even across the whole range.
			zoom = clampf(zoom * exp(-z * 1.6 * delta), ZOOM_MIN, ZOOM_MAX)
		var cv: Vector2 = InputSetup.cam_vector()
		if cv.length() > 0.05:
			yaw = clampf(yaw - cv.x * 60.0 * delta, -YAW_LIMIT, YAW_LIMIT)
			pitch = clampf(pitch + cv.y * 40.0 * delta, 36.0, 76.0)
		_report_camera_use(delta, mv.length() > 0.3, absf(z) > 0.3, cv.length() > 0.3)
	if _glide and selected_key != "":
		var target: Vector3 = _selected_pos()
		focus = focus.lerp(Vector3(target.x, focus.y, target.z), 1.0 - exp(-delta * 6.0))
	focus.y = lerpf(focus.y, terrain.surface_at(Vector2(focus.x, focus.z)), 1.0 - exp(-delta * 8.0))
	match mode:
		Mode.DIVIDE:
			_update_editor_visuals(delta)
		Mode.MARCH:
			_update_march_preview()
	_update_camera(delta)
	_update_cursor()
	_scale_labels()
	_scale_atmosphere()

## Tells the guided tutorial the player is moving the camera (about twice a
## second while a stick or trigger is held).
func _report_camera_use(delta: float, pan: bool, zooming: bool, orbit: bool) -> void:
	var names: Array[StringName] = [&"camera_pan", &"camera_zoom", &"camera_orbit"]
	var used: Array[bool] = [pan, zooming, orbit]
	for i: int in 3:
		if not used[i]:
			continue
		_tut_use[i] += delta
		if _tut_use[i] >= 0.5:
			_tut_use[i] = 0.0
			EventBus.player_action.emit(names[i], "")

## World point for a tutorial highlight: a seat key ("capital", a province id,
## "rival_capital"), "army:<id>", or "army:rival" (the nearest enemy host).
func tutorial_anchor(id: String) -> Vector3:
	if id.begins_with(ARMY_PREFIX):
		var aid: String = id.trim_prefix(ARMY_PREFIX)
		if aid == "rival":
			aid = ""
			for a: Dictionary in fiefs.armies():
				if String(a.get("owner", "")) == "rival":
					aid = String(a.get("id", ""))
					break
		if aid == "" or fx == null:
			return Vector3.INF
		return fx.host_position(aid)
	if _seat(id).is_empty():
		return Vector3.INF
	return _seat_pos(id)

func _update_camera(delta: float) -> void:
	if camera == null:
		return
	var b: Basis = Basis(Vector3.UP, deg_to_rad(yaw)) * Basis(Vector3.RIGHT, -deg_to_rad(pitch))
	# Look slightly in front of the focus so the selection sits above the card.
	var look: Vector3 = focus + Basis(Vector3.UP, deg_to_rad(yaw)) * Vector3(0, 0, zoom * 0.12)
	var target_pos: Vector3 = look + b * Vector3(0, 0, zoom)
	var t: float = 1.0 if delta >= 1.0 else 1.0 - exp(-delta * 7.0)
	camera.position = camera.position.lerp(target_pos, t)
	camera.look_at(camera.position + (look - target_pos), Vector3.UP)
	_update_canopy_fade()

## Close in, the canopy between the camera and the ground thins away
## (dithered, in the tree materials) so the ground, armies and markers under
## the focus stay visible. Off from a mid zoom out.
var _canopy_fade: Vector2 = Vector2(-1.0, -1.0)
func _update_canopy_fade() -> void:
	var d: float = camera.position.distance_to(focus)
	var k: float = 1.0 - smoothstep(CANOPY_FADE_ZOOM * 0.6, CANOPY_FADE_ZOOM, d)
	var f: Vector2 = Vector2(d * 0.62, d * 0.9) * k
	if f.distance_to(_canopy_fade) < 0.05:
		return
	_canopy_fade = f
	Foliage.set_near_fade(&"realm", f.x, f.y)

func _update_cursor() -> void:
	if cursor == null:
		return
	var snapped_to: bool = selected_key != "" and mode == Mode.NORMAL
	var p: Vector3 = _selected_pos() if snapped_to and _glide else focus
	if mode == Mode.MARCH and march_dest_key != "":
		p = _seat_pos(march_dest_key)
	cursor.position = Vector3(p.x, terrain.surface_at(Vector2(p.x, p.z)) + 0.15, p.z)
	var base: float = clampf(zoom / 40.0, 0.5, 5.0)
	var s: float = base * (2.6 if snapped_to or march_dest_key != "" else 1.0)
	cursor.scale = cursor.scale.lerp(Vector3.ONE * s, 0.2)
	cursor.visible = mode != Mode.DIVIDE or hover_parcel < 0

func label_scale() -> float:
	return clampf(zoom / 38.0, 0.35, 5.5)

func _scale_labels() -> void:
	var k: float = label_scale()
	terrain.material.set_shader_parameter(&"line_scale", clampf(zoom / 55.0, 0.35, 3.2))
	for key: Variant in _labels:
		var e: Dictionary = _labels[key]
		var sel: bool = String(key) == selected_key
		var nl: Label3D = e["name"]
		nl.scale = Vector3.ONE * k * (1.12 if sel else 1.0)
		nl.modulate = Color(1.0, 0.86, 0.50) if sel else Color(0.97, 0.92, 0.80)
		var sub: Label3D = e["sub"]
		sub.scale = Vector3.ONE * k
		sub.visible = zoom < 170.0 or sel
		if e.has("meter"):
			var m: MeshInstance3D = e["meter"]
			m.visible = zoom < 170.0 or sel
			var mm: ShaderMaterial = m.material_override as ShaderMaterial
			mm.set_shader_parameter(&"size_scale", k)
			mm.set_shader_parameter(&"lift", -2.05 * k)
	# Parcel names fade in when zoomed in (always on while dividing lands).
	var pa: float = 1.0 if mode == Mode.DIVIDE else clampf((PARCEL_LABEL_ZOOM - zoom) / 12.0, 0.0, 1.0)
	var pk: float = clampf(zoom / 38.0, 0.4, 1.6)
	for l: Label3D in _parcel_labels:
		l.visible = pa > 0.01 and l.text != ""
		if l.visible:
			l.modulate.a = pa * 0.9
			l.outline_modulate.a = pa * 0.9
			l.scale = Vector3.ONE * pk
	for id: Variant in castles:
		var c: RealmCastle = castles[id]
		c.label.scale = Vector3.ONE * (k / CASTLE_SCALE) * 0.9
		c.sub.scale = c.label.scale
		c.sub.visible = zoom < 120.0
	fx.label_scale = k * 0.9
	fx.labels_visible = zoom < 130.0
	_declutter()

# ============================================================ label declutter

var _dc_alpha: Dictionary = {}     # Label3D -> shown fraction (eased)

## Screen-space declutter: labels claim screen space by importance (selected >
## capitals > seats > ETAs > hosts > castles > parcels). A label that would
## overlap a more important one, or a HUD panel, tries a nudge (small labels
## only) and otherwise fades out. Sub-lines and meters follow their label.
func _declutter() -> void:
	if camera == null or not camera.is_inside_tree():
		return
	var entries: Array[Array] = []    # [prio, Label3D, followers, movable]
	for key: Variant in _labels:
		var e: Dictionary = _labels[key]
		var prio: float = 100.0
		if String(key) == PLAYER_CAPITAL_KEY:
			prio = 120.0
		elif String(key) == RIVAL_CAPITAL_KEY:
			prio = 110.0
		if String(key) == selected_key:
			prio = 200.0
		var fol: Array[Node3D] = [e["sub"] as Node3D]
		if e.has("meter"):
			fol.append(e["meter"] as Node3D)
		entries.append([prio, e["name"], fol, false])
	for id: Variant in fx.hosts:
		var h: Dictionary = fx.hosts[id]
		var mine: bool = String((h.get("data", {}) as Dictionary).get("owner", "")) == "player"
		var sel: bool = selected_key == ARMY_PREFIX + String(id)
		entries.append([190.0 if sel else (75.0 if mine else 65.0), h["name"], [h["sub"] as Node3D] as Array[Node3D], false])
		entries.append([85.0, h["eta"], [] as Array[Node3D], false])
	for id: Variant in castles:
		var c: RealmCastle = castles[id]
		entries.append([60.0, c.label, [c.sub as Node3D] as Array[Node3D], false])
	for l: Label3D in _parcel_labels:
		entries.append([10.0, l, [] as Array[Node3D], true])
	entries.sort_custom(func(x: Array, y: Array) -> bool: return float(x[0]) > float(y[0]))

	var taken: Array[Rect2] = hud.reserved_rects() if hud != null else ([] as Array[Rect2])
	var vp: Vector2 = get_viewport().get_visible_rect().size
	var screen: Rect2 = Rect2(Vector2.ZERO, vp)
	for en: Array in entries:
		var l: Label3D = en[1]
		var fol: Array[Node3D] = en[2]
		var want: bool = l.visible and l.text != ""
		var ok: bool = false
		if want:
			var tries: Array[float] = [0.0]
			if bool(en[3]):
				tries = [0.0, 70.0, -70.0]
			for dy: float in tries:
				var r: Rect2 = _label_rect(l, dy)
				if r.size == Vector2.ZERO or not screen.intersects(r):
					break
				for f: Node3D in fol:
					var fl: Label3D = f as Label3D
					if fl != null and fl.visible and fl.text != "":
						var fr: Rect2 = _label_rect(fl, dy)
						if fr.size != Vector2.ZERO:
							r = r.merge(fr)
				var clear: bool = true
				for t: Rect2 in taken:
					if t.intersects(r):
						clear = false
						break
				if clear:
					taken.append(r)
					ok = true
					if bool(en[3]):
						l.offset = Vector2(0, dy)
					break
		var cur: float = float(_dc_alpha.get(l, 1.0))
		cur = move_toward(cur, 1.0 if ok else 0.0, get_process_delta_time() * 5.0)
		_dc_alpha[l] = cur
		_dc_fade(l, cur)
		for f: Node3D in fol:
			_dc_fade(f, cur)

var _dc_base: Dictionary = {}      # Label3D -> [base alpha, base outline alpha, written alpha, written outline alpha]

## Fades a decluttered label through its modulate alpha (GeometryInstance3D
## transparency is not honoured by Label3D on every renderer). Other code may
## reset the alpha each frame; that new value becomes the base.
func _dc_fade(n: Node3D, cur: float) -> void:
	var l: Label3D = n as Label3D
	if l == null:
		var g: GeometryInstance3D = n as GeometryInstance3D
		if g != null and cur < 0.5:
			g.visible = false
		return
	var b: Array = _dc_base.get(l, [1.0, 1.0, -1.0, -1.0])
	if not is_equal_approx(l.modulate.a, float(b[2])):
		b[0] = l.modulate.a
	if not is_equal_approx(l.outline_modulate.a, float(b[3])):
		b[1] = l.outline_modulate.a
	l.modulate.a = float(b[0]) * cur
	l.outline_modulate.a = float(b[1]) * cur
	b[2] = l.modulate.a
	b[3] = l.outline_modulate.a
	_dc_base[l] = b

## Approximate screen rect of a billboard label.
func _label_rect(l: Label3D, extra_dy: float) -> Rect2:
	var pos: Vector3 = l.global_position
	if camera.is_position_behind(pos):
		return Rect2()
	var sp: Vector2 = camera.unproject_position(pos)
	var right: Vector2 = camera.unproject_position(pos + camera.global_basis.x)
	var ppw: float = sp.distance_to(right)            # screen px per world unit at the label
	var unit: float = l.pixel_size * l.global_basis.get_scale().y * ppw  # screen px per label pixel
	var h: float = float(l.font_size) * unit * 1.05
	var w: float = float(l.text.length()) * float(l.font_size) * 0.62 * unit
	var c: Vector2 = sp - Vector2(l.offset.x, l.offset.y + extra_dy) * unit
	var r: Rect2 = Rect2(c - Vector2(w, h) * 0.5, Vector2(w, h))
	return r.grow(4.0)

# ============================================================ events

func _on_speed_changed(_spd: int) -> void:
	if hud != null:
		hud.set_speed(RealmClock.chosen_speed())

func _on_day_passed(_day: int) -> void:
	if not fiefs.live_armies() and not _has_campaign():
		fiefs.tick_local_day()
	if hud != null and is_inside_tree():
		hud.set_date(_date_text())
		_refresh_living(false)
		if selected_key.begins_with(ARMY_PREFIX):
			_update_card()

func _on_living_changed() -> void:
	if is_inside_tree():
		_refresh_fiefs(true)
		_refresh_living(false)
	else:
		_dirty = true

func _on_resources_changed() -> void:
	if hud != null and is_inside_tree():
		hud.set_resources_fallback(_resources())

func _on_province_changed(_id: String) -> void:
	if is_inside_tree():
		refresh()
	else:
		_dirty = true

func _on_province_absorbed(id: String, by_house: String) -> void:
	var p: Dictionary = Game.get_province(id) if _has_campaign() else _provinces.get(id, {})
	var nm: String = String(p.get("name", id))
	if by_house == "player":
		Overlays.toast("%s swears fealty to your house." % nm, &"good")
		Haptics.pulse(&"decree")
	else:
		Overlays.toast("%s has fallen to %s." % [nm, String(_rival().get("house_name", "the Rival"))], &"bad")
		Haptics.pulse(&"bad")
	_on_province_changed(id)

func _on_campaign_loaded() -> void:
	if is_inside_tree():
		refresh()
	else:
		_dirty = true

func _on_petition_arrived(_petition_id: String) -> void:
	Overlays.toast("A sealed letter arrives.  R1: The Docket", &"info")
	if hud != null:
		hud.show_petition(true)

func _on_petition_resolved(_petition_id: String, _choice: int) -> void:
	if hud != null:
		hud.show_petition(_has_campaign() and Game.has_pending_petition())

func _on_rival_action(text: String) -> void:
	Overlays.toast(text, &"bad")
	var low: String = text.to_lower()
	if is_inside_tree() and not fiefs.live_armies() and ("troop" in low or "army" in low or "levy" in low or "raise" in low or "march" in low):
		march_rival_army()

func _on_battle_requested(_setup: Dictionary) -> void:
	AudioDirector.sfx_2d(&"horn")
	Haptics.pulse(&"horn")

## Sends a rival-coloured column out along a road from the rival seat (used
## until the Simulation reports real armies).
func march_rival_army() -> void:
	var start: Vector3 = _seat_pos(RIVAL_CAPITAL_KEY)
	var best: PackedVector3Array = PackedVector3Array()
	for path: PackedVector3Array in terrain.road_paths:
		if path.is_empty():
			continue
		if Vector2(path[0].x - start.x, path[0].z - start.z).length() < 4.0:
			best = path
			break
		if Vector2(path[path.size() - 1].x - start.x, path[path.size() - 1].z - start.z).length() < 4.0:
			best = path.duplicate()
			best.reverse()
			break
	if best.is_empty():
		var to: Vector3 = _seat_pos(PLAYER_CAPITAL_KEY)
		best = terrain.world_path(PackedVector2Array([terrain.world_to_map(Vector2(start.x, start.z)),
			terrain.world_to_map(Vector2(to.x, to.z))]))
	var c: Dictionary = _colors("rival")
	fx.march(best, c["primary"] as Color, c["secondary"] as Color, terrain.surface_at)

# ============================================================ test helpers

func speed_widget_index() -> int:
	return hud.active_speed_index() if hud != null else -1

func banner_color(key: String) -> Color:
	var arr: Array[RealmBanner] = _banners.get(key, [] as Array[RealmBanner])
	return arr[0].primary() if not arr.is_empty() else Color.BLACK
