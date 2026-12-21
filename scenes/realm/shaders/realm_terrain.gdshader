shader_type spatial;
// Sculpted realm terrain: procedural (or textured) grass / farmland / forest
// floor / rock / snow / beach / sea floor, soft drifting cloud shade, and the
// political layer: warped-Voronoi parcels -> province borders (glowing, owner
// colours), fief borders (dashed, lord colours), parcel lines when zoomed in,
// owner tint, selection highlight and the fief editor's live paint.
// The Voronoi warp MUST match RealmParcels.warp().
render_mode cull_back, depth_draw_opaque;

uniform float map_scale = 2.0;
uniform float line_scale = 1.0;   // widens lines when zoomed out
uniform int parcel_count = 0;
uniform vec4 parcel_data[64];      // x, y (map space), province index, fief index (-1)
uniform float parcel_state[64];    // 0 none, 1 draft, 2 hover, 3 invalid, 4 hover+draft
uniform vec4 province_tint[8] : source_color;
uniform vec4 province_line[8] : source_color;
uniform vec4 fief_color[16] : source_color;
uniform vec4 draft_color : source_color = vec4(0.9, 0.75, 0.3, 1.0);
uniform int selected_province = -1;
uniform float parcel_lines = 0.0;
uniform float editor_on = 0.0;

uniform sampler2D cloud_noise : filter_linear_mipmap, repeat_enable;
uniform float cloud_strength = 0.16;

uniform bool use_textures = false;
uniform sampler2D tex_grass : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_rock : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_dirt : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_sand : source_color, filter_linear_mipmap, repeat_enable;
uniform float tex_scale = 0.35;
uniform sampler2D tex_rock_n : hint_normal, filter_linear_mipmap, repeat_enable;
uniform bool use_rock_normal = false;
uniform sampler2D road_mask : filter_linear, repeat_disable;
uniform float map_half = 112.0;

varying vec3 v_world;
varying vec3 v_normal;
varying vec4 v_mask;   // r mountain, g forest, b farmland, a coast

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_mask = COLOR;
}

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

float fbm(vec2 p) {
	float a = 0.5;
	float s = 0.0;
	for (int i = 0; i < 4; i++) {
		s += vnoise(p) * a;
		p = p * 2.03 + vec2(17.1, 9.2);
		a *= 0.5;
	}
	return s;
}

vec2 warp(vec2 m) {
	return vec2(sin(m.y * 0.09 + 1.3) + 0.5 * sin(m.y * 0.23 + m.x * 0.05 + 0.7),
		sin(m.x * 0.08 + 0.4) + 0.5 * sin(m.x * 0.21 - m.y * 0.06 + 2.1)) * 3.2;
}

vec3 tri_weights(vec3 n) {
	vec3 w = pow(abs(n), vec3(4.0));
	return w / (w.x + w.y + w.z);
}

vec3 tex_or(sampler2D t, vec2 uv, vec3 fallback, float amount) {
	if (!use_textures) {
		return fallback;
	}
	// Texture supplies detail; our palette keeps the grade consistent.
	vec3 c = texture(t, uv).rgb;
	float l = dot(c, vec3(0.333));
	return mix(fallback, mix(fallback * (l / 0.42), c * 0.75, 0.35), amount);
}

