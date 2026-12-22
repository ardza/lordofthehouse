class_name HallStage
extends Node3D
## The throne hall, seen from behind and above the throne. It is built from
## MegaKit pieces: an uneven-stone floor and walls, clerestory windows that
## let in cool moonlight, stone piers, timber trusses under a plank roof, house
## banners, a raised dais and a long runner carpet, lit warm by torches and
## two iron braziers.
## The petitioner stands on the carpet and the council flanks it. Guards hold
## the dais and the door, and faction folk crowd behind a rail at the back.
## Every person is a CharacterVisual (mrpg_* bodies), dyed by role.

signal duel_finished

const M: String = "res://assets/buildings/megakit/"
const MAT: String = "res://assets/buildings/materials/"
const HALL_HALF: float = 6.0          # interior half width (wall faces at x = +-6)
const HALL_FRONT: float = 4.0
const HALL_BACK: float = -16.0
const WALL_H: float = 3.12            # one MegaKit wall tier
const PIER_X: float = 3.9
const PIER_Z: Array[float] = [-2.0, -6.4, -10.8]
const TRUSS_Z: Array[float] = [2.4, -2.0, -6.4, -10.8, -15.2]
const PETITIONER_POS: Vector3 = Vector3(0, 0, -5.2)
const LOOK_HOME: Vector3 = Vector3(0, -0.6, -6.6)
## Where each councillor stands (and puts his feet when seated: the bench
## is SIT_BACK behind, toward the wall).
const COUNCIL_SPOTS: Array[Vector3] = [Vector3(-2.3, 0, -3.8), Vector3(2.3, 0, -3.8), Vector3(-2.3, 0, -5.2), Vector3(2.3, 0, -5.2)]
const SIT_BACK: float = 0.3
## Seated hand variant per seat (see _SitPose): Marshal's hands on his
## thighs, Coin and Steward folded in the lap, Spymaster leaning in.
const SEAT_SIT: Dictionary = {"marshal": 0, "coin": 3, "spymaster": 1, "steward": 3}
const OUTFIT_DIR: String = "res://assets/outfits/"
const BENCH: String = "res://assets/props/bench/Bench.gltf"
## Animals that come to court: [scene, length m, walk clip, idle clip, walk speed m/s].
const ANIMAL_DIR: String = "res://assets/animals/"
const ANIMALS: Dictionary = {
	"goose": ["goose.glb", 0.8, "Waddle", "Peck", 0.32],
	"chicken": ["chicken.glb", 0.42, "Walk", "Pecking1", 0.3],
	"dog": ["dog.glb", 0.85, "Walking", "Idle", 0.7],
	"pig": ["Pig.fbx", 1.1, "", "Armature|Idle", 0.0],
	"sheep": ["Sheep.fbx", 1.1, "", "Armature|Idle", 0.0],
	"cow": ["Cow.fbx", 2.0, "Armature|WalkSlow", "Armature|Idle", 0.45],
}
## Words in a petition that bring an animal when the data names none.
const ANIMAL_WORDS: Dictionary = {
	"goose": "goose", "geese": "goose", "chicken": "chicken", "hen": "chicken", "pig": "pig", "swine": "pig",
	"sheep": "sheep", "ewe": "sheep", "cow": "cow", "dog": "dog", "hound": "dog",
}
const THRONE: Vector3 = Vector3(0, 0, 1.5)

## KayKit portrait ids in game data -> grounded mrpg bodies.
const PORTRAIT_MODEL: Dictionary = {
	"knight": "mrpg_knight", "barbarian": "mrpg_smith", "mage": "mrpg_peasant_f",
	"rogue": "mrpg_peasant", "rogue_hooded": "mrpg_peasant",
}
## Councillors dress for their seat, not their portrait (no plate at table
## except the Marshal's).
const SEAT_MODEL: Dictionary = {
	"marshal": "mrpg_knight", "coin": "mrpg_peasant", "spymaster": "mrpg_peasant", "steward": "mrpg_peasant_f",
}
## Robe dye per seat. The Spymaster wears charcoal, near-black.
const SEAT_DYE: Dictionary = {
	"coin": Color(0.42, 0.62, 0.46), "steward": Color(0.95, 0.82, 0.62),
}
## Two looks per faction row: [model, dye].
const FACTION_DRESS: Dictionary = {
	"commoners": [["mrpg_peasant", Color(0.82, 0.7, 0.52)], ["mrpg_peasant_f", Color(0.62, 0.66, 0.5)]],
	"merchants": [["mrpg_peasant", Color(0.36, 0.56, 0.5)], ["mrpg_peasant_f", Color(0.85, 0.66, 0.34)]],
	"clergy": [["mrpg_peasant", Color(1, 1, 1)], ["mrpg_peasant_f", Color(1, 1, 1)]],
	"nobles": [["mrpg_peasant_f", Color(0.62, 0.32, 0.66)], ["mrpg_peasant", Color(0.75, 0.22, 0.22)]],
	"army": [["mrpg_man_at_arms", Color(1, 1, 1)], ["mrpg_levy", Color(1, 1, 1)]],
}
const HAIR: Array[Color] = [Color(1, 1, 1), Color(0.42, 0.34, 0.3), Color(0.22, 0.19, 0.18), Color(0.62, 0.5, 0.4),
	Color(0.3, 0.25, 0.22), Color(0.5, 0.48, 0.47)]
## Bodies with free hands (no props) that take a held arm pose.
const CIVILIAN: Array[String] = ["mrpg_peasant", "mrpg_peasant_f"]
## Arm pose per seat (see _BodyPose): coin and steward clasp their hands,
## the spymaster keeps his behind his back, as do others.
const SEAT_POSE: Dictionary = {"coin": 2, "spymaster": 4, "steward": 2}
const CROWD_POSES: Array[int] = [1, 2, 3, 1, 4, 2, 1, 3, 2, 1]
## Petitions that bring something to court: keyword in the petitioner's
## name or the title -> a prop set beside them. (No animal models exist, so
## a goose or a cow is left to the words.)
const PETITION_PROPS: Dictionary = {
	"grain": "res://assets/buildings/village/Bags.glb", "baker": "res://assets/buildings/village/Bags.glb",
	"bread": "res://assets/buildings/village/Bags.glb", "harvest": "res://assets/buildings/village/Bags.glb",
	"chandler": "res://assets/buildings/village/Crate.glb", "merchant": "res://assets/buildings/village/Barrel.glb",
}
## Champions for a trial by combat: [crown side, challenger side].
const DUEL_MODEL: Dictionary = {
	"knight": ["mrpg_knight", "mrpg_rival_knight"], "barbarian": ["mrpg_general", "mrpg_rival_general"],
}

var camera: Camera3D
var petitioner: CharacterVisual
var councillors: Array[CharacterVisual] = []
## [{node: CharacterVisual, faction: String, home: Vector3}]
var crowd: Array[Dictionary] = []

var _primary: Color = Color(0.55, 0.1, 0.1)
var _secondary: Color = Color(0.85, 0.7, 0.3)
var _emblem: String = "tower"
var _torches: Array[OmniLight3D] = []
var _flames: Array[MeshInstance3D] = []
var _t: float = 0.0
var _cam_base: Vector3 = Vector3(0.0, 5.4, 2.4)
var _cam_look: Vector3 = LOOK_HOME
var _look_target: Vector3 = LOOK_HOME
var _heights: Dictionary = {}
var _duelists: Array[CharacterVisual] = []
var _guards: Array[CharacterVisual] = []
## Second and third petitioners and anything they brought.
var _extras: Array[Node3D] = []
var _benches_made: bool = false
var _glance_t: float = 2.0
var _mats: Dictionary = {}

static var _aabbs: Dictionary = {}
static var _scenes: Dictionary = {}
static var _dyes: Dictionary = {}

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var ph: Dictionary = Game.get_player_house()
	var sig: Dictionary = UiStyle.dict(ph, "sigil")
	_primary = UiStyle.col(sig, "primary", _primary)
	_secondary = UiStyle.col(sig, "secondary", _secondary)
	_emblem = UiStyle.s(sig, "emblem", _emblem)
	_build_env()
	_build_shell()
	_build_roof()
	_build_dais()
	_build_carpet_and_rail()
	_build_banners()
	_build_fires()
	_build_guards()
	camera = Camera3D.new()
	camera.fov = 50.0
	camera.position = _cam_base
	add_child(camera)
	camera.look_at_from_position(_cam_base, _cam_look, Vector3.UP)
	camera.current = true

## Dev/establishing view: pulls the camera up and back over the throne so the
## whole hall reads. Visual only.
func set_establishing(on: bool) -> void:
	_cam_base = Vector3(0.9, 5.7, 0.4) if on else Vector3(0.0, 5.4, 2.4)
	_look_target = Vector3(0.3, 0.9, -10.0) if on else LOOK_HOME
	_cam_look = _look_target
	if camera != null:
		camera.fov = 62.0 if on else 50.0

