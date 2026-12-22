class_name CityHud
extends CanvasLayer
## City HUD: resource strip (UI engineer's ResourceBar when present, else a
## fallback), build bar of big building cards, Snap/Free badge, placement
## reason, button-prompt footer, selected-building info card, demolish
## confirm, centre reticle and a local message line. Pure presentation: the
## City pushes state in; nothing here touches Game.

const RESOURCE_BAR: String = "res://ui/widgets/resource_bar.tscn"
const INK: Color = Color(0.94, 0.90, 0.80)
const INK_DIM: Color = Color(0.75, 0.70, 0.60)
const GOLD: Color = Color(0.86, 0.68, 0.30)
const BAD: Color = Color(0.95, 0.40, 0.33)
const GOOD: Color = Color(0.55, 0.88, 0.55)
const VISIBLE_CARDS: int = 7
const RES_ORDER: Array[StringName] = [&"gold", &"food", &"lumber", &"stone", &"iron", &"manpower", &"fun", &"order"]
const RES_NAMES: Dictionary = {&"gold": "Gold", &"food": "Food", &"lumber": "Lumber", &"stone": "Stone", &"iron": "Iron", &"manpower": "Men", &"fun": "Fun", &"order": "Order"}
const RES_COLORS: Dictionary = {&"gold": Color(0.95, 0.78, 0.3), &"food": Color(0.75, 0.85, 0.4), &"lumber": Color(0.72, 0.52, 0.3), &"stone": Color(0.7, 0.7, 0.68), &"iron": Color(0.55, 0.62, 0.7), &"manpower": Color(0.85, 0.5, 0.4), &"fun": Color(0.9, 0.6, 0.8), &"order": Color(0.6, 0.75, 0.95)}

var _root: Control
var _res_strip: HBoxContainer
var _res_labels: Dictionary = {}
var _uses_ui_bar: bool = false
var _build_panel: VBoxContainer
var _cards_box: HBoxContainer
var _cards: Dictionary = {}       # def id -> Dictionary of controls
var _thumbs: Dictionary = {}      # def id -> Texture2D
var _badge_glyph: CityGlyph
var _badge_label: Label
var _reason: Label
var _desc: Label
var _footer: HBoxContainer
var _info: PanelContainer
var _info_title: Label
var _info_body: Label
var _info_prompts: HBoxContainer
var _confirm: PanelContainer
var _confirm_label: Label
var _reticle: Control
var _message: Label
var _message_t: float = 0.0
var _title: Label
var _heading_font: Font
var _bold_font: Font

func _ready() -> void:
	layer = 5
	_heading_font = load("res://assets/fonts/Cinzel_700Bold.ttf") as Font
	_bold_font = load("res://assets/fonts/AlegreyaSans_800ExtraBold.ttf") as Font
	_root = Control.new()
	_root.name = "HudRoot"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	_build_resource_strip()
	_build_title()
	_build_reticle()
	_build_footer()
	_build_build_bar()
	_build_info_card()
	_build_confirm()
	_build_message()

func _process(delta: float) -> void:
	Trace.tick("hud proc")
	if _message_t > 0.0:
		_message_t -= delta
		_message.modulate.a = clampf(_message_t / 0.4, 0.0, 1.0)
		if _message_t <= 0.0:
			_message.visible = false

# ------------------------------------------------------------------ helpers
func _panel(alpha: float = 0.86) -> StyleBoxFlat:
	var s: StyleBoxFlat = StyleBoxFlat.new()
	s.bg_color = Color(0.07, 0.06, 0.06, alpha)
	s.border_color = Color(0.42, 0.32, 0.18)
	s.set_border_width_all(2)
	s.set_corner_radius_all(10)
	s.content_margin_left = 18
	s.content_margin_right = 18
	s.content_margin_top = 10
	s.content_margin_bottom = 10
	s.shadow_color = Color(0, 0, 0, 0.45)
	s.shadow_size = 10
	s.anti_aliasing = true
	return s

