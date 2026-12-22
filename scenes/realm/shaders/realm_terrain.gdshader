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
// Settlement ground (RealmTerrain.add_ground): r = yard / no crops, g = paved.
uniform sampler2D ground_mask : filter_linear, repeat_disable;

varying vec3 v_world;
varying vec3 v_normal;
varying vec4 v_mask;   // r mountain, g forest, b farmland, a dunes / sand
varying vec2 v_aux;    // x wetland, y salt (1 salt marsh, 0 black fen)
varying vec2 v_aux2;   // x moor / heath, y escarpment

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_mask = COLOR;
	v_aux = UV;
	v_aux2 = UV2;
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
	// Albedos are linear and kept modest so close-ups don't wash out under a
	// strong sun (the old palette read near-white in Forward+).
	vec3 grass_a = vec3(0.150, 0.180, 0.075);
	vec3 grass_b = vec3(0.215, 0.225, 0.105);
	vec3 grass = mix(grass_a, grass_b, smoothstep(0.3, 0.7, big)) * (0.88 + 0.2 * mid) * (0.95 + 0.1 * fine);
	grass = tex_or(tex_grass, xz * tex_scale, grass, 0.7);
	vec3 forest_floor = mix(vec3(0.075, 0.085, 0.045), vec3(0.11, 0.095, 0.055), mid) * (0.9 + 0.15 * fine);
	forest_floor = tex_or(tex_dirt, xz * tex_scale, forest_floor, 0.5);
	// Rock is triplanar: no stretching on cliffs.
	vec3 tw = tri_weights(n);
	float rn = fbm(w.zy * 0.6) * tw.x + fbm(w.xz * 0.6) * tw.y + fbm(w.xy * 0.6) * tw.z;
	vec3 rock = mix(vec3(0.20, 0.19, 0.18), vec3(0.30, 0.29, 0.27), rn);
	rock *= 0.85 + 0.2 * fine;
	if (use_textures) {
		float rs = tex_scale * 0.5;
		vec3 rt = texture(tex_rock, w.zy * rs).rgb * tw.x + texture(tex_rock, w.xz * rs).rgb * tw.y + texture(tex_rock, w.xy * rs).rgb * tw.z;
		float rl = dot(rt, vec3(0.333));
		rock = mix(rock, mix(rock * (rl / 0.42), rt * 0.6, 0.35), 0.8);
	}
	// scree: pale broken stone fanning below crags
	vec3 scree = vec3(0.27, 0.26, 0.24) * (0.8 + 0.4 * vnoise(xz * 3.1));
	vec3 sand = vec3(0.29, 0.26, 0.20) * (0.92 + 0.1 * mid);
	sand = tex_or(tex_sand, xz * tex_scale, sand, 0.6);

	// Patchwork farmland: hedged strips, each field its own crop.
	float pa = hash12(vec2(float(i1) * 1.7, 3.1)) * 3.14159;
	vec2 fsz = vec2(7.0, 2.2) * (0.75 + 0.6 * hash12(vec2(float(i1), 8.4)));
	vec2 fr = mat2(vec2(cos(pa), sin(pa)), vec2(-sin(pa), cos(pa))) * (xz + warp(xz * 0.6) * 0.5);
	float row = floor(fr.y / fsz.y);
	fsz.x *= 0.5 + 1.4 * hash12(vec2(row, float(i1)));
	fr.x += hash12(vec2(row, 4.2)) * fsz.x;
	vec2 cell = floor(fr / fsz);
	float fh = hash12(cell + float(i1) * 13.0);
	vec3 field;
	if (fh < 0.2) {
		field = vec3(0.30, 0.24, 0.09);          // ripe wheat
	} else if (fh < 0.34) {
		field = vec3(0.30, 0.27, 0.15);          // barley
	} else if (fh < 0.52) {
		field = vec3(0.16, 0.22, 0.07);          // young green corn
	} else if (fh < 0.66) {
		field = vec3(0.19, 0.13, 0.08);          // fresh ploughland
	} else if (fh < 0.74) {
		field = vec3(0.21, 0.23, 0.17);          // flax / beans
	} else if (fh < 0.86) {
		field = vec3(0.24, 0.21, 0.12);          // stubble / fallow
	} else {
		field = grass * 1.05;                    // pasture
	}
	field *= 0.9 + 0.2 * hash12(cell * 3.1 + 7.0);
	float furrow = 0.88 + 0.12 * sin((fh > 0.5 ? fr.x : fr.y) * 7.0);
	vec2 fe = abs(fract(fr / fsz) - 0.5);
	float hedge = smoothstep(0.455, 0.5, max(fe.x, fe.y * 0.97));
	vec3 hedge_col = mix(vec3(0.05, 0.075, 0.03), vec3(0.09, 0.10, 0.045), vnoise(xz * 4.0));
	// Close-range detail: drill rows / ploughed ridges / tussocks so the
	// strips read as crops, not smeared colour, when zoomed in.
	float cam_d = length(CAMERA_POSITION_WORLD - w);
	float close_k = 1.0 - smoothstep(12.0, 45.0, cam_d);
	if (close_k > 0.0) {
		float across = fh > 0.5 ? fr.x : fr.y;
		float rows = 0.5 + 0.5 * sin(across * 34.0 + vnoise(xz * 2.0) * 1.5);
		float grain = vnoise(xz * 16.0) * 0.6 + vnoise(xz * 41.0) * 0.4;
		float detail;
		if (fh < 0.52) {
			detail = mix(0.78, 1.12, rows) * (0.9 + 0.2 * grain);        // standing crop rows
		} else if (fh < 0.66) {
			detail = mix(0.7, 1.15, smoothstep(0.2, 0.8, rows)) * (0.85 + 0.3 * grain);   // ploughed ridges
		} else {
			detail = 0.85 + 0.3 * grain;                                  // stubble / pasture tussocks
		}
		furrow = mix(furrow, furrow * detail, close_k);
	}
	field = mix(field * furrow, hedge_col, hedge * 0.85);

	// Open country: meadow and scrub; heath and bracken on the moor.
	float lc = fbm(xz * 0.03 + vec2(11.0, 3.0));
	vec3 heath = mix(vec3(0.13, 0.10, 0.10), vec3(0.15, 0.13, 0.08), vnoise(xz * 0.9)) * (0.9 + 0.2 * mid);
	heath = mix(heath, grass * 0.85, smoothstep(0.35, 0.7, vnoise(xz * 2.2)) * 0.45);   // grassy tussocks
	vec3 bracken = vec3(0.19, 0.13, 0.07);
	vec3 scrub = mix(vec3(0.12, 0.135, 0.07), vec3(0.16, 0.165, 0.08), smoothstep(0.3, 0.8, vnoise(xz * 1.7)));
	vec3 meadow = grass * vec3(1.06, 1.1, 0.92);
	vec3 col = grass;
	col = mix(col, meadow, smoothstep(0.45, 0.6, lc) * (1.0 - smoothstep(0.62, 0.72, lc)));
	col = mix(col, scrub, smoothstep(0.38, 0.26, lc) * 0.6);
	float moor = v_aux2.x;
	col = mix(col, mix(heath, bracken, smoothstep(0.6, 0.8, vnoise(xz * 0.35 + 9.0)) * 0.7), clamp(moor * 1.2, 0.0, 0.9));
	vec2 ruv = (xz + vec2(map_half)) / (2.0 * map_half);
	float near_road = texture(road_mask, ruv).r;
	vec2 gm = texture(ground_mask, ruv).rg;
	float farm_zone = max(v_mask.b, near_road * 0.5 * (1.0 - v_mask.r) * (1.0 - v_mask.g) * (1.0 - moor));
	farm_zone *= (1.0 - gm.r) * (1.0 - smoothstep(0.72, 0.95, near_road));   // nothing farmed under buildings or on the road
	float farm = clamp(farm_zone * smoothstep(0.2, 0.45, vnoise(xz * 0.07) * 0.6 + farm_zone * 0.55) * 1.7, 0.0, 1.0);
	farm *= smoothstep(0.0, 1.2, edge);   // fields stop short of parcel boundaries (hedgerows)
	col = mix(col, field, farm * (1.0 - smoothstep(0.08, 0.2, slope)));
	// woods: dark floor with a crisp edge
	col = mix(col, forest_floor, smoothstep(0.2, 0.55, v_mask.g) * (1.0 - gm.r));
	// Settlement ground: trodden earth and village greens; cobbles / packed
	// gravel at seats and castles.
	float yard = smoothstep(0.45, 0.95, gm.r);
	if (yard > 0.0) {
		float g1 = vnoise(xz * 0.9 + 5.0);
		vec3 earth = mix(vec3(0.15, 0.115, 0.075), vec3(0.19, 0.15, 0.10), vnoise(xz * 3.3)) * (0.9 + 0.2 * vnoise(xz * 12.0));
		vec3 green = grass * vec3(1.0, 1.04, 0.95) * (0.9 + 0.15 * vnoise(xz * 5.0));
		vec3 ground = mix(green, earth, smoothstep(0.35, 0.65, g1) * 0.8 + 0.1);
		vec2 cq = xz * 3.2 + vec2(0.0, floor(xz.x * 3.2) * 0.5);
		vec2 cf = abs(fract(cq) - 0.5);
		float joints = smoothstep(0.36, 0.5, max(cf.x, cf.y));
		vec3 cobble = mix(vec3(0.20, 0.185, 0.16), vec3(0.25, 0.23, 0.20), hash12(floor(cq))) * (1.0 - joints * 0.35);
		cobble = mix(cobble, earth * 1.1, smoothstep(0.55, 0.8, vnoise(xz * 1.6 + 2.0)) * 0.35);   // worn to earth in places
		ground = mix(ground, cobble, smoothstep(0.3, 0.8, gm.g));
		col = mix(col, ground, yard * (1.0 - smoothstep(0.2, 0.35, slope)));
	}
	// Wetland: black fen (peat, rushes, standing water) or grey-green salt marsh.
	float wet = v_aux.x * (1.0 - gm.r);
	if (wet > 0.01) {
		vec3 fen = mix(vec3(0.055, 0.07, 0.035), vec3(0.10, 0.11, 0.05), vnoise(xz * 2.3));
		fen = mix(fen, vec3(0.03, 0.035, 0.02), smoothstep(0.55, 0.7, vnoise(xz * 1.4 + 7.0)) * 0.7);  // peat hags
		fen = mix(fen, vec3(0.17, 0.15, 0.08), smoothstep(0.62, 0.78, vnoise(xz * 0.8 + 3.0)) * 0.7);  // reed beds
		vec3 saltm = mix(vec3(0.16, 0.18, 0.13), vec3(0.22, 0.22, 0.17), vnoise(xz * 1.9));
		saltm = mix(saltm, vec3(0.42, 0.41, 0.37), smoothstep(0.72, 0.8, vnoise(xz * 0.6 + 21.0)) * 0.7);  // salt pans
		col = mix(col, mix(fen, saltm, v_aux.y), smoothstep(0.0, 0.5, wet));
	}
	float rocky = clamp(smoothstep(0.18, 0.42, slope + (mid - 0.5) * 0.15) + v_mask.r * smoothstep(7.0, 14.0, w.y) * 0.7, 0.0, 1.0);
	float screes = v_mask.r * smoothstep(0.12, 0.22, slope) * (1.0 - smoothstep(0.32, 0.45, slope)) * smoothstep(0.4, 0.6, vnoise(xz * 0.5));
	col = mix(col, scree, screes * 0.8);
	col = mix(col, rock, rocky);
	float snow = smoothstep(18.5, 22.5, w.y + mid * 3.0) * (1.0 - smoothstep(0.35, 0.6, slope));
	col = mix(col, vec3(0.50, 0.51, 0.51), snow);
	// beaches and dunes
	float beach = (1.0 - smoothstep(0.35, 1.2, w.y)) * clamp(v_mask.a * 1.5 + 0.35, 0.0, 1.0) * (1.0 - wet) * v_aux2.y;
	float dune = v_mask.a * (0.75 + 0.25 * sin(dot(xz, vec2(0.9, 0.5)) * 3.0 + vnoise(xz * 0.7) * 4.0));
	vec3 marram = vec3(0.24, 0.24, 0.13);
	col = mix(col, mix(sand, marram, smoothstep(0.55, 0.75, vnoise(xz * 1.3)) * 0.5), max(beach, dune * smoothstep(0.2, 0.5, v_mask.a)));
	if (w.y < 0.02) {
		float depth = clamp(-w.y / 3.5, 0.0, 1.0);
		vec3 shore = mix(sand * 0.8, vec3(0.06, 0.06, 0.04), clamp(wet * 2.0, 0.0, 1.0));   // peat under fen pools
		col = mix(shore, vec3(0.03, 0.06, 0.07), depth);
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
	ROUGHNESS = mix(mix(0.95, 0.6, snow), 0.45, clamp(wet * 0.8, 0.0, 1.0));
	SPECULAR = 0.2;
	EMISSION = emis;
}
