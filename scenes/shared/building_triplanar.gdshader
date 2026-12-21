// Building PBR shared by the MegaKit and Village Pack pieces. By default it is
// world-space tri-planar (the Quaternius village pieces ship without UVs);
// use_uv switches to the mesh UVs for the UV-mapped MegaKit pieces. Both
// paths reuse the MegaKit trim textures so every building sits in one
// material family, and both can be weathered: desaturate/tint for colour,
// moss on up-facing surfaces (broken up by world-space noise, settling into
// the dark crevices first) and rain/soot grime streaks.
shader_type spatial;
render_mode cull_disabled;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rough_tex : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform vec3 tint : source_color = vec3(1.0);
uniform float tex_scale = 0.5;      // repeats per metre (tri-planar only)
uniform float rough_mul = 1.0;
uniform float normal_strength = 1.0;
uniform bool use_normal = true;
uniform bool use_uv = false;
uniform float desaturate : hint_range(0.0, 1.0) = 0.0;
uniform float moss_amount : hint_range(0.0, 1.0) = 0.0;
uniform vec3 moss_color : source_color = vec3(0.24, 0.27, 0.13);
uniform float moss_scale = 0.35;    // noise cells per metre
uniform float grime : hint_range(0.0, 1.0) = 0.0;

varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

float hash3(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float vnoise(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash3(i), hash3(i + vec3(1, 0, 0)), f.x),
			mix(hash3(i + vec3(0, 1, 0)), hash3(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash3(i + vec3(0, 0, 1)), hash3(i + vec3(1, 0, 1)), f.x),
			mix(hash3(i + vec3(0, 1, 1)), hash3(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

void fragment() {
	vec3 alb;
	float r;
	if (use_uv) {
		alb = texture(albedo_tex, UV).rgb;
		r = texture(rough_tex, UV).r;
		if (use_normal) {
			NORMAL_MAP = texture(normal_tex, UV).xyz;
			NORMAL_MAP_DEPTH = normal_strength;
		}
	} else {
		vec3 w = pow(abs(wnrm), vec3(4.0));
		w /= (w.x + w.y + w.z + 1e-4);
		vec3 p = wpos * tex_scale;
		vec2 ux = p.zy; vec2 uy = p.xz; vec2 uz = p.xy;
		alb = texture(albedo_tex, ux).rgb * w.x + texture(albedo_tex, uy).rgb * w.y + texture(albedo_tex, uz).rgb * w.z;
		r = texture(rough_tex, ux).r * w.x + texture(rough_tex, uy).r * w.y + texture(rough_tex, uz).r * w.z;
		if (use_normal) {
			// Whiteout blend of the three tangent-space normals into world space.
			vec3 tx = texture(normal_tex, ux).xyz * 2.0 - 1.0;
			vec3 ty = texture(normal_tex, uy).xyz * 2.0 - 1.0;
			vec3 tz = texture(normal_tex, uz).xyz * 2.0 - 1.0;
			tx.xy *= normal_strength; ty.xy *= normal_strength; tz.xy *= normal_strength;
			vec3 n = wnrm;
			vec3 nx = vec3(tx.xy + n.zy, abs(tx.z) * n.x).zyx;
			vec3 ny = vec3(ty.xy + n.xz, abs(ty.z) * n.y).xzy;
			vec3 nz = vec3(tz.xy + n.xy, abs(tz.z) * n.z);
			vec3 wn = normalize(nx * w.x + ny * w.y + nz * w.z);
			NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
		}
	}
	float lum = dot(alb, vec3(0.299, 0.587, 0.114));
	alb = mix(alb, vec3(lum), desaturate) * tint;
	if (grime > 0.0) {
		// Soot and rain streaks: two octaves stretched vertically.
		float g = vnoise(wpos * vec3(1.3, 0.25, 1.3)) * 0.65 + vnoise(wpos * vec3(4.0, 0.8, 4.0)) * 0.35;
		alb *= 1.0 - grime * smoothstep(0.35, 0.85, g) * 0.45;
	}
	if (moss_amount > 0.0) {
		float up = smoothstep(0.15, 0.75, wnrm.y);
		float n = vnoise(wpos * moss_scale) * 0.6 + vnoise(wpos * moss_scale * 3.7) * 0.4;
		float m = up * smoothstep(1.0 - moss_amount, 1.0 - moss_amount * 0.4, n + (0.5 - lum) * 0.35);
		vec3 mc = moss_color * (0.75 + 0.5 * vnoise(wpos * 6.0));
		alb = mix(alb, mc, m * 0.85);
		r = mix(r, 0.95, m);
	}
	ALBEDO = alb;
	ROUGHNESS = clamp(r * rough_mul, 0.05, 1.0);
}
