class_name BattleField
extends Node3D
## Live, General-led battle (docs/ARCHITECTURE.md §6).
## setup Dictionary in (SceneRouter.battle_setup, or BattleDevData.test_setup()
## when run straight from the editor) -> result Dictionary out via
## EventBus.battle_finished. Never touches Game during the fight.
##
## The King does not command: each side's General (BattleGeneralAI) fights
## with his doctrine. The player watches with BattleCamera.
##
## Simulation runs at a fixed step (DT) so it is deterministic for a seed and
## testable headless via simulate_seconds(); visuals interpolate per frame.

signal resolved(result: Dictionary)

enum Phase { INTRO, FIGHT, ENDED }

const DT: float = 0.05
const TIME_CAP: float = 480.0
const CELL: float = 3.0
const INTRO_TIME: float = 9.0
## Pacing (tuned so 40-120 a side fight for roughly 3-5 minutes at 1x).
const SWING_MIN: float = 1.9
const SWING_MAX: float = 3.1
const ROUT_AT: float = 13.0
const DMG_MUL: float = 1.2
const LOSS_MORALE: float = 40.0
## Bodies that stay on the field; older ones sink into the mud.
const MAX_CORPSES: int = 150

## Tests set this false before adding to the tree: no meshes, no audio, no HUD.
var visuals: bool = true
var setup: Dictionary = {}
var terrain: BattleTerrain
var regiments: Array[BattleRegiment] = []
var soldiers: Array[BattleSoldier] = []
var generals: Array[BattleSoldier] = [null, null]
var general_fell: Array[bool] = [false, false]
var ais: Array[BattleGeneralAI] = []
var attacking_side: int = 1
var time: float = 0.0
var phase: int = Phase.INTRO
var sim_speed: float = 1.0
var result: Dictionary = {}
var events: Array[Dictionary] = []

var troops: Dictionary = {}
var doctrines: Dictionary = {}
var rng := RandomNumberGenerator.new()
var arrows: BattleArrows
var camera: BattleCamera
var hud: BattleHUD
var fx: BattleFX
var last_block_pos: Vector3 = Vector3.ZERO
var _dust_q: Array[Vector4] = []

var _acc: float = 0.0
var _frame: int = 0
var _hash: Dictionary = {}
var _start_counts: Array[int] = [0, 0]
var _sfx_t: Dictionary = {}
var _hot: Vector3 = Vector3.ZERO
var _hot_w: float = 0.0
var _first_clash: bool = false
var _intro_t: float = 0.0
var _end_t: float = 0.0
var _result_shown: bool = false
var _emitted: bool = false
var _focus_idx: int = -1
var _rings: MultiMesh
var _own_pause: bool = false
var _march_t: float = 0.0
var _names: Array[String] = ["", ""]
var _corpses: Array[BattleSoldier] = []
## Last frame's cost of the fixed-step simulation / visual update (dev_perf.gd).
var perf_step_us: int = 0
var _step_n: int = 0
var perf_vis_us: int = 0

## Resumes from our own fallback pause (when Overlays has no pause screen).
class PauseWatch extends Node:
	var bf: BattleField
	func _unhandled_input(event: InputEvent) -> void:
		if bf == null or not bf._own_pause:
			return
		if event.is_action_pressed(&"menu") or event.is_action_pressed(&"back") or event.is_action_pressed(&"confirm"):
			bf._resume_own_pause()
			get_viewport().set_input_as_handled()

func _ready() -> void:
	if setup.is_empty():
		setup = SceneRouter.battle_setup.duplicate(true) if not SceneRouter.battle_setup.is_empty() else BattleDevData.test_setup()
	_build()

# =================================================================== build

static func _col(v: Variant, fallback: Color) -> Color:
	if v is Color:
		return v as Color
	if v is String and Color.html_is_valid(v as String):
		return Color(v as String)
	return fallback

func side_color(side: int, key: String) -> Color:
	var cols: Dictionary = _side_dict(side).get("colors", {}) as Dictionary
	var fb: Color = (Color(0.2, 0.3, 0.6) if side == 0 else Color(0.6, 0.15, 0.1)) if key == "primary" else Color(0.85, 0.8, 0.6)
	return _col(cols.get(key, null), fb)

func _build() -> void:
	rng.seed = int(setup.get("terrain_seed", 1234))
	troops = BattleDevData.troops()
	doctrines = BattleDevData.doctrines()
	attacking_side = 0 if bool(setup.get("player_attacking", false)) else 1
	terrain = BattleTerrain.new()
	terrain.name = "Terrain"
	add_child(terrain)
	terrain.build(int(setup.get("terrain_seed", 1234)), attacking_side == 1, visuals)
	if visuals:
		_build_environment()
	arrows = BattleArrows.new()
	arrows.name = "Arrows"
	add_child(arrows)
	arrows.setup(self, visuals)
	for side: int in 2:
		_build_army(side)
	_apply_modifiers()
	for side: int in 2:
		var regs: Array[BattleRegiment] = side_regs(side)
		ais[side].deploy(regs)
		for r: BattleRegiment in regs:
			var n: int = r.alive_count()
			for s: BattleSoldier in r.soldiers:
				var p: Vector3 = slot_of(s, n)
				p.y = terrain.height_at(p.x, p.z)
				s.pos = p
				s.prev_pos = p
				s.yaw = r.facing + s.yaw_jit
				s.prev_yaw = s.yaw
				s.position = p
				s.rotation.y = s.yaw
	if not visuals:
		return
	for s: BattleSoldier in soldiers:
		s.build_visual(side_color(s.side, "primary"), side_color(s.side, "secondary"))
	for r: BattleRegiment in regiments:
		_attach_banner(r)
	_build_rings()
	fx = BattleFX.new()
	fx.name = "FX"
	add_child(fx)
	camera = BattleCamera.new()
	camera.name = "CameraRig"
	add_child(camera)
	camera.setup(self)
	var c: Vector3 = _army_center(0)
	camera.snap(c + Vector3(0, 0, -22), 0.0, -0.36, 92.0)
	hud = BattleHUD.new()
	add_child(hud)
	var dn: Array[String] = [_doctrine_name(0), _doctrine_name(1)]
	hud.build(setup, dn)
	var intro: Array[String] = [ais[0].intro_line(), ais[1].intro_line()]
	if bool(setup.get("traitor_gates", false)):
		intro.append("Treachery: a traitor has opened the gates.")
	hud.show_intro(String(setup.get("location_name", "The Field")), intro)
	var pw := PauseWatch.new()
	pw.bf = self
	pw.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(pw)
	AudioDirector.set_ambience(&"battle")
	AudioDirector.play_music(&"battle")
	_update_hud()

func _side_dict(side: int) -> Dictionary:
	return setup.get("player" if side == 0 else "enemy", {}) as Dictionary

func _doctrine_name(side: int) -> String:
	var d: Dictionary = ais[side].doctrine
	return String(d.get("name", String(ais[side].doctrine_id).capitalize()))

func _modifiers() -> Array[String]:
	var out: Array[String] = []
	for m: Variant in (setup.get("modifiers", []) as Array):
		out.append(String(m))
	if bool(setup.get("traitor_gates", false)) and not out.has("traitor_gates"):
		out.append("traitor_gates")
	return out

## Siege flavour from the Simulation: walls steady the defenders; a traitor
## at the gates shakes them.
func _apply_modifiers() -> void:
	var mods: Array[String] = _modifiers()
	var defender: int = 1 - attacking_side
	for r: BattleRegiment in side_regs(defender):
		if mods.has("walls"):
			r.base_morale *= 1.1
		if mods.has("traitor_gates"):
			r.base_morale *= 0.82
		r.morale = r.base_morale
	if mods.has("traitor_gates"):
		_event("traitor", defender, 1.6, "A traitor opened the gates, and the defenders never steadied." if defender == 1
			else "A traitor opened our gates, and the men never steadied.", Vector3.ZERO)

func _build_army(side: int) -> void:
	var sd: Dictionary = _side_dict(side)
	var gen: Dictionary = sd.get("general", {}) as Dictionary
	var doc_id: String = String(gen.get("doctrine", "tactician"))
	var doc: Dictionary = doctrines.get(doc_id, doctrines.get("tactician", {})) as Dictionary
	var skill: float = float(gen.get("skill", 0.5))
	_names[side] = String(gen.get("name", "The General"))
	var ai := BattleGeneralAI.new(side, self, doc_id, doc, skill, _names[side])
	ais.append(ai)
	var models: Dictionary = sd.get("troop_models", sd.get("models", {})) as Dictionary
	var army: Array = sd.get("army", []) as Array
	for entry_v: Variant in army:
		var entry: Dictionary = entry_v as Dictionary
		var tid: String = String(entry.get("troop_id", ""))
		if not troops.has(tid):
			push_warning("Battle: unknown troop id '%s'" % tid)
			continue
		var troop: Dictionary = troops[tid] as Dictionary
		var count: int = int(entry.get("count", 0))
		if count <= 0:
			continue
		var role: String = String(troop.get("role", "infantry"))
		var model: StringName = BattleLook.resolve_model(String(models.get(tid, entry.get("model", troop.get("model", "")))), tid, role, side)
		var nregs: int = maxi(1, int(ceil(float(count) / 16.0)))
		if role == "shock" and ai.w_flank > 0.6 and count >= 10:
			nregs = maxi(2, nregs)
		var base: int = count / nregs
		var extra: int = count % nregs
		for k: int in nregs:
			var c: int = base + (1 if k < extra else 0)
			if c <= 0:
				continue
			var r: BattleRegiment = _new_regiment(side, tid, troop, role, model, c, ai, skill)
			r.display_name = String(troop.get("name", tid.capitalize()))
	# The General himself, with a bigger banner.
	var gtroop: Dictionary = {"id": "general", "role": "general", "hp": 240.0, "attack": 20.0, "defense": 16.0,
		"speed": 1.8, "morale": 100.0, "formations": ["line"], "name": "General"}
	var gen_model: StringName = BattleLook.resolve_model(String(models.get("general", "mrpg_general")), "general", "general", side)
	var gr: BattleRegiment = _new_regiment(side, "general", gtroop, "general", gen_model, 1, ai, skill)
	gr.display_name = _names[side]
	gr.wing = "general"
	generals[side] = gr.soldiers[0]
	generals[side].is_general = true

