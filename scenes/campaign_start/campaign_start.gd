extends Control
## New campaign wizard, 100% controller:
##   1 House name  2 Land name (both LetterWheel + Randomize)
##   3 Sigil (emblem + colours)  4 Boon  5 Seal
## R1 / Options = next, L1 / Circle = previous (on the name steps the wheel
## owns L1/R1/Circle; Circle on an empty name goes back a step, or to the
## main menu from the house name).

const STEP_NAMES: PackedStringArray = ["House", "Land", "Sigil", "Boon", "Seal"]
const STEP_HOUSE: int = 0
const STEP_LAND: int = 1
const STEP_SIGIL: int = 2
const STEP_BOON: int = 3
const STEP_SEAL: int = 4
const TINCTURES: Array = [
	["Crimson", Color(0.64, 0.09, 0.11)], ["Azure", Color(0.11, 0.27, 0.62)],
	["Forest", Color(0.10, 0.38, 0.19)], ["Sable", Color(0.09, 0.09, 0.10)],
	["Purpure", Color(0.40, 0.16, 0.46)], ["Tenné", Color(0.74, 0.38, 0.10)],
	["Sanguine", Color(0.42, 0.07, 0.09)], ["Murrey", Color(0.52, 0.13, 0.32)],
	["Or", Color(0.88, 0.68, 0.20)], ["Argent", Color(0.90, 0.90, 0.86)],
]
const BOON_IDS: Array[String] = ["coin_charter", "iron_oath", "hearth_harvest", "shadows_whispers"]
const BOON_ICONS: Dictionary = {"coin_charter": &"gold", "iron_oath": &"iron", "hearth_harvest": &"food", "shadows_whispers": &"order"}
const BOON_FALLBACK: Dictionary = {
	"coin_charter": {"name": "Coin Charter", "desc": "Merchants trust your seal. Trade flows and taxes come easier.", "funds_text": "Gold 600  ·  Food 300  ·  Lumber 200"},
	"iron_oath": {"name": "Iron Oath", "desc": "Sworn swords answer your call. Your levies start drilled and armed.", "funds_text": "Gold 300  ·  Iron 150  ·  Manpower 120"},
	"hearth_harvest": {"name": "Hearth and Harvest", "desc": "Full granaries and fat cattle. Your people start fed and content.", "funds_text": "Gold 350  ·  Food 700  ·  Fun +10"},
	"shadows_whispers": {"name": "Shadows and Whispers", "desc": "You know things about people. A spymaster already serves you.", "funds_text": "Gold 400  ·  One secret known"},
}

var step: int = 0
var house_name: String = ""
## The player's land and seat (the capital), e.g. "Wexbury".
var land_name: String = ""
var emblem: String = "stag"
var primary_idx: int = 0
var secondary_idx: int = 8
var boon_id: String = "coin_charter"

var _stage: VBoxContainer
var _pills: HBoxContainer
var _footer: HBoxContainer
var _preview_banner: SigilBadge
var _preview_name: Label
var _preview_land: Label
var _preview_desc: Label
var _preview_boon: Label
var _wheel: LetterWheel
var _default: Control
var _carousel: EmblemCarousel
var _p_swatches: Array[Control] = []
var _s_swatches: Array[Control] = []
var _p_name: Label
var _s_name: Label
var _margin: MarginContainer
var _preview_panel: Control
var _compact: bool = false
var _land_rng := RandomNumberGenerator.new()

func _ready() -> void:
	_land_rng.randomize()
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(MenuBackdrop.new())
	var margin := MarginContainer.new()
	_margin = margin
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 72)
	margin.add_theme_constant_override(&"margin_top", 44)
	margin.add_theme_constant_override(&"margin_bottom", 36)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(margin)
	var col := UiStyle.vbox(16)
	margin.add_child(col)
	var top := UiStyle.hbox(24)
	col.add_child(top)
	top.add_child(UiStyle.label("Found Your House", &"Heading"))
	top.add_child(UiStyle.spacer(0, 0, true))
	_pills = UiStyle.hbox(10)
	_pills.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(_pills)
	col.add_child(UiStyle.rule())
	var main := UiStyle.hbox(36)
	main.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(main)
	var stage_panel := PanelContainer.new()
	stage_panel.add_theme_stylebox_override(&"panel", UiStyle.box(Color(0.05, 0.04, 0.04, 0.72), UiStyle.PANEL_EDGE, 1, 14, 36, 26))
	stage_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main.add_child(stage_panel)
	_stage = UiStyle.vbox(16)
	stage_panel.add_child(_stage)
	_preview_panel = _build_preview()
	main.add_child(_preview_panel)
	_footer = UiStyle.hbox(0)
	col.add_child(_footer)
	AudioDirector.play_music(&"menu")
	resized.connect(_adapt)
	_go(0)
	_adapt()

