extends Node
## Load and frame trace for diagnosing crashes on real hardware.
## Writes user://logs/trace.log and flushes every line, so the last line
## survives a hard crash or a driver reset.

const PATH := "user://logs/trace.log"
const WATCH_FRAMES := 120

var _f: FileAccess = null
var _t0: int = 0
var _watch: int = 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = -1000000
	process_physics_priority = -1000000
	DirAccess.make_dir_recursive_absolute("user://logs")
	_f = FileAccess.open(PATH, FileAccess.WRITE)
	_t0 = Time.get_ticks_msec()
	mark("start %s | %s | %s" % [OS.get_name(), RenderingServer.get_video_adapter_name(), RenderingServer.get_current_rendering_driver_name()])
	EventBus.scene_changed.connect(func(_a: Variant = null, _b: Variant = null) -> void: watch("scene changed"))
	RenderingServer.frame_pre_draw.connect(func() -> void: _phase("render begin"))
	RenderingServer.frame_post_draw.connect(func() -> void: _phase("render end"))
	var tail := _Tail.new()
	tail.trace = self
	tail.process_priority = 1000000
	tail.process_physics_priority = 1000000
	add_child.call_deferred(tail)

## Runs after every other node each frame, so a mark from it means all
## scripts' _process (or _physics_process) finished.
class _Tail extends Node:
	var trace: Node = null
	func _ready() -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS
	func _process(_d: float) -> void:
		trace.call(&"_phase", "scripts done")
	func _physics_process(_d: float) -> void:
		trace.call(&"_phase", "physics done")

func _phase(msg: String) -> void:
	if _watch > 0:
		mark(msg)

func _physics_process(_d: float) -> void:
	_phase("physics begin")

func mark(msg: String) -> void:
	if _f == null:
		return
	var vram: float = Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0
	_f.store_line("%8d ms | vram %6.0f MB | %s" % [Time.get_ticks_msec() - _t0, vram, msg])
	_f.flush()

func watch(msg: String) -> void:
	_ticked.clear()
	mark(msg)
	_watch = WATCH_FRAMES

func _process(delta: float) -> void:
	if _watch > 0:
		_watch -= 1
		mark("frame %.1f ms, draws %d, prims %d" % [delta * 1000.0,
			int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
			int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))])
	elif delta > 0.25:
		mark("slow frame %.0f ms" % (delta * 1000.0))

## Marks a script step, only during a watch window and only the first time
## per window, so a hang inside a node's _process shows as the last mark.
var _ticked: Dictionary = {}
func tick(msg: String) -> void:
	if _watch <= 0 or _watch < WATCH_FRAMES - 3:
		return
	var k: String = "%s@%d" % [msg, _watch]
	if _ticked.has(k):
		return
	_ticked[k] = true
	mark(msg)
