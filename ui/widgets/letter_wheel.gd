class_name LetterWheel
extends VBoxContainer
## Controller name entry: an on-screen letter grid.
##   D-pad / stick  move          Cross     add letter / press key
##   Circle         backspace     Triangle  random name (from random_pool)
##   L1 / R1        jump rows     Options   done
## Max 20 chars, words auto-capitalised. Emits name_confirmed(text).
## Emits back_requested when Circle is pressed on an empty name.

signal name_confirmed(text: String)
signal name_changed(text: String)
signal back_requested

const MAX_LEN: int = 20
const COLUMNS: int = 9
const GRID_KEYS: int = 27
const KEY_W: int = 112
const GAP: int = 12
## Bottom row keys and how many letter columns each one spans.
const SPANS: Dictionary = {"-": 1, "SPACE": 3, "DEL": 2, "DONE": 3}
const KEYS: Array[String] = [
	"A", "B", "C", "D", "E", "F", "G", "H", "I",
	"J", "K", "L", "M", "N", "O", "P", "Q", "R",
	"S", "T", "U", "V", "W", "X", "Y", "Z", "'",
	"-", "SPACE", "DEL", "DONE",
]
const FALLBACK_NAMES: Array[String] = [
	"Varn", "Ashford", "Blackmere", "Thorne", "Holloway", "Ravenscar", "Greystone",
	"Aldermoor", "Whitlock", "Harrowgate", "Corwyn", "Dunmore", "Marlowe", "Stroud",
	"Fenwick", "Halloran", "Ironwood", "Kestrel", "Mortlake", "Penrose", "Redvayne",
	"Tarrant", "Wyvernholt", "Caldwell", "Brannock", "Ostrey", "Vane", "Loxley",
]

var text: String = ""
## Show a "House" prefix in the display.
var prefix: String = "House"
## Names for Triangle / Randomize: Callable returning Array[String].
## Empty = noble house names (name_pool()).
var random_pool: Callable = Callable()
## Toast when Done is pressed on an empty name.
var empty_message: String = "Your house needs a name."
## Show a focusable "Randomize" key beside the name (set before adding).
var show_randomize: bool = false
var randomize_button: Button

var _display: Label
var _count: Label
var _caret_on: bool = true
var _keys: Array[Control] = []
var _key_text: Dictionary = {}   # Control -> key string
var _rng := RandomNumberGenerator.new()
var _caret_time: float = 0.0

func _ready() -> void:
	_rng.randomize()
	add_theme_constant_override(&"separation", 18)
	var shown := PanelContainer.new()
	shown.add_theme_stylebox_override(&"panel", UiStyle.box(Color(0.04, 0.03, 0.03, 0.9), UiStyle.GOLD, 2, 10, 28, 12))
	add_child(shown)
	var row := UiStyle.hbox(16)
	shown.add_child(row)
	var pre := UiStyle.label(prefix, &"", UiStyle.INK_FAINT, 44)
	pre.add_theme_font_override(&"font", UiStyle.FONT_HEAD)
	pre.visible = prefix != ""
	row.add_child(pre)
	_display = UiStyle.label("", &"", UiStyle.GOLD_BRIGHT, 48)
	_display.add_theme_font_override(&"font", UiStyle.FONT_HEAD)
	_display.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_display)
	_count = UiStyle.label("", &"", UiStyle.INK_FAINT, 28)
	_count.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_count)
	if show_randomize:
		randomize_button = Button.new()
		randomize_button.text = "Randomize"
		randomize_button.focus_mode = Control.FOCUS_ALL
		randomize_button.custom_minimum_size = Vector2(240, 72)
		randomize_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		randomize_button.add_theme_font_size_override(&"font_size", 32)
		randomize_button.pressed.connect(randomize_name)
		row.add_child(randomize_button)
	var grid := GridContainer.new()
	grid.columns = COLUMNS
	grid.add_theme_constant_override(&"h_separation", GAP)
	grid.add_theme_constant_override(&"v_separation", GAP)
	add_child(grid)
	var bottom := UiStyle.hbox(GAP)
	add_child(bottom)
	for k: String in KEYS:
		var b := Button.new()
		b.focus_mode = Control.FOCUS_ALL
		var span: int = int(SPANS.get(k, 1))
		b.custom_minimum_size = Vector2(KEY_W * span + GAP * (span - 1), 84)
		match k:
			"SPACE":
				b.text = "Space"
			"DEL":
				b.text = "Erase"
			"DONE":
				b.text = "Done"
				b.add_theme_color_override(&"font_color", UiStyle.GOLD_BRIGHT)
			_:
				b.text = k
		b.add_theme_font_size_override(&"font_size", 34 if k.length() > 1 else 42)
		b.pressed.connect(_press.bind(k))
		if _keys.size() < GRID_KEYS:
			grid.add_child(b)
		else:
			bottom.add_child(b)
		_keys.append(b)
		_key_text[b] = k
	_wire()
	_refresh()