# ------------------------------------------------------------- lighting
func _build_env() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.015, 0.018, 0.03)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.4, 0.42, 0.48)
	env.ambient_light_energy = 0.36
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.2
	env.glow_enabled = true
	env.glow_intensity = 0.6
	env.glow_bloom = 0.05
	env.fog_enabled = true
	env.fog_light_color = Color(0.1, 0.11, 0.15)
	env.fog_density = 0.022
	env.adjustment_enabled = true
	env.adjustment_saturation = 0.86
	env.adjustment_contrast = 1.06
	we.environment = env
	add_child(we)
	# Warm key on the petitioner's spot (the only shadowed spot).
	var key := SpotLight3D.new()
	key.light_color = Color(1.0, 0.9, 0.78)
	key.light_energy = 4.2
	key.spot_range = 15.0
	key.spot_angle = 28.0
	key.spot_angle_attenuation = 1.6
	key.shadow_enabled = true
	add_child(key)
	key.look_at_from_position(Vector3(0.8, 7.8, -1.2), PETITIONER_POS, Vector3.UP)
	# Cool fill from the windows' side (no shadows: no hard pools on the
	# floor), so the stone reads grey-brown against the warm fires.
	var fill := DirectionalLight3D.new()
	fill.light_color = Color(0.62, 0.72, 0.95)
	fill.light_energy = 0.42
	add_child(fill)
	fill.look_at_from_position(Vector3(6, 10, -12), Vector3(-1, 0, -4), Vector3.UP)
	# Soft moonlight falling from the back windows over the crowd.
	var moon := SpotLight3D.new()
	moon.light_color = Color(0.5, 0.64, 1.0)
	moon.light_energy = 2.2
	moon.spot_range = 16.0
	moon.spot_angle = 48.0
	moon.spot_angle_attenuation = 2.2
	add_child(moon)
	moon.look_at_from_position(Vector3(0, 7.5, HALL_BACK + 0.6), Vector3(0, 0, -8.5), Vector3.UP)

# ------------------------------------------------------------- piece helpers
func _mat(mat_name: String) -> Material:
	if not _mats.has(mat_name):
		_mats[mat_name] = load(MAT + mat_name + ".tres")
	return _mats[mat_name] as Material

## A triplanar material at a finer scale (smaller stones on piers and steps).
func _fine(mat_name: String, scale: float) -> Material:
	var key: String = "%s@%.2f" % [mat_name, scale]
	if not _mats.has(key):
		var m: ShaderMaterial = (_mat(mat_name) as ShaderMaterial).duplicate() as ShaderMaterial
		m.set_shader_parameter(&"tex_scale", scale)
		_mats[key] = m
	return _mats[key] as Material

func _tinted(mat_name: String, c: Color) -> ShaderMaterial:
	var m: ShaderMaterial = (_mat(mat_name) as ShaderMaterial).duplicate() as ShaderMaterial
	m.set_shader_parameter(&"tint", Vector3(c.r, c.g, c.b))
	return m

static func _scene(path: String) -> PackedScene:
	if not _scenes.has(path):
		_scenes[path] = load(path)
	return _scenes[path] as PackedScene

## Local bounds of a piece (all meshes, with their node transforms).
static func _bounds(path: String) -> AABB:
	if _aabbs.has(path):
		return _aabbs[path] as AABB
	var n: Node3D = _scene(path).instantiate() as Node3D
	var out := AABB()
	var first: bool = true
	for c: Node in n.find_children("*", "MeshInstance3D", true, false):
		var mi := c as MeshInstance3D
		var xf := Transform3D()
		var p: Node = mi
		while p != n and p is Node3D:
			xf = (p as Node3D).transform * xf
			p = p.get_parent()
		var b: AABB = xf * mi.mesh.get_aabb()
		out = b if first else out.merge(b)
		first = false
	n.free()
	_aabbs[path] = out
	return out

## Places a piece so its local bottom-centre lands on `anchor`, turned by
## `yaw`, scaled so its bounds match `size` on any non-zero axis.
func _place(path: String, anchor: Vector3, yaw: float = 0.0, size: Vector3 = Vector3.ZERO, parent: Node3D = null) -> Node3D:
	var ab: AABB = _bounds(path)
	var sc := Vector3.ONE
	for i: int in 3:
		if size[i] > 0.0 and ab.size[i] > 0.001:
			sc[i] = size[i] / ab.size[i]
	var n: Node3D = _scene(path).instantiate() as Node3D
	var b := Basis(Vector3.UP, yaw) * Basis.from_scale(sc)
	var bc := Vector3(ab.position.x + ab.size.x * 0.5, ab.position.y, ab.position.z + ab.size.z * 0.5)
	n.transform = Transform3D(b, anchor - b * bc)
	(parent if parent != null else self).add_child(n)
	return n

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

# ------------------------------------------------------------- the hall
func _build_shell() -> void:
	# Floor: 2 m uneven-stone tiles.
	var z: float = HALL_FRONT - 1.0
	while z > HALL_BACK:
		var x: float = -HALL_HALF + 1.0
		while x < HALL_HALF:
			_place(M + "Floor_UnevenBrick.gltf", Vector3(x, -0.02, z), 0.0, Vector3(2.0, 0.0, 2.0))
			x += 2.0
		z -= 2.0
	# Side walls: plain lower tier, clerestory windows above.
	var wi: int = 0
	z = HALL_FRONT - 1.0
	while z > HALL_BACK:
		for side: float in [-1.0, 1.0]:
			var yaw: float = -PI * 0.5 * side   # local +Z (the brick face) inward
			var a := Vector3(side * (HALL_HALF + 0.16), 0, z)
			_place(M + "Wall_UnevenBrick_Straight.gltf", a, yaw)
			var upper: String = "Wall_UnevenBrick_Window_Thin_Round.gltf" if wi % 2 == 1 else "Wall_UnevenBrick_Straight.gltf"
			_place(M + upper, a + Vector3(0, WALL_H, 0), yaw)
			if wi % 2 == 1:
				_place(M + "Window_Thin_Round1.gltf", a + Vector3(0, WALL_H, 0), yaw)
		wi += 1
		z -= 2.0
	# Back wall with the great door on the carpet's line, and its gable.
	for xi: int in range(-3, 4):
		var a2 := Vector3(float(xi) * 2.0, 0, HALL_BACK - 0.16)
		var door: bool = xi == 0
		_place(M + ("Wall_UnevenBrick_Door_Round.gltf" if door else "Wall_UnevenBrick_Straight.gltf"), a2)
		if door:
			_place(M + "Door_8_Round.gltf", a2)
		var win: bool = absi(xi) == 2
		_place(M + ("Wall_UnevenBrick_Window_Wide_Round.gltf" if win else "Wall_UnevenBrick_Straight.gltf"), a2 + Vector3(0, WALL_H, 0))
		if win:
			_place(M + "Window_Wide_Round1.gltf", a2 + Vector3(0, WALL_H, 0))
		if absi(xi) <= 2:
			_place(M + "Wall_UnevenBrick_Straight.gltf", a2 + Vector3(0, WALL_H * 2.0, 0))
	# Moonlit sky beyond the windows (only seen through the openings).
	var sky := _plain(Color(0.2, 0.3, 0.6), 1.0, 0.0, 1.3)
	sky.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for side2: float in [-1.0, 1.0]:
		_box(Vector3(0.05, WALL_H * 2.0, HALL_FRONT - HALL_BACK), Vector3(side2 * (HALL_HALF + 1.2), WALL_H, (HALL_FRONT + HALL_BACK) * 0.5), sky)
	_box(Vector3(HALL_HALF * 2.0, WALL_H * 2.0, 0.05), Vector3(0, WALL_H, HALL_BACK - 1.2), sky)
	# Stone piers: engaged at the walls, free-standing along the aisles.
	for pz: float in PIER_Z:
		for side3: float in [-1.0, 1.0]:
			_pier(Vector3(side3 * PIER_X, 0, pz), 0.8)
			_pier(Vector3(side3 * (HALL_HALF - 0.2), 0, pz), 0.7)
	for side4: float in [-1.0, 1.0]:
		_pier(Vector3(side4 * (HALL_HALF - 0.2), 0, HALL_BACK + 0.6), 0.7)
		# Timber arcade between the free piers.
		for i: int in PIER_Z.size() - 1:
			var mid: float = (PIER_Z[i] + PIER_Z[i + 1]) * 0.5
			_place(M + "Wall_Arch.gltf", Vector3(side4 * PIER_X, WALL_H + 0.1, mid), PI * 0.5, Vector3(PIER_Z[i] - PIER_Z[i + 1] - 0.8, 2.6, 0.0))
	# Skirting along the walls.
	var dark: Material = _mat("TP_StoneDark")
	for side5: float in [-1.0, 1.0]:
		_box(Vector3(0.3, 0.35, HALL_FRONT - HALL_BACK), Vector3(side5 * (HALL_HALF - 0.12), 0.17, (HALL_FRONT + HALL_BACK) * 0.5), dark)

