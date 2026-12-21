extends Node3D
## The Compact Realm Map: a 3D hex diorama of the realm, province selection,
## camera, time controls and the realm HUD.
##
## CONTROLS (DualSense / keyboard fallback)
##   Left stick (WASD)     move the focus cursor; selection snaps to the
##                         nearest seat when close (magnetic)
##   D-pad left/right      cycle provinces & capitals directly
##   R2 / L2 (R / T)       zoom in / out
##   Right stick (IJKL)    orbit slightly / tilt
##   Cross (Enter)         open the selected province (Overlays &"province");
##                         on your capital: enter the city
##   Square (F)            on your capital: Enter Capital; elsewhere: Royal Codex
##   L3 (G)                Royal Codex (houses, people, loyalties)
##   Triangle (Tab)        Enter Capital from anywhere
##   D-pad up / down       Council / Edicts
##   R1 (E)                Throne Room (prompt pulses when a petition waits)
##   Create/Touchpad (M)   cycle speed Paused > 1x > 2x > 4x
##   R3 (H)                quick pause toggle
##   Options (P)           pause menu
##
## SceneRouter parks this node (removed from the tree, not freed) while in the
## City or a Battle. Camera and selection live in member variables and survive;
## _enter_tree refreshes everything from Game.

## Seat keys match the Simulation's capital ids (Game.get_capitals()).
const PLAYER_CAPITAL_KEY: String = "capital"
const RIVAL_CAPITAL_KEY: String = "rival_capital"

const SNAP_RADIUS: float = 4.2
const CURSOR_SPEED: float = 16.0
const ZOOM_MIN: float = 14.0
const ZOOM_MAX: float = 64.0
const ZOOM_DEFAULT: float = 40.0
const PITCH_DEFAULT: float = 54.0
const YAW_LIMIT: float = 35.0

const VARIANT_HUES: Dictionary = {
	"blue": Color(0.20, 0.40, 0.80), "red": Color(0.78, 0.18, 0.18),
	"green": Color(0.22, 0.60, 0.30), "yellow": Color(0.90, 0.72, 0.22),
}

# --- state that survives parking -------------------------------------------
var selected_key: String = ""
var focus: Vector3 = Vector3.ZERO
var zoom: float = ZOOM_DEFAULT
var yaw: float = 0.0
var pitch: float = PITCH_DEFAULT

# --- nodes -----------------------------------------------------------------
var terrain: RealmTerrain
var camera: Camera3D
var hud: RealmHUD
var fx: RealmFx
var cursor: MeshInstance3D
var _cursor_mat: ShaderMaterial

var seats: Array[Dictionary] = []          # see RealmTerrain
var cycle_order: Array[String] = []
var _labels: Dictionary = {}               # key -> {"name": Label3D, "sub": Label3D, "meter": MeshInstance3D, "ring": MeshInstance3D}
var _banners: Dictionary = {}              # key -> Array[RealmBanner]
var _owners: Dictionary = {}               # key -> owner string
var _provinces: Dictionary = {}            # id -> Dictionary (latest)
var _built: bool = false
var _dirty: bool = false
var _glide: bool = false
var _hinted_loyalty: bool = false
var _hinted_dispatch: bool = false
var _seen_enter: int = 0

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
	var v: Variant = d.get("map_pos", Vector2(30, 60) if side == "player" else Vector2(75, 30))
	if v is Array:
		var a: Array = v
		return Vector2(float(a[0]), float(a[1]))
	return v as Vector2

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

