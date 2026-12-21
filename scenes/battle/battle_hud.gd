class_name BattleHUD
extends CanvasLayer
## Big, TV-readable battle HUD: both houses + generals + doctrine, strength
## and morale bars, a short dispatches feed, the focused regiment, an intro
## card and the result card.

const INK := Color(0.94, 0.90, 0.80)
const GOLD := Color(0.86, 0.68, 0.30)
const PANEL := Color(0.06, 0.05, 0.05, 0.78)

var _side_panels: Array[Dictionary] = []
var _feed: VBoxContainer
var _feed_items: Array[Dictionary] = []
var _clock: Label
var _focus_label: Label
var _controls: PanelContainer
var _speed_prompt: ButtonPrompt
var _mode_label: Label
var _card: PanelContainer
var _card_box: VBoxContainer
var _paused_label: Label
var _controls_hint: PanelContainer
var _legend_t: float = 8.0          # seconds the full legend stays up
var _legend_hold: bool = false      # Create/touchpad held, or paused
const LEGEND_SHOW: float = 8.0

func build(setup: Dictionary, doctrine_names: Array[String]) -> void:
	layer = 5
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	for side: int in 2:
		var d: Dictionary = setup.get("player" if side == 0 else "enemy", {}) as Dictionary
		_side_panels.append(_make_side_panel(root, side, d, doctrine_names[side]))
	_clock = Label.new()
	_clock.add_theme_font_size_override(&"font_size", 32)
	_clock.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_clock.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_clock.position = Vector2(-120, 26)
	_clock.size = Vector2(240, 44)
	root.add_child(_clock)
	var feed_panel := PanelContainer.new()
	feed_panel.add_theme_stylebox_override(&"panel", _box(Color(0.05, 0.04, 0.04, 0.55), 10))
	feed_panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	feed_panel.position = Vector2(36, -230)
	feed_panel.custom_minimum_size = Vector2(860, 0)
	feed_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	root.add_child(feed_panel)
	_feed = VBoxContainer.new()
	_feed.add_theme_constant_override(&"separation", 4)
	feed_panel.add_child(_feed)
	_focus_label = Label.new()
	_focus_label.add_theme_font_size_override(&"font_size", 32)
	_focus_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_focus_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_focus_label.position = Vector2(-600, -150)
	_focus_label.size = Vector2(1200, 48)
	root.add_child(_focus_label)
	_build_legend(root)
	_paused_label = Label.new()
	_paused_label.text = "PAUSED"
	_paused_label.theme_type_variation = &"HeadingXL"
	_paused_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_paused_label.set_anchors_preset(Control.PRESET_CENTER)
	_paused_label.position = Vector2(-300, -60)
	_paused_label.size = Vector2(600, 120)
	_paused_label.visible = false
	root.add_child(_paused_label)
	_card = PanelContainer.new()
	_card.add_theme_stylebox_override(&"panel", _box(Color(0.06, 0.05, 0.04, 0.9), 14, GOLD.darkened(0.35)))
	_card.set_anchors_preset(Control.PRESET_CENTER)
	_card.custom_minimum_size = Vector2(1240, 0)
	_card.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_card.grow_vertical = Control.GROW_DIRECTION_BOTH
	_card.visible = false
	root.add_child(_card)
	var m := MarginContainer.new()
	for side_name: String in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override(StringName("margin_" + side_name), 40)
	_card.add_child(m)
	_card_box = VBoxContainer.new()
	_card_box.add_theme_constant_override(&"separation", 14)
	m.add_child(_card_box)
	set_controls_text(1.0, "")

## Orders legend, bottom right: big DualSense glyphs readable from the couch.
func _build_legend(root: Control) -> void:
	_controls = PanelContainer.new()
	_controls.add_theme_stylebox_override(&"panel", _box(Color(0.05, 0.04, 0.04, 0.62), 10))
	_controls.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_controls.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_controls.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_controls.offset_left = -36.0
	_controls.offset_top = -36.0
	_controls.offset_right = -36.0
	_controls.offset_bottom = -36.0
	_controls.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_controls)
	var col := VBoxContainer.new()
	col.add_theme_constant_override(&"separation", 10)
	_controls.add_child(col)
	_mode_label = Label.new()
	_mode_label.add_theme_font_size_override(&"font_size", 28)
	_mode_label.add_theme_color_override(&"font_color", GOLD)
	_mode_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	col.add_child(_mode_label)
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override(&"h_separation", 34)
	g.add_theme_constant_override(&"v_separation", 10)
	col.add_child(g)
	_speed_prompt = ButtonPrompt.new(&"cross", "Speed 1x", 46.0)
	var items: Array = [
		[&"l1+r1", "Regiments"], [&"triangle", "Follow General"],
		[&"square", "Auto-cam"], [&"", ""],
		[&"lstick", "Move"], [&"rstick", "Turn"],
		[&"l2+r2", "Zoom"], [&"options", "Pause"],
	]
	for it: Array in items:
		if StringName(it[0]) == &"":
			g.add_child(_speed_prompt)
		else:
			g.add_child(ButtonPrompt.new(StringName(it[0]), String(it[1]), 46.0))
	for c: Node in g.get_children():
		var bp := c as ButtonPrompt
		if bp != null:
			bp.text_label.add_theme_font_size_override(&"font_size", 30)
			bp.text_label.add_theme_color_override(&"font_color", INK)
	# Collapsed form: one small hint in the same corner.
	_controls_hint = PanelContainer.new()
	_controls_hint.add_theme_stylebox_override(&"panel", _box(Color(0.05, 0.04, 0.04, 0.5), 10))
	_controls_hint.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_controls_hint.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_controls_hint.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_controls_hint.offset_left = -36.0
	_controls_hint.offset_top = -36.0
	_controls_hint.offset_right = -36.0
	_controls_hint.offset_bottom = -36.0
	_controls_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_controls_hint.modulate.a = 0.0
	root.add_child(_controls_hint)
	var hint := ButtonPrompt.new(&"create", "Hold: Controls", 40.0)
	hint.text_label.add_theme_font_size_override(&"font_size", 28)
	hint.text_label.add_theme_color_override(&"font_color", INK)
	_controls_hint.add_child(hint)