func _new_regiment(side: int, tid: String, troop: Dictionary, role: String, model: StringName, count: int,
		ai: BattleGeneralAI, skill: float) -> BattleRegiment:
	var r := BattleRegiment.new()
	r.id = regiments.size()
	r.side = side
	r.troop_id = tid
	r.troop = troop
	r.role = role
	for f: Variant in (troop.get("formations", ["line"]) as Array):
		r.allowed_formations.append(String(f))
	# morale_mod (an earned name steadies or shakes the men) and rout_mod
	# (fraction added to the rout threshold) come from the campaign.
	var sd: Dictionary = _side_dict(side)
	var mmod: float = clampf(float(sd.get("morale_mod", 0.0)), -0.5, 0.5)
	var rmod: float = clampf(float(sd.get("rout_mod", 0.0)), -0.5, 0.5)
	r.base_morale = float(troop.get("morale", 60.0)) * (0.85 + 0.3 * skill) * (1.0 + mmod)
	r.morale = r.base_morale
	r.rout_at = (ROUT_AT + 30.0 * clampf(ai.w_rout, -0.3, 0.3)) * (1.0 + rmod)
	r.waver_at = r.rout_at + 18.0
	r.ammo = 18 if role == "ranged" else 0
	r.start_count = count
	var melee_bonus: float = float(ai.doctrine.get("melee_bonus", 0.0))
	for k: int in count:
		var s := BattleSoldier.new()
		s.uid = soldiers.size()
		s.init_from(troop, side, model)
		# Half weight: the doctrine already plays aggressively (charges, no
		# waiting under arrows), and full weight made brawlers win ~75%.
		s.attack *= 1.0 + melee_bonus * 0.5
		s.regiment = r
		s.slot = k
		s.name = "S%d" % s.uid
		r.soldiers.append(s)
		soldiers.append(s)
		add_child(s)
	if role != "general":
		_start_counts[side] += count
	regiments.append(r)
	return r

func _army_center(side: int) -> Vector3:
	var c := Vector3.ZERO
	var n: int = 0
	for r: BattleRegiment in side_regs(side):
		c += r.anchor
		n += 1
	return c / float(maxi(1, n))

## Shared look (scenes/shared/atmosphere.gd): HDR sky, aerial-perspective
## haze and a low warm sun; the battle preset is the moodiest of the set.
func _build_environment() -> void:
	var we := WorldEnvironment.new()
	we.name = "Environment"
	var env: Environment = Atmosphere.make_environment(&"battle")
	# A field of men needs to read at 100 m: a touch less haze than the
	# preset, and a slightly lifted ambient so shadowed ranks aren't black.
	env.fog_density *= 0.55
	env.ambient_light_energy = maxf(env.ambient_light_energy, 0.6)
	we.environment = env
	add_child(we)
	var sun: DirectionalLight3D = Atmosphere.make_sun(&"battle")
	sun.directional_shadow_max_distance = 190.0
	add_child(sun)

# ------------------------------------------------------------------ banners

static var _banner_mats: Dictionary = {}

func _banner_material(prim: Color, sec: Color) -> ShaderMaterial:
	var key: String = "%s|%s" % [prim.to_html(), sec.to_html()]
	if _banner_mats.has(key):
		return _banner_mats[key] as ShaderMaterial
	var sh := Shader.new()
	sh.code = BANNER_SHADER
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter(&"primary", prim)
	m.set_shader_parameter(&"secondary", sec)
	_banner_mats[key] = m
	return m

func _make_banner(side: int, big: bool) -> Node3D:
	var root := Node3D.new()
	root.name = "Banner"
	var h: float = 5.4 if big else 3.8
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.25, 0.19, 0.13)
	wood.roughness = 0.9
	var pole := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.035
	cm.bottom_radius = 0.045
	cm.height = h
	cm.radial_segments = 6
	cm.rings = 1
	cm.material = wood
	pole.mesh = cm
	pole.position = Vector3(0, h * 0.5, 0)
	root.add_child(pole)
	var cloth := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	var w: float = 1.8 if big else 1.1
	var ch: float = 1.2 if big else 0.8
	pm.size = Vector2(w, ch)
	pm.subdivide_width = 10
	pm.subdivide_depth = 4
	pm.orientation = PlaneMesh.FACE_Z
	pm.material = _banner_material(side_color(side, "primary"), side_color(side, "secondary"))
	cloth.mesh = pm
	cloth.position = Vector3(w * 0.5 + 0.03, h - ch * 0.5 - 0.12, 0)
	root.add_child(cloth)
	var bar := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(w + 0.15, 0.045, 0.045)
	bm.material = wood
	bar.mesh = bm
	bar.position = Vector3(w * 0.5, h - 0.1, 0)
	root.add_child(bar)
	return root

func _attach_banner(r: BattleRegiment) -> void:
	if r.soldiers.is_empty() or r.role == "ranged":
		return
	var n: int = r.soldiers.size()
	var best: BattleSoldier = r.soldiers[0]
	var bd: float = INF
	var want := Vector3(0.0, 0.0, r.depth() * 0.45)
	for s: BattleSoldier in r.soldiers:
		var d: float = r.slot_local(s.slot, n).distance_to(want)
		if d < bd:
			bd = d
			best = s
	r.banner = _make_banner(r.side, r.role == "general")
	r.bannerman = best
	best.add_child(r.banner)
	r.banner.position = Vector3(0.32, 0.0, 0.18)

func _pass_banner(r: BattleRegiment, dead: BattleSoldier) -> void:
	if r.banner == null or r.bannerman != dead:
		return
	var heir: BattleSoldier = null
	var bd: float = INF
	for s: BattleSoldier in r.soldiers:
		if s.alive() and s != dead:
			var d: float = s.pos.distance_to(dead.pos)
			if d < bd:
				bd = d
				heir = s
	if heir != null and bd < 6.0:
		r.banner.reparent(heir, false)
		r.banner.position = Vector3(0.32, 0.0, 0.18)
		r.bannerman = heir
	else:
		# The banner falls where its bearer fell.
		r.banner.reparent(self, true)
		r.banner.global_position = dead.pos + Vector3(0.4, 0.05, 0.0)
		r.banner.rotation = Vector3(0.0, rng.randf_range(0.0, TAU), 1.35)
		r.bannerman = null

# ------------------------------------------------------------------ rings

func _build_rings() -> void:
	var pm := PlaneMesh.new()
	pm.size = Vector2(1.3, 1.3)
	var sh := Shader.new()
	sh.code = RING_SHADER
	var m := ShaderMaterial.new()
	m.shader = sh
	pm.material = m
	_rings = MultiMesh.new()
	_rings.transform_format = MultiMesh.TRANSFORM_3D
	_rings.use_colors = true
	_rings.mesh = pm
	_rings.instance_count = soldiers.size()
	for k: int in soldiers.size():
		var s: BattleSoldier = soldiers[k]
		var c: Color = side_color(s.side, "primary").lightened(0.3)
		c.a = 1.0
		_rings.set_instance_color(k, c)
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "TeamRings"
	mmi.multimesh = _rings
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.custom_aabb = AABB(Vector3(-250, -50, -250), Vector3(500, 200, 500))
	add_child(mmi)

# =================================================================== queries

func side_regs(side: int) -> Array[BattleRegiment]:
	var out: Array[BattleRegiment] = []
	for r: BattleRegiment in regiments:
		if r.side == side:
			out.append(r)
	return out

func fighting_regs(side: int) -> Array[BattleRegiment]:
	var out: Array[BattleRegiment] = []
	for r: BattleRegiment in regiments:
		if r.side == side and r.is_fighting_force():
			out.append(r)
	return out

func player_general() -> BattleSoldier:
	return generals[0]

func side_word(side: int, cap: bool) -> String:
	if side == 0:
		return "Our" if cap else "our"
	return "Their" if cap else "their"

func general_short(side: int) -> String:
	var parts: PackedStringArray = _names[side].split(" ")
	if parts.size() >= 2:
		return "%s %s" % [parts[0], parts[1]]
	return _names[side]

func short_name(side: int) -> String:
	return general_short(side)

func wing_phrase(target_side: int, wing: String, _viewer: int) -> String:
	return "%s %s flank" % [side_word(target_side, false), wing]

## "Our left wing breaks" but "Our levy spearmen break".
func _singular(r: BattleRegiment) -> bool:
	return r.wing == "left" or r.wing == "right"

func reg_phrase(r: BattleRegiment, cap: bool) -> String:
	var w: String = side_word(r.side, cap)
	if r.wing == "left" or r.wing == "right":
		return "%s %s wing" % [w, r.wing]
	return "%s %s" % [w, r.display_name.to_lower()]

func place_phrase(p: Vector3) -> String:
	var sz: float = terrain.stream_z(p.x)
	if absf(p.x - terrain.ford_x) < 18.0 and absf(p.z - sz) < 12.0:
		return "at the ford"
	if absf(p.z - sz) < 9.0:
		return "at the stream"
	if terrain.forest_at(p.x, p.z) > 0.25:
		return "in the woods"
	for w: Dictionary in terrain.woods:
		if Vector2(p.x, p.z).distance_to(w["c"] as Vector2) < 42.0:
			return "by the woods"
	if absf(p.z - terrain.ridge_crest_z(p.x)) < 14.0:
		return "on the ridge"
	if terrain.height_at(p.x, p.z) > 6.0:
		return "on the slope"
	return "in the open field"

