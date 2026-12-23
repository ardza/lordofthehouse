extends Node
## TutorialDirector: the guided tutorial, played in the real game.
##
## Chapters and steps live in data/tutorial.json ("chapters"). The tutorial
## runs in its own practice realm (Game.new_tutorial_campaign(): fixed seed,
## Morcant asleep, letters and raiders sent on cue, easy battles), so nothing
## can go wrong before the player has learned how to answer it.
##
## Each step is spoken by an advisor in a dialogue card (TutorialPanel),
## spotlights its target and waits for the player to really do the thing:
##   "target": ""                          no spotlight
##             "node:<Name>"               a Control named Name in the current scene
##             "member:<a.b.c>"            a property path from the current scene
##             "overlay:<key>[.<member>]"  an open overlay (its frame, or a member)
##             "world:<id>"                a realm map point (scene.tutorial_anchor(id))
##   "wait":   {} or absent                 a read step: Cross / Enter continues
##             {"on": <EventBus signal>, "args": [pattern...], "count": n}
##                 pattern: "*" any, "a|b" alternatives, "!x" not x, "pre*" prefix
##             {"any": [{"on", "args"}, ...]}  either of several signals
##             {"check": "<state>"}        polled: scene:<key>, overlay:<key>,
##                 no_overlay:<key>, speed:<n>, speed_running, army_marching,
##                 fief_granted, realm_mode:<normal|divide|march>, building:<def_id>
##   "prompts": [[action, text], ...]      glyph + keyboard key shown for each action
##   "setup":   [action, ...]              run when the step (or chapter) starts:
##       campaign, scene:<realm|city>, close_overlays, speed:<n>, select:<key>,
##       letter:<petition id>, raiders, battle, stock
##
## Skipping and leaving: Options opens the pause menu, which gains
## "Skip This Step", "Choose a Chapter" and "Leave the Tutorial" while a
## tutorial runs. Progress (finished chapters, where to resume) is kept in
## user://tutorial_progress.cfg.

signal step_started(chapter_id: String, step_id: String)
signal chapter_completed(chapter_id: String)
signal tutorial_finished

const PROGRESS_PATH: String = "user://tutorial_progress.cfg"
const POLL_SECONDS: float = 0.2

## EventBus signals a step may wait on.
const BUS_SIGNALS: Array[StringName] = [
	&"speed_changed", &"building_placed", &"building_removed", &"edict_changed",
	&"council_changed", &"petition_arrived", &"petition_resolved", &"province_changed",
	&"battle_requested", &"battle_finished", &"army_changed", &"fiefs_changed",
	&"overlay_opened", &"scene_changed", &"player_action", &"campaign_started", &"campaign_loaded",
]

## Input action (as written in tutorial.json) -> DualSense glyph.
const ACTION_GLYPHS: Dictionary = {
	"confirm": "cross", "back": "circle", "action_square": "square", "action_triangle": "triangle",
	"tab_prev": "l1", "tab_next": "r1", "tab": "l1+r1", "zoom": "l2+r2", "zoom_in": "r2", "zoom_out": "l2",
	"move": "lstick", "cam": "rstick", "stick_l3": "l3", "stick_r3": "r3", "menu": "options", "map": "create",
	"dpad": "dpad", "dpad_lr": "dpad_lr", "dpad_ud": "dpad_ud", "dpad_up": "dpad_up", "dpad_down": "dpad_down",
	"dpad_left": "dpad_left", "dpad_right": "dpad_right",
}
## Keyboard text for actions that are more than one key.
const COMPOSITE_KEYS: Dictionary = {
	"move": "W A S D", "cam": "I J K L", "zoom": "R / T", "tab": "Q / E", "dpad": "Arrow keys",
	"dpad_lr": "Left / Right", "dpad_ud": "Up / Down",
}
const REALM_MODES: Dictionary = {"normal": 0, "divide": 1, "march": 2}
## While one of these is on top, Cross belongs to it, even on a read step
## (so the pause menu's "Skip" works mid-sentence).
const MENU_OVERLAYS: Array[StringName] = [&"pause", &"picker", &"confirm", &"settings", &"save_load",
	&"game_over", &"victory", &"crisis", &"epithet", &"name_entry"]

