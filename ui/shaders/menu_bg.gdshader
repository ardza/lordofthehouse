shader_type canvas_item;
// Slow dark gradient, drifting fog and a warm glow from distant fires.
uniform vec3 top_color : source_color = vec3(0.075, 0.06, 0.07);
uniform vec3 bottom_color : source_color = vec3(0.02, 0.015, 0.02);
uniform vec3 glow_color : source_color = vec3(0.60, 0.26, 0.07);
uniform vec3 fog_color : source_color = vec3(0.22, 0.19, 0.17);

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}
float fbm(vec2 p) {
	float v = 0.0; float a = 0.5;
	for (int i = 0; i < 5; i++) { v += a * noise(p); p *= 2.03; a *= 0.5; }
	return v;
}

void fragment() {
	vec2 uv = UV;
	float t = TIME * 0.025;
	vec3 col = mix(top_color, bottom_color, smoothstep(0.0, 1.0, uv.y));
	// low warm glow on the horizon
	float g = exp(-pow(length((uv - vec2(0.62, 0.95)) * vec2(1.1, 2.4)), 2.0) * 2.2);
	col += glow_color * g * 0.55;
	// two drifting fog layers, denser low
	float f1 = fbm(uv * vec2(2.6, 1.4) + vec2(t * 1.6, -t * 0.4));
	float f2 = fbm(uv * vec2(5.0, 2.2) + vec2(-t * 2.4, t * 0.3) + 7.3);
	float low = smoothstep(0.25, 1.0, uv.y);
	col += fog_color * smoothstep(0.42, 0.95, f1) * (0.25 + 0.6 * low);
	col += fog_color * 0.5 * smoothstep(0.5, 1.0, f2) * low;
	// vignette
	vec2 v = uv - 0.5;
	col *= 1.0 - smoothstep(0.3, 0.95, length(v * vec2(1.0, 1.25)));
	COLOR = vec4(col, 1.0);
}
