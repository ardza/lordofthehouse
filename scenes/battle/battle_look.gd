class_name BattleLook
extends RefCounted
## Shared desaturating material for battlefield decor (trees, rocks).
## Soldiers are dressed by CharacterVisual itself (MRPG bodies, held props,
## faction tint, house colours on shields), so the old KayKit loadout tables
## that used to live here are gone.

const DECOR_SHADER: String = """
shader_type spatial;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap;
uniform float saturation = 0.62;
uniform float darken = 0.86;
uniform float rough = 0.86;
void fragment() {
	vec3 c = texture(albedo_tex, UV).rgb;
	float l = dot(c, vec3(0.299, 0.587, 0.114));
	ALBEDO = mix(vec3(l), c, saturation) * darken;
	ROUGHNESS = rough;
	SPECULAR = 0.25;
}
"""

static var _shader: Shader

static func shader() -> Shader:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = DECOR_SHADER
	return _shader

## Legacy (KayKit) and missing model ids -> the MRPG cast. The enemy side
## wears the rival variant when one exists, so the two lines read apart.
const LEGACY_BY_TROOP: Dictionary = {
	"levy_spear": "mrpg_levy", "men_at_arms": "mrpg_man_at_arms", "archers": "mrpg_archer",
	"knights": "mrpg_knight", "general": "mrpg_general",
}
const LEGACY_BY_ROLE: Dictionary = {
	"infantry": "mrpg_man_at_arms", "ranged": "mrpg_archer", "shock": "mrpg_knight", "general": "mrpg_general",
}

static func resolve_model(requested: String, troop_id: String, role: String, side: int) -> StringName:
	var base: String = requested
	if not base.begins_with("mrpg_") or not CharacterVisual.MODELS.has(StringName(base)):
		base = String(LEGACY_BY_TROOP.get(troop_id, LEGACY_BY_ROLE.get(role, "mrpg_man_at_arms")))
	if side == 1 and not base.begins_with("mrpg_rival_"):
		var rival: String = "mrpg_rival_" + base.substr(5)
		if CharacterVisual.MODELS.has(StringName(rival)):
			base = rival
	elif side == 0 and base.begins_with("mrpg_rival_"):
		var own: String = "mrpg_" + base.substr(11)
		if CharacterVisual.MODELS.has(StringName(own)):
			base = own
	return StringName(base)
