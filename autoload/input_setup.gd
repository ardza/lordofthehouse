extends Node
## Registers every gameplay input action at startup, so the whole game is
## playable on a PS5 DualSense alone (keyboard/mouse are fallbacks).
##
## DualSense mapping (Godot uses SDL / Xbox-style indices):
##   Cross = JOY_BUTTON_A        -> "confirm" (also ui_accept)
##   Circle = JOY_BUTTON_B       -> "back" (also ui_cancel)
##   Square = JOY_BUTTON_X       -> "action_square" (build: toggle Snap/Free)
##   Triangle = JOY_BUTTON_Y     -> "action_triangle" (context: info / council)
##   L1 / R1                     -> "tab_prev" / "tab_next" (also rotate in build mode)
##   L2 / R2 (axis)              -> "zoom_out" / "zoom_in"
##   L3 / R3                     -> "stick_l3" / "stick_r3" (L3 = alt Snap toggle)
##   Options = JOY_BUTTON_START  -> "menu" (pause / settings)
##   Create = JOY_BUTTON_BACK    -> "map" (quick: realm map / speed cycle)
##   Touchpad = JOY_BUTTON_TOUCHPAD -> "map" as well
##   D-pad                       -> ui_up/down/left/right + "dpad_*"
##   Left stick                  -> "move_*" (cursor / camera pan)
##   Right stick                 -> "cam_*" (orbit / pitch)

const DEADZONE: float = 0.22

func _enter_tree() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_setup()

func _setup() -> void:
	_add_joy_button(&"confirm", JOY_BUTTON_A, [KEY_ENTER, KEY_SPACE])
	_add_joy_button(&"back", JOY_BUTTON_B, [KEY_ESCAPE, KEY_BACKSPACE])
	_add_joy_button(&"action_square", JOY_BUTTON_X, [KEY_F])
	_add_joy_button(&"action_triangle", JOY_BUTTON_Y, [KEY_TAB])
	_add_joy_button(&"tab_prev", JOY_BUTTON_LEFT_SHOULDER, [KEY_Q])
	_add_joy_button(&"tab_next", JOY_BUTTON_RIGHT_SHOULDER, [KEY_E])
	_add_joy_button(&"stick_l3", JOY_BUTTON_LEFT_STICK, [KEY_G])
	_add_joy_button(&"stick_r3", JOY_BUTTON_RIGHT_STICK, [KEY_H])
	_add_joy_button(&"menu", JOY_BUTTON_START, [KEY_P, KEY_F10])
	_add_joy_button(&"map", JOY_BUTTON_BACK, [KEY_M])
	_add_joy_button(&"map", JOY_BUTTON_TOUCHPAD, [])
	_add_joy_button(&"dpad_up", JOY_BUTTON_DPAD_UP, [KEY_UP])
	_add_joy_button(&"dpad_down", JOY_BUTTON_DPAD_DOWN, [KEY_DOWN])
	_add_joy_button(&"dpad_left", JOY_BUTTON_DPAD_LEFT, [KEY_LEFT])
	_add_joy_button(&"dpad_right", JOY_BUTTON_DPAD_RIGHT, [KEY_RIGHT])

	_add_axis(&"zoom_in", JOY_AXIS_TRIGGER_RIGHT, 1.0, [KEY_R, KEY_PAGEUP])
	_add_axis(&"zoom_out", JOY_AXIS_TRIGGER_LEFT, 1.0, [KEY_T, KEY_PAGEDOWN])
	_add_axis(&"move_left", JOY_AXIS_LEFT_X, -1.0, [KEY_A])
	_add_axis(&"move_right", JOY_AXIS_LEFT_X, 1.0, [KEY_D])
	_add_axis(&"move_up", JOY_AXIS_LEFT_Y, -1.0, [KEY_W])
	_add_axis(&"move_down", JOY_AXIS_LEFT_Y, 1.0, [KEY_S])
	_add_axis(&"cam_left", JOY_AXIS_RIGHT_X, -1.0, [KEY_J])
	_add_axis(&"cam_right", JOY_AXIS_RIGHT_X, 1.0, [KEY_L])
	_add_axis(&"cam_up", JOY_AXIS_RIGHT_Y, -1.0, [KEY_I])
	_add_axis(&"cam_down", JOY_AXIS_RIGHT_Y, 1.0, [KEY_K])

	# Make the built-in UI actions controller-complete too.
	_add_joy_button(&"ui_accept", JOY_BUTTON_A, [])
	_add_joy_button(&"ui_cancel", JOY_BUTTON_B, [])
	_add_axis(&"ui_left", JOY_AXIS_LEFT_X, -1.0, [])
	_add_axis(&"ui_right", JOY_AXIS_LEFT_X, 1.0, [])
	_add_axis(&"ui_up", JOY_AXIS_LEFT_Y, -1.0, [])
	_add_axis(&"ui_down", JOY_AXIS_LEFT_Y, 1.0, [])

func _ensure(action: StringName) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, DEADZONE)
	else:
		InputMap.action_set_deadzone(action, DEADZONE)

func _add_joy_button(action: StringName, button: JoyButton, keys: Array) -> void:
	_ensure(action)
	var ev := InputEventJoypadButton.new()
	ev.button_index = button
	ev.device = -1
	if not InputMap.action_has_event(action, ev):
		InputMap.action_add_event(action, ev)
	_add_keys(action, keys)

func _add_axis(action: StringName, axis: JoyAxis, dir: float, keys: Array) -> void:
	_ensure(action)
	var ev := InputEventJoypadMotion.new()
	ev.axis = axis
	ev.axis_value = dir
	ev.device = -1
	if not InputMap.action_has_event(action, ev):
		InputMap.action_add_event(action, ev)
	_add_keys(action, keys)

func _add_keys(action: StringName, keys: Array) -> void:
	for k: Variant in keys:
		var kev := InputEventKey.new()
		kev.physical_keycode = k as Key
		if not InputMap.action_has_event(action, kev):
			InputMap.action_add_event(action, kev)

## Left stick / WASD as a vector (x = right, y = down). Already deadzoned.
static func move_vector() -> Vector2:
	return Input.get_vector(&"move_left", &"move_right", &"move_up", &"move_down")

## Right stick / IJKL as a vector.
static func cam_vector() -> Vector2:
	return Input.get_vector(&"cam_left", &"cam_right", &"cam_up", &"cam_down")

## -1..1, positive = zoom in.
static func zoom_axis() -> float:
	return Input.get_action_strength(&"zoom_in") - Input.get_action_strength(&"zoom_out")