func _label(text: String, size_px: int, color: Color = INK, font: Font = null) -> Label:
	var l: Label = Label.new()
	l.text = text
	l.add_theme_font_size_override(&"font_size", size_px)
	l.add_theme_color_override(&"font_color", color)
	l.add_theme_color_override(&"font_shadow_color", Color(0, 0, 0, 0.7))
	l.add_theme_constant_override(&"shadow_offset_x", 2)
	l.add_theme_constant_override(&"shadow_offset_y", 2)
	if font != null:
		l.add_theme_font_override(&"font", font)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

func _prompt(kind: StringName, text: String, px: float = 40.0) -> HBoxContainer:
	var h: HBoxContainer = HBoxContainer.new()
	h.add_theme_constant_override(&"separation", 8)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var g: CityGlyph = CityGlyph.new(kind, px)
	h.add_child(g)
	if text != "":
		var l: Label = _label(text, 28)
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		h.add_child(l)
	return h

# ------------------------------------------------------------------ resources
func _build_resource_strip() -> void:
	if ResourceLoader.exists(RESOURCE_BAR):
		var ps: PackedScene = load(RESOURCE_BAR) as PackedScene
		if ps != null:
			var bar: Node = ps.instantiate()
			_root.add_child(bar)
			_uses_ui_bar = true
			return
	var pc: PanelContainer = PanelContainer.new()
	pc.add_theme_stylebox_override(&"panel", _panel(0.8))
	pc.set_anchors_preset(Control.PRESET_CENTER_TOP)
	pc.position = Vector2(0, 14)
	pc.grow_horizontal = Control.GROW_DIRECTION_BOTH
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(pc)
	_res_strip = HBoxContainer.new()
	_res_strip.add_theme_constant_override(&"separation", 30)
	pc.add_child(_res_strip)

func uses_ui_resource_bar() -> bool:
	return _uses_ui_bar

func set_resources(res: Dictionary) -> void:
	if _uses_ui_bar or _res_strip == null:
		return
	for id: StringName in RES_ORDER:
		if not res.has(id) and not res.has(String(id)):
			continue
		var v: float = float(res.get(id, res.get(String(id), 0.0)))
		if not _res_labels.has(id):
			var h: HBoxContainer = HBoxContainer.new()
			h.add_theme_constant_override(&"separation", 8)
			var dot: ColorRect = ColorRect.new()
			dot.color = RES_COLORS.get(id, INK) as Color
			dot.custom_minimum_size = Vector2(14, 14)
			dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			h.add_child(dot)
			var name_l: Label = _label(String(RES_NAMES.get(id, String(id))), 26, INK_DIM)
			h.add_child(name_l)
			var val_l: Label = _label("", 30, INK, _bold_font)
			h.add_child(val_l)
			_res_strip.add_child(h)
			_res_labels[id] = val_l
		var lab: Label = _res_labels[id]
		lab.text = _fmt(v)

static func _fmt(v: float) -> String:
	var i: int = int(round(v))
	var s: String = str(absi(i))
	var out: String = ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if i < 0 else "") + s + out

func _build_title() -> void:
	_title = _label("THE ROYAL CAPITAL", 34, GOLD, _heading_font)
	_title.position = Vector2(34, 92)
	_title.add_theme_color_override(&"font_outline_color", Color(0, 0, 0, 0.85))
	_title.add_theme_constant_override(&"outline_size", 6)
	_root.add_child(_title)

func set_title(t: String) -> void:
	_title.text = t

# ------------------------------------------------------------------ reticle
func _build_reticle() -> void:
	_reticle = Control.new()
	_reticle.set_anchors_preset(Control.PRESET_CENTER)
	_reticle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reticle.draw.connect(_draw_reticle)
	_root.add_child(_reticle)

