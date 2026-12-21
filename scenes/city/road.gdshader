shader_type spatial;
// Town streets as soft-edged ribbons laid over the terrain. Vertex COLOR:
// r = wear 0..1 (dirt -> gravel at 0.35 -> cobble at 0.7), g = coverage
// (0 at the ragged edge, 1 inside), b = 0..1 across the lane (wheel ruts).
// Textures are sampled in world space so ribbons that overlap at a junction
// line up seamlessly. Vertices are pulled a few cm toward the camera so the
// ribbon never z-fights with the ground.
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_burley, specular_schlick_ggx, skip_vertex_transform;

uniform sampler2D dirt_alb : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_nrm : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_alb : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_nrm : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D cobble_alb : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D cobble_nrm : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D cobble_rgh : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 dirt_tint : source_color = vec3(0.78, 0.70, 0.60);
uniform vec3 gravel_tint : source_color = vec3(0.80, 0.77, 0.72);
uniform vec3 cobble_tint : source_color = vec3(0.82, 0.79, 0.74);
uniform float lift = 0.05;
uniform vec4 preview_tint = vec4(0.0);   // a > 0: build-mode preview
uniform float opacity = 1.0;

varying vec3 wpos;
varying vec4 vcol;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}
float fbm(vec2 p) {
	float v = 0.0; float a = 0.5;
	for (int i = 0; i < 4; i++) { v += a * vnoise(p); p = p * 2.07 + vec2(13.1, 7.3); a *= 0.5; }
	return v;
}
vec3 unpack_n(vec4 t) {
	vec2 xy = t.xy * 2.0 - 1.0;
	return normalize(vec3(xy, sqrt(clamp(1.0 - dot(xy, xy), 0.0, 1.0))));
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vcol = COLOR;
	VERTEX = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX += normalize(-VERTEX) * lift;
	NORMAL = normalize((MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	float wear = vcol.r;
	float n1 = fbm(wpos.xz * 0.55);
	float n2 = fbm(wpos.xz * 2.3 + 5.0);
	// Bands with a noisy hand-over so a lane firms up patchily.
	float gravel_w = smoothstep(0.28, 0.42, wear + (n1 - 0.5) * 0.18);
	float cobble_w = smoothstep(0.64, 0.76, wear + (n1 - 0.5) * 0.14);
	vec2 uvd = wpos.xz / 3.2;
	vec3 dirt = texture(dirt_alb, uvd).rgb * dirt_tint;
	// Wheel ruts and a trodden crown in dirt and gravel lanes.
	float across = vcol.b;
	float rut = exp(-pow((abs(across - 0.5) - 0.2) * 14.0, 2.0));
	dirt *= 1.0 - rut * 0.16 * (1.0 - cobble_w);
	vec3 gravel = mix(dirt, texture(rock_alb, wpos.xz / 1.1).rgb * gravel_tint, 0.55 + n2 * 0.2);
	vec3 cob = texture(cobble_alb, wpos.xz / 2.2).rgb * cobble_tint;
	vec3 col = mix(mix(dirt, gravel, gravel_w), cob, cobble_w);
	vec3 tn = normalize(mix(mix(unpack_n(texture(dirt_nrm, uvd)), unpack_n(texture(rock_nrm, wpos.xz / 1.1)), gravel_w * 0.7), unpack_n(texture(cobble_nrm, wpos.xz / 2.2)), cobble_w));
	float rough = mix(0.95, texture(cobble_rgh, wpos.xz / 2.2).g, cobble_w);
	// Coverage: ragged earthen edges, crisper kerbs on cobble.
	float edge = vcol.g;
	float rag = mix(0.55, 0.22, cobble_w);
	float a = smoothstep(0.08, 0.55, edge + (n2 - 0.5) * rag + (n1 - 0.5) * rag * 0.6);
	// Grass creeping into the verge of a dirt lane.
	col *= mix(0.86, 1.0, smoothstep(0.2, 0.8, edge));
	if (preview_tint.a > 0.0) {
		// Build preview: a glowing rim round the lane-to-be, gently pulsing.
		float rim = 1.0 - smoothstep(0.3, 0.75, edge);
		float pulse = 0.75 + 0.25 * sin(TIME * 3.0);
		col = mix(col, preview_tint.rgb, preview_tint.a);
		EMISSION = preview_tint.rgb * (0.3 + rim * 1.1) * pulse;
		a = max(a, smoothstep(0.02, 0.3, edge) * 0.9);
	}
	ALBEDO = col;
	ROUGHNESS = rough;
	SPECULAR = 0.3;
	// Tangent-space (x east, y north) -> view space.
	vec3 wn = normalize(vec3(tn.x, tn.z, tn.y));
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	ALPHA = a * opacity;
}
