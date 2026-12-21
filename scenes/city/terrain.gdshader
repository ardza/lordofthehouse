shader_type spatial;
// City valley ground: grass / dirt / rock / forest floor / cobble, blended by
// slope, height (river banks) and a painted mask (R dirt path, G cobble,
// B forest floor). Uses real textures when provided, procedural otherwise.

uniform sampler2D mask_tex : filter_linear, repeat_disable;
uniform float mask_extent = 256.0;
uniform float water_level = -1.25;
uniform bool use_textures = false;
uniform float tex_scale = 0.22;

uniform sampler2D grass_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_rough : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D dirt_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_rough : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_rough : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D forest_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D forest_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D forest_rough : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D cobble_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D cobble_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D cobble_rough : hint_default_white, filter_linear_mipmap, repeat_enable;

varying vec3 world_pos;
varying vec3 world_nrm;

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash(i);
	float b = hash(i + vec2(1.0, 0.0));
	float c = hash(i + vec2(0.0, 1.0));
	float d = hash(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * vnoise(p);
		p = p * 2.03 + vec2(17.1, 9.2);
		a *= 0.5;
	}
	return v;
}

// Rounded stone cells for procedural cobble.
float cobble_cells(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	float d1 = 8.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 g = vec2(float(x), float(y));
			vec2 o = vec2(hash(i + g), hash(i + g + 31.7)) * 0.8 + 0.1;
			float d = length(g + o - f);
			d1 = min(d1, d);
		}
	}
	return d1;
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	TANGENT = normalize(vec3(1.0, 0.0, 0.0) - NORMAL * NORMAL.x);
	BINORMAL = normalize(cross(TANGENT, NORMAL));
}

vec3 tex_blend(sampler2D s, vec2 uv) {
	// Two scales, rotated, to hide tiling.
	vec3 a = texture(s, uv).rgb;
	vec2 uv2 = mat2(vec2(0.8, -0.6), vec2(0.6, 0.8)) * uv * 0.37 + 0.13;
	vec3 b = texture(s, uv2).rgb;
	return mix(a, b, 0.35);
}

