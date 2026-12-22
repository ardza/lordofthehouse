extends Node
## Load and frame trace for diagnosing crashes on real hardware.
## Writes user://logs/trace.log and flushes every line, so the last line
## survives a hard crash or a driver reset.

const PATH := "user://logs/trace.log"
const WATCH_FRAMES := 240

var _f: FileAccess = null
var _t0: int = 0
var _watch: int = 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	DirAccess.make_dir_recursive_absolute("user://logs")
	_f = FileAccess.open(PATH, FileAccess.WRITE)
	_t0 = Time.get_ticks_msec()
	mark("start %s | %s | %s" % [OS.get_name(), RenderingServer.get_video_adapter_name(), RenderingServer.get_current_rendering_driver_name()])
	EventBus.scene_changed.connect(func(_a: Variant = null, _b: Variant = null) -> void: watch("scene changed"))

func mark(msg: String) -> void:
	if _f == null:
		return
	var vram: float = Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0
	_f.store_line("%8d ms | vram %6.0f MB | %s" % [Time.get_ticks_msec() - _t0, vram, msg])
	_f.flush()

func watch(msg: String) -> void:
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
