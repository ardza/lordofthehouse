// World-space tri-planar PBR for building props that ship without UVs (the
// Quaternius village pieces). Reuses the MegaKit trim textures so these sit
// in the same material family as the modular houses.
shader_type spatial;
render_mode cull_disabled;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rough_tex : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform vec3 tint : source_color = vec3(1.0);
uniform float tex_scale = 0.5;      // repeats per metre
uniform float rough_mul = 1.0;
uniform float normal_strength = 1.0;
uniform bool use_normal = true;

varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 w = pow(abs(wnrm), vec3(4.0));
	w /= (w.x + w.y + w.z + 1e-4);
	vec3 p = wpos * tex_scale;
	vec2 ux = p.zy; vec2 uy = p.xz; vec2 uz = p.xy;
	vec3 alb = texture(albedo_tex, ux).rgb * w.x + texture(albedo_tex, uy).rgb * w.y + texture(albedo_tex, uz).rgb * w.z;
	float r = texture(rough_tex, ux).r * w.x + texture(rough_tex, uy).r * w.y + texture(rough_tex, uz).r * w.z;
	ALBEDO = alb * tint;
	ROUGHNESS = clamp(r * rough_mul, 0.05, 1.0);
	if (use_normal) {
		// Whiteout blend of the three tangent-space normals into world space.
		vec3 tx = texture(normal_tex, ux).xyz * 2.0 - 1.0;
		vec3 ty = texture(normal_tex, uy).xyz * 2.0 - 1.0;
		vec3 tz = texture(normal_tex, uz).xyz * 2.0 - 1.0;
		tx.xy *= normal_strength; ty.xy *= normal_strength; tz.xy *= normal_strength;
		vec3 n = wnrm;
		vec3 nx = vec3(tx.xy + n.zy, abs(tx.z) * n.x).zyx;
		vec3 ny = vec3(ty.xy + n.xz, abs(ty.z) * n.y).xzy;
		vec3 nz = vec3(tz.xy + n.xy, abs(tz.z) * n.z);
		vec3 wn = normalize(nx * w.x + ny * w.y + nz * w.z);
		NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	}
}