## A square stone pier two tiers tall, with a plinth and a capital.
func _pier(at: Vector3, w: float) -> void:
	var stone: Material = _fine("TP_Stone", 0.9)
	var dark: Material = _fine("TP_StoneDark", 1.1)
	_box(Vector3(w + 0.3, 0.4, w + 0.3), at + Vector3(0, 0.2, 0), dark)
	_box(Vector3(w, WALL_H * 2.0 - 0.6, w), at + Vector3(0, 0.4 + (WALL_H * 2.0 - 0.6) * 0.5, 0), stone)
	_box(Vector3(w + 0.24, 0.24, w + 0.24), at + Vector3(0, WALL_H * 2.0 - 0.08, 0), dark)

func _build_roof() -> void:
	var wood: Material = _mat("TP_WoodDark")
	var top: float = WALL_H * 2.0
	var ridge: float = top + 3.2
	var span: float = HALL_HALF + 0.3
	var slope_len: float = sqrt(span * span + (ridge - top) * (ridge - top))
	var ang: float = atan2(ridge - top, span)
	var length: float = HALL_FRONT - HALL_BACK
	var zc: float = (HALL_FRONT + HALL_BACK) * 0.5
	# Plank roof underside.
	for side: float in [-1.0, 1.0]:
		var p := _box(Vector3(slope_len + 0.4, 0.12, length), Vector3(side * span * 0.5, (top + ridge) * 0.5 + 0.25, zc), wood)
		p.rotation.z = -side * ang
	_box(Vector3(0.35, 0.4, length), Vector3(0, ridge, zc), wood)
	# Trusses: log tie beam, rafters, king post, struts and wall braces.
	for tz: float in TRUSS_Z:
		_place(M + "Roof_Log.gltf", Vector3(0, top + 0.05, tz), PI * 0.5, Vector3(0, 0.36, HALL_HALF * 2.0 + 0.4))
		for side2: float in [-1.0, 1.0]:
			var r := _box(Vector3(slope_len, 0.3, 0.26), Vector3(side2 * span * 0.5, (top + ridge) * 0.5, tz), wood)
			r.rotation.z = -side2 * ang
			var s := _box(Vector3(0.18, 1.6, 0.18), Vector3(side2 * 1.6, top + 1.0, tz), wood)
			s.rotation.z = side2 * 0.55
			_place(M + "Prop_Support.gltf", Vector3(side2 * (HALL_HALF - 0.05), WALL_H * 2.0 - 1.75, tz), -side2 * PI * 0.5, Vector3(0, 1.7, 1.6))
		_box(Vector3(0.24, ridge - top, 0.24), Vector3(0, (top + ridge) * 0.5, tz), wood)

func _build_dais() -> void:
	var stone: Material = _fine("TP_Stone", 0.8)
	var dark: Material = _fine("TP_StoneDark", 1.1)
	# Two broad steps up to the throne.
	_box(Vector3(9.0, 0.25, 4.2), Vector3(0, 0.125, 1.9), stone)
	_box(Vector3(9.1, 0.06, 0.12), Vector3(0, 0.25, -0.2), dark)
	_box(Vector3(6.0, 0.25, 3.0), Vector3(0, 0.375, 2.5), stone)
	_box(Vector3(6.1, 0.06, 0.12), Vector3(0, 0.5, 1.0), dark)
	var wood: Material = _mat("TP_WoodDark")
	var gold := _plain(Color(0.78, 0.6, 0.28), 0.35, 0.85)
	var cloth := _plain(_primary.darkened(0.1), 0.92)
	var t := Node3D.new()
	t.position = THRONE + Vector3(0, 0.5, 0)
	add_child(t)
	_box(Vector3(1.5, 0.6, 1.15), Vector3(0, 0.3, 0), wood, t)
	_box(Vector3(1.25, 0.12, 0.95), Vector3(0, 0.66, -0.02), cloth, t)
	_box(Vector3(1.6, 2.7, 0.24), Vector3(0, 1.35, 0.5), wood, t)
	_box(Vector3(1.15, 1.9, 0.05), Vector3(0, 1.45, 0.37), cloth, t)
	for sx: float in [-0.8, 0.8]:
		_box(Vector3(0.24, 0.85, 1.15), Vector3(sx, 0.55, 0), wood, t)
		var fin := MeshInstance3D.new()
		var fm := SphereMesh.new()
		fm.radius = 0.1
		fm.height = 0.2
		fin.mesh = fm
		fin.material_override = gold
		fin.position = Vector3(sx, 2.94, 0.5)
		t.add_child(fin)
	_box(Vector3(1.7, 0.14, 0.32), Vector3(0, 2.75, 0.5), gold, t)

func _build_carpet_and_rail() -> void:
	var z0: float = -0.2
	var z1: float = HALL_BACK + 0.4
	var run: float = z0 - z1
	var zc: float = (z0 + z1) * 0.5
	var edge: ShaderMaterial = _tinted("TP_Cloth", _secondary.darkened(0.2))
	var field: ShaderMaterial = _tinted("TP_Cloth", _primary.darkened(0.05))
	# Runner: house colour with a border in the second colour, up the steps.
	_box(Vector3(2.3, 0.03, run), Vector3(0, 0.015, zc), edge)
	_box(Vector3(1.95, 0.036, run), Vector3(0, 0.02, zc), field)
	_box(Vector3(2.3, 0.03, 1.2), Vector3(0, 0.265, 0.4), edge)
	_box(Vector3(1.95, 0.036, 1.2), Vector3(0, 0.27, 0.4), field)
	# The crowd's rail: dark timber on squat posts.
	var wood: Material = _mat("TP_WoodDark")
	_box(Vector3(7.4, 0.14, 0.14), Vector3(0, 0.98, -8.0), wood)
	_box(Vector3(7.4, 0.1, 0.1), Vector3(0, 0.5, -8.0), wood)
	for x: float in [-3.6, -1.8, 1.8, 3.6]:
		_box(Vector3(0.16, 1.05, 0.16), Vector3(x, 0.52, -8.0), wood)
	# Long benches down the side aisles, under the banners.
	for bz: float in [-4.2, -8.6, -13.0]:
		for side: float in [-1.0, 1.0]:
			_bench(Vector3(side * (HALL_HALF - 0.75), 0, bz), 1.9, 0.46, side)

## The house charge painted once into a texture (the cloth shader tints it
## with the second colour), so every game emblem shows on the 3D banners.
func _emblem_texture() -> ViewportTexture:
	var vp := SubViewport.new()
	vp.size = Vector2i(256, 256)
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(vp)
	var b := SigilBadge.new()
	b.shape = &"emblem"
	b.emblem = _emblem
	b.primary = Color(0.12, 0.1, 0.1)
	b.secondary = Color.WHITE
	b.custom_minimum_size = Vector2(256, 256)
	b.size = Vector2(256, 256)
	vp.add_child(b)
	return vp.get_texture()

func _build_banners() -> void:
	var sig: Dictionary = {"emblem": "plain", "primary": _primary, "secondary": _secondary}
	var tex: ViewportTexture = _emblem_texture()
	var iron := _plain(Color(0.1, 0.09, 0.085), 0.45, 0.7)
	# Long drops between the side piers, hung from iron rods.
	for z: float in [-4.2, -8.6, -13.0]:
		for side: float in [-1.0, 1.0]:
			var b := Banner.new()
			b.show_pole = false
			b.cloth_size = Vector2(1.3, 3.0)
			b.pole_height = 5.7
			b.wind = 0.12
			b.position = Vector3(side * (HALL_HALF - 0.08), 0, z + side * 0.65)
			b.rotation.y = side * PI * 0.5
			b.emblem_texture = tex
			add_child(b)
			b.set_sigil(sig)
			_box(Vector3(0.06, 0.06, 1.6), Vector3(side * (HALL_HALF - 0.1), 5.47, z), iron)
	# Two great banners on the back wall flanking the door.
	for x: float in [-2.2, 2.2]:
		var g := Banner.new()
		g.show_pole = false
		g.cloth_size = Vector2(1.8, 3.6)
		g.pole_height = 6.1
		g.wind = 0.08
		g.position = Vector3(x - 0.9, 0, HALL_BACK + 0.12)
		g.emblem_texture = tex
		add_child(g)
		g.set_sigil(sig)
		_box(Vector3(2.1, 0.07, 0.07), Vector3(x, 5.87, HALL_BACK + 0.14), iron)
	# Standards on poles at the foot of the dais.
	for side2: float in [-1.0, 1.0]:
		var s := Banner.new()
		s.cloth_size = Vector2(0.9, 1.5)
		s.pole_height = 3.6
		s.wind = 0.1
		s.position = Vector3(side2 * 3.0 - (0.9 if side2 > 0.0 else 0.0), 0.25, 0.3)
		s.emblem_texture = tex
		add_child(s)
		s.set_sigil(sig)