var progress_path: String = PROGRESS_PATH
## Seconds the "Done!" chip shows before the next step (tests shorten it).
var done_pause: float = 0.7
## A read step ignores Cross for this long, so a double press cannot skip it.
var read_guard_ms: int = 350
var active: bool = false
var chapters: Array[Dictionary] = []
var speakers: Dictionary = {}
var chapter_index: int = -1
var step_index: int = -1
## chapter id -> true once finished (persisted).
var completed: Dictionary = {}
## Chapter to resume at ("" = none).
var resume_chapter: String = ""
## Whether the "Would you like to be guided?" question was asked already.
var offered: bool = false

var _hits: int = 0
var _token: int = 0
var _waiting_done: bool = false
var _busy: bool = false
## Signals that arrived between steps (during the done pause or a setup).
## A player who acts quickly, e.g. presses Cross to read on and again to
## start the battle, must not leave the next step waiting for an event
## that has already happened. Replayed once when the next step shows.
var _between: Array = []
var _step_started_ms: int = 0
var _poll_t: float = 0.0
var _layer: CanvasLayer
var _panel: TutorialPanel

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	load_chapters()
	load_progress()
	for sig: StringName in BUS_SIGNALS:
		if EventBus.has_signal(sig):
			EventBus.connect(sig, _on_bus.bind(sig))
	Overlays.overlay_closed.connect(_on_overlay_closed)
	_layer = CanvasLayer.new()
	_layer.layer = 70
	_layer.name = "TutorialLayer"
	add_child(_layer)
	_panel = TutorialPanel.new()
	_layer.add_child(_panel)

# ================================================================ data

func load_chapters() -> void:
	var doc: Dictionary = Data.doc("tutorial")
	chapters.clear()
	for c: Variant in doc.get("chapters", []):
		if c is Dictionary:
			chapters.append(c)
	speakers = doc.get("speakers", {})

func chapter_ids() -> Array[String]:
	var out: Array[String] = []
	for c: Dictionary in chapters:
		out.append(String(c.get("id", "")))
	return out

func chapter_of(id: String) -> int:
	return chapter_ids().find(id)

func current_chapter() -> Dictionary:
	return chapters[chapter_index] if chapter_index >= 0 and chapter_index < chapters.size() else {}

func current_step() -> Dictionary:
	var ch: Dictionary = current_chapter()
	var steps: Array = ch.get("steps", [])
	return steps[step_index] if step_index >= 0 and step_index < steps.size() else {}

func steps_of(ci: int) -> Array:
	return (chapters[ci] as Dictionary).get("steps", []) if ci >= 0 and ci < chapters.size() else []

# ================================================================ progress

func load_progress() -> void:
	var cfg := ConfigFile.new()
	completed = {}
	resume_chapter = ""
	offered = false
	if cfg.load(progress_path) != OK:
		return
	var d: Variant = cfg.get_value("tutorial", "completed", {})
	completed = d if d is Dictionary else {}
	resume_chapter = String(cfg.get_value("tutorial", "resume", ""))
	offered = bool(cfg.get_value("tutorial", "offered", false))

func save_progress() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("tutorial", "completed", completed)
	cfg.set_value("tutorial", "resume", resume_chapter)
	cfg.set_value("tutorial", "offered", offered)
	cfg.save(progress_path)

func reset_progress() -> void:
	completed = {}
	resume_chapter = ""
	save_progress()

## Ask "Would you like to be guided?" before the first new campaign.
func should_offer() -> bool:
	return not offered and completed.is_empty() and resume_chapter == ""

