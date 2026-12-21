extends SceneTree
## Generates res://ui/theme/game_theme.tres (the project-wide default theme).
## Run: godot --headless --path . -s res://ui/theme/build_theme.gd
## TV-first: 30px body, 34px buttons, gold focus ring, dark translucent panels.

const INK := Color(0.94, 0.90, 0.80)          # parchment text
const INK_DIM := Color(0.75, 0.70, 0.60)
const GOLD := Color(0.86, 0.68, 0.30)
const PANEL := Color(0.07, 0.06, 0.06, 0.88)
const PANEL_EDGE := Color(0.42, 0.32, 0.18)
const BTN := Color(0.16, 0.13, 0.11, 0.95)
const BTN_HOVER := Color(0.24, 0.19, 0.14, 0.98)
const BTN_PRESSED := Color(0.32, 0.24, 0.14, 1.0)
const BTN_DISABLED := Color(0.12, 0.11, 0.10, 0.7)

func _initialize() -> void:
	var t := Theme.new()
	var body := load("res://assets/fonts/AlegreyaSans_500Medium.ttf") as FontFile
	var bold := load("res://assets/fonts/AlegreyaSans_800ExtraBold.ttf") as FontFile
	var head := load("res://assets/fonts/Cinzel_700Bold.ttf") as FontFile
	t.default_font = body
	t.default_font_size = 30

	# Named type variations for headings
	for v: Array in [["HeadingXL", 64, head], ["Heading", 44, head], ["SubHeading", 34, bold], ["Caption", 26, body]]:
		var vn: StringName = v[0]
		t.set_type_variation(vn, &"Label")
		t.set_font(&"font", vn, v[2] as Font)
		t.set_font_size(&"font_size", vn, int(v[1]))
		t.set_color(&"font_color", vn, GOLD if vn != &"Caption" else INK_DIM)
		t.set_color(&"font_outline_color", vn, Color(0, 0, 0, 0.85))
		t.set_constant(&"outline_size", vn, 6 if int(v[1]) >= 44 else 0)

	t.set_color(&"font_color", &"Label", INK)
	t.set_color(&"font_shadow_color", &"Label", Color(0, 0, 0, 0.6))
	t.set_constant(&"shadow_offset_x", &"Label", 2)
	t.set_constant(&"shadow_offset_y", &"Label", 2)
	t.set_constant(&"line_spacing", &"Label", 4)

	t.set_color(&"default_color", &"RichTextLabel", INK)
	t.set_font(&"bold_font", &"RichTextLabel", bold)
	t.set_font_size(&"normal_font_size", &"RichTextLabel", 30)
	t.set_font_size(&"bold_font_size", &"RichTextLabel", 30)

	# Panels
	var panel := _box(PANEL, PANEL_EDGE, 2, 10, 24)
	panel.shadow_color = Color(0, 0, 0, 0.5)
	panel.shadow_size = 12
	t.set_stylebox(&"panel", &"PanelContainer", panel)
	t.set_stylebox(&"panel", &"Panel", panel)
	t.set_type_variation(&"PanelLight", &"PanelContainer")
	t.set_stylebox(&"panel", &"PanelLight", _box(Color(0.15, 0.12, 0.10, 0.92), PANEL_EDGE, 1, 8, 16))

	# Buttons (also used by OptionButton / CheckButton visual base)
	for bt: StringName in [&"Button", &"OptionButton", &"CheckButton", &"CheckBox", &"MenuButton"]:
		t.set_font(&"font", bt, bold)
		t.set_font_size(&"font_size", bt, 34)
		t.set_color(&"font_color", bt, INK)
		t.set_color(&"font_hover_color", bt, Color.WHITE)
		t.set_color(&"font_focus_color", bt, Color.WHITE)
		t.set_color(&"font_pressed_color", bt, GOLD)
		t.set_color(&"font_disabled_color", bt, Color(0.5, 0.47, 0.42))
		t.set_stylebox(&"normal", bt, _box(BTN, PANEL_EDGE, 1, 8, 18, 12))
		t.set_stylebox(&"hover", bt, _box(BTN_HOVER, GOLD, 1, 8, 18, 12))
		t.set_stylebox(&"pressed", bt, _box(BTN_PRESSED, GOLD, 2, 8, 18, 12))
		t.set_stylebox(&"disabled", bt, _box(BTN_DISABLED, Color(0.25, 0.22, 0.2), 1, 8, 18, 12))
		t.set_stylebox(&"focus", bt, _focus_ring())
		t.set_constant(&"h_separation", bt, 14)

	# Sliders: chunky for TV
	var grab := _box(GOLD, Color(1, 0.9, 0.6), 2, 14, 0)
	grab.content_margin_left = 14; grab.content_margin_right = 14
	grab.content_margin_top = 14; grab.content_margin_bottom = 14
	var track := _box(Color(0.2, 0.17, 0.14), PANEL_EDGE, 1, 6, 0)
	track.content_margin_top = 8; track.content_margin_bottom = 8
	var fill := _box(Color(0.55, 0.40, 0.18), PANEL_EDGE, 1, 6, 0)
	fill.content_margin_top = 8; fill.content_margin_bottom = 8
	t.set_stylebox(&"slider", &"HSlider", track)
	t.set_stylebox(&"grabber_area", &"HSlider", fill)
	t.set_stylebox(&"grabber_area_highlight", &"HSlider", fill)
	t.set_stylebox(&"focus", &"HSlider", _focus_ring())

	# Progress bars (resources, morale, loyalty)
	var pb_bg := _box(Color(0.12, 0.1, 0.09, 0.95), PANEL_EDGE, 1, 6, 0)
	var pb_fill := _box(GOLD, Color(0, 0, 0, 0), 0, 6, 0)
	t.set_stylebox(&"background", &"ProgressBar", pb_bg)
	t.set_stylebox(&"fill", &"ProgressBar", pb_fill)
	t.set_font_size(&"font_size", &"ProgressBar", 24)
	t.set_color(&"font_color", &"ProgressBar", INK)

	# Line edit (keyboard fallback only; controller uses LetterWheel)
	t.set_font_size(&"font_size", &"LineEdit", 36)
	t.set_color(&"font_color", &"LineEdit", INK)
	t.set_stylebox(&"normal", &"LineEdit", _box(BTN, PANEL_EDGE, 1, 6, 14, 10))
	t.set_stylebox(&"focus", &"LineEdit", _focus_ring())

	# Item lists / tabs
	t.set_font_size(&"font_size", &"ItemList", 30)
	t.set_font_size(&"font_size", &"TabBar", 32)
	t.set_font(&"font", &"TabBar", bold)
	t.set_color(&"font_selected_color", &"TabBar", GOLD)
	t.set_color(&"font_unselected_color", &"TabBar", INK_DIM)
	t.set_font_size(&"font_size", &"TooltipLabel", 26)

	t.set_constant(&"separation", &"VBoxContainer", 14)
	t.set_constant(&"separation", &"HBoxContainer", 14)
	t.set_constant(&"h_separation", &"GridContainer", 14)
	t.set_constant(&"v_separation", &"GridContainer", 14)

	var err := ResourceSaver.save(t, "res://ui/theme/game_theme.tres")
	print("theme saved: ", error_string(err))
	quit()

func _box(bg: Color, edge: Color, border: int, radius: int, margin_h: int, margin_v: int = -1) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = edge
	s.set_border_width_all(border)
	s.set_corner_radius_all(radius)
	s.content_margin_left = margin_h
	s.content_margin_right = margin_h
	s.content_margin_top = margin_v if margin_v >= 0 else margin_h
	s.content_margin_bottom = margin_v if margin_v >= 0 else margin_h
	s.anti_aliasing = true
	return s

func _focus_ring() -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.draw_center = false
	s.border_color = GOLD
	s.set_border_width_all(4)
	s.set_corner_radius_all(10)
	s.expand_margin_left = 4; s.expand_margin_right = 4
	s.expand_margin_top = 4; s.expand_margin_bottom = 4
	return s
