shader_type spatial;
// Procedural flagstones / ashlar for the throne hall. axis: 0 floor (xz), 1 wall facing z (xy), 2 wall facing x (zy)
uniform vec3 stone_a : source_color = vec3(0.40, 0.36, 0.32);
uniform vec3 stone_b : source_color = vec3(0.27, 0.25, 0.23);
uniform vec3 grout : source_color = vec3(0.07, 0.06, 0.05);
uniform vec2 tile = vec2(1.1, 0.9);
uniform int axis = 0;
uniform float wear = 0.35;
varying vec3 wpos;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 q = axis == 0 ? wpos.xz : (axis == 1 ? wpos.xy : wpos.zy);
	vec2 p = q / tile;
	p.x += step(1.0, mod(floor(p.y), 2.0)) * 0.5;
	vec2 cell = floor(p);
	vec2 f = fract(p);
	float edge = min(min(f.x, 1.0 - f.x), min(f.y, 1.0 - f.y));
	float g = smoothstep(0.012, 0.045, edge);
	float h = hash(cell);
	float n = noise(q * 3.0) * 0.55 + noise(q * 11.0) * 0.3 + noise(q * 37.0) * 0.15;
	vec3 c = mix(stone_a, stone_b, h) * (0.72 + 0.5 * n);
	c = mix(c, c * 0.6, wear * smoothstep(0.5, 0.9, noise(q * 0.7 + 3.0)));
	ALBEDO = mix(grout, c, g);
	ROUGHNESS = mix(1.0, 0.62 + 0.25 * n, g);
	SPECULAR = 0.3;
}
