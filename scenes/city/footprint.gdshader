shader_type spatial;
render_mode blend_mix, unshaded, cull_disabled, depth_draw_never, shadows_disabled;
// Footprint / selection rectangle on the ground: bright border, faint fill, grid.
uniform vec3 color : source_color = vec3(0.45, 0.95, 0.55);
uniform vec2 size = vec2(4.0, 4.0);
uniform float grid = 2.0;
uniform float show_grid = 1.0;
void fragment() {
	vec2 p = UV * size;
	vec2 edge = min(p, size - p);
	float e = min(edge.x, edge.y);
	float border = 1.0 - smoothstep(0.08, 0.22, e);
	vec2 g = abs(fract(p / grid + 0.5) - 0.5) * grid;
	float gl = (1.0 - smoothstep(0.02, 0.07, min(g.x, g.y))) * show_grid;
	float a = border * 0.9 + 0.08 + gl * 0.18;
	ALBEDO = color;
	ALPHA = clamp(a, 0.0, 1.0);
}
