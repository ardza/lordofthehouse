extends RefCounted
## The guided tutorial, end to end, in the real scenes:
## - data/tutorial.json is well formed (known signals, actions, targets)
## - the practice realm loads (fixed seed, no crisis, Morcant asleep)
## - every step's target resolves once its step is reached
## - doing each step's action advances it: real Game / Overlays / scene calls
##   where the step needs real state, simulated EventBus emissions otherwise
## - the tutorial battle is fought to the end and won
## - progress persists and a chapter can be resumed

const PROGRESS: String = "user://test_tutorial_progress.cfg"
const TARGET_KINDS: Array[String] = ["node", "member", "overlay", "world"]

var _tree: SceneTree
var _f: Array[String] = []
var _prev_scene: Node = null
var _prev_key: StringName = &""

func run(tree: SceneTree) -> Array[String]:
	_tree = tree
	_prev_scene = tree.current_scene
	_prev_key = SceneRouter.current_key()
	var td: Node = TutorialDirector
	var old_path: String = TutorialDirector.progress_path
	var old_saves: String = SaveSystem.save_dir
	var old_pause: float = TutorialDirector.done_pause
	var old_guard: int = TutorialDirector.read_guard_ms
	var old_battles: bool = Game.battle_requests_enabled
	TutorialDirector.progress_path = PROGRESS
	TutorialDirector.done_pause = 0.0
	TutorialDirector.read_guard_ms = 0
	SaveSystem.save_dir = "user://test_tutorial_saves"
	Game.battle_requests_enabled = true
	TutorialDirector.reset_progress()
	TutorialDirector.offered = false

	_check_data()
	if not _f.is_empty():
		return _f

	if not TutorialDirector.should_offer():
		_f.append("a fresh player should be offered the tutorial")

	TutorialDirector.start("")
	await _until(func() -> bool: return TutorialDirector.step_index == 0 and not bool(td.get("_busy")), 120)
	if not Game.is_tutorial_campaign():
		_f.append("tutorial did not start the practice realm")
	if not Game.get_crisis().is_empty() and bool(Game.get_crisis().get("active", false)):
		_f.append("practice realm must not open with a crisis")
	if SceneRouter.current_key() != &"realm":
		_f.append("tutorial should open on the realm map, got %s" % SceneRouter.current_key())

	for ci: int in TutorialDirector.chapters.size():
		var steps: Array = TutorialDirector.steps_of(ci)
		var cid: String = String((TutorialDirector.chapters[ci] as Dictionary)["id"])
		for si: int in steps.size():
			var st: Dictionary = steps[si]
			var sid: String = "%s.%s" % [cid, String(st.get("id", str(si)))]
			var reached: bool = await _until(func() -> bool:
				return TutorialDirector.chapter_index == ci and TutorialDirector.step_index == si and not bool(td.get("_busy")), 600)
			if not reached:
				_f.append("never reached step %s (at chapter %d step %d, scene %s)" % [sid, TutorialDirector.chapter_index, TutorialDirector.step_index, SceneRouter.current_key()])
				return _cleanup(old_path, old_saves, old_pause, old_guard, old_battles)
			await _frames(2)
			var target: String = String(st.get("target", ""))
			if target != "":
				var r: Dictionary = TutorialDirector.resolve_target(target)
				if not bool(r.get("ok", false)):
					_f.append("step %s: target '%s' did not resolve" % [sid, target])
			await _do_step(sid, st)
			var moved: bool = await _until(func() -> bool:
				return TutorialDirector.chapter_index != ci or TutorialDirector.step_index != si or not TutorialDirector.active, 900)
			if not moved:
				_f.append("step %s did not advance after its action" % sid)
				return _cleanup(old_path, old_saves, old_pause, old_guard, old_battles)
		if not TutorialDirector.completed.has(cid):
			_f.append("chapter %s not marked complete" % cid)

	await _frames(3)
	if TutorialDirector.active:
		_f.append("tutorial should stop after the last chapter")
	if not TutorialDirector.is_complete():
		_f.append("all chapters should be complete")

	# Progress persists and a chapter can be resumed.
	TutorialDirector.completed.erase("council")
	TutorialDirector.resume_chapter = "council"
	TutorialDirector.save_progress()
	TutorialDirector.completed = {}
	TutorialDirector.resume_chapter = ""
	TutorialDirector.load_progress()
	if TutorialDirector.resume_chapter != "council" or not TutorialDirector.completed.has("docket"):
		_f.append("tutorial progress did not survive a reload")
	Overlays.close_all()
	TutorialDirector.start("")
	var resumed: bool = await _until(func() -> bool:
		return TutorialDirector.active and TutorialDirector.chapter_index == TutorialDirector.chapter_of("council") and TutorialDirector.step_index == 0 and not bool(td.get("_busy")), 300)
	if not resumed:
		_f.append("start() did not resume at the saved chapter")
	TutorialDirector.skip_step()
	await _until(func() -> bool: return TutorialDirector.step_index == 1, 60)
	if TutorialDirector.step_index != 1:
		_f.append("skip_step did not move on")
	# An event that lands between steps (during the done pause) is kept for
	# the next step, so a quick player can't strand it (battle "begin").
	td.set("_waiting_done", true)
	td.call("_signal_hit", "player_action", ["battle_start"])
	if (td.get("_between") as Array).size() != 1:
		_f.append("an event between steps was dropped instead of kept for the next step")
	td.set("_waiting_done", false)
	td.set("_between", [])
	return _cleanup(old_path, old_saves, old_pause, old_guard, old_battles)

