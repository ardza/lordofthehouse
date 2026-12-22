extends SceneTree
## Headless smoke test. Run:
##   godot --headless --path . -s res://tools/smoke_test.gd
## 1. Every autoload exists.
## 2. Every .tscn under scenes/ and ui/ loads and instantiates, then is
##    kept in the tree for a few frames (catches _ready() errors).
## 3. Every res://tests/test_*.gd (extends RefCounted, func run() -> Array[String])
##    runs; returned strings are failures.
## Exit code 0 = pass, 1 = failures.

const AUTOLOADS: Array[String] = ["InputSetup", "EventBus", "Settings", "Data", "Game",
	"RealmClock", "SaveSystem", "AudioDirector", "Haptics", "Overlays", "SceneRouter", "TutorialDirector"]

var failures: Array[String] = []

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	for a: String in AUTOLOADS:
		if root.get_node_or_null(a) == null:
			failures.append("Missing autoload: " + a)
	var scripts: Array[String] = []
	for d: String in ["res://autoload", "res://sim", "res://scenes", "res://ui", "res://audio"]:
		_collect(d, ".gd", scripts)
	for path: String in scripts:
		if load(path) == null:
			failures.append("Script failed to compile: " + path)
	print("  compiled %d scripts" % scripts.size())
	var tests: Array[String] = []
	_collect("res://tests", ".gd", tests)
	for path: String in tests:
		if not path.get_file().begins_with("test_"):
			continue
		var script: GDScript = load(path)
		if script == null:
			failures.append("Test failed to load: " + path)
			continue
		var t: Object = script.new()
		if not t.has_method("run"):
			failures.append("Test has no run(): " + path)
			continue
		var res: Variant = await t.call("run", self)
		if res is Array:
			for f: Variant in res:
				failures.append("%s: %s" % [path.get_file(), str(f)])
		print("  test ", path.get_file(), " -> ", "ok" if (res is Array and (res as Array).is_empty()) else "FAIL")
	var scenes: Array[String] = []
	_collect("res://scenes", ".tscn", scenes)
	_collect("res://ui", ".tscn", scenes)
	for path: String in scenes:
		var ps: PackedScene = load(path)
		if ps == null:
			failures.append("Scene failed to load: " + path)
			continue
		var inst: Node = ps.instantiate()
		if inst == null:
			failures.append("Scene failed to instantiate: " + path)
			continue
		root.add_child(inst)
		for i: int in 3:
			await process_frame
		inst.queue_free()
		await process_frame
		print("  scene ", path, " ok")
	if failures.is_empty():
		print("SMOKE TEST PASSED")
		quit(0)
	else:
		for f: String in failures:
			printerr("FAIL: ", f)
		print("SMOKE TEST FAILED (%d)" % failures.size())
		quit(1)

func _collect(dir_path: String, ext: String, out: Array[String]) -> void:
	var d: DirAccess = DirAccess.open(dir_path)
	if d == null:
		return
	d.list_dir_begin()
	var n: String = d.get_next()
	while n != "":
		if not n.begins_with("."):
			var full: String = dir_path.path_join(n)
			if d.current_is_dir():
				_collect(full, ext, out)
			elif n.ends_with(ext):
				out.append(full)
		n = d.get_next()
	out.sort()
