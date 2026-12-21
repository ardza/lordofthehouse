shader_type canvas_item;
// Dark translucent backdrop with a soft vignette, drawn over the 3D scene.
uniform float dim : hint_range(0.0, 1.0) = 0.5;
uniform float edge : hint_range(0.0, 1.0) = 0.88;
uniform vec3 tint : source_color = vec3(0.03, 0.02, 0.015);

void fragment() {
	vec2 uv = UV - 0.5;
	float d = length(uv * vec2(1.0, 0.8)) * 1.55;
	float a = mix(dim, edge, smoothstep(0.25, 1.0, d));
	COLOR = vec4(tint, a);
}