func mark_offered() -> void:
	offered = true
	save_progress()

func is_complete() -> bool:
	for id: String in chapter_ids():
		if not completed.has(id):
			return false
	return not chapters.is_empty()

# ================================================================ control

## Starts (or resumes) the tutorial at a chapter id ("" = resume / first).
## Builds the practice realm if one is not running.
func start(chapter_id: String = "") -> void:
	if chapters.is_empty():
		load_chapters()
	if chapters.is_empty():
		push_warning("TutorialDirector: data/tutorial.json has no chapters")
		return
	var ci: int = chapter_of(chapter_id)
	if ci < 0:
		ci = maxi(0, chapter_of(resume_chapter))
	active = true
	offered = true
	if not Game.is_tutorial_campaign():
		RealmClock.reset()
		Game.new_tutorial_campaign()
	_begin_chapter(ci)

func stop() -> void:
	active = false
	_token += 1
	_waiting_done = false
	chapter_index = -1
	step_index = -1
	_panel.hide_panel()
	save_progress()

func skip_step() -> void:
	if active:
		_advance()

func goto_chapter(chapter_id: String) -> void:
	var ci: int = chapter_of(chapter_id)
	if ci < 0:
		return
	if not active:
		start(chapter_id)
		return
	_begin_chapter(ci)

## Leave guidance. The practice realm stays playable.
func leave() -> void:
	stop()
	Overlays.toast("The tutorial is set aside. Resume it from the main menu or the pause menu.", &"info")

func _begin_chapter(ci: int) -> void:
	chapter_index = ci
	step_index = -1
	_between = []
	resume_chapter = String((chapters[ci] as Dictionary).get("id", ""))
	save_progress()
	_token += 1
	var tok: int = _token
	_panel.hide_panel()
	_busy = true
	await _run_actions((chapters[ci] as Dictionary).get("setup", []) as Array)
	_busy = false
	if tok != _token or not active:
		return
	_begin_step(0)

func _begin_step(si: int) -> void:
	var steps: Array = steps_of(chapter_index)
	if si >= steps.size():
		_finish_chapter()
		return
	step_index = si
	_hits = 0
	_waiting_done = false
	_token += 1
	var tok: int = _token
	var st: Dictionary = steps[si]
	if st.has("setup"):
		_busy = true
		await _run_actions(st.get("setup", []) as Array)
		_busy = false
		if tok != _token or not active:
			return
	_step_started_ms = Time.get_ticks_msec()
	_show_step(st)
	Trace.watch("tutorial step %s/%s" % [String(current_chapter().get("id", "")), String(st.get("id", str(si)))])
	step_started.emit(String(current_chapter().get("id", "")), String(st.get("id", str(si))))
	_poll_t = POLL_SECONDS   # check state-based conditions at once
	var early: Array = _between
	_between = []
	for e: Array in early:
		_signal_hit(String(e[0]), e[1] as Array)

func _finish_chapter() -> void:
	var id: String = String(current_chapter().get("id", ""))
	completed[id] = true
	var next: int = chapter_index + 1
	resume_chapter = String((chapters[next] as Dictionary).get("id", "")) if next < chapters.size() else ""
	save_progress()
	chapter_completed.emit(id)
	if next < chapters.size():
		_begin_chapter(next)
	else:
		_finish()

func _finish() -> void:
	stop()
	tutorial_finished.emit()
	Overlays.open(&"confirm", {"title": "The Tutorial Is Done",
		"text": "You know the realm now. Keep ruling this practice realm, or return to the main menu and found your own house.",
		"confirm_label": "Main Menu", "cancel_label": "Keep Playing", "on_confirm": _to_main_menu})

func _to_main_menu() -> void:
	SceneRouter.goto(&"main_menu")
	Game.clear_campaign()

