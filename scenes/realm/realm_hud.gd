class_name RealmHUD
extends CanvasLayer
## Realm HUD: top resource strip (real ResourceBar widget if the UI engineer's
## scene exists, else a fallback strip), speed widget + date (top-right),
## petition prompt, selected-province info card and the button-prompt footer.

const RESOURCE_BAR_SCENE: String = "res://ui/widgets/resource_bar.tscn"
const INK: Color = Color(0.94, 0.90, 0.80)
const INK_DIM: Color = Color(0.75, 0.70, 0.60)
const GOLD: Color = Color(0.86, 0.68, 0.30)
const PANEL: Color = Color(0.07, 0.06, 0.06, 0.86)
const EDGE: Color = Color(0.42, 0.32, 0.18)

const SPEED_LABELS: Array[String] = ["Paused", "1×", "2×", "4×"]

var _head_font: Font = preload("res://assets/fonts/Cinzel_700Bold.ttf")
var _bold_font: Font = preload("res://assets/fonts/AlegreyaSans_800ExtraBold.ttf")

var speed_pills: Array[PanelContainer] = []
var _speed_title: Label
var date_label: Label
var _res_fallback: Label
var resource_bar: Node
var _petition: PanelContainer
var _petition_tween: Tween

var card: PanelContainer
var card_name: Label
var card_owner: Label
var card_swatch: ColorRect
var card_loyalty_bar: ProgressBar
var card_loyalty_label: Label
var card_specialty: Label
var card_action: HBoxContainer
var _card_action_glyph: RealmGlyph
var _card_action_label: Label
var _loyalty_row: HBoxContainer
var _card_action2: HBoxContainer
var _card_action2_glyph: RealmGlyph
var _card_action2_label: Label
var _footer_box: HBoxContainer
var footer_texts: Array[String] = []
var mode_banner: PanelContainer
var _mode_title: Label
var _mode_body: Label
var _mode_status: Label

func _init() -> void:
	layer = 5
	name = "RealmHUD"
	var root: Control = Control.new()
	root.name = "Root"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	_build_top(root)
	_build_speed(root)
	_build_petition(root)
	_build_card(root)
	_build_footer(root)
	_build_mode_banner(root)

# ------------------------------------------------------------------ builders

