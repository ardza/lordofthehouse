extends RefCounted
## Studio intro (boot scene): loads, plays the video on the SFX bus, ignores a
## press in the first 0.3 s, skips on any press after that, and routes to the
## title menu after a skip or when the video finishes. Plays once per launch.

const SCENE: String = "res://scenes/boot/studio_intro.tscn"

func run(tree: SceneTree) -> Array[String]:
	var f: Array[String] = []
	var played_before: bool = StudioIntro.played_this_launch
	var enabled_before: bool = Settings.studio_intro_enabled
	Settings.studio_intro_enabled = true
	var ps: PackedScene = load(SCENE) as PackedScene
	if ps == null:
		f.append("scene failed to load")
		return f
	if load(StudioIntro.VIDEO_PATH) == null:
		f.append("intro video failed to load: " + StudioIntro.VIDEO_PATH)

	# --- Skip: early press ignored, later press skips, then routes to the menu.
	StudioIntro.played_this_launch = false
	var routes: Array[StringName] = []
	var a: StudioIntro = ps.instantiate() as StudioIntro
	a.route_to = func(key: StringName) -> void: routes.append(key)
	tree.root.add_child(a)
	await _frames(tree, 3)
	if not a.is_playing():
		f.append("video is not playing after start")
	var player: VideoStreamPlayer = _find_player(a)
	if player == null:
		f.append("no VideoStreamPlayer in the intro")
	elif player.bus != &"SFX":
		f.append("intro audio should use the SFX bus, uses %s" % player.bus)
	if not StudioIntro.played_this_launch:
		f.append("played_this_launch not set")
	var early := InputEventJoypadButton.new()
	early.button_index = JOY_BUTTON_A
	early.pressed = true
	a._input(early)
	await _frames(tree, 2)
	if not routes.is_empty():
		f.append("a press before 0.3 s must not skip")
	await tree.create_timer(StudioIntro.SKIP_ARM_SEC + 0.05).timeout
	var press := InputEventJoypadButton.new()
	press.button_index = JOY_BUTTON_X
	press.pressed = true
	a._input(press)
	await tree.create_timer(StudioIntro.SKIP_FADE_SEC + 0.15).timeout
	if not _routed_once(routes):
		f.append("skip should route once to main_menu, got %s" % str(routes))
	a.queue_free()
	await tree.process_frame

	# --- Finish: the video ending routes to the menu.
	StudioIntro.played_this_launch = false
	var routes2: Array[StringName] = []
	var b: StudioIntro = ps.instantiate() as StudioIntro
	b.route_to = func(key: StringName) -> void: routes2.append(key)
	tree.root.add_child(b)
	await _frames(tree, 2)
	var p2: VideoStreamPlayer = _find_player(b)
	if p2 != null:
		p2.finished.emit()
	await tree.process_frame
	if not _routed_once(routes2):
		f.append("finish should route once to main_menu, got %s" % str(routes2))
	b.queue_free()
	await tree.process_frame

	# --- Once per launch: a second boot goes straight to the menu, no video.
	var routes3: Array[StringName] = []
	var c: StudioIntro = ps.instantiate() as StudioIntro
	c.route_to = func(key: StringName) -> void: routes3.append(key)
	tree.root.add_child(c)
	await _frames(tree, 2)
	if c.is_playing() or _find_player(c) != null:
		f.append("intro must not play twice in one launch")
	if not _routed_once(routes3):
		f.append("second boot should route straight to main_menu, got %s" % str(routes3))
	c.queue_free()
	await tree.process_frame

	StudioIntro.played_this_launch = played_before
	Settings.studio_intro_enabled = enabled_before
	return f

func _routed_once(routes: Array[StringName]) -> bool:
	return routes.size() == 1 and routes[0] == &"main_menu"

func _find_player(n: Node) -> VideoStreamPlayer:
	if n is VideoStreamPlayer:
		return n as VideoStreamPlayer
	for ch: Node in n.get_children():
		var p: VideoStreamPlayer = _find_player(ch)
		if p != null:
			return p
	return null

func _frames(tree: SceneTree, n: int) -> void:
	for i: int in n:
		await tree.process_frame