func _build_fires() -> void:
	var flame_mat := _flame_material()
	var iron := _plain(Color(0.09, 0.085, 0.08), 0.5, 0.75)
	# Wall torches on the free piers, facing the carpet.
	for pz: float in [PIER_Z[1], PIER_Z[2]]:
		for side: float in [-1.0, 1.0]:
			var base := Vector3(side * (PIER_X - 0.48), 2.7, pz)
			_box(Vector3(0.08, 0.5, 0.08), base, iron).rotation.z = side * 0.3
			_box(Vector3(0.16, 0.1, 0.16), base + Vector3(-side * 0.08, 0.27, 0), iron)
			_flame(base + Vector3(-side * 0.08, 0.46, 0), 0.1, flame_mat)
			_light(base + Vector3(-side * 0.35, 0.55, 0), 1.7, 8.0)
	# Iron braziers either side of the dais foot.
	var coal := _plain(Color(1.0, 0.35, 0.08), 0.9, 0.0, 3.0)
	for side2: float in [-1.0, 1.0]:
		var at := Vector3(side2 * 2.0, 0, -1.3)
		for k: int in 3:
			var a: float = TAU * float(k) / 3.0 + 0.4
			var leg := _box(Vector3(0.05, 0.85, 0.05), at + Vector3(cos(a) * 0.2, 0.4, sin(a) * 0.2), iron)
			leg.rotation = Vector3(sin(a) * 0.18, 0, -cos(a) * 0.18)
		var bowl := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.36
		cm.bottom_radius = 0.18
		cm.height = 0.26
		bowl.mesh = cm
		bowl.material_override = iron
		bowl.position = at + Vector3(0, 0.92, 0)
		add_child(bowl)
		_box(Vector3(0.5, 0.04, 0.5), at + Vector3(0, 1.04, 0), coal).rotation.y = 0.785
		_flame(at + Vector3(0.04, 1.22, 0.02), 0.17, flame_mat)
		_flame(at + Vector3(-0.08, 1.16, -0.05), 0.12, flame_mat)
		_light(at + Vector3(0, 1.6, 0), 2.5, 9.0)

## A soft additive flame sprite: white-gold core fading through orange.
func _flame_material() -> StandardMaterial3D:
	var g := Gradient.new()
	# Additive: black adds nothing, so the sprite's edge vanishes.
	g.set_color(0, Color(1.0, 0.9, 0.62))
	g.set_color(1, Color(0, 0, 0))
	g.add_point(0.3, Color(0.95, 0.5, 0.12))
	g.add_point(0.7, Color(0.3, 0.07, 0.0))
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.62)
	tex.fill_to = Vector2(0.5, 0.0)
	tex.width = 64
	tex.height = 128
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	m.albedo_color = Color(1.6, 1.3, 1.0)
	return m

func _flame(pos: Vector3, r: float, mat: Material) -> void:
	var f := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(r * 2.6, r * 4.6)
	qm.center_offset = Vector3(0, r * 1.2, 0)
	f.mesh = qm
	f.material_override = mat
	f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	f.position = pos
	add_child(f)
	_flames.append(f)

func _light(pos: Vector3, energy: float, reach: float) -> void:
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.72, 0.48)
	l.light_energy = energy
	l.omni_range = reach
	l.omni_attenuation = 1.3
	l.position = pos
	l.set_meta(&"base", energy)
	add_child(l)
	_torches.append(l)

func _build_guards() -> void:
	var spots: Array[Vector3] = [Vector3(-3.4, 0.25, 0.6), Vector3(3.4, 0.25, 0.6), Vector3(-0.6, 0, HALL_BACK + 1.0), Vector3(2.6, 0, HALL_BACK + 1.0)]
	for i: int in spots.size():
		var g := _spawn("mrpg_man_at_arms", spots[i], spots[i] + Vector3(0, 0, -4.0 if i < 2 else 4.0))
		g.set_team_colors(_primary, _secondary)
		_guards.append(g)

func _process(delta: float) -> void:
	_t += delta
	for i: int in _torches.size():
		var k: float = sin(_t * 9.0 + float(i) * 1.7) * 0.5 + sin(_t * 23.0 + float(i) * 3.1) * 0.3
		var l: OmniLight3D = _torches[i]
		l.light_energy = float(l.get_meta(&"base", 2.4)) * (1.0 + k * 0.14)
	for j: int in _flames.size():
		var k2: float = sin(_t * 11.0 + float(j) * 2.3) * 0.5 + sin(_t * 27.0 + float(j)) * 0.3
		_flames[j].scale = Vector3(1.0 - k2 * 0.05, 1.0 + k2 * 0.14, 1.0 - k2 * 0.05)
	_glance_t -= delta
	if _glance_t <= 0.0:
		_glance_t = randf_range(0.8, 2.2)
		_idle_glance()
	_cam_look = _cam_look.lerp(_look_target, 1.0 - exp(-delta * 2.5))
	var sway := Vector3(sin(_t * 0.25) * 0.08, sin(_t * 0.31) * 0.04, 0)
	if camera != null:
		camera.look_at_from_position(_cam_base + sway, _cam_look, Vector3.UP)

## Someone in the crowd turns their head to a neighbour, then back.
func _idle_glance() -> void:
	if crowd.is_empty():
		return
	var v: CharacterVisual = (crowd[randi() % crowd.size()] as Dictionary)["node"]
	if not is_instance_valid(v):
		return
	var tw: Tween = _head_tween(v)
	if tw == null:
		return
	var yaw: float = randf_range(0.35, 0.6) * (1.0 if randf() < 0.5 else -1.0)
	tw.tween_method(_set_head_yaw.bind(v, 0.0), 0.0, yaw, 0.45).set_trans(Tween.TRANS_SINE)
	tw.tween_interval(randf_range(0.6, 1.4))
	tw.tween_method(_set_head_yaw.bind(v, 0.0), yaw, 0.0, 0.5).set_trans(Tween.TRANS_SINE)

# ------------------------------------------------------------- people
func _spawn(model: String, pos: Vector3, face: Vector3) -> CharacterVisual:
	var v := CharacterVisual.new()
	if model != "":
		v.model_id = StringName(model)
	v.position = pos
	add_child(v)
	face_toward(v, face)
	for n: Node in v.find_children("*", "Skeleton3D", true, false):
		var h := _BodyPose.new()
		h.name = "BodyPose"
		h.phase = randf() * TAU
		h.sway = randf_range(0.02, 0.035)
		n.add_child(h)
		v.set_meta(&"head", h)
		break
	return v

## Re-colours the cloth and leather of one body (metal, faces and hair kept).
## Duplicated materials are shared by every body with the same dye.
func _dye(v: CharacterVisual, cloth: Color) -> void:
	_tint_parts(v, "armor", cloth)

## Hair from a small natural palette, picked by `seed`, so a crowd isn't one
## family of redheads.
func _hair(v: CharacterVisual, seed: int) -> void:
	_tint_parts(v, "hair", HAIR[absi(seed) % HAIR.size()])

func _tint_parts(v: CharacterVisual, token: String, cloth: Color) -> void:
	for n: Node in v.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null:
			continue
		for i: int in mi.mesh.get_surface_count():
			var cur: StandardMaterial3D = mi.get_surface_override_material(i) as StandardMaterial3D
			var src: StandardMaterial3D = cur if cur != null else mi.mesh.surface_get_material(i) as StandardMaterial3D
			if src == null or src.metallic > 0.3 or not String(src.resource_name).contains(token):
				continue
			var key: String = "%d|%s" % [src.get_instance_id(), cloth.to_html()]
			var m: StandardMaterial3D = _dyes.get(key) as StandardMaterial3D
			if m == null:
				m = src.duplicate() as StandardMaterial3D
				m.albedo_color = src.albedo_color * cloth
				_dyes[key] = m
			mi.set_surface_override_material(i, m)

static func face_toward(v: Node3D, target: Vector3) -> void:
	var d: Vector3 = target - v.position
	d.y = 0.0
	if d.length() > 0.01:
		v.rotation.y = atan2(-d.x, -d.z)

static func _petitioner_model(portrait: String) -> String:
	if portrait.begins_with("mrpg_"):
		return portrait
	return str(PORTRAIT_MODEL.get(portrait, "mrpg_peasant"))