func _draw_reticle() -> void:
	var c: Color = Color(0.96, 0.92, 0.82, 0.85)
	_reticle.draw_arc(Vector2.ZERO, 14.0, 0.0, TAU, 32, Color(0, 0, 0, 0.45), 5.0, true)
	_reticle.draw_arc(Vector2.ZERO, 14.0, 0.0, TAU, 32, c, 2.0, true)
	_reticle.draw_circle(Vector2.ZERO, 2.5, c)

func show_reticle(on: bool) -> void:
	_reticle.visible = on

# ------------------------------------------------------------------ footer
func _build_footer() -> void:
	var pc: PanelContainer = PanelContainer.new()
	var sb: StyleBoxFlat = _panel(0.72)
	sb.set_corner_radius_all(8)
	pc.add_theme_stylebox_override(&"panel", sb)
	pc.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	pc.grow_vertical = Control.GROW_DIRECTION_BEGIN
	pc.position = Vector2(24, -20)
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(pc)
	pc.anchor_top = 1.0
	pc.anchor_bottom = 1.0
	pc.offset_left = 24
	pc.offset_bottom = -18
	_footer = HBoxContainer.new()
	_footer.add_theme_constant_override(&"separation", 26)
	pc.add_child(_footer)

## prompts: [[kind: StringName, label: String], ...]
func set_prompts(prompts: Array) -> void:
	for c: Node in _footer.get_children():
		c.queue_free()
	for p: Variant in prompts:
		var arr: Array = p as Array
		_footer.add_child(_prompt(StringName(arr[0]), String(arr[1]), 38.0))

# ------------------------------------------------------------------ build bar
func _build_build_bar() -> void:
	_build_panel = VBoxContainer.new()
	_build_panel.add_theme_constant_override(&"separation", 8)
	_build_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_panel.anchor_left = 0.5
	_build_panel.anchor_right = 0.5
	_build_panel.anchor_top = 1.0
	_build_panel.anchor_bottom = 1.0
	_build_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_build_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_build_panel.offset_bottom = -96
	_root.add_child(_build_panel)
	# Badge row: [□] GRID SNAP    reason
	var row: HBoxContainer = HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override(&"separation", 18)
	_build_panel.add_child(row)
	var badge: PanelContainer = PanelContainer.new()
	var bsb: StyleBoxFlat = _panel(0.9)
	bsb.border_color = GOLD
	bsb.content_margin_top = 6
	bsb.content_margin_bottom = 6
	badge.add_theme_stylebox_override(&"panel", bsb)
	row.add_child(badge)
	var bh: HBoxContainer = HBoxContainer.new()
	bh.add_theme_constant_override(&"separation", 12)
	badge.add_child(bh)
	_badge_glyph = CityGlyph.new(&"square", 36.0)
	bh.add_child(_badge_glyph)
	_badge_label = _label("GRID SNAP", 30, GOLD, _heading_font)
	bh.add_child(_badge_label)
	_reason = _label("", 30, BAD, _bold_font)
	row.add_child(_reason)
	_desc = _label("", 28, INK)
	_desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_build_panel.add_child(_desc)
	# Cards row with L/R hints.
	var cards_row: HBoxContainer = HBoxContainer.new()
	cards_row.alignment = BoxContainer.ALIGNMENT_CENTER
	cards_row.add_theme_constant_override(&"separation", 14)
	_build_panel.add_child(cards_row)
	var lg: CityGlyph = CityGlyph.new(&"dpad_left", 44.0)
	lg.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	cards_row.add_child(lg)
	_cards_box = HBoxContainer.new()
	_cards_box.add_theme_constant_override(&"separation", 12)
	cards_row.add_child(_cards_box)
	var rg: CityGlyph = CityGlyph.new(&"dpad_right", 44.0)
	rg.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	cards_row.add_child(rg)
	_build_panel.visible = false

