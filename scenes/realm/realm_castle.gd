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
	_banner.scale = Vector3.ONE * 0.75
	_banner.position = Vector3(0.8, 0, 0.4)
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
	sub.text = ("%s · %s" % [STAGE_NAMES[st], lord_name]) if lord_name != "" else STAGE_NAMES[st]
	_banner.set_colors(colors.get("primary", Color.GRAY) as Color, colors.get("secondary", Color.WHITE) as Color, animate)
	if st != stage or v != variant:
		var grow: bool = animate and stage >= 0 and st > stage
		variant = v
		stage = st
		_build_stage(st, grow)

func _build_stage(st: int, animate: bool) -> void:
	for c: Node in _parts.get_children():
		c.queue_free()
	var newest: Array[Node3D] = []
	for i: int in 4:
		var a: float = float(i) * TAU / 4.0 + 0.4
		var stake: MeshInstance3D = _post(0.03, 0.6)
		stake.position = Vector3(cos(a) * 1.15, 0.3, sin(a) * 1.15)
		_parts.add_child(stake)
		if st == 0:
			newest.append(stake)
	if st >= 1:
		var ring: Node3D = Node3D.new()
		_parts.add_child(ring)
		var count: int = 22
		for i: int in range(2, count):
			var a: float = float(i) * TAU / float(count)
			var p: MeshInstance3D = _post(0.05, 0.45 + float(i % 3) * 0.06)
			p.position = Vector3(cos(a) * 0.95, 0.22, sin(a) * 0.95)
			ring.add_child(p)
		if st == 1:
			newest.append(ring)
			var hut: Node3D = terrain.place_prop(_parts, "buildings/%s/building_home_A_%s" % [variant, variant], Vector3.ZERO, 0.4, 0.45)
			if hut != null:
				newest.append(hut)
	if st == 2:
		var keep: Node3D = terrain.place_prop(_parts, "buildings/%s/building_tower_A_%s" % [variant, variant], Vector3.ZERO, 0.3, 0.6)
		if keep != null:
			newest.append(keep)
	if st >= 3:
		var castle: Node3D = terrain.place_prop(_parts, "buildings/%s/building_castle_%s" % [variant, variant], Vector3.ZERO, 0.3, 0.62)
		if castle != null:
			newest.append(castle)
	label.position.y = [1.7, 2.0, 2.8, 3.4][st]
	sub.position.y = label.position.y
	if animate:
		for n: Node3D in newest:
			var final_scale: Vector3 = n.scale
			n.scale = Vector3(final_scale.x, 0.01, final_scale.z)
			var tw: Tween = n.create_tween()
			tw.tween_property(n, "scale", final_scale, 1.4).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_dust()

func _post(r: float, h: float) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var cm: CylinderMesh = CylinderMesh.new()
	cm.top_radius = r * 0.6
	cm.bottom_radius = r
	cm.height = h
	cm.radial_segments = 5
	mi.mesh = cm
	mi.material_override = _wood
	return mi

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