## Large UI scales leave ~1480 px of width: tighten everything to fit.
func _adapt() -> void:
	var w: float = size.x if size.x > 10.0 else get_viewport_rect().size.x
	_compact = w < 1750.0
	for side: String in ["left", "right"]:
		_margin.add_theme_constant_override("margin_" + side, 32 if _compact else 72)
	_preview_panel.custom_minimum_size.x = 300 if _compact else 440
	_preview_banner.custom_minimum_size = Vector2(260, 300) if _compact else Vector2(380, 420)
	_stage.add_theme_constant_override(&"separation", 10 if _compact else 16)
	if _wheel != null:
		_wheel.set_compact(_compact)
	if _carousel != null:
		_carousel.set_compact(_compact)
	for sw: Control in _p_swatches + _s_swatches:
		sw.custom_minimum_size = Vector2(60, 60) if _compact else Vector2(72, 72)

func _build_preview() -> Control:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override(&"panel", UiStyle.box(Color(0.05, 0.04, 0.04, 0.72), UiStyle.PANEL_EDGE, 1, 14, 28, 24))
	p.custom_minimum_size.x = 440
	var v := UiStyle.vbox(10)
	p.add_child(v)
	_preview_banner = SigilBadge.new()
	_preview_banner.shape = &"banner"
	_preview_banner.custom_minimum_size = Vector2(380, 420)
	_preview_banner.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(_preview_banner)
	_preview_name = UiStyle.label("", &"Heading")
	_preview_name.add_theme_font_size_override(&"font_size", 40)
	_preview_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_preview_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_preview_name)
	_preview_land = UiStyle.label("", &"", UiStyle.GOLD, 30)
	_preview_land.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_preview_land.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_preview_land)
	_preview_desc = UiStyle.label("", &"", UiStyle.INK_DIM, 28)
	_preview_desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_preview_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_preview_desc)
	_preview_boon = UiStyle.label("", &"", UiStyle.GOLD, 28)
	_preview_boon.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_preview_boon.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_preview_boon)
	return p

func _primary() -> Color:
	return TINCTURES[primary_idx][1]

func _secondary() -> Color:
	return TINCTURES[secondary_idx][1]

func _tname(i: int) -> String:
	return str(TINCTURES[i][0])

func _update_preview() -> void:
	_preview_banner.emblem = emblem
	_preview_banner.primary = _primary()
	_preview_banner.secondary = _secondary()
	_preview_name.text = "House " + (house_name if house_name != "" else "…")
	_preview_land.text = ("of " + land_name) if land_name != "" else ("of …" if step >= STEP_LAND else "")
	_preview_desc.text = "%s, %s on %s" % [SigilBadge.emblem_name(emblem), _tname(secondary_idx), _tname(primary_idx)]
	_preview_boon.text = boon_name(boon_id) if step >= STEP_BOON else ""

# --------------------------------------------------------------- steps
func _go(new_step: int) -> void:
	step = clampi(new_step, 0, STEP_NAMES.size() - 1)
	UiStyle.clear(_stage)
	_wheel = null
	_carousel = null
	_p_swatches.clear()
	_s_swatches.clear()
	_default = null
	match step:
		STEP_HOUSE:
			_build_name()
		STEP_LAND:
			_build_land()
		STEP_SIGIL:
			_build_sigil()
		STEP_BOON:
			_build_boon()
		STEP_SEAL:
			_build_seal()
	_refresh_pills()
	_update_preview()
	UiStyle.fade_in(_stage, 0.18, Vector2(24, 0))
	if _default != null:
		FocusUtil.focus_deferred(_default)