## Show the full orders legend for a few seconds (battle start, speed change).
func show_legend(seconds: float = LEGEND_SHOW) -> void:
	_legend_t = maxf(_legend_t, seconds)

## Fold the legend away now (screenshots, or once the player has read it).
func collapse_legend() -> void:
	_legend_t = 0.0
	if _controls != null:
		_controls.modulate.a = 0.0
		_controls.visible = false
		_controls_hint.modulate.a = 1.0
		_controls_hint.visible = true

## True while the player holds Create/touchpad (or the game is paused).
func set_legend_hold(held: bool) -> void:
	_legend_hold = held

func legend_open() -> bool:
	return _legend_hold or _legend_t > 0.0

func _tick_legend(delta: float) -> void:
	if _controls == null:
		return
	_legend_t = maxf(0.0, _legend_t - delta)
	var want: float = 1.0 if legend_open() else 0.0
	var a: float = move_toward(_controls.modulate.a, want, delta * 4.0)
	_controls.modulate.a = a
	_controls.visible = a > 0.01
	_controls_hint.modulate.a = 1.0 - a
	_controls_hint.visible = a < 0.99

func _box(bg: Color, radius: int, edge: Color = Color(0.42, 0.32, 0.18)) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	sb.border_color = edge
	sb.set_border_width_all(2)
	sb.content_margin_left = 22
	sb.content_margin_right = 22
	sb.content_margin_top = 14
	sb.content_margin_bottom = 14
	return sb

func _bar(fill: Color) -> ProgressBar:
	var pb := ProgressBar.new()
	pb.min_value = 0.0
	pb.max_value = 1.0
	pb.show_percentage = false
	pb.custom_minimum_size = Vector2(300, 22)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.0, 0.0, 0.0, 0.55)
	bg.set_corner_radius_all(4)
	var fg := StyleBoxFlat.new()
	fg.bg_color = fill
	fg.set_corner_radius_all(4)
	pb.add_theme_stylebox_override(&"background", bg)
	pb.add_theme_stylebox_override(&"fill", fg)
	return pb

func _make_side_panel(root: Control, side: int, d: Dictionary, doctrine_name: String) -> Dictionary:
	var colors: Dictionary = d.get("colors", {}) as Dictionary
	var prim: Color = colors.get("primary", Color(0.3, 0.3, 0.6)) as Color
	var pc := PanelContainer.new()
	var sb: StyleBoxFlat = _box(PANEL, 10, prim.lightened(0.15))
	sb.border_width_left = 10 if side == 0 else 2
	sb.border_width_right = 10 if side == 1 else 2
	pc.add_theme_stylebox_override(&"panel", sb)
	pc.custom_minimum_size = Vector2(560, 0)
	if side == 0:
		pc.set_anchors_preset(Control.PRESET_TOP_LEFT)
		pc.position = Vector2(30, 24)
	else:
		pc.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		pc.position = Vector2(-590, 24)
	root.add_child(pc)
	var v := VBoxContainer.new()
	v.add_theme_constant_override(&"separation", 2)
	pc.add_child(v)
	var house := Label.new()
	house.theme_type_variation = &"SubHeading"
	house.text = String(d.get("house_name", "House"))
	v.add_child(house)
	var gen: Dictionary = d.get("general", {}) as Dictionary
	var gl := Label.new()
	gl.add_theme_font_size_override(&"font_size", 28)
	gl.text = "%s  ·  %s" % [String(gen.get("name", "General")), doctrine_name]
	v.add_child(gl)
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override(&"h_separation", 14)
	g.add_theme_constant_override(&"v_separation", 4)
	v.add_child(g)
	var l1 := Label.new()
	l1.add_theme_font_size_override(&"font_size", 28)
	l1.custom_minimum_size = Vector2(190, 0)
	g.add_child(l1)
	var sbar: ProgressBar = _bar(prim.lightened(0.25))
	sbar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	g.add_child(sbar)
	var l2 := Label.new()
	l2.add_theme_font_size_override(&"font_size", 28)
	l2.text = "Morale"
	g.add_child(l2)
	var mbar: ProgressBar = _bar(GOLD)
	mbar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	g.add_child(mbar)
	return {"strength_label": l1, "strength": sbar, "morale": mbar, "general": gl}

