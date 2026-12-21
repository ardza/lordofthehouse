class_name Toast
extends PanelContainer
## One notification card: coloured edge by kind, slides in, lives 3 s, fades.
## The stack (top-right, under the resource bar) lives in the Overlays host.

const LIFETIME: float = 3.0

var text: String = ""
var kind: StringName = &"info"
var _label: Label

func setup(t: String, k: StringName) -> Toast:
	text = t
	kind = k
	return self

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(420, 0)
	var c: Color = UiStyle.kind_color(kind)
	var sb := UiStyle.box(Color(0.07, 0.06, 0.05, 0.94), Color(c, 0.65), 2, 10, 22, 14)
	sb.border_width_left = 10
	sb.border_color = c
	sb.shadow_color = Color(0, 0, 0, 0.5)
	sb.shadow_size = 10
	add_theme_stylebox_override(&"panel", sb)
	var row := UiStyle.hbox(14)
	add_child(row)
	var tag := UiStyle.bold(_tag_text(), c, 26)
	tag.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(tag)
	_label = UiStyle.para(text, UiStyle.INK, 30)
	_label.custom_minimum_size.x = 380
	_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_label)
	if text.length() > 40:
		custom_minimum_size.x = 560
	modulate.a = 0.0
	var tw: Tween = create_tween()
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.tween_property(self, "modulate:a", 1.0, 0.18)
	tw.tween_interval(LIFETIME)
	tw.tween_property(self, "modulate:a", 0.0, 0.35)
	tw.tween_callback(queue_free)

func _tag_text() -> String:
	match kind:
		&"good":
			return "+"
		&"bad":
			return "!"
		&"omen":
			return "~"
	return "i"
