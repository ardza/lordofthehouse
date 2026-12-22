class_name TutorialPanel
extends Control
## The guided tutorial's on-screen half: an advisor speaking in a dialogue
## card, the button(s) to press (DualSense glyph + keyboard key), and a
## spotlight on the thing being talked about (dims the rest when asked).
## Never takes focus and never blocks the mouse; TutorialDirector owns it
## and reads the input.

const DIM_SHADER: String = """
shader_type canvas_item;
uniform vec4 hole = vec4(0.0);      // x, y, w, h in this control's pixels
uniform vec2 area = vec2(1920.0, 1080.0);
uniform float amount = 0.55;
uniform float radius = 18.0;
void fragment() {
	vec2 p = UV * area;
	float a = amount;
	if (hole.z > 0.0) {
		vec2 hs = hole.zw * 0.5;
		vec2 q = abs(p - (hole.xy + hs)) - hs + vec2(radius);
		float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
		a = amount * smoothstep(-2.0, 10.0, d);
	}
	COLOR = vec4(0.02, 0.015, 0.01, a);
}
"""

## Spotlight ring drawn over the dimmer.
class Ring extends Control:
	var rect: Rect2 = Rect2()
	var round_spot: bool = false
	var t: float = 0.0
	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	func _process(delta: float) -> void:
		t += delta
		queue_redraw()
	func _draw() -> void:
		if rect.size.x <= 0.0:
			return
		var pulse: float = 0.5 + 0.5 * sin(t * 4.0)
		var col := Color(1.0, 0.84, 0.48, 0.55 + 0.45 * pulse)
		var grow: float = 6.0 + 6.0 * pulse
		if round_spot:
			var c: Vector2 = rect.get_center()
			var r: float = maxf(rect.size.x, rect.size.y) * 0.5 + grow
			draw_arc(c, r, 0.0, TAU, 64, col, 5.0, true)
			draw_arc(c, r + 10.0, 0.0, TAU, 64, Color(col, col.a * 0.35), 3.0, true)
			# A pointer dropping onto the spot from above.
			var tip := Vector2(c.x, c.y - r - 14.0 - 10.0 * pulse)
			draw_colored_polygon(PackedVector2Array([tip, tip + Vector2(-20, -30), tip + Vector2(20, -30)]), col)
		else:
			var sb := StyleBoxFlat.new()
			sb.draw_center = false
			sb.border_color = col
			sb.set_border_width_all(5)
			sb.set_corner_radius_all(14)
			sb.anti_aliasing = true
			draw_style_box(sb, rect.grow(grow))

var _dim: ColorRect
var _dim_mat: ShaderMaterial
var _ring: Ring
var _card: PanelContainer
var _badge: PortraitBadge
var _speaker: Label
var _role: Label
var _chapter: Label
var _count: Label
var _lines: VBoxContainer
var _prompts: HBoxContainer
var _footer: HBoxContainer
var _continue: HBoxContainer
var _done_chip: PanelContainer
var _want_dim: bool = false
var _dim_amount: float = 0.0
var _pos: String = "bottom"
var _tw: Tween

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dim = ColorRect.new()
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = DIM_SHADER
	_dim_mat = ShaderMaterial.new()
	_dim_mat.shader = sh
	_dim_mat.set_shader_parameter(&"amount", 0.0)
	_dim.material = _dim_mat
	add_child(_dim)
	_ring = Ring.new()
	add_child(_ring)
	_build_card()
	visible = false

func _build_card() -> void:
	_card = PanelContainer.new()
	_card.name = "TutorialCard"
	var sb := UiStyle.box(Color(0.08, 0.06, 0.05, 0.97), UiStyle.GOLD, 3, 16, 34, 22)
	sb.shadow_color = Color(0, 0, 0, 0.65)
	sb.shadow_size = 28
	_card.add_theme_stylebox_override(&"panel", sb)
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.custom_minimum_size = Vector2(1320, 0)
	add_child(_card)
	var row := UiStyle.hbox(28)
	_card.add_child(row)
	var who := UiStyle.vbox(6)
	who.custom_minimum_size.x = 150
	who.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(who)
	_badge = PortraitBadge.new("", 112.0)
	_badge.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	who.add_child(_badge)
	var v := UiStyle.vbox(10)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(v)
	var top := UiStyle.hbox(14)
	v.add_child(top)
	_speaker = UiStyle.bold("", UiStyle.GOLD_BRIGHT, 32)
	top.add_child(_speaker)
	_role = UiStyle.label("", &"", UiStyle.INK_DIM, 28)
	_role.size_flags_vertical = Control.SIZE_SHRINK_END
	top.add_child(_role)
	top.add_child(UiStyle.spacer(0, 0, true))
	_chapter = UiStyle.label("", &"", UiStyle.GOLD, 28)
	_chapter.add_theme_font_override(&"font", UiStyle.FONT_HEAD)
	top.add_child(_chapter)
	_count = UiStyle.label("", &"", UiStyle.INK_DIM, 28)
	top.add_child(_count)
	v.add_child(UiStyle.rule(Color(UiStyle.GOLD, 0.6)))
	_lines = UiStyle.vbox(4)
	v.add_child(_lines)
	# One row: what to press for this step, then Continue / Done, then the way out.
	_footer = UiStyle.hbox(36)
	v.add_child(_footer)
	_prompts = UiStyle.hbox(36)
	_footer.add_child(_prompts)
	_continue = _prompt_row(&"cross", "Continue", "Enter")
	_footer.add_child(_continue)
	_done_chip = UiStyle.chip("Done!", UiStyle.GOOD, 28)
	_done_chip.visible = false
	_footer.add_child(_done_chip)
	_footer.add_child(UiStyle.spacer(0, 0, true))
	_footer.add_child(_prompt_row(&"options", "Skip / leave", "P", UiStyle.INK_DIM))