void fragment() {
	vec3 w = v_world;
	vec3 n = normalize(v_normal);
	float slope = 1.0 - n.y;
	vec2 xz = w.xz;
	float big = fbm(xz * 0.025);
	float mid = fbm(xz * 0.14);
	float fine = vnoise(xz * 1.4);

	// --- nearest parcels (warped Voronoi, shared by fields + political layer) --
	bool has_parcels = parcel_count > 0 && w.y > 0.08;
	vec2 s1 = vec2(0.0);
	vec2 s2 = vec2(1.0);
	int i1 = 0;
	int i2 = 0;
	float edge = 1e3;
	if (parcel_count > 0) {
		vec2 m = xz / map_scale + vec2(50.0);
		vec2 p = m + warp(m);
		float d1 = 1e9;
		float d2 = 1e9;
		for (int i = 0; i < 64; i++) {
			if (i >= parcel_count) {
				break;
			}
			vec2 d = p - parcel_data[i].xy;
			float dd = dot(d, d);
			if (dd < d1) {
				d2 = d1; i2 = i1;
				d1 = dd; i1 = i;
			} else if (dd < d2) {
				d2 = dd; i2 = i;
			}
		}
		s1 = parcel_data[i1].xy;
		s2 = parcel_data[i2].xy;
		edge = (d2 - d1) / (2.0 * max(length(s2 - s1), 0.001)) * map_scale;   // world units to the boundary
	}

	// --- ground palette -------------------------------------------------------
	vec3 grass_a = vec3(0.235, 0.275, 0.125);
	vec3 grass_b = vec3(0.330, 0.340, 0.170);
	vec3 grass = mix(grass_a, grass_b, smoothstep(0.3, 0.7, big)) * (0.88 + 0.2 * mid) * (0.95 + 0.1 * fine);
	grass = tex_or(tex_grass, xz * tex_scale, grass, 0.8);
	vec3 forest_floor = mix(vec3(0.115, 0.135, 0.075), vec3(0.17, 0.15, 0.09), mid) * (0.9 + 0.15 * fine);
	forest_floor = tex_or(tex_dirt, xz * tex_scale, forest_floor, 0.5);
	// Rock is triplanar: no stretching on cliffs.
	vec3 tw = tri_weights(n);
	float rn = fbm(w.zy * 0.6) * tw.x + fbm(w.xz * 0.6) * tw.y + fbm(w.xy * 0.6) * tw.z;
	vec3 rock = mix(vec3(0.30, 0.29, 0.27), vec3(0.43, 0.41, 0.38), rn);
	rock *= 0.85 + 0.2 * fine;
	if (use_textures) {
		float rs = tex_scale * 0.5;
		vec3 rt = texture(tex_rock, w.zy * rs).rgb * tw.x + texture(tex_rock, w.xz * rs).rgb * tw.y + texture(tex_rock, w.xy * rs).rgb * tw.z;
		float rl = dot(rt, vec3(0.333));
		rock = mix(rock, mix(rock * (rl / 0.42), rt * 0.75, 0.35), 0.8);
	}
	vec3 sand = vec3(0.52, 0.47, 0.36) * (0.92 + 0.1 * mid);
	sand = tex_or(tex_sand, xz * tex_scale, sand, 0.7);

	// Patchwork farmland: rotated rectangular fields with furrows.
	// Each parcel ploughs its own way: field rotation and size per parcel.
	float pa = hash12(vec2(float(i1) * 1.7, 3.1)) * 3.14159;
	vec2 fsz = vec2(5.0, 3.0) * (0.75 + 0.6 * hash12(vec2(float(i1), 8.4)));
	vec2 fr = mat2(vec2(cos(pa), sin(pa)), vec2(-sin(pa), cos(pa))) * (xz + warp(xz * 0.6) * 0.5);
	// strips: each row of fields gets its own width, rows are offset
	float row = floor(fr.y / fsz.y);
	fsz.x *= 0.5 + 1.4 * hash12(vec2(row, float(i1)));
	fr.x += hash12(vec2(row, 4.2)) * fsz.x;
	vec2 cell = floor(fr / fsz);
	float fh = hash12(cell + float(i1) * 13.0);
	vec3 field = fh < 0.25 ? vec3(0.42, 0.38, 0.20) : (fh < 0.5 ? vec3(0.30, 0.33, 0.16) : (fh < 0.75 ? vec3(0.36, 0.30, 0.20) : grass * 1.05));
	float furrow = 0.9 + 0.1 * sin((fh > 0.5 ? fr.x : fr.y) * 7.0);
	vec2 fe = abs(fract(fr / fsz) - 0.5);
	float hedge = smoothstep(0.47, 0.5, max(fe.x, fe.y));
	field = mix(field * furrow, vec3(0.16, 0.19, 0.09), hedge * 0.65);

	// Open country: meadow, heath and scrub instead of one even lawn.
	float lc = fbm(xz * 0.03 + vec2(11.0, 3.0));
	vec3 heath = vec3(0.30, 0.25, 0.19) * (0.9 + 0.2 * mid);
	vec3 scrub = mix(vec3(0.19, 0.21, 0.11), vec3(0.25, 0.26, 0.13), smoothstep(0.3, 0.8, vnoise(xz * 1.7)));
	vec3 meadow = grass * vec3(1.06, 1.08, 0.95);
	vec3 col = grass;
	col = mix(col, meadow, smoothstep(0.45, 0.6, lc) * (1.0 - smoothstep(0.62, 0.72, lc)));
	col = mix(col, heath, smoothstep(0.64, 0.76, lc) * (1.0 - v_mask.r));
	col = mix(col, scrub, smoothstep(0.38, 0.26, lc) * 0.6);
	vec2 ruv = (xz + vec2(map_half)) / (2.0 * map_half);
	float near_road = texture(road_mask, ruv).r;
	float farm_zone = max(v_mask.b, near_road * 0.9 * (1.0 - v_mask.r) * (1.0 - v_mask.g));
	float farm = clamp(farm_zone * smoothstep(0.25, 0.5, vnoise(xz * 0.07) * 0.7 + farm_zone * 0.45) * 1.6, 0.0, 1.0);
	farm *= smoothstep(0.0, 1.2, edge);   // fields stop short of parcel boundaries (hedgerows)
	col = mix(col, field, farm * (1.0 - smoothstep(0.08, 0.2, slope)));
	col = mix(col, forest_floor, clamp(v_mask.g * 1.2, 0.0, 1.0));
	float rocky = clamp(smoothstep(0.18, 0.42, slope + (mid - 0.5) * 0.15) + v_mask.r * smoothstep(7.0, 14.0, w.y) * 0.7, 0.0, 1.0);
	col = mix(col, rock, rocky);
	float snow = smoothstep(17.0, 21.0, w.y + mid * 3.0) * (1.0 - smoothstep(0.35, 0.6, slope));
	col = mix(col, vec3(0.78, 0.78, 0.76), snow);
	float beach = (1.0 - smoothstep(0.35, 1.2, w.y)) * clamp(v_mask.a * 1.5 + 0.35, 0.0, 1.0);
	col = mix(col, sand, beach);
	if (w.y < 0.02) {
		float depth = clamp(-w.y / 3.5, 0.0, 1.0);
		col = mix(sand * 0.8, vec3(0.05, 0.10, 0.11), depth);
	}

	// --- cloud shade ---------------------------------------------------------------
	float cl = texture(cloud_noise, xz * 0.0045 + vec2(TIME * 0.003, TIME * 0.001)).r;
	col *= 1.0 - cloud_strength * smoothstep(0.45, 0.75, cl);

	// --- political layer ---------------------------------------------------------
	vec3 emis = vec3(0.0);
	if (has_parcels) {
		int pr1 = int(parcel_data[i1].z);
		int pr2 = int(parcel_data[i2].z);
		int f1 = int(parcel_data[i1].w);
		int f2 = int(parcel_data[i2].w);
		float aa = fwidth(edge) * 1.2 + 0.002;

		// Fills: owner tint, fief tint, selection.
		vec4 pt = province_tint[clamp(pr1, 0, 7)];
		col = mix(col, col * (0.6 + pt.rgb * 0.9), pt.a);
		if (f1 >= 0) {
			vec4 fc = fief_color[clamp(f1, 0, 15)];
			col = mix(col, col * (0.55 + fc.rgb * 1.0), 0.22 * fc.a);
		}
		if (pr1 == selected_province) {
			col *= 1.12;
			emis += vec3(0.9, 0.68, 0.3) * 0.025 * (0.8 + 0.2 * sin(TIME * 3.0));
		}
		float st = parcel_state[i1];
		if (st > 0.5) {
			float pulse = 0.75 + 0.25 * sin(TIME * 5.0);
			if (st > 2.5 && st < 3.5) {
				col = mix(col, vec3(0.75, 0.10, 0.08), 0.55 * pulse);
			} else {
				if (st < 1.5 || st > 3.5) {
					col = mix(col, col * (0.35 + draft_color.rgb * 1.25), 0.75);
					emis += draft_color.rgb * 0.05 * pulse;
				}
				if (st > 1.5) {
					col *= 1.15;
					emis += vec3(1.0, 0.9, 0.7) * 0.03;
				}
			}
		} else if (editor_on > 0.5 && pr1 == selected_province) {
			col *= 1.0;
		} else if (editor_on > 0.5) {
			col *= 0.72;
		}

		// Lines.
		if (pr1 != pr2) {
			vec3 lc = province_line[clamp(pr1, 0, 7)].rgb;
			float core = 1.0 - smoothstep(0.07 * line_scale, 0.07 * line_scale + aa, edge);
			float glow = 1.0 - smoothstep(0.0, 0.7 * line_scale, edge);
			float sel = pr1 == selected_province ? 1.0 : 0.0;
			col = mix(col, lc, core * 0.8);
			emis += lc * (core * (0.25 + sel * 0.6) + glow * glow * (0.06 + sel * 0.18));
		} else if (f1 != f2 && (f1 >= 0 || f2 >= 0)) {
			int fi = f1 >= 0 ? f1 : f2;
			vec3 lc = fief_color[clamp(fi, 0, 15)].rgb;
			// dashes along the boundary direction
			vec2 dir = normalize(s2 - s1);
			float along = dot(xz, vec2(-dir.y, dir.x)) / map_scale;
			float dash = step(0.45, fract(along * 0.9 / line_scale));
			float core = (1.0 - smoothstep(0.05 * line_scale, 0.05 * line_scale + aa, edge)) * dash;
			col = mix(col, lc, core * 0.85);
			emis += lc * core * 0.25;
		} else if (i1 != i2) {
			float pl = max(parcel_lines, editor_on);
			float core = (1.0 - smoothstep(0.045 * line_scale, 0.045 * line_scale + aa, edge)) * pl;
			col = mix(col, vec3(0.80, 0.74, 0.58), core * 0.45);
		}
	}

	// Detail normal (triplanar rock normal map on steep ground) for sculpted relief.
	if (use_rock_normal) {
		float rs2 = tex_scale * 0.5;
		vec3 n1 = texture(tex_rock_n, w.zy * rs2).xyz * 2.0 - 1.0;
		vec3 n2 = texture(tex_rock_n, w.xz * rs2).xyz * 2.0 - 1.0;
		vec3 n3 = texture(tex_rock_n, w.xy * rs2).xyz * 2.0 - 1.0;
		vec3 bump = vec3(0.0, n1.y, n1.x) * tw.x + vec3(n2.x, 0.0, n2.y) * tw.y + vec3(n3.x, n3.y, 0.0) * tw.z;
		vec3 nw = normalize(n + bump * (0.06 + 0.6 * rocky));
		NORMAL = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);
	}
	ALBEDO = col;
	ROUGHNESS = mix(0.95, 0.6, snow);
	SPECULAR = 0.2;
	EMISSION = emis;
}