## Completes the current step now (the condition was met). tok, when given,
## must still be the current step's (a deferred call may arrive late).
func _complete(tok: int = -1) -> void:
	if _waiting_done or _busy or not active or (tok >= 0 and tok != _token):
		return
	_waiting_done = true
	_panel.flash_done()
	Haptics.pulse(&"tick")
	AudioDirector.ui(&"confirm")
	var now: int = _token
	await get_tree().create_timer(done_pause, true).timeout
	if now == _token and active:
		_advance()

## A chapter bound to a scene ("scene": "battle") ends when the player has
## left that scene, e.g. the battle was fought out faster than the steps.
func _left_chapter_scene() -> bool:
	var sc: String = UiStyle.s(current_chapter(), "scene")
	if sc == "":
		return false
	return Time.get_ticks_msec() - _step_started_ms > 1500 and String(SceneRouter.current_key()) != sc

func _advance() -> void:
	_begin_step(step_index + 1)

# ================================================================ conditions

static func _wait(st: Dictionary) -> Dictionary:
	var w: Variant = st.get("wait", {})
	return w if w is Dictionary else {}

static func is_read_step(st: Dictionary) -> bool:
	var w: Dictionary = _wait(st)
	return not w.has("on") and not w.has("check") and not w.has("any")

static func match_arg(pattern: String, value: String) -> bool:
	if pattern == "*" or pattern == "":
		return true
	if pattern.begins_with("!"):
		return not match_arg(pattern.substr(1), value)
	for alt: String in pattern.split("|"):
		if alt.ends_with("*") and value.begins_with(alt.trim_suffix("*")):
			return true
		if alt == value:
			return true
	return false

func _on_bus(...args: Array) -> void:
	var sig: StringName = args.pop_back()
	if sig == &"scene_changed" and String(args[0]) in ["main_menu", "campaign_start"] and active:
		stop()
		return
	if sig in [&"campaign_started", &"campaign_loaded"] and active and not Game.is_tutorial_campaign():
		stop()   # a real campaign took over
		return
	_signal_hit(String(sig), args)

func _on_overlay_closed(key: StringName) -> void:
	_signal_hit("overlay_closed", [key])

func _signal_hit(sig: String, args: Array) -> void:
	if active and (_waiting_done or _busy):
		_between.append([sig, args])
		return
	if not active:
		return
	var w: Dictionary = _wait(current_step())
	var alts: Array = w.get("any", [w])
	for alt: Variant in alts:
		if alt is Dictionary and wait_matches(alt as Dictionary, sig, args):
			_hits += 1
			if _hits >= int(w.get("count", 1)):
				_complete.call_deferred(_token)
			return

## Does an emitted signal satisfy one {"on", "args"} condition?
static func wait_matches(w: Dictionary, sig: String, args: Array) -> bool:
	if String(w.get("on", "")) != sig:
		return false
	var pats: Array = w.get("args", [])
	for i: int in pats.size():
		if i >= args.size() or not match_arg(str(pats[i]), str(args[i])):
			return false
	return true

func check_state(spec: String) -> bool:
	var kind: String = spec.get_slice(":", 0)
	var arg: String = spec.substr(kind.length() + 1) if spec.contains(":") else ""
	match kind:
		"scene":
			return String(SceneRouter.current_key()) == arg
		"overlay":
			return Overlays.is_open(StringName(arg))
		"no_overlay":
			return not Overlays.is_open(StringName(arg))
		"speed":
			return RealmClock.chosen_speed() == int(arg)
		"speed_running":
			return RealmClock.chosen_speed() > 0
		"army_marching":
			for a: Dictionary in Game.get_armies():
				if String(a.get("owner", "")) == "player" and String(a.get("id", "")) != "home" \
						and String(a.get("state", "")) in ["marching", "besieging"]:
					return true
			return false
		"fief_granted":
			for f: Dictionary in Game.get_fiefs():
				if String(f.get("lord_id", "")) != "":
					return true
			return false
		"realm_mode":
			var sc: Node = get_tree().current_scene
			return sc != null and SceneRouter.current_key() == &"realm" and int(sc.get("mode")) == int(REALM_MODES.get(arg, -1))
		"building":
			for b: Dictionary in Game.get_buildings():
				if String(b.get("def_id", "")) == arg:
					return true
			return false
	return false

