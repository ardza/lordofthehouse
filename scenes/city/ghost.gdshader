shader_type spatial;
render_mode blend_mix, unshaded, cull_back, depth_draw_never;
// Translucent placement ghost: fresnel rim + soft fill + scan line shimmer.
uniform vec3 tint : source_color = vec3(0.45, 0.95, 0.55);

varying vec3 wpos;
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.2);
	float scan = 0.5 + 0.5 * sin(wpos.y * 9.0 - TIME * 4.0);
	float a = 0.16 + fres * 0.55 + scan * 0.06;
	ALBEDO = tint;
	ALPHA = clamp(a, 0.0, 1.0);
}