func _make_card(id: String, def: Dictionary) -> Dictionary:
	var pc: PanelContainer = PanelContainer.new()
	pc.custom_minimum_size = Vector2(212, 0)
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var v: VBoxContainer = VBoxContainer.new()
	v.add_theme_constant_override(&"separation", 2)
	pc.add_child(v)
	var tr: TextureRect = TextureRect.new()
	tr.custom_minimum_size = Vector2(160, 104)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.texture = _thumbs.get(id, null) as Texture2D
	v.add_child(tr)
	var name_l: Label = _label(String(def.get("name", id)), 28, INK, _bold_font)
	name_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_l.custom_minimum_size = Vector2(188, 0)
	v.add_child(name_l)
	var cost_l: RichTextLabel = RichTextLabel.new()
	cost_l.bbcode_enabled = true
	cost_l.fit_content = true
	cost_l.scroll_active = false
	cost_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cost_l.custom_minimum_size = Vector2(188, 0)
	cost_l.add_theme_font_size_override(&"normal_font_size", 22)
	cost_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(cost_l)
	pc.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_cards_box.add_child(pc)
	return {"panel": pc, "thumb": tr, "cost": cost_l, "name": name_l}

## ids: build order; costs_ok: id -> Dictionary(resource -> bool affordable)
func set_build_bar(ids: Array[String], defs: Dictionary, selected: int, afford: Dictionary) -> void:
	if ids.is_empty():
		return
	var n: int = mini(VISIBLE_CARDS, ids.size())
	var start: int = clampi(selected - n / 2, 0, ids.size() - n)
	var shown: Array[String] = []
	for i: int in range(start, start + n):
		shown.append(ids[i])
	# Rebuild the visible window if it changed.
	var current: Array[String] = []
	for c: Node in _cards_box.get_children():
		current.append(String(c.get_meta(&"id", "")))
	if current != shown:
		for c: Node in _cards_box.get_children():
			c.queue_free()
			_cards_box.remove_child(c)
		_cards.clear()
		for id: String in shown:
			var card: Dictionary = _make_card(id, defs[id] as Dictionary)
			(card["panel"] as Control).set_meta(&"id", id)
			_cards[id] = card
	for id: String in shown:
		var card: Dictionary = _cards[id]
		var def: Dictionary = defs[id]
		var sel: bool = ids[selected] == id
		var sb: StyleBoxFlat = _panel(0.93 if sel else 0.8)
		sb.content_margin_left = 10
		sb.content_margin_right = 10
		sb.content_margin_top = 8
		sb.content_margin_bottom = 8
		if sel:
			sb.border_color = GOLD
			sb.set_border_width_all(4)
			sb.bg_color = Color(0.18, 0.14, 0.10, 0.95)
		(card["panel"] as PanelContainer).add_theme_stylebox_override(&"panel", sb)
		(card["panel"] as Control).modulate = Color.WHITE if sel else Color(0.86, 0.84, 0.8)
		var rich: RichTextLabel = card["cost"]
		rich.text = "[center]" + _cost_bbcode(def.get("cost", {}) as Dictionary, afford.get(id, {}) as Dictionary) + "[/center]"
	var sel_def: Dictionary = defs[ids[selected]]
	_desc.text = String(sel_def.get("desc", ""))

func _cost_bbcode(cost: Dictionary, ok: Dictionary) -> String:
	var parts: Array[String] = []
	for k: Variant in cost:
		var amount: float = float(cost[k])
		if amount <= 0.0:
			continue
		var sn: StringName = StringName(str(k))
		var good: bool = bool(ok.get(String(sn), true))
		var col: Color = RES_COLORS.get(sn, INK) as Color if good else BAD
		var name_txt: String = String(RES_NAMES.get(sn, str(k)))
		parts.append("[color=#%s]%d %s[/color]" % [col.to_html(false), int(amount), name_txt])
	if parts.is_empty():
		return "[color=#%s]Free[/color]" % GOOD.to_html(false)
	return "  ".join(parts)

func set_thumbnail(id: String, tex: Texture2D) -> void:
	_thumbs[id] = tex
	if _cards.has(id):
		((_cards[id] as Dictionary)["thumb"] as TextureRect).texture = tex

func show_build_bar(on: bool) -> void:
	_build_panel.visible = on

