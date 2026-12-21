class_name ButtonPrompt
extends HBoxContainer
## Glyph + label, e.g. [Cross] Select. Use ButtonPrompt.footer() for the
## prompt strip at the bottom of every screen.

var glyph: ButtonGlyph
var text_label: Label

func _init(g: StringName = &"cross", text: String = "", px: float = 40.0) -> void:
	add_theme_constant_override(&"separation", 10)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var names: PackedStringArray = String(g).split("+")
	for n: String in names:
		glyph = ButtonGlyph.new(StringName(n), px)
		add_child(glyph)
	text_label = UiStyle.label(text, &"", UiStyle.INK, UiStyle.SIZE_SMALL)
	text_label.add_theme_font_override(&"font", UiStyle.FONT_BOLD)
	add_child(text_label)

func set_text(t: String) -> void:
	text_label.text = t

## items: [[&"cross", "Select"], [&"circle", "Back"], ...]
static func footer(items: Array, align: BoxContainer.AlignmentMode = BoxContainer.ALIGNMENT_END) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 40)
	row.alignment = align
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for it: Variant in items:
		if it is Array and (it as Array).size() >= 2:
			var a: Array = it
			row.add_child(ButtonPrompt.new(StringName(str(a[0])), str(a[1])))
	return row
