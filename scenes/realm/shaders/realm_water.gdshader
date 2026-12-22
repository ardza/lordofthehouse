shader_type spatial;
// Sea / river surface: dark, slightly transparent, wind ripples, fresnel sky
// tint and soft sun glints. flow > 0 scrolls ripples along UV.x (rivers).
render_mode blend_mix, cull_back, depth_draw_always, specular_schlick_ggx;

uniform vec3 deep : source_color = vec3(0.035, 0.085, 0.10);
uniform vec3 shallow : source_color = vec3(0.10, 0.20, 0.21);
uniform vec3 sky : source_color = vec3(0.45, 0.48, 0.50);
uniform float alpha = 0.86;
uniform float flow = 0.0;

varying vec3 v_world;

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float wave(vec2 p, float t) {
	return sin(p.x * 1.7 + t * 0.9) * 0.45 + sin(p.y * 2.3 - t * 0.7 + p.x * 0.6) * 0.35
		+ sin((p.x - p.y) * 4.9 + t * 1.6) * 0.12 + sin((p.x + p.y * 0.3) * 9.0 - t * 2.3) * 0.06;
}

void fragment() {
	vec2 p = v_world.xz * 0.6;
	if (flow > 0.0) {
		p = vec2(UV.x * 6.0 - TIME * flow, UV.y * 2.0);
	}
	float t = TIME;
	float e = 0.06;
	float h = wave(p, t);
	float hx = wave(p + vec2(e, 0.0), t);
	float hz = wave(p + vec2(0.0, e), t);
	// Ripples fade out with distance: from the overview they only alias into
	// bright stripes and glare (Forward+ reflects the sky off every one).
	float dist = length(CAMERA_POSITION_WORLD - v_world);
	float near = 1.0 - smoothstep(25.0, 140.0, dist);
	float amp = 0.05 * (0.15 + 0.85 * near);
	vec3 nw = normalize(vec3(-(hx - h) / e * amp, 1.0, -(hz - h) / e * amp));
	NORMAL = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	vec3 c = mix(deep, shallow, 0.3 + 0.15 * h * near);
	c = mix(c, sky, fres * 0.4);
	ALBEDO = c;
	ROUGHNESS = mix(0.42, 0.22, near);
	SPECULAR = mix(0.25, 0.4, near);
	ALPHA = mix(alpha, 1.0, fres);
}
