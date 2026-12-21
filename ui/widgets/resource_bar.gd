class_name ResourceBar
extends PanelContainer
## Top HUD strip: 8 resources (icon, value, monthly delta arrow) plus the
## date and the realm speed. Self-contained: instance it anywhere, it anchors
## itself top-wide and refreshes from Game / RealmClock / EventBus.

const ORDER: Array[StringName] = [&"food", &"fun", &"lumber", &"stone", &"gold", &"iron", &"manpower", &"order"]

var _values: Dictionary = {}   # id -> Label
var _deltas: Dictionary = {}   # id -> DeltaArrow
var _date: Label
## The ruler's styled name, once the realm has named them.
var _ruler: Label
var _speed_icon: ResourceIcon
var _speed_label: Label
var _flow: HFlowContainer

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	offset_left = 16
	offset_right = -16
	offset_top = 12
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := UiStyle.box(Color(0.06, 0.05, 0.05, 0.82), UiStyle.PANEL_EDGE, 2, 12, 22, 8)
	sb.shadow_color = Color(0, 0, 0, 0.45)
	sb.shadow_size = 10
	add_theme_stylebox_override(&"panel", sb)
	var row := UiStyle.hbox(28)
	add_child(row)
	_flow = HFlowContainer.new()
	_flow.add_theme_constant_override(&"h_separation", 30)
	_flow.add_theme_constant_override(&"v_separation", 4)
	_flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_flow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(_flow)
	for id: StringName in ORDER:
		var item := UiStyle.hbox(8)
		item.add_child(ResourceIcon.new(id, 40.0))
		var v := UiStyle.bold("0", UiStyle.INK, 32)
		v.custom_minimum_size.x = 56
		item.add_child(v)
		var d := DeltaArrow.new()
		item.add_child(d)
		_values[id] = v
		_deltas[id] = d
		_flow.add_child(item)
	var sep := ColorRect.new()
	sep.color = Color(UiStyle.PANEL_EDGE, 0.8)
	sep.custom_minimum_size = Vector2(2, 44)
	sep.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(sep)
	var right := UiStyle.hbox(14)
	right.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(right)
	var who := UiStyle.vbox(0)
	who.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	right.add_child(who)
	_ruler = UiStyle.label("", &"", UiStyle.GOLD_BRIGHT, 28)
	_ruler.add_theme_font_override(&"font", UiStyle.FONT_HEAD)
	_ruler.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_ruler.visible = false
	who.add_child(_ruler)
	_date = UiStyle.bold("", UiStyle.INK, 30)
	_date.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	who.add_child(_date)
	_speed_icon = ResourceIcon.new(&"speed_0", 30.0)
	right.add_child(_speed_icon)
	_speed_label = UiStyle.bold("Paused", UiStyle.GOLD_BRIGHT, 30)
	_speed_label.custom_minimum_size.x = 96
	right.add_child(_speed_label)
	EventBus.resources_changed.connect(refresh)
	EventBus.month_passed.connect(_on_month)
	EventBus.day_passed.connect(_on_day)
	EventBus.speed_changed.connect(_on_speed)
	EventBus.campaign_started.connect(refresh)
	EventBus.campaign_loaded.connect(refresh)
	if EventBus.has_signal(&"epithet_earned"):
		EventBus.connect(&"epithet_earned", func(_c: String, _e: String, _f: bool) -> void: refresh())
	refresh()

func refresh() -> void:
	var res: Dictionary = Game.get_resources()
	var delta: Dictionary = Game.get_monthly_delta()
	for id: StringName in ORDER:
		var v: float = _num(res, id)
		var lbl: Label = _values[id]
		lbl.text = (str(roundi(v)) + "%") if id == &"order" else _short(v)
		var d: DeltaArrow = _deltas[id]
		d.set_delta(_num(delta, id))
	_on_day(0)
	_on_speed(RealmClock.chosen_speed())
	var styled: String = CourtApi.styled_ruler_name()
	_ruler.text = styled
	_ruler.visible = styled != ""

func _num(d: Dictionary, id: StringName) -> float:
	var v: Variant = d.get(id, d.get(String(id), 0.0))
	return float(v) if (v is float or v is int) else 0.0

func _short(v: float) -> String:
	if absf(v) >= 100000.0:
		return "%dk" % roundi(v / 1000.0)
	if absf(v) >= 10000.0:
		return "%.1fk" % (v / 1000.0)
	return UiStyle.fmt_num(v)

func _on_month(_m: int) -> void:
	refresh()

func _on_day(_d: int) -> void:
	var t: String = Game.get_date_text()
	_date.text = t
	_date.visible = t != ""

func _on_speed(sp: int) -> void:
	var s: int = sp if sp in [0, 1, 2, 4] else 0
	_speed_icon.id = StringName("speed_%d" % s)
	_speed_label.text = "Paused" if s == 0 else "%dx" % s
	_speed_label.add_theme_color_override(&"font_color", UiStyle.GOLD_BRIGHT if s == 0 else UiStyle.INK)


## Small green up / red down arrow with the amount.
class DeltaArrow extends HBoxContainer:
	var _arrow: ArrowGlyph
	var _num: Label

	func _init() -> void:
		add_theme_constant_override(&"separation", 2)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_arrow = ArrowGlyph.new()
		add_child(_arrow)
		_num = UiStyle.bold("", UiStyle.GOOD, 26)
		add_child(_num)

	func set_delta(v: float) -> void:
		var r: int = roundi(v)
		_arrow.dir = signi(r)
		_num.text = "" if r == 0 else ("+%d" % r if r > 0 else "%d" % r)
		_num.add_theme_color_override(&"font_color", UiStyle.GOOD if r > 0 else UiStyle.BAD)
		_num.visible = r != 0


class ArrowGlyph extends Control:
	var dir: int = 0:
		set(v):
			dir = v
			queue_redraw()

	func _init() -> void:
		custom_minimum_size = Vector2(18, 30)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		size_flags_vertical = Control.SIZE_SHRINK_CENTER

	func _draw() -> void:
		var c: Vector2 = size * 0.5
		if dir == 0:
			draw_line(c + Vector2(-6, 0), c + Vector2(6, 0), UiStyle.INK_FAINT, 3.0, true)
			return
		var col: Color = UiStyle.GOOD if dir > 0 else UiStyle.BAD
		var s: float = float(dir)
		draw_colored_polygon(PackedVector2Array([c + Vector2(0, -10 * s), c + Vector2(8, 2 * s), c + Vector2(-8, 2 * s)]), col)
		draw_rect(Rect2(c.x - 3, minf(c.y + 1 * s, c.y + 10 * s), 6, 9), col)