func _refresh_pills() -> void:
	UiStyle.clear(_pills)
	for i: int in STEP_NAMES.size():
		var on: bool = i == step
		var done: bool = i < step
		var c: Color = UiStyle.GOLD_BRIGHT if on else (UiStyle.GOLD if done else UiStyle.INK_FAINT)
		var chip := UiStyle.chip("%d  %s" % [i + 1, STEP_NAMES[i]], c, 28)
		if not on:
			chip.modulate = Color(1, 1, 1, 0.75)
		_pills.add_child(chip)
	UiStyle.clear(_footer)
	var items: Array = []
	match step:
		STEP_HOUSE, STEP_LAND:
			items = [[&"cross", "Letter"], [&"circle", "Erase"], [&"triangle", "Randomize"], [&"l1+r1", "Rows"], [&"options", "Done"]]
		STEP_SIGIL:
			items = [[&"dpad", "Choose"], [&"cross", "Select"], [&"r1", "Next"], [&"circle", "Back"]]
		STEP_BOON:
			items = [[&"dpad", "Choose"], [&"cross", "Take this boon"], [&"circle", "Back"]]
		STEP_SEAL:
			items = [[&"cross", "Seal"], [&"circle", "Back"]]
	var f := ButtonPrompt.footer(items)
	f.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_footer.add_child(f)

func _step_title(t: String, sub: String) -> void:
	_stage.add_child(UiStyle.label(t, &"SubHeading"))
	_stage.add_child(UiStyle.label(sub, &"", UiStyle.INK_DIM, 30))

func _build_name() -> void:
	_step_title("Name your House", "Your name will fly on every banner in the realm.")
	_add_wheel("House", house_name, Callable(), "Your house needs a name.")
	_wheel.name_changed.connect(_on_house_changed)
	_wheel.name_confirmed.connect(_on_house_confirmed)
	_wheel.back_requested.connect(_back_to_menu)

func _build_land() -> void:
	_step_title("Name your Land", "Your seat and the country around it. Lords will swear by it.")
	if land_name == "":
		land_name = PlaceNames.generate(_land_rng, house_name)
	_add_wheel("", land_name, _land_pool, "Your land needs a name.")
	_wheel.name_changed.connect(_on_land_changed)
	_wheel.name_confirmed.connect(_on_land_confirmed)
	_wheel.back_requested.connect(_prev)

func _add_wheel(prefix: String, start: String, pool: Callable, empty_msg: String) -> void:
	_wheel = (load("res://ui/widgets/letter_wheel.tscn") as PackedScene).instantiate() as LetterWheel
	_wheel.prefix = prefix
	_wheel.random_pool = pool
	_wheel.empty_message = empty_msg
	_wheel.show_randomize = true
	_stage.add_child(_wheel)
	_wheel.set_text(start)
	_default = _wheel._keys[0]
	_wheel.set_compact(_compact)

func _on_house_changed(t: String) -> void:
	house_name = t
	_update_preview()

func _on_house_confirmed(t: String) -> void:
	house_name = t
	_go(STEP_LAND)

func _on_land_changed(t: String) -> void:
	land_name = t
	_update_preview()

func _on_land_confirmed(t: String) -> void:
	land_name = t
	_go(STEP_SIGIL)

## Randomize on the land step: grounded place names, never the house name.
func _land_pool() -> Array[String]:
	var out: Array[String] = []
	for n: String in PlaceNames.pool():
		if n.to_lower() != house_name.to_lower():
			out.append(n)
	return out

