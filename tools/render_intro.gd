extends SceneTree
## Dev tool: boots the studio intro as the current scene (as the game does),
## saves a mid-intro frame to docs/screenshots/intro_godot.png, then waits for
## the hand-over and reports which scene SceneRouter moved to. Needs a display:
##   xvfb-run -a -s "-screen 0 1920x1080x24" godot --path . --rendering-driver opengl3 -s res://tools/render_intro.gd

const OUT: String = "res://docs/screenshots/intro_godot.png"
const SHOT_AT_SEC: float = 4.6

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var intro: Node = (load("res://scenes/boot/studio_intro.tscn") as PackedScene).instantiate()
	root.add_child(intro)
	current_scene = intro
	var t0: int = Time.get_ticks_msec()
	while (Time.get_ticks_msec() - t0) < int(SHOT_AT_SEC * 1000.0):
		await process_frame
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	img.save_png(OUT)
	print("saved ", OUT, " ", img.get_size(), " at ", (Time.get_ticks_msec() - t0) / 1000.0, " s")
	var router: Node = root.get_node("SceneRouter")
	while (Time.get_ticks_msec() - t0) < 12000 and router.call("current_key") != &"main_menu":
		await process_frame
	print("handed over to: ", router.call("current_key"), " after ", (Time.get_ticks_msec() - t0) / 1000.0, " s")
	quit(0)