# ------------------------------------------------------------------ data
func _check_data() -> void:
	if TutorialDirector.chapters.size() < 10:
		_f.append("expected at least 10 chapters, got %d" % TutorialDirector.chapters.size())
	var ids: Dictionary = {}
	for c: Dictionary in TutorialDirector.chapters:
		var cid: String = String(c.get("id", ""))
		if cid == "" or ids.has(cid):
			_f.append("chapter id missing or repeated: '%s'" % cid)
		ids[cid] = true
		var steps: Array = c.get("steps", [])
		if steps.is_empty():
			_f.append("chapter %s has no steps" % cid)
		for s: Variant in steps:
			var st: Dictionary = s
			var lines: Array = st.get("lines", [])
			if lines.is_empty() or lines.size() > 3:
				_f.append("%s.%s: 1-3 lines expected" % [cid, st.get("id", "?")])
			var w: Dictionary = st.get("wait", {})
			var alts: Array = w.get("any", [w])
			for a: Variant in alts:
				var sig: String = String((a as Dictionary).get("on", ""))
				if sig != "" and sig != "overlay_closed" and not EventBus.has_signal(StringName(sig)):
					_f.append("%s.%s waits on unknown signal %s" % [cid, st.get("id", "?"), sig])
			for p: Variant in st.get("prompts", []):
				var parts: Array = TutorialDirector.prompt_parts(p)
				if not TutorialDirector.ACTION_GLYPHS.has(str((p as Array)[0])):
					_f.append("%s.%s: unknown prompt action %s" % [cid, st.get("id", "?"), (p as Array)[0]])
				elif str(parts[2]) == "":
					_f.append("%s.%s: no keyboard key for %s" % [cid, st.get("id", "?"), (p as Array)[0]])
			var t: String = String(st.get("target", ""))
			if t != "" and not (t.get_slice(":", 0) in TARGET_KINDS):
				_f.append("%s.%s: bad target %s" % [cid, st.get("id", "?"), t])

