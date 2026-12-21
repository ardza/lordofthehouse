class_name PropMaterials
extends RefCounted
## Real materials for the hand props (the source weapon meshes only carry
## flat palette colours named Steel / LightSteel / DarkSteel / LightWood /
## DarkWood / White / Red). Each prop kind maps those names onto forged steel,
## leather grips, oiled ash shafts or painted shield planks. Materials are
## shared by every soldier; team colours are per-instance shader uniforms.

const SHADER: Shader = preload("res://scenes/shared/prop.gdshader")
const TEX: String = "res://assets/textures/props/"

## kind -> { source material name -> look }
const MAP: Dictionary = {
	&"blade": {"Steel": &"steel", "LightSteel": &"steel_edge", "DarkSteel": &"iron",
		"LightWood": &"leather", "DarkWood": &"leather_dark"},
	&"shield": {"Steel": &"iron", "LightSteel": &"iron", "DarkSteel": &"iron",
		"LightWood": &"shield_wood", "DarkWood": &"shield_wood"},
	&"shield_heater": {"Steel": &"iron", "LightSteel": &"iron", "DarkSteel": &"iron",
		"LightWood": &"heater_wood", "DarkWood": &"heater_wood"},
	&"spear": {"Steel": &"steel", "LightSteel": &"steel_edge", "DarkSteel": &"iron",
		"LightWood": &"ash", "DarkWood": &"ash_dark"},
	&"bow": {"DarkWood": &"yew", "LightWood": &"leather", "White": &"string"},
	&"arrow": {"LightWood": &"ash", "Steel": &"iron", "LightSteel": &"iron", "Red": &"fletch"},
}

static var _cache: Dictionary = {}

static func get_material(kind: StringName, source_name: String) -> Material:
	var looks: Dictionary = MAP.get(kind, MAP[&"blade"])
	var look: StringName = looks.get(source_name, &"steel")
	if _cache.has(look):
		return _cache[look] as Material
	var m: Material = _make(look)
	_cache[look] = m
	return m

static func _tex(name: String) -> Texture2D:
	var p: String = TEX + name + ".jpg"
	return load(p) as Texture2D if ResourceLoader.exists(p) else null

static func _shader(albedo: String, rough: String, tint: Color, scale: float,
		metal: float, rough_lo: float, rough_hi: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SHADER
	if albedo != "":
		m.set_shader_parameter(&"albedo_tex", _tex(albedo))
	if rough != "":
		m.set_shader_parameter(&"rough_tex", _tex(rough))
	m.set_shader_parameter(&"tint", tint)
	m.set_shader_parameter(&"tex_scale", scale)
	m.set_shader_parameter(&"metal", metal)
	m.set_shader_parameter(&"rough_lo", rough_lo)
	m.set_shader_parameter(&"rough_hi", rough_hi)
	return m

static func _make(look: StringName) -> Material:
	match look:
		&"steel":
			return _shader("", "fine_grained_wood_rough", Color(0.42, 0.43, 0.45), 7.0, 0.7, 0.36, 0.52)
		&"steel_edge":
			return _shader("", "fine_grained_wood_rough", Color(0.52, 0.53, 0.55), 9.0, 0.75, 0.3, 0.44)
		&"iron":
			return _shader("", "brown_leather_rough", Color(0.3, 0.3, 0.31), 5.0, 0.8, 0.45, 0.7)
		&"leather":
			return _shader("brown_leather_albedo", "brown_leather_rough", Color(0.72, 0.62, 0.55), 6.0, 0.0, 0.5, 0.85)
		&"leather_dark":
			return _shader("brown_leather_albedo", "brown_leather_rough", Color(0.42, 0.34, 0.3), 6.0, 0.0, 0.55, 0.9)
		&"ash":
			return _shader("fine_grained_wood_albedo", "fine_grained_wood_rough", Color(0.95, 0.85, 0.72), 3.0, 0.0, 0.55, 0.85)
		&"ash_dark":
			return _shader("fine_grained_wood_albedo", "fine_grained_wood_rough", Color(0.62, 0.52, 0.42), 3.0, 0.0, 0.55, 0.85)
		&"yew":
			return _shader("fine_grained_wood_albedo", "fine_grained_wood_rough", Color(0.8, 0.6, 0.42), 3.0, 0.0, 0.4, 0.7)
		&"shield_wood", &"heater_wood":
			var m: ShaderMaterial = _shader("weathered_brown_planks_albedo", "weathered_brown_planks_rough",
				Color(0.85, 0.8, 0.75), 1.4, 0.0, 0.6, 0.95)
			m.set_shader_parameter(&"paint", true)
			if look == &"heater_wood":
				m.set_shader_parameter(&"paint_shape", 1)
				m.set_shader_parameter(&"paint_half", Vector2(0.28, 0.37))
			else:
				m.set_shader_parameter(&"paint_half", Vector2(0.31, 0.31))
			return m
		&"string":
			var s := StandardMaterial3D.new()
			s.albedo_color = Color(0.72, 0.67, 0.57)
			s.roughness = 0.95
			return s
		&"fletch":
			var f := StandardMaterial3D.new()
			f.albedo_color = Color(0.78, 0.75, 0.68)
			f.roughness = 0.95
			f.cull_mode = BaseMaterial3D.CULL_DISABLED
			return f
	return _shader("", "", Color(0.5, 0.5, 0.5), 1.0, 0.8, 0.4, 0.5)

## Re-skin every surface of a prop instance and give it team colours.
static func apply(root: Node, kind: StringName) -> Array[GeometryInstance3D]:
	var painted: Array[GeometryInstance3D] = []
	for n: Node in root.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null:
			continue
		var has_paint: bool = false
		for i: int in mi.mesh.get_surface_count():
			var src: Material = mi.mesh.surface_get_material(i)
			var nm: String = String(src.resource_name) if src != null else ""
			var m: Material = get_material(kind, nm)
			mi.set_surface_override_material(i, m)
			var sm := m as ShaderMaterial
			if sm != null and sm.get_shader_parameter(&"paint") == true:
				has_paint = true
		if has_paint:
			painted.append(mi)
	return painted
