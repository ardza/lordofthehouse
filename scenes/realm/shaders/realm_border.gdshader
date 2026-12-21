shader_type spatial;
// Soft glowing province edge strip. UV.y runs across the strip (0 = outer).
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec4 line_color : source_color = vec4(1.0, 0.8, 0.4, 1.0);
uniform float intensity = 0.8;
uniform float pulse = 0.0;

void fragment() {
	float edge = 1.0 - abs(UV.y * 2.0 - 1.0);
	float core = smoothstep(0.0, 1.0, edge);
	float p = 1.0 + pulse * 0.6 * sin(TIME * 3.0);
	ALBEDO = line_color.rgb * intensity * p * core;
	ALPHA = core * line_color.a;
}
