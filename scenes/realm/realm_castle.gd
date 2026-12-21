class_name RealmCastle
extends Node3D
## A lord's seat on the realm map, growing through four stages:
##   0 staked claim  ->  1 palisade  ->  2 keep  ->  3 castle
## Carries the lord's banner and the castle's name. Stage changes animate
## (new works rise out of the ground with a puff of dust).

const STAGE_NAMES: Array[String] = ["Staked Claim", "Palisade", "Keep", "Castle"]

var terrain: RealmTerrain
var stage: int = -1
var castle_name: String = ""
var lord_name: String = ""
var variant: String = "yellow"
var label: Label3D
var sub: Label3D
var _parts: Node3D
var _banner: RealmBanner
var _wood: StandardMaterial3D

func _init(t: RealmTerrain) -> void:
	terrain = t
	_wood = StandardMaterial3D.new()
	_wood.albedo_color = Color(0.27, 0.20, 0.13)
	_wood.roughness = 0.95
	_parts = Node3D.new()
	_parts.name = "Works"
	add_child(_parts)
	_banner = RealmBanner.new()
	_banner.scale = Vector3.ONE * 0.42
	_banner.position = Vector3(0.62, 0, 0.42)
	add_child(_banner)
	label = Label3D.new()
	label.font = preload("res://assets/fonts/Cinzel_700Bold.ttf")
	label.font_size = 72
	label.outline_size = 20
	label.outline_modulate = Color(0.05, 0.04, 0.03, 0.95)
	label.modulate = Color(0.95, 0.88, 0.70)
	label.pixel_size = 0.0105
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.render_priority = 2
	label.outline_render_priority = 1
	label.position = Vector3(0, 2.9, 0)
	add_child(label)
	sub = Label3D.new()
	sub.font = preload("res://assets/fonts/AlegreyaSans_800ExtraBold.ttf")
	sub.font_size = 50
	sub.outline_size = 14
	sub.outline_modulate = Color(0.05, 0.04, 0.03, 0.95)
	sub.modulate = Color(0.85, 0.80, 0.68)
	sub.pixel_size = 0.0105
	sub.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sub.no_depth_test = true
	sub.render_priority = 2
	sub.outline_render_priority = 1
	sub.position = label.position
	sub.offset = Vector2(0, -90)
	add_child(sub)

static func stage_from(v: Variant) -> int:
	if v is int or v is float:
		return clampi(int(v), 0, 3)
	var s: String = String(v).to_lower()
	if "castle" in s:
		return 3
	if "keep" in s or "tower" in s:
		return 2
	if "palisade" in s or "wood" in s:
		return 1
	return 0   # "staked" / unknown

## data: {name, stage, lord_name, variant}
func setup(data: Dictionary, colors: Dictionary, animate: bool) -> void:
	castle_name = String(data.get("name", ""))
	lord_name = String(data.get("lord_name", ""))
	var v: String = String(data.get("variant", variant))
	label.text = castle_name if castle_name != "" else "Unnamed Seat"
	var st: int = stage_from(data.get("stage", 0))
	# Don't repeat the stage when the name already says it ("Ashford Keep").
	var parts: Array[String] = []
	var stage_word: String = STAGE_NAMES[st].get_slice(" ", STAGE_NAMES[st].get_slice_count(" ") - 1).to_lower()
	if not label.text.to_lower().contains(stage_word):
		parts.append(STAGE_NAMES[st])
	if lord_name != "":
		parts.append(lord_name)
	sub.text = " · ".join(parts)
	_banner.set_colors(colors.get("primary", Color.GRAY) as Color, colors.get("secondary", Color.WHITE) as Color, animate)
	if st != stage or v != variant:
		var grow: bool = animate and stage >= 0 and st > stage
		variant = v
		stage = st
		_build_stage(st, grow)

## Local units per prefab metre (the castle node itself is scaled up on the map).
const PREFAB_K: float = 0.055
const PALISADE_R: float = 0.95
const STONE_R: float = 1.05

