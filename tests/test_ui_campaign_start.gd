extends RefCounted
## The new-campaign wizard reaches the confirm (Seal) step with a name, a
## sigil and a boon, and focus is always somewhere sensible.

func run(tree: SceneTree) -> Array[String]:
	var f: Array[String] = []
	tree.root.get_node("Overlays").call("close_all")
	var cs: Control = (load("res://scenes/campaign_start/campaign_start.tscn") as PackedScene).instantiate() as Control
	tree.root.add_child(cs)
	for i: int in 3:
		await tree.process_frame
	if not _focus_inside(tree, cs):
		f.append("step 1: nothing focused")
	var wheel: LetterWheel = cs.get("_wheel")
	if wheel == null:
		f.append("step 1 should show the LetterWheel")
		cs.queue_free()
		return f
	wheel.set_text("Varn")
	wheel.confirm_name()
	await tree.process_frame
	await tree.process_frame
	if int(cs.get("step")) != 1:
		f.append("confirming the name should move to the sigil step")
	if not _focus_inside(tree, cs):
		f.append("step 2: nothing focused")
	cs.call("_on_swatch", 1, true)
	cs.call("_next")
	await tree.process_frame
	await tree.process_frame
	if int(cs.get("step")) != 2:
		f.append("sigil step should advance to boon step")
	if not _focus_inside(tree, cs):
		f.append("step 3: nothing focused")
	cs.call("_next")
	await tree.process_frame
	await tree.process_frame
	if int(cs.get("step")) != 3:
		f.append("boon step should advance to the confirm step, got %d" % int(cs.get("step")))
	if not _focus_inside(tree, cs):
		f.append("step 4: nothing focused")
	if str(cs.get("house_name")) != "Varn":
		f.append("house name lost along the way")
	cs.call("_prev")
	await tree.process_frame
	if int(cs.get("step")) != 2:
		f.append("back should return to the boon step")
	cs.queue_free()
	await tree.process_frame
	return f

func _focus_inside(tree: SceneTree, root: Control) -> bool:
	var fo: Control = tree.root.gui_get_focus_owner()
	return fo != null and root.is_ancestor_of(fo)
