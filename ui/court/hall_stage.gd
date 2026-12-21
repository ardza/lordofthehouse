class_name HallStage
extends Node3D
## The throne hall, built in code and seen from behind and above the throne:
## stone floor and walls, pillars, a carpet runner and banners in the King's
## colours, flickering torches. The petitioner kneels on the carpet, the
## council stands to either side and faction folk crowd the back of the hall.
## Every person is a CharacterVisual whose model id comes from game data.

signal duel_finished

const STONE: Shader = preload("res://ui/shaders/stone.gdshader")
const HALL_W: float = 11.0
const HALL_FRONT: float = 3.0
const HALL_BACK: float = -15.0
const PETITIONER_POS: Vector3 = Vector3(0, 0, -5.2)
const LOOK_HOME: Vector3 = Vector3(0, -0.6, -6.6)
const COUNCIL_SPOTS: Array[Vector3] = [Vector3(-2.2, 0, -3.9), Vector3(2.2, 0, -3.9), Vector3(-2.6, 0, -5.6), Vector3(2.6, 0, -5.6)]

var camera: Camera3D
var petitioner: CharacterVisual
var councillors: Array[CharacterVisual] = []
## [{node: CharacterVisual, faction: String, home: Vector3}]
var crowd: Array[Dictionary] = []

var _primary: Color = Color(0.55, 0.1, 0.1)
var _secondary: Color = Color(0.85, 0.7, 0.3)
var _emblem: String = "stag"
var _torches: Array[OmniLight3D] = []
var _flames: Array[MeshInstance3D] = []
var _t: float = 0.0
var _cam_base: Vector3 = Vector3(0.0, 5.4, 2.4)
var _cam_look: Vector3 = LOOK_HOME
var _look_target: Vector3 = LOOK_HOME
var _heights: Dictionary = {}
var _duelists: Array[CharacterVisual] = []

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var ph: Dictionary = Game.get_player_house()
	var sig: Dictionary = UiStyle.dict(ph, "sigil")
	_primary = UiStyle.col(sig, "primary", _primary)
	_secondary = UiStyle.col(sig, "secondary", _secondary)
	_emblem = UiStyle.s(sig, "emblem", _emblem)
	_build_env()
	_build_room()
	_build_throne()
	_build_banners()
	_build_torches()
	camera = Camera3D.new()
	camera.fov = 50.0
	camera.position = _cam_base
	add_child(camera)
	camera.look_at_from_position(_cam_base, _cam_look, Vector3.UP)
	camera.current = true

# ------------------------------------------------------------- set dressing
func _build_env() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.02, 0.015, 0.012)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.42, 0.32, 0.24)
	env.ambient_light_energy = 0.6
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.05
	env.glow_enabled = true
	env.glow_intensity = 0.7
	env.glow_bloom = 0.08
	env.fog_enabled = true
	env.fog_light_color = Color(0.22, 0.15, 0.10)
	env.fog_density = 0.025
	we.environment = env
	add_child(we)
	var key := SpotLight3D.new()
	key.light_color = Color(1.0, 0.86, 0.68)
	key.light_energy = 6.0
	key.spot_range = 14.0
	key.spot_angle = 24.0
	key.shadow_enabled = true
	add_child(key)
	key.look_at_from_position(Vector3(0.5, 7.5, -2.0), PETITIONER_POS, Vector3.UP)
	var fill := DirectionalLight3D.new()
	fill.light_color = Color(0.55, 0.62, 0.85)
	fill.light_energy = 0.25
	add_child(fill)
	fill.look_at_from_position(Vector3(-3, 6, -14), Vector3(0, 0, -2), Vector3.UP)

func _stone(axis: int, a: Color, b: Color, tile: Vector2) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = STONE
	m.set_shader_parameter(&"axis", axis)
	m.set_shader_parameter(&"stone_a", a)
	m.set_shader_parameter(&"stone_b", b)
	m.set_shader_parameter(&"tile", tile)
	return m

