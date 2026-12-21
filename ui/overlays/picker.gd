extends OverlayBase
## Pick one option from a short list.
## args: title, subtitle, options: [{label, hint, value, disabled, reason}],
##       on_pick: Callable(value: Variant)

var _items: Array[Control] = []

func build() -> void:
	max_size = Vector2(1000, 860)
	set_title(UiStyle.s(args, "title", "Choose"), UiStyle.s(args, "subtitle"))
	var sc := UiStyle.scroller()
	body.add_child(sc)
	var list := UiStyle.vbox(12)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(list)
	for o: Variant in UiStyle.arr(args, "options"):
		if not (o is Dictionary):
			continue
		var od: Dictionary = o
		var card := CardButton.new()
		card.content.add_child(UiStyle.bold(UiStyle.s(od, "label", "?"), UiStyle.INK, 32))
		var hint: String = UiStyle.s(od, "hint")
		if hint != "":
			card.content.add_child(UiStyle.para(hint, UiStyle.INK_DIM, 28))
		card.disabled = bool(od.get("disabled", false))
		if card.disabled and UiStyle.s(od, "reason") != "":
			card.content.add_child(UiStyle.para(UiStyle.s(od, "reason"), UiStyle.BAD, 28))
		card.pressed.connect(_pick.bind(od.get("value", UiStyle.s(od, "label"))))
		list.add_child(card)
		_items.append(card)
	if _items.is_empty():
		var e := empty_card()
		e.pressed.connect(close)
		list.add_child(e)
		_items.append(e)
	FocusUtil.wire_vertical(_items)
	set_footer([[&"cross", "Choose"], [&"circle", "Cancel"]])

func default_focus() -> Control:
	return _items[0] if not _items.is_empty() else null

func _pick(value: Variant) -> void:
	AudioDirector.ui(&"confirm")
	var cb: Variant = args.get("on_pick", null)
	close()
	if cb is Callable and (cb as Callable).is_valid():
		(cb as Callable).call(value)
