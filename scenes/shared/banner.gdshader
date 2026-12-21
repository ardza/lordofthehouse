// Heraldic cloth banner: wind sway in the vertex stage (pinned along the top
// edge, amplitude growing toward the free end), woven-wool shading, a trim
// border, a swallowtail cut and a procedural heraldic charge (or an emblem
// texture). Per-banner colours and emblem are instance uniforms so every
// banner shares one material.
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;

instance uniform vec4 primary : source_color = vec4(0.42, 0.07, 0.06, 1.0);
instance uniform vec4 secondary : source_color = vec4(0.78, 0.6, 0.24, 1.0);
instance uniform int emblem = 0;
instance uniform float phase = 0.0;
instance uniform float wind = 1.0;

uniform sampler2D emblem_tex : source_color, filter_linear_mipmap, hint_default_transparent;
uniform bool use_emblem_tex = false;
uniform float swallowtail = 0.16;   // depth of the V cut at the bottom (0 = straight)
uniform float aspect = 0.62;        // width / height, keeps the charge round

varying float v_hang;

float wave(vec2 uv, float t) {
	float a = sin(t * 1.9 + uv.y * 5.5 + uv.x * 1.7 + phase);
	float b = sin(t * 3.1 + uv.y * 9.0 - uv.x * 3.3 + phase * 1.7) * 0.45;
	float c = sin(t * 0.7 + phase * 0.3) * 0.6;
	return (a + b + c);
}

void vertex() {
	// UV.y = 0 at the top (pinned), 1 at the bottom.
	float hang = UV.y;
	v_hang = hang;
	float t = TIME;
	float amp = 0.09 * wind * hang * (0.4 + 0.6 * hang);
	float w = wave(UV, t);
	VERTEX.z += w * amp;
	VERTEX.x += sin(t * 1.3 + UV.y * 3.0 + phase) * 0.025 * wind * hang * hang;
	// Analytic-ish normal from the displacement gradient.
	float e = 0.02;
	float dzdy = (wave(UV + vec2(0.0, e), t) - w) / e * amp;
	float dzdx = (wave(UV + vec2(e, 0.0), t) - w) / e * amp;
	NORMAL = normalize(vec3(-dzdx * 0.6, dzdy * 0.6, 1.0));
}

// ---- heraldic charges (signed distance, p in [-1,1] charge space, y up) ----
float sd_box(vec2 p, vec2 b) { vec2 d = abs(p) - b; return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0); }
float sd_circle(vec2 p, float r) { return length(p) - r; }
float sd_seg(vec2 p, vec2 a, vec2 b, float r) {
	vec2 pa = p - a, ba = b - a;
	float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
	return length(pa - ba * h) - r;
}
float sd_star(vec2 p, float r, int n, float m) {
	float an = 3.14159265 / float(n);
	float en = 3.14159265 / m;
	vec2 acs = vec2(cos(an), sin(an));
	vec2 ecs = vec2(cos(en), sin(en));
	float bn = mod(atan(p.x, p.y), 2.0 * an) - an;
	p = length(p) * vec2(cos(bn), abs(sin(bn)));
	p -= r * acs;
	p += ecs * clamp(-dot(p, ecs), 0.0, r * acs.y / ecs.y);
	return length(p) * sign(p.x);
}

