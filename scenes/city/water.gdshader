shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_back, specular_schlick_ggx;
// River: depth-tinted, gently moving, slightly murky green-brown water.

uniform sampler2D depth_tex : hint_depth_texture, filter_linear_mipmap;
uniform vec3 shallow = vec3(0.22, 0.27, 0.22);
uniform vec3 deep = vec3(0.05, 0.10, 0.11);
uniform float flow = 0.6;

varying vec3 wpos;

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float t = TIME * flow;
	vec2 p = wpos.xz;
	float e = 0.2;
	vec2 q1 = p * 0.35 + vec2(t, t * 0.2);
	vec2 q2 = p * 0.8 + vec2(t * 1.6, -t * 0.4);
	float h = vnoise(q1) * 0.6 + vnoise(q2) * 0.4;
	float hx = vnoise(q1 + vec2(e, 0)) * 0.6 + vnoise(q2 + vec2(e, 0)) * 0.4;
	float hz = vnoise(q1 + vec2(0, e)) * 0.6 + vnoise(q2 + vec2(0, e)) * 0.4;
	NORMAL_MAP = normalize(vec3((h - hx) * 3.0, (h - hz) * 3.0, 1.0)) * 0.5 + 0.5;

	float scene_depth = texture(depth_tex, SCREEN_UV).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec4 ndc = vec4(SCREEN_UV * 2.0 - 1.0, scene_depth * 2.0 - 1.0, 1.0);
#else
	vec4 ndc = vec4(SCREEN_UV * 2.0 - 1.0, scene_depth, 1.0);
#endif
	vec4 view = INV_PROJECTION_MATRIX * ndc;
	view.xyz /= view.w;
	float water_depth = clamp((VERTEX.z - view.z), 0.0, 6.0);
	float k = smoothstep(0.0, 2.2, water_depth);
	ALBEDO = mix(shallow, deep, k);
	ALPHA = mix(0.55, 0.93, k);
	ROUGHNESS = 0.08;
	METALLIC = 0.0;
	SPECULAR = 0.6;
	// soft foam line at the banks
	float foam = (1.0 - smoothstep(0.0, 0.35, water_depth)) * (0.5 + 0.5 * vnoise(p * 2.0 + t));
	ALBEDO = mix(ALBEDO, vec3(0.62, 0.62, 0.56), foam * 0.5);
}
