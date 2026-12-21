class_name TerrainMaterial
extends RefCounted
## World-space terrain material: a base ground layer, a noise-driven patch layer
## (mud, worn earth) and a triplanar rock layer on steep slopes. Works on any
## mesh (PlaneMesh, heightmap ArrayMesh) without UVs or tangents.
##
##   mesh_instance.material_override = TerrainMaterial.make(&"grass")
##
## Kinds: &"grass" (meadow with dirt patches, rock cliffs), &"dirt" (mud road /
## battlefield churn), &"forest" (leaf litter + moss), &"cobble" (town square),
## &"rock" (bare stone). Vertex colour (if the mesh has it and the
## `use_vertex_color` uniform is 1): R paints the patch layer (paths), G paints
## rock. Textures: assets/textures/terrain/<kind>_{albedo,normal,rough}.jpg
## (Poly Haven, CC0). A missing texture falls back to tinted procedural noise.

const TEX_DIR: String = "res://assets/textures/terrain/"

## kind -> [base layer, patch layer, slope layer, base tiling (m per repeat), patch amount]
const KINDS: Dictionary = {
	&"grass": [&"grass", &"dirt", &"rock", 6.0, 0.32],
	&"dirt": [&"dirt", &"grass", &"rock", 5.0, 0.22],
	&"forest": [&"forest", &"grass", &"rock", 5.0, 0.35],
	&"cobble": [&"cobble", &"dirt", &"rock", 3.0, 0.18],
	&"rock": [&"rock", &"dirt", &"rock", 8.0, 0.2],
}

const FALLBACK_TINT: Dictionary = {
	&"grass": Color(0.33, 0.37, 0.2), &"dirt": Color(0.3, 0.24, 0.18),
	&"rock": Color(0.42, 0.4, 0.37), &"forest": Color(0.26, 0.22, 0.14),
	&"cobble": Color(0.45, 0.43, 0.4),
}

const SHADER_CODE: String = """
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D a_alb : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D a_nrm : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D a_rgh : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D b_alb : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D b_nrm : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D b_rgh : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D c_alb : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D c_nrm : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D c_rgh : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 a_tint = vec3(1.0);
uniform vec3 b_tint = vec3(1.0);
uniform vec3 c_tint = vec3(1.0);
uniform float a_tile = 6.0;
uniform float b_tile = 5.0;
uniform float c_tile = 9.0;
uniform float patch_amount = 0.3;
uniform float patch_scale = 0.045;
uniform float slope_start = 0.82;
uniform float slope_end = 0.62;
uniform float macro_strength = 0.18;
uniform float normal_strength = 1.0;
uniform float use_vertex_color = 0.0;

varying vec3 wpos;
varying vec3 wnrm;
varying vec4 vcol;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}
float fbm(vec2 p) {
	float v = 0.0; float a = 0.5;
	for (int i = 0; i < 4; i++) { v += a * vnoise(p); p = p * 2.03 + vec2(17.1, 9.2); a *= 0.5; }
	return v;
}
vec3 unpack_n(vec4 t) {
	// Works for both RGB and RG-compressed (Godot normal_map import) normal maps.
	vec2 xy = t.xy * 2.0 - 1.0;
	float z = sqrt(clamp(1.0 - dot(xy, xy), 0.0, 1.0));
	xy *= normal_strength;
	return normalize(vec3(xy, z));
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vcol = COLOR;
}

void fragment() {
	vec3 n = normalize(wnrm);
	// Top-down layers (world XZ), with a rotated second sample to break tiling.
	vec2 uva = wpos.xz / a_tile;
	vec2 uva2 = mat2(vec2(0.8, -0.6), vec2(0.6, 0.8)) * wpos.xz / (a_tile * 2.7);
	float macro = fbm(wpos.xz * 0.02);
	vec3 a_col = mix(texture(a_alb, uva).rgb, texture(a_alb, uva2).rgb, 0.35) * a_tint;
	vec3 a_n = unpack_n(texture(a_nrm, uva));
	float a_r = texture(a_rgh, uva).g;
	vec2 uvb = wpos.xz / b_tile;
	vec3 b_col = texture(b_alb, uvb).rgb * b_tint;
	vec3 b_n = unpack_n(texture(b_nrm, uvb));
	float b_r = texture(b_rgh, uvb).g;
	// Patch mask from noise (+ painted vertex colour).
	float pm = fbm(wpos.xz * patch_scale + vec2(3.7, 1.3));
	float patch_w = smoothstep(1.0 - patch_amount - 0.06, 1.0 - patch_amount + 0.06, pm + 0.12);
	patch_w = clamp(patch_w + vcol.r * use_vertex_color, 0.0, 1.0);
	vec3 col = mix(a_col, b_col, patch_w);
	vec3 tn = normalize(mix(a_n, b_n, patch_w));
	float rough = mix(a_r, b_r, patch_w);
	// Top-down tangent-space normal -> world (tangent=X, bitangent=Z, normal=Y).
	vec3 n_top = normalize(vec3(tn.x, 0.0, tn.y) + n * tn.z);
	// Triplanar rock on slopes.
	vec3 bw = pow(abs(n), vec3(4.0)); bw /= (bw.x + bw.y + bw.z);
	vec3 cx = texture(c_alb, wpos.zy / c_tile).rgb;
	vec3 cy = texture(c_alb, wpos.xz / c_tile).rgb;
	vec3 cz = texture(c_alb, wpos.xy / c_tile).rgb;
	vec3 c_col = (cx * bw.x + cy * bw.y + cz * bw.z) * c_tint;
	float c_r = texture(c_rgh, wpos.zy / c_tile).g * bw.x + texture(c_rgh, wpos.xz / c_tile).g * bw.y + texture(c_rgh, wpos.xy / c_tile).g * bw.z;
	vec3 nx = unpack_n(texture(c_nrm, wpos.zy / c_tile));
	vec3 ny = unpack_n(texture(c_nrm, wpos.xz / c_tile));
	vec3 nz = unpack_n(texture(c_nrm, wpos.xy / c_tile));
	vec3 n_c = normalize(vec3(0.0, nx.y, nx.x) * bw.x + vec3(ny.x, 0.0, ny.y) * bw.y + vec3(nz.x, nz.y, 0.0) * bw.z + n);
	float slope_w = 1.0 - smoothstep(slope_end, slope_start, n.y);
	slope_w = clamp(slope_w + vcol.g * use_vertex_color, 0.0, 1.0);
	col = mix(col, c_col, slope_w);
	vec3 nw = normalize(mix(n_top, n_c, slope_w));
	rough = mix(rough, c_r, slope_w);
	col *= 1.0 + (macro - 0.5) * 2.0 * macro_strength;
	ALBEDO = col;
	ROUGHNESS = clamp(rough, 0.35, 1.0);
	SPECULAR = 0.35;
	NORMAL = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);
}
"""

