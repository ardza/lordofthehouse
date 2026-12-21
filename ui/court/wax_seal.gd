class_name WaxSeal
extends Control
## A pressed wax seal in the sender's colours, with their emblem stamped in.

var wax: Color = Color(0.55, 0.08, 0.08)
var emblem: String = ""
var stamp: Color = Color(0.9, 0.8, 0.55)
var _seed: int = 0

func _init(seal: Dictionary = {}, px: float = 84.0, seed_text: String = "") -> void:
	wax = UiStyle.col(seal, "primary", wax)
	stamp = UiStyle.col(seal, "secondary", stamp)
	emblem = UiStyle.s(seal, "emblem")
	_seed = hash(seed_text)
	custom_minimum_size = Vector2(px, px)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if emblem != "":
		var sb := SigilBadge.new()
		sb.emblem = emblem
		sb.primary = wax.darkened(0.25)
		sb.secondary = stamp
		sb.custom_minimum_size = Vector2(px * 0.44, px * 0.5)
		sb.size = sb.custom_minimum_size
		sb.position = (Vector2(px, px) - sb.size) * 0.5
		add_child(sb)

func _draw() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = _seed
	var c: Vector2 = size * 0.5
	var r: float = minf(size.x, size.y) * 0.46
	var pts := PackedVector2Array()
	for i: int in 28:
		var a: float = TAU * float(i) / 28.0
		pts.append(c + Vector2(cos(a), sin(a)) * r * (0.9 + 0.12 * rng.randf()))
	draw_colored_polygon(pts, Color(0, 0, 0, 0.35))
	var inner := PackedVector2Array()
	for p: Vector2 in pts:
		inner.append(p - Vector2(1.5, 2.5))
	draw_colored_polygon(inner, wax)
	draw_circle(c, r * 0.68, wax.darkened(0.18))
	draw_arc(c, r * 0.68, 0.0, TAU, 40, wax.lightened(0.25), 2.0, true)
	draw_arc(c + Vector2(-r * 0.15, -r * 0.2), r * 0.5, PI * 1.05, PI * 1.45, 12, Color(1, 1, 1, 0.25), 3.0, true)
	if emblem == "":
		var font: Font = UiStyle.FONT_HEAD
		var fs: int = int(r * 0.7)
		var w: float = font.get_string_size("R", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		draw_string(font, c + Vector2(-w * 0.5, fs * 0.35), "R", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, wax.lightened(0.35))