func reg_visibility_from(p: Vector3, e: BattleRegiment) -> float:
	var eye: Vector3 = p + Vector3(0, 1.7, 0)
	var tot: float = 0.0
	var n: int = 0
	var stride: int = maxi(1, e.soldiers.size() / 4)
	var k: int = 0
	while k < e.soldiers.size() and n < 4:
		var s: BattleSoldier = e.soldiers[k]
		if not s.gone():
			tot += terrain.visibility(eye, s.pos + Vector3(0, 1.1, 0))
			n += 1
		k += stride
	return tot / float(maxi(1, n))

func interp_alpha() -> float:
	return clampf(_acc / DT, 0.0, 1.0)

func hot_point() -> Vector3:
	if _hot_w > 0.2:
		return _hot
	var c := Vector3.ZERO
	var n: int = 0
	for r: BattleRegiment in regiments:
		if r.is_fighting_force() and r.wing != "general":
			c += r.centroid()
			n += 1
	return c / float(maxi(1, n))

# =================================================================== loop

func _process(delta: float) -> void:
	_frame += 1
	match phase:
		Phase.INTRO:
			_intro_t += delta
			if _intro_t > INTRO_TIME and visuals:
				start_fight()
		Phase.FIGHT, Phase.ENDED:
			# The 20 Hz step is cut into slices, one per rendered frame, so no
			# single frame pays for a whole step. If the next step is already
			# due (low frame rate, 2x speed) the open step is finished at once.
			_acc += delta * sim_speed
			var t0: int = Time.get_ticks_usec()
			var did: bool = false
			if _slice > 0:
				did = true
				if _acc >= DT:
					while _slice > 0:
						_step_slice(DT)
				else:
					_step_slice(DT)
			var steps: int = 0
			while _acc >= DT and steps < 8 and _slice == 0:
				_acc -= DT
				did = true
				steps += 1
				_step_slice(DT)
				if _acc >= DT:
					while _slice > 0:
						_step_slice(DT)
				else:
					break
			if did:
				perf_step_us = Time.get_ticks_usec() - t0
			if steps >= 8:
				_acc = 0.0
	if phase == Phase.ENDED and not _result_shown:
		_end_t += delta
		if _end_t > 3.5:
			_show_result()
	if visuals:
		if hud != null:
			hud.set_legend_hold(Input.is_action_pressed(&"map"))
		var t1: int = Time.get_ticks_usec()
		_update_visuals(delta)
		perf_vis_us = Time.get_ticks_usec() - t1

func start_fight() -> void:
	if phase != Phase.INTRO:
		return
	phase = Phase.FIGHT
	if hud != null:
		hud.hide_card()
		hud.show_legend()
		var gp: Vector3 = generals[0].pos if generals[0] != null else Vector3.ZERO
		AudioDirector.sfx(&"horn", gp, self)
		Haptics.pulse(&"horn")
		Overlays.hint("battle_camera")
		if bool(setup.get("traitor_gates", false)):
			dispatch("Treachery! A traitor has opened the gates.", attacking_side)

## Headless fixed-step simulation (tests). Returns when s seconds have been
## simulated or the battle ended.
func simulate_seconds(s: float) -> void:
	if phase == Phase.INTRO:
		phase = Phase.FIGHT
	var n: int = int(ceil(s / DT))
	for k: int in n:
		if phase == Phase.ENDED:
			return
		_step(DT)

func _step(dt: float) -> void:
	_step_slice(dt)
	while _slice > 0:
		_step_slice(dt)

## Slice index of the step in progress (0 = none open).
var _slice: int = 0
var _rev: bool = false

## One part of a sim step. Slice 0 opens the step (snapshot, spatial hash,
## generals, regiments); slices 1-2 move and fight each half of the men;
## slice 3 does missiles, crowding, morale and the end check. Running the
## slices back to back is exactly one whole step (simulate_seconds does).
func _step_slice(dt: float) -> void:
	if _slice == 0:
		if phase == Phase.ENDED:
			_after_step(dt)
			return
		time += dt
		_step_n += 1
		for s: BattleSoldier in soldiers:
			s.prev_pos = s.pos
			s.prev_yaw = s.yaw
		_rebuild_hash()
		for ai: BattleGeneralAI in ais:
			ai.think(dt)
		for r: BattleRegiment in regiments:
			r.cache_step()
		# Alternate the update order every step so neither side always acts
		# first (side 0's men come first in the list).
		_rev = _step_n % 2 == 1
		var nr: int = regiments.size()
		for k: int in nr:
			var r: BattleRegiment = regiments[nr - 1 - k if _rev else k]
			_update_regiment(r, dt)
			r.pressure = 0
		_slice = 1
	elif _slice == 1 or _slice == 2:
		var ns: int = soldiers.size()
		var half: int = ns / 2
		var a: int = 0 if _slice == 1 else half
		var b: int = half if _slice == 1 else ns
		for k: int in range(a, b):
			_update_soldier(soldiers[ns - 1 - k if _rev else k], dt)
		_slice += 1
	else:
		for r: BattleRegiment in regiments:
			if r.role == "ranged":
				_update_ranged(r)
		_resolve_overlaps()
		arrows.step(dt)
		_morale(dt)
		_hot_w = maxf(0.0, _hot_w - dt * 0.15)
		_check_end()
		_slice = 0


## After the end: winners stand and cheer; the beaten keep running.
func _after_step(dt: float) -> void:
	_rebuild_hash()
	for s: BattleSoldier in soldiers:
		s.prev_pos = s.pos
		s.prev_yaw = s.yaw
		if s.lock > 0.0:
			s.lock -= dt
		if s.state == BattleSoldier.State.ROUTING:
			_update_router(s, dt)
		elif s.state == BattleSoldier.State.DEAD:
			s.death_t += dt
		elif s.alive():
			s.vel = s.vel.lerp(Vector3.ZERO, clampf(dt * 5.0, 0.0, 1.0))
			s.pos += s.vel * dt
			s.pos.y = terrain.height_at(s.pos.x, s.pos.z)
			# Winners cheer in ragged bursts while the enemy runs.
			s.cheer_cd -= dt
			if s.cheer_cd <= 0.0 and s.lock <= 0.0:
				s.cheer_cd = rng.randf_range(2.5, 7.0)
				if rng.randf() < 0.75:
					s.cheer()
			s.anim(&"idle")
	arrows.step(dt)

# ------------------------------------------------------------------ hash

func _rebuild_hash() -> void:
	_hash.clear()
	for s: BattleSoldier in soldiers:
		if s.gone():
			continue
		var k: int = (int(floor(s.pos.x / CELL)) + 300) * 1000 + (int(floor(s.pos.z / CELL)) + 300)
		if _hash.has(k):
			(_hash[k] as Array).append(s)
		else:
			_hash[k] = [s]

func _nearest_enemy(p: Vector3, radius: float, side: int) -> BattleSoldier:
	var best: BattleSoldier = null
	var bd: float = radius * radius
	var cr: int = int(ceil(radius / CELL))
	var cx: int = int(floor(p.x / CELL))
	var cz: int = int(floor(p.z / CELL))
	for i: int in range(cx - cr, cx + cr + 1):
		for j: int in range(cz - cr, cz + cr + 1):
			var k: int = (i + 300) * 1000 + (j + 300)
			if not _hash.has(k):
				continue
			for o: BattleSoldier in (_hash[k] as Array):
				if o.side == side or o.gone():
					continue
				var dx: float = o.pos.x - p.x
				var dz: float = o.pos.z - p.z
				var d2: float = dx * dx + dz * dz
				if d2 < bd:
					bd = d2
					best = o
	return best

func _enemy_within(p: Vector3, radius: float, side: int) -> bool:
	return _nearest_enemy(p, radius, side) != null

func _separation(s: BattleSoldier) -> Vector3:
	var push := Vector3.ZERO
	var cx: int = int(floor(s.pos.x / CELL))
	var cz: int = int(floor(s.pos.z / CELL))
	for i: int in range(cx - 1, cx + 2):
		for j: int in range(cz - 1, cz + 2):
			var k: int = (i + 300) * 1000 + (j + 300)
			if not _hash.has(k):
				continue
			for o: BattleSoldier in (_hash[k] as Array):
				if o == s:
					continue
				var dx: float = s.pos.x - o.pos.x
				var dz: float = s.pos.z - o.pos.z
				var d2: float = dx * dx + dz * dz
				var min_d: float = 1.1 if o.side != s.side else 0.8
				if d2 < min_d * min_d and d2 > 0.000001:
					var d: float = sqrt(d2)
					push += Vector3(dx / d, 0.0, dz / d) * (min_d - d) * 5.0
	return push

## Hard constraint: no two living men share the same ground.
func _resolve_overlaps() -> void:
	# Each pair once: same cell (b after a), then the 4 "forward" neighbours.
	for k: int in _hash:
		var cell: Array = _hash[k]
		var n: int = cell.size()
		for ia: int in n:
			var a: BattleSoldier = cell[ia]
			if a.gone():
				continue
			for ib: int in range(ia + 1, n):
				_push_apart(a, cell[ib] as BattleSoldier)
			for off: int in HALF_NEIGH:
				var k2: int = k + off
				if _hash.has(k2):
					for b_v: Variant in (_hash[k2] as Array):
						_push_apart(a, b_v as BattleSoldier)

## Cell-key offsets (x * 1000 + z) of half the 8-neighbourhood.
const HALF_NEIGH: Array[int] = [1000, 1001, 1, -999]

func _push_apart(a: BattleSoldier, b: BattleSoldier) -> void:
	if b.gone():
		return
	var dx: float = b.pos.x - a.pos.x
	var dz: float = b.pos.z - a.pos.z
	var d2: float = dx * dx + dz * dz
	var md: float = 1.05 if a.side != b.side else 0.8
	if d2 >= md * md:
		return
	var d: float = sqrt(d2)
	var nx: float = dx / d if d > 0.0001 else 1.0
	var nz: float = dz / d if d > 0.0001 else 0.0
	var push: float = (md - maxf(d, 0.0001)) * 0.5
	a.pos.x -= nx * push
	a.pos.z -= nz * push
	b.pos.x += nx * push
	b.pos.z += nz * push

