shader_type spatial;
// Billboard loyalty meter under a province label.
render_mode unshaded, blend_mix, cull_disabled, depth_test_disabled, shadows_disabled;

uniform float fill : hint_range(0.0, 1.0) = 0.5;
uniform vec4 fill_color : source_color = vec4(0.85, 0.7, 0.3, 1.0);
uniform vec4 rival_color : source_color = vec4(0.6, 0.15, 0.15, 1.0);
uniform float rival_fill : hint_range(0.0, 1.0) = 0.0;
uniform float lift = 0.0;        // screen-up offset (world units, billboard space)
uniform float size_scale = 1.0;

void vertex() {
	VERTEX = VERTEX * size_scale + vec3(0.0, lift, 0.0);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
}

void fragment() {
	vec2 uv = UV;
	float border = step(uv.x, 0.02) + step(0.98, uv.x) + step(uv.y, 0.12) + step(0.88, uv.y);
	vec3 c = vec3(0.06, 0.05, 0.04);
	if (uv.x < fill) {
		c = fill_color.rgb * (0.85 + 0.3 * (1.0 - uv.y));
	}
	if (rival_fill > 0.0 && uv.x > 1.0 - rival_fill) {
		c = mix(c, rival_color.rgb, 0.85);
	}
	c = mix(c, vec3(0.0), clamp(border, 0.0, 1.0));
	ALBEDO = c;
	ALPHA = 0.92;
}
