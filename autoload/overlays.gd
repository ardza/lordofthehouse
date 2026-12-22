extends Node
## Opens full-screen / modal UI overlays on top of any scene and restores
## controller focus when they close.
##
##   Overlays.open(&"council")          # Royal Council + King's Actions
##   Overlays.open(&"docket")           # sealed letters: hear / delegate / let rot
##   Overlays.open(&"hall", {"letter_id"}) # a hearing staged in the throne hall
##   Overlays.open(&"throne_room")      # old key: opens the docket
##   Overlays.open(&"edicts")
##   Overlays.open(&"province", {"province_id": "iron_highlands"})
##   Overlays.open(&"pause")            # resume / save / load / settings / quit
##   Overlays.open(&"settings")
##   Overlays.open(&"save_load", {"mode": "save"|"load"})
##   Overlays.open(&"game_over", {"reason":..., "text":...})
##   Overlays.toast(text, kind)          # short non-blocking notification
##   Overlays.hint(hint_id)              # tutorial popup if not seen
##
## Extra keys (used internally, usable by anyone):
##   Overlays.open(&"confirm", {"text", "on_confirm": Callable, "confirm_label", "danger"})
##   Overlays.open(&"picker", {"title", "options": [{label, hint, value, disabled}], "on_pick": Callable(value)})
##   Overlays.open(&"codex", {"tab", "house_id", "person_id", "province_id"})  # Royal Codex
##   Overlays.open(&"epithet")  # once-per-reign naming ceremony (EventBus.epithet_earned opens it)
##   Overlays.open(&"army")      # War Council: field general, raise / dismiss troops
##   Overlays.open(&"army_orders", {"army_id", "dest_id"})  # dispatch / redirect / recall hosts, ETA in days
##   Overlays.open(&"grant_fief", {"fief_id" | "parcel_ids" | "province_id", "on_done": Callable(fief_id)})
##       # carve crown land, choose a lord and terms, investiture (held fief: change the terms)
##   Overlays.open(&"name_entry", {"title", "subtitle", "prefix", "text", "suggestions", "on_confirm": Callable(text)})
##   Overlays.open(&"crisis")    # opening crisis card (Game.get_crisis()); campaign start opens it
##   Overlays.open(&"victory")   # shown automatically once Game.is_victory() turns true
##
## Behaviour: a CanvasLayer host (layer 50) keeps a stack of screens. While
## any modal screen is open the tree is paused (toasts / hints never pause).
## Circle closes the top screen (unless it consumes Back itself). L1/R1,
## Square, Triangle and Options are forwarded to the top screen. The control
## that had focus before a screen opened gets it back when it closes, and a
## watchdog re-focuses the top screen if focus is ever lost.

signal overlay_closed(key: StringName)

const SCREEN_DIR: String = "res://ui/overlays/"
## Keys that may be stacked more than once (dialogs).
const MULTI: Array[StringName] = [&"confirm", &"picker"]

var _layer: CanvasLayer
var _top_layer: CanvasLayer
var _stack: Array[OverlayBase] = []
var _restore: Array[Control] = []
var _paused_before: bool = false
var _toasts: VBoxContainer
var _hint: HintPopup
var _hint_queue: Array[String] = []
var _last_nav_ms: int = -10000
var _victory_shown: bool = false
var _victory_check: float = 0.0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_layer = CanvasLayer.new()
	_layer.layer = 50
	_layer.name = "OverlayLayer"
	add_child(_layer)
	_top_layer = CanvasLayer.new()
	_top_layer.layer = 60
	_top_layer.name = "NoticeLayer"
	add_child(_top_layer)
	var toast_anchor := Control.new()
	toast_anchor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	toast_anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top_layer.add_child(toast_anchor)
	_toasts = VBoxContainer.new()
	_toasts.add_theme_constant_override(&"separation", 10)
	_toasts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toasts.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_toasts.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_toasts.offset_right = -28
	_toasts.offset_left = -28
	_toasts.offset_top = 118
	_toasts.alignment = BoxContainer.ALIGNMENT_BEGIN
	toast_anchor.add_child(_toasts)
	_hint = (load("res://ui/widgets/hint_popup.tscn") as PackedScene).instantiate() as HintPopup
	_top_layer.add_child(_hint)
	_hint.dismissed.connect(_on_hint_dismissed)
	EventBus.notify.connect(toast)
	EventBus.tutorial_hint.connect(hint)
	EventBus.game_over.connect(_on_game_over)
	EventBus.campaign_started.connect(func() -> void: _victory_shown = false)
	EventBus.campaign_loaded.connect(func() -> void: _victory_shown = Game.is_victory())
	get_viewport().gui_focus_changed.connect(_on_focus_changed)
	if EventBus.has_signal(&"epithet_earned"):
		EventBus.connect(&"epithet_earned", _on_epithet_earned)