# ------------------------------------------------------------------ regiments

func _update_regiment(r: BattleRegiment, dt: float) -> void:
	r.order_age += dt
	r.shot_t -= dt
	r.volley_cd -= dt
	if r.status == BattleRegiment.Status.ROUTING or r.status == BattleRegiment.Status.BROKEN:
		return
	r.repack()
	var n: int = r.n_step
	if n == 0:
		return
	# Running costs breath (a charge from 60 m arrives blown); standing restores it.
	if r.running and not r.engaged:
		r.wind = maxf(0.35, r.wind - dt * 0.022)
	else:
		r.wind = minf(1.0, r.wind + dt * (0.012 if r.engaged else 0.035))
	r.near_enemy_d = INF
	for e: BattleRegiment in regiments:
		if e.side != r.side and e.status != BattleRegiment.Status.BROKEN:
			var ed: float = BattleGeneralAI._flat(e.c_step - r.anchor).length() - (e.w_step + e.d_step) * 0.5
			r.near_enemy_d = minf(r.near_enemy_d, ed)
	var fighting: int = 0
	var foe: BattleRegiment = null
	var err: float = 0.0
	var formed: int = 0
	for s: BattleSoldier in r.soldiers:
		if s.state == BattleSoldier.State.FIGHTING:
			fighting += 1
			if s.target != null:
				foe = s.target.regiment
		elif s.state == BattleSoldier.State.FORMED:
			err += BattleGeneralAI._flat(r.slot_world(s.slot, n) - s.pos).length()
			formed += 1
	err /= float(maxi(1, formed))
	var was: bool = r.engaged
	r.engaged = fighting > 0 and (fighting >= 2 or n <= 3)
	if r.engaged:
		r.engaged_with = foe
		r.contact_t += dt
		if not was and foe != null and not r.met_enemy:
			r.met_enemy = true
			_on_first_contact(r, foe)
	else:
		r.contact_t = 0.0
	# Live targets: chase what we were sent at. Formed enemies are met front
	# to front at the part of their line ahead of us (lines, not a scrum);
	# only routers are run through.
	if r.order_target != null and r.order in [BattleRegiment.Order.CHARGE, BattleRegiment.Order.PURSUE,
			BattleRegiment.Order.REINFORCE, BattleRegiment.Order.ADVANCE]:
		var ot: BattleRegiment = r.order_target
		if ot.present_count() > 0:
			if r.order == BattleRegiment.Order.PURSUE or ot.status == BattleRegiment.Status.ROUTING:
				r.goal = ot.c_step
			elif r.order != BattleRegiment.Order.ADVANCE or r.stop_dist <= 0.0:
				r.goal = front_point(r, ot, 1.6)
	var target_p: Vector3 = r.waypoints[0] if not r.waypoints.is_empty() else r.goal
	var to: Vector3 = BattleGeneralAI._flat(target_p - r.anchor)
	var dist: float = to.length()
	var desired_yaw: float = r.goal_facing
	var halted: bool = r.engaged and r.order != BattleRegiment.Order.PULL_BACK
	if r.status == BattleRegiment.Status.WAVERING and r.engaged:
		r.anchor -= r.forward() * 0.6 * dt
	elif halted and foe != null:
		# Press: ranks lean into the fight until the front is at sword's reach.
		var gap: float = 0.0
		var gn: int = 0
		for s: BattleSoldier in r.soldiers:
			if s.state == BattleSoldier.State.FIGHTING and s.target != null:
				gap += BattleGeneralAI._flat(s.target.pos - s.pos).length()
				gn += 1
		gap /= float(maxi(1, gn))
		if gap > 1.9:
			var fdir: Vector3 = BattleGeneralAI._flat(front_point(r, foe, 1.2) - r.anchor)
			if fdir.length() > 0.3:
				r.anchor += fdir.normalized() * minf(0.6 * dt, fdir.length())
	elif not halted and dist > 0.6:
		var walk: float = BattleSoldier.walk_of(r.troop)
		var spd: float = walk * (2.9 if r.role == "shock" else 2.5) if r.running else walk
		spd *= terrain.speed_factor(r.anchor, to)
		spd *= clampf(1.5 - err / (6.0 if r.running else 3.0), 0.25, 1.0)
		r.anchor += to / dist * minf(spd * dt, dist)
		if dist > 6.0:
			desired_yaw = BattleSoldier.yaw_of(to)
	if not r.waypoints.is_empty() and dist < 4.0:
		r.waypoints.remove_at(0)
	if r.engaged and foe != null:
		desired_yaw = BattleSoldier.yaw_of(BattleGeneralAI._flat(foe.c_step - r.c_step))
	var rate: float = 0.22 if r.engaged else (0.9 if r.running else 0.55)
	if r.formation == BattleRegiment.Formation.SHIELD_WALL:
		rate *= 0.7
	r.facing = rotate_toward(r.facing, desired_yaw, rate * dt)
	r.anchor.x = clampf(r.anchor.x, -BattleTerrain.HALF + 4.0, BattleTerrain.HALF - 4.0)
	r.anchor.z = clampf(r.anchor.z, -BattleTerrain.HALF + 4.0, BattleTerrain.HALF - 4.0)
	r.anchor.y = terrain.height_at(r.anchor.x, r.anchor.z)

## Where our front rank should stand to meet `ot`: just off its front, at
## the stretch of its line that lies ahead of us.
func front_point(r: BattleRegiment, ot: BattleRegiment, gap: float) -> Vector3:
	var cdir: Vector3 = BattleGeneralAI._flat(ot.c_step - r.anchor)
	if cdir.length() < 0.5:
		return r.anchor
	cdir = cdir.normalized()
	# Frontal approach: keep our place along the battle line. Flank and rear
	# attacks go straight for the body of the enemy.
	var fwd: Vector3 = ais[r.side].fwd()
	if cdir.dot(fwd) < 0.6:
		return ot.c_step - cdir * (ot.d_step * 0.5 + gap)
	var side_v: Vector3 = fwd.cross(Vector3.UP)
	var lim: float = ot.w_step * 0.5 + r.w_step * 0.5 + 1.0
	var lat: float = clampf((r.anchor - ot.c_step).dot(side_v), -lim, lim)
	return ot.c_step + side_v * lat - fwd * (ot.d_step * 0.5 + gap)

func _on_first_contact(r: BattleRegiment, foe: BattleRegiment) -> void:
	var p: Vector3 = r.centroid().lerp(foe.centroid(), 0.5)
	if not _first_clash:
		_first_clash = true
		dispatch("The lines meet %s!" % place_phrase(p), r.side)
		_event("clash", r.side, 1.0, "The lines met %s." % place_phrase(p), p)
		if visuals:
			Haptics.pulse(&"clash")
			AudioDirector.sfx(&"clash", p, self, 3.0)
	elif r.role == "shock" and r.running and visuals:
		Haptics.pulse(&"clash", 0.7)

# ------------------------------------------------------------------ soldiers

## Formation slot plus this man's own small offset (men, not a grid).
func slot_of(s: BattleSoldier, n: int) -> Vector3:
	var r: BattleRegiment = s.regiment
	var p: Vector3 = r.slot_world(s.slot, n)
	if r.formation == BattleRegiment.Formation.SHIELD_WALL:
		return p + Basis(Vector3.UP, r.facing) * (s.jit * 0.4)
	return p + Basis(Vector3.UP, r.facing) * s.jit