func _build_stage(st: int, animate: bool) -> void:
	for c: Node in _parts.get_children():
		c.queue_free()
	var newest: Array[Node3D] = []
	if st == 0:
		# a claim marked out with stakes and a cord
		var stakes: Array[Transform3D] = []
		for i: int in 8:
			var a: float = float(i) * TAU / 8.0 + 0.4
			stakes.append(Transform3D(Basis(Vector3.UP, a).scaled(Vector3(1.0, 0.8 + float(i % 2) * 0.3, 1.0)), Vector3(cos(a) * 1.0, 0.0, sin(a) * 1.0)))
		newest.append(_posts(stakes, 0.045, 0.55))
	if st == 1 or st == 2:
		var ring: Array[Transform3D] = []
		var count: int = 46
		for i: int in count:
			var a: float = float(i) * TAU / float(count)
			if absf(wrapf(a - PI * 0.5, -PI, PI)) < 0.16:
				continue    # the gap of the gate, facing the camera
			ring.append(Transform3D(Basis.from_scale(Vector3(1.0, 0.9 + float(i % 3) * 0.12, 1.0)), Vector3(cos(a) * PALISADE_R, 0.0, sin(a) * PALISADE_R)))
		var pal: Node3D = _posts(ring, 0.032, 0.3)
		if st == 1:
			newest.append(pal)
	if st == 1:
		newest.append(_prefabs([["barracks", Vector2(0, -2), 0.25, Vector3.ONE]]))
	if st >= 2:
		var keep: Node3D = _prefabs([["keep", Vector2(0, -1), 0.0, Vector3.ONE]])
		if st == 2:
			newest.append(keep)
	if st == 3:
		var r: float = STONE_R / PREFAB_K          # in prefab metres
		var n: int = int(round(TAU * r / 8.0))
		var chord: float = 2.0 * r * sin(PI / float(n))
		var gate_i: int = int(round(float(n) * 0.25))
		var parts: Array = []
		for i: int in n:
			var a: float = float(i) * TAU / float(n)
			var mid: Vector2 = Vector2(cos(a), sin(a)) * r * cos(PI / float(n))
			if i == gate_i:
				parts.append(["gate", mid, -a - PI * 0.5, Vector3(chord / 10.0 * 1.1, 1.0, 1.0)])
			else:
				parts.append(["wall_segment", mid, -a - PI * 0.5, Vector3(chord / 8.0 * 1.04, 1.0, 1.4)])
			if i % 5 == 2 or i == gate_i or i == gate_i + 1:
				var va: float = (float(i) - 0.5) * TAU / float(n)
				parts.append(["tower", Vector2(cos(va), sin(va)) * r, -va, Vector3(1.25, 0.62, 1.25)])
		newest.append(_prefabs(parts))
	label.position.y = [1.2, 1.5, 1.95, 2.15][st]
	sub.position.y = label.position.y
	if animate:
		for n: Node3D in newest:
			var final_scale: Vector3 = n.scale
			n.scale = Vector3(final_scale.x, 0.01, final_scale.z)
			var tw: Tween = n.create_tween()
			tw.tween_property(n, "scale", final_scale, 1.4).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_dust()

## parts: [[prefab id, metre offset, rotation, scale], ...] -> one node holding
## a MultiMesh per prefab id.
func _prefabs(parts: Array) -> Node3D:
	var holder: Node3D = Node3D.new()
	_parts.add_child(holder)
	var batch: RealmPrefabs.Batch = RealmPrefabs.Batch.new()
	for p: Array in parts:
		var off: Vector2 = p[1]
		var sc: Vector3 = p[3]
		batch.add(String(p[0]), Transform3D(Basis(Vector3.UP, float(p[2])) * Basis.from_scale(sc * PREFAB_K), Vector3(off.x, 0, off.y) * PREFAB_K))
	batch.flush(holder)
	return holder

## Wooden posts (stakes, palisade) as one MultiMesh.
func _posts(xfs: Array[Transform3D], r: float, h: float) -> Node3D:
	var cm: CylinderMesh = CylinderMesh.new()
	cm.top_radius = r * 0.6
	cm.bottom_radius = r
	cm.height = h
	cm.radial_segments = 5
	cm.material = _wood
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = cm
	mm.instance_count = xfs.size()
	for i: int in xfs.size():
		var xf: Transform3D = xfs[i]
		xf.origin.y += h * 0.5 * xf.basis.get_scale().y
		mm.set_instance_transform(i, xf)
	var mmi: MultiMeshInstance3D = MultiMeshInstance3D.new()
	mmi.multimesh = mm
	_parts.add_child(mmi)
	return mmi

func _dust() -> void:
	if not is_inside_tree():
		return
	var p: CPUParticles3D = CPUParticles3D.new()
	p.one_shot = true
	p.amount = 24
	p.lifetime = 1.6
	p.explosiveness = 0.85
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	p.emission_ring_radius = 1.0
	p.emission_ring_inner_radius = 0.3
	p.emission_ring_height = 0.1
	p.emission_ring_axis = Vector3.UP
	p.direction = Vector3.UP
	p.spread = 50.0
	p.initial_velocity_min = 0.4
	p.initial_velocity_max = 0.9
	p.gravity = Vector3(0, -0.2, 0)
	var ramp: Gradient = Gradient.new()
	ramp.set_color(0, Color(0.55, 0.48, 0.38, 0.6))
	ramp.set_color(1, Color(0.55, 0.48, 0.38, 0.0))
	p.color_ramp = ramp
	var qm: QuadMesh = QuadMesh.new()
	qm.size = Vector2(0.45, 0.45)
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	qm.material = m
	p.mesh = qm
	add_child(p)
	p.emitting = true
	get_tree().create_timer(2.5).timeout.connect(p.queue_free)