static func _council_model(seat: String, portrait: String) -> String:
	if portrait.begins_with("mrpg_"):
		return portrait
	if SEAT_MODEL.has(seat):
		return str(SEAT_MODEL[seat])
	var m: String = str(PORTRAIT_MODEL.get(portrait, "mrpg_peasant"))
	return "mrpg_peasant" if m == "mrpg_smith" else m

## Builds the cast from a hearing dict (see CourtApi). Clears any earlier cast.
## `extra_models` (portrait ids) only fill crowd rows with no faction dress.
func set_cast(hearing: Dictionary, extra_models: Array[String]) -> void:
	if petitioner != null and is_instance_valid(petitioner):
		petitioner.queue_free()
	for n: CharacterVisual in councillors:
		if is_instance_valid(n):
			n.queue_free()
	for c: Dictionary in crowd:
		(c["node"] as Node).queue_free()
	for x: Node3D in _extras:
		if is_instance_valid(x):
			x.queue_free()
	_extras.clear()
	councillors.clear()
	crowd.clear()
	petitioner = null
	if not hearing.is_empty():
		var portrait: String = UiStyle.s(hearing, "portrait")
		var pm: String = _petitioner_model(portrait)
		petitioner = _spawn(pm, PETITIONER_POS, THRONE)
		if pm == "mrpg_knight":
			petitioner.set_team_colors(Color(0.16, 0.2, 0.32), Color(0.8, 0.78, 0.7))
		elif UiStyle.s(hearing, "petitioner_house") != "":
			_dye(petitioner, Color(0.55, 0.3, 0.6) if pm == "mrpg_peasant_f" else Color(0.32, 0.38, 0.62))
		elif portrait == "mage":
			_dye(petitioner, Color(1.2, 1.15, 1.05))
		if _is_cleric(hearing) and CIVILIAN.has(pm):
			_robe(petitioner, "robe_brown")
		_pose(petitioner, 2)
		_add_companions(hearing, pm)
	var council: Array = UiStyle.arr(hearing, "council")
	for i: int in mini(council.size(), COUNCIL_SPOTS.size()):
		var cd: Dictionary = council[i]
		var seat: String = UiStyle.s(cd, "seat")
		var spot: Vector3 = COUNCIL_SPOTS[i]
		var cv := _spawn(_council_model(seat, UiStyle.s(cd, "portrait")), spot, Vector3(0, 0, spot.z))
		cv.set_team_colors(_primary, _secondary)
		_hair(cv, i * 2 + 2)
		_pose(cv, int(SEAT_POSE.get(seat, 4)))
		if SEAT_DYE.has(seat):
			_dye(cv, SEAT_DYE[seat] as Color)
		if seat == "spymaster":
			_robe(cv, "robe_dark")
		_seat(cv, int(SEAT_SIT.get(seat, 0)))
		councillors.append(cv)
	_place_benches()
	var fac: Array = UiStyle.arr(hearing, "crowd")
	var slot: int = 0
	var cols: int = maxi(1, fac.size())
	for fi: int in fac.size():
		var fd: Dictionary = fac[fi]
		var faction: String = UiStyle.s(fd, "faction")
		var dress: Array = FACTION_DRESS.get(faction, []) as Array
		for k: int in 2:
			var row: int = slot % 2
			@warning_ignore("integer_division")
			var col: int = slot / 2
			var x: float = lerpf(-3.2, 3.2, float(col) / float(cols - 1)) if cols > 1 else 0.0
			var pos := Vector3(x + (0.4 if row == 1 else 0.0), 0, -9.0 - float(row) * 1.1)
			var model: String = "mrpg_peasant"
			var dye := Color(1, 1, 1)
			if dress.size() > k:
				model = str((dress[k] as Array)[0])
				dye = (dress[k] as Array)[1] as Color
			elif not extra_models.is_empty():
				model = _petitioner_model(extra_models[(slot * 7 + fi) % extra_models.size()])
			var cv2 := _spawn(model, pos, Vector3(pos.x * 0.4, 0, PETITIONER_POS.z))
			_hair(cv2, slot * 5 + 1)
			_pose(cv2, CROWD_POSES[slot % CROWD_POSES.size()])
			if faction == "army":
				cv2.set_team_colors(_primary, _secondary)
			elif faction == "clergy":
				_robe(cv2, "robe_brown")
			elif dye != Color(1, 1, 1):
				_dye(cv2, dye)
			crowd.append({"node": cv2, "faction": faction, "home": pos})
			slot += 1

## How many people bring this petition: "Two Farmers..." -> 2; a guild or
## a village sends two; one otherwise.
static func petitioner_count(who: String) -> int:
	var w: String = who.to_lower()
	if w.begins_with("three "):
		return 3
	if w.begins_with("two ") or w.begins_with("both "):
		return 2
	for k: String in ["villagers", "guild", "merchants", "farmers", "brothers", "sisters"]:
		if w.contains(k):
			return 2
	return 1

## Companions stand a pace back on either side; a named prop sits by the
## petitioner's feet.
func _add_companions(hearing: Dictionary, model: String) -> void:
	var who: String = UiStyle.s(hearing, "petitioner")
	var n: int = petitioner_count(who)
	var spots: Array[Vector3] = [Vector3(0.85, 0, -0.35), Vector3(-0.85, 0, -0.35)]
	for i: int in mini(n - 1, spots.size()):
		var m: String = model if model != "mrpg_knight" else "mrpg_man_at_arms"
		if CIVILIAN.has(m) and i == 1:
			m = "mrpg_peasant_f" if m == "mrpg_peasant" else "mrpg_peasant"
		var pos: Vector3 = PETITIONER_POS + spots[i]
		var c := _spawn(m, pos, THRONE)
		if CIVILIAN.has(m):
			_dye(c, [Color(0.78, 0.7, 0.56), Color(0.6, 0.64, 0.5)][i] as Color)
		_hair(c, i * 3 + 2)
		_pose(c, 1 if i == 0 else 4)
		_extras.append(c)
	var text: String = (who + " " + UiStyle.s(hearing, "title")).to_lower()
	for k: String in PETITION_PROPS:
		if text.contains(k):
			var path: String = str(PETITION_PROPS[k])
			var ab: AABB = _bounds(path)
			var sc: float = 0.55 / maxf(ab.size.y, 0.01)
			var prop: Node3D = _place(path, PETITIONER_POS + Vector3(-0.6, 0, 0.25), 0.4, ab.size * sc)
			_extras.append(prop)
			break
	_add_animals(hearing, text)

## The petition's own `companions` (e.g. ["goose"]), else any animal its
## name or title mentions. They wander and peck at the petitioners' feet.
func _add_animals(hearing: Dictionary, text: String) -> void:
	var kinds: Array[String] = []
	for c: Variant in UiStyle.arr(hearing, "companions"):
		if ANIMALS.has(str(c)) and not kinds.has(str(c)):
			kinds.append(str(c))
	if kinds.is_empty():
		for w: String in text.split(" ", false):
			var bare: String = w.strip_edges().trim_suffix(",").trim_suffix(".").trim_suffix("'s")
			if ANIMAL_WORDS.has(bare) and not kinds.has(str(ANIMAL_WORDS[bare])):
				kinds.append(str(ANIMAL_WORDS[bare]))
	var spots: Array[Vector3] = [Vector3(0.4, 0, 0.6), Vector3(-0.5, 0, 0.75), Vector3(0.9, 0, 0.9)]
	for i: int in mini(kinds.size(), spots.size()):
		var a := _Animal.new()
		a.def = ANIMALS[kinds[i]] as Array
		a.home = PETITIONER_POS + spots[i]
		a.position = a.home
		add_child(a)
		_extras.append(a)

## Clergy petitions (sealed by the clergy, from one person) come robed.
static func _is_cleric(hearing: Dictionary) -> bool:
	var seal: String = UiStyle.s(hearing, "seal")
	var who: String = UiStyle.s(hearing, "petitioner").to_lower()
	if seal == "faction:clergy" and petitioner_count(who) == 1:
		return true
	for k: String in ["brother ", "father ", "abbot", "abbess", "prior ", "monk", "priest", "friar", "sister "]:
		if who.contains(k):
			return true
	return false

## Hooded robe over the body: the outfit's skinned meshes bound to this
## skeleton by bone name (same armature), hair hidden under the hood.
func _robe(v: CharacterVisual, outfit: String) -> void:
	var sks: Array[Node] = v.find_children("*", "Skeleton3D", true, false)
	if sks.is_empty():
		return
	var sk: Skeleton3D = sks[0] as Skeleton3D
	for m: Node in sk.find_children("*", "MeshInstance3D", true, false):
		if String(m.name).contains("hair"):
			(m as MeshInstance3D).visible = false
	var src: Node = _scene(OUTFIT_DIR + outfit + ".glb").instantiate()
	for m: Node in src.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		var copy := MeshInstance3D.new()
		copy.name = "Outfit_" + mi.name
		copy.mesh = mi.mesh
		copy.skin = mi.skin
		sk.add_child(copy)
		copy.skeleton = NodePath("..")
	src.free()
	_heights.erase(v)

