extends OverlayBase
## Settings: volumes, rumble, UI scale, studio intro, controls glossary, reset tips. Applies live, saves on close.

const SCALES: Array = [0.85, 1.0, 1.15, 1.3]

var _items: Array[Control] = []

func build() -> void:
	max_size = Vector2(1200, 940)
	set_title("Settings")
	var sc := UiStyle.scroller()
	body.add_child(sc)
	var list := UiStyle.vbox(14)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(list)
	list.add_child(UiStyle.label("Sound", &"SubHeading"))
	_slider(list, "Master", Settings.master_volume, func(v: float) -> void: Settings.master_volume = v)
	_slider(list, "Music", Settings.music_volume, func(v: float) -> void: Settings.music_volume = v)
	_slider(list, "Effects", Settings.sfx_volume, func(v: float) -> void: Settings.sfx_volume = v)
	list.add_child(UiStyle.label("Controls", &"SubHeading"))
	var controls := Button.new()
	controls.text = "Controls glossary: DualSense and keyboard"
	controls.alignment = HORIZONTAL_ALIGNMENT_LEFT
	controls.custom_minimum_size.y = 72
	controls.pressed.connect(_open_controls)
	list.add_child(controls)
	_items.append(controls)
	var rumble := Stepper.new("Rumble", [true, false], ["On", "Off"], 0 if Settings.rumble_enabled else 1)
	rumble.changed.connect(func(i: int) -> void:
		Settings.rumble_enabled = i == 0
		Settings.apply()
		Haptics.pulse(&"confirm"))
	list.add_child(rumble)
	_items.append(rumble)
	_slider(list, "Rumble strength", Settings.rumble_strength, func(v: float) -> void:
		Settings.rumble_strength = v
		Haptics.pulse(&"confirm"))
	list.add_child(UiStyle.label("Display", &"SubHeading"))
	var start: int = 1
	var best: float = 99.0
	for i: int in SCALES.size():
		var d: float = absf(float(SCALES[i]) - Settings.ui_scale)
		if d < best:
			best = d
			start = i
	var scale := Stepper.new("Text and menu size", SCALES, ["Small", "Normal", "Large", "Largest"], start)
	scale.changed.connect(func(i: int) -> void:
		Settings.ui_scale = float(SCALES[i])
		Settings.apply())
	list.add_child(scale)
	_items.append(scale)
	var caps: Array = Array(Settings.FRAME_CAPS)
	var fps := Stepper.new("Frame rate", caps, ["Match display", "60", "120", "144", "165", "240"], maxi(caps.find(Settings.frame_cap), 0))
	fps.changed.connect(func(i: int) -> void:
		Settings.frame_cap = int(caps[i])
		Settings.apply())
	list.add_child(fps)
	_items.append(fps)
	var intro := Stepper.new("Studio intro", [true, false], ["On", "Off"], 0 if Settings.studio_intro_enabled else 1)
	intro.changed.connect(func(i: int) -> void:
		Settings.studio_intro_enabled = i == 0)
	list.add_child(intro)
	_items.append(intro)
	list.add_child(UiStyle.label("Tutorial", &"SubHeading"))
	var reset := Button.new()
	reset.text = "Show all tutorial tips again"
	reset.alignment = HORIZONTAL_ALIGNMENT_LEFT
	reset.custom_minimum_size.y = 72
	reset.pressed.connect(func() -> void:
		Settings.reset_hints()
		Settings.tutorials_enabled = true
		Settings.save_settings()
		AudioDirector.ui(&"confirm")
		Overlays.toast("Tutorial tips will show again.", &"good"))
	list.add_child(reset)
	_items.append(reset)
	var done := Button.new()
	done.text = "Done"
	done.custom_minimum_size.y = 72
	done.pressed.connect(close)
	list.add_child(done)
	_items.append(done)
	FocusUtil.wire_vertical(_items)
	set_footer([[&"dpad_lr", "Adjust"], [&"dpad_ud", "Choose"], [&"circle", "Done"]])

func _slider(parent: Container, caption: String, v: float, setter: Callable) -> void:
	var row := UiStyle.hbox(24)
	parent.add_child(row)
	var l := UiStyle.label(caption, &"", UiStyle.INK, 30)
	l.custom_minimum_size.x = 290
	row.add_child(l)
	var s := HSlider.new()
	s.min_value = 0.0
	s.max_value = 1.0
	s.step = 0.05
	s.value = v
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.custom_minimum_size = Vector2(300, 56)
	row.add_child(s)
	var val := UiStyle.bold("%d%%" % roundi(v * 100.0), UiStyle.GOLD_BRIGHT, 32)
	val.custom_minimum_size.x = 96
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(val)
	s.value_changed.connect(func(nv: float) -> void:
		val.text = "%d%%" % roundi(nv * 100.0)
		setter.call(nv)
		Settings.apply()
		AudioDirector.ui(&"move"))
	_items.append(s)

func _open_controls() -> void:
	AudioDirector.ui(&"confirm")
	Overlays.open(&"controls")

func default_focus() -> Control:
	return _items[0]

func _exit_tree() -> void:
	Settings.save_settings()