# ================================================================ actions

func _run_actions(list: Array) -> void:
	for a: Variant in list:
		var spec: String = str(a)
		var kind: String = spec.get_slice(":", 0)
		var arg: String = spec.substr(kind.length() + 1) if spec.contains(":") else ""
		match kind:
			"campaign":
				if not Game.is_tutorial_campaign():
					RealmClock.reset()
					Game.new_tutorial_campaign()
			"scene":
				await _ensure_scene(StringName(arg))
			"close_overlays":
				Overlays.close_all()
			"speed":
				RealmClock.set_speed(int(arg))
			"select":
				var sc: Node = get_tree().current_scene
				if sc != null and SceneRouter.current_key() == &"realm" and sc.has_method(&"select"):
					if int(sc.get("mode")) != 0 and sc.has_method(&"exit_mode"):
						sc.call(&"exit_mode")
					sc.call(&"select", arg, false)
					sc.set(&"_glide", true)
			"letter":
				Game.tutorial_event(&"letter", arg)
			"raiders":
				Game.tutorial_event(&"raiders")
			"stock":
				Game.tutorial_event(&"stock")
			"battle":
				if SceneRouter.current_key() != &"battle":
					Game.tutorial_event(&"battle")
					await _frames(3)
			_:
				push_warning("TutorialDirector: unknown setup action '%s'" % spec)

func _ensure_scene(key: StringName) -> void:
	var cur: StringName = SceneRouter.current_key()
	if cur == key or cur == &"battle":
		return
	Overlays.close_all()
	match key:
		&"realm":
			if cur == &"city":
				SceneRouter.exit_city()
			else:
				SceneRouter.goto(&"realm")
		&"city":
			if cur != &"realm":
				SceneRouter.goto(&"realm")
				await _frames(2)
			SceneRouter.enter_city()
		_:
			SceneRouter.goto(key)
	await _frames(3)

func _frames(n: int) -> void:
	for i: int in n:
		await get_tree().process_frame

# ================================================================ presentation

## [glyph, text, keyboard key] for a prompt written as [action, text].
static func prompt_parts(p: Variant) -> Array:
	var action: String = ""
	var text: String = ""
	if p is Array and (p as Array).size() >= 2:
		action = str((p as Array)[0])
		text = str((p as Array)[1])
	elif p is Dictionary:
		action = UiStyle.s(p as Dictionary, "action")
		text = UiStyle.s(p as Dictionary, "text")
	return [String(ACTION_GLYPHS.get(action, action)), text, key_text(action)]

## Keyboard key(s) for an input action, e.g. "Tab" for action_triangle.
static func key_text(action: String) -> String:
	if COMPOSITE_KEYS.has(action):
		return String(COMPOSITE_KEYS[action])
	if not InputMap.has_action(StringName(action)):
		return ""
	for ev: InputEvent in InputMap.action_get_events(StringName(action)):
		if ev is InputEventKey:
			var k: InputEventKey = ev
			var code: Key = k.physical_keycode if k.physical_keycode != KEY_NONE else k.keycode
			return OS.get_keycode_string(code)
	return ""

func _show_step(st: Dictionary) -> void:
	var ch: Dictionary = current_chapter()
	var sp: Dictionary = speakers.get(String(st.get("speaker", ch.get("speaker", "steward"))), {})
	var prompts: Array = []
	for p: Variant in st.get("prompts", []):
		prompts.append(prompt_parts(p))
	var lines: Array = st.get("lines", [])
	if lines.is_empty() and st.has("text"):
		lines = [String(st["text"])]
	_panel.show_step({
		"speaker": UiStyle.s(sp, "name", "Your Steward"), "role": UiStyle.s(sp, "role"),
		"ring": Color(UiStyle.s(sp, "color", "#d9ad4d")),
		"chapter": "%d · %s" % [chapter_index + 1, UiStyle.s(ch, "title")],
		"count": "%d/%d" % [step_index + 1, steps_of(chapter_index).size()],
		"lines": lines, "prompts": prompts, "read": is_read_step(st),
		"dim": bool(st.get("dim", false)), "pos": _card_pos(st),
	})
	_update_target()

