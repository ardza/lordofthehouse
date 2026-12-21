class_name Banner
extends Node3D
## A house banner: a wool gonfalon hanging from a crossbar on an ash pole,
## swaying in the wind (vertex shader), in the house's primary/secondary
## colours with its heraldic charge.
##
##   var b := Banner.new()
##   b.set_sigil({"emblem": "tower", "primary": Color.DARK_RED, "secondary": Color.GOLD})
##   add_child(b)
##
## Charges are drawn procedurally (resolution-independent, no textures);
## set `emblem_texture` to use a painted emblem instead. All banners share one
## material; colours, charge, wind and phase are per-instance shader uniforms.
## The pole stands at the node origin, the cloth hangs on its local +X side.

const SHADER: Shader = preload("res://scenes/shared/banner.gdshader")

## Emblem id -> charge index in banner.gdshader.
const EMBLEMS: Dictionary = {
	&"cross": 0, &"saltire": 1, &"chevron": 2, &"star": 3, &"sun": 4, &"crescent": 5,
	&"tower": 6, &"crown": 7, &"sword": 8, &"key": 9, &"tree": 10, &"bend": 11,
	&"lozenges": 12, &"axe": 13, &"plain": -1,
}

@export var primary: Color = Color(0.42, 0.07, 0.06):
	set(v):
		primary = v
		_apply()
@export var secondary: Color = Color(0.78, 0.6, 0.24):
	set(v):
		secondary = v
		_apply()
@export var emblem: StringName = &"tower":
	set(v):
		emblem = v
		_apply()
## Optional painted emblem (alpha = shape); tinted by `secondary`.
@export var emblem_texture: Texture2D:
	set(v):
		emblem_texture = v
		_rebuild()
@export var pole_height: float = 4.2:
	set(v):
		pole_height = v
		_rebuild()
@export var cloth_size: Vector2 = Vector2(1.1, 1.8):
	set(v):
		cloth_size = v
		_rebuild()
## 0 = still air, 1 = steady breeze, 2+ = gale.
@export var wind: float = 1.0:
	set(v):
		wind = v
		_apply()
@export var show_pole: bool = true:
	set(v):
		show_pole = v
		_rebuild()

static var _shared: Dictionary = {}

var _cloth: MeshInstance3D

func _ready() -> void:
	_rebuild()

## sigil = {"emblem": String, "primary": Color, "secondary": Color} (Game API).
func set_sigil(sigil: Dictionary) -> void:
	primary = sigil.get("primary", primary) as Color
	secondary = sigil.get("secondary", secondary) as Color
	emblem = StringName(String(sigil.get("emblem", emblem)))

static func emblem_ids() -> PackedStringArray:
	var out := PackedStringArray()
	for k: StringName in EMBLEMS:
		out.append(String(k))
	return out

func _rebuild() -> void:
	if not is_inside_tree():
		return
	for c: Node in get_children():
		if c.has_meta(&"banner_part"):
			remove_child(c)
			c.queue_free()
	var w: float = cloth_size.x
	var top: float = pole_height - 0.25
	if show_pole:
		var wood: Material = PropMaterials.get_material(&"spear", "DarkWood")
		var iron: Material = PropMaterials.get_material(&"spear", "DarkSteel")
		_part(_cyl(0.045, 0.055, pole_height), Vector3(0, pole_height * 0.5, 0), Basis(), wood)
		# Crossbar the cloth hangs from.
		_part(_cyl(0.03, 0.03, w + 0.2), Vector3(w * 0.5, top, 0), Basis(Vector3.BACK, PI * 0.5), wood)
		# Iron finial and bar caps.
		var tip := SphereMesh.new()
		tip.radius = 0.07
		tip.height = 0.16
		_part(tip, Vector3(0, pole_height + 0.05, 0), Basis(), iron)
		var cap := SphereMesh.new()
		cap.radius = 0.04
		cap.height = 0.08
		_part(cap, Vector3(w + 0.1, top, 0), Basis(), iron)
	var plane := PlaneMesh.new()
	plane.orientation = PlaneMesh.FACE_Z
	plane.size = cloth_size
	plane.subdivide_width = 10
	plane.subdivide_depth = 18
	_cloth = _part(plane, Vector3(w * 0.5, top - 0.04 - cloth_size.y * 0.5, 0.0), Basis(), _material())
	_cloth.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
	_apply()

func _material() -> ShaderMaterial:
	var key: String = "tex:%d" % emblem_texture.get_instance_id() if emblem_texture != null else "proc"
	key += ":%.2f" % (cloth_size.x / cloth_size.y)
	if _shared.has(key):
		return _shared[key] as ShaderMaterial
	var m := ShaderMaterial.new()
	m.shader = SHADER
	m.set_shader_parameter(&"aspect", cloth_size.x / cloth_size.y)
	if emblem_texture != null:
		m.set_shader_parameter(&"emblem_tex", emblem_texture)
		m.set_shader_parameter(&"use_emblem_tex", true)
	_shared[key] = m
	return m

func _apply() -> void:
	if _cloth == null:
		return
	_cloth.set_instance_shader_parameter(&"primary", primary)
	_cloth.set_instance_shader_parameter(&"secondary", secondary)
	_cloth.set_instance_shader_parameter(&"emblem", int(EMBLEMS.get(emblem, -1)))
	_cloth.set_instance_shader_parameter(&"wind", wind)
	# Spread phases so a row of banners doesn't flap in lockstep.
	_cloth.set_instance_shader_parameter(&"phase", fmod(float(get_instance_id() % 997) * 0.618, TAU))

func _cyl(r_top: float, r_bot: float, h: float) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = r_top
	c.bottom_radius = r_bot
	c.height = h
	c.radial_segments = 10
	c.rings = 1
	return c

func _part(mesh: Mesh, pos: Vector3, basis: Basis, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.transform = Transform3D(basis, pos)
	mi.set_meta(&"banner_part", true)
	add_child(mi)
	return mi
