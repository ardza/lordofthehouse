class_name OverlayBase
extends Control
## Base for every modal screen opened through Overlays.open(key, args).
## Subclasses override build() and optionally default_focus(), handle_back(),
## on_tab(), on_square(), on_triangle(), on_menu().
## A screen also works when instanced on its own (smoke test): it then
## frees itself on close.

var key: StringName = &""
var args: Dictionary = {}
var modal: bool = true
var closing: bool = false
## Frame size cap at the 1080p baseline; shrinks to fit at large UI scales.
var max_size: Vector2 = Vector2(1500, 900)

var frame: PanelContainer
var body: VBoxContainer
var header: HBoxContainer
var footer_box: HBoxContainer
var title_rule: ColorRect
var _backdrop: ColorRect

const VIGNETTE: Shader = preload("res://ui/shaders/vignette.gdshader")

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_backdrop = ColorRect.new()
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var mat := ShaderMaterial.new()
	mat.shader = VIGNETTE
	_backdrop.material = mat
	_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_backdrop)
	frame = PanelContainer.new()
	frame.add_theme_stylebox_override(&"panel", frame_style())
	frame.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(frame)
	var outer := UiStyle.vbox(18)
	frame.add_child(outer)
	header = UiStyle.hbox(24)
	outer.add_child(header)
	title_rule = UiStyle.rule()
	outer.add_child(title_rule)
	body = UiStyle.vbox(18)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(body)
	footer_box = UiStyle.hbox(24)
	outer.add_child(footer_box)
	resized.connect(_layout_frame)
	frame.minimum_size_changed.connect(_queue_layout)
	build()
	_layout_frame()
	_animate_in()
	focus_default.call_deferred()

## Override: fill header/body/footer.
func build() -> void:
	pass

func frame_style() -> StyleBox:
	return UiStyle.panel_style()

## Override for a sensible default.
func default_focus() -> Control:
	return FocusUtil.first_focusable(body)

func focus_default() -> void:
	if closing or not is_inside_tree():
		return
	var c: Control = default_focus()
	if c == null:
		c = FocusUtil.first_focusable(self)
	if c != null and c.is_visible_in_tree():
		c.grab_focus()

## Return true when the screen consumed Circle (e.g. closed a sub-panel).
func handle_back() -> bool:
	return false

func on_tab(_dir: int) -> bool:
	return false

func on_square() -> bool:
	return false

func on_triangle() -> bool:
	return false

func on_menu() -> bool:
	return false

func close() -> void:
	if closing:
		return
	if Overlays.owns(self):
		Overlays.close_overlay(self)
	else:
		animate_out()

## Called by Overlays: fade and free.
func animate_out() -> void:
	closing = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fo: Control = FocusUtil.remember(self)
	if fo != null and is_ancestor_of(fo):
		fo.release_focus()
	var tw: Tween = create_tween()
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.tween_property(self, "modulate:a", 0.0, 0.12)
	tw.tween_callback(queue_free)

func _animate_in() -> void:
	modulate.a = 0.0
	frame.pivot_offset = frame.size * 0.5
	frame.scale = Vector2(0.97, 0.97)
	var tw: Tween = create_tween()
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "modulate:a", 1.0, 0.16)
	tw.parallel().tween_property(frame, "scale", Vector2.ONE, 0.18)

var _layout_queued: bool = false

func _queue_layout() -> void:
	if not _layout_queued:
		_layout_queued = true
		_layout_frame.call_deferred()

func _layout_frame() -> void:
	_layout_queued = false
	if frame == null:
		return
	var avail: Vector2 = size
	if avail.x < 10.0:
		avail = get_viewport_rect().size
	var w: float = minf(max_size.x, avail.x - 48.0)
	var h: float = minf(max_size.y, avail.y - 40.0)
	frame.size = Vector2(w, h)
	frame.position = ((avail - frame.size) * 0.5).floor()
	frame.pivot_offset = frame.size * 0.5

# -------------------------------------------------------------- helpers
func set_title(title: String, subtitle: String = "") -> void:
	UiStyle.clear(header)
	var t := UiStyle.label(title, &"Heading")
	header.add_child(t)
	if subtitle != "":
		var st := UiStyle.label(subtitle, &"", UiStyle.INK_DIM, UiStyle.SIZE_BODY)
		st.size_flags_vertical = Control.SIZE_SHRINK_END
		header.add_child(st)

func set_footer(items: Array) -> void:
	UiStyle.clear(footer_box)
	var f := ButtonPrompt.footer(items)
	f.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer_box.add_child(f)

## A focusable placeholder so focus always has a home on empty screens.
func empty_card(text: String = "Nothing here yet.") -> CardButton:
	var c := CardButton.new()
	var l := UiStyle.label(text, &"", UiStyle.INK_DIM, UiStyle.SIZE_BODY)
	c.content.add_child(l)
	return c

func confirm(text: String, on_yes: Callable, yes_label: String = "Confirm", danger: bool = false) -> void:
	Overlays.open(&"confirm", {"text": text, "on_confirm": on_yes, "confirm_label": yes_label, "danger": danger})

## Short-lived result banner (message + coloured lines) at the given parent.
func result_lines(parent: Container, message: String, reactions: Array) -> void:
	UiStyle.clear(parent)
	if message != "":
		parent.add_child(UiStyle.para(message, UiStyle.INK, 30))
	for r: Variant in reactions:
		if not (r is Dictionary):
			continue
		var rd: Dictionary = r
		var delta: float = UiStyle.f(rd, "delta")
		var fac: String = UiStyle.s(rd, "faction")
		var name: String = UiStyle.humanize(fac)
		var sign_text: String = ("+%d" % roundi(delta)) if delta > 0.0 else ("%d" % roundi(delta))
		var line := UiStyle.hbox(12)
		line.add_child(UiStyle.chip("%s %s" % [name, sign_text], UiStyle.GOOD if delta > 0.0 else (UiStyle.BAD if delta < 0.0 else UiStyle.INK_DIM)))
		var txt: String = UiStyle.s(rd, "text")
		if txt != "":
			var l := UiStyle.para(txt, UiStyle.INK_DIM, 28)
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			line.add_child(l)
		parent.add_child(line)
	UiStyle.fade_in(parent, 0.2, Vector2.ZERO)