## All lighting / environment lives here (a shared Atmosphere helper may
## replace this function at integration).
func _build_environment() -> void:
	var we: WorldEnvironment = WorldEnvironment.new()
	we.name = "WorldEnvironment"
	var env: Environment = Environment.new()
	var sky: Sky = Sky.new()
	var sm: ProceduralSkyMaterial = ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.20, 0.24, 0.30)
	sm.sky_horizon_color = Color(0.62, 0.52, 0.42)
	sm.ground_horizon_color = Color(0.40, 0.34, 0.28)
	sm.ground_bottom_color = Color(0.10, 0.09, 0.08)
	sm.sun_angle_max = 18.0
	sm.sky_energy_multiplier = 0.9
	sky.sky_material = sm
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.55
	env.ambient_light_sky_contribution = 0.85
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.05
	env.tonemap_white = 6.0
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_light_color = Color(0.46, 0.42, 0.38)
	env.fog_light_energy = 0.9
	env.fog_depth_begin = 38.0
	env.fog_depth_end = 120.0
	env.fog_depth_curve = 1.4
	env.fog_sky_affect = 0.35
	env.fog_sun_scatter = 0.25
	env.glow_enabled = true
	env.glow_intensity = 0.7
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 1.0
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.ssao_enabled = true
	env.ssao_radius = 1.2
	env.ssao_intensity = 1.6
	env.adjustment_enabled = true
	env.adjustment_saturation = 0.92
	env.adjustment_contrast = 1.06
	we.environment = env
	add_child(we)

	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-24.0, -62.0, 0.0)
	sun.light_color = Color(1.0, 0.85, 0.66)
	sun.light_energy = 1.4
	sun.shadow_enabled = true
	sun.shadow_bias = 0.04
	sun.shadow_normal_bias = 1.2
	sun.directional_shadow_max_distance = 110.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.shadow_blur = 1.2
	add_child(sun)
	var fill: DirectionalLight3D = DirectionalLight3D.new()
	fill.name = "SkyFill"
	fill.rotation_degrees = Vector3(-55.0, 120.0, 0.0)
	fill.light_color = Color(0.55, 0.62, 0.75)
	fill.light_energy = 0.22
	fill.shadow_enabled = false
	add_child(fill)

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
		if region >= RealmTerrain.MAX_REGIONS:
			push_warning("Realm map: more provinces than supported regions")
			break
		var mp: Vector2 = p.get("map_pos", Vector2(50, 50)) as Vector2
		seats.append(_make_seat(String(p["id"]), &"province", String(p.get("owner", "independent")), terrain_for(p), mp, region))
		_provinces[String(p["id"])] = p
		region += 1
	_assign_variants()

	terrain = RealmTerrain.new()
	terrain.name = "Terrain"
	add_child(terrain)
	terrain.build(seats)

	fx = RealmFx.new()
	fx.name = "Fx"
	add_child(fx)

	for s: Dictionary in seats:
		var key: String = s["key"]
		_owners[key] = s["house"]
		_build_seat_dressing(s)

	var sorted: Array[Dictionary] = seats.duplicate()
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var pa: Vector2 = a["map_pos"]
		var pb: Vector2 = b["map_pos"]
		return pa.x < pb.x)
	for s: Dictionary in sorted:
		cycle_order.append(String(s["key"]))

	_build_cursor()
	camera = Camera3D.new()
	camera.name = "Camera"
	camera.fov = 40.0
	camera.near = 0.3
	camera.far = 300.0
	add_child(camera)
	camera.make_current()

	hud = RealmHUD.new()
	add_child(hud)

	# Birds over the forest / heartland.
	var bi: int = 0
	for s: Dictionary in seats:
		if s["terrain"] == &"forest" or s["terrain"] == &"coast":
			fx.add_birds(_seat_pos(String(s["key"])) + Vector3(2.0, 5.5, -2.0), 4, bi)
			bi += 1

func _make_seat(key: String, kind: StringName, house: String, terr: StringName, mp: Vector2, region: int) -> Dictionary:
	return {"key": key, "kind": kind, "house": house, "terrain": terr, "map_pos": mp, "region": region, "variant": "yellow"}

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