func _build_sigil() -> void:
	_step_title("Choose your Sigil", "An emblem and two colours. Choose well; enemies will learn them.")
	_stage.add_child(UiStyle.spacer(4))
	var eh := UiStyle.hbox(16)
	_stage.add_child(eh)
	eh.add_child(UiStyle.label("Emblem", &"", UiStyle.GOLD, 30))
	var en := UiStyle.bold(SigilBadge.emblem_name(emblem), UiStyle.INK, 30)
	eh.add_child(en)
	_carousel = EmblemCarousel.new()
	_carousel.set_emblem(emblem)
	_carousel.set_compact(_compact)
	_carousel.set_colors(_primary(), _secondary())
	_carousel.changed.connect(func(e: String) -> void:
		emblem = e
		en.text = SigilBadge.emblem_name(e)
		_update_preview())
	_stage.add_child(_carousel)
	_p_name = _swatch_header("Field")
	var prow := _swatch_row(_p_swatches, primary_idx, true)
	_s_name = _swatch_header("Emblem colour")
	var srow := _swatch_row(_s_swatches, secondary_idx, false)
	_stage.add_child(UiStyle.spacer(6))
	var next := Button.new()
	next.text = "Continue"
	next.custom_minimum_size = Vector2(340, 72)
	next.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	next.pressed.connect(_next)
	_stage.add_child(next)
	_refresh_swatch_names()
	# focus wiring: carousel -> primary row -> secondary row -> continue
	FocusUtil.wire_horizontal(_p_swatches, false, _carousel, _s_swatches[secondary_idx])
	FocusUtil.wire_horizontal(_s_swatches, false, _p_swatches[primary_idx], next)
	FocusUtil.link(_carousel, SIDE_BOTTOM, _p_swatches[primary_idx])
	FocusUtil.link(_carousel, SIDE_TOP, _carousel)
	FocusUtil.link(_carousel, SIDE_LEFT, _carousel)
	FocusUtil.link(_carousel, SIDE_RIGHT, _carousel)
	FocusUtil.wire_vertical([next] as Array[Control], false, null, null)
	FocusUtil.link(next, SIDE_TOP, _s_swatches[secondary_idx])
	_default = _carousel
	prow.set_meta(&"row", true)
	srow.set_meta(&"row", true)

func _swatch_header(t: String) -> Label:
	var h := UiStyle.hbox(16)
	_stage.add_child(h)
	h.add_child(UiStyle.label(t, &"", UiStyle.GOLD, 30))
	var n := UiStyle.bold("", UiStyle.INK, 30)
	h.add_child(n)
	return n

func _swatch_row(store: Array[Control], current: int, is_primary: bool) -> HBoxContainer:
	var row := UiStyle.hbox(6)
	_stage.add_child(row)
	for i: int in TINCTURES.size():
		var sw := ColorSwatch.new(TINCTURES[i][1], i)
		if _compact:
			sw.custom_minimum_size = Vector2(60, 60)
		sw.selected = i == current
		sw.focus_entered.connect(_on_swatch.bind(i, is_primary))
		sw.chosen.connect(func(_i: int) -> void:
			AudioDirector.ui(&"confirm")
			var below: Control = _s_swatches[secondary_idx] if is_primary else _stage.get_child(_stage.get_child_count() - 1) as Control
			below.grab_focus())
		row.add_child(sw)
		store.append(sw)
	return row

func _on_swatch(i: int, is_primary: bool) -> void:
	if is_primary:
		primary_idx = i
	else:
		secondary_idx = i
	for s: Control in _p_swatches:
		(s as ColorSwatch).selected = (s as ColorSwatch).index == primary_idx
	for s2: Control in _s_swatches:
		(s2 as ColorSwatch).selected = (s2 as ColorSwatch).index == secondary_idx
	if _carousel != null:
		_carousel.set_colors(_primary(), _secondary())
		FocusUtil.link(_carousel, SIDE_BOTTOM, _p_swatches[primary_idx])
	for s3: Control in _p_swatches:
		FocusUtil.link(s3, SIDE_BOTTOM, _s_swatches[secondary_idx])
	for s4: Control in _s_swatches:
		FocusUtil.link(s4, SIDE_TOP, _p_swatches[primary_idx])
	var next: Control = _stage.get_child(_stage.get_child_count() - 1) as Control
	if next != null:
		FocusUtil.link(next, SIDE_TOP, _s_swatches[secondary_idx])
	_refresh_swatch_names()
	_update_preview()

