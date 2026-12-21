class_name MenuBackdrop
extends Control
## Full-screen atmospheric background for the menus: shader fog/glow, a dark
## castle skyline and slowly rising embers. Runs while the tree is paused.

const BG: Shader = preload("res://ui/shaders/menu_bg.gdshader")

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg := ColorRect.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	mat.shader = BG
	bg.material = mat
	add_child(bg)
	var sky := Skyline.new()
	sky.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(sky)
	var em := CPUParticles2D.new()
	em.amount = 70
	em.lifetime = 9.0
	em.preprocess = 9.0
	em.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	em.emission_rect_extents = Vector2(1100, 20)
	em.direction = Vector2(0.15, -1.0)
	em.spread = 18.0
	em.gravity = Vector2(6, -4)
	em.initial_velocity_min = 22.0
	em.initial_velocity_max = 60.0
	em.scale_amount_min = 0.25
	em.scale_amount_max = 0.8
	em.texture = _ember_texture()
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1.0, 0.62, 0.22, 0.0))
	ramp.set_color(1, Color(1.0, 0.35, 0.10, 0.0))
	ramp.add_point(0.15, Color(1.0, 0.70, 0.30, 0.9))
	ramp.add_point(0.7, Color(1.0, 0.45, 0.12, 0.5))
	em.color_ramp = ramp
	em.name = "Embers"
	add_child(em)
	resized.connect(_place.bind(em))
	_place(em)

func _place(em: CPUParticles2D) -> void:
	em.position = Vector2(size.x * 0.5, size.y + 20)
	em.emission_rect_extents = Vector2(size.x * 0.55, 20)

func _ember_texture() -> Texture2D:
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(0.5, 0.0)
	t.width = 24
	t.height = 24
	return t


## Distant castle and hills, nearly black against the fog.
class Skyline extends Control:
	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _ready() -> void:
		resized.connect(queue_redraw)

	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y
		# far hills
		var hills := PackedVector2Array([Vector2(0, h)])
		for i: int in 97:
			var x: float = w * float(i) / 96.0
			var y: float = h * (0.80 + 0.03 * sin(float(i) * 0.11 + 1.3) + 0.015 * sin(float(i) * 0.29) + 0.006 * sin(float(i) * 0.9))
			hills.append(Vector2(x, y))
		hills.append(Vector2(w, h))
		draw_colored_polygon(hills, Color(0.045, 0.035, 0.04))
		# castle on the right third
		var base_y: float = h * 0.80
		var cx: float = w * 0.72
		var u: float = h / 1080.0 * 0.72
		_ground = h
		var c := Color(0.022, 0.018, 0.022)
		_block(cx - 260 * u, base_y, 520 * u, 90 * u, c, true)          # curtain wall
		_block(cx - 300 * u, base_y, 80 * u, 190 * u, c, true)          # left tower
		_block(cx + 220 * u, base_y, 80 * u, 170 * u, c, true)          # right tower
		_block(cx - 90 * u, base_y, 180 * u, 240 * u, c, true)          # keep
		_block(cx - 30 * u, base_y - 240 * u, 60 * u, 90 * u, c, true)  # keep turret
		draw_line(Vector2(cx, base_y - 330 * u), Vector2(cx, base_y - 400 * u), c, 4 * u)
		draw_colored_polygon(PackedVector2Array([Vector2(cx, base_y - 400 * u), Vector2(cx + 46 * u, base_y - 388 * u), Vector2(cx, base_y - 374 * u)]), c)
		# a few warm windows
		var win := Color(1.0, 0.62, 0.25, 0.75)
		for p: Vector2 in [Vector2(-12, -180), Vector2(22, -130), Vector2(-262, -140), Vector2(250, -110)]:
			draw_rect(Rect2(cx + p.x * u, base_y + p.y * u, 9 * u, 16 * u), win)
		# near ground
		var near := PackedVector2Array([Vector2(0, h)])
		for i: int in 65:
			var x2: float = w * float(i) / 64.0
			near.append(Vector2(x2, h * (0.91 + 0.018 * sin(float(i) * 0.23 + 0.5) + 0.006 * sin(float(i) * 0.71))))
		near.append(Vector2(w, h))
		draw_colored_polygon(near, Color(0.015, 0.012, 0.015))

	var _ground: float = 0.0

	func _block(x: float, base_y: float, bw: float, bh: float, c: Color, crenel: bool) -> void:
		draw_rect(Rect2(x, base_y - bh, bw, bh + maxf(2.0, _ground - base_y)), c)
		if crenel:
			var m: float = bw / 7.0
			for i: int in 4:
				draw_rect(Rect2(x + m * float(i) * 2.0, base_y - bh - m * 0.8, m, m * 0.8 + 1), c)