# ------------------------------------------------------------------ drivers
## Does what the player would do for a step.
func _do_step(sid: String, st: Dictionary) -> void:
	var sc: Node = _tree.current_scene
	match sid:
		"realm.cycle":
			sc.call("cycle", 1)
			if String(sc.get("selected_key")) == "capital":
				sc.call("cycle", 1)
		"realm.home":
			sc.call("jump_to_capital")
		"time.play":
			RealmClock.cycle_speed()
		"time.pause":
			RealmClock.toggle_pause()
		"capital.enter":
			sc.call("enter_capital")
		"capital.build_menu":
			sc.call("enter_build_mode", "hovel")
		"capital.place_home":
			_place(sc, "hovel")
		"capital.place_farm":
			_place(sc, "farm")
		"capital.leave_build":
			sc.call("exit_build_mode")
		"edicts.open", "council.open", "codex.open", "muster.war_council", "docket.open":
			var key: StringName = StringName((st["wait"] as Dictionary)["args"][0])
			Overlays.open(key)
		"edicts.seal":
			var e: Dictionary = Game.get_edicts()[0]
			Game.set_edict_active(String(e["id"]), true)
		"edicts.close", "council.close", "codex.close", "muster.raise":
			Overlays.close_top()
		"edicts.to_realm":
			sc.call("exit_to_realm")
		"docket.hear":
			var letters: Array[Dictionary] = Game.get_docket()
			if letters.is_empty():
				_f.append("docket chapter: no letter on the docket")
				return
			Overlays.open(&"hall", {"letter_id": String(letters[0]["id"])})
		"docket.judge":
			var letters2: Array[Dictionary] = Game.get_docket()
			var r: Dictionary = Game.resolve_hearing(String(letters2[0]["id"]), "ask_the_crowd")
			if String(r.get("message", "")) == "":
				_f.append("gambit gave no message")
		"docket.close":
			Overlays.close_all()
		"muster.select_host":
			sc.call("select", "army:home")
		"muster.march":
			sc.call("enter_march", "home")
		"muster.destination":
			sc.call("exit_mode")
			Overlays.open(&"army_orders", {"army_id": "home"})
		"muster.dispatch":
			var dest: String = ""
			for a: Dictionary in Game.get_armies():
				if String(a.get("owner", "")) == "rival":
					dest = String(a.get("parcel_id", ""))
			if dest == "":
				_f.append("no raiders on the map")
				dest = "horse_plains"
			var d: Dictionary = Game.dispatch_army("", {}, dest)
			if not bool(d.get("ok", false)):
				_f.append("dispatch failed: %s" % d.get("message", ""))
			Overlays.close_all()
		"muster.run_time":
			RealmClock.set_speed(1)
		"muster.wait":
			RealmClock.set_speed(0)
			for i: int in 40:
				if SceneRouter.current_key() == &"battle":
					break
				Game.advance_days(1)
				await _frames(1)
			if SceneRouter.current_key() != &"battle":
				_f.append("the raiders and the host never met (no battle after 40 days)")
		"battle.begin":
			(sc as BattleField).start_fight()
			EventBus.player_action.emit(&"battle_start", "")
		"battle.finish":
			var bf: BattleField = sc as BattleField
			var guard: int = 0
			while bf.result.is_empty() and guard < 60:
				bf.simulate_seconds(15.0)
				guard += 1
			if bf.result.is_empty():
				_f.append("tutorial battle never resolved")
				return
			if String(bf.result.get("winner", "")) != "player":
				_f.append("the tutorial battle must be an easy win, got %s" % bf.result.get("winner", ""))
			bf.emit_result()
		"lands.divide":
			sc.call("enter_divide")
		"lands.mark":
			_mark_parcels(sc)
		"lands.grant":
			sc.call("grant_lordship")
		"lands.lord":
			_grant_fief(sc)
		"lands.done":
			Overlays.close_all()
			await _frames(1)
			if int(sc.get("mode")) != 0:
				sc.call("exit_mode")
		_:
			if TutorialDirector.is_read_step(st):
				_press_confirm()
			else:
				_emit_for(st)

func _press_confirm() -> void:
	var ev := InputEventAction.new()
	ev.action = &"confirm"
	ev.pressed = true
	TutorialDirector._input(ev)

## Emits whatever signal the step waits on, with arguments that match.
func _emit_for(st: Dictionary) -> void:
	var w: Dictionary = st.get("wait", {})
	if w.has("any"):
		w = (w["any"] as Array)[0]
	var sig: String = String(w.get("on", ""))
	if sig == "":
		_f.append("step %s has no driver for its check '%s'" % [st.get("id", "?"), w.get("check", "")])
		return
	var args: Array = []
	for p: Variant in w.get("args", []):
		args.append(_sample(str(p)))
	for i: int in int(w.get("count", 1)):
		if sig == "player_action":
			EventBus.player_action.emit(StringName(str(args[0])), str(args[1]) if args.size() > 1 else "")
		else:
			var call_args: Array = [StringName(sig)]
			call_args.append_array(args)
			EventBus.callv("emit_signal", call_args)

