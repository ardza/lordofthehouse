class_name StudioIntro
extends Control
## Boot scene: plays the Ardza Studios launch intro (rocket lift-off, smoke,
## "ARDZA STUDIOS" logo; about 7.9 s, with its launch sound), then hands over
## to the title menu through SceneRouter.
##
## - Plays once per launch. Returning to the menu later goes straight to the
##   menu scene, so this never shows again until the game is restarted.
## - Any controller button, key or mouse click skips it once 0.3 s have passed.
## - The sound plays on the SFX bus, so the Master and Effects sliders apply.
## - Settings.studio_intro_enabled = false skips it entirely.
##
## The video is a capture of the original web intro (assets/intro/), see CREDITS.md.

signal finished(skipped: bool)

const VIDEO_PATH: String = "res://assets/intro/ardza_intro.ogv"
## Seconds after start before input can skip (so a held button from launch does not).
const SKIP_ARM_SEC: float = 0.3
## Quick fade to black on skip.
const SKIP_FADE_SEC: float = 0.12
## Safety net in case the video never reports that it finished.
const MAX_RUN_SEC: float = 12.0
const IGNORED_KEYS: Array[Key] = [KEY_SHIFT, KEY_CTRL, KEY_ALT, KEY_META, KEY_CAPSLOCK,
	KEY_TAB, KEY_F11, KEY_F12]

## True once the intro has started in this run of the game.
static var played_this_launch: bool = false

## Where to go afterwards (a SceneRouter key).
var next_scene: StringName = &"main_menu"
## Optional override for the hand-over (tests use a recorder). When unset, the
## intro calls SceneRouter.goto(next_scene), but only while it is the current
## scene, so a stray instance (smoke test, editor) never changes scenes.
var route_to: Callable = Callable()

var _video: VideoStreamPlayer
var _age: float = 0.0
var _ending: bool = false
var _handed_over: bool = false
var _prev_mouse_mode: Input.MouseMode = Input.MOUSE_MODE_VISIBLE

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var bg := ColorRect.new()
	bg.color = Color.BLACK
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	var stream: VideoStream = load(VIDEO_PATH) as VideoStream
	if played_this_launch or not Settings.studio_intro_enabled or stream == null:
		_hand_over.call_deferred(false)
		return
	played_this_launch = true
	# Letterbox: keep 16:9 and fit inside any window shape.
	var fit := AspectRatioContainer.new()
	fit.ratio = 16.0 / 9.0
	fit.stretch_mode = AspectRatioContainer.STRETCH_FIT
	fit.alignment_horizontal = AspectRatioContainer.ALIGNMENT_CENTER
	fit.alignment_vertical = AspectRatioContainer.ALIGNMENT_CENTER
	fit.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	fit.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(fit)
	_video = VideoStreamPlayer.new()
	_video.stream = stream
	_video.expand = true
	_video.bus = &"SFX"
	_video.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_video.finished.connect(_on_video_finished)
	fit.add_child(_video)
	_prev_mouse_mode = Input.mouse_mode
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	_video.play()

func is_playing() -> bool:
	return _video != null and _video.is_playing()

func _process(delta: float) -> void:
	_age += delta
	if not _ending and _age > MAX_RUN_SEC:
		_on_video_finished()

func _input(event: InputEvent) -> void:
	if _handed_over:
		return
	if not _is_skip_press(event):
		return
	get_viewport().set_input_as_handled()
	if _age >= SKIP_ARM_SEC:
		skip()

## True for a fresh press of any controller button, key or mouse button.
func _is_skip_press(event: InputEvent) -> bool:
	if event is InputEventJoypadButton:
		return (event as InputEventJoypadButton).pressed
	if event is InputEventKey:
		var k := event as InputEventKey
		return k.pressed and not k.echo and not IGNORED_KEYS.has(k.keycode)
	if event is InputEventMouseButton:
		return (event as InputEventMouseButton).pressed
	return false

## Skip now: a short fade of picture and sound, then on to the menu.
func skip() -> void:
	if _ending:
		return
	_ending = true
	if _video == null:
		_hand_over(true)
		return
	var tw: Tween = create_tween().set_parallel(true)
	tw.tween_property(_video, "modulate", Color.BLACK, SKIP_FADE_SEC)
	tw.tween_property(_video, "volume_db", -60.0, SKIP_FADE_SEC)
	tw.chain().tween_callback(_hand_over.bind(true))

func _on_video_finished() -> void:
	if _ending:
		return
	_ending = true
	_hand_over(false)

func _hand_over(skipped: bool) -> void:
	if _handed_over:
		return
	_handed_over = true
	if _video != null:
		_video.stop()
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = _prev_mouse_mode
	finished.emit(skipped)
	if route_to.is_valid():
		route_to.call(next_scene)
	elif is_inside_tree() and get_tree().current_scene == self:
		SceneRouter.goto(next_scene)