## The ruler's once-per-reign naming gets the full ceremony; anyone else's
## new name is a whisper in the corner.
func _on_epithet_earned(char_id: String, _epithet_id: String, _forced: bool) -> void:
	var ruler: String = UiStyle.s(Game.get_player_house(), "ruler_id")
	if char_id == "" or char_id == ruler:
		open(&"epithet")
		return
	var ch: Dictionary = Game.get_character(char_id)
	var ep: String = UiStyle.s(ch, "epithet")
	if UiStyle.s(ch, "name") != "" and ep != "":
		toast("They have started calling %s %s." % [UiStyle.s(ch, "name"), ep], &"omen")

# ------------------------------------------------------------------ API
func open(key: StringName, args: Dictionary = {}) -> Control:
	if key == &"throne_room":
		key = &"docket"
	if not (key in MULTI):
		for o: OverlayBase in _stack:
			if o.key == key and not o.closing:
				return o
	var path: String = SCREEN_DIR + String(key) + ".tscn"
	if not ResourceLoader.exists(path):
		push_warning("Overlays.open: unknown overlay '%s'" % key)
		return null
	var ps: PackedScene = load(path)
	var inst: OverlayBase = ps.instantiate() as OverlayBase
	if inst == null:
		push_warning("Overlays.open: '%s' is not an OverlayBase" % key)
		return null
	inst.key = key
	inst.args = args
	var prev_focus: Control = get_viewport().gui_get_focus_owner()
	var was_empty: bool = _modal_count() == 0
	_stack.append(inst)
	_restore.append(prev_focus)
	if prev_focus != null:
		prev_focus.release_focus()
	_layer.add_child(inst)
	if was_empty and inst.modal:
		_paused_before = get_tree().paused
		get_tree().paused = true
	AudioDirector.ui(&"page")
	EventBus.overlay_opened.emit(key)
	return inst

func close_top() -> void:
	var top: OverlayBase = _top()
	if top != null:
		close_overlay(top)

func close_all() -> void:
	var had: bool = not _stack.is_empty()
	for o: OverlayBase in _stack:
		if is_instance_valid(o):
			o.closing = true
			o.queue_free()
	var keys: Array[StringName] = []
	for o2: OverlayBase in _stack:
		keys.append(o2.key)
	_stack.clear()
	_restore.clear()
	if had:
		get_tree().paused = _paused_before
		_paused_before = false
	for k: StringName in keys:
		overlay_closed.emit(k)

func is_open(key: StringName = &"") -> bool:
	for o: OverlayBase in _stack:
		if o.closing:
			continue
		if key == &"" or o.key == key:
			return true
	return false

func toast(text: String, kind: StringName = &"info") -> void:
	if text.strip_edges() == "":
		return
	var t: Toast = (load("res://ui/widgets/toast.tscn") as PackedScene).instantiate() as Toast
	t.setup(text, kind)
	_toasts.add_child(t)
	while _toasts.get_child_count() > 4:
		var oldest: Node = _toasts.get_child(0)
		_toasts.remove_child(oldest)
		oldest.queue_free()