func _update_soldier(s: BattleSoldier, dt: float) -> void:
	if s.lock > 0.0:
		s.lock -= dt
	if s.aim_t > 0.0:
		s.aim_t -= dt
	if s.state == BattleSoldier.State.DEAD:
		s.death_t += dt
		if s.vel.length_squared() > 0.0001:
			# Falling bodies keep a little of the blow's momentum.
			s.pos += s.vel * dt
			s.vel *= maxf(0.0, 1.0 - dt * 6.0)
			s.pos.y = terrain.height_at(s.pos.x, s.pos.z)
		return
	if s.state == BattleSoldier.State.FLED:
		return
	if s.state == BattleSoldier.State.ROUTING:
		_update_router(s, dt)
		return
	var r: BattleRegiment = s.regiment
	if s.strike_t >= 0.0:
		s.strike_t -= dt
		if s.strike_t < 0.0:
			var st: BattleSoldier = s.strike_target
			s.strike_target = null
			if st != null and not st.gone() and BattleGeneralAI._flat(st.pos - s.pos).length() <= s.reach() + 0.7:
				_strike(s, st)
	var n: int = maxi(1, r.n_step)
	var slot_p: Vector3 = slot_of(s, n)
	var melee_ok: bool = s.role != "ranged" or r.ammo <= 0
	# A withdrawing general breaks off and rides; he does not stop to duel.
	if s.is_general and ais[s.side].withdrawing:
		melee_ok = false
		if s.state == BattleSoldier.State.FIGHTING and s.strike_t < 0.0:
			s.state = BattleSoldier.State.FORMED
			s.target = null
	# Waiting men look for a foe every few steps (staggered), not every step.
	if s.state == BattleSoldier.State.FORMED and r.near_enemy_d < r.w_step + r.d_step + 8.0 \
			and (s.uid + _step_n) % (2 if (r.engaged or r.chasing()) else 3) == 0:
		var radius: float = 2.6
		if r.chasing() or r.order == BattleRegiment.Order.REINFORCE or r.engaged:
			radius = 4.5
		if s.is_general:
			radius = 2.4
		if not melee_ok:
			radius = 1.9 if not s.is_general else 0.0
		var e: BattleSoldier = _nearest_enemy(s.pos, radius, s.side)
		if e != null:
			s.target = e
			s.state = BattleSoldier.State.FIGHTING
			s.swing_cd = rng.randf_range(0.3, 1.2)
	elif s.state == BattleSoldier.State.FIGHTING:
		var t: BattleSoldier = s.target
		if t == null or t.gone() or BattleGeneralAI._flat(t.pos - s.pos).length() > 5.5:
			s.target = _nearest_enemy(s.pos, 3.5, s.side)
			if s.target == null:
				s.state = BattleSoldier.State.FORMED
			else:
				s.swing_cd = maxf(s.swing_cd, rng.randf_range(0.3, 0.8))
		var leash: float = 14.0 if r.chasing() else 8.0
		if s.state == BattleSoldier.State.FIGHTING and s.strike_t < 0.0 and BattleGeneralAI._flat(s.pos - slot_p).length() > leash:
			s.state = BattleSoldier.State.FORMED
			s.target = null
	var desired: Vector3 = slot_p
	var max_v: float = s.walk_speed * 1.3
	var tdist: float = 99.0
	var fighting: bool = s.state == BattleSoldier.State.FIGHTING and s.target != null
	var reach: float = s.reach()
	if fighting:
		var t2: BattleSoldier = s.target
		var away: Vector3 = BattleGeneralAI._flat(s.pos - t2.pos)
		tdist = away.length()
		# Stand off at weapon's length: spears keep the enemy at the point,
		# swords close to arm's reach. Nobody stands inside his foe.
		desired = t2.pos + (away / maxf(0.01, tdist)) * (reach - 0.35)
		# Hold the line: don't let duels drag men far out of their rank,
		# unless charging, pursuing or cutting down routers.
		var loose: bool = r.chasing() or t2.state == BattleSoldier.State.ROUTING or s.is_general
		var off: Vector3 = BattleGeneralAI._flat(desired - slot_p)
		var lim: float = 5.0 if loose else 2.4
		if off.length() > lim:
			desired = slot_p + off.normalized() * lim
		max_v = s.run_speed if tdist > 3.5 else s.walk_speed * 0.8
		t2.regiment.pressure += 1
	else:
		var err: float = BattleGeneralAI._flat(slot_p - s.pos).length()
		if r.running or err > 5.0:
			max_v = s.run_speed
	var to: Vector3 = BattleGeneralAI._flat(desired - s.pos)
	var d: float = to.length()
	var want := Vector3.ZERO
	# Busy men (mid-swing, reeling) only shuffle.
	var busy: float = 0.35 if s.lock > 0.0 else 1.0
	if d > 0.12:
		var sf: float = terrain.speed_factor(s.pos, to)
		want = to / d * minf(max_v * sf * busy, d * 1.6)
	s.vel = s.vel.lerp(want, clampf(dt * 6.0, 0.0, 1.0))
	s.pos += s.vel * dt
	s.pos.x = clampf(s.pos.x, -BattleTerrain.HALF - 10.0, BattleTerrain.HALF + 10.0)
	s.pos.z = clampf(s.pos.z, -BattleTerrain.HALF - 10.0, BattleTerrain.HALF + 10.0)
	s.pos.y = terrain.height_at(s.pos.x, s.pos.z)
	var speed: float = Vector2(s.vel.x, s.vel.z).length()
	var want_yaw: float = r.facing + s.yaw_jit
	var turn: float = 6.0
	if fighting:
		want_yaw = BattleSoldier.yaw_of(BattleGeneralAI._flat(s.target.pos - s.pos))
		turn = 9.0
	elif s.aim_t > 0.0:
		want_yaw = BattleSoldier.yaw_of(BattleGeneralAI._flat(s.aim_at - s.pos))
	elif speed > 0.6:
		want_yaw = BattleSoldier.yaw_of(s.vel)
	s.yaw = rotate_toward(s.yaw, want_yaw, dt * turn)
	if r.order == BattleRegiment.Order.CHARGE and r.running and speed > s.walk_speed * 1.6:
		s.charge_t = 0.6
	else:
		s.charge_t = maxf(0.0, s.charge_t - dt)
	if fighting:
		s.swing_cd -= dt
		if tdist <= reach and s.swing_cd <= 0.0 and s.strike_t < 0.0 and s.lock <= 0.0:
			s.begin_attack(s.target, tdist < 1.4)
			s.swing_cd = rng.randf_range(SWING_MIN, SWING_MAX) * (0.85 if s.role == "shock" else 1.0)
		if visuals and rng.randf() < dt * 0.25:
			terrain.add_trample(s.pos, 0.06, 1.4)
		if speed > 0.3:
			s.move_anim(speed)
		elif s.has_shield and r.role != "general" and (s.uid + int(time * 0.5)) % 3 != 0:
			s.anim(&"block")          # shield up between blows
		else:
			s.anim(&"ready_idle")
	elif s.aim_t > 0.0:
		pass                          # drawing / holding at full draw
	elif speed > 0.25:
		s.move_anim(speed)
	elif r.formation == BattleRegiment.Formation.SHIELD_WALL and s.has_shield and r.near_enemy_d < 22.0:
		s.anim(&"block")
	elif r.near_enemy_d < 30.0 or r.engaged:
		s.anim(&"ready_idle")
	else:
		s.anim(&"idle")

func _update_router(s: BattleSoldier, dt: float) -> void:
	if s.lock > 0.0:
		return
	var to: Vector3 = BattleGeneralAI._flat(s.flee_target - s.pos)
	var d: float = to.length()
	var want := Vector3.ZERO
	# A beat of hesitation, turning away, before the run.
	if s.flee_delay > 0.0:
		s.flee_delay -= dt
		s.yaw = rotate_toward(s.yaw, BattleSoldier.yaw_of(to), dt * 3.5)
		if d > 0.1:
			want = to / d * s.walk_speed * 0.6
	elif d > 0.1:
		want = to / d * s.run_speed * 0.92 * terrain.speed_factor(s.pos, to)
	s.vel = s.vel.lerp(want, clampf(dt * 4.0, 0.0, 1.0))
	s.pos += s.vel * dt
	s.pos.y = terrain.height_at(s.pos.x, s.pos.z)
	if s.vel.length_squared() > 0.1:
		s.yaw = rotate_toward(s.yaw, BattleSoldier.yaw_of(s.vel), dt * 6.0)
	var sp: float = Vector2(s.vel.x, s.vel.z).length()
	if sp > 0.2:
		s.move_anim(sp, true)
	else:
		s.anim(&"idle")
	if absf(s.pos.z) > BattleTerrain.HALF - 1.0 or absf(s.pos.x) > BattleTerrain.HALF - 1.0:
		s.state = BattleSoldier.State.FLED
		s.visible = false

# ------------------------------------------------------------------ combat

func _strike(a: BattleSoldier, d: BattleSoldier) -> void:
	var dreg: BattleRegiment = d.regiment
	var aspect: int = 0
	if d.state == BattleSoldier.State.ROUTING or dreg.status == BattleRegiment.Status.ROUTING:
		aspect = 2
	elif dreg.role != "general":
		aspect = dreg.aspect_of(a.pos)
	var skill: float = ais[a.side].skill
	var chance: float = 0.5 + (a.attack - d.defense) * 0.022 + (skill - 0.5) * 0.12 \
			- (1.0 - a.regiment.wind) * 0.16 + (1.0 - dreg.wind) * 0.08
	if aspect == 1:
		chance += 0.1
	elif aspect == 2:
		chance += 0.25
	if dreg.formation == BattleRegiment.Formation.SHIELD_WALL and aspect == 0:
		chance -= 0.12
	var elev: float = clampf((a.pos.y - d.pos.y) / 2.0, -1.0, 1.0)
	chance = clampf(chance + elev * 0.075, 0.12, 0.93)
	var dir: Vector3 = BattleGeneralAI._flat(d.pos - a.pos).normalized()
	var contact: Vector3 = a.pos.lerp(d.pos, 0.6) + Vector3(0, 1.15, 0)
	var charging: bool = a.charge_t > 0.0
	if rng.randf() < chance:
		var dmg: float = a.attack * rng.randf_range(0.75, 1.25) * DMG_MUL * 10.0 / (10.0 + d.defense * 0.7)
		dmg *= ASPECT_DMG[aspect]
		dmg *= 1.0 + elev * 0.2
		if a.strike_heavy:
			dmg *= 1.2
		if charging:
			# A braced front (shield wall, levelled spears) or a charge up a
			# slope blunts the impact; a charge downhill hits harder.
			var braced: bool = aspect == 0 and d.state != BattleSoldier.State.ROUTING \
					and (dreg.formation == BattleRegiment.Formation.SHIELD_WALL or d.kit == BattleSoldier.Kit.SPEAR)
			var punch: float = (0.9 if a.role == "shock" else 0.5) * clampf(1.0 + elev * 0.35, 0.5, 1.35)
			if braced:
				punch *= 0.35
			dmg *= 1.0 + punch
			dreg.morale -= (3.5 if a.role == "shock" else 2.0) * (0.4 if braced else 1.0)
		var heavy: bool = charging or a.strike_heavy
		d.vel += dir * (2.6 if charging else (1.4 if heavy else 0.8))
		_damage(d, dmg, a.side, aspect, a.regiment, heavy)
		if fx != null:
			fx.spray(contact, dir)
	else:
		# Blocked: shield takes it, defender is shoved back a few centimetres.
		d.vel += dir * (1.8 if charging else 0.55)
		if d.alive() and d.lock <= 0.1:
			d.react_block()
		if fx != null:
			fx.sparks(contact, -dir)
		_sfx(&"clash", contact, 0.12)
	if charging:
		a.charge_t = 0.0
		a.vel *= 0.15
		if fx != null:
			fx.dust(d.pos, 0.8)
		if camera != null:
			camera.add_shake(0.35, d.pos)
		if visuals and time - float(_sfx_t.get(&"charge_haptic", -9.0)) > 0.6:
			_sfx_t[&"charge_haptic"] = time
			Haptics.pulse(&"clash", 0.8)
	_hot = _hot.lerp(d.pos, 0.08 / maxf(0.08, _hot_w + 0.08))
	_hot_w = minf(3.0, _hot_w + 0.08)
	_sfx(&"clash", d.pos, 0.18)

