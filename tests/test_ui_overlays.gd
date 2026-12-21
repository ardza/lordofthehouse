extends RefCounted
## Every overlay opens through Overlays.open, owns the focus, lets the d-pad
## reach every focusable control, closes, and gives focus back.

const KEYS: Array[StringName] = [&"council", &"throne_room", &"edicts", &"province", &"pause",
	&"settings", &"save_load", &"game_over", &"army", &"crisis", &"victory", &"confirm", &"picker"]

func run(tree: SceneTree) -> Array[String]:
	var f: Array[String] = []
	var ov: Node = tree.root.get_node("Overlays")
	var prev_victory: bool = bool(ov.get("_victory_shown"))
	ov.set("_victory_shown", true)
	ov.call("close_all")
	var was_paused: bool = tree.paused
	var opener := Button.new()
	opener.text = "opener"
	tree.root.add_child(opener)
	opener.grab_focus()
	for key: StringName in KEYS:
		var args: Dictionary = {}
		match key:
			&"province":
				var provs: Array = tree.root.get_node("Game").call("get_provinces")
				args = {"province_id": str((provs[0] as Dictionary).get("id", "")) if not provs.is_empty() else "nowhere"}
			&"save_load":
				args = {"mode": "save"}
			&"picker":
				args = {"title": "Pick", "options": [{"label": "A", "value": 1}, {"label": "B", "value": 2}]}
			&"confirm":
				args = {"text": "Sure?"}
		opener.grab_focus()
		var o: Control = ov.call("open", key, args)
		if o == null:
			f.append("%s: open returned null" % key)
			continue
		for i: int in 4:
			await tree.process_frame
		if not tree.paused:
			f.append("%s: tree should be paused while a modal overlay is open" % key)
		var fo: Control = tree.root.gui_get_focus_owner()
		if fo == null or not o.is_ancestor_of(fo):
			f.append("%s: nothing inside the overlay has focus (%s)" % [key, fo])
		else:
			var missing: int = _unreachable(o, fo)
			if missing > 0:
				f.append("%s: %d focusable controls unreachable with the d-pad" % [key, missing])
		if key == &"council":
			for d: int in [1, 1, 1, 1, 1]:
				o.call("on_tab", d)
				await tree.process_frame
				await tree.process_frame
				var tf: Control = tree.root.gui_get_focus_owner()
				if tf == null or not o.is_ancestor_of(tf):
					f.append("council: focus lost after switching tab")
		ov.call("close_top")
		for i: int in 3:
			await tree.process_frame
		if bool(ov.call("is_open", key)):
			f.append("%s: still open after close_top" % key)
		if tree.root.gui_get_focus_owner() != opener:
			f.append("%s: focus not restored to the opener" % key)
	if tree.paused != was_paused:
		f.append("tree pause state not restored after closing overlays")
	# Back closes the top overlay; stacked dialogs restore focus inside the one below.
	opener.grab_focus()
	var base: Control = ov.call("open", &"pause")
	await tree.process_frame
	await tree.process_frame
	var inner_focus: Control = tree.root.gui_get_focus_owner()
	ov.call("open", &"confirm", {"text": "Stacked?"})
	await tree.process_frame
	await tree.process_frame
	var ev := InputEventAction.new()
	ev.action = &"back"
	ev.pressed = true
	Input.parse_input_event(ev)
	await tree.process_frame
	await tree.process_frame
	await tree.process_frame
	if bool(ov.call("is_open", &"confirm")):
		f.append("Circle/back should close the top dialog")
	var after: Control = tree.root.gui_get_focus_owner()
	if after == null or not base.is_ancestor_of(after):
		f.append("focus should return inside the pause menu after the dialog closes")
	elif inner_focus != null and after != inner_focus:
		f.append("focus should return to the exact control that opened the dialog")
	var rel := InputEventAction.new()
	rel.action = &"back"
	rel.pressed = false
	Input.parse_input_event(rel)
	ov.call("close_all")
	await tree.process_frame
	# toasts and hints never pause
	ov.call("toast", "Test toast", &"good")
	if tree.paused != was_paused:
		f.append("a toast must not pause the tree")
	opener.queue_free()
	ov.set("_victory_shown", prev_victory)
	await tree.process_frame
	return f

## Walks focus neighbours from `start`; returns how many visible focusable
## controls inside `root` were never reached.
func _unreachable(root: Control, start: Control) -> int:
	var all: Array[Control] = []
	_collect(root, all)
	var seen: Dictionary = {start: true}
	var queue: Array[Control] = [start]
	while not queue.is_empty():
		var c: Control = queue.pop_back()
		for side: Side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
			var n: Control = c.find_valid_focus_neighbor(side)
			if n != null and not seen.has(n) and root.is_ancestor_of(n):
				seen[n] = true
				queue.append(n)
	var missing: int = 0
	for c2: Control in all:
		if not seen.has(c2):
			missing += 1
	return missing

func _collect(n: Node, out: Array[Control]) -> void:
	for ch: Node in n.get_children():
		if ch is Control:
			var c: Control = ch
			if not c.is_visible_in_tree():
				continue
			if c.focus_mode == Control.FOCUS_ALL:
				out.append(c)
		_collect(ch, out)
