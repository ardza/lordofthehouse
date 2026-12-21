extends OverlayBase
## The opening crisis card (Game.get_crisis()). args may override: name, lines.

var _ok: Button

func build() -> void:
	max_size = Vector2(1100, 640)
	var cr: Dictionary = Game.get_crisis()
	for k: String in ["name", "lines", "days_left"]:
		if args.has(k):
			cr[k] = args[k]
	set_title("A Crisis at the Start")
	var name_l := UiStyle.label(UiStyle.s(cr, "name", "Troubled Times"), &"", Color(0.95, 0.55, 0.40), 44)
	name_l.add_theme_font_override(&"font", UiStyle.FONT_HEAD)
	name_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(name_l)
	var lines: Array = UiStyle.arr(cr, "lines")
	if lines.is_empty():
		lines = ["The realm you inherit is not at peace."]
	for i: int in mini(lines.size(), 3):
		body.add_child(UiStyle.para(str(lines[i]), UiStyle.INK, 32))
	var days: int = int(UiStyle.f(cr, "days_left", 0.0))
	if days > 0:
		body.add_child(UiStyle.chip("Lasts about %d more days" % days, UiStyle.GOLD))
	body.add_child(UiStyle.spacer(0, 0, true))
	_ok = Button.new()
	_ok.text = "We will endure"
	_ok.custom_minimum_size = Vector2(420, 78)
	_ok.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_ok.pressed.connect(close)
	body.add_child(_ok)
	FocusUtil.wire_vertical([_ok] as Array[Control])
	set_footer([[&"cross", "Continue"]])
	Haptics.pulse(&"bad", 0.6)

func frame_style() -> StyleBox:
	var s := UiStyle.panel_style()
	s.border_color = Color(0.70, 0.30, 0.18)
	s.set_border_width_all(3)
	return s

func default_focus() -> Control:
	return _ok