const ASPECT_DMG: Array[float] = [1.0, 1.4, 1.9]
const ASPECT_MORALE: Array[float] = [0.12, 0.8, 1.6]

func _damage(d: BattleSoldier, dmg: float, from_side: int, aspect: int, by: BattleRegiment, heavy: bool = false) -> void:
	if d.gone():
		return
	var reg: BattleRegiment = d.regiment
	d.hp -= dmg
	reg.morale -= ASPECT_MORALE[aspect]
	if reg.status != BattleRegiment.Status.ROUTING:
		if aspect == 1:
			reg.flank_hits += 1
		elif aspect == 2:
			reg.rear_hits += 1
		if aspect > 0 and by != null:
			reg.flank_hits_by[by.id] = int(reg.flank_hits_by.get(by.id, 0)) + 1
	if d.hp <= 0.0:
		_kill(d, from_side, by)
	elif d.lock <= 0.15 or heavy:
		d.react_hit(heavy)

func _kill(d: BattleSoldier, from_side: int, by: BattleRegiment) -> void:
	var reg: BattleRegiment = d.regiment
	d.killed_by_side = from_side
	d.die()
	if visuals:
		_corpses.append(d)
		if _corpses.size() > MAX_CORPSES:
			_corpses.pop_front().start_sink()
	if by != null:
		by.kills += 1
		by.morale += 0.4
	if visuals:
		terrain.add_trample(d.pos, 0.45, 2.0)
		_sfx(&"death", d.pos, 0.25)
		_dust_q.append(Vector4(d.pos.x, d.pos.y, d.pos.z, time + 0.55))
	_pass_banner(reg, d)
	if d.is_general:
		_general_fell(d.side)
		return
	var disc: float = ais[reg.side].w_disc
	reg.morale -= LOSS_MORALE / float(maxi(1, reg.start_count)) * (1.0 - 0.35 * disc)
	for f: BattleRegiment in regiments:
		if f != reg and f.side == reg.side and f.is_fighting_force() and f.anchor.distance_to(d.pos) < 25.0:
			f.morale -= 0.3

func _general_fell(side: int) -> void:
	general_fell[side] = true
	var gr: BattleRegiment = generals[side].regiment
	gr.status = BattleRegiment.Status.BROKEN
	for r: BattleRegiment in side_regs(side):
		if r.is_fighting_force():
			r.morale -= 15.0
	dispatch("%s has fallen!" % _names[side], 1 - side)
	_event("general", side, 3.0, ("%s fell in the fighting, and our men lost heart." % _names[side]) if side == 0
		else ("%s fell, and his army lost heart." % _names[side]), generals[side].pos)
	if visuals:
		Haptics.pulse(&"rout", 0.8)

func _update_ranged(r: BattleRegiment) -> void:
	if r.order != BattleRegiment.Order.VOLLEY or not r.is_fighting_force():
		return
	var t: BattleRegiment = r.order_target
	if t == null or not t.is_fighting_force() or r.volley_cd > 0.0 or r.ammo <= 0:
		return
	var rng_m: float = float(r.troop.get("range", 45.0))
	var c: Vector3 = r.centroid()
	if BattleGeneralAI._flat(t.centroid() - c).length() > rng_m:
		return
	if BattleGeneralAI._flat(r.goal - r.anchor).length() > 3.0:
		return
	var vis: float = reg_visibility_from(c, t)
	if vis < 0.25:
		return
	var targets: Array[BattleSoldier] = t.alive_soldiers()
	if targets.is_empty():
		return
	var shots: int = 0
	for s: BattleSoldier in r.soldiers:
		if s.state != BattleSoldier.State.FORMED or s.lock > 0.0:
			continue
		var tg: BattleSoldier = targets[rng.randi() % targets.size()]
		var dist: float = BattleGeneralAI._flat(tg.pos - s.pos).length()
		var flight: float = 0.5 + dist / 30.0
		var sigma: float = 0.6 + dist * 0.022
		var aim: Vector3 = tg.pos + tg.vel * flight + Vector3(rng.randfn(0.0, sigma), 0.0, rng.randfn(0.0, sigma))
		aim.y = terrain.height_at(aim.x, aim.z)
		# Nock, draw, hold, loose: the arrow leaves on the release frame.
		var hold: float = rng.randf_range(1.15, 2.0)
		s.begin_draw(aim, hold)
		arrows.launch(s, aim, s.attack * 2.0, vis, hold)
		shots += 1
	if shots == 0:
		return
	r.ammo -= 1
	r.volley_cd = rng.randf_range(4.8, 6.0)
	_sfx(&"volley", c, 0.5)
	if not r.fired_once:
		r.fired_once = true
		dispatch("%s archers loose %s." % [side_word(r.side, true), place_phrase(c)], r.side)

## Called by BattleArrows when an arrow comes down: 0 = in the ground,
## 1 = hit a man (arrow removed), 2 = stuck in a shield (last_block_pos).
func arrow_landed(p: Vector3, side: int, dmg: float, vis: float, hit_ground: bool, origin: Vector3) -> int:
	if hit_ground:
		return 0
	var d: BattleSoldier = _nearest_enemy(p, 0.8, side)
	if d == null:
		return 0
	var reg: BattleRegiment = d.regiment
	var cover: float = 1.0
	var facing_shooter: bool = BattleGeneralAI._flat(origin - d.pos).normalized().dot(reg.forward()) > 0.3
	if reg.formation == BattleRegiment.Formation.SHIELD_WALL and reg.status != BattleRegiment.Status.ROUTING and facing_shooter:
		cover = 0.45
	if rng.randf() > vis * cover:
		if cover < 1.0 and d.alive():
			if d.lock <= 0.0:
				d.react_block()
			last_block_pos = d.pos + Vector3(0, 1.15, 0) + BattleGeneralAI._flat(origin - d.pos).normalized() * 0.45
			return 2
		return 0
	reg.morale -= 0.5
	var can_reply: bool = (reg.role == "ranged" and reg.ammo > 0) or reg.engaged
	if not can_reply:
		reg.shot_t = 4.0
		reg.morale -= 0.35
	_damage(d, dmg * rng.randf_range(0.8, 1.2) * 10.0 / (10.0 + d.defense), side, 0, null)
	_sfx(&"arrow_hit", p, 0.15)
	return 1

# ------------------------------------------------------------------ morale

func _morale(dt: float) -> void:
	# Army-wide heart: once a good part of a host has broken, the rest drain.
	var regs_n: Array[int] = [0, 0]
	var regs_b: Array[int] = [0, 0]
	for r: BattleRegiment in regiments:
		if r.role == "general" or r.start_count == 0:
			continue
		regs_n[r.side] += 1
		if not r.is_fighting_force():
			regs_b[r.side] += 1
	var collapse: Array[float] = [0.0, 0.0]
	for side: int in 2:
		collapse[side] = 2.2 * maxf(0.0, float(regs_b[side]) / float(maxi(1, regs_n[side])) - 0.3)
	for r: BattleRegiment in regiments:
		if r.role == "general":
			_general_morale(r)
			continue
		if r.status == BattleRegiment.Status.BROKEN:
			continue
		var g: BattleSoldier = generals[r.side]
		var c: Vector3 = r.centroid()
		var gen_near: bool = g != null and g.alive() and g.pos.distance_to(c) < 30.0
		if r.status == BattleRegiment.Status.ROUTING:
			if r.present_count() == 0:
				r.status = BattleRegiment.Status.BROKEN
				continue
			if not _enemy_within(c, 22.0, r.side):
				r.morale += (0.6 + (3.0 if gen_near else 0.0)) * dt
			if gen_near and r.morale > r.waver_at + 4.0 and r.rallies < 1 and r.present_count() >= 4:
				_rally(r)
			continue
		if r.alive_count() == 0:
			r.status = BattleRegiment.Status.BROKEN
			continue
		var rate: float = 0.0
		if r.engaged:
			var ours: int = 0
			for s: BattleSoldier in r.soldiers:
				if s.state == BattleSoldier.State.FIGHTING:
					ours += 1
			var ratio: float = float(r.pressure) / float(maxi(1, ours))
			if ratio > 1.5:
				rate -= 0.6 * (ratio - 1.0)
			if r.engaged_with != null:
				var dh: float = r.anchor.y - r.engaged_with.anchor.y
				if dh > 1.0:
					rate += 0.35
				elif dh < -1.0:
					rate -= 0.25
		elif r.shot_t <= 0.0 and r.morale < r.base_morale:
			rate += 1.0
		if gen_near and r.morale < r.base_morale + 8.0:
			rate += 0.6
		if r.strength_frac() < 0.3:
			rate -= 1.5
		rate -= collapse[r.side]
		r.morale = clampf(r.morale + rate * dt, -20.0, r.base_morale + 10.0)
		if r.morale <= r.rout_at:
			_rout(r)
		elif r.morale < r.waver_at and r.status == BattleRegiment.Status.STEADY:
			r.status = BattleRegiment.Status.WAVERING
			if not r.wavered_once:
				r.wavered_once = true
				dispatch("%s %s!" % [reg_phrase(r, true), "wavers" if _singular(r) else "waver"], 1 - r.side)
		elif r.morale > r.waver_at + 8.0 and r.status == BattleRegiment.Status.WAVERING:
			r.status = BattleRegiment.Status.STEADY
		if r.banner != null and r.bannerman != null:
			var want_tilt: float = 0.45 if r.status == BattleRegiment.Status.WAVERING else 0.0
			r.banner_tilt = lerpf(r.banner_tilt, want_tilt, clampf(dt * 2.0, 0.0, 1.0))
			r.banner.rotation.x = r.banner_tilt

