// Weapon / shield material. The Quaternius weapon meshes have no UVs, so all
// detail is projected tri-planar in OBJECT space (metres), which keeps the
// grain glued to the prop while it swings. Shields get a painted face in the
// owning house's colours (instance uniforms, set by
// CharacterVisual.set_team_colors) with wear that lets the planks show through.
shader_type spatial;
render_mode cull_back, depth_draw_opaque;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable, hint_default_white;
uniform sampler2D rough_tex : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform vec3 tint : source_color = vec3(1.0);
uniform float tex_scale = 2.0;
uniform float metal = 0.0;
uniform float rough_lo = 0.5;
uniform float rough_hi = 0.9;
uniform float specular_v = 0.5;
// Painted shield face (+Z side of the shield mesh).
uniform bool paint = false;
uniform int paint_shape = 0;           // 0 round, 1 heater
uniform vec2 paint_half = vec2(0.3, 0.37);
instance uniform vec4 team_primary : source_color = vec4(0.42, 0.07, 0.06, 1.0);
instance uniform vec4 team_secondary : source_color = vec4(0.78, 0.6, 0.24, 1.0);

varying vec3 opos;
varying vec3 onrm;

void vertex() {
	opos = VERTEX;
	onrm = NORMAL;
}

vec4 tri(sampler2D t, vec3 p, vec3 w) {
	return texture(t, p.zy) * w.x + texture(t, p.xz) * w.y + texture(t, p.xy) * w.z;
}

void fragment() {
	vec3 w = pow(abs(onrm), vec3(4.0));
	w /= (w.x + w.y + w.z + 1e-4);
	vec3 p = opos * tex_scale;
	vec3 alb = tri(albedo_tex, p, w).rgb * tint;
	float rn = tri(rough_tex, p, w).r;
	float rough = mix(rough_lo, rough_hi, rn);
	float met = metal;
	if (paint && onrm.z > 0.3) {
		vec2 q = opos.xy / paint_half;
		float edge = paint_shape == 0 ? length(q) : max(abs(q.x), abs(q.y) + max(-q.y - 0.2, 0.0) * 0.6);
		float rim = smoothstep(0.78, 0.8, edge);
		float pale = 1.0 - smoothstep(0.15, 0.17, abs(q.x));
		vec3 col = mix(team_primary.rgb, team_secondary.rgb, max(rim, pale));
		// Chipped, sun-faded paint: wood shows where the wear noise is high.
		float wear = texture(rough_tex, opos.xy * 2.3 + vec2(0.37, 0.11)).r;
		wear = smoothstep(0.62, 0.74, wear * 0.7 + rn * 0.3);
		col *= mix(0.78, 1.0, rn);
		alb = mix(col, alb, wear);
		rough = mix(0.72, rough, wear);
	}
	ALBEDO = alb;
	ROUGHNESS = clamp(rough, 0.04, 1.0);
	METALLIC = met;
	SPECULAR = specular_v;
}
