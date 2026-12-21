class_name UiStyle
extends RefCounted
## Shared palette, fonts and small factory helpers for every screen.
## TV-first: nothing below 28 px for anything the player must read.

const INK := Color(0.94, 0.90, 0.80)
const INK_DIM := Color(0.76, 0.71, 0.61)
const INK_FAINT := Color(0.58, 0.54, 0.47)
const GOLD := Color(0.86, 0.68, 0.30)
const GOLD_BRIGHT := Color(1.0, 0.84, 0.48)
const GOOD := Color(0.52, 0.84, 0.42)
const BAD := Color(0.95, 0.42, 0.36)
const OMEN := Color(0.70, 0.56, 0.95)
const INFO := Color(0.56, 0.74, 0.95)
const PANEL := Color(0.07, 0.06, 0.06, 0.92)
const PANEL_SOFT := Color(0.13, 0.11, 0.09, 0.92)
const PANEL_EDGE := Color(0.42, 0.32, 0.18)
const CARD := Color(0.15, 0.12, 0.10, 0.94)
const CARD_FOCUS := Color(0.26, 0.20, 0.13, 0.98)
const PARCHMENT := Color(0.90, 0.84, 0.69)
const PARCHMENT_DARK := Color(0.80, 0.72, 0.55)
const PARCH_INK := Color(0.19, 0.13, 0.08)
const PARCH_RED := Color(0.52, 0.10, 0.08)

const FONT_BODY: Font = preload("res://assets/fonts/AlegreyaSans_500Medium.ttf")
const FONT_BOLD: Font = preload("res://assets/fonts/AlegreyaSans_800ExtraBold.ttf")
const FONT_HEAD: Font = preload("res://assets/fonts/Cinzel_700Bold.ttf")

const SIZE_BODY: int = 30
const SIZE_SMALL: int = 28

static var _italic: FontVariation = null

## Slanted body font (the font family has no italic file).
static func italic() -> Font:
	if _italic == null:
		_italic = FontVariation.new()
		_italic.base_font = FONT_BODY
		_italic.variation_transform = Transform2D(Vector2(1, 0), Vector2(0.22, 1), Vector2.ZERO)
	return _italic

static func italic_label(text: String, color: Color = INK_DIM, font_size: int = SIZE_BODY) -> Label:
	var l := para(text, color, font_size)
	l.add_theme_font_override(&"font", italic())
	return l

## A Label. variation: "", "HeadingXL", "Heading", "SubHeading", "Caption".
static func label(text: String, variation: StringName = &"", color: Color = Color(0, 0, 0, 0), font_size: int = 0) -> Label:
	var l := Label.new()
	l.text = text
	if variation != &"":
		l.theme_type_variation = variation
	if color.a > 0.0:
		l.add_theme_color_override(&"font_color", color)
	if font_size > 0:
		l.add_theme_font_size_override(&"font_size", font_size)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

## Wrapped multi-line paragraph.
static func para(text: String, color: Color = INK, font_size: int = SIZE_BODY) -> Label:
	var l := label(text, &"", color, font_size)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = 200
	return l

static func bold(text: String, color: Color = INK, font_size: int = 32) -> Label:
	var l := label(text, &"", color, font_size)
	l.add_theme_font_override(&"font", FONT_BOLD)
	return l

static func box(bg: Color, edge: Color = Color(0, 0, 0, 0), border: int = 0, radius: int = 10, margin: int = 20, margin_v: int = -1) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = edge
	s.set_border_width_all(border)
	s.set_corner_radius_all(radius)
	s.content_margin_left = margin
	s.content_margin_right = margin
	s.content_margin_top = margin_v if margin_v >= 0 else margin
	s.content_margin_bottom = margin_v if margin_v >= 0 else margin
	s.anti_aliasing = true
	return s

static func panel_style() -> StyleBoxFlat:
	var s := box(PANEL, PANEL_EDGE, 2, 14, 36, 28)
	s.shadow_color = Color(0, 0, 0, 0.55)
	s.shadow_size = 24
	return s

static func parchment_style() -> StyleBoxFlat:
	var s := box(PARCHMENT, Color(0.45, 0.30, 0.16), 3, 6, 56, 44)
	s.shadow_color = Color(0, 0, 0, 0.6)
	s.shadow_size = 28
	return s