float charge(int id, vec2 p) {
	if (id == 0) { // cross
		return min(sd_box(p, vec2(0.16, 0.85)), sd_box(p + vec2(0.0, -0.18), vec2(0.62, 0.16)));
	} else if (id == 1) { // saltire
		return min(sd_seg(p, vec2(-0.65, -0.75), vec2(0.65, 0.75), 0.13), sd_seg(p, vec2(0.65, -0.75), vec2(-0.65, 0.75), 0.13));
	} else if (id == 2) { // chevron
		return min(sd_seg(p, vec2(-0.7, -0.45), vec2(0.0, 0.35), 0.15), sd_seg(p, vec2(0.7, -0.45), vec2(0.0, 0.35), 0.15));
	} else if (id == 3) { // star (mullet)
		return sd_star(p, 0.7, 5, 2.6);
	} else if (id == 4) { // sun in splendour
		float rays = sd_star(p, 0.82, 12, 4.0);
		return min(sd_circle(p, 0.36), rays);
	} else if (id == 5) { // crescent
		return max(sd_circle(p, 0.62), -sd_circle(p - vec2(0.0, 0.26), 0.52));
	} else if (id == 6) { // tower
		float body = sd_box(p + vec2(0.0, 0.2), vec2(0.34, 0.5));
		float top = sd_box(p - vec2(0.0, 0.36), vec2(0.46, 0.1));
		float crenel = max(sd_box(vec2(mod(p.x + 0.46, 0.3) - 0.15, p.y - 0.52), vec2(0.075, 0.08)), abs(p.x) - 0.46);
		float door = sd_box(p + vec2(0.0, 0.5), vec2(0.11, 0.2));
		return max(min(min(body, top), crenel), -door);
	} else if (id == 7) { // crown
		float band = sd_box(p + vec2(0.0, 0.35), vec2(0.6, 0.14));
		float pts = min(min(sd_seg(p, vec2(-0.55, -0.3), vec2(-0.6, 0.35), 0.09),
			sd_seg(p, vec2(0.55, -0.3), vec2(0.6, 0.35), 0.09)), sd_seg(p, vec2(0.0, -0.3), vec2(0.0, 0.5), 0.1));
		float gems = min(min(sd_circle(p - vec2(-0.6, 0.42), 0.11), sd_circle(p - vec2(0.6, 0.42), 0.11)), sd_circle(p - vec2(0.0, 0.58), 0.12));
		return min(min(band, pts), gems);
	} else if (id == 8) { // sword, point down
		float blade = sd_seg(p, vec2(0.0, 0.35), vec2(0.0, -0.78), 0.09);
		float guard = sd_box(p - vec2(0.0, 0.38), vec2(0.36, 0.06));
		float grip = sd_box(p - vec2(0.0, 0.58), vec2(0.05, 0.16));
		float pommel = sd_circle(p - vec2(0.0, 0.78), 0.09);
		return min(min(blade, guard), min(grip, pommel));
	} else if (id == 9) { // key
		float bow = abs(sd_circle(p - vec2(0.0, 0.45), 0.24)) - 0.08;
		float shaft = sd_box(p + vec2(0.0, 0.2), vec2(0.07, 0.5));
		float bit = sd_box(p + vec2(-0.14, 0.58), vec2(0.14, 0.07));
		float bit2 = sd_box(p + vec2(-0.12, 0.38), vec2(0.12, 0.06));
		return min(min(bow, shaft), min(bit, bit2));
	} else if (id == 10) { // tree
		float trunk = sd_box(p + vec2(0.0, 0.45), vec2(0.09, 0.35));
		float crown = min(min(sd_circle(p - vec2(0.0, 0.25), 0.42), sd_circle(p - vec2(-0.33, 0.0), 0.3)), sd_circle(p - vec2(0.33, 0.0), 0.3));
		return min(trunk, crown);
	} else if (id == 11) { // bend (diagonal band)
		return abs(dot(p, normalize(vec2(1.0, 1.0)))) - 0.2;
	} else if (id == 12) { // tri-lozenge (three diamonds)
		vec2 q = vec2(abs(p.x), p.y);
		float d1 = (abs(p.x) + abs(p.y - 0.4)) - 0.3;
		float d2 = (abs(q.x - 0.32) + abs(q.y + 0.18)) - 0.3;
		return min(d1, d2);
	} else if (id == 13) { // axe
		float haft = sd_seg(p, vec2(-0.05, -0.85), vec2(0.0, 0.8), 0.065);
		float head = max(sd_circle(p - vec2(0.05, 0.4), 0.55), -sd_circle(p - vec2(0.95, 0.4), 0.5));
		head = max(head, 0.02 - p.x);
		return min(haft, head);
	}
	return 1.0; // plain field
}

void fragment() {
	vec2 uv = UV;
	// Swallowtail cut along the bottom edge.
	float cut = 1.0 - swallowtail * (1.0 - abs(uv.x - 0.5) * 2.0);
	if (uv.y > cut) {
		discard;
	}
	// Woven wool: fine cross-hatch plus slow mottling.
	vec2 wv = uv * vec2(140.0 * aspect, 140.0);
	float weave = 0.5 + 0.5 * sin(wv.x * 3.14159) * sin(wv.y * 3.14159);
	float mottle = fract(sin(dot(floor(uv * vec2(18.0, 30.0)), vec2(12.9898, 78.233))) * 43758.5453);
	vec3 base = primary.rgb * (0.9 + 0.08 * weave + 0.06 * (mottle - 0.5));
	// Border trim.
	float bx = min(uv.x, 1.0 - uv.x) * aspect;
	float by = min(uv.y, cut - uv.y);
	float border = 1.0 - smoothstep(0.035, 0.04, min(bx, by));
	vec3 col = mix(base, secondary.rgb * (0.92 + 0.06 * weave), border);
	// Charge centred in the upper-middle of the field.
	vec2 p = (uv - vec2(0.5, 0.4)) * vec2(aspect, -1.0) / 0.3;
	if (use_emblem_tex) {
		vec2 tuv = clamp((uv - vec2(0.5, 0.4)) * vec2(aspect, 1.0) / 0.62 + 0.5, 0.0, 1.0);
		vec4 e = texture(emblem_tex, tuv);
		col = mix(col, e.rgb * secondary.rgb * 1.1, e.a);
	} else {
		float d = charge(emblem, p);
		float aa = fwidth(d) * 1.2;
		float fill = 1.0 - smoothstep(-aa, aa, d);
		// A thin dark outline keeps the charge legible at distance.
		float line = 1.0 - smoothstep(-aa, aa, d - 0.05);
		col = mix(col, col * 0.45, line * (1.0 - fill));
		col = mix(col, secondary.rgb * (0.95 + 0.05 * weave), fill);
	}
	// Soft fold shading from the hang depth.
	col *= 0.86 + 0.14 * (1.0 - v_hang * 0.5);
	ALBEDO = col;
	ROUGHNESS = 0.88;
	SPECULAR = 0.25;
	BACKLIGHT = col * 0.35;
}