void fragment() {
	vec2 xz = world_pos.xz;
	vec4 m = texture(mask_tex, xz / mask_extent + 0.5);
	float slope = 1.0 - clamp(world_nrm.y, 0.0, 1.0);

	float n_big = fbm(xz * 0.018);
	float n_mid = fbm(xz * 0.11 + 3.0);
	float n_fine = vnoise(xz * 1.7);
	float n_grain = vnoise(xz * 7.0);

	// ---- layer colours
	vec3 grass;
	vec3 dirt;
	vec3 rock;
	vec3 forest;
	vec3 cobble;
	float r_grass = 0.92;
	float r_dirt = 0.95;
	float r_rock = 0.85;
	float r_cobble = 0.8;
	vec3 nm = vec3(0.5, 0.5, 1.0);
	if (use_textures) {
		vec2 uv = xz * tex_scale;
		grass = tex_blend(grass_albedo, uv);
		dirt = tex_blend(dirt_albedo, uv);
		rock = tex_blend(rock_albedo, uv * 0.6);
		forest = tex_blend(forest_albedo, uv);
		cobble = texture(cobble_albedo, uv * 1.2).rgb;
		grass *= mix(0.82, 1.08, n_big);
	} else {
		vec3 g_lush = vec3(0.20, 0.27, 0.11);
		vec3 g_dry = vec3(0.36, 0.35, 0.17);
		vec3 g_dark = vec3(0.13, 0.19, 0.08);
		grass = mix(g_lush, g_dry, smoothstep(0.38, 0.72, n_big));
		grass = mix(grass, g_dark, smoothstep(0.5, 0.8, n_mid) * 0.55);
		grass *= mix(0.86, 1.1, n_fine) * mix(0.9, 1.05, n_grain);
		vec3 d1 = vec3(0.33, 0.25, 0.17);
		vec3 d2 = vec3(0.25, 0.19, 0.13);
		dirt = mix(d1, d2, n_mid) * mix(0.85, 1.1, n_grain);
		vec3 rk1 = vec3(0.36, 0.34, 0.31);
		vec3 rk2 = vec3(0.24, 0.23, 0.21);
		float strata = sin(world_pos.y * 2.3 + n_mid * 5.0) * 0.5 + 0.5;
		rock = mix(rk1, rk2, strata * 0.6 + n_fine * 0.4);
		forest = mix(vec3(0.12, 0.13, 0.07), vec3(0.2, 0.16, 0.09), n_mid) * mix(0.85, 1.1, n_grain);
		float cell = cobble_cells(xz * 2.8);
		vec3 stone = mix(vec3(0.38, 0.35, 0.31), vec3(0.30, 0.28, 0.25), hash(floor(xz * 2.8)));
		cobble = mix(stone, vec3(0.16, 0.14, 0.11), smoothstep(0.62, 0.8, cell) * 0.8);
		// subtle procedural relief
		float e = 0.15;
		float h0 = fbm(xz * 0.9);
		float hx = fbm((xz + vec2(e, 0.0)) * 0.9);
		float hz = fbm((xz + vec2(0.0, e)) * 0.9);
		nm = normalize(vec3((h0 - hx) * 2.2, (h0 - hz) * 2.2, 1.0)) * 0.5 + 0.5;
	}

	// ---- weights
	float edge_n = (n_mid - 0.5) * 0.45 + (n_fine - 0.5) * 0.25;
	float w_rock = smoothstep(0.22, 0.38, slope + edge_n * 0.3);
	float w_forest = smoothstep(0.25, 0.7, m.b + edge_n * 0.4);
	float w_path = smoothstep(0.3, 0.62, m.r + edge_n);
	float w_cobble = smoothstep(0.35, 0.6, m.g + edge_n * 0.5);
	float bank = 1.0 - smoothstep(water_level + 0.2, water_level + 1.4, world_pos.y);

	vec3 col = grass;
	float rough = r_grass;
	col = mix(col, forest, w_forest);
	col = mix(col, dirt * 0.8, bank);
	col = mix(col, dirt, w_path);
	rough = mix(rough, r_dirt, w_path);
	col = mix(col, cobble, w_cobble);
	rough = mix(rough, r_cobble, w_cobble);
	col = mix(col, rock, w_rock);
	rough = mix(rough, r_rock, w_rock);
	// wet mud right at the waterline
	col *= mix(1.0, 0.65, 1.0 - smoothstep(water_level - 0.2, water_level + 0.5, world_pos.y));

	if (use_textures) {
		vec2 uv = xz * tex_scale;
		vec3 ng = texture(grass_normal, uv).rgb;
		vec3 nd = texture(dirt_normal, uv).rgb;
		vec3 nr = texture(rock_normal, uv * 0.6).rgb;
		vec3 nf = texture(forest_normal, uv).rgb;
		vec3 nc = texture(cobble_normal, uv * 1.2).rgb;
		nm = mix(ng, nf, w_forest);
		nm = mix(nm, nd, w_path);
		nm = mix(nm, nc, w_cobble);
		nm = mix(nm, nr, w_rock);
		float rg = texture(grass_rough, uv).r;
		float rd = texture(dirt_rough, uv).r;
		float rr = texture(rock_rough, uv * 0.6).r;
		float rc = texture(cobble_rough, uv * 1.2).r;
		rough = mix(rg, rd, w_path);
		rough = mix(rough, rc, w_cobble);
		rough = mix(rough, rr, w_rock);
	}

	ALBEDO = col;
	ROUGHNESS = rough;
	SPECULAR = 0.25;
	NORMAL_MAP = nm;
	NORMAL_MAP_DEPTH = use_textures ? 1.0 : 0.6;
}