func hint(hint_id: String) -> void:
	if not Settings.tutorials_enabled or Settings.is_hint_seen(hint_id):
		return
	if TutorialDirector.active:
		return   # the guided tutorial explains things itself; keep the tip for later
	if _hint.is_showing():
		if hint_id != _hint.hint_id and not (hint_id in _hint_queue):
			_hint_queue.append(hint_id)
		return
	Settings.mark_hint_seen(hint_id)
	_hint.show_hint(hint_id)

# ------------------------------------------------------- extra helpers
## The top-most open screen (or null).
func top() -> Control:
	return _top()

func owns(o: OverlayBase) -> bool:
	return o in _stack

func close_overlay(o: OverlayBase) -> void:
	var idx: int = _stack.find(o)
	if idx < 0:
		return
	var was_top: bool = idx == _stack.size() - 1
	var restore_to: Control = _restore[idx]
	_stack.remove_at(idx)
	_restore.remove_at(idx)
	o.animate_out()
	if _modal_count() == 0:
		get_tree().paused = _paused_before
		_paused_before = false
	if was_top:
		if not FocusUtil.restore(restore_to):
			var nt: OverlayBase = _top()
			if nt != null:
				nt.focus_default()
	overlay_closed.emit(o.key)

func hint_showing() -> bool:
	return _hint.is_showing()

# ------------------------------------------------------------ internals
func _top() -> OverlayBase:
	for i: int in range(_stack.size() - 1, -1, -1):
		var o: OverlayBase = _stack[i]
		if is_instance_valid(o) and not o.closing:
			return o
	return null

func _modal_count() -> int:
	var n: int = 0
	for o: OverlayBase in _stack:
		if is_instance_valid(o) and o.modal:
			n += 1
	return n

func _input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_up") or event.is_action_pressed(&"ui_down") \
			or event.is_action_pressed(&"ui_left") or event.is_action_pressed(&"ui_right"):
		_last_nav_ms = Time.get_ticks_msec()
	var top_o: OverlayBase = _top()
	if top_o == null or not top_o.is_inside_tree():
		return
	var handled: bool = false
	if event.is_action_pressed(&"back", false, true):
		handled = true
		if not top_o.handle_back():
			AudioDirector.ui(&"back")
			close_overlay(top_o)
	elif event.is_action_pressed(&"tab_prev", false, true):
		handled = top_o.on_tab(-1)
	elif event.is_action_pressed(&"tab_next", false, true):
		handled = top_o.on_tab(1)
	elif event.is_action_pressed(&"action_square", false, true):
		handled = top_o.on_square()
	elif event.is_action_pressed(&"action_triangle", false, true):
		handled = top_o.on_triangle()
	elif event.is_action_pressed(&"menu", false, true):
		handled = top_o.on_menu()
		if not handled and top_o.key == &"pause":
			close_overlay(top_o)
			handled = true
	if handled:
		get_viewport().set_input_as_handled()

func _process(delta: float) -> void:
	Trace.tick("overlays proc")
	# Victory has no signal: look once in a while (cheap).
	_victory_check += delta
	if _victory_check >= 0.5:
		_victory_check = 0.0
		if not _victory_shown and Game.has_campaign() and Game.is_victory():
			_victory_shown = true
			open(&"victory", {"victory": true})
	# Focus watchdog: a modal screen must always own the focus.
	var top_o: OverlayBase = _top()
	if top_o == null or not top_o.is_inside_tree():
		return
	var fo: Control = get_viewport().gui_get_focus_owner()
	if fo == null or not top_o.is_ancestor_of(fo):
		top_o.focus_default()

func _on_focus_changed(_c: Control) -> void:
	if Time.get_ticks_msec() - _last_nav_ms < 250:
		_last_nav_ms = -10000
		AudioDirector.ui(&"move")
		Haptics.pulse(&"tick")

func _on_hint_dismissed(_id: String) -> void:
	while not _hint_queue.is_empty():
		var next: String = _hint_queue.pop_front()
		if Settings.tutorials_enabled and not Settings.is_hint_seen(next):
			hint.call_deferred(next)
			return

func _on_game_over(reason: StringName, text: String) -> void:
	open(&"game_over", {"reason": String(reason), "text": text})