func _build_seat_dressing(s: Dictionary) -> void:
	var key: String = s["key"]
	var base: Vector3 = _seat_pos(key)
	# Banners: one per province seat, two flanking each capital.
	var arr: Array[RealmBanner] = []
	var offsets: Array[Vector3] = [Vector3(0.95, 0, 0.35)]
	if s["kind"] == &"capital":
		offsets = [Vector3(1.05, 0, 0.45), Vector3(-1.05, 0, 0.45)]
	for o: Vector3 in offsets:
		var b: RealmBanner = RealmBanner.new()
		b.position = base + o
		if s["kind"] == &"capital":
			b.scale = Vector3.ONE * 1.15
		terrain.add_child(b)
		var col: Dictionary = _colors(String(s["house"]))
		b.set_colors(col["primary"] as Color, col["secondary"] as Color)
		arr.append(b)
	_banners[key] = arr

	# Floating label (Cinzel, outlined, billboard) + owner line + loyalty meter.
	var font: Font = preload("res://assets/fonts/Cinzel_700Bold.ttf")
	var body: Font = preload("res://assets/fonts/AlegreyaSans_800ExtraBold.ttf")
	var name_l: Label3D = Label3D.new()
	name_l.font = font
	name_l.font_size = 104
	name_l.outline_size = 26
	name_l.outline_modulate = Color(0.05, 0.04, 0.03, 0.95)
	name_l.modulate = Color(0.97, 0.92, 0.80)
	name_l.pixel_size = 0.0115
	name_l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	name_l.no_depth_test = true
	name_l.render_priority = 2
	name_l.outline_render_priority = 1
	name_l.fixed_size = false
	name_l.position = base + Vector3(0, 4.3 if s["kind"] == &"capital" else 3.4, 0)
	terrain.add_child(name_l)
	var sub: Label3D = Label3D.new()
	sub.font = body
	sub.font_size = 64
	sub.outline_size = 18
	sub.outline_modulate = Color(0.05, 0.04, 0.03, 0.95)
	sub.pixel_size = 0.0115
	sub.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sub.no_depth_test = true
	sub.render_priority = 2
	sub.outline_render_priority = 1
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
		pm.size = Vector2(6.4, 6.4)
		ring.mesh = pm
		var rm: ShaderMaterial = ShaderMaterial.new()
		rm.shader = preload("res://scenes/realm/shaders/realm_ring.gdshader")
		rm.set_shader_parameter(&"inner", 0.88)
		rm.set_shader_parameter(&"outer", 0.95)
		rm.set_shader_parameter(&"brightness", 1.1)
		ring.material_override = rm
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ring.position = base + Vector3(0, 0.06, 0)
		terrain.add_child(ring)
		entry["ring"] = ring
	_labels[key] = entry

	# Chimney smoke at towns.
	fx.add_smoke(base + Vector3(-0.3, 1.6 if s["kind"] == &"province" else 3.6, 0.1))
	for c: Vector2i in terrain.seat_ring_cells(key).slice(0, 2):
		var w: Vector2 = RealmHex.to_world(c)
		fx.add_smoke(Vector3(w.x, 1.1, w.y))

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
	if terrain == null or not terrain.seat_cell.has(key):
		return Vector3.ZERO
	var c: Vector2i = terrain.seat_cell[key]
	var w: Vector2 = RealmHex.to_world(c)
	return Vector3(w.x, terrain.cell_height_at(w), w.y)

func _seat(key: String) -> Dictionary:
	for s: Dictionary in seats:
		if s["key"] == key:
			return s
	return {}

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
					sub.text = "Yours" if bool(p.get("absorbed", false)) else "Under your banner"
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
	for b: RealmBanner in (_banners.get(key, [] as Array[RealmBanner]) as Array[RealmBanner]):
		b.set_colors(prim, sec, changed)
	var region: int = s["region"]
	var strength: float = 0.0 if owner == "independent" else 0.16
	terrain.set_region_tint(region, prim, strength)
	var glow: Color = prim.lightened(0.35) if owner != "independent" else Color(0.62, 0.52, 0.34)
	terrain.set_border_color(region, glow)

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
		# Pick the seat nearest the cursor, then step from it.
		var near: String = _nearest_seat(focus, INF)
		idx = cycle_order.find(near)
		if step > 0:
			idx -= 1
		else:
			idx += 1
	idx = posmod(idx + step, cycle_order.size())
	select(cycle_order[idx])
	_glide = true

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