## Sits a councillor on the bench behind his spot (feet at the spot). Armed
## councillors leave their weapons at the door.
func _seat(v: CharacterVisual, hands: int) -> void:
	var sks: Array[Node] = v.find_children("*", "Skeleton3D", true, false)
	if sks.is_empty():
		return
	var sk: Skeleton3D = sks[0] as Skeleton3D
	for m: Node in v.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		if mi.skin == null and not String(mi.name).begins_with("Outfit_"):
			mi.visible = false
	var sit := _SitPose.new()
	sit.name = "SitPose"
	sit.variant = hands
	sit.back_m = SIT_BACK
	sk.add_child(sit)
	sit.setup(sk)
	v.set_meta(&"sit", sit)

## A MegaKit bench of `run` m along z at `seat_h` m, its back (if any)
## toward `wall_side` (-1 left wall, +1 right wall).
func _bench(at: Vector3, run: float, seat_h: float, wall_side: float) -> void:
	var ab: AABB = _bounds(BENCH)
	var long_x: bool = ab.size.x >= ab.size.z
	var sc: float = seat_h / maxf(ab.size.y, 0.001)
	var depth: float = (ab.size.z if long_x else ab.size.x) * sc
	var yaw: float = (PI * 0.5 if long_x else 0.0) + (PI if wall_side > 0.0 else 0.0)
	var size := Vector3(run, seat_h, depth) if long_x else Vector3(depth, seat_h, run)
	_place(BENCH, at, yaw, size)

## Benches under the seated council, one per side, sized to the seat height.
func _place_benches() -> void:
	if _benches_made or councillors.is_empty():
		return
	var sit: _SitPose = councillors[0].get_meta(&"sit", null) as _SitPose
	if sit == null:
		return
	_benches_made = true
	var seat_h: float = sit.seat_height_m()
	var run: float = absf(COUNCIL_SPOTS[0].z - COUNCIL_SPOTS[2].z) + 1.3
	var zc: float = (COUNCIL_SPOTS[0].z + COUNCIL_SPOTS[2].z) * 0.5
	for side: float in [-1.0, 1.0]:
		_bench(Vector3(side * (absf(COUNCIL_SPOTS[0].x) + SIT_BACK + 0.02), 0, zc), run, seat_h, side)

func _pose(v: CharacterVisual, arms: int) -> void:
	if v == null or not v.has_meta(&"head") or not CIVILIAN.has(String(v.model_id)):
		return
	var h: _BodyPose = v.get_meta(&"head") as _BodyPose
	h.arms = arms

## Lets the animation have the arms for a while (a wave, a walk).
func _free_arms(v: CharacterVisual, secs: float) -> void:
	if not is_instance_valid(v) or not v.has_meta(&"head"):
		return
	var h: _BodyPose = v.get_meta(&"head") as _BodyPose
	var tw: Tween = create_tween()
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.tween_property(h, "arm_w", 0.0, 0.15)
	if secs > 0.0:
		tw.tween_interval(secs)
		tw.tween_property(h, "arm_w", 1.0, 0.4)

func _hold_arms(v: CharacterVisual) -> void:
	if is_instance_valid(v) and v.has_meta(&"head"):
		var h: _BodyPose = v.get_meta(&"head") as _BodyPose
		var tw: Tween = create_tween()
		tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		tw.tween_property(h, "arm_w", 1.0, 0.4)

func head_position(v: Node3D) -> Vector3:
	if v == null or not is_instance_valid(v):
		return Vector3.ZERO
	var h: float = _height_of(v)
	return v.global_position + Vector3(0, h + 0.15, 0)

## Top of the body (skinned meshes only, so a raised sword doesn't count).
func _height_of(v: Node3D) -> float:
	if _heights.has(v):
		return float(_heights[v])
	var top: float = 0.0
	for n: Node in v.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = n
		if mi.skin == null and not (mi.get_parent() is Skeleton3D):
			continue
		var ab: AABB = mi.global_transform * mi.get_aabb()
		top = maxf(top, ab.end.y - v.global_position.y)
	if top < 0.3 or top > 2.4:
		top = 1.8
	_heights[v] = top
	return top

func screen_pos(world: Vector3) -> Vector2:
	return camera.unproject_position(world) if camera != null else Vector2.ZERO

func look_at_point(p: Vector3) -> void:
	_look_target = LOOK_HOME + Vector3(p.x * 0.3, 0, 0)

func look_home() -> void:
	_look_target = LOOK_HOME

## A councillor walks a step toward the carpet to whisper, then turns up to
## the throne (the camera) and lifts his head; and back again.
func step_forward(i: int, forward: bool) -> void:
	if i < 0 or i >= councillors.size():
		return
	var v: CharacterVisual = councillors[i]
	var home: Vector3 = COUNCIL_SPOTS[i]
	var dest: Vector3 = home + Vector3(-signf(home.x) * 0.55, 0, 0.7) if forward else home
	var tw: Tween = create_tween()
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	var sit: _SitPose = v.get_meta(&"sit", null) as _SitPose
	if forward and sit != null:
		# Rise from the bench first.
		tw.tween_property(sit, "influence", 0.0, 0.45).set_trans(Tween.TRANS_SINE)
	tw.tween_callback(_start_walk.bind(v, dest))
	tw.tween_property(v, "position", dest, 0.6).set_trans(Tween.TRANS_SINE)
	tw.tween_callback(_arrive.bind(v, forward, home))
	if forward:
		look_at_point(dest)
	else:
		look_home()

func _start_walk(v: CharacterVisual, dest: Vector3) -> void:
	if not is_instance_valid(v):
		return
	v.play(&"walk")
	_free_arms(v, 0.0)
	face_toward(v, dest)

func _arrive(v: CharacterVisual, forward: bool, home: Vector3) -> void:
	if not is_instance_valid(v):
		return
	v.play(&"idle")
	_hold_arms(v)
	var target: Vector3 = Vector3(_cam_base.x, 0, _cam_base.z) if forward else Vector3(0, 0, home.z)
	var from: float = v.rotation.y
	var to: float = from
	var d: Vector3 = target - v.position
	if Vector2(d.x, d.z).length() > 0.01:
		to = from + wrapf(atan2(-d.x, -d.z) - from, -PI, PI)
	var tw: Tween = create_tween()
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.tween_property(v, "rotation:y", to, 0.35).set_trans(Tween.TRANS_SINE)
	var h: _BodyPose = v.get_meta(&"head", null) as _BodyPose
	if h != null:
		tw.parallel().tween_property(h, "pitch", -0.28 if forward else 0.0, 0.4).set_trans(Tween.TRANS_SINE)
	var sit: _SitPose = v.get_meta(&"sit", null) as _SitPose
	if sit != null and not forward:
		tw.tween_property(sit, "influence", 1.0, 0.5).set_trans(Tween.TRANS_SINE)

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
		var delay: float = 0.07 * float(i % 5) + randf() * 0.12
		i += 1
		get_tree().create_timer(delay, true).timeout.connect(_react_one.bind(v, kind))

## Cheers nod (some raise a hand), jeers shake their heads, murmurs turn to
## a neighbour.
func _react_one(v: CharacterVisual, kind: String) -> void:
	if not is_instance_valid(v):
		return
	var tw: Tween = _head_tween(v)
	if kind == "cheer":
		if randf() < 0.35:
			v.play_once(&"cheer")
			_free_arms(v, maxf(v.get_anim_length(&"cheer") - 0.4, 0.6))
		if tw != null:
			for _k: int in 2:
				tw.tween_method(_set_head.bind(v, 0.0), 0.0, 0.32, 0.18).set_trans(Tween.TRANS_SINE)
				tw.tween_method(_set_head.bind(v, 0.0), 0.32, 0.0, 0.22).set_trans(Tween.TRANS_SINE)
	elif kind == "jeer":
		if tw != null:
			var amp: float = 0.42
			for _k2: int in 3:
				tw.tween_method(_set_head_yaw.bind(v, 0.08), 0.0, amp, 0.12).set_trans(Tween.TRANS_SINE)
				tw.tween_method(_set_head_yaw.bind(v, 0.08), amp, -amp, 0.22).set_trans(Tween.TRANS_SINE)
				tw.tween_method(_set_head_yaw.bind(v, 0.08), -amp, 0.0, 0.12).set_trans(Tween.TRANS_SINE)
				amp *= 0.8
	elif tw != null:
		var yaw: float = 0.55 if randf() < 0.5 else -0.55
		tw.tween_method(_set_head_yaw.bind(v, 0.12), 0.0, yaw, 0.3).set_trans(Tween.TRANS_SINE)
		tw.tween_interval(0.9)
		tw.tween_method(_set_head_yaw.bind(v, 0.12), yaw, 0.0, 0.4).set_trans(Tween.TRANS_SINE)