func update_side(side: int, men: int, start: int, morale_frac: float, general_fell: bool) -> void:
	var p: Dictionary = _side_panels[side]
	(p["strength_label"] as Label).text = "Men %d/%d" % [men, start]
	(p["strength"] as ProgressBar).value = float(men) / float(maxi(1, start))
	(p["morale"] as ProgressBar).value = clampf(morale_frac, 0.0, 1.0)
	if general_fell:
		(p["general"] as Label).add_theme_color_override(&"font_color", Color(0.85, 0.35, 0.3))

func set_clock(t: float, speed: float) -> void:
	_clock.text = "%d:%02d%s" % [int(t) / 60, int(t) % 60, "   2x" if speed > 1.5 else ""]

func set_controls_text(speed: float, cam_mode: String) -> void:
	if _speed_prompt == null:
		return
	_speed_prompt.set_text("Speed %dx" % int(speed))
	_mode_label.text = "Camera: %s" % (cam_mode if cam_mode != "" else "Free")

func set_focus_text(t: String) -> void:
	_focus_label.text = t

func set_paused(p: bool) -> void:
	_paused_label.visible = p
	if p:
		show_legend(0.5)

func dispatch(text: String, good: bool) -> void:
	# The same news again: bump a count on the line instead of a duplicate.
	for it: Dictionary in _feed_items:
		if String(it["text"]) == text:
			var n: int = int(it["count"]) + 1
			it["count"] = n
			it["age"] = 0.0
			var ol: Label = it["label"] as Label
			ol.text = "%s  (x%d)" % [text, n]
			ol.modulate.a = 1.0
			_feed.move_child(ol, -1)
			_feed_items.erase(it)
			_feed_items.append(it)
			return
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override(&"font_size", 30)
	l.add_theme_color_override(&"font_color", Color(0.80, 0.92, 0.75) if good else Color(1.0, 0.78, 0.66))
	_feed.add_child(l)
	_feed_items.append({"label": l, "age": 0.0, "text": text, "count": 1})
	while _feed_items.size() > 3:
		var old: Label = _feed_items[0]["label"] as Label
		old.queue_free()
		_feed_items.remove_at(0)

func _process(delta: float) -> void:
	_tick_legend(delta)
	var k: int = _feed_items.size() - 1
	while k >= 0:
		var it: Dictionary = _feed_items[k]
		var age: float = float(it["age"]) + delta
		it["age"] = age
		var l: Label = it["label"] as Label
		l.modulate.a = clampf(1.0 - (age - 9.0) / 1.5, 0.0, 1.0)
		if age > 10.5:
			l.queue_free()
			_feed_items.remove_at(k)
		k -= 1

func _clear_card() -> void:
	for c: Node in _card_box.get_children():
		c.queue_free()

func _card_label(text: String, variation: StringName, size: int = 0, color: Color = INK) -> Label:
	var l := Label.new()
	l.text = text
	if variation != &"":
		l.theme_type_variation = variation
	if size > 0:
		l.add_theme_font_size_override(&"font_size", size)
		l.add_theme_color_override(&"font_color", color)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(1140, 0)
	_card_box.add_child(l)
	return l

func _card_prompt(glyph: StringName, text: String) -> void:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	var bp := ButtonPrompt.new(glyph, text, 52.0)
	bp.text_label.add_theme_font_size_override(&"font_size", 34)
	bp.text_label.add_theme_color_override(&"font_color", GOLD)
	row.add_child(bp)
	_card_box.add_child(row)

func show_intro(location: String, lines: Array[String]) -> void:
	_clear_card()
	_card_label(location, &"HeadingXL")
	for ln: String in lines:
		_card_label(ln, &"", 32)
	_card_prompt(&"cross", "Begin the battle")
	_card.visible = true

func hide_card() -> void:
	_card.visible = false

func show_result(victory: bool, lines: Array[String], losses: Array[String]) -> void:
	_clear_card()
	_card_label("VICTORY" if victory else "DEFEAT", &"HeadingXL")
	for ln: String in lines:
		_card_label(ln, &"", 34)
	var sep := HSeparator.new()
	_card_box.add_child(sep)
	for ln: String in losses:
		_card_label(ln, &"", 28, Color(0.85, 0.80, 0.70))
	_card_prompt(&"cross", "Continue")
	_card.visible = true
