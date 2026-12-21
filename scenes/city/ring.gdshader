shader_type spatial;
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, shadows_disabled;
// Buildable boundary: soft glowing band draped on the terrain.
uniform vec3 color : source_color = vec3(1.0, 0.78, 0.38);
uniform float strength = 0.35;
void fragment() {
	float across = 1.0 - abs(UV.y * 2.0 - 1.0);
	float core = smoothstep(0.0, 1.0, across);
	float dash = 0.75 + 0.25 * sin(UV.x * 220.0 - TIME * 1.5);
	ALBEDO = color * core * core * strength * dash;
}