## A glyph (or two, "l2+r2") with its label and keyboard key, all >= 28 px.
static func _prompt_row(glyph: StringName, text: String, key_text: String, color: Color = UiStyle.INK) -> HBoxContainer:
	var h := UiStyle.hbox(10)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for g: String in String(glyph).split("+"):
		h.add_child(ButtonGlyph.new(StringName(g), 46.0))
	var l := UiStyle.label(text, &"", color, 30)
	l.add_theme_font_override(&"font", UiStyle.FONT_BOLD)
	h.add_child(l)
	if key_text != "":
		var k := UiStyle.label("(%s)" % key_text, &"", UiStyle.INK_FAINT, 28)
		h.add_child(k)
	return h

## info: speaker, role, ring (Color), chapter, count, lines[],
## prompts [[glyph, text, key]], read (bool), pos ("bottom"|"top"|"middle"), dim (bool)
func show_step(info: Dictionary) -> void:
	_badge.initials = UiStyle.initials(UiStyle.s(info, "speaker", "?"))
	_badge.ring = info.get("ring", UiStyle.GOLD) as Color
	_speaker.text = UiStyle.s(info, "speaker")
	_role.text = UiStyle.s(info, "role")
	_chapter.text = UiStyle.s(info, "chapter")
	_count.text = UiStyle.s(info, "count")
	UiStyle.clear(_lines)
	var lines: Array = UiStyle.arr(info, "lines")
	for i: int in mini(lines.size(), 3):
		var l := UiStyle.para(str(lines[i]), UiStyle.INK, 31)
		l.custom_minimum_size.x = 1080
		_lines.add_child(l)
	UiStyle.clear(_prompts)
	for p: Variant in UiStyle.arr(info, "prompts"):
		var pa: Array = p
		_prompts.add_child(_prompt_row(StringName(str(pa[0])), str(pa[1]), str(pa[2]) if pa.size() > 2 else ""))
	_prompts.visible = _prompts.get_child_count() > 0
	_continue.visible = bool(info.get("read", false))
	_done_chip.visible = false
	_want_dim = bool(info.get("dim", false))
	_pos = UiStyle.s(info, "pos", "bottom")
	visible = true
	_place_card()
	_card.modulate.a = 0.0
	if _tw != null:
		_tw.kill()
	_tw = create_tween()
	_tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_tw.tween_property(_card, "modulate:a", 1.0, 0.22)

## Brief "Done!" before the next step replaces the card.
func flash_done() -> void:
	_done_chip.visible = true
	_continue.visible = false

func hide_panel() -> void:
	visible = false
	set_target(Rect2(), false)

func card_rect() -> Rect2:
	return _card.get_global_rect()

func is_dimming() -> bool:
	return _want_dim

## rect in this control's coordinates; empty size = no spotlight.
func set_target(rect: Rect2, round_spot: bool) -> void:
	_ring.rect = rect
	_ring.round_spot = round_spot
	var has: bool = rect.size.x > 0.0
	var hole: Rect2 = rect.grow(14.0) if has else Rect2()
	if round_spot and has:
		var r: float = maxf(rect.size.x, rect.size.y) * 0.5 + 40.0
		hole = Rect2(rect.get_center() - Vector2(r, r), Vector2(r, r) * 2.0)
	_dim_mat.set_shader_parameter(&"hole", Vector4(hole.position.x, hole.position.y, hole.size.x, hole.size.y))
	_dim_mat.set_shader_parameter(&"area", size)
	_dim_mat.set_shader_parameter(&"radius", 18.0 if not round_spot else hole.size.x * 0.5)

func _process(delta: float) -> void:
	Trace.tick("tut_panel proc")
	if not visible:
		return
	var want: float = 0.55 if _want_dim else 0.0
	_dim_amount = move_toward(_dim_amount, want, delta * 2.0)
	_dim_mat.set_shader_parameter(&"amount", _dim_amount)
	_place_card()

func _place_card() -> void:
	var area: Vector2 = size if size.x > 10.0 else get_viewport_rect().size
	var w: float = minf(_card.get_combined_minimum_size().x, area.x - 40.0)
	_card.size = Vector2(w, 0)
	var h: float = _card.get_combined_minimum_size().y
	var y: float = area.y - h - 36.0
	if _pos == "top":
		y = 24.0
	elif _pos == "middle":
		y = floorf((area.y - h) * 0.5)
	_card.position = Vector2(floorf((area.x - w) * 0.5), y)