static func _sample(pattern: String) -> String:
	if pattern == "*" or pattern == "":
		return "x"
	if pattern.begins_with("!"):
		return "1"
	var first: String = pattern.split("|")[0]
	return first.trim_suffix("*") + ("home" if first.ends_with("*") else "")

func _place(city: Node, def_id: String) -> void:
	var r: float = 18.0
	for i: int in 48:
		var a: float = float(i) * 0.7
		var pos := Vector3(cos(a) * r, 0.0, sin(a) * r)
		if bool(Game.can_place_building(def_id, pos, 0.0).get("ok", false)):
			var uid: int = int(city.call("request_place", def_id, pos, 0.0))
			if uid > 0:
				return
		r += 1.5
	_f.append("could not place a %s in the tutorial city" % def_id)

func _mark_parcels(realm: Node) -> void:
	var terrain: RealmTerrain = realm.get("terrain")
	var cap: Vector3 = realm.call("_seat_pos", "capital")
	var free: Array[int] = []
	for i: int in terrain.parcels.size():
		var p: Dictionary = terrain.parcels[i]
		if String(p["province_id"]) == "capital" and not bool(p.get("seat", false)) and String(p.get("fief_id", "")) == "":
			free.append(i)
	free.sort_custom(func(x: int, y: int) -> bool:
		return terrain.parcel_world(x).distance_to(cap) < terrain.parcel_world(y).distance_to(cap))
	for i: int in free:
		if not bool(realm.call("toggle_parcel", i)):
			continue
		for n: int in terrain.parcel_adj[i]:
			if free.has(n) and bool(realm.call("toggle_parcel", n)):
				return
		realm.call("toggle_parcel", i)
	_f.append("could not mark two touching crown parcels")

func _grant_fief(realm: Node) -> void:
	var draft: Array[int] = realm.get("draft")
	var terrain: RealmTerrain = realm.get("terrain")
	var ids: Array = []
	for i: int in draft:
		ids.append(String(terrain.parcels[i]["id"]))
	var r: Dictionary = Game.create_fief(ids)
	var fid: String = String(r.get("fief_id", ""))
	if fid == "":
		_f.append("create_fief failed: %s" % r.get("message", ""))
		return
	var cands: Array[Dictionary] = Game.get_lord_candidates(fid)
	if cands.is_empty():
		_f.append("no lord candidates")
		return
	var g: Dictionary = Game.grant_fief(fid, String(cands[0]["char_id"]), {"tax_share": 0.2, "levy_share": 0.2, "title": ""})
	if not bool(g.get("ok", false)):
		_f.append("grant_fief failed: %s" % g.get("message", ""))

# ------------------------------------------------------------------ helpers
func _frames(n: int) -> void:
	for i: int in n:
		await _tree.process_frame

func _until(cond: Callable, max_frames: int) -> bool:
	for i: int in max_frames:
		if bool(cond.call()):
			return true
		await _tree.process_frame
	return bool(cond.call())

func _cleanup(old_path: String, old_saves: String, old_pause: float, old_guard: int, old_battles: bool) -> Array[String]:
	TutorialDirector.stop()
	Overlays.close_all()
	# Through the main menu, so the parked realm is freed; then leave no scene
	# behind (the menu would grab focus from later UI tests).
	SceneRouter.goto(&"main_menu")
	Game.clear_campaign()
	if _prev_scene == null and _tree.current_scene != null:
		_tree.current_scene.queue_free()
		_tree.current_scene = null
		SceneRouter.set("_current_key", _prev_key)
	RealmClock.reset()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PROGRESS))
	TutorialDirector.progress_path = old_path
	TutorialDirector.load_progress()
	TutorialDirector.done_pause = old_pause
	TutorialDirector.read_guard_ms = old_guard
	SaveSystem.save_dir = old_saves
	Game.battle_requests_enabled = old_battles
	return _f