func _general_morale(gr: BattleRegiment) -> void:
	if gr.status != BattleRegiment.Status.STEADY:
		return
	for r: BattleRegiment in side_regs(gr.side):
		if r != gr and r.is_fighting_force():
			return
	_rout(gr)

func _rout(r: BattleRegiment) -> void:
	r.status = BattleRegiment.Status.ROUTING
	var c: Vector3 = r.centroid()
	r.routed_at = c
	r.routed_time = time
	var hs: float = 1.0 if r.side == 0 else -1.0
	for s: BattleSoldier in r.soldiers:
		if s.alive():
			s.state = BattleSoldier.State.ROUTING
			s.target = null
			s.charge_t = 0.0
			s.flee_target = Vector3(clampf(s.pos.x * 1.15 + rng.randf_range(-15.0, 15.0), -110.0, 110.0), 0.0, hs * (BattleTerrain.HALF + 8.0))
			s.flee_delay = rng.randf_range(0.15, 1.1)
			s.aim_t = 0.0
	if r.banner != null and r.bannerman != null:
		r.banner.rotation.x = 0.9
	if r.role == "general":
		return
	var where: String = place_phrase(c)
	dispatch("%s %s %s!" % [reg_phrase(r, true), "breaks and flees" if _singular(r) else "break and flee", where], 1 - r.side)
	_event("rout", r.side, 2.0, "%s broke %s." % [reg_phrase(r, true), where], c)
	for f: BattleRegiment in regiments:
		if f == r or not f.is_fighting_force() or f.centroid().distance_to(c) > 35.0:
			continue
		f.morale += -6.0 if f.side == r.side else 4.0
	if visuals:
		Haptics.pulse(&"rout")
		AudioDirector.sfx(&"rout", c, self)

func _rally(r: BattleRegiment) -> void:
	r.rallies += 1
	r.status = BattleRegiment.Status.WAVERING
	r.morale = r.waver_at + 2.0
	var c: Vector3 = r.centroid()
	for s: BattleSoldier in r.soldiers:
		if s.state == BattleSoldier.State.ROUTING:
			s.state = BattleSoldier.State.FORMED
	r.repack()
	r.anchor = Vector3(c.x, terrain.height_at(c.x, c.z), c.z)
	var hs: float = 1.0 if r.side == 0 else -1.0
	r.facing = BattleSoldier.yaw_of(Vector3(0, 0, -hs))
	r.command(BattleRegiment.Order.HOLD, r.anchor, r.facing)
	if r.banner != null and r.bannerman != null:
		r.banner.rotation.x = 0.3
	dispatch("%s rally around the banner!" % reg_phrase(r, true), r.side)

# ------------------------------------------------------------------ end

func _side_strength(side: int) -> float:
	var t: float = 0.0
	for r: BattleRegiment in fighting_regs(side):
		if r.role == "general":
			continue
		var hp: float = 0.0
		for s: BattleSoldier in r.soldiers:
			if s.alive():
				hp += s.hp / s.max_hp
		t += hp * (0.5 + 0.5 * minf(1.0, r.morale_frac()))
	return t

func _check_end() -> void:
	var alive: Array[bool] = [false, false]
	for r: BattleRegiment in regiments:
		if r.role != "general" and r.is_fighting_force():
			alive[r.side] = true
	if alive[0] and alive[1] and time < TIME_CAP:
		return
	var winner: int
	if alive[0] and not alive[1]:
		winner = 0
	elif alive[1] and not alive[0]:
		winner = 1
	elif not alive[0] and not alive[1]:
		winner = 1 - attacking_side
	else:
		var s0: float = _side_strength(0)
		var s1: float = _side_strength(1)
		if absf(s0 - s1) < 0.08 * maxf(s0, s1):
			winner = 1 - attacking_side
		else:
			winner = 0 if s0 > s1 else 1
		_event("timeout", winner, 1.5, "Dusk ended the fighting; we held the field." if winner == 0
			else "Dusk ended the fighting; the field was theirs.", Vector3.ZERO)
	_finish(winner)

func _finish(winner: int) -> void:
	for r: BattleRegiment in side_regs(1 - winner):
		if r.is_fighting_force():
			_rout(r)
	phase = Phase.ENDED
	result = _build_result(winner)
	dispatch("Victory!" if winner == 0 else "The day is lost.", winner)
	if visuals:
		AudioDirector.play_music(&"victory" if winner == 0 else &"defeat")
		AudioDirector.sfx(&"cheer", _army_center(winner), self)
		for s: BattleSoldier in soldiers:
			if s.side == winner and s.alive():
				s.lock = 0.0
				s.aim_t = 0.0
				s.cheer_cd = rng.randf_range(0.0, 1.2)
	resolved.emit(result)

func _losses(side: int) -> Dictionary:
	var out: Dictionary = {}
	for e_v: Variant in (_side_dict(side).get("army", []) as Array):
		var e: Dictionary = e_v as Dictionary
		out[String(e.get("troop_id", ""))] = 0
	for s: BattleSoldier in soldiers:
		if s.side == side and not s.is_general and s.state == BattleSoldier.State.DEAD:
			out[s.troop_id] = int(out.get(s.troop_id, 0)) + 1
	return out

func _event(kind: String, side: int, salience: float, text: String, p: Vector3) -> void:
	events.append({"kind": kind, "side": side, "salience": salience, "text": text, "pos": p, "time": time})

func _summary(winner: int) -> Array[String]:
	var lines: Array[String] = []
	# 1. The shape of the day: the ridge, a flank attack, treachery, a fallen general.
	var ridge_owner: int = 0 if terrain.ridge_side > 0.0 else 1
	if ais[ridge_owner].holds_ridge and winner == ridge_owner:
		var held: bool = true
		for r: BattleRegiment in side_regs(ridge_owner):
			if r.wing == "center" and r.status == BattleRegiment.Status.ROUTING and r.routed_time >= 0.0 and r.routed_time < time - 0.1:
				held = false
		if held:
			lines.append("The ridge held." if winner == 0 else "They held the ridge; our attack broke against it.")
	var best_flank: int = 0
	var flanker: BattleRegiment = null
	var victim_side: int = 0
	for r: BattleRegiment in regiments:
		for k: Variant in r.flank_hits_by.keys():
			var hits: int = int(r.flank_hits_by[k])
			if hits > best_flank:
				best_flank = hits
				flanker = regiments[int(k)]
				victim_side = r.side
	if flanker != null and best_flank >= 10 and lines.size() < 2 and flanker.side != victim_side:
		if victim_side == 0:
			lines.append("Their %s fell on our flank and rear." % flanker.display_name.to_lower())
		else:
			lines.append("Our %s fell on their flank and rear." % flanker.display_name.to_lower())
	for e: Dictionary in events:
		var k2: String = String(e["kind"])
		if (k2 == "general" or k2 == "traitor") and lines.size() < 2:
			lines.append(String(e["text"]))
	# 2. The first break.
	for e: Dictionary in events:
		if String(e["kind"]) == "rout" and float(e["time"]) < time - 0.1:
			if lines.size() < 3:
				lines.append(String(e["text"]))
			break
	# 3. Closing line.
	if lines.size() < 3:
		var close: String = ""
		for e: Dictionary in events:
			if String(e["kind"]) == "timeout":
				close = String(e["text"])
		if close == "":
			close = "The enemy fled the field." if winner == 0 else "Our army broke and fled the field."
		lines.append(close)
	if lines.size() < 2:
		lines.push_front("The lines met and the day was hard-fought.")
	while lines.size() > 3:
		lines.pop_back()
	return lines

func _build_result(winner: int) -> Dictionary:
	var out: Dictionary = {
		"battle_id": String(setup.get("id", "battle")),
		"province_id": setup.get("province_id", ""),
		"winner": "player" if winner == 0 else "enemy",
		"player_losses": _losses(0),
		"enemy_losses": _losses(1),
		"player_general_fell": general_fell[0],
		"enemy_general_fell": general_fell[1],
		"summary_lines": _summary(winner),
		# Men who ran and got away ({troop_id: n}); Game counts deserters from these.
		"player_fled": _fled(0),
		"enemy_fled": _fled(1),
	}
	# Campaign bookkeeping ids (field armies, fiefs): echoed back unchanged.
	for k: String in ["army_id", "enemy_army_id", "fief_id", "kind"]:
		if setup.has(k):
			out[k] = setup[k]
	return out

func _fled(side: int) -> Dictionary:
	var out: Dictionary = {}
	for e_v: Variant in (_side_dict(side).get("army", []) as Array):
		out[String((e_v as Dictionary).get("troop_id", ""))] = 0
	for s: BattleSoldier in soldiers:
		if s.side == side and not s.is_general and (s.state == BattleSoldier.State.FLED or s.state == BattleSoldier.State.ROUTING):
			out[s.troop_id] = int(out.get(s.troop_id, 0)) + 1
	return out

func _loss_line(side: int) -> String:
	var l: Dictionary = result.get("player_losses" if side == 0 else "enemy_losses", {}) as Dictionary
	var parts: Array[String] = []
	var total: int = 0
	for k: Variant in l.keys():
		var n: int = int(l[k])
		total += n
		if n > 0:
			var tname: String = String((troops.get(String(k), {}) as Dictionary).get("name", String(k))).to_lower()
			parts.append("%d %s" % [n, tname])
	var who: String = "Our losses" if side == 0 else "Their losses"
	if total == 0:
		return "%s: none." % who
	return "%s: %s." % [who, ", ".join(parts)]

func _show_result() -> void:
	_result_shown = true
	if hud == null:
		return
	var lines: Array[String] = []
	for l: Variant in (result.get("summary_lines", []) as Array):
		lines.append(String(l))
	var losses: Array[String] = [_loss_line(0), _loss_line(1)]
	for side: int in 2:
		if general_fell[side]:
			losses.append("%s fell on the field." % _names[side])
	hud.show_result(String(result.get("winner", "")) == "player", lines, losses)