func _update_card() -> void:
	if hud == null:
		return
	if selected_key == "":
		hud.show_card({})
		return
	var s: Dictionary = _seat(selected_key)
	if s.is_empty():
		hud.show_card({})
		return
	var info: Dictionary = {}
	if selected_key == PLAYER_CAPITAL_KEY:
		var house: Dictionary = _player_house()
		info = {"name": String((_capitals()["player"] as Dictionary).get("name", "Your Capital")),
			"owner_text": String(house.get("name", "Your House")),
			"owner_color": _colors("player")["primary"], "loyalty": -1.0,
			"specialty": "The keep, the court and your city.",
			"action_glyph": &"triangle", "action_text": "Enter Capital"}
	elif selected_key == RIVAL_CAPITAL_KEY:
		var rival: Dictionary = _rival()
		info = {"name": String((_capitals()["rival"] as Dictionary).get("name", "Rival Seat")),
			"owner_text": String(rival.get("house_name", "The Rival")),
			"owner_color": _colors("rival")["primary"], "loyalty": -1.0,
			"specialty": String(rival.get("stance_text", "")),
			"action_glyph": &"cross", "action_text": "Rival Seat: Siege & Diplomacy"}
	else:
		var p: Dictionary = _provinces.get(selected_key, {})
		var owner: String = String(p.get("owner", "independent"))
		var owner_text: String = "Independent"
		if owner == "player":
			owner_text = "Yours"
		elif owner == "rival":
			owner_text = String(_rival().get("house_name", "Rival"))
		info = {"name": String(p.get("name", selected_key)), "owner_text": owner_text,
			"owner_color": _colors(owner)["primary"], "loyalty": float(p.get("loyalty", 0.0)),
			"specialty": String(p.get("specialty_text", "")),
			"action_glyph": &"cross", "action_text": "Open Province"}
	hud.show_card(info)

# ============================================================ input

func _blocked() -> bool:
	return Overlays.is_open() or not is_inside_tree()

func _unhandled_input(event: InputEvent) -> void:
	if _blocked() or event.is_echo():
		return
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
		if selected_key == PLAYER_CAPITAL_KEY:
			enter_capital()
		else:
			_open(&"codex")
	elif event.is_action_pressed(&"action_triangle"):
		enter_capital()
	elif event.is_action_pressed(&"stick_l3"):
		_open(&"codex")
	elif event.is_action_pressed(&"tab_next"):
		_open(&"throne_room")
	elif event.is_action_pressed(&"map"):
		RealmClock.cycle_speed()
		AudioDirector.ui(&"page")
	elif event.is_action_pressed(&"stick_r3"):
		RealmClock.toggle_pause()
		Haptics.pulse(&"tick")
	elif event.is_action_pressed(&"menu"):
		_open(&"pause")
	else:
		return
	get_viewport().set_input_as_handled()

func _open(key: StringName) -> void:
	AudioDirector.ui(&"confirm")
	Overlays.open(key)

func activate_selected() -> void:
	if selected_key == "":
		return
	if selected_key == PLAYER_CAPITAL_KEY:
		enter_capital()
	else:
		AudioDirector.ui(&"confirm")
		Haptics.pulse(&"confirm")
		Overlays.open(&"province", {"province_id": selected_key})

func enter_capital() -> void:
	AudioDirector.ui(&"confirm")
	SceneRouter.enter_city()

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
			focus += dir * CURSOR_SPEED * (zoom / ZOOM_DEFAULT) * delta
			var half: Vector2 = terrain.extent() * 0.5 - Vector2(3, 3)
			focus.x = clampf(focus.x, -half.x, half.x)
			focus.z = clampf(focus.z, -half.y, half.y)
			var near: String = _nearest_seat(focus, SNAP_RADIUS)
			if near != selected_key:
				select(near)
		elif selected_key != "":
			_glide = true
		var z: float = InputSetup.zoom_axis()
		if absf(z) > 0.05:
			zoom = clampf(zoom - z * 30.0 * delta, ZOOM_MIN, ZOOM_MAX)
		var cv: Vector2 = InputSetup.cam_vector()
		if cv.length() > 0.05:
			yaw = clampf(yaw - cv.x * 60.0 * delta, -YAW_LIMIT, YAW_LIMIT)
			pitch = clampf(pitch + cv.y * 40.0 * delta, 36.0, 72.0)
	if _glide and selected_key != "":
		var target: Vector3 = _seat_pos(selected_key)
		focus = focus.lerp(Vector3(target.x, focus.y, target.z), 1.0 - exp(-delta * 6.0))
	focus.y = lerpf(focus.y, terrain.cell_height_at(Vector2(focus.x, focus.z)), 1.0 - exp(-delta * 8.0))
	_update_camera(delta)
	_update_cursor()
	_scale_labels()

