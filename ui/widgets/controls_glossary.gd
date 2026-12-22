class_name ControlsGlossary
extends RefCounted
## Every control in the game, grouped by where it applies. The entries name
## input ACTIONS, never buttons or keys: the DualSense glyphs and keyboard
## keys are read from the live InputMap (registered by autoload/input_setup.gd),
## so the glossary cannot drift from the real bindings. tests/test_ui_controls.gd
## checks every gameplay action appears here and that the README table matches
## markdown(). Regenerate the README block with:
##   godot --headless --path . -s res://ui/dev/controls_markdown.gd

const GROUPS: PackedStringArray = ["Global", "Realm map", "City", "Court / Hall", "Battle", "Menus"]

## [group, [actions...], what it does, optional extra keyboard/mouse text]
const ENTRIES: Array = [
	["Global", [&"move_up", &"move_left", &"move_down", &"move_right"], "Move the cursor, pan the camera"],
	["Global", [&"cam_up", &"cam_left", &"cam_down", &"cam_right"], "Orbit and tilt the camera"],
	["Global", [&"zoom_in", &"zoom_out"], "Zoom in / out"],
	["Global", [&"confirm"], "Select, confirm"],
	["Global", [&"back"], "Back, cancel"],
	["Global", [&"menu"], "Pause menu: Settings, Save and Load"],

	["Realm map", [&"confirm"], "Select a province or host. On your capital: muster a host"],
	["Realm map", [&"action_square"], "Divide Lands (grant fiefs). On a host: Army Orders"],
	["Realm map", [&"action_triangle"], "Enter your capital (the City)"],
	["Realm map", [&"tab_prev"], "Jump to your capital"],
	["Realm map", [&"tab_next"], "Open the Docket"],
	["Realm map", [&"stick_l3"], "Royal Codex: houses, people, allies and enemies"],
	["Realm map", [&"stick_r3"], "Pause or resume time"],
	["Realm map", [&"map"], "Cycle time speed"],
	["Realm map", [&"dpad_left", &"dpad_right"], "Cycle seats and holdings"],
	["Realm map", [&"dpad_up"], "Council"],
	["Realm map", [&"dpad_down"], "Edicts"],
	["Realm map", [&"tab_prev", &"tab_next"], "Dividing lands: previous / next fief"],
	["Realm map", [&"confirm"], "Dividing lands: mark or unmark a parcel"],
	["Realm map", [&"action_triangle"], "Dividing lands: grant the lordship"],

	["City", [&"confirm"], "Inspect a building. In build mode: place it"],
	["City", [&"back"], "Deselect. In build mode: leave it"],
	["City", [&"action_triangle"], "Build menu. On a building: Rebuild as..."],
	["City", [&"action_square"], "On a building: tear it down. In build mode: Grid snap / Free-form"],
	["City", [&"stick_l3"], "Build mode: Grid snap / Free-form"],
	["City", [&"tab_prev", &"tab_next"], "Build mode: rotate the building"],
	["City", [&"dpad_left", &"dpad_right"], "Build mode: previous / next building"],
	["City", [&"dpad_up"], "Edicts"],
	["City", [&"dpad_left"], "Council"],
	["City", [&"dpad_right"], "Docket"],
	["City", [&"map"], "Back to the realm map"],

	["Court / Hall", [&"confirm"], "Continue. At judgement: pronounce"],
	["Court / Hall", [&"dpad_up", &"dpad_left", &"dpad_down", &"dpad_right"], "Weigh the judgements"],
	["Court / Hall", [&"action_triangle"], "Skip to judgement"],
	["Court / Hall", [&"back"], "Leave the hall"],

	["Battle", [&"confirm"], "Begin the fight. During it: speed 1x / 2x"],
	["Battle", [&"tab_prev", &"tab_next"], "Cycle your regiments"],
	["Battle", [&"action_triangle"], "Follow your General"],
	["Battle", [&"action_square"], "Auto-camera"],
	["Battle", [&"map"], "Hold: show the battle legend"],
	["Battle", [&"menu"], "Pause"],

	["Menus", [&"dpad_up", &"dpad_left", &"dpad_down", &"dpad_right"], "Move between choices"],
	["Menus", [&"confirm"], "Choose", "Left click"],
	["Menus", [&"back"], "Back, close"],
	["Menus", [&"tab_prev", &"tab_next"], "Switch tabs"],
	["Menus", [&"action_triangle"], "Name entry: Randomize"],
	["Menus", [&"menu"], "Name entry: Done"],
]

