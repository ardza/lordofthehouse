shader_type spatial;
// Flat loyalty ring around a seat: filled arc = loyalty (0..1), clockwise
// from north. Also used (fill = 1) for the selection cursor.
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;

uniform float fill : hint_range(0.0, 1.0) = 0.5;
uniform vec4 fill_color : source_color = vec4(0.9, 0.75, 0.35, 1.0);
uniform vec4 back_color : source_color = vec4(0.05, 0.04, 0.03, 0.55);
uniform float inner = 0.78;
uniform float outer = 0.95;
uniform float brightness = 1.6;
uniform float spin = 0.0;
uniform float dashes = 0.0;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float aa = fwidth(r) * 1.5;
	float band = smoothstep(inner - aa, inner, r) * (1.0 - smoothstep(outer, outer + aa, r));
	if (band <= 0.001) {
		discard;
	}
	float ang = atan(p.x, -p.y) / 6.2831853 + 0.5 + spin * TIME;
	ang = fract(ang);
	float on = step(ang, fill);
	if (dashes > 0.0) {
		on *= step(0.35, fract(ang * dashes));
	}
	vec4 c = mix(back_color, vec4(fill_color.rgb * brightness, fill_color.a), on);
	ALBEDO = c.rgb;
	ALPHA = c.a * band;
}