func _update_camera(delta: float) -> void:
	if camera == null:
		return
	var b: Basis = Basis(Vector3.UP, deg_to_rad(yaw)) * Basis(Vector3.RIGHT, -deg_to_rad(pitch))
	# Look slightly in front of the focus so the selected seat sits above the
	# info card instead of behind it.
	var look: Vector3 = focus + Basis(Vector3.UP, deg_to_rad(yaw)) * Vector3(0, 0, zoom * 0.14)
	var target_pos: Vector3 = look + b * Vector3(0, 0, zoom)
	var t: float = 1.0 if delta >= 1.0 else 1.0 - exp(-delta * 7.0)
	camera.position = camera.position.lerp(target_pos, t)
	camera.look_at(camera.position + (look - target_pos), Vector3.UP)

func _update_cursor() -> void:
	if cursor == null:
		return
	var snapped_to: bool = selected_key != ""
	var p: Vector3 = _seat_pos(selected_key) if snapped_to and _glide else focus
	cursor.position = Vector3(p.x, p.y + 0.08, p.z)
	var s: float = 2.6 if snapped_to else 1.0
	cursor.scale = cursor.scale.lerp(Vector3.ONE * s, 0.2)

func _scale_labels() -> void:
	var k: float = clampf(zoom / ZOOM_DEFAULT, 0.7, 1.22)
	for key: Variant in _labels:
		var e: Dictionary = _labels[key]
		var sel: bool = String(key) == selected_key
		var nl: Label3D = e["name"]
		nl.scale = Vector3.ONE * k * (1.12 if sel else 1.0)
		nl.modulate = Color(1.0, 0.86, 0.50) if sel else Color(0.97, 0.92, 0.80)
		var sub: Label3D = e["sub"]
		sub.scale = Vector3.ONE * k
		if e.has("meter"):
			var m: MeshInstance3D = e["meter"]
			var mm: ShaderMaterial = m.material_override as ShaderMaterial
			mm.set_shader_parameter(&"size_scale", k)
			mm.set_shader_parameter(&"lift", -2.05 * k)

# ============================================================ events

func _on_speed_changed(_spd: int) -> void:
	if hud != null:
		hud.set_speed(RealmClock.chosen_speed())

func _on_day_passed(_day: int) -> void:
	if hud != null and is_inside_tree():
		hud.set_date(_date_text())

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
	Overlays.toast("A petitioner arrives at court.  R1: Throne Room", &"info")
	if hud != null:
		hud.show_petition(true)

func _on_petition_resolved(_petition_id: String, _choice: int) -> void:
	if hud != null:
		hud.show_petition(_has_campaign() and Game.has_pending_petition())

func _on_rival_action(text: String) -> void:
	Overlays.toast(text, &"bad")
	var low: String = text.to_lower()
	if is_inside_tree() and ("troop" in low or "army" in low or "levy" in low or "raise" in low or "march" in low):
		march_rival_army()

func _on_battle_requested(_setup: Dictionary) -> void:
	AudioDirector.sfx_2d(&"horn")
	Haptics.pulse(&"horn")

## Sends a rival-coloured army token along the road leading out of the rival seat.
func march_rival_army() -> void:
	var start: Vector3 = _seat_pos(RIVAL_CAPITAL_KEY)
	var best: PackedVector3Array = PackedVector3Array()
	for path: PackedVector3Array in terrain.road_paths:
		if path.is_empty():
			continue
		if Vector2(path[0].x - start.x, path[0].z - start.z).length() < 1.0:
			best = path
			break
		if Vector2(path[path.size() - 1].x - start.x, path[path.size() - 1].z - start.z).length() < 1.0:
			best = path.duplicate()
			best.reverse()
			break
	if best.is_empty():
		return
	var c: Dictionary = _colors("rival")
	fx.march(best, c["primary"] as Color, c["secondary"] as Color, terrain.cell_height_at)

# ============================================================ test helpers

func speed_widget_index() -> int:
	return hud.active_speed_index() if hud != null else -1

func banner_color(key: String) -> Color:
	var arr: Array[RealmBanner] = _banners.get(key, [] as Array[RealmBanner])
	return arr[0].primary() if not arr.is_empty() else Color.BLACK
