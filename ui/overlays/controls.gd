extends OverlayBase
## Settings -> Controls: every control, by context, DualSense glyph and
## keyboard key side by side. Built from ControlsGlossary, which reads the
## live InputMap, so it always shows the real bindings.
## L1 / R1 switch context, D-pad / stick scroll, Circle back.

## Glyphs that print their own name (L1, R2, L3 ...): no caption needed
## when several share a row.
const SELF_LABELLED: Array[StringName] = [&"l1", &"r1", &"l2", &"r2", &"l3", &"r3", &"lstick", &"rstick"]
const PAD_W: int = 420
const KEY_W: int = 360

var _strip: TabStrip
var _tab: int = 0
var _list: VBoxContainer
var _scroll: ScrollContainer
var _rows: Array[Control] = []

func build() -> void:
	max_size = Vector2(1560, 960)
	set_title("Controls")
	_strip = TabStrip.new(ControlsGlossary.GROUPS)
	_strip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_strip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_strip.alignment = BoxContainer.ALIGNMENT_END
	header.add_child(_strip)
	var head := UiStyle.hbox(24)
	body.add_child(head)
	var h1 := UiStyle.label("Does", &"", UiStyle.GOLD, 30)
	h1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_pad(h1))
	var h2 := UiStyle.label("DualSense", &"", UiStyle.GOLD, 30)
	h2.custom_minimum_size.x = PAD_W
	head.add_child(h2)
	var h3 := UiStyle.label("Keyboard and mouse", &"", UiStyle.GOLD, 30)
	h3.custom_minimum_size.x = KEY_W
	head.add_child(h3)
	body.add_child(UiStyle.rule())
	_scroll = UiStyle.scroller()
	body.add_child(_scroll)
	_list = UiStyle.vbox(8)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_list)
	set_footer([[&"l1+r1", "Context"], [&"dpad_ud", "Scroll"], [&"circle", "Back"]])
	_show(int(args.get("tab", 0)))

func _pad(c: Control) -> MarginContainer:
	var m := MarginContainer.new()
	m.add_theme_constant_override(&"margin_left", 20)
	m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m.add_child(c)
	return m

func _show(i: int) -> void:
	_tab = wrapi(i, 0, ControlsGlossary.GROUPS.size())
	_strip.current = _tab
	UiStyle.clear(_list)
	_rows.clear()
	for r: Dictionary in ControlsGlossary.rows(ControlsGlossary.GROUPS[_tab]):
		var row := _row(r)
		_list.add_child(row)
		_rows.append(row)
	FocusUtil.wire_vertical(_rows)
	_scroll.scroll_vertical = 0
	if not _rows.is_empty() and is_inside_tree():
		FocusUtil.focus_deferred(_rows[0])

func _row(r: Dictionary) -> PanelContainer:
	var p := PanelContainer.new()
	p.focus_mode = Control.FOCUS_ALL
	var calm: StyleBoxFlat = UiStyle.box(Color(0.12, 0.10, 0.08, 0.55), Color(0, 0, 0, 0), 0, 10, 20, 10)
	var lit: StyleBoxFlat = UiStyle.box(UiStyle.CARD_FOCUS, UiStyle.GOLD, 2, 10, 20, 10)
	p.add_theme_stylebox_override(&"panel", calm)
	p.focus_entered.connect(p.add_theme_stylebox_override.bind(&"panel", lit))
	p.focus_exited.connect(p.add_theme_stylebox_override.bind(&"panel", calm))
	var h := UiStyle.hbox(24)
	p.add_child(h)
	var t := UiStyle.label(str(r["text"]), &"", UiStyle.INK, 30)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(t)
	var gbox := UiStyle.hbox(10)
	gbox.custom_minimum_size.x = PAD_W
	gbox.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var gl: Array = r["glyphs"]
	var names: PackedStringArray = []
	for g: Variant in gl:
		var gn := StringName(str(g))
		gbox.add_child(ButtonGlyph.new(gn, 48.0))
		if gl.size() == 1 or not SELF_LABELLED.has(gn):
			names.append(ControlsGlossary.glyph_text(gn))
	if not names.is_empty():
		var name_l := UiStyle.label(" / ".join(names), &"", UiStyle.INK_DIM, 28)
		name_l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		gbox.add_child(name_l)
	if gl.is_empty():
		gbox.add_child(UiStyle.label("-", &"", UiStyle.INK_FAINT, 28))
	h.add_child(gbox)
	var keys: String = str(r["keys"])
	var kbox := UiStyle.hbox(8)
	kbox.custom_minimum_size.x = KEY_W
	kbox.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if keys == "":
		kbox.add_child(UiStyle.label("-", &"", UiStyle.INK_FAINT, 28))
	else:
		for part: String in keys.split("  or  "):
			if kbox.get_child_count() > 0:
				kbox.add_child(UiStyle.label("or", &"", UiStyle.INK_FAINT, 28))
			kbox.add_child(UiStyle.chip(part, UiStyle.GOLD_BRIGHT, 30))
	h.add_child(kbox)
	return p

func on_tab(dir: int) -> bool:
	AudioDirector.ui(&"page")
	_show(_tab + dir)
	return true

func default_focus() -> Control:
	return _rows[0] if not _rows.is_empty() else null
