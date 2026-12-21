shader_type spatial;
// Grades the bright KayKit palette atlas toward a grounded, earthy, moody look,
// adds animated water (shimmer + wave normals) to low blue texels, and draws
// per-province owner tint + selection glow. Region index comes from
// INSTANCE_CUSTOM.r (MultiMesh) or the `region_id` instance uniform.
render_mode cull_back, depth_draw_opaque;

uniform sampler2D atlas : source_color, filter_linear_mipmap, repeat_disable;
uniform float desaturate : hint_range(0.0, 1.0) = 0.30;
uniform float brightness : hint_range(0.0, 2.0) = 0.64;
uniform vec3 grade_tint : source_color = vec3(0.93, 0.98, 0.86);
uniform float contrast : hint_range(0.5, 1.5) = 1.08;
uniform float water_level = -0.06;
uniform vec3 water_deep : source_color = vec3(0.05, 0.13, 0.16);
uniform vec3 water_shallow : source_color = vec3(0.16, 0.30, 0.32);
uniform int selected_region = -1;
uniform float select_strength : hint_range(0.0, 1.0) = 1.0;
uniform vec4 region_tint[8] : source_color;
uniform float emission_boost = 0.0;
instance uniform float region_id = -1.0;

varying float v_region;
varying vec3 v_world;

void vertex() {
	v_region = region_id >= 0.0 ? region_id : INSTANCE_CUSTOM.r;
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float wave(vec2 p, float t) {
	return sin(p.x * 2.3 + t * 1.1) * 0.5 + sin(p.y * 3.1 - t * 0.9 + p.x * 0.7) * 0.35
		+ sin((p.x + p.y) * 5.7 + t * 1.9) * 0.15;
}

void fragment() {
	vec3 src = texture(atlas, UV).rgb;
	float lum = dot(src, vec3(0.299, 0.587, 0.114));
	bool is_water = src.b > src.r + 0.12 && src.b > src.g && v_world.y < water_level;
	int reg = int(round(v_region));
	vec3 col;
	if (is_water) {
		vec2 p = v_world.xz;
		float t = TIME;
		float e = 0.08;
		float h = wave(p, t);
		float hx = wave(p + vec2(e, 0.0), t);
		float hz = wave(p + vec2(0.0, e), t);
		vec3 nw = normalize(vec3(-(hx - h) / e * 0.035, 1.0, -(hz - h) / e * 0.035));
		NORMAL = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);
		float shallow = clamp((v_world.y - water_level + 0.2) * 3.0, 0.0, 1.0);
		col = mix(water_deep, water_shallow, shallow * 0.6 + h * 0.08);
		float spark = pow(max(sin(p.x * 4.1 + t * 1.6) * sin(p.y * 3.7 - t * 1.3), 0.0), 24.0);
		EMISSION = vec3(0.55, 0.50, 0.38) * spark * 0.08;
		ROUGHNESS = 0.32;
		SPECULAR = 0.35;
		METALLIC = 0.0;
	} else {
		float sat = max(src.r, max(src.g, src.b)) - min(src.r, min(src.g, src.b));
		// Foliage (yellow-green .. green texels): remap onto a muted moss /
		// pine palette instead of KayKit's lime.
		float foliage = clamp((src.g - src.b) * 2.5, 0.0, 1.0) * clamp((src.g - src.r + 0.16) * 5.0, 0.0, 1.0);
		vec3 moss = mix(vec3(0.11, 0.15, 0.07), vec3(0.36, 0.40, 0.21), smoothstep(0.25, 0.85, lum));
		// Warm saturated texels (roofs, fields, wood): earthy, less candy.
		float warm = clamp((src.r - src.b) * 1.5, 0.0, 1.0) * (1.0 - foliage);
		col = mix(src, vec3(lum), desaturate + warm * 0.25);
		col = (col - 0.5) * contrast + 0.5;
		col = max(col, vec3(0.0)) * brightness * grade_tint;
		col = mix(col, col * vec3(0.86, 0.80, 0.74), warm * 0.6);
		// Neutral stone / plaster: cooler and darker.
		float neutral = 1.0 - clamp(sat * 4.0, 0.0, 1.0);
		col = mix(col, col * vec3(0.80, 0.82, 0.86), neutral * 0.7);
		col = mix(col, moss, foliage);
		ROUGHNESS = 0.92;
		SPECULAR = 0.25;
	}
	if (reg >= 0 && reg < 8) {
		vec4 tint = region_tint[reg];
		col = mix(col, col * (0.55 + tint.rgb * 1.1), tint.a);
		if (reg == selected_region) {
			float pulse = 0.75 + 0.25 * sin(TIME * 3.0);
			col *= 1.0 + 0.22 * select_strength;
			EMISSION += vec3(0.95, 0.70, 0.30) * 0.07 * pulse * select_strength;
		}
	}
	EMISSION += col * emission_boost;
	ALBEDO = col;
}
