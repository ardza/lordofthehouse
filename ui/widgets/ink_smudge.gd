class_name InkSmudge
extends PanelContainer
## A deliberately "blotted out" line for facts the player does not know:
## faded italic text over smudged ink, so hidden info reads as hidden,
## never as a missing or broken value.

var _seed: int = 0

func _init(text: String = "Unknown — your spies know nothing of this", caption: String = "") -> void:
	_seed = hash(text + caption)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_stylebox_override(&"panel", UiStyle.box(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, 8, 22, 10))
	var h := UiStyle.hbox(16)
	add_child(h)
	if caption != "":
		var c := UiStyle.label(caption, &"", UiStyle.INK_DIM, UiStyle.SIZE_SMALL)
		c.custom_minimum_size.x = 150
		h.add_child(c)
	var l := UiStyle.italic_label(text, UiStyle.INK_FAINT, UiStyle.SIZE_SMALL)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(l)

func _draw() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = _seed
	var r := Rect2(Vector2.ZERO, size)
	draw_style_box(UiStyle.box(Color(0.06, 0.045, 0.04, 0.55), Color(0.30, 0.24, 0.17, 0.5), 1, 8, 0), r)
	# Blots of spilled ink along the line.
	var n: int = maxi(6, int(size.x / 70.0))
	for i: int in n:
		var x: float = lerpf(r.position.x + 20.0, r.end.x - 20.0, (float(i) + rng.randf()) / float(n))
		var y: float = size.y * (0.35 + 0.3 * rng.randf())
		var rad: float = size.y * (0.22 + 0.22 * rng.randf())
		draw_set_transform(Vector2(x, y), rng.randf_range(-0.4, 0.4), Vector2(1.8, 0.8))
		draw_circle(Vector2.ZERO, rad, Color(0.02, 0.015, 0.01, 0.16 + 0.12 * rng.randf()))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