func _box(size_v: Vector3, pos: Vector3, mat: Material, parent: Node3D = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size_v
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	(parent if parent != null else self).add_child(mi)
	return mi

func _plain(c: Color, rough: float = 0.8, metal: float = 0.0, emit: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	if emit > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = emit
	return m

func _build_room() -> void:
	var length: float = HALL_FRONT - HALL_BACK
	var zc: float = (HALL_FRONT + HALL_BACK) * 0.5
	_box(Vector3(HALL_W, 0.2, length), Vector3(0, -0.1, zc), _stone(0, Color(0.42, 0.38, 0.33), Color(0.29, 0.27, 0.24), Vector2(1.2, 1.0)))
	var wall := _stone(2, Color(0.36, 0.32, 0.28), Color(0.24, 0.22, 0.20), Vector2(1.4, 0.6))
	_box(Vector3(0.6, 9.0, length), Vector3(-HALL_W * 0.5 - 0.3, 4.5, zc), wall)
	_box(Vector3(0.6, 9.0, length), Vector3(HALL_W * 0.5 + 0.3, 4.5, zc), wall)
	_box(Vector3(HALL_W + 1.2, 9.0, 0.6), Vector3(0, 4.5, HALL_BACK - 0.3), _stone(1, Color(0.36, 0.32, 0.28), Color(0.24, 0.22, 0.20), Vector2(1.4, 0.6)))
	# Tall windows in the back wall, moonlight blue.
	for x: float in [-2.6, 2.6]:
		_box(Vector3(1.1, 3.6, 0.1), Vector3(x, 4.6, HALL_BACK + 0.02), _plain(Color(0.45, 0.55, 0.85), 1.0, 0.0, 1.4))
		_box(Vector3(1.3, 0.2, 0.3), Vector3(x, 2.75, HALL_BACK + 0.1), _plain(Color(0.2, 0.18, 0.16)))
	# Pillars down both sides.
	var pillar_mat := _stone(1, Color(0.46, 0.42, 0.37), Color(0.34, 0.31, 0.28), Vector2(0.9, 0.45))
	for z: float in [0.2, -3.4, -7.0, -10.6, -14.0]:
		for side: float in [-1.0, 1.0]:
			var p := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.42
			cm.bottom_radius = 0.48
			cm.height = 8.0
			p.mesh = cm
			p.material_override = pillar_mat
			p.position = Vector3(side * 3.9, 4.0, z)
			add_child(p)
			_box(Vector3(1.2, 0.3, 1.2), Vector3(side * 3.9, 0.15, z), pillar_mat)
	# Carpet runner in the King's colours, with a gold border.
	_box(Vector3(2.2, 0.03, 13.0), Vector3(0, 0.015, -6.0), _plain(_secondary.darkened(0.25), 0.9))
	_box(Vector3(1.9, 0.04, 13.0), Vector3(0, 0.02, -6.0), _plain(_primary.darkened(0.15), 0.95))
	# The crowd's rail.
	var wood := _plain(Color(0.28, 0.17, 0.09), 0.7)
	_box(Vector3(7.0, 0.12, 0.12), Vector3(0, 0.95, -8.0), wood)
	for x2: float in [-3.4, -1.7, 1.7, 3.4]:
		_box(Vector3(0.12, 0.95, 0.12), Vector3(x2, 0.47, -8.0), wood)

func _build_throne() -> void:
	var stone := _stone(1, Color(0.5, 0.46, 0.4), Color(0.38, 0.35, 0.31), Vector2(0.8, 0.4))
	_box(Vector3(5.0, 0.25, 3.0), Vector3(0, 0.125, 1.4), stone)
	_box(Vector3(4.0, 0.25, 2.4), Vector3(0, 0.375, 1.5), stone)
	var wood := _plain(Color(0.22, 0.12, 0.06), 0.55)
	var gold := _plain(Color(0.85, 0.65, 0.25), 0.3, 0.8)
	var cloth := _plain(_primary, 0.9)
	var t := Node3D.new()
	t.position = Vector3(0, 0.5, 1.5)
	add_child(t)
	_box(Vector3(1.4, 0.55, 1.1), Vector3(0, 0.28, 0), wood, t)
	_box(Vector3(1.2, 0.12, 0.95), Vector3(0, 0.6, -0.02), cloth, t)
	_box(Vector3(1.5, 2.4, 0.22), Vector3(0, 1.2, 0.5), wood, t)
	_box(Vector3(1.1, 1.7, 0.06), Vector3(0, 1.3, 0.38), cloth, t)
	_box(Vector3(0.22, 0.75, 1.1), Vector3(-0.75, 0.55, 0), wood, t)
	_box(Vector3(0.22, 0.75, 1.1), Vector3(0.75, 0.55, 0), wood, t)
	_box(Vector3(1.6, 0.14, 0.3), Vector3(0, 2.45, 0.5), gold, t)
	for x: float in [-0.7, 0.0, 0.7]:
		var s := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.11
		sm.height = 0.22
		s.mesh = sm
		s.material_override = gold
		s.position = Vector3(x, 2.62 + (0.1 if x == 0.0 else 0.0), 0.5)
		t.add_child(s)

func _banner_texture() -> ViewportTexture:
	var vp := SubViewport.new()
	vp.size = Vector2i(256, 420)
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)
	var b := SigilBadge.new()
	b.shape = &"banner"
	b.emblem = _emblem
	b.primary = _primary
	b.secondary = _secondary
	b.custom_minimum_size = Vector2(256, 420)
	b.size = Vector2(256, 420)
	vp.add_child(b)
	return vp.get_texture()

func _build_banners() -> void:
	var tex: ViewportTexture = _banner_texture()
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	m.alpha_scissor_threshold = 0.4
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 0.95
	m.emission_enabled = true
	m.emission_texture = tex
	m.emission = Color(1, 1, 1)
	m.emission_energy_multiplier = 0.12
	var spots: Array[Array] = [
		[Vector3(-HALL_W * 0.5 + 0.05, 4.2, -5.2), PI * 0.5], [Vector3(HALL_W * 0.5 - 0.05, 4.2, -5.2), -PI * 0.5],
		[Vector3(-HALL_W * 0.5 + 0.05, 4.2, -8.8), PI * 0.5], [Vector3(HALL_W * 0.5 - 0.05, 4.2, -8.8), -PI * 0.5],
		[Vector3(0, 5.2, HALL_BACK + 0.06), 0.0],
	]
	for sp: Array in spots:
		var q := MeshInstance3D.new()
		var qm := QuadMesh.new()
		var big: bool = float(sp[1]) == 0.0
		qm.size = Vector2(2.2, 3.6) if big else Vector2(1.6, 2.6)
		q.mesh = qm
		q.material_override = m
		q.position = sp[0]
		q.rotation.y = sp[1]
		add_child(q)
		var rod := _box(Vector3(qm.size.x + 0.3, 0.08, 0.08), Vector3(0, qm.size.y * 0.5 + 0.05, 0.02), _plain(Color(0.7, 0.55, 0.25), 0.4, 0.7), q)
		rod.rotation = Vector3.ZERO

func _build_torches() -> void:
	var flame_mat := _plain(Color(1.0, 0.55, 0.18), 1.0, 0.0, 6.0)
	flame_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var iron := _plain(Color(0.12, 0.11, 0.1), 0.5, 0.6)
	for z: float in [-3.4, -7.0, -10.6]:
		for side: float in [-1.0, 1.0]:
			var base := Vector3(side * 3.35, 2.6, z)
			_box(Vector3(0.12, 0.45, 0.12), base, iron)
			var f := MeshInstance3D.new()
			var sm := SphereMesh.new()
			sm.radius = 0.11
			sm.height = 0.34
			f.mesh = sm
			f.material_override = flame_mat
			f.position = base + Vector3(0, 0.36, 0)
			add_child(f)
			_flames.append(f)
			var l := OmniLight3D.new()
			l.light_color = Color(1.0, 0.62, 0.32)
			l.light_energy = 2.4
			l.omni_range = 7.5
			l.omni_attenuation = 1.4
			l.position = base + Vector3(-side * 0.3, 0.5, 0)
			add_child(l)
			_torches.append(l)

func _process(delta: float) -> void:
	_t += delta
	for i: int in _torches.size():
		var k: float = sin(_t * 9.0 + float(i) * 1.7) * 0.5 + sin(_t * 23.0 + float(i) * 3.1) * 0.3
		_torches[i].light_energy = 2.4 + k * 0.35
		_flames[i].scale = Vector3(1.0, 1.0 + k * 0.12, 1.0)
	_cam_look = _cam_look.lerp(_look_target, 1.0 - exp(-delta * 2.5))
	var sway := Vector3(sin(_t * 0.25) * 0.08, sin(_t * 0.31) * 0.04, 0)
	if camera != null:
		camera.look_at_from_position(_cam_base + sway, _cam_look, Vector3.UP)

# ------------------------------------------------------------- people
func _spawn(model: String, pos: Vector3, face: Vector3) -> CharacterVisual:
	var v := CharacterVisual.new()
	if model != "":
		v.model_id = StringName(model)
	v.position = pos
	add_child(v)
	face_toward(v, face)
	return v

static func face_toward(v: Node3D, target: Vector3) -> void:
	var d: Vector3 = target - v.position
	d.y = 0.0
	if d.length() > 0.01:
		v.rotation.y = atan2(-d.x, -d.z)

## Builds the cast from a hearing dict (see CourtApi). Clears any earlier cast.
func set_cast(hearing: Dictionary, extra_models: Array[String]) -> void:
	if petitioner != null and is_instance_valid(petitioner):
		petitioner.queue_free()
	for n: CharacterVisual in councillors:
		if is_instance_valid(n):
			n.queue_free()
	for c: Dictionary in crowd:
		(c["node"] as Node).queue_free()
	councillors.clear()
	crowd.clear()
	petitioner = null
	var throne := Vector3(0, 0, 1.5)
	if not hearing.is_empty():
		petitioner = _spawn(UiStyle.s(hearing, "portrait"), PETITIONER_POS, throne)
	var council: Array = UiStyle.arr(hearing, "council")
	for i: int in mini(council.size(), COUNCIL_SPOTS.size()):
		var spot: Vector3 = COUNCIL_SPOTS[i]
		var cv := _spawn(UiStyle.s(council[i] as Dictionary, "portrait"), spot, Vector3(0, 0, spot.z + 1.2))
		councillors.append(cv)
	var models: Array[String] = extra_models.duplicate()
	var fac: Array = UiStyle.arr(hearing, "crowd")
	var slot: int = 0
	var cols: int = maxi(1, fac.size())
	for fi: int in fac.size():
		var fd: Dictionary = fac[fi]
		var m: String = UiStyle.s(fd, "model")
		for k: int in 2:
			var row: int = slot % 2
			@warning_ignore("integer_division")
			var col: int = slot / 2
			var x: float = lerpf(-3.0, 3.0, float(col) / float(cols - 1)) if cols > 1 else 0.0
			var pos := Vector3(x + (0.35 if row == 1 else 0.0), 0, -9.0 - float(row) * 1.1)
			var model: String = m if m != "" else (models[(slot * 7 + fi) % models.size()] if not models.is_empty() else "")
			var cv2 := _spawn(model, pos, Vector3(pos.x * 0.4, 0, PETITIONER_POS.z))
			crowd.append({"node": cv2, "faction": UiStyle.s(fd, "faction"), "home": pos})
			slot += 1

func head_position(v: Node3D) -> Vector3:
	if v == null or not is_instance_valid(v):
		return Vector3.ZERO
	var h: float = _height_of(v)
	return v.global_position + Vector3(0, h + 0.15, 0)

func _height_of(v: Node3D) -> float:
	if _heights.has(v):
		return float(_heights[v])
	var top: float = 0.0
	for n: Node in v.find_children("*", "VisualInstance3D", true, false):
		var vi: VisualInstance3D = n
		var ab: AABB = vi.global_transform * vi.get_aabb()
		top = maxf(top, ab.end.y - v.global_position.y)
	if top < 0.3:
		top = 1.5
	_heights[v] = top
	return top

func screen_pos(world: Vector3) -> Vector2:
	return camera.unproject_position(world) if camera != null else Vector2.ZERO

func look_at_point(p: Vector3) -> void:
	_look_target = LOOK_HOME + Vector3(p.x * 0.3, 0, 0)

func look_home() -> void:
	_look_target = LOOK_HOME

## A councillor walks a step toward the carpet to whisper, then back.
func step_forward(i: int, forward: bool) -> void:
	if i < 0 or i >= councillors.size():
		return
	var v: CharacterVisual = councillors[i]
	var home: Vector3 = COUNCIL_SPOTS[i]
	var dest: Vector3 = home + Vector3(-signf(home.x) * 0.55, 0, 0.7) if forward else home
	v.play(&"walk")
	face_toward(v, dest)
	var tw: Tween = create_tween()
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.tween_property(v, "position", dest, 0.6).set_trans(Tween.TRANS_SINE)
	tw.tween_callback(func() -> void:
		v.play(&"idle")
		face_toward(v, Vector3(0, 0, 1.5) if forward else Vector3(0, 0, home.z + 1.2)))
	if forward:
		look_at_point(dest)
	else:
		look_home()

## Faction folk who like the verdict edge forward; those who don't, back off.
func crowd_lean(lean_by_faction: Dictionary) -> void:
	for c: Dictionary in crowd:
		var v: CharacterVisual = c["node"]
		var home: Vector3 = c["home"]
		var l: float = float(lean_by_faction.get(str(c["faction"]), 0.0))
		var tw: Tween = create_tween()
		tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		tw.tween_property(v, "position", home + Vector3(0, 0, l * 0.45), 0.35)

## kind per faction: "cheer" | "murmur" | "jeer"
func crowd_react(kind_by_faction: Dictionary, default_kind: String) -> void:
	var i: int = 0
	for c: Dictionary in crowd:
		var v: CharacterVisual = c["node"]
		var kind: String = str(kind_by_faction.get(str(c["faction"]), default_kind))
		var delay: float = 0.07 * float(i % 5)
		i += 1
		get_tree().create_timer(delay, true).timeout.connect(_react_one.bind(v, kind))

func _react_one(v: CharacterVisual, kind: String) -> void:
	if not is_instance_valid(v):
		return
	if kind == "cheer":
		v.play_once(&"cheer")
	elif kind == "jeer" or randf() < 0.5:
		v.play_once(&"hit")

## Trial by combat: two champions meet on the carpet. Emits duel_finished.
func play_duel(a_model: String, b_model: String, a_wins: bool) -> void:
	for d: CharacterVisual in _duelists:
		if is_instance_valid(d):
			d.queue_free()
	_duelists.clear()
	if petitioner != null:
		petitioner.visible = false
	var a := _spawn(a_model, Vector3(-2.2, 0, -5.6), Vector3(2, 0, -5.6))
	var b := _spawn(b_model, Vector3(2.2, 0, -5.6), Vector3(-2, 0, -5.6))
	_duelists = [a, b]
	look_at_point(Vector3(0, 0, -5.6))
	a.play(&"walk")
	b.play(&"walk")
	var tw: Tween = create_tween()
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.tween_property(a, "position", Vector3(-0.75, 0, -5.6), 1.0)
	tw.parallel().tween_property(b, "position", Vector3(0.75, 0, -5.6), 1.0)
	tw.tween_callback(func() -> void:
		a.play(&"idle")
		b.play(&"idle"))
	var winner: CharacterVisual = a if a_wins else b
	var loser: CharacterVisual = b if a_wins else a
	var beats: Array[Array] = [[a, b], [b, a], [a, b], [b, a], [winner, loser]]
	for i: int in beats.size():
		var atk: CharacterVisual = beats[i][0]
		var dfn: CharacterVisual = beats[i][1]
		var last: bool = i == beats.size() - 1
		tw.tween_interval(0.25)
		tw.tween_callback(func() -> void:
			atk.play_once(&"attack" if i % 2 == 0 else &"attack_alt")
			AudioDirector.sfx_2d(&"clash", -4.0)
			Haptics.pulse(&"clash", 0.6))
		tw.tween_interval(0.35)
		tw.tween_callback(func() -> void:
			if last:
				dfn.play_once(&"death")
				AudioDirector.sfx_2d(&"death")
			else:
				dfn.play_once(&"block" if randf() < 0.6 else &"hit"))
		tw.tween_interval(0.5)
	tw.tween_callback(func() -> void:
		winner.play_once(&"cheer")
		AudioDirector.sfx_2d(&"cheer"))
	tw.tween_interval(1.2)
	tw.tween_callback(func() -> void: duel_finished.emit())