## Narrower keys for large UI scales.
func set_compact(on: bool) -> void:
	var kw: int = 90 if on else KEY_W
	for i: int in _keys.size():
		var span: int = _cell(i).z
		_keys[i].custom_minimum_size = Vector2(kw * span + GAP * (span - 1), 76 if on else 84)

func _process(delta: float) -> void:
	_caret_time += delta
	if _caret_time >= 0.5:
		_caret_time = 0.0
		_caret_on = not _caret_on
		_refresh_display()

func set_text(t: String) -> void:
	text = _normalize(t)
	_refresh()

func focus_first() -> void:
	FocusUtil.focus_deferred(_keys[0])

func has_focus_inside() -> bool:
	return FocusUtil.is_inside(get_viewport().gui_get_focus_owner(), self)

func _press(k: String) -> void:
	match k:
		"DEL":
			backspace()
		"DONE":
			confirm_name()
		"SPACE":
			add_char(" ")
		_:
			add_char(k)

func add_char(c: String) -> void:
	if text.length() >= MAX_LEN:
		AudioDirector.ui(&"error")
		return
	if c == " " and (text == "" or text.ends_with(" ") or text.ends_with("-")):
		AudioDirector.ui(&"error")
		return
	if (c == "-" or c == "'") and (text == "" or text.ends_with(" ") or text.ends_with("-") or text.ends_with("'")):
		AudioDirector.ui(&"error")
		return
	text = _normalize(text + c)
	AudioDirector.ui(&"confirm")
	_refresh()

func backspace() -> void:
	if text == "":
		back_requested.emit()
		return
	text = text.substr(0, text.length() - 1)
	AudioDirector.ui(&"back")
	_refresh()

func randomize_name() -> void:
	var pool: Array[String] = _random_names()
	var pick: String = pool[_rng.randi_range(0, pool.size() - 1)]
	if pick == text and pool.size() > 1:
		pick = pool[(pool.find(pick) + 1) % pool.size()]
	text = _normalize(pick)
	AudioDirector.ui(&"page")
	_refresh()

func confirm_name() -> void:
	var t: String = text.strip_edges()
	if t.ends_with("-") or t.ends_with("'"):
		t = t.substr(0, t.length() - 1)
	if t == "":
		AudioDirector.ui(&"error")
		Overlays.toast(empty_message, &"bad")
		return
	text = t
	_refresh()
	AudioDirector.ui(&"confirm")
	name_confirmed.emit(text)

func _random_names() -> Array[String]:
	if not random_pool.is_valid():
		return LetterWheel.name_pool()
	var out: Array[String] = []
	var got: Variant = random_pool.call()
	if got is Array:
		for n: Variant in got:
			var t: String = str(n).strip_edges()
			if t != "" and t.length() <= MAX_LEN:
				out.append(t)
	return out if not out.is_empty() else LetterWheel.name_pool()

## Noble house names from Data.doc("names") if present, else a built-in list.
static func name_pool() -> Array[String]:
	var out: Array[String] = []
	var doc: Dictionary = Data.doc("names")
	var parts: Variant = doc.get("house_parts", null)
	if parts is Dictionary:
		var pre: Variant = (parts as Dictionary).get("prefix", [])
		var suf: Variant = (parts as Dictionary).get("suffix", [])
		if pre is Array and suf is Array:
			for p1: Variant in pre:
				for s1: Variant in suf:
					out.append(str(p1).capitalize() + str(s1).to_lower())
	for k: String in ["house_whole", "house_names", "houses", "noble_houses", "house"]:
		var v: Variant = doc.get(k, null)
		if v is Array:
			for n: Variant in v:
				var s: String = str(n).strip_edges()
				if s.begins_with("House "):
					s = s.substr(6)
				if s != "" and s.length() <= MAX_LEN:
					out.append(s)
	return out if not out.is_empty() else FALLBACK_NAMES.duplicate()