func _head_tween(v: CharacterVisual) -> Tween:
	if not v.has_meta(&"head"):
		return null
	var h: _BodyPose = v.get_meta(&"head") as _BodyPose
	if h.busy != null and h.busy.is_valid():
		h.busy.kill()
	var tw: Tween = create_tween()
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	h.busy = tw
	return tw

## Tween targets: _set_head drives pitch (a nod), _set_head_yaw drives yaw (a
## shake or a glance); the bound argument holds the other angle.
func _set_head(pitch: float, v: CharacterVisual, yaw: float) -> void:
	if is_instance_valid(v) and v.has_meta(&"head"):
		var h: _BodyPose = v.get_meta(&"head") as _BodyPose
		h.pitch = pitch
		h.yaw = yaw

func _set_head_yaw(yaw: float, v: CharacterVisual, pitch: float) -> void:
	_set_head(pitch, v, yaw)

func _duel_model(portrait: String, crown: bool) -> String:
	if portrait.begins_with("mrpg_"):
		return portrait
	var pair: Array = DUEL_MODEL.get(portrait, ["mrpg_knight", "mrpg_rival_man_at_arms"]) as Array
	return str(pair[0 if crown else 1])

## Trial by combat: two champions meet on the carpet. Emits duel_finished.
## a_model / b_model are portrait ids; the crown's man fights in house colours.
func play_duel(a_model: String, b_model: String, a_wins: bool) -> void:
	for d: CharacterVisual in _duelists:
		if is_instance_valid(d):
			d.queue_free()
	_duelists.clear()
	if petitioner != null:
		petitioner.visible = false
	for x: Node3D in _extras:
		if is_instance_valid(x):
			x.visible = false
	var a := _spawn(_duel_model(a_model, true), Vector3(-2.2, 0, -5.6), Vector3(2, 0, -5.6))
	var b := _spawn(_duel_model(b_model, false), Vector3(2.2, 0, -5.6), Vector3(-2, 0, -5.6))
	a.set_team_colors(_primary, _secondary)
	_duelists = [a, b]
	look_at_point(Vector3(0, 0, -5.6))
	a.play(&"walk")
	b.play(&"walk")
	var tw: Tween = create_tween()
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.tween_property(a, "position", Vector3(-0.8, 0, -5.6), 1.0)
	tw.parallel().tween_property(b, "position", Vector3(0.8, 0, -5.6), 1.0)
	tw.tween_callback(func() -> void:
		a.play(&"ready_idle")
		b.play(&"ready_idle"))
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
				dfn.play_once(&"block_hit" if randf() < 0.6 else &"hit"))
		tw.tween_interval(0.5)
	tw.tween_callback(func() -> void:
		winner.play_once(&"cheer")
		AudioDirector.sfx_2d(&"cheer"))
	tw.tween_interval(1.2)
	tw.tween_callback(func() -> void: duel_finished.emit())

## Layered on top of whatever the body is playing, in skeleton space (+X the
## character's left, +Y up, +Z forward):
## - a slow weight shift through the spine;
## - an arm pose for bodies with no props (CharacterVisual relaxes armed
##   bodies itself): hands hanging, clasped in front, on the hips, or behind
##   the back, solved as two-bone IK from the shoulder. (Folded arms don't
##   fit: these forearms are too short to cross this torso.)
## - a head turn: pitch > 0 nods down, yaw turns the head.
class _BodyPose extends SkeletonModifier3D:
	const ARMS_NONE: int = 0
	const ARMS_REST: int = 1
	const ARMS_CLASPED: int = 2
	const ARMS_AKIMBO: int = 3
	const ARMS_BEHIND: int = 4
	## Hand target from the shoulder, in rig units, for the LEFT arm (x is
	## mirrored for the right), and the elbow's pole direction.
	const HAND: Dictionary = {
		1: [Vector3(0.07, -0.97, 0.08), Vector3(0.3, 0.0, -1.0)],
		2: [Vector3(-0.44, -0.8, 0.42), Vector3(0.7, -0.2, -0.5)],
		3: [Vector3(-0.12, -0.72, 0.1), Vector3(1.0, 0.1, -0.35)],
		4: [Vector3(-0.4, -0.82, -0.42), Vector3(0.6, 0.0, -0.2)],
	}
	var pitch: float = 0.0
	var yaw: float = 0.0
	var arms: int = ARMS_NONE
	var arm_w: float = 1.0
	var sway: float = 0.0
	var phase: float = 0.0
	var busy: Tween
	var _t: float = 0.0
	var _head: int = -2
	var _spine: int = -1
	var _left: PackedInt32Array = []
	var _right: PackedInt32Array = []

	func _process_modification_with_delta(delta: float) -> void:
		var sk: Skeleton3D = get_skeleton()
		if sk == null:
			return
		if _head == -2:
			_head = sk.find_bone("Head")
			_spine = sk.find_bone("Spine")
			_left = PackedInt32Array([sk.find_bone("LeftUpperArm"), sk.find_bone("LeftLowerArm"), sk.find_bone("LeftHand")])
			_right = PackedInt32Array([sk.find_bone("RightUpperArm"), sk.find_bone("RightLowerArm"), sk.find_bone("RightHand")])
		_t += delta
		if _spine >= 0 and sway > 0.0:
			# Weight shift: the torso rolls over one hip, then the other.
			var a: float = sin(_t * 0.7 + phase) * sway
			var sp: Transform3D = sk.get_bone_global_pose(_spine)
			var b: Basis = Basis(Vector3.BACK, a) * Basis(Vector3.UP, a * 0.6) * sp.basis
			sk.set_bone_global_pose(_spine, Transform3D(b, sp.origin))
		if arms != ARMS_NONE and arm_w > 0.001 and _spine >= 0 and not _left.has(-1) and not _right.has(-1):
			var frame: Basis = sk.get_bone_global_pose(_spine).basis.orthonormalized()
			_arm(sk, _left, 1.0, frame)
			_arm(sk, _right, -1.0, frame)
		if _head < 0 or (absf(pitch) < 0.001 and absf(yaw) < 0.001):
			return
		var gp: Transform3D = sk.get_bone_global_pose(_head)
		var parent: int = sk.get_bone_parent(_head)
		var pg: Basis = sk.get_bone_global_pose(parent).basis if parent >= 0 else Basis()
		var turned: Basis = Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch) * gp.basis.orthonormalized()
		sk.set_bone_pose_rotation(_head, (pg.orthonormalized().inverse() * turned).get_rotation_quaternion())

	func _arm(sk: Skeleton3D, chain: PackedInt32Array, side: float, frame: Basis) -> void:
		var spec: Array = HAND[arms]
		var off: Vector3 = spec[0]
		var pole_l: Vector3 = spec[1]
		var mirror := Vector3(side, 1.0, 1.0)
		var s: Vector3 = sk.get_bone_global_pose(chain[0]).origin
		var e0: Vector3 = sk.get_bone_global_pose(chain[1]).origin
		var h0: Vector3 = sk.get_bone_global_pose(chain[2]).origin
		var la: float = (e0 - s).length()
		var lb: float = (h0 - e0).length()
		var target: Vector3 = s + frame * (off * mirror)
		var to_t: Vector3 = target - s
		var d: float = clampf(to_t.length(), absf(la - lb) + 0.01, la + lb - 0.01)
		var u: Vector3 = to_t.normalized()
		var pole: Vector3 = frame * (pole_l * mirror)
		var perp: Vector3 = (pole - u * pole.dot(u)).normalized()
		var cos_a: float = clampf((la * la + d * d - lb * lb) / (2.0 * la * d), -1.0, 1.0)
		var elbow: Vector3 = s + (u * cos_a + perp * sqrt(1.0 - cos_a * cos_a)) * la
		_aim(sk, chain[0], chain[1], elbow)
		_aim(sk, chain[1], chain[2], s + u * d)

	func _aim(sk: Skeleton3D, bone: int, child: int, target: Vector3) -> void:
		var p: Transform3D = sk.get_bone_global_pose(bone)
		var v: Vector3 = sk.get_bone_global_pose(child).origin - p.origin
		var t: Vector3 = target - p.origin
		if v.length() < 0.0001 or t.length() < 0.0001:
			return
		var q: Quaternion = Quaternion.IDENTITY.slerp(Quaternion(v.normalized(), t.normalized()), arm_w)
		sk.set_bone_global_pose(bone, Transform3D(Basis(q) * p.basis, p.origin))

