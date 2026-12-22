extends RefCounted
## Settings -> Controls glossary: covers every gameplay action, every entry
## resolves to a real DualSense glyph and keyboard key from the live
## InputMap, the README tables match, and the screen is controller-navigable
## with large text.

func run(tree: SceneTree) -> Array[String]:
	var f: Array[String] = []
	_coverage(f)
	_readme(f)
	await _screen(tree, f)
	return f

func _coverage(f: Array[String]) -> void:
	var listed: Array[StringName] = ControlsGlossary.actions()
	for a: StringName in listed:
		if not InputMap.has_action(a):
			f.append("glossary names '%s', which is not an input action" % a)
	for a2: StringName in InputMap.get_actions():
		if String(a2).begins_with("ui_") or String(a2).begins_with("spatial_editor"):
			continue
		if not listed.has(a2):
			f.append("input action '%s' is missing from the controls glossary" % a2)
	for g: String in ControlsGlossary.GROUPS:
		var rows: Array[Dictionary] = ControlsGlossary.rows(g)
		if rows.is_empty():
			f.append("controls group '%s' is empty" % g)
		for r: Dictionary in rows:
			if (r["glyphs"] as Array).is_empty():
				f.append("%s / %s: no DualSense binding" % [g, str(r["text"])])
			if str(r["keys"]) == "":
				f.append("%s / %s: no keyboard binding" % [g, str(r["text"])])
			for gl: Variant in r["glyphs"] as Array:
				if not ControlsGlossary.GLYPH_TEXT.has(StringName(str(gl))):
					f.append("glyph '%s' has no name" % str(gl))

func _readme(f: Array[String]) -> void:
	var fa := FileAccess.open("res://README.md", FileAccess.READ)
	if fa == null:
		return   # exported builds carry no README
	var text: String = fa.get_as_text()
	var a: int = text.find("<!-- controls:begin -->")
	var b: int = text.find("<!-- controls:end -->")
	if a < 0 or b < a:
		f.append("README.md lost its controls markers")
		return
	var block: String = text.substr(a + "<!-- controls:begin -->".length(), b - a - "<!-- controls:begin -->".length()).strip_edges()
	if block != ControlsGlossary.markdown().strip_edges():
		f.append("README controls tables are out of date: run godot --headless --path . -s res://ui/dev/controls_markdown.gd and paste between the markers")

func _screen(tree: SceneTree, f: Array[String]) -> void:
	var ov: Node = tree.root.get_node("Overlays")
	ov.call("close_all")
	var o: Control = ov.call("open", &"controls")
	for i: int in 4:
		await tree.process_frame
	if o == null:
		f.append("controls overlay did not open")
		return
	var fo: Control = tree.root.gui_get_focus_owner()
	if fo == null or not o.is_ancestor_of(fo):
		f.append("controls: nothing focused")
	for i2: int in ControlsGlossary.GROUPS.size():
		var rows: Array = o.get("_rows")
		if rows.size() != ControlsGlossary.rows(ControlsGlossary.GROUPS[i2]).size():
			f.append("controls tab %d shows %d rows" % [i2, rows.size()])
		for r: Variant in rows:
			for l: Node in (r as Node).find_children("*", "Label", true, false):
				var fs: int = (l as Label).get_theme_font_size(&"font_size")
				if fs < 28:
					f.append("controls: text '%s' at %d px (< 28)" % [(l as Label).text, fs])
					break
		o.call("on_tab", 1)
		await tree.process_frame
	if int(o.get("_tab")) != 0:
		f.append("controls: tabs should wrap back to the first")
	ov.call("close_all")
	await tree.process_frame
