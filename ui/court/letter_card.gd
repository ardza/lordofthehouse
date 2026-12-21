class_name LetterCard
extends CardButton
## One sealed letter on the docket table: wax seal, title, sender, a one-line
## summary, an urgency ribbon and the days it can wait.

var letter: Dictionary = {}

func _init(l: Dictionary = {}) -> void:
	super._init()
	letter = l
	variant = &"parchment"
	custom_minimum_size = Vector2(0, 170)
	var row := UiStyle.hbox(20)
	content.add_child(row)
	row.add_child(WaxSeal.new(UiStyle.dict(l, "seal"), 92.0, UiStyle.s(l, "id")))
	var v := UiStyle.vbox(2)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(v)
	var t := UiStyle.label(UiStyle.s(l, "title", "A Letter"), &"", UiStyle.PARCH_RED, 32)
	t.add_theme_font_override(&"font", UiStyle.FONT_HEAD)
	t.add_theme_color_override(&"font_shadow_color", Color(0, 0, 0, 0))
	t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	t.max_lines_visible = 2
	v.add_child(t)
	if UiStyle.s(l, "sender") != "":
		var from: String = "From " + UiStyle.s(l, "sender")
		var sn: String = UiStyle.s(l, "seal_name")
		if sn != "" and not from.contains(sn):
			from += "  ·  " + sn
		var s := _ink(from, 28, Color(0.36, 0.26, 0.17))
		s.add_theme_font_override(&"font", UiStyle.FONT_BOLD)
		v.add_child(s)
	if UiStyle.s(l, "summary") != "":
		var sm := _ink(UiStyle.s(l, "summary"), 28, UiStyle.PARCH_INK)
		sm.max_lines_visible = 2
		v.add_child(sm)
	var side := UiStyle.vbox(8)
	side.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(side)
	var urg: String = UiStyle.s(l, "urgency", "normal")
	if urg in ["urgent", "pressing"]:
		var rc: Color = Color(0.62, 0.08, 0.06) if urg == "urgent" else Color(0.72, 0.42, 0.06)
		var rib := PanelContainer.new()
		rib.add_theme_stylebox_override(&"panel", UiStyle.box(rc, rc.darkened(0.3), 2, 4, 14, 4))
		rib.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var rl := UiStyle.label("URGENT" if urg == "urgent" else "PRESSING", &"", Color(1, 0.93, 0.85), 26)
		rl.add_theme_font_override(&"font", UiStyle.FONT_BOLD)
		rib.add_child(rl)
		side.add_child(rib)
	if UiStyle.s(l, "status") == "ignored":
		modulate = Color(0.82, 0.78, 0.72)
		var al := _ink("Set aside", 28, Color(0.40, 0.29, 0.18))
		al.add_theme_font_override(&"font", UiStyle.FONT_BOLD)
		al.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		side.add_child(al)
	var days: int = int(UiStyle.f(l, "days_left", -1.0))
	if days >= 0:
		var dl := _ink("Today!" if days == 0 else ("%d day left" % days if days == 1 else "%d days left" % days), 28,
			UiStyle.PARCH_RED if days <= 2 else Color(0.36, 0.26, 0.17))
		dl.add_theme_font_override(&"font", UiStyle.FONT_BOLD)
		dl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		side.add_child(dl)

static func _ink(text: String, px: int, color: Color) -> Label:
	var l := UiStyle.para(text, color, px)
	l.add_theme_color_override(&"font_shadow_color", Color(0, 0, 0, 0))
	return l