func set_mode_badge(snap: bool) -> void:
	_badge_label.text = "GRID SNAP" if snap else "FREE-FORM"
	_badge_label.add_theme_color_override(&"font_color", GOLD if snap else Color(0.62, 0.82, 0.95))

func set_reason(text: String) -> void:
	_reason.text = text

# ------------------------------------------------------------------ info card
func _build_info_card() -> void:
	_info = PanelContainer.new()
	_info.add_theme_stylebox_override(&"panel", _panel(0.9))
	_info.anchor_left = 1.0
	_info.anchor_right = 1.0
	_info.anchor_top = 0.5
	_info.anchor_bottom = 0.5
	_info.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_info.grow_vertical = Control.GROW_DIRECTION_BOTH
	_info.offset_right = -36
	_info.custom_minimum_size = Vector2(470, 0)
	_info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_info)
	var v: VBoxContainer = VBoxContainer.new()
	v.add_theme_constant_override(&"separation", 10)
	_info.add_child(v)
	_info_title = _label("", 40, GOLD, _heading_font)
	v.add_child(_info_title)
	_info_body = _label("", 28, INK)
	_info_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info_body.custom_minimum_size = Vector2(430, 0)
	v.add_child(_info_body)
	_info_prompts = HBoxContainer.new()
	_info_prompts.add_theme_constant_override(&"separation", 22)
	v.add_child(_info_prompts)
	_info.visible = false

func show_info(title: String, body: String, can_demolish: bool, upgrade_label: String = "") -> void:
	_info_title.text = title
	_info_body.text = body
	for c: Node in _info_prompts.get_children():
		c.queue_free()
	if upgrade_label != "":
		_info_prompts.add_child(_prompt(&"triangle", upgrade_label, 38.0))
	if can_demolish:
		_info_prompts.add_child(_prompt(&"square", "Demolish", 38.0))
	_info_prompts.add_child(_prompt(&"circle", "Close", 38.0))
	_info.visible = true

func hide_info() -> void:
	_info.visible = false

func info_visible() -> bool:
	return _info.visible

# ------------------------------------------------------------------ confirm
func _build_confirm() -> void:
	_confirm = PanelContainer.new()
	var sb: StyleBoxFlat = _panel(0.95)
	sb.border_color = BAD
	sb.content_margin_left = 34
	sb.content_margin_right = 34
	sb.content_margin_top = 22
	sb.content_margin_bottom = 22
	_confirm.add_theme_stylebox_override(&"panel", sb)
	_confirm.set_anchors_preset(Control.PRESET_CENTER)
	_confirm.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_confirm.grow_vertical = Control.GROW_DIRECTION_BOTH
	_confirm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_confirm)
	var v: VBoxContainer = VBoxContainer.new()
	v.add_theme_constant_override(&"separation", 18)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	_confirm.add_child(v)
	_confirm_label = _label("", 36, INK, _bold_font)
	_confirm_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_confirm_label)
	var h: HBoxContainer = HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_theme_constant_override(&"separation", 40)
	h.add_child(_prompt(&"cross", "Demolish", 42.0))
	h.add_child(_prompt(&"circle", "Keep it", 42.0))
	v.add_child(h)
	_confirm.visible = false

func show_confirm(text: String) -> void:
	_confirm_label.text = text
	_confirm.visible = true

func hide_confirm() -> void:
	_confirm.visible = false

# ------------------------------------------------------------------ message
func _build_message() -> void:
	_message = _label("", 32, INK, _bold_font)
	_message.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_message.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_message.offset_top = 96
	_message.add_theme_color_override(&"font_outline_color", Color(0, 0, 0, 0.9))
	_message.add_theme_constant_override(&"outline_size", 6)
	_message.visible = false
	_root.add_child(_message)

func flash(text: String, color: Color = INK, seconds: float = 2.2) -> void:
	_message.text = text
	_message.add_theme_color_override(&"font_color", color)
	_message.visible = true
	_message.modulate.a = 1.0
	_message_t = seconds