## Seated on a bench, ported from tools/render_mounts.gd (MRPG skeleton
## space: +Z forward, +X the character's left). The pelvis sits back_m behind
## the body's origin (over the bench) with the hip joints on the seat, thighs
## level and a little apart, knees at about 90 degrees, shins vertical, feet
## flat; torso upright. Hands by variant: 0 on the thighs, 1 forearms on the
## knees leaning in, 3 folded in the lap. `influence` 0..1 stands him up.
class _SitPose extends SkeletonModifier3D:
	var variant: int = 0
	var back_m: float = 0.3
	var metre: float = 1.0
	var _hips: int = -1
	var _spine: int = -1
	var _legs: Array[PackedInt32Array] = []
	var _arms: Array[PackedInt32Array] = []
	var _foot_rest: Array[Basis] = []
	var _hips_rest: Basis = Basis.IDENTITY
	var _spine_rest: Basis = Basis.IDENTITY
	var _hip_rest_y: float = 0.9

	func setup(sk: Skeleton3D) -> void:
		_hips = sk.find_bone("Hips")
		_spine = sk.find_bone("Spine")
		_hips_rest = sk.get_bone_global_rest(_hips).basis.orthonormalized()
		_spine_rest = sk.get_bone_global_rest(_spine).basis.orthonormalized()
		_hip_rest_y = sk.get_bone_global_rest(_hips).origin.y
		for side: String in ["Left", "Right"]:
			var c := PackedInt32Array([sk.find_bone(side + "UpperLeg"), sk.find_bone(side + "LowerLeg"),
				sk.find_bone(side + "Foot"), sk.find_bone(side + "Toes")])
			_legs.append(c)
			_foot_rest.append(sk.get_bone_global_rest(c[2]).basis.orthonormalized())
			_arms.append(PackedInt32Array([sk.find_bone(side + "UpperArm"), sk.find_bone(side + "LowerArm"),
				sk.find_bone(side + "Hand")]))
		# Skeleton units per metre: undo every scale between here and the body.
		var s: float = 1.0
		var n: Node = sk
		while n != null and not (n is CharacterVisual):
			if n is Node3D:
				s *= (n as Node3D).scale.x
			n = n.get_parent()
		metre = 1.0 / maxf(s, 0.0001)

	func _knee_y() -> float:
		var sk: Skeleton3D = get_skeleton()
		var ankle_y: float = sk.get_bone_global_rest(_legs[0][2]).origin.y
		var lb: float = sk.get_bone_global_rest(_legs[0][1]).origin.distance_to(sk.get_bone_global_rest(_legs[0][2]).origin)
		return ankle_y + lb

	## Seat height in metres: under the thighs (hip joint less half a thigh).
	func seat_height_m() -> float:
		return _knee_y() / metre - 0.085

	func _aim(sk: Skeleton3D, bone: int, child: int, dir: Vector3) -> void:
		var p: Transform3D = sk.get_bone_global_pose(bone)
		var cur: Vector3 = sk.get_bone_global_pose(child).origin - p.origin
		if cur.length() < 0.00001:
			return
		var q := Quaternion(cur.normalized(), dir.normalized())
		sk.set_bone_global_pose(bone, Transform3D(Basis(q) * p.basis, p.origin))

	func _process_modification_with_delta(_delta: float) -> void:
		var sk: Skeleton3D = get_skeleton()
		if sk == null or _hips < 0 or _legs.size() < 2:
			return
		var upleg_off: float = _hip_rest_y - sk.get_bone_global_rest(_legs[0][0]).origin.y
		var hip_y: float = _knee_y() + upleg_off
		var tilt: float = -4.0 if variant != 1 else 14.0
		sk.set_bone_global_pose(_hips, Transform3D(_hips_rest, Vector3(0.0, hip_y, -back_m * metre)))
		var sp: Transform3D = sk.get_bone_global_pose(_spine)
		sk.set_bone_global_pose(_spine, Transform3D(Basis(Vector3.RIGHT, deg_to_rad(tilt)) * _spine_rest, sp.origin))
		for i: int in 2:
			var sd: float = 1.0 if i == 0 else -1.0
			var c: PackedInt32Array = _legs[i]
			_aim(sk, c[0], c[1], Vector3(0.1 * sd, -0.03, 1.0))
			_aim(sk, c[1], c[2], Vector3(0.02 * sd, -1.0, 0.06 if variant != 1 else 0.14))
			var f: Transform3D = sk.get_bone_global_pose(c[2])
			sk.set_bone_global_pose(c[2], Transform3D(_foot_rest[i], f.origin))
			var a: PackedInt32Array = _arms[i]
			match variant:
				1:
					_aim(sk, a[0], a[1], Vector3(0.12 * sd, -0.75, 0.62))
					_aim(sk, a[1], a[2], Vector3(-0.25 * sd, -0.25, 1.0))
				3:
					_aim(sk, a[0], a[1], Vector3(0.1 * sd, -0.95, 0.25))
					_aim(sk, a[1], a[2], Vector3(-0.75 * sd, -0.2, 0.65))
				_:
					_aim(sk, a[0], a[1], Vector3(0.14 * sd, -0.9, 0.38))
					_aim(sk, a[1], a[2], Vector3(-0.1 * sd, -0.62, 0.8))

## A farm animal brought to court: it pecks or idles, then wanders a little
## way and back around its home spot. def: see HallStage.ANIMALS.
class _Animal extends Node3D:
	var def: Array = []
	var home: Vector3 = Vector3.ZERO
	var radius: float = 0.5
	var _model: Node3D
	var _ap: AnimationPlayer
	var _walk: String = ""
	var _idle: String = ""
	var _target: Vector3 = Vector3.ZERO
	var _walking: bool = false
	var _wait: float = 0.0

	func _ready() -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS
		_model = (load(HallStage.ANIMAL_DIR + str(def[0])) as PackedScene).instantiate() as Node3D
		for extra: Node in _model.find_children("*", "Camera3D", true, false) + _model.find_children("*", "Light3D", true, false):
			extra.free()
		add_child(_model)
		_ap = _model.find_child("AnimationPlayer", true, false) as AnimationPlayer
		_walk = _clip(str(def[2]))
		_idle = _clip(str(def[3]))
		if _ap != null:
			for clip: String in [_walk, _idle]:
				if clip != "":
					_ap.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
			if _idle != "":
				_ap.play(_idle)
				_ap.seek(randf() * _ap.current_animation_length, true)
		rotation.y = randf() * TAU
		_wait = randf_range(0.5, 2.0)
		# The skin binds to its skeleton during the first frame: measure the
		# posed body after that, hidden until it is sized.
		_model.visible = false
		_fit_next_frame()

	func _fit_next_frame() -> void:
		await get_tree().process_frame
		if not is_instance_valid(_model):
			return
		_fit(float(def[1]))
		_model.visible = true

	func _clip(n: String) -> String:
		if n == "" or _ap == null:
			return ""
		for a: String in _ap.get_animation_list():
			if a == n or a.ends_with("|" + n) or a.get_slice("|", 1) == n.get_slice("|", 1):
				return a
		return ""

	## Scale to `length` metres nose to tail (posed bounds), feet on the floor.
	func _fit(length: float) -> void:
		var b: AABB = _posed_bounds()
		var cur: float = maxf(b.size.x, b.size.z)
		if cur > 0.00001:
			_model.scale *= length / cur
		b = _posed_bounds()
		_model.position.y -= b.position.y - global_position.y

	func _posed_bounds() -> AABB:
		var out := AABB()
		var first: bool = true
		for m: Node in _model.find_children("*", "MeshInstance3D", true, false):
			var mi := m as MeshInstance3D
			var local: AABB = mi.get_aabb()
			if mi.skin != null and mi.is_inside_tree() and mi.get_node_or_null(mi.skeleton) is Skeleton3D and mi.get_skin_reference() != null and mi.get_skin_reference().get_skeleton().is_valid():
				var baked: ArrayMesh = mi.bake_mesh_from_current_skeleton_pose()
				if baked != null:
					local = baked.get_aabb()
			var g: AABB = mi.global_transform * local
			out = g if first else out.merge(g)
			first = false
		return out

	func _process(delta: float) -> void:
		if _walking:
			var d: Vector3 = _target - position
			d.y = 0.0
			var step: float = float(def[4]) * delta
			if d.length() <= step:
				position = _target
				_walking = false
				_wait = randf_range(1.5, 4.0)
				if _idle != "":
					_ap.play(_idle, 0.25)
			else:
				position += d.normalized() * step
				# glTF animals face +Z.
				rotation.y = lerp_angle(rotation.y, atan2(d.x, d.z), 1.0 - exp(-delta * 6.0))
			return
		_wait -= delta
		if _wait > 0.0:
			return
		if _walk == "" or float(def[4]) <= 0.0:
			_wait = randf_range(2.0, 5.0)
			return
		var a: float = randf() * TAU
		_target = home + Vector3(cos(a), 0, sin(a)) * randf_range(0.15, radius)
		_walking = true
		_ap.play(_walk, 0.2)
