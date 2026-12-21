shader_type spatial;
// Traffic-made road draped over the terrain. UV.x = metres along, UV.y across.
// `level` is continuous 0..3 and eased by script so growth never pops:
//   ~1 faint, broken trail worn into the grass
//   ~2 clear dirt road with wheel ruts
//   ~3 cobbled king's road with edging stones
render_mode blend_mix, cull_disabled, depth_draw_never, shadows_disabled;

uniform float level = 1.0;
uniform vec3 trail : source_color = vec3(0.30, 0.28, 0.18);
uniform vec3 dirt : source_color = vec3(0.37, 0.30, 0.21);
uniform vec3 cobble : source_color = vec3(0.42, 0.40, 0.37);
uniform vec3 edge_stone : source_color = vec3(0.50, 0.48, 0.44);

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash12(i), hash12(i + vec2(1, 0)), u.x),
		mix(hash12(i + vec2(0, 1)), hash12(i + vec2(1, 1)), u.x), u.y);
}

void fragment() {
	float across = abs(UV.y * 2.0 - 1.0);       // 0 centre, 1 ribbon edge
	float l = clamp(level, 0.0, 3.0);
	float half_w = mix(0.0, 0.35, clamp(l, 0.0, 1.0)) + 0.3 * clamp(l - 1.0, 0.0, 1.0) + 0.3 * clamp(l - 2.0, 0.0, 1.0);
	float wobble = (vnoise(vec2(UV.x * 0.8, 3.0)) - 0.5) * 0.25 * (1.0 - clamp(l - 2.0, 0.0, 1.0));
	float a = abs(across + wobble * sign(UV.y - 0.5));
	float body = 1.0 - smoothstep(half_w * 0.75, half_w, a);
	// Trails are broken: patches of grass survive.
	float gaps = smoothstep(0.25, 0.6, vnoise(vec2(UV.x * 1.6, UV.y * 2.0)) + clamp(l - 1.0, 0.0, 1.0));
	body *= mix(gaps, 1.0, clamp(l - 1.0, 0.0, 1.0));

	vec3 c = trail;
	// dirt with ruts
	float t2 = clamp(l - 1.0, 0.0, 1.0);
	float rut = 1.0 - 0.18 * (1.0 - smoothstep(0.04, 0.1, abs(a - half_w * 0.45)));
	c = mix(c, dirt * rut * (0.9 + 0.15 * vnoise(UV * vec2(6.0, 3.0))), t2);
	// cobbles + edging stones
	float t3 = clamp(l - 2.0, 0.0, 1.0);
	vec2 cu = vec2(UV.x * 5.0, UV.y * 4.0);
	cu.x += step(1.0, mod(floor(cu.y), 2.0)) * 0.5;
	vec2 cf = abs(fract(cu) - 0.5);
	float joint = smoothstep(0.38, 0.48, max(cf.x, cf.y));
	vec3 stones = cobble * (0.85 + 0.25 * hash12(floor(cu))) * (1.0 - joint * 0.45);
	float kerb = smoothstep(half_w * 0.78, half_w * 0.84, a) * (1.0 - smoothstep(half_w * 0.97, half_w, a));
	stones = mix(stones, edge_stone * (0.9 + 0.2 * hash12(floor(vec2(UV.x * 3.0, 0.0)))), kerb);
	c = mix(c, stones, t3);

	ALBEDO = c;
	ROUGHNESS = mix(1.0, 0.85, t3);
	ALPHA = body * mix(0.55, 0.95, clamp(l - 0.8, 0.0, 1.0));
}
