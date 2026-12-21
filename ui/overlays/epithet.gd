extends OverlayBase
## "The realm names you…": the once-per-reign naming ceremony. The house
## banner unfurls, a horn sounds and the ruler's permanent epithet is carved
## out letter by letter; then the deed it was earned for and what it does.
## A name forced on the ruler (the Craven, the Butcher) plays in a darker key.
## args: {} reads Game.get_epithet(); {"epithet": {...}} shows that one instead.

var _name_label: Label
var _reveal: Tween
var _revealed: bool = false
var _btn: Button
var _after: Array[Control] = []
var _badge: SigilBadge
var _shame: bool = false

func build() -> void:
	max_size = Vector2(1500, 1000)
	header.visible = false
	title_rule.visible = false
	var dim := ColorRect.new()
	dim.color = Color(0.01, 0.008, 0.006, 0.82)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	move_child(dim, 1)
	var info: Dictionary = UiStyle.dict(args, "epithet")
	if info.is_empty():
		info = CourtApi.epithet_info()
	_shame = UiStyle.s(info, "tone") == "shame"
	var col := UiStyle.vbox(14)
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(col)
	# Banner, free-positioned inside a holder so it can unfurl.
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(220, 330)
	holder.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.clip_contents = true
	col.add_child(holder)
	_badge = SigilBadge.new()
	_badge.shape = &"banner"
	_badge.set_sigil(UiStyle.dict(Game.get_player_house(), "sigil"))
	if _shame:
		_badge.primary = _badge.primary.darkened(0.45)
		_badge.secondary = _badge.secondary.darkened(0.35)
	_badge.custom_minimum_size = Vector2(220, 330)
	_badge.size = Vector2(220, 330)
	_badge.position = Vector2(0, -330)
	holder.add_child(_badge)
	var intro_text: String = "The taverns have a new name for you…" if _shame else "The realm names you…"
	var intro := UiStyle.italic_label(intro_text, Color(0.85, 0.55, 0.50) if _shame else UiStyle.INK_DIM, 34)
	intro.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(intro)
	var styled: String = UiStyle.s(info, "styled")
	var ep: String = UiStyle.s(info, "name", "the Unnamed")
	var ruler: String = styled.replace(ep, "").strip_edges() if styled != "" else ""
	if ruler != "":
		var rl := UiStyle.label(ruler, &"", UiStyle.INK, 46)
		rl.add_theme_font_override(&"font", UiStyle.FONT_HEAD)
		rl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(rl)
	_name_label = UiStyle.label(ep.to_upper(), &"", Color(0.78, 0.30, 0.26) if _shame else UiStyle.GOLD_BRIGHT, 92)
	_name_label.add_theme_font_override(&"font", UiStyle.FONT_HEAD)
	_name_label.add_theme_constant_override(&"outline_size", 10)
	_name_label.add_theme_color_override(&"font_outline_color", Color(0, 0, 0, 0.9))
	_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_name_label.visible_characters = 0
	col.add_child(_name_label)
	col.add_child(_ornament())
	if UiStyle.s(info, "reason") != "":
		var rs := UiStyle.para(UiStyle.s(info, "reason"), UiStyle.INK, 34)
		rs.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		rs.max_lines_visible = 2
		col.add_child(rs)
		_after.append(rs)
	if UiStyle.s(info, "flavor") != "":
		var fl := UiStyle.italic_label(UiStyle.s(info, "flavor"), Color(0.85, 0.55, 0.50) if _shame else UiStyle.GOLD_BRIGHT, 30)
		fl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(fl)
		_after.append(fl)
	var when: String = UiStyle.s(info, "date_text")
	if when != "":
		var wl := UiStyle.label("Named on " + when, &"", UiStyle.INK_DIM, 28)
		wl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(wl)
		_after.append(wl)
	var fx: Array = UiStyle.arr(info, "effects")
	if not fx.is_empty():
		var row := UiStyle.hbox(12)
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		col.add_child(row)
		for e: Variant in fx:
			row.add_child(CourtApi.effect_chip(e))
		_after.append(row)
	if not _shame:
		var forever := UiStyle.italic_label("It is yours until the end of your reign.", UiStyle.INK_FAINT, 28)
		forever.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(forever)
		_after.append(forever)
	else:
		var forever2 := UiStyle.italic_label("Names like this do not wash off.", UiStyle.INK_FAINT, 28)
		forever2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(forever2)
		_after.append(forever2)
	var brow := UiStyle.hbox(0)
	brow.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_child(brow)
	_btn = Button.new()
	_btn.text = "Continue"
	_btn.custom_minimum_size = Vector2(360, 72)
	_btn.pressed.connect(_on_continue)
	brow.add_child(_btn)
	for c: Control in _after:
		c.modulate.a = 0.0
	_btn.modulate.a = 0.35
	set_footer([[&"cross", "Continue"]])
	_play()

func default_focus() -> Control:
	return _btn

func frame_style() -> StyleBox:
	return StyleBoxEmpty.new()

func _ornament() -> Control:
	var r := UiStyle.rule(Color(0.78, 0.30, 0.26) if _shame else UiStyle.GOLD, 3)
	r.custom_minimum_size = Vector2(520, 3)
	r.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	return r

func _play() -> void:
	AudioDirector.sfx_2d(&"horn")
	Haptics.pulse(&"horn")
	_reveal = create_tween()
	_reveal.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_reveal.tween_interval(0.3)
	_reveal.tween_property(_badge, "position", Vector2.ZERO, 1.1).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_reveal.tween_interval(0.5)
	var n: int = _name_label.text.length()
	for i: int in n:
		_reveal.tween_callback(func() -> void:
			_name_label.visible_characters = i + 1
			if _name_label.text[i] != " ":
				Haptics.pulse(&"tick"))
		_reveal.tween_interval(0.13 if _name_label.text[i] != " " else 0.05)
	_reveal.tween_callback(_finish_reveal)

func _finish_reveal() -> void:
	if _revealed:
		return
	_revealed = true
	if _reveal != null and _reveal.is_valid():
		_reveal.kill()
	_badge.position = Vector2.ZERO
	_name_label.visible_characters = -1
	Haptics.pulse(&"decree")
	AudioDirector.ui(&"decree")
	if not _shame:
		AudioDirector.sfx_2d(&"cheer")
	var tw: Tween = create_tween()
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	for c: Control in _after:
		tw.tween_property(c, "modulate:a", 1.0, 0.35)
	tw.tween_property(_btn, "modulate:a", 1.0, 0.2)

func _on_continue() -> void:
	if not _revealed:
		_finish_reveal()
		return
	close()

## Circle hurries the reveal along but never skips the moment entirely.
func handle_back() -> bool:
	if not _revealed:
		_finish_reveal()
		return true
	return false

func is_revealed() -> bool:
	return _revealed