func _card_pos(st: Dictionary) -> String:
	var p: String = UiStyle.s(st, "pos")
	if p != "":
		return p
	var t: Dictionary = resolve_target(UiStyle.s(st, "target"))
	var r: Rect2 = t.get("rect", Rect2()) as Rect2
	# Keep clear of the spotlight; otherwise sit at the bottom.
	if r.size.x > 0.0 and r.get_center().y > 560.0:
		return "top"
	return "bottom"

func _update_target() -> void:
	var st: Dictionary = current_step()
	var t: Dictionary = resolve_target(UiStyle.s(st, "target"))
	_panel.set_target(t.get("rect", Rect2()) as Rect2, bool(t.get("round", false)))

## {"ok": bool, "rect": Rect2 (screen), "round": bool}. An empty spec is ok
## with an empty rect (no spotlight).
func resolve_target(spec: String) -> Dictionary:
	if spec == "":
		return {"ok": true, "rect": Rect2(), "round": false}
	var kind: String = spec.get_slice(":", 0)
	var arg: String = spec.substr(kind.length() + 1)
	var sc: Node = get_tree().current_scene
	match kind:
		"node":
			var n: Node = sc.find_child(arg, true, false) if sc != null else null
			return _rect_of(n)
		"member":
			return _rect_of(_member(sc, arg))
		"overlay":
			var key: String = arg.get_slice(".", 0)
			var o: Node = _overlay(StringName(key))
			if o == null:
				return {"ok": false, "rect": Rect2(), "round": false}
			if arg.contains("."):
				return _rect_of(_member(o, arg.substr(key.length() + 1)))
			return _rect_of(o.get("frame"))
		"world":
			if sc == null or not sc.has_method(&"tutorial_anchor"):
				return {"ok": false, "rect": Rect2(), "round": false}
			var p: Vector3 = sc.call(&"tutorial_anchor", arg)
			var cam: Camera3D = get_viewport().get_camera_3d()
			if p == Vector3.INF or cam == null:
				return {"ok": false, "rect": Rect2(), "round": false}
			if cam.is_position_behind(p):
				return {"ok": true, "rect": Rect2(), "round": true}
			var sp: Vector2 = cam.unproject_position(p)
			return {"ok": true, "rect": Rect2(sp - Vector2(48, 48), Vector2(96, 96)), "round": true}
	return {"ok": false, "rect": Rect2(), "round": false}

func _overlay(key: StringName) -> Node:
	var layer: Node = Overlays.get_node_or_null(^"OverlayLayer")
	if layer == null:
		return null
	for i: int in range(layer.get_child_count() - 1, -1, -1):
		var o: Node = layer.get_child(i)
		if o is OverlayBase and (o as OverlayBase).key == key and not (o as OverlayBase).closing:
			return o
	return null

static func _member(from: Object, path: String) -> Variant:
	var cur: Variant = from
	for part: String in path.split("."):
		if not (cur is Object) or cur == null:
			return null
		cur = (cur as Object).get(part)
	return cur

## Union of every visible Control found in v (Control, Array, Dictionary values).
static func _rect_of(v: Variant) -> Dictionary:
	var acc: Array[Rect2] = []
	_collect_rects(v, acc, 0)
	if acc.is_empty():
		return {"ok": false, "rect": Rect2(), "round": false}
	var r: Rect2 = acc[0]
	for i: int in range(1, acc.size()):
		r = r.merge(acc[i])
	return {"ok": true, "rect": r, "round": false}

