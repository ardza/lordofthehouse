extends SceneTree
## CPU frame-time probe for the battle (no GPU work is measured: run it
## headless). Builds the full visual battle (animated MRPG soldiers, props,
## IK, arrows, FX, HUD), fast-forwards to the main clash, then times frames.
##   godot --headless --path . --fixed-fps 120 -s res://scenes/battle/dev_perf.gd
## Env: SIZE=small|medium|large (default large = 120 a side), AT=<sim s>,
##      FRAMES=600, SPEED=1|2 (battle speed).

func _initialize() -> void:
	_run.call_deferred()

func _env(k: String, d: String) -> String:
	var v: String = OS.get_environment(k)
	return v if v != "" else d

func _run() -> void:
	var settings: Node = root.get_node_or_null("Settings")
	if settings != null:
		settings.set("tutorials_enabled", false)
	var data: GDScript = load("res://scenes/battle/dev_battle_data.gd") as GDScript
	var setup: Dictionary = data.call("sized_setup", _env("SIZE", "large"), 4242, "ridge_holder", "brawler")
	var b: Node3D = (load("res://scenes/battle/battle.tscn") as PackedScene).instantiate() as Node3D
	b.set("setup", setup)
	root.add_child(b)
	await process_frame
	b.call("start_fight")
	b.call("simulate_seconds", float(_env("AT", "70")))
	b.set("sim_speed", float(_env("SPEED", "1")))
	for i: int in 30:
		await process_frame
	var n: int = int(_env("FRAMES", "600"))
	var steps: Array[float] = []
	var vis: Array[float] = []
	var wall: Array[float] = []
	var t_prev: int = Time.get_ticks_usec()
	for i: int in n:
		await process_frame
		var now: int = Time.get_ticks_usec()
		wall.append(float(now - t_prev) / 1000.0)
		t_prev = now
		if int(b.get("perf_step_us")) > 0:
			steps.append(float(int(b.get("perf_step_us"))) / 1000.0)
			b.set("perf_step_us", 0)
		vis.append(float(int(b.get("perf_vis_us"))) / 1000.0)
	var alive: int = 0
	var dead: int = 0
	for s_v: Variant in (b.get("soldiers") as Array):
		var st: int = int((s_v as Node).get("state"))
		if st <= 1:
			alive += 1
		elif st == 3:
			dead += 1
	print("PERF size=%s soldiers=%d alive=%d dead=%d t=%.0f speed=%s" % [_env("SIZE", "large"),
		(b.get("soldiers") as Array).size(), alive, dead, float(b.get("time")), _env("SPEED", "1")])
	print("PERF sim step ms (20 Hz, frames with a step): %s" % _stats(steps))
	print("PERF battle visual update ms (per frame): %s" % _stats(vis))
	print("PERF frame wall ms (headless, no GPU): %s" % _stats(wall))
	quit()

func _stats(a: Array[float]) -> String:
	var s: Array[float] = a.duplicate()
	s.sort()
	var sum: float = 0.0
	for v: float in s:
		sum += v
	return "mean %.2f  p50 %.2f  p95 %.2f  p99 %.2f  max %.2f" % [sum / float(s.size()), s[s.size() / 2],
		s[int(s.size() * 0.95)], s[int(s.size() * 0.99)], s[s.size() - 1]]
