extends SceneTree
## Dev renderer for the guided tutorial. Needs a display:
##   xvfb-run -a -s "-screen 0 1920x1080x24" godot --path . --rendering-driver opengl3 \
##     --resolution 1920x1080 -s res://tools/render_tutorial.gd
## Env: SHOT=map|muster|build|hall|battle (default map),
##      OUT=<png path> (default docs/screenshots/tutorial_<shot>.png)

var td: Node

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	td = root.get_node("TutorialDirector")
	td.set("done_pause", 0.0)
	td.set("read_guard_ms", 0)
	td.set("progress_path", "user://render_tutorial_progress.cfg")
	var shot: String = OS.get_environment("SHOT")
	if shot == "":
		shot = "map"
	var out: String = OS.get_environment("OUT")
	if out == "":
		out = ProjectSettings.globalize_path("res://docs/screenshots/tutorial_%s.png" % shot)
	match shot:
		"map":
			await _start("realm")
			current_scene.call("cycle", 1)
			if String(current_scene.get("selected_key")) == "capital":
				current_scene.call("cycle", 1)
			current_scene.set("zoom", 90.0)
			await _goto("card")
		"muster":
			await _start("muster")
			current_scene.set("zoom", 150.0)
			current_scene.set("pitch", 62.0)
			var a: Vector3 = current_scene.call("tutorial_anchor", "army:rival")
			var c: Vector3 = current_scene.call("tutorial_anchor", "capital")
			current_scene.call("select", "", false)
			current_scene.set("_glide", false)
			current_scene.set("focus", c.lerp(a, 0.5))
		"build":
			await _start("capital")
			current_scene.call("enter_capital")
			await _until(func() -> bool: return String(root.get_node("SceneRouter").call("current_key")) == "city", 200)
			await _goto("build_menu")
			current_scene.call("enter_build_mode", "hovel")
			await _goto("place_home")
		"hall":
			await _start("docket")
			await _goto("open")
			root.get_node("Overlays").call("open", &"docket")
			await _goto("hear")
		"battle":
			await _start("battle")
			await _until(func() -> bool: return current_scene != null and current_scene.has_method("simulate_seconds"), 300)
			var bf: Node = current_scene
			await _goto("begin")
			bf.call("start_fight")
			bf.call("simulate_seconds", 60.0)
			await _goto("morale")
	# Software GL under xvfb manages a few frames a second; enough to settle tweens.
	var settle: int = int(OS.get_environment("FRAMES")) if OS.get_environment("FRAMES") != "" else 12
	for i: int in settle:
		await process_frame
	var img: Image = root.get_texture().get_image()
	img.save_png(out)
	print("wrote ", out)
	quit(0)

func _start(chapter: String) -> void:
	td.call("start", chapter)
	await _until(func() -> bool: return int(td.get("step_index")) == 0 and not bool(td.get("_busy")), 400)
	for i: int in 3:
		await process_frame

func _goto(step_id: String) -> void:
	for guard: int in 20:
		var st: Dictionary = td.call("current_step")
		if String(st.get("id", "")) == step_id:
			break
		var si: int = int(td.get("step_index"))
		td.call("skip_step")
		await _until(func() -> bool: return int(td.get("step_index")) != si and not bool(td.get("_busy")), 200)
	for i: int in 2:
		await process_frame

func _until(cond: Callable, max_frames: int) -> bool:
	for i: int in max_frames:
		if bool(cond.call()):
			return true
		await process_frame
	return bool(cond.call())
