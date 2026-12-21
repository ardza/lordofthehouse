class_name BattleLook
extends RefCounted
## Shared, cached materials + per-model loadouts for battle soldiers.
## Every soldier of the same model/side/part shares ONE material, so 160
## soldiers cost a handful of materials. Unknown model ids (future art from
## the Assets engineer) simply keep all their meshes and get the generic
## desaturating material.

const CHAR_SHADER: String = """
shader_type spatial;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap;
uniform float saturation = 0.62;
uniform float darken = 0.86;
uniform vec3 tint : source_color = vec3(1.0);
uniform float tint_amount = 0.0;
uniform float rough = 0.86;
void fragment() {
	vec3 c = texture(albedo_tex, UV).rgb;
	float l = dot(c, vec3(0.299, 0.587, 0.114));
	vec3 d = mix(vec3(l), c, saturation) * darken;
	vec3 t = tint * (0.30 + 0.95 * l);
	ALBEDO = mix(d, t, tint_amount);
	ROUGHNESS = rough;
	SPECULAR = 0.25;
}
"""

## Mesh names to keep visible per model + role. Anything not skinned and not
## listed is hidden (KayKit ships every weapon variant on every character).
const LOADOUTS: Dictionary = {
	&"knight": {
		"infantry": ["1H_Sword", "Rectangle_Shield"],
		"shock": ["1H_Sword", "Badge_Shield"],
		"ranged": ["1H_Sword"],
		"general": ["1H_Sword", "Badge_Shield"],
	},
	&"barbarian": {
		"infantry": ["1H_Axe", "Barbarian_Round_Shield"],
		"shock": ["2H_Axe"],
		"ranged": ["1H_Axe"],
		"general": ["1H_Axe", "Barbarian_Round_Shield"],
	},
	&"rogue": {
		"infantry": ["Knife", "Knife_Offhand"],
		"shock": ["Knife", "Knife_Offhand"],
		"ranged": ["2H_Crossbow"],
		"general": ["Knife"],
	},
	&"rogue_hooded": {
		"infantry": ["SPEAR"],
		"shock": ["SPEAR"],
		"ranged": ["2H_Crossbow"],
		"general": ["Knife"],
	},
	&"mage": {
		"infantry": ["2H_Staff"], "shock": ["2H_Staff"], "ranged": ["2H_Staff"], "general": ["2H_Staff"],
	},
}

## Always-hidden props (non-combat).
const NEVER: Array[String] = ["Mug", "Spellbook", "Spellbook_open", "Throwable"]

static var _shader: Shader
static var _mats: Dictionary = {}
static var _spear_mesh: Mesh

static func shader() -> Shader:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = CHAR_SHADER
	return _shader

static func _material(src: Material, key: String, tint: Color, tint_amount: float) -> Material:
	if _mats.has(key):
		return _mats[key] as Material
	var tex: Texture2D = null
	if src is StandardMaterial3D:
		tex = (src as StandardMaterial3D).albedo_texture
	if tex == null:
		_mats[key] = src
		return src
	var m := ShaderMaterial.new()
	m.shader = shader()
	m.set_shader_parameter(&"albedo_tex", tex)
	m.set_shader_parameter(&"tint", tint)
	m.set_shader_parameter(&"tint_amount", tint_amount)
	_mats[key] = m
	return m

## Applies loadout + shared desaturated/team materials to a CharacterVisual.
static func dress(visual: Node3D, model_id: StringName, role: String, side: int, primary: Color, secondary: Color) -> void:
	var keep: Array = []
	var has_loadout: bool = LOADOUTS.has(model_id)
	if has_loadout:
		keep = (LOADOUTS[model_id] as Dictionary).get(role, []) as Array
	for n: Node in visual.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = n as MeshInstance3D
		var nm: String = String(mi.name)
		var skinned: bool = mi.skin != null
		if NEVER.has(nm):
			mi.visible = false
			continue
		if has_loadout and not skinned and not nm.ends_with("_Cape") and not nm.ends_with("_Helmet") \
				and not nm.ends_with("_Hat") and not keep.has(nm):
			mi.visible = false
			continue
		if mi.mesh == null or mi.mesh.get_surface_count() == 0:
			continue
		var src: Material = mi.mesh.surface_get_material(0)
		var is_cape: bool = nm.ends_with("_Cape")
		var is_shield: bool = nm.contains("Shield")
		var key: String = "%s|%d|%s" % [model_id, side, "cape" if is_cape else ("shield" if is_shield else "body")]
		var tint: Color = primary
		var amt: float = 0.10
		if is_cape:
			amt = 0.88
		elif is_shield:
			amt = 0.55
		mi.material_override = _material(src, key, tint, amt)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if skinned else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if keep.has("SPEAR"):
		_add_spear(visual, side, secondary)

static func _add_spear(visual: Node3D, _side: int, _secondary: Color) -> void:
	var slot: Node = null
	for b: Node in visual.find_children("*", "BoneAttachment3D", true, false):
		if (b as BoneAttachment3D).bone_name == "handslot.r":
			slot = b
			break
	if slot == null:
		return
	if _spear_mesh == null:
		var shaft := CylinderMesh.new()
		shaft.top_radius = 0.045
		shaft.bottom_radius = 0.05
		shaft.height = 4.2
		shaft.radial_segments = 6
		shaft.rings = 1
		var tip := CylinderMesh.new()
		tip.top_radius = 0.0
		tip.bottom_radius = 0.1
		tip.height = 0.55
		tip.radial_segments = 6
		tip.rings = 1
		var am := ArrayMesh.new()
		var wood := StandardMaterial3D.new()
		wood.albedo_color = Color(0.32, 0.24, 0.16)
		wood.roughness = 0.9
		var iron := StandardMaterial3D.new()
		iron.albedo_color = Color(0.45, 0.46, 0.48)
		iron.metallic = 0.7
		iron.roughness = 0.45
		var shaft_xf := Transform3D(Basis.IDENTITY, Vector3(0, 0.9, 0))
		var s1 := SurfaceTool.new()
		s1.append_from(shaft, 0, shaft_xf)
		s1.set_material(wood)
		am = s1.commit(am)
		var s2 := SurfaceTool.new()
		s2.append_from(tip, 0, Transform3D(Basis.IDENTITY, Vector3(0, 0.9 + 2.1 + 0.27, 0)))
		s2.set_material(iron)
		am = s2.commit(am)
		_spear_mesh = am
	var mi := MeshInstance3D.new()
	mi.mesh = _spear_mesh
	mi.name = "Spear"
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	slot.add_child(mi)