## Hand the result to the campaign (Cross on the result card).
func emit_result() -> void:
	if _emitted or result.is_empty():
		return
	_emitted = true
	EventBus.battle_finished.emit(result)

# =================================================================== feedback

## Every dispatch, timestamped (for tests and tuning tools).
var dispatch_log: Array[String] = []

func dispatch(text: String, good_side: int) -> void:
	if dispatch_log.size() < 400:
		dispatch_log.append("%d %s" % [int(time), text])
	if hud != null:
		hud.dispatch(text, good_side == 0)

func _sfx(id: StringName, p: Vector3, min_gap: float) -> void:
	if not visuals:
		return
	var last: float = float(_sfx_t.get(id, -99.0))
	if time - last < min_gap:
		return
	_sfx_t[id] = time
	AudioDirector.sfx(id, p, self)

# =================================================================== visuals

func _update_visuals(delta: float) -> void:
	var alpha: float = interp_alpha() if phase != Phase.INTRO else 1.0
	var cam_p: Vector3 = camera.cam.global_position if camera != null else Vector3.ZERO
	var anim_rate: float = sim_speed
	var recompute: bool = _frame % 12 == 0
	var k: int = 0
	for s: BattleSoldier in soldiers:
		if recompute:
			var d2: float = cam_p.distance_squared_to(s.pos)
			s.anim_stride = 1 if d2 < 45.0 * 45.0 else (2 if d2 < 95.0 * 95.0 else 4)
		s.tick_visual(delta, _frame, alpha, anim_rate)
		if _rings != null:
			if s.gone() or s.is_general:
				_rings.set_instance_transform(k, Transform3D(Basis().scaled(Vector3(0.001, 0.001, 0.001)), s.position))
			else:
				var p: Vector3 = s.position
				if recompute or s.ground_n == Vector3.ZERO or s.state != BattleSoldier.State.FORMED or s.vel.length_squared() > 0.04:
					s.ground_n = terrain.normal_at(p.x, p.z)
				_rings.set_instance_transform(k, Transform3D(Basis(Quaternion(Vector3.UP, s.ground_n)), p + s.ground_n * 0.07))
		k += 1
	while not _dust_q.is_empty() and _dust_q[0].w <= time:
		var q: Vector4 = _dust_q.pop_front()
		if fx != null:
			fx.dust(Vector3(q.x, q.y, q.z), 0.7)
	# Marching tramp near the camera.
	_march_t -= delta
	if _march_t <= 0.0 and phase == Phase.FIGHT:
		_march_t = 2.5
		for r: BattleRegiment in regiments:
			if r.is_fighting_force() and not r.engaged and r.goal.distance_to(r.anchor) > 4.0 and cam_p.distance_to(r.anchor) < 70.0:
				AudioDirector.sfx(&"march", r.anchor, self, -4.0)
				break
	if hud != null and _frame % 6 == 0:
		_update_hud()

func _update_hud() -> void:
	for side: int in 2:
		var men: int = 0
		var mor: float = 0.0
		for r: BattleRegiment in side_regs(side):
			if r.role == "general" or not r.is_fighting_force():
				continue
			men += r.alive_count()
			mor += minf(1.0, r.morale_frac()) * r.alive_count()
		hud.update_side(side, men, _start_counts[side], mor / float(maxi(1, men)), general_fell[side])
	hud.set_clock(time, sim_speed)
	var mode_name: String = ""
	match camera.mode:
		BattleCamera.Mode.FOCUS: mode_name = "Regiment"
		BattleCamera.Mode.FOLLOW_GENERAL: mode_name = "Following General"
		BattleCamera.Mode.AUTO: mode_name = "Auto-cam"
	hud.set_controls_text(sim_speed, mode_name)
	if camera.mode == BattleCamera.Mode.FOCUS and camera.focus != null:
		var f: BattleRegiment = camera.focus
		hud.set_focus_text("%s %s  —  %s  ·  %d men  ·  morale %d%%" % [side_word(f.side, true), f.display_name,
			f.order_text(), f.alive_count(), int(clampf(f.morale_frac(), 0.0, 1.0) * 100.0)])
	elif camera.mode == BattleCamera.Mode.FOLLOW_GENERAL and generals[0] != null:
		hud.set_focus_text("%s  —  %s" % [_names[0], "fallen" if general_fell[0] else String(ais[0].doctrine.get("name", ""))])
	else:
		hud.set_focus_text("")

# =================================================================== input

func _unhandled_input(event: InputEvent) -> void:
	if not visuals or camera == null:
		return
	if event.is_action_pressed(&"menu"):
		_toggle_pause()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed(&"confirm"):
		get_viewport().set_input_as_handled()
		match phase:
			Phase.INTRO:
				start_fight()
				EventBus.player_action.emit(&"battle_start", "")
			Phase.FIGHT:
				sim_speed = 2.0 if sim_speed < 1.5 else 1.0
				_update_hud()
				EventBus.player_action.emit(&"battle_speed", str(sim_speed))
			Phase.ENDED:
				if _result_shown:
					emit_result()
				else:
					_show_result()
		return
	if event.is_action_pressed(&"tab_next") or event.is_action_pressed(&"tab_prev"):
		_cycle_focus(1 if event.is_action_pressed(&"tab_next") else -1)
		get_viewport().set_input_as_handled()
		EventBus.player_action.emit(&"cycle_regiment", "")
	elif event.is_action_pressed(&"action_triangle"):
		camera.set_mode(BattleCamera.Mode.FREE if camera.mode == BattleCamera.Mode.FOLLOW_GENERAL else BattleCamera.Mode.FOLLOW_GENERAL)
		if camera.mode == BattleCamera.Mode.FOLLOW_GENERAL:
			camera.dist = minf(camera.dist, 30.0)
		get_viewport().set_input_as_handled()
		EventBus.player_action.emit(&"follow_general", "on" if camera.mode == BattleCamera.Mode.FOLLOW_GENERAL else "off")
	elif event.is_action_pressed(&"action_square"):
		camera.set_mode(BattleCamera.Mode.FREE if camera.mode == BattleCamera.Mode.AUTO else BattleCamera.Mode.AUTO)
		get_viewport().set_input_as_handled()
		EventBus.player_action.emit(&"auto_camera", "on" if camera.mode == BattleCamera.Mode.AUTO else "off")

func _cycle_focus(dir: int) -> void:
	var list: Array[BattleRegiment] = []
	for side: int in 2:
		for r: BattleRegiment in side_regs(side):
			if r.role != "general" and r.present_count() > 0:
				list.append(r)
	if list.is_empty():
		return
	_focus_idx = posmod(_focus_idx + dir, list.size())
	camera.set_mode(BattleCamera.Mode.FOCUS)
	camera.focus = list[_focus_idx]
	camera.dist = minf(camera.dist, 38.0)

func _toggle_pause() -> void:
	if get_tree().paused:
		return
	var ov: Control = Overlays.open(&"pause")
	if ov == null:
		# Overlays has no pause screen yet: pause ourselves.
		_own_pause = true
		get_tree().paused = true
		if hud != null:
			hud.set_paused(true)

func _resume_own_pause() -> void:
	_own_pause = false
	get_tree().paused = false
	if hud != null:
		hud.set_paused(false)

func _exit_tree() -> void:
	if _own_pause:
		_own_pause = false
		get_tree().paused = false

const BANNER_SHADER: String = """
shader_type spatial;
render_mode cull_disabled, diffuse_burley;
uniform vec3 primary : source_color = vec3(0.2, 0.3, 0.6);
uniform vec3 secondary : source_color = vec3(0.9, 0.8, 0.4);
void vertex() {
	float u = UV.x;
	float ph = NODE_POSITION_WORLD.x * 0.7 + NODE_POSITION_WORLD.z * 0.3;
	VERTEX.z += (sin(TIME * 3.1 + u * 5.5 + ph) * 0.10 + sin(TIME * 5.3 + u * 9.0 + ph) * 0.03) * u;
	VERTEX.y -= u * u * 0.06;
}
void fragment() {
	vec2 uv = UV;
	if (uv.x > 0.82 && abs(uv.y - 0.5) < (uv.x - 0.82) * 2.4) { discard; }
	vec3 c = primary;
	if (abs(uv.y - 0.5) < 0.09) { c = secondary; }
	if (uv.y < 0.07 || uv.y > 0.93) { c = secondary; }
	ALBEDO = c * 0.85;
	ROUGHNESS = 0.9;
	BACKLIGHT = c * 0.25;
}
"""

const RING_SHADER: String = """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;
varying vec4 col;
varying vec3 wv;
void vertex() { col = COLOR; wv = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float r = length(UV - vec2(0.5)) * 2.0;
	float a = smoothstep(0.62, 0.74, r) * (1.0 - smoothstep(0.86, 1.0, r));
	// Team rings help at overview range only; up close the uniforms speak.
	float d = length(wv - CAMERA_POSITION_WORLD);
	ALBEDO = col.rgb;
	ALPHA = a * 0.55 * smoothstep(28.0, 55.0, d);
}
"""

## Dev: one line per regiment (tools/render_battle.gd, debugging AI).
func debug_dump() -> void:
	print("--- t=%.0f" % time)
	for r: BattleRegiment in regiments:
		print("  %s %-14s %-7s %-16s n=%2d/%2d m=%5.1f ammo=%2d pos=(%6.1f,%5.1f,%6.1f) %-11s fl=%d rr=%d" % [
			"P" if r.side == 0 else "E", r.display_name.substr(0, 14), r.wing, r.order_text(), r.alive_count(),
			r.start_count, r.morale, r.ammo, r.anchor.x, r.anchor.y, r.anchor.z, r.formation_name(), r.flank_hits, r.rear_hits])
