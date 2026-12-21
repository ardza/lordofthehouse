extends OverlayBase
## The Throne Room: one petition at a time on a parchment card, two or three
## big answers, then the result. Continue moves to the next petitioner.

var _choices: Array[Control] = []
var _petition_id: String = ""

func build() -> void:
	max_size = Vector2(1180, 920)
	header.visible = false
	title_rule.visible = false
	_show_petition()

func frame_style() -> StyleBox:
	return UiStyle.parchment_style()

func default_focus() -> Control:
	return _choices[0] if not _choices.is_empty() else null

func handle_back() -> bool:
	return false

func _heading(text: String, size_px: int = 46) -> Label:
	var l := UiStyle.label(text, &"", UiStyle.PARCH_RED, size_px)
	l.add_theme_font_override(&"font", UiStyle.FONT_HEAD)
	l.add_theme_color_override(&"font_shadow_color", Color(0, 0, 0, 0))
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l

func _ink(text: String, size_px: int = 32, color: Color = UiStyle.PARCH_INK) -> Label:
	var l := UiStyle.para(text, color, size_px)
	l.add_theme_color_override(&"font_shadow_color", Color(0, 0, 0, 0))
	return l

func _show_petition() -> void:
	UiStyle.clear(body)
	_choices.clear()
	var p: Dictionary = Game.get_pending_petition() if Game.has_pending_petition() else {}
	if p.is_empty():
		_show_quiet()
		return
	_petition_id = UiStyle.s(p, "id")
	var top := UiStyle.hbox(22)
	body.add_child(top)
	var badge := PortraitBadge.new(UiStyle.s(p, "petitioner", "?"), 96.0, UiStyle.PARCH_RED)
	badge.fill = Color(0.42, 0.28, 0.17)
	top.add_child(badge)
	var nv := UiStyle.vbox(0)
	nv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	nv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(nv)
	var who := _ink(UiStyle.s(p, "petitioner", "A petitioner"), 34)
	who.add_theme_font_override(&"font", UiStyle.FONT_BOLD)
	nv.add_child(who)
	nv.add_child(_ink("comes before the throne", 28, Color(0.40, 0.30, 0.20)))
	body.add_child(_heading(UiStyle.s(p, "title", "A Petition")))
	body.add_child(_ornament())
	var lines: Array = UiStyle.arr(p, "lines")
	for i: int in mini(lines.size(), 3):
		body.add_child(_ink(str(lines[i]), 32))
	body.add_child(UiStyle.spacer(0, 0, true))
	var choices: Array = UiStyle.arr(p, "choices")
	for i: int in choices.size():
		var c: Variant = choices[i]
		if not (c is Dictionary):
			continue
		var cd: Dictionary = c
		var card := CardButton.new()
		card.variant = &"parchment"
		var row := UiStyle.hbox(16)
		card.content.add_child(row)
		var num := _heading(str(i + 1), 34)
		num.custom_minimum_size.x = 34
		num.autowrap_mode = TextServer.AUTOWRAP_OFF
		row.add_child(num)
		var v := UiStyle.vbox(2)
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(v)
		var lab := _ink(UiStyle.s(cd, "label", "..."), 32)
		lab.add_theme_font_override(&"font", UiStyle.FONT_BOLD)
		v.add_child(lab)
		var hint: String = UiStyle.s(cd, "hint")
		if hint != "":
			v.add_child(_ink(hint, 28, Color(0.38, 0.28, 0.18)))
		card.pressed.connect(_choose.bind(i))
		body.add_child(card)
		_choices.append(card)
	if _choices.is_empty():
		_add_leave("Dismiss the petitioner")
	FocusUtil.wire_vertical(_choices)
	_parch_footer([[&"cross", "Decide"], [&"circle", "Leave"]])
	FocusUtil.focus_deferred(default_focus())

func _show_quiet() -> void:
	body.add_child(_heading("The Throne Room"))
	body.add_child(_ornament())
	body.add_child(_ink("The hall is quiet. No petitioners wait at the gate today.", 32))
	body.add_child(_ink("Enjoy it. It never lasts.", 30, Color(0.38, 0.28, 0.18)))
	body.add_child(UiStyle.spacer(0, 0, true))
	_add_leave("Leave the hall")
	FocusUtil.wire_vertical(_choices)
	_parch_footer([[&"cross", "Select"], [&"circle", "Leave"]])

func _add_leave(text: String) -> void:
	var card := CardButton.new()
	card.variant = &"parchment"
	var l := _ink(text, 32)
	l.add_theme_font_override(&"font", UiStyle.FONT_BOLD)
	card.content.add_child(l)
	card.pressed.connect(close)
	body.add_child(card)
	_choices.append(card)

func _choose(index: int) -> void:
	var res: Dictionary = Game.resolve_petition(_petition_id, index)
	Haptics.pulse(&"decree")
	AudioDirector.ui(&"decree")
	UiStyle.clear(body)
	_choices.clear()
	body.add_child(_heading("The Crown Has Spoken"))
	body.add_child(_ornament())
	var msg: String = UiStyle.s(res, "message", "It is done.")
	for line: String in msg.split("\n", false):
		body.add_child(_ink(line, 32))
	var eff: String = UiStyle.s(res, "effects_text")
	if eff != "":
		body.add_child(UiStyle.spacer(6))
		var e := _ink(eff, 30, Color(0.30, 0.24, 0.10))
		e.add_theme_font_override(&"font", UiStyle.FONT_BOLD)
		body.add_child(e)
	body.add_child(UiStyle.spacer(0, 0, true))
	var more: bool = Game.has_pending_petition()
	var card := CardButton.new()
	card.variant = &"parchment"
	var l := _ink("Next petitioner" if more else "Leave the hall", 32)
	l.add_theme_font_override(&"font", UiStyle.FONT_BOLD)
	card.content.add_child(l)
	card.pressed.connect(_show_petition if more else close)
	body.add_child(card)
	_choices.append(card)
	FocusUtil.wire_vertical(_choices)
	_parch_footer([[&"cross", "Continue"], [&"circle", "Leave"]])
	UiStyle.fade_in(body, 0.2, Vector2(0, 12))
	card.grab_focus()

func _ornament() -> Control:
	var o := Ornament.new()
	return o

func _parch_footer(items: Array) -> void:
	UiStyle.clear(footer_box)
	var pill := PanelContainer.new()
	pill.add_theme_stylebox_override(&"panel", UiStyle.box(Color(0.12, 0.09, 0.07, 0.92), Color(0, 0, 0, 0), 0, 24, 22, 8))
	pill.size_flags_horizontal = Control.SIZE_SHRINK_END
	pill.add_child(ButtonPrompt.footer(items))
	footer_box.add_child(UiStyle.spacer(0, 0, true))
	footer_box.add_child(pill)


## A thin red rule with a diamond in the middle.
class Ornament extends Control:
	func _init() -> void:
		custom_minimum_size = Vector2(0, 18)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var y: float = size.y * 0.5
		var c: Color = Color(UiStyle.PARCH_RED, 0.7)
		var mid: float = minf(size.x, 520.0) * 0.5
		draw_line(Vector2(0, y), Vector2(mid - 14, y), c, 2.0)
		draw_line(Vector2(mid + 14, y), Vector2(mid * 2.0, y), c, 2.0)
		draw_colored_polygon(PackedVector2Array([Vector2(mid, y - 8), Vector2(mid + 9, y), Vector2(mid, y + 8), Vector2(mid - 9, y)]), c)
