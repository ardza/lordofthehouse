extends SceneTree
## Dev renderer for the battle scene. Example:
##   xvfb-run -a -s "-screen 0 1920x1080x24" godot --path . --rendering-driver opengl3 \
##     --resolution 1920x1080 -s res://tools/render_battle.gd
## Env: OUT=/path.png  SHOT=overview|clash|rout|intro|at  T=<sec for "at">
##      P / E = doctrines, SEED, YAW / PITCH / DIST camera overrides, HUD=0 hides HUD.
## Everything is accessed dynamically (autoload-dependent classes must not be
## referenced statically from a -s script).

func _initialize() -> void:
	_run.call_deferred()

func _env(k: String, d: String) -> String:
	var v: String = OS.get_environment(k)
	return v if v != "" else d

func _run() -> void:
	var data: GDScript = load("res://scenes/battle/dev_battle_data.gd") as GDScript
	var setup: Dictionary = data.call("test_setup", _env("P", "ridge_holder"), _env("E", "flanker"), int(_env("SEED", "1234")))
	var b: Node = (load("res://scenes/battle/battle.tscn") as PackedScene).instantiate()
	b.set("setup", setup)
	root.add_child(b)
	await process_frame
	var shot: String = _env("SHOT", "overview")
	var cam: Node = b.get("camera")
	var hud: CanvasLayer = b.get("hud") as CanvasLayer
	if shot != "intro":
		b.call("start_fight")
	if _env("HUD", "1") == "0" and hud != null:
		hud.visible = false
	var focus := Vector3.INF
	match shot:
		"clash":
			while not bool(b.get("_first_clash")) and float(b.get("time")) < 300.0:
				b.call("simulate_seconds", 1.0)
			b.call("simulate_seconds", float(_env("AFTER", "4")))
			focus = b.call("hot_point")
		"rout":
			var evs: Array = []
			while float(b.get("time")) < 340.0 and int(b.get("phase")) != 2:
				b.call("simulate_seconds", 1.0)
				evs = b.get("events")
				var found: bool = false
				for e: Variant in evs:
					if String((e as Dictionary)["kind"]) == "rout":
						found = true
				if found:
					break
			b.call("simulate_seconds", float(_env("AFTER", "3")))
			for e: Variant in (b.get("events") as Array):
				if String((e as Dictionary)["kind"]) == "rout":
					focus = (e as Dictionary)["pos"]
					break
		"at":
			b.call("simulate_seconds", float(_env("T", "30")))
	if focus != Vector3.INF:
		cam.call("snap", focus, float(_env("YAW", "0.5")), float(_env("PITCH", "-0.3")), float(_env("DIST", "18")))
	elif OS.get_environment("YAW") != "":
		var piv: Vector3 = Vector3(float(_env("PX", "0")), 0, float(_env("PZ", "30")))
		cam.call("snap", piv, float(_env("YAW", "0")), float(_env("PITCH", "-0.36")), float(_env("DIST", "92")))
	for i: int in int(_env("FRAMES", "40")):
		await process_frame
	var img: Image = root.get_texture().get_image()
	img.save_png(_env("OUT", "/tmp/battle.png"))
	print("saved ", _env("OUT", "/tmp/battle.png"), " t=", b.get("time"))
	quit()
