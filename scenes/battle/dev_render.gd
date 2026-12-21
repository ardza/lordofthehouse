extends SceneTree
## Dev renderer for battle review shots (one battle, several moments).
##   xvfb-run -a -s "-screen 0 1920x1080x24" godot --path . --rendering-driver opengl3 \
##     --resolution 1920x1080 --fixed-fps 30 -s res://scenes/battle/dev_render.gd
## Env: SHOTS=overview,archers,clash,rout  OUT=<dir>  PREFIX=battle_r2_
##      SIZE=small|medium|large (BattleDevData.sized_setup) else the dev setup,
##      SEED, P / E doctrines, HUD=0 hides the HUD, FRAMES (per shot).
## Autoload-dependent classes are reached dynamically (-s script rule).

var b: Node3D
var cam: Node3D
var out_dir: String
var prefix: String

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
	var setup: Dictionary
	if _env("SIZE", "") != "":
		setup = data.call("sized_setup", _env("SIZE", "medium"), int(_env("SEED", "4242")), _env("P", "ridge_holder"), _env("E", "brawler"))
	else:
		setup = data.call("test_setup", _env("P", "ridge_holder"), _env("E", "flanker"), int(_env("SEED", "1234")))
	b = (load("res://scenes/battle/battle.tscn") as PackedScene).instantiate() as Node3D
	b.set("setup", setup)
	root.add_child(b)
	await process_frame
	cam = b.get("camera") as Node3D
	out_dir = _env("OUT", "res://docs/screenshots")
	prefix = _env("PREFIX", "battle_r2_")
	b.call("start_fight")
	var hud: CanvasLayer = b.get("hud") as CanvasLayer
	if _env("HUD", "1") == "0" and hud != null:
		hud.visible = false
	elif hud != null and _env("LEGEND", "0") != "1":
		# Shots come long after the opening seconds: show the folded legend.
		hud.call("collapse_legend")
	var want: PackedStringArray = _env("SHOTS", "overview,archers,clash,rout").split(",")
	var done: Dictionary = {}
	var clash_t: float = -1.0
	var rout_t: float = -1.0
	while float(b.get("time")) < 420.0 and done.size() < want.size():
		b.call("simulate_seconds", 0.25)
		var t: float = float(b.get("time"))
		if clash_t < 0.0 and bool(b.get("_first_clash")):
			clash_t = t
		if rout_t < 0.0:
			for e: Variant in (b.get("events") as Array):
				if String((e as Dictionary)["kind"]) == "rout":
					rout_t = t
					break
		if want.has("overview") and not done.has("overview") and t >= float(_env("OVERVIEW_T", "62")):
			await _shot("overview", _overview_cam())
			done["overview"] = true
		if want.has("archers") and not done.has("archers"):
			var a: Node3D = _drawing_archer()
			if a != null:
				await _shot("archers", _archer_cam(a), 22)
				done["archers"] = true
		if want.has("clash") and not done.has("clash") and clash_t >= 0.0 and t >= clash_t + float(_env("CLASH_AFTER", "10")) \
				and _dead() >= int(_env("CLASH_DEAD", "10")):
			await _shot("clash", _clash_cam())
			done["clash"] = true
		if want.has("rout") and not done.has("rout") and rout_t >= 0.0 and t >= rout_t + float(_env("ROUT_AFTER", "5")):
			await _shot("rout", _rout_cam())
			done["rout"] = true
	print("dev_render done t=", b.get("time"), " shots=", done.keys())
	quit()

## [pivot, yaw, pitch, dist]
func _overview_cam() -> Array:
	var p: Vector3 = (b.call("_army_center", 0) as Vector3).lerp(b.call("_army_center", 1) as Vector3, 0.35)
	return [p, 0.5, -0.36, 78.0]

