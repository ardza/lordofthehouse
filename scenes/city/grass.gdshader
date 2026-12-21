shader_type spatial;
render_mode cull_disabled, specular_disabled;
// Grass tufts: colour from a world-space noise to match the ground, darker
// at the root, gentle wind sway at the tips.

uniform vec3 root_col = vec3(0.15, 0.20, 0.08);
uniform vec3 tip_lush = vec3(0.26, 0.33, 0.13);
uniform vec3 tip_dry = vec3(0.40, 0.38, 0.19);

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
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float tip = 1.0 - UV.y;
	float sway = sin(TIME * 1.7 + w.x * 0.35 + w.z * 0.2) * 0.06 + sin(TIME * 3.1 + w.z * 0.9) * 0.02;
	VERTEX.x += sway * tip;
	VERTEX.z += sway * 0.6 * tip;
	wpos = w;
}

void fragment() {
	float tip = 1.0 - UV.y;
	float n = vnoise(wpos.xz * 0.018) * 0.7 + vnoise(wpos.xz * 0.11) * 0.3;
	vec3 tipc = mix(tip_lush, tip_dry, smoothstep(0.4, 0.75, n));
	ALBEDO = mix(root_col, tipc, smoothstep(0.0, 0.9, tip));
	ROUGHNESS = 0.95;
	BACKLIGHT = vec3(0.12, 0.14, 0.05);
}
