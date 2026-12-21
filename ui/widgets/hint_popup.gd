class_name HintPopup
extends Control
## Tutorial tip: a card at the bottom centre with a title and up to three
## short lines. Cross = Got it, Triangle = Hide all tips. Never steals
## focus; it listens to Cross/Triangle directly while it is showing.
## Hosted by Overlays (Overlays.hint(id) / EventBus.tutorial_hint).

signal dismissed(hint_id: String)

const FALLBACK: Dictionary = {
	"realm_intro": {"title": "Your Realm", "lines": ["Move the cursor with the left stick.", "Press Cross on a province to see what it offers.", "D-pad left and right change the speed of time."]},
	"city_intro": {"title": "Your Capital", "lines": ["Choose a building, then place it with Cross.", "Square switches between grid snap and free placement.", "L1 and R1 rotate the building."]},
	"council_intro": {"title": "The Royal Council", "lines": ["Four seats, four ambitions.", "Pick a councillor, then choose a King's Action.", "The court remembers every decision."]},
	"throne_room_intro": {"title": "The Docket", "lines": ["Letters arrive sealed. Hear them in the Hall, hand them to a councillor, or set them aside.", "Every verdict pleases someone and annoys someone else."]},
	"edicts_intro": {"title": "Edicts", "lines": ["Edicts are standing laws.", "Each one has a cost and a benefit. Toggle them with Cross."]},
	"battle_intro": {"title": "To Battle", "lines": ["Your general leads; you give the orders.", "Hold the high ground and keep your lines together."]},
}

var hint_id: String = ""
var _card: PanelContainer
var _title: Label
var _lines: VBoxContainer
var _showing: bool = false
var _tw: Tween

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card = PanelContainer.new()
	var sb := UiStyle.box(Color(0.09, 0.07, 0.06, 0.96), UiStyle.GOLD, 3, 14, 40, 26)
	sb.shadow_color = Color(0, 0, 0, 0.6)
	sb.shadow_size = 24
	_card.add_theme_stylebox_override(&"panel", sb)
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_card.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_card.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_card.offset_top = -110
	_card.offset_bottom = -110
	_card.custom_minimum_size = Vector2(980, 0)
	add_child(_card)
	var v := UiStyle.vbox(10)
	_card.add_child(v)
	var top := UiStyle.hbox(16)
	v.add_child(top)
	top.add_child(UiStyle.chip("TIP", UiStyle.GOLD))
	_title = UiStyle.label("", &"SubHeading")
	top.add_child(_title)
	v.add_child(UiStyle.rule())
	_lines = UiStyle.vbox(4)
	v.add_child(_lines)
	v.add_child(UiStyle.spacer(4))
	v.add_child(ButtonPrompt.footer([[&"cross", "Got it"], [&"triangle", "Hide all tips"]]))
	visible = false

func is_showing() -> bool:
	return _showing

static func lookup(id: String) -> Dictionary:
	var doc: Dictionary = Data.doc("tutorial")
	var entry: Variant = doc.get(id, null)
	if entry == null and doc.get("hints", null) is Dictionary:
		entry = (doc["hints"] as Dictionary).get(id, null)
	if entry is Dictionary:
		return entry
	if FALLBACK.has(id):
		return FALLBACK[id]
	return {"title": UiStyle.humanize(id), "lines": ["A new part of your realm awaits.", "Explore it at your own pace."]}

func show_hint(id: String) -> void:
	hint_id = id
	var e: Dictionary = HintPopup.lookup(id)
	_title.text = UiStyle.s(e, "title", UiStyle.humanize(id))
	UiStyle.clear(_lines)
	var lines: Array = UiStyle.arr(e, "lines")
	if lines.is_empty() and e.has("text"):
		lines = [UiStyle.s(e, "text")]
	for i: int in mini(lines.size(), 3):
		var l := UiStyle.para(str(lines[i]), UiStyle.INK, 30)
		l.custom_minimum_size.x = 900
		_lines.add_child(l)
	visible = true
	_showing = true
	_card.modulate.a = 0.0
	if _tw != null:
		_tw.kill()
	_tw = create_tween()
	_tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_tw.tween_property(_card, "modulate:a", 1.0, 0.2)
	AudioDirector.ui(&"page")

func _input(event: InputEvent) -> void:
	if not _showing:
		return
	if event.is_action_pressed(&"confirm", false, true):
		get_viewport().set_input_as_handled()
		AudioDirector.ui(&"confirm")
		dismiss()
	elif event.is_action_pressed(&"action_triangle", false, true):
		get_viewport().set_input_as_handled()
		Settings.tutorials_enabled = false
		Settings.save_settings()
		AudioDirector.ui(&"back")
		dismiss()

func dismiss() -> void:
	if not _showing:
		return
	_showing = false
	var id: String = hint_id
	if _tw != null:
		_tw.kill()
	_tw = create_tween()
	_tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_tw.tween_property(_card, "modulate:a", 0.0, 0.15)
	_tw.tween_callback(_hide_now)
	dismissed.emit(id)

func _hide_now() -> void:
	if not _showing:
		visible = false