static func kind_color(kind: StringName) -> Color:
	match kind:
		&"good":
			return GOOD
		&"bad":
			return BAD
		&"omen":
			return OMEN
	return INFO

## Thin gold rule used under headings.
static func rule(color: Color = GOLD, height: int = 2) -> ColorRect:
	var r := ColorRect.new()
	r.color = Color(color, 0.55)
	r.custom_minimum_size = Vector2(0, height)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r

static func spacer(h: float = 0.0, w: float = 0.0, expand: bool = false) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(w, h)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if expand:
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return c

## Small pill used for traits, status and stats.
static func chip(text: String, color: Color = GOLD, font_size: int = SIZE_SMALL) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override(&"panel", box(Color(color.r * 0.22, color.g * 0.22, color.b * 0.22, 0.95), Color(color, 0.8), 2, 18, 16, 4))
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var l := label(text, &"", color.lerp(Color.WHITE, 0.25), font_size)
	l.add_theme_font_override(&"font", FONT_BOLD)
	p.add_child(l)
	return p

static func clear(node: Node) -> void:
	for c: Node in node.get_children():
		node.remove_child(c)
		c.queue_free()

static func vbox(sep: int = 14) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override(&"separation", sep)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return v

static func hbox(sep: int = 14) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override(&"separation", sep)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return h

## Vertical scroller that keeps the focused child on screen.
static func scroller() -> ScrollContainer:
	var s := ScrollContainer.new()
	s.follow_focus = true
	s.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	s.size_flags_vertical = Control.SIZE_EXPAND_FILL
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return s

## Fade + small slide in, runs while the tree is paused.
static func fade_in(node: CanvasItem, dur: float = 0.18, from_offset: Vector2 = Vector2(0, 18)) -> void:
	if not node.is_inside_tree():
		return
	node.modulate.a = 0.0
	var tw: Tween = node.create_tween()
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(node, "modulate:a", 1.0, dur)
	# Never fight a Container's layout: only slide free-positioned controls.
	if node is Control and from_offset != Vector2.ZERO and not (node.get_parent() is Container):
		var c: Control = node
		var target: Vector2 = c.position
		c.position = target + from_offset
		tw.parallel().tween_property(c, "position", target, dur)

# ----------------------------------------------------------- data helpers
static func s(d: Dictionary, key: String, def: String = "") -> String:
	var v: Variant = d.get(key, def)
	return def if v == null else str(v)

static func f(d: Dictionary, key: String, def: float = 0.0) -> float:
	var v: Variant = d.get(key, def)
	if v is float or v is int:
		return float(v)
	return def

static func arr(d: Dictionary, key: String) -> Array:
	var v: Variant = d.get(key, [])
	return v if v is Array else []

static func dict(d: Dictionary, key: String) -> Dictionary:
	var v: Variant = d.get(key, {})
	return v if v is Dictionary else {}

static func col(d: Dictionary, key: String, def: Color) -> Color:
	var v: Variant = d.get(key, def)
	if v is Color:
		return v
	if v is String and Color.html_is_valid(v as String):
		return Color.html(v as String)
	return def

## "iron_highlands" -> "Iron Highlands"
static func humanize(id: String) -> String:
	return id.replace("_", " ").capitalize()

## "Varn" or "House Varn" -> "House Varn"
static func house_title(n: String) -> String:
	n = n.strip_edges()
	if n == "":
		return ""
	return n if n.begins_with("House ") else "House " + n

static func initials(full_name: String) -> String:
	var parts: PackedStringArray = full_name.split(" ", false)
	var out: String = ""
	for p: String in parts:
		if p.to_lower() in ["ser", "lady", "lord", "of", "the", "maester", "dame", "sir", "king", "queen", "prince", "princess", "old", "young"]:
			continue
		out += p.substr(0, 1).to_upper()
		if out.length() >= 2:
			break
	return out if out != "" else "?"

static func fmt_num(v: float) -> String:
	var n: int = roundi(v)
	var neg: bool = n < 0
	var digits: String = str(absi(n))
	var out: String = ""
	var count: int = 0
	for i: int in range(digits.length() - 1, -1, -1):
		out = digits[i] + out
		count += 1
		if count % 3 == 0 and i > 0:
			out = "," + out
	return ("-" if neg else "") + out