## Title-case every word (after start, space or hyphen), lower-case the rest.
static func _normalize(t: String) -> String:
	var out: String = ""
	var start: bool = true
	for i: int in mini(t.length(), MAX_LEN):
		var ch: String = t[i]
		if ch == " " or ch == "-":
			out += ch
			start = true
		elif ch == "'":
			out += ch
			start = out.length() == 2   # D'Arcy, O'Brien
		else:
			out += ch.to_upper() if start else ch.to_lower()
			start = false
	return out

func _refresh() -> void:
	_refresh_display()
	_count.text = "%d / %d" % [text.length(), MAX_LEN]
	name_changed.emit(text)

func _refresh_display() -> void:
	if _display == null:
		return
	var caret: String = "_" if _caret_on and text.length() < MAX_LEN else " "
	_display.text = text + caret

func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not has_focus_inside() or Overlays.is_open():
		return
	if event.is_action_pressed(&"back", false, true):
		backspace()
	elif event.is_action_pressed(&"action_triangle", false, true):
		randomize_name()
	elif event.is_action_pressed(&"menu", false, true):
		confirm_name()
	elif event.is_action_pressed(&"tab_prev", false, true):
		_jump_row(-1)
	elif event.is_action_pressed(&"tab_next", false, true):
		_jump_row(1)
	elif event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		var ke: InputEventKey = event
		var u: int = ke.unicode
		if (u >= 65 and u <= 90) or (u >= 97 and u <= 122):
			add_char(char(u))
		elif u == 39 or u == 45:
			add_char(char(u))
		else:
			return
	else:
		return
	get_viewport().set_input_as_handled()

## Logical (row, first column, span) of key i.
func _cell(i: int) -> Vector3i:
	if i < GRID_KEYS:
		@warning_ignore("integer_division")
		var r: int = i / COLUMNS
		return Vector3i(r, i % COLUMNS, 1)
	var col: int = 0
	for j: int in range(GRID_KEYS, i):
		col += int(SPANS.get(KEYS[j], 1))
	return Vector3i(_rows() - 1, col, int(SPANS.get(KEYS[i], 1)))

func _rows() -> int:
	return ceili(float(GRID_KEYS) / float(COLUMNS)) + 1

## Key at (row, column); the bottom row maps columns onto its wide keys.
func _at(row: int, col: int) -> Control:
	if row < _rows() - 1:
		return _keys[row * COLUMNS + clampi(col, 0, COLUMNS - 1)]
	for j: int in range(GRID_KEYS, _keys.size()):
		var c: Vector3i = _cell(j)
		if col >= c.y and col < c.y + c.z:
			return _keys[j]
	return _keys[_keys.size() - 1]

func _row_keys(row: int) -> Array[Control]:
	var out: Array[Control] = []
	for j: int in _keys.size():
		if _cell(j).x == row:
			out.append(_keys[j])
	return out

func _wire() -> void:
	var rows: int = _rows()
	for r: int in rows:
		var rk: Array[Control] = _row_keys(r)
		FocusUtil.wire_horizontal(rk, true)
	for i: int in _keys.size():
		var c: Vector3i = _cell(i)
		var up_row: int = wrapi(c.x - 1, 0, rows)
		var down_row: int = wrapi(c.x + 1, 0, rows)
		FocusUtil.link(_keys[i], SIDE_TOP, _at(up_row, c.y))
		FocusUtil.link(_keys[i], SIDE_BOTTOM, _at(down_row, c.y))
	if randomize_button != null:
		for k: Control in _row_keys(0):
			FocusUtil.link(k, SIDE_TOP, randomize_button)
		FocusUtil.link(randomize_button, SIDE_BOTTOM, _keys[0])
		FocusUtil.link(randomize_button, SIDE_TOP, _keys[_keys.size() - 1])
		FocusUtil.link(randomize_button, SIDE_LEFT, randomize_button)
		FocusUtil.link(randomize_button, SIDE_RIGHT, randomize_button)

func _jump_row(d: int) -> void:
	var fo: Control = get_viewport().gui_get_focus_owner()
	var i: int = _keys.find(fo)
	if i < 0:
		_keys[0].grab_focus()
		return
	var c: Vector3i = _cell(i)
	AudioDirector.ui(&"move")
	_at(wrapi(c.x + d, 0, _rows()), c.y).grab_focus()