func _panel(radius: int = 10, pad_h: int = 20, pad_v: int = 10) -> PanelContainer:
	var p: PanelContainer = PanelContainer.new()
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = PANEL
	sb.border_color = EDGE
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad_h
	sb.content_margin_right = pad_h
	sb.content_margin_top = pad_v
	sb.content_margin_bottom = pad_v
	sb.shadow_color = Color(0, 0, 0, 0.45)
	sb.shadow_size = 10
	p.add_theme_stylebox_override(&"panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p

func _label(text: String, size_px: int, color: Color = INK, font: Font = null) -> Label:
	var l: Label = Label.new()
	l.text = text
	l.add_theme_font_size_override(&"font_size", size_px)
	l.add_theme_color_override(&"font_color", color)
	l.add_theme_color_override(&"font_outline_color", Color(0, 0, 0, 0.9))
	l.add_theme_constant_override(&"outline_size", 4)
	if font != null:
		l.add_theme_font_override(&"font", font)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

func _build_top(root: Control) -> void:
	var holder: MarginContainer = MarginContainer.new()
	holder.name = "TopStrip"
	holder.set_anchors_preset(Control.PRESET_TOP_WIDE)
	holder.add_theme_constant_override(&"margin_left", 28)
	holder.add_theme_constant_override(&"margin_top", 20)
	holder.add_theme_constant_override(&"margin_right", 440)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(holder)
	if ResourceLoader.exists(RESOURCE_BAR_SCENE):
		var ps: PackedScene = load(RESOURCE_BAR_SCENE) as PackedScene
		if ps != null:
			resource_bar = ps.instantiate()
			holder.add_child(resource_bar)
			return
	var p: PanelContainer = _panel(10, 22, 8)
	p.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	holder.add_child(p)
	_res_fallback = _label("", 30, INK, _bold_font)
	p.add_child(_res_fallback)

func _build_speed(root: Control) -> void:
	var p: PanelContainer = _panel(10, 18, 10)
	p.name = "SpeedWidget"
	p.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	p.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	p.offset_right = -28
	p.offset_left = -28
	p.offset_top = 20
	root.add_child(p)
	var v: VBoxContainer = VBoxContainer.new()
	v.add_theme_constant_override(&"separation", 6)
	p.add_child(v)
	date_label = _label("", 30, GOLD, _head_font)
	date_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	v.add_child(date_label)
	var h: HBoxContainer = HBoxContainer.new()
	h.add_theme_constant_override(&"separation", 8)
	h.alignment = BoxContainer.ALIGNMENT_END
	v.add_child(h)
	for i: int in SPEED_LABELS.size():
		var pill: PanelContainer = PanelContainer.new()
		pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var l: Label = _label(SPEED_LABELS[i], 28, INK_DIM, _bold_font)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.custom_minimum_size = Vector2(118 if i == 0 else 62, 0)
		pill.add_child(l)
		h.add_child(pill)
		speed_pills.append(pill)
	var hint: HBoxContainer = HBoxContainer.new()
	hint.alignment = BoxContainer.ALIGNMENT_END
	hint.add_theme_constant_override(&"separation", 8)
	v.add_child(hint)
	hint.add_child(RealmGlyph.new(&"Create", 30))
	hint.add_child(_label("Speed", 26, INK_DIM))
	hint.add_child(RealmGlyph.new(&"R3", 30))
	hint.add_child(_label("Pause", 26, INK_DIM))
	set_speed(0)

func _build_petition(root: Control) -> void:
	# A compact corner chip under the speed widget, clear of the map centre.
	_petition = _panel(10, 14, 6)
	_petition.name = "PetitionPrompt"
	_petition.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_petition.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_petition.offset_left = -330
	_petition.offset_right = -30
	_petition.offset_top = 170
	root.add_child(_petition)
	var h: HBoxContainer = HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_END
	h.add_theme_constant_override(&"separation", 10)
	_petition.add_child(h)
	h.add_child(RealmGlyph.new(&"R1", 34))
	var v: VBoxContainer = VBoxContainer.new()
	v.add_theme_constant_override(&"separation", -4)
	h.add_child(v)
	v.add_child(_label("The Docket", 26, GOLD, _head_font))
	v.add_child(_label("A matter awaits you", 22, INK))
	_petition.visible = false

func _build_card(root: Control) -> void:
	card = _panel(14, 30, 16)
	card.name = "InfoCard"
	card.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	card.grow_horizontal = Control.GROW_DIRECTION_BOTH
	card.grow_vertical = Control.GROW_DIRECTION_BEGIN
	card.custom_minimum_size = Vector2(760, 0)
	card.offset_left = -380
	card.offset_right = 380
	card.offset_bottom = -78
	card.offset_top = -78
	root.add_child(card)
	var v: VBoxContainer = VBoxContainer.new()
	v.add_theme_constant_override(&"separation", 6)
	card.add_child(v)
	var top: HBoxContainer = HBoxContainer.new()
	top.add_theme_constant_override(&"separation", 16)
	v.add_child(top)
	card_name = _label("", 46, GOLD, _head_font)
	card_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(card_name)
	card_swatch = ColorRect.new()
	card_swatch.custom_minimum_size = Vector2(22, 22)
	card_swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(card_swatch)
	card_owner = _label("", 30, INK, _bold_font)
	top.add_child(card_owner)
	_loyalty_row = HBoxContainer.new()
	_loyalty_row.add_theme_constant_override(&"separation", 14)
	v.add_child(_loyalty_row)
	card_loyalty_label = _label("Loyalty", 30, INK)
	card_loyalty_label.custom_minimum_size = Vector2(170, 0)
	_loyalty_row.add_child(card_loyalty_label)
	card_loyalty_bar = ProgressBar.new()
	card_loyalty_bar.show_percentage = false
	card_loyalty_bar.custom_minimum_size = Vector2(0, 22)
	card_loyalty_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card_loyalty_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	card_loyalty_bar.max_value = 100.0
	_loyalty_row.add_child(card_loyalty_bar)
	card_specialty = _label("", 30, INK_DIM)
	v.add_child(card_specialty)
	card_action = HBoxContainer.new()
	card_action.add_theme_constant_override(&"separation", 10)
	v.add_child(card_action)
	_card_action_glyph = RealmGlyph.new(&"cross", 40)
	card_action.add_child(_card_action_glyph)
	_card_action_label = _label("", 30, INK, _bold_font)
	card_action.add_child(_card_action_label)
	_card_action2 = HBoxContainer.new()
	_card_action2.add_theme_constant_override(&"separation", 10)
	card_action.add_child(_card_action2)
	var gap: Control = Control.new()
	gap.custom_minimum_size = Vector2(26, 0)
	_card_action2.add_child(gap)
	_card_action2_glyph = RealmGlyph.new(&"square", 40)
	_card_action2.add_child(_card_action2_glyph)
	_card_action2_label = _label("", 30, INK, _bold_font)
	_card_action2.add_child(_card_action2_label)
	card.visible = false

const NORMAL_FOOTER: Array[Array] = [
	[&"cross", "Select"], [&"square", "Divide Lands"], [&"triangle", "Enter Capital"], [&"leftright", "Cycle"],
	[&"L1", "To Capital"], [&"up", "Council"], [&"down", "Edicts"], [&"R1", "Docket"],
	[&"L3", "Codex"], [&"Create", "Speed"], [&"R3", "Pause"], [&"Options", "Menu"],
]

func _build_footer(root: Control) -> void:
	var bar: PanelContainer = _panel(0, 24, 8)
	bar.name = "Footer"
	bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bar.offset_top = -62
	root.add_child(bar)
	_footer_box = HBoxContainer.new()
	_footer_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_footer_box.add_theme_constant_override(&"separation", 8)
	bar.add_child(_footer_box)
	set_footer(NORMAL_FOOTER)

## items: [[glyph StringName, text], ...]
func set_footer(items: Array[Array]) -> void:
	for c: Node in _footer_box.get_children():
		_footer_box.remove_child(c)
		c.queue_free()
	footer_texts.clear()
	for i: int in items.size():
		var it: Array = items[i]
		if i > 0:
			var sp: Control = Control.new()
			sp.custom_minimum_size = Vector2(6, 0)
			_footer_box.add_child(sp)
		_footer_box.add_child(RealmGlyph.new(it[0] as StringName, 36))
		_footer_box.add_child(_label(String(it[1]), 28, INK))
		footer_texts.append(String(it[1]))

func _build_mode_banner(root: Control) -> void:
	mode_banner = _panel(14, 30, 14)
	mode_banner.name = "ModeBanner"
	mode_banner.set_anchors_preset(Control.PRESET_CENTER_TOP)
	mode_banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	mode_banner.offset_left = -420
	mode_banner.offset_right = 420
	mode_banner.offset_top = 132
	root.add_child(mode_banner)
	var v: VBoxContainer = VBoxContainer.new()
	v.add_theme_constant_override(&"separation", 4)
	mode_banner.add_child(v)
	_mode_title = _label("", 42, GOLD, _head_font)
	_mode_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_mode_title)
	_mode_body = _label("", 28, INK)
	_mode_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_mode_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_mode_body.custom_minimum_size = Vector2(780, 0)
	v.add_child(_mode_body)
	_mode_status = _label("", 30, Color(0.95, 0.80, 0.50), _bold_font)
	_mode_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_mode_status)
	mode_banner.visible = false