static func _collect_rects(v: Variant, acc: Array[Rect2], depth: int) -> void:
	if depth > 3:
		return
	if v is Control:
		var c: Control = v
		if is_instance_valid(c) and c.is_inside_tree() and c.is_visible_in_tree():
			acc.append(c.get_global_rect())
	elif v is Array:
		for e: Variant in v:
			_collect_rects(e, acc, depth + 1)
	elif v is Dictionary:
		for e: Variant in (v as Dictionary).values():
			_collect_rects(e, acc, depth + 1)

# ================================================================ loop

func _process(delta: float) -> void:
	Trace.tick("tut_dir proc")
	if not active or chapter_index < 0 or step_index < 0 or _busy:
		return
	_update_target()
	if _waiting_done:
		return
	_poll_t += delta
	if _poll_t < POLL_SECONDS:
		return
	_poll_t = 0.0
	if _left_chapter_scene():
		_finish_chapter()
		return
	var w: Dictionary = _wait(current_step())
	var chk: String = String(w.get("check", ""))
	if chk != "" and check_state(chk):
		_complete()

func _input(event: InputEvent) -> void:
	if not active or _busy or _waiting_done or step_index < 0:
		return
	if not is_read_step(current_step()):
		return
	var top: Control = Overlays.top()
	if top is OverlayBase and (top as OverlayBase).key in MENU_OVERLAYS:
		return
	if event.is_action_pressed(&"confirm", false, true):
		get_viewport().set_input_as_handled()
		if Time.get_ticks_msec() - _step_started_ms < read_guard_ms:
			return
		_complete()

# ================================================================ menus

## Chapter picker (main menu and pause menu). Starting from the main menu
## builds the practice realm; from a real campaign it asks first.
func open_menu() -> void:
	var opts: Array = []
	if active:
		opts.append({"label": "Skip This Step", "hint": "Move on to the next instruction.", "value": "skip"})
	elif resume_chapter != "" and chapter_of(resume_chapter) >= 0:
		var rc: Dictionary = chapters[chapter_of(resume_chapter)]
		opts.append({"label": "Resume: %s" % UiStyle.s(rc, "title"), "hint": "Pick up at chapter %d." % (chapter_of(resume_chapter) + 1), "value": "resume"})
	for i: int in chapters.size():
		var c: Dictionary = chapters[i]
		var id: String = UiStyle.s(c, "id")
		opts.append({"label": "%d. %s%s" % [i + 1, UiStyle.s(c, "title"), "   (done)" if completed.has(id) else ""],
			"hint": UiStyle.s(c, "summary"), "value": "chapter:" + id})
	if active:
		opts.append({"label": "Leave the Tutorial", "hint": "Stop the guidance. This practice realm stays yours to play.", "value": "leave"})
	Overlays.open(&"picker", {"title": "The Tutorial", "subtitle": "Your Steward walks you through the realm",
		"options": opts, "on_pick": _on_menu_pick})

func _on_menu_pick(v: Variant) -> void:
	var s: String = str(v)
	if s == "skip":
		skip_step()
	elif s == "leave":
		leave()
	elif s == "resume":
		_start_from_menu(resume_chapter)
	elif s.begins_with("chapter:"):
		_start_from_menu(s.substr(8))

func _start_from_menu(chapter_id: String) -> void:
	if Game.has_campaign() and not Game.is_tutorial_campaign():
		Overlays.open(&"confirm", {"title": "Start the Tutorial?",
			"text": "The tutorial plays in its own practice realm. Unsaved progress in this campaign will be lost.",
			"confirm_label": "Start", "danger": true, "on_confirm": _replace_campaign.bind(chapter_id)})
		return
	start(chapter_id)

func _replace_campaign(chapter_id: String) -> void:
	Game.clear_campaign()
	start(chapter_id)
