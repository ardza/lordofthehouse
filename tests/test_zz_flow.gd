extends RefCounted
## End-to-end campaign loop through the REAL scenes and SceneRouter:
## new campaign -> realm (set 2x) -> city (realm frozen) -> back (2x restored)
## -> attack a province -> battle scene -> fight to the end -> result applied
## -> back on the realm with the exact prior speed -> save -> load round-trip.
## Named test_zz_* so it runs after the unit tests.

const SLOT: String = "slot_3"

func run(tree: SceneTree) -> Array[String]:
	var f: Array[String] = []
	var old_dir: String = SaveSystem.save_dir
	SaveSystem.save_dir = "user://test_flow_saves"
	var hints_before: bool = Settings.tutorials_enabled
	Settings.tutorials_enabled = false

	Game.new_campaign("House Testwick", {"emblem": "stag", "primary": Color(0.6, 0.1, 0.1), "secondary": Color(0.9, 0.75, 0.3)}, "iron_oath", 4242)
	if not Game.has_campaign():
		f.append("new_campaign did not start a campaign")
		return _cleanup(f, old_dir, hints_before)

	SceneRouter.goto(&"realm")
	await _frames(tree, 4)
	if SceneRouter.current_key() != &"realm":
		f.append("expected realm scene, got %s" % SceneRouter.current_key())
	RealmClock.set_speed(2)
	var day0: int = Game.get_day()

	# --- City round trip keeps the exact speed --------------------------------
	SceneRouter.enter_city()
	await _frames(tree, 4)
	if SceneRouter.current_key() != &"city":
		f.append("enter_city did not load the city")
	if RealmClock.effective_speed() != 0:
		f.append("realm time must freeze in the city")
	await tree.create_timer(0.6).timeout
	if Game.get_day() != day0:
		f.append("days advanced while in the city")
	SceneRouter.exit_city()
	await _frames(tree, 4)
	if SceneRouter.current_key() != &"realm":
		f.append("exit_city did not return to the realm")
	if RealmClock.effective_speed() != 2:
		f.append("speed after city should be 2x, got %d" % RealmClock.effective_speed())

	# --- Battle round trip ------------------------------------------------------
	RealmClock.set_speed(0)   # player paused before marching: must stay paused after
	var target: String = ""
	for p: Dictionary in Game.get_provinces():
		if String(p.get("owner", "")) != "player":
			target = String(p.get("id", ""))
			break
	if target == "":
		f.append("no attackable province found")
		return _cleanup(f, old_dir, hints_before)
	var setup: Dictionary = Game.make_battle_setup(target, true)
	for side: String in ["player", "enemy"]:
		var n: int = 0
		for e: Variant in ((setup.get(side, {}) as Dictionary).get("army", []) as Array):
			n += int((e as Dictionary).get("count", 0))
		if n < 20 or n > 120:
			f.append("%s army size %d out of range" % [side, n])
	EventBus.battle_requested.emit(setup)
	await _frames(tree, 6)
	if SceneRouter.current_key() != &"battle":
		f.append("battle_requested did not open the battle")
		return _cleanup(f, old_dir, hints_before)
	var bf: BattleField = tree.current_scene as BattleField
	if bf == null:
		f.append("battle scene root is not a BattleField")
		return _cleanup(f, old_dir, hints_before)
	if not SaveSystem.read_slot("auto").has("game"):
		f.append("no autosave was written before the battle")
	var guard: int = 0
	while bf.result.is_empty() and guard < 40:
		bf.simulate_seconds(15.0)
		guard += 1
	if bf.result.is_empty():
		f.append("battle never resolved")
		return _cleanup(f, old_dir, hints_before)
	var res: Dictionary = bf.result
	for k: String in ["winner", "player_losses", "enemy_losses", "province_id", "summary_lines"]:
		if not res.has(k):
			f.append("battle result missing '%s'" % k)
	if String(res.get("province_id", "")) != target:
		f.append("battle result province_id was not echoed")
	bf.emit_result()
	await _frames(tree, 6)
	if Game.is_game_over():
		f.append("a field battle over a province should not end the game")
	elif SceneRouter.current_key() != &"realm":
		f.append("after battle expected realm, got %s" % SceneRouter.current_key())
	if RealmClock.effective_speed() != 0:
		f.append("paused before battle must stay paused after it")

	# --- Save / load round trip ---------------------------------------------------
	var before: String = JSON.stringify(Game.to_save_dict())
	if not SaveSystem.save_to(SLOT):
		f.append("save_to failed")
	Game.advance_days(45)
	if not SaveSystem.load_from(SLOT):
		f.append("load_from failed")
	await _frames(tree, 4)
	if JSON.stringify(Game.to_save_dict()) != before:
		f.append("save/load did not round-trip the campaign")
	if SceneRouter.current_key() != &"realm":
		f.append("load_from should land on the realm")
	return _cleanup(f, old_dir, hints_before)

func _frames(tree: SceneTree, n: int) -> void:
	for i: int in n:
		await tree.process_frame

func _cleanup(f: Array[String], old_dir: String, hints: bool) -> Array[String]:
	for slot: String in ["auto", SLOT]:
		SaveSystem.delete_slot(slot)
	SaveSystem.save_dir = old_dir
	Settings.tutorials_enabled = hints
	Overlays.close_all()
	RealmClock.reset()
	RealmClock.running = false
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree.current_scene != null:
		tree.current_scene.queue_free()
		tree.current_scene = null
	if Game.has_method("clear_campaign"):
		Game.call("clear_campaign")
	return f