const JOY_GLYPHS: Dictionary = {
	JOY_BUTTON_A: &"cross", JOY_BUTTON_B: &"circle", JOY_BUTTON_X: &"square", JOY_BUTTON_Y: &"triangle",
	JOY_BUTTON_LEFT_SHOULDER: &"l1", JOY_BUTTON_RIGHT_SHOULDER: &"r1",
	JOY_BUTTON_LEFT_STICK: &"l3", JOY_BUTTON_RIGHT_STICK: &"r3",
	JOY_BUTTON_START: &"options", JOY_BUTTON_BACK: &"create", JOY_BUTTON_TOUCHPAD: &"touchpad",
	JOY_BUTTON_DPAD_UP: &"dpad_up", JOY_BUTTON_DPAD_DOWN: &"dpad_down",
	JOY_BUTTON_DPAD_LEFT: &"dpad_left", JOY_BUTTON_DPAD_RIGHT: &"dpad_right",
}
const AXIS_GLYPHS: Dictionary = {
	JOY_AXIS_LEFT_X: &"lstick", JOY_AXIS_LEFT_Y: &"lstick", JOY_AXIS_RIGHT_X: &"rstick", JOY_AXIS_RIGHT_Y: &"rstick",
	JOY_AXIS_TRIGGER_LEFT: &"l2", JOY_AXIS_TRIGGER_RIGHT: &"r2",
}
## Readable names for glyphs in plain text (README, keyboard-less contexts).
const GLYPH_TEXT: Dictionary = {
	&"cross": "Cross", &"circle": "Circle", &"square": "Square", &"triangle": "Triangle",
	&"l1": "L1", &"r1": "R1", &"l2": "L2", &"r2": "R2", &"l3": "L3", &"r3": "R3",
	&"options": "Options", &"create": "Create", &"touchpad": "Touchpad",
	&"lstick": "Left stick", &"rstick": "Right stick",
	&"dpad": "D-pad", &"dpad_lr": "D-pad left / right", &"dpad_ud": "D-pad up / down",
	&"dpad_up": "D-pad up", &"dpad_down": "D-pad down", &"dpad_left": "D-pad left", &"dpad_right": "D-pad right",
}

## Rows of one group: [{"text", "glyphs": Array[StringName], "keys": String}]
static func rows(group: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for e: Variant in ENTRIES:
		var a: Array = e
		if str(a[0]) != group:
			continue
		var acts: Array[StringName] = []
		for x: Variant in a[1]:
			acts.append(StringName(str(x)))
		var keys: String = key_text(acts)
		if a.size() > 3:
			keys = (keys + "  or  " + str(a[3])) if keys != "" else str(a[3])
		out.append({"text": str(a[2]), "glyphs": glyphs(acts), "keys": keys, "actions": acts})
	return out

## Every action the glossary mentions.
static func actions() -> Array[StringName]:
	var out: Array[StringName] = []
	for e: Variant in ENTRIES:
		for x: Variant in (e as Array)[1]:
			var n := StringName(str(x))
			if not out.has(n):
				out.append(n)
	return out

## DualSense glyph names bound to these actions, in order, merged where a
## set of d-pad arrows reads better as one glyph.
static func glyphs(acts: Array[StringName]) -> Array[StringName]:
	var out: Array[StringName] = []
	for act: StringName in acts:
		if not InputMap.has_action(act):
			continue
		for ev: InputEvent in InputMap.action_get_events(act):
			var g: StringName = &""
			if ev is InputEventJoypadButton:
				g = JOY_GLYPHS.get((ev as InputEventJoypadButton).button_index, &"") as StringName
			elif ev is InputEventJoypadMotion:
				g = AXIS_GLYPHS.get((ev as InputEventJoypadMotion).axis, &"") as StringName
			if g != &"" and not out.has(g):
				out.append(g)
	var has_u: bool = out.has(&"dpad_up")
	var has_d: bool = out.has(&"dpad_down")
	var has_l: bool = out.has(&"dpad_left")
	var has_r: bool = out.has(&"dpad_right")
	var merged: StringName = &""
	if has_u and has_d and has_l and has_r:
		merged = &"dpad"
	elif has_l and has_r and not has_u and not has_d:
		merged = &"dpad_lr"
	elif has_u and has_d and not has_l and not has_r:
		merged = &"dpad_ud"
	if merged != &"":
		var at: int = -1
		for i: int in range(out.size() - 1, -1, -1):
			if String(out[i]).begins_with("dpad_"):
				out.remove_at(i)
				at = i
		out.insert(maxi(at, 0), merged)
	return out

## Keyboard keys bound to these actions, e.g. "W A S D" or "Enter / Space".
static func key_text(acts: Array[StringName]) -> String:
	var per_action: PackedStringArray = []
	for act: StringName in acts:
		if not InputMap.has_action(act):
			continue
		var ks: PackedStringArray = []
		for ev: InputEvent in InputMap.action_get_events(act):
			if ev is InputEventKey:
				var k: InputEventKey = ev
				var code: Key = k.physical_keycode if k.physical_keycode != KEY_NONE else k.keycode
				var nm: String = OS.get_keycode_string(code)
				if nm != "" and not ks.has(nm):
					ks.append(nm)
		if not ks.is_empty():
			per_action.append(" / ".join(ks) if acts.size() == 1 else ks[0])
	if per_action.is_empty():
		return ""
	if per_action == PackedStringArray(["Up", "Left", "Down", "Right"]):
		return "Arrow keys"
	return (" " if acts.size() >= 4 else " / ").join(per_action)

static func glyph_text(g: StringName) -> String:
	return str(GLYPH_TEXT.get(g, String(g).capitalize()))

## The README "Controls" section body, between its marker comments.
static func markdown() -> String:
	var lines: PackedStringArray = []
	for group: String in GROUPS:
		lines.append("**%s**" % group)
		lines.append("")
		lines.append("| DualSense | Keyboard | Does |")
		lines.append("|---|---|---|")
		for r: Dictionary in rows(group):
			var gs: PackedStringArray = []
			for g: Variant in r["glyphs"] as Array:
				gs.append(glyph_text(StringName(str(g))))
			lines.append("| %s | %s | %s |" % [" / ".join(gs) if not gs.is_empty() else "-", str(r["keys"]) if str(r["keys"]) != "" else "-", str(r["text"])])
		lines.append("")
	return "\n".join(lines).strip_edges() + "\n"
