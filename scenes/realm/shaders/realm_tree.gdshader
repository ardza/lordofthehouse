shader_type spatial;
// Realm map trees. Vertex COLOR.rgb = baked shade (multiplied by the
// per-instance MultiMesh colour = foliage tint), UV.x = 1 foliage / 0 trunk.
// Sway phase comes from the tree's world position.
render_mode cull_back, depth_draw_opaque;

uniform vec3 trunk_color : source_color = vec3(0.26, 0.19, 0.13);
uniform float sway = 0.035;

varying float v_leaf;
varying vec3 v_leafcol;

void vertex() {
	v_leaf = UV.x;
	v_leafcol = COLOR.rgb;
	vec3 org = MODEL_MATRIX[3].xyz;
	float ph = fract(sin(dot(org.xz, vec2(12.9898, 78.233))) * 43758.5453) * 6.2831;
	float k = v_leaf * max(VERTEX.y - 0.6, 0.0);
	VERTEX.x += sin(TIME * 1.3 + ph) * sway * k;
	VERTEX.z += cos(TIME * 1.1 + ph * 1.3) * sway * 0.6 * k;
}

void fragment() {
	ALBEDO = mix(trunk_color, v_leafcol, v_leaf);
	ROUGHNESS = 0.92;
	SPECULAR = 0.15;
	// a touch of light through the leaves
	BACKLIGHT = v_leafcol * 0.25 * v_leaf;
}