func _refresh_swatch_names() -> void:
	if _p_name != null:
		_p_name.text = _tname(primary_idx)
	if _s_name != null:
		_s_name.text = _tname(secondary_idx)
		var clash: bool = primary_idx == secondary_idx
		_s_name.text += "   (same as the field)" if clash else ""
		_s_name.add_theme_color_override(&"font_color", UiStyle.BAD if clash else UiStyle.INK)

static func boon_def(id: String) -> Dictionary:
	var d: Dictionary = Data.get_def("boons", id)
	if not d.is_empty():
		return d
	var fb: Dictionary = BOON_FALLBACK.get(id, {})
	return fb.duplicate()

static func boon_name(id: String) -> String:
	return UiStyle.s(boon_def(id), "name", UiStyle.humanize(id))

static func boon_funds(d: Dictionary) -> String:
	for k: String in ["funds_text", "effects_text", "start_text", "summary"]:
		if UiStyle.s(d, k) != "" and not (d.get(k) is Dictionary):
			return UiStyle.s(d, k)
	for k2: String in ["start_resources", "starting_resources", "resources", "start", "funds"]:
		var v: Variant = d.get(k2, null)
		if v is Dictionary:
			var parts: PackedStringArray = []
			for rk: Variant in (v as Dictionary).keys():
				var amount: Variant = (v as Dictionary)[rk]
				if amount is int or amount is float:
					parts.append("%s %s" % [UiStyle.humanize(str(rk)), UiStyle.fmt_num(float(amount))])
			if not parts.is_empty():
				return "  ·  ".join(parts)
	return ""

func _boon_ids() -> Array[String]:
	var ids: Array[String] = []
	for d: Dictionary in Data.table("boons"):
		var id: String = UiStyle.s(d, "id")
		if id != "":
			ids.append(id)
	return ids if not ids.is_empty() else BOON_IDS.duplicate()

func _build_boon() -> void:
	_step_title("Choose a Boon", "Every house begins with one advantage.")
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override(&"h_separation", 18)
	grid.add_theme_constant_override(&"v_separation", 18)
	_stage.add_child(grid)
	var cards: Array[Control] = []
	for id: String in _boon_ids():
		var d: Dictionary = boon_def(id)
		var card := CardButton.new()
		card.custom_minimum_size.y = 250
		card.selected = id == boon_id
		var top := UiStyle.hbox(16)
		card.content.add_child(top)
		top.add_child(ResourceIcon.new(BOON_ICONS.get(id, &"gold") as StringName, 56.0))
		top.add_child(UiStyle.bold(UiStyle.s(d, "name", UiStyle.humanize(id)), UiStyle.GOLD_BRIGHT, 36))
		card.content.add_child(UiStyle.spacer(4))
		var desc := UiStyle.para(UiStyle.s(d, "desc", UiStyle.s(d, "description")), UiStyle.INK, 30)
		desc.max_lines_visible = 2
		card.content.add_child(desc)
		var funds: String = boon_funds(d)
		if funds != "":
			card.content.add_child(UiStyle.spacer(4))
			card.content.add_child(UiStyle.para(funds, UiStyle.GOLD, 28))
		card.focus_entered.connect(func() -> void:
			boon_id = id
			_update_preview_boon())
		card.pressed.connect(func() -> void:
			boon_id = id
			AudioDirector.ui(&"confirm")
			_go(STEP_SEAL))
		grid.add_child(card)
		cards.append(card)
		if id == boon_id:
			_default = card
	FocusUtil.wire_grid(cards, 2, false)
	if _default == null and not cards.is_empty():
		_default = cards[0]

func _update_preview_boon() -> void:
	_preview_boon.text = boon_name(boon_id)

