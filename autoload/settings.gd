extends Node
## Player settings persisted to user://settings.cfg (separate from saves).

const PATH: String = "user://settings.cfg"

var master_volume: float = 0.9
var music_volume: float = 0.6
var sfx_volume: float = 0.85
var rumble_enabled: bool = true
var rumble_strength: float = 1.0
var ui_scale: float = 1.0           # 1.0 = 1080p baseline; UI applies via content_scale_factor
var tutorials_enabled: bool = true
## Play the Ardza Studios intro when the game starts.
var studio_intro_enabled: bool = true
## Frame-rate cap. 0 = no cap: VSync follows the display (60 Hz TV -> 60, 120 Hz TV -> 120).
var frame_cap: int = 0
const FRAME_CAPS: Array[int] = [0, 60, 120, 144, 165, 240]
var seen_hints: Dictionary = {}      # hint_id -> true

signal changed

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_buses()
	load_settings()
	apply()

func _ensure_buses() -> void:
	for bus_name: String in ["Music", "SFX", "UI", "Ambience"]:
		if AudioServer.get_bus_index(bus_name) == -1:
			AudioServer.add_bus()
			var idx: int = AudioServer.bus_count - 1
			AudioServer.set_bus_name(idx, bus_name)
			AudioServer.set_bus_send(idx, &"Master")
	# UI and Ambience follow the SFX slider.
	AudioServer.set_bus_send(AudioServer.get_bus_index("UI"), &"SFX")
	AudioServer.set_bus_send(AudioServer.get_bus_index("Ambience"), &"SFX")

func apply() -> void:
	_set_bus("Master", master_volume)
	_set_bus("Music", music_volume)
	_set_bus("SFX", sfx_volume)
	var win: Window = get_tree().root
	win.content_scale_factor = ui_scale
	Engine.max_fps = frame_cap
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED)
	changed.emit()

func _set_bus(bus_name: String, linear: float) -> void:
	var idx: int = AudioServer.get_bus_index(bus_name)
	if idx < 0:
		return
	AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(linear, 0.0001)))
	AudioServer.set_bus_mute(idx, linear <= 0.001)

func mark_hint_seen(hint_id: String) -> void:
	seen_hints[hint_id] = true
	save_settings()

func is_hint_seen(hint_id: String) -> bool:
	return seen_hints.has(hint_id)

func reset_hints() -> void:
	seen_hints.clear()
	save_settings()

func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("audio", "master", master_volume)
	cfg.set_value("audio", "music", music_volume)
	cfg.set_value("audio", "sfx", sfx_volume)
	cfg.set_value("input", "rumble", rumble_enabled)
	cfg.set_value("input", "rumble_strength", rumble_strength)
	cfg.set_value("display", "ui_scale", ui_scale)
	cfg.set_value("display", "frame_cap", frame_cap)
	cfg.set_value("display", "studio_intro", studio_intro_enabled)
	cfg.set_value("tutorial", "enabled", tutorials_enabled)
	cfg.set_value("tutorial", "seen", seen_hints)
	cfg.save(PATH)

func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		return
	master_volume = float(cfg.get_value("audio", "master", master_volume))
	music_volume = float(cfg.get_value("audio", "music", music_volume))
	sfx_volume = float(cfg.get_value("audio", "sfx", sfx_volume))
	rumble_enabled = bool(cfg.get_value("input", "rumble", rumble_enabled))
	rumble_strength = float(cfg.get_value("input", "rumble_strength", rumble_strength))
	ui_scale = clampf(float(cfg.get_value("display", "ui_scale", ui_scale)), 0.75, 1.5)
	frame_cap = int(cfg.get_value("display", "frame_cap", frame_cap))
	if not FRAME_CAPS.has(frame_cap):
		frame_cap = 0
	studio_intro_enabled = bool(cfg.get_value("display", "studio_intro", studio_intro_enabled))
	tutorials_enabled = bool(cfg.get_value("tutorial", "enabled", tutorials_enabled))
	var seen: Variant = cfg.get_value("tutorial", "seen", {})
	seen_hints = seen if seen is Dictionary else {}