## Low, close, from the flank of the busiest stretch of the line, so both
## sides' front ranks are in frame.
func _clash_cam() -> Array:
	var fighters: Array[Node3D] = []
	for s_v: Variant in (b.get("soldiers") as Array):
		var s: Node3D = s_v as Node3D
		if int(s.get("state")) == 1 and int(s.get("side")) == 0 and s.get("target") != null:
			fighters.append(s)
	if fighters.is_empty():
		return [b.call("hot_point"), 1.2, -0.1, 9.0]
	# Densest knot of fighting men.
	var best: Node3D = fighters[0]
	var bn: int = 0
	for a: Node3D in fighters:
		var n: int = 0
		for o: Node3D in fighters:
			if (a.get("pos") as Vector3).distance_to(o.get("pos") as Vector3) < 6.0:
				n += 1
		if n > bn:
			bn = n
			best = a
	var c := Vector3.ZERO
	var dir := Vector3.ZERO
	var k: int = 0
	for o: Node3D in fighters:
		if (best.get("pos") as Vector3).distance_to(o.get("pos") as Vector3) < 6.0:
			c += o.get("pos") as Vector3
			dir += ((o.get("target") as Node3D).get("pos") as Vector3) - (o.get("pos") as Vector3)
			k += 1
	c /= float(k)
	dir.y = 0.0
	var face: float = atan2(-dir.x, -dir.z)
	# Camera beside the line (+90 deg), a little behind our men.
	# Side-on to the line, from whichever side keeps the sun behind the camera
	# (backlit steel reads as black slabs).
	var off: float = float(_env("CLASH_YAW", "1.7"))
	var yaw: float = face + off
	var sun_f: Vector3 = _sun_forward()
	if sun_f != Vector3.ZERO:
		var look_a := Vector3(-sin(face + off), 0.0, -cos(face + off))
		var look_b := Vector3(-sin(face - off), 0.0, -cos(face - off))
		if look_b.dot(sun_f) > look_a.dot(sun_f):
			yaw = face - off
	return [c + dir.normalized() * 0.8, yaw, float(_env("CLASH_PITCH", "-0.12")), float(_env("CLASH_DIST", "7.5"))]

func _sun_forward() -> Vector3:
	for n: Node in b.find_children("*", "DirectionalLight3D", true, false):
		var f: Vector3 = -(n as DirectionalLight3D).global_transform.basis.z
		f.y = 0.0
		return f.normalized()
	return Vector3.ZERO

func _dead() -> int:
	var n: int = 0
	for s_v: Variant in (b.get("soldiers") as Array):
		if int((s_v as Node).get("state")) == 3:
			n += 1
	return n

## Behind the routers, over the winners' shoulders, as they turn and run.
func _rout_cam() -> Array:
	for r_v: Variant in (b.get("regiments") as Array):
		var r: RefCounted = r_v
		if int(r.get("status")) == 2 and int(r.call("present_count")) > 0 and String(r.get("role")) != "general":
			var c: Vector3 = r.call("centroid") as Vector3
			var away: float = 1.0 if int(r.get("side")) == 0 else -1.0
			# Camera on the battle side of the routers, looking the way they run.
			var yaw: float = (PI if away > 0.0 else 0.0) + 0.45
			return [c + Vector3(0, 0, away * 3.0), yaw, -0.3, 24.0]
	return [b.call("hot_point"), 0.5, -0.25, 24.0]

func _drawing_archer() -> Node3D:
	for s_v: Variant in (b.get("soldiers") as Array):
		var s: Node3D = s_v as Node3D
		if int(s.get("side")) == 0 and String(s.get("role")) == "ranged" and float(s.get("aim_t")) > 1.2:
			return s
	return null

func _archer_cam(a: Node3D) -> Array:
	var fwd: Vector3 = (a.get("aim_at") as Vector3) - (a.get("pos") as Vector3)
	fwd.y = 0.0
	fwd = fwd.normalized()
	# Behind-and-beside the archer line, looking downrange.
	var yaw: float = atan2(-fwd.x, -fwd.z) + 0.75
	return [(a.get("pos") as Vector3) + fwd * 3.0, yaw, -0.12, 10.0]

func _shot(name: String, c: Array, frames: int = -1) -> void:
	cam.call("snap", c[0], c[1], c[2], c[3])
	var n: int = frames if frames > 0 else int(_env("FRAMES", "18"))
	for i: int in n:
		await process_frame
	var img: Image = root.get_texture().get_image()
	var path: String = "%s/%s%s.png" % [out_dir, prefix, name]
	img.save_png(ProjectSettings.globalize_path(path) if path.begins_with("res://") else path)
	print("saved ", path, " t=", b.get("time"))