## Shows the editor / march banner. Empty title hides it.
func show_mode(title: String, body: String, accent: Color = GOLD) -> void:
	mode_banner.visible = title != ""
	_mode_title.text = title
	_mode_title.add_theme_color_override(&"font_color", accent)
	_mode_body.text = body
	if title != "":
		_petition.visible = false

func set_mode_status(text: String, bad: bool = false) -> void:
	_mode_status.text = text
	_mode_status.add_theme_color_override(&"font_color", Color(0.98, 0.45, 0.38) if bad else Color(0.95, 0.80, 0.50))

# ------------------------------------------------------------------ updates

func set_speed(spd: int) -> void:
	var idx: int = RealmClock.SPEEDS.find(spd)
	for i: int in speed_pills.size():
		var pill: PanelContainer = speed_pills[i]
		var active: bool = i == idx
		var sb: StyleBoxFlat = StyleBoxFlat.new()
		sb.set_corner_radius_all(8)
		sb.content_margin_left = 6
		sb.content_margin_right = 6
		sb.content_margin_top = 2
		sb.content_margin_bottom = 2
		if active:
			sb.bg_color = Color(0.55, 0.20, 0.14) if i == 0 else Color(0.62, 0.46, 0.18)
			sb.border_color = GOLD
			sb.set_border_width_all(2)
		else:
			sb.bg_color = Color(0.14, 0.12, 0.10, 0.9)
		pill.add_theme_stylebox_override(&"panel", sb)
		var l: Label = pill.get_child(0) as Label
		l.add_theme_color_override(&"font_color", Color.WHITE if active else INK_DIM)

