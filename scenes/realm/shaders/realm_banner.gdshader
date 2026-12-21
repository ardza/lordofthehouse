shader_type spatial;
// Cloth banner: wind sway in the vertex stage, two-tone heraldic field with a
// swallowtail cut in the fragment stage. UV.x = 0 at the pole.
render_mode cull_disabled, depth_draw_opaque;

uniform vec3 primary : source_color = vec3(0.2, 0.3, 0.6);
uniform vec3 secondary : source_color = vec3(0.9, 0.8, 0.4);
uniform float wind_strength = 0.18;
uniform float wind_speed = 3.2;
uniform float phase = 0.0;
uniform float glow = 0.0;

void vertex() {
	float k = UV.x;
	float t = TIME * wind_speed + phase;
	float sway = sin(t + k * 5.5) * 0.6 + sin(t * 1.7 + k * 9.0) * 0.25;
	VERTEX.z += sway * wind_strength * k;
	VERTEX.y -= k * k * 0.08 + abs(sway) * 0.03 * k;
	NORMAL = normalize(vec3(-cos(t + k * 5.5) * wind_strength * 1.5 * k, 0.0, 1.0));
}

void fragment() {
	// swallowtail notch at the fly end
	if (UV.x > 0.8 && abs(UV.y - 0.5) < (UV.x - 0.8) * 1.4) {
		discard;
	}
	float band = step(abs(UV.y - 0.5), 0.11);
	vec3 c = mix(primary, secondary, band);
	float shade = 0.88 + 0.12 * sin(UV.x * 16.0 + TIME * 3.0 + phase);
	ALBEDO = c * shade;
	ROUGHNESS = 0.85;
	EMISSION = c * (0.10 + glow);
}
