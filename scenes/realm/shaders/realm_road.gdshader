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
uniform vec3 verge : source_color = vec3(0.27, 0.25, 0.16);
uniform sampler2D cobble_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform bool use_cobble_tex = false;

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
	float t1 = clamp(l, 0.0, 1.0);
	float t2 = clamp(l - 1.0, 0.0, 1.0);
	float t3 = clamp(l - 2.0, 0.0, 1.0);
	// trail 0.32, dirt road 0.55, paved king's road 0.52 of the ribbon (+ verges)
	float half_w = 0.32 * t1 + 0.23 * t2 - 0.03 * t3;
	float side = sign(UV.y - 0.5);
	float wobble = (vnoise(vec2(UV.x * 0.8, 3.0 + side * 7.0)) - 0.5) * mix(0.22, 0.07, t3)
		+ (vnoise(vec2(UV.x * 4.0, side * 5.0)) - 0.5) * 0.05;
	float a = abs(across + wobble * side);
	float body = 1.0 - smoothstep(half_w * 0.8, half_w, a);
	// Trails are broken: patches of grass survive.
	float gaps = smoothstep(0.25, 0.6, vnoise(vec2(UV.x * 1.6, UV.y * 2.0)) + t2);
	body *= mix(gaps, 1.0, t2);

	vec3 c = trail;
	float rut = 1.0 - 0.18 * (1.0 - smoothstep(0.04, 0.1, abs(a - half_w * 0.45)));
	c = mix(c, dirt * rut * (0.9 + 0.15 * vnoise(UV * vec2(6.0, 3.0))), t2);
	// Paving: irregular setts (texture when available), worn dirt patches,
	// broken edging stones.
	vec3 stones;
	if (use_cobble_tex) {
		stones = texture(cobble_tex, vec2(UV.x * 0.45, UV.y * 0.55)).rgb * 0.82;
	} else {
		vec2 cu = vec2(UV.x * 4.0, UV.y * 3.0);
		cu.x += step(1.0, mod(floor(cu.y), 2.0)) * 0.5 + (vnoise(cu * 0.7) - 0.5) * 0.4;
		vec2 cf = abs(fract(cu) - 0.5);
		float joint = smoothstep(0.36, 0.48, max(cf.x, cf.y));
		stones = cobble * (0.8 + 0.3 * hash12(floor(cu))) * (1.0 - joint * 0.4);
	}
	float worn = smoothstep(0.62, 0.8, vnoise(vec2(UV.x * 0.9, UV.y * 1.5) + 9.0));
	stones = mix(stones, dirt * 0.95, worn * 0.7);
	float kerb = smoothstep(half_w * 0.74, half_w * 0.86, a) * step(0.35, vnoise(vec2(UV.x * 2.5, side * 3.0)));
	stones = mix(stones, edge_stone * (0.85 + 0.25 * hash12(floor(vec2(UV.x * 2.6, side)))), kerb * 0.8);
	c = mix(c, stones, t3);

	// Soft verges: trodden earth and flattened grass fading into the field.
	float vw = half_w + mix(0.12, 0.3, t2);
	float vg = (1.0 - smoothstep(half_w, vw, a)) * (1.0 - body) * (0.55 + 0.45 * vnoise(vec2(UV.x * 3.0, UV.y * 4.0)));
	vec3 col = mix(verge, c, body);
	float alpha = max(body * mix(0.55, 0.95, clamp(l - 0.8, 0.0, 1.0)), vg * 0.45 * t1);

	ALBEDO = col;
	ROUGHNESS = mix(1.0, 0.85, t3);
	ALPHA = alpha;
}