func active_speed_index() -> int:
	for i: int in speed_pills.size():
		var l: Label = speed_pills[i].get_child(0) as Label
		if l.get_theme_color(&"font_color") == Color.WHITE:
			return i
	return -1

func set_date(text: String) -> void:
	date_label.text = text

func set_resources_fallback(res: Dictionary) -> void:
	if _res_fallback == null:
		return
	var order: Array[StringName] = [&"gold", &"food", &"lumber", &"stone", &"iron", &"manpower", &"order"]
	var names: Dictionary = {&"gold": "Gold", &"food": "Food", &"lumber": "Lumber", &"stone": "Stone",
		&"iron": "Iron", &"manpower": "Men", &"order": "Order"}
	var parts: PackedStringArray = PackedStringArray()
	for id: StringName in order:
		if res.has(id):
			parts.append("%s %d" % [names[id], int(float(res[id]))])
	_res_fallback.text = "   ".join(parts)

func show_petition(on: bool) -> void:
	if mode_banner != null and mode_banner.visible:
		on = false
	if on == _petition.visible:
		return
	_petition.visible = on
	if _petition_tween != null and _petition_tween.is_valid():
		_petition_tween.kill()
	_petition.modulate = Color.WHITE
	if on:
		_petition_tween = create_tween().set_loops()
		_petition_tween.tween_property(_petition, "modulate", Color(1.25, 1.1, 0.85), 0.7).set_trans(Tween.TRANS_SINE)
		_petition_tween.tween_property(_petition, "modulate", Color(0.85, 0.85, 0.85), 0.7).set_trans(Tween.TRANS_SINE)

## Screen rects the map's labels must keep clear of (HUD panels in use).
func reserved_rects() -> Array[Rect2]:
	var out: Array[Rect2] = []
	var root: Control = get_node("Root") as Control
	for c: Node in root.get_children():
		var ctl: Control = c as Control
		if ctl != null and ctl.visible:
			out.append(ctl.get_global_rect())
	return out

func petition_visible() -> bool:
	return _petition.visible

## info: {name, owner_text, owner_color, loyalty (float or -1), specialty, action_glyph, action_text}
func show_card(info: Dictionary) -> void:
	if info.is_empty():
		card.visible = false
		return
	card.visible = true
	card_name.text = String(info.get("name", ""))
	card_owner.text = String(info.get("owner_text", ""))
	card_swatch.color = info.get("owner_color", Color.GRAY) as Color
	var loy: float = float(info.get("loyalty", -1.0))
	_loyalty_row.visible = loy >= 0.0
	if loy >= 0.0:
		card_loyalty_bar.value = loy
		card_loyalty_label.text = "Loyalty %d" % int(round(loy))
		var fill: StyleBoxFlat = StyleBoxFlat.new()
		fill.bg_color = Color(0.70, 0.30, 0.22) if loy < 35.0 else (GOLD if loy < 70.0 else Color(0.45, 0.68, 0.38))
		fill.set_corner_radius_all(6)
		card_loyalty_bar.add_theme_stylebox_override(&"fill", fill)
	card_specialty.text = String(info.get("specialty", ""))
	card_specialty.visible = card_specialty.text != ""
	var at: String = String(info.get("action_text", ""))
	card_action.visible = at != ""
	_card_action_label.text = at
	_card_action_glyph.kind = info.get("action_glyph", &"cross") as StringName
	_card_action_glyph.queue_redraw()
	var at2: String = String(info.get("action2_text", ""))
	_card_action2.visible = at2 != ""
	_card_action2_label.text = at2
	_card_action2_glyph.kind = info.get("action2_glyph", &"square") as StringName
	_card_action2_glyph.queue_redraw()
	card_action.visible = at != "" or at2 != ""
	_card_action_glyph.visible = at != ""
	_card_action_label.visible = at != ""
	# Keep the card centred on its content width.
	var ms: Vector2 = card.get_combined_minimum_size()
	var w: float = maxf(ms.x, 760.0)
	card.offset_left = -w * 0.5
	card.offset_right = w * 0.5
	card.offset_bottom = -78
	card.offset_top = -78 - ms.y