func _build_seal() -> void:
	_step_title("Seal the Charter", "Look it over. Once sealed, the realm will know your name.")
	var card := PanelContainer.new()
	card.add_theme_stylebox_override(&"panel", UiStyle.box(UiStyle.CARD, UiStyle.GOLD, 2, 12, 30, 24))
	_stage.add_child(card)
	var row := UiStyle.hbox(30)
	card.add_child(row)
	var badge := SigilBadge.new()
	badge.custom_minimum_size = Vector2(190, 220)
	badge.emblem = emblem
	badge.primary = _primary()
	badge.secondary = _secondary()
	row.add_child(badge)
	var v := UiStyle.vbox(10)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(v)
	v.add_child(UiStyle.label("House " + house_name, &"Heading"))
	v.add_child(UiStyle.bold("Seat: " + land_name, UiStyle.GOLD, 32))
	v.add_child(UiStyle.label("%s, %s on %s" % [SigilBadge.emblem_name(emblem), _tname(secondary_idx), _tname(primary_idx)], &"", UiStyle.INK, 30))
	var bd: Dictionary = boon_def(boon_id)
	v.add_child(UiStyle.bold("Boon: " + UiStyle.s(bd, "name", boon_id), UiStyle.GOLD_BRIGHT, 32))
	var funds: String = boon_funds(bd)
	if funds != "":
		v.add_child(UiStyle.para(funds, UiStyle.INK_DIM, 28))
	_stage.add_child(UiStyle.spacer(0, 0, true))
	var seal := Button.new()
	seal.text = "Seal the Charter"
	seal.custom_minimum_size = Vector2(440, 84)
	seal.add_theme_font_size_override(&"font_size", 38)
	seal.add_theme_color_override(&"font_color", UiStyle.GOLD_BRIGHT)
	seal.pressed.connect(_seal)
	var back := Button.new()
	back.text = "Go back"
	back.custom_minimum_size = Vector2(300, 84)
	back.pressed.connect(_prev)
	var brow := UiStyle.hbox(24)
	brow.add_child(seal)
	brow.add_child(back)
	_stage.add_child(brow)
	FocusUtil.wire_horizontal([seal, back] as Array[Control])
	_default = seal

# --------------------------------------------------------------- nav
func _next() -> void:
	match step:
		STEP_HOUSE, STEP_LAND:
			if _wheel != null:
				_wheel.confirm_name()
			return
		STEP_SIGIL:
			if primary_idx == secondary_idx:
				AudioDirector.ui(&"error")
				Overlays.toast("Pick two different colours so your sigil can be seen.", &"bad")
				return
		STEP_SEAL:
			return
	AudioDirector.ui(&"page")
	_go(step + 1)

func _prev() -> void:
	if step == 0:
		_back_to_menu()
		return
	AudioDirector.ui(&"back")
	_go(step - 1)

func _back_to_menu() -> void:
	AudioDirector.ui(&"back")
	if ResourceLoader.exists(str(SceneRouter.SCENES[&"main_menu"])):
		SceneRouter.goto(&"main_menu")

func _seal() -> void:
	if house_name.strip_edges() == "":
		_go(STEP_HOUSE)
		return
	if land_name.strip_edges() == "":
		_go(STEP_LAND)
		return
	Haptics.pulse(&"decree")
	AudioDirector.ui(&"decree")
	var sigil: Dictionary = {"emblem": emblem, "primary": _primary(), "secondary": _secondary()}
	Game.new_campaign(UiStyle.house_title(house_name), sigil, boon_id, randi(), land_name.strip_edges())
	var realm: String = str(SceneRouter.SCENES[&"realm"])
	if ResourceLoader.exists(realm):
		SceneRouter.goto(&"realm")
		if not Game.get_crisis().is_empty():
			Overlays.open(&"crisis")
	else:
		push_warning("campaign_start: realm scene missing (%s)" % realm)
		Overlays.toast("The realm map is not built yet.", &"bad")

func _unhandled_input(event: InputEvent) -> void:
	if Overlays.is_open() or step <= STEP_LAND:
		return
	if event.is_action_pressed(&"back", false, true) or event.is_action_pressed(&"tab_prev", false, true):
		_prev()
	elif event.is_action_pressed(&"tab_next", false, true) or event.is_action_pressed(&"menu", false, true):
		if step == STEP_BOON:
			AudioDirector.ui(&"page")
			_go(STEP_SEAL)
		else:
			_next()
	else:
		return
	get_viewport().set_input_as_handled()

func _process(_d: float) -> void:
	if Overlays.is_open():
		return
	var fo: Control = get_viewport().gui_get_focus_owner()
	if fo == null or not is_ancestor_of(fo):
		if _default != null and is_instance_valid(_default) and _default.is_visible_in_tree():
			_default.grab_focus()