static var _shader: Shader
static var _tex_cache: Dictionary = {}

static func make(kind: StringName) -> ShaderMaterial:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = SHADER_CODE
	var spec: Array = KINDS.get(kind, KINDS[&"grass"])
	var m := ShaderMaterial.new()
	m.shader = _shader
	var layers: Array[String] = ["a", "b", "c"]
	for i: int in 3:
		var layer: StringName = spec[i]
		var p: String = layers[i]
		var alb: Texture2D = _tex(layer, "albedo")
		if alb == null:
			m.set_shader_parameter(p + "_alb", _fallback_noise())
			var t: Color = FALLBACK_TINT.get(layer, Color(0.4, 0.4, 0.4))
			m.set_shader_parameter(p + "_tint", Vector3(t.r, t.g, t.b) * 2.0)
		else:
			m.set_shader_parameter(p + "_alb", alb)
		var nrm: Texture2D = _tex(layer, "normal")
		if nrm != null:
			m.set_shader_parameter(p + "_nrm", nrm)
		var rgh: Texture2D = _tex(layer, "rough")
		if rgh != null:
			m.set_shader_parameter(p + "_rgh", rgh)
	m.set_shader_parameter("a_tile", float(spec[3]))
	m.set_shader_parameter("patch_amount", float(spec[4]))
	return m

static func _tex(layer: StringName, map: String) -> Texture2D:
	var path: String = TEX_DIR + "%s_%s.jpg" % [layer, map]
	if _tex_cache.has(path):
		return _tex_cache[path] as Texture2D
	var t: Texture2D = null
	if ResourceLoader.exists(path):
		t = load(path) as Texture2D
	_tex_cache[path] = t
	return t

static func _fallback_noise() -> Texture2D:
	var key: String = "__noise"
	if _tex_cache.has(key):
		return _tex_cache[key] as Texture2D
	var nt := NoiseTexture2D.new()
	nt.width = 256
	nt.height = 256
	nt.seamless = true
	nt.generate_mipmaps = true
	var fn := FastNoiseLite.new()
	fn.frequency = 0.05
	fn.fractal_octaves = 4
	nt.noise = fn
	_tex_cache[key] = nt
	return nt
