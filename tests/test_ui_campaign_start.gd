extends RefCounted
## The new-campaign wizard: House name -> Land name -> Sigil -> Boon -> Seal,
## focus always somewhere sensible, the land name is its own (never
## "<House>hold"), it reaches the sim's capital, and old saves without one
## fall back to a stable generated place name.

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
	if wheel.randomize_button == null:
		f.append("house name step should show a Randomize button")
	wheel.set_text("Varn")
	wheel.confirm_name()
	await tree.process_frame
	await tree.process_frame
	if int(cs.get("step")) != 1:
		f.append("confirming the house name should move to the land name step")
	var lw: LetterWheel = cs.get("_wheel")
	if lw == null or lw == wheel:
		f.append("land step should show its own LetterWheel")
	else:
		if not _focus_inside(tree, cs):
			f.append("land step: nothing focused")
		var first: String = str(cs.get("land_name"))
		if first == "" or first.to_lower().ends_with("hold"):
			f.append("land step should offer a generated place name, got '%s'" % first)
		if lw.randomize_button == null:
			f.append("land name step should show a Randomize button")
		var seen: Dictionary = {}
		for i: int in 12:
			lw.randomize_name()
			var n: String = str(cs.get("land_name"))
			seen[n] = true
			if n.to_lower().ends_with("hold") or n.to_lower() == "varn":
				f.append("randomized land name '%s' is not a place name" % n)
		if seen.size() < 4:
			f.append("Randomize should give varied land names, got %s" % str(seen.keys()))
		lw.set_text("Wexbury")
		lw.confirm_name()
		await tree.process_frame
		await tree.process_frame
	if str(cs.get("land_name")) != "Wexbury":
		f.append("land name not kept: '%s'" % str(cs.get("land_name")))
	if int(cs.get("step")) != 2:
		f.append("confirming the land name should move to the sigil step")
	if not _focus_inside(tree, cs):
		f.append("sigil step: nothing focused")
	cs.call("_on_swatch", 1, true)
	cs.call("_next")
	await tree.process_frame
	await tree.process_frame
	if int(cs.get("step")) != 3:
		f.append("sigil step should advance to boon step")
	if not _focus_inside(tree, cs):
		f.append("boon step: nothing focused")
	cs.call("_next")
	await tree.process_frame
	await tree.process_frame
	if int(cs.get("step")) != 4:
		f.append("boon step should advance to the seal step, got %d" % int(cs.get("step")))
	if not _focus_inside(tree, cs):
		f.append("seal step: nothing focused")
	if str(cs.get("house_name")) != "Varn":
		f.append("house name lost along the way")
	cs.call("_prev")
	await tree.process_frame
	if int(cs.get("step")) != 3:
		f.append("back should return to the boon step")
	cs.queue_free()
	await tree.process_frame
	_sim_land(f)
	_generator(f)
	return f

## The chosen land names the capital; a save without one gets a stable name.
func _sim_land(f: Array[String]) -> void:
	var saved: Dictionary = Game.to_save_dict()
	Game.new_campaign("House Varn", {"emblem": "stag", "primary": Color.DARK_RED, "secondary": Color.WHITE}, "coin_charter", 7, "Mereford")
	var cap: String = str((Game.get_capitals()["player"] as Dictionary).get("name", ""))
	if cap != "Mereford":
		f.append("capital should carry the chosen land name, got '%s'" % cap)
	if str(Game.get_player_house().get("land", "")) != "Mereford":
		f.append("get_player_house() should report the land name")
	var d: Dictionary = Game.to_save_dict()
	Game.from_save_dict(d)
	if str((Game.get_capitals()["player"] as Dictionary).get("name", "")) != "Mereford":
		f.append("land name lost across save / load")
	Game.new_campaign("House Varn", {"emblem": "stag", "primary": Color.DARK_RED, "secondary": Color.WHITE}, "coin_charter", 7)
	var gen: String = str((Game.get_capitals()["player"] as Dictionary).get("name", ""))
	if gen == "" or gen.to_lower().ends_with("hold") or gen.to_lower().begins_with("varn"):
		f.append("no land name given: expected a generated place name, got '%s'" % gen)
	# An old save: drop the field and load it again.
	var old: Dictionary = Game.to_save_dict().duplicate(true)
	_strip_land(old)
	Game.from_save_dict(old)
	var a: String = str((Game.get_capitals()["player"] as Dictionary).get("name", ""))
	Game.from_save_dict(old)
	var b: String = str((Game.get_capitals()["player"] as Dictionary).get("name", ""))
	if a == "" or a.to_lower().ends_with("hold"):
		f.append("old save without a land name should get a generated one, got '%s'" % a)
	if a != b:
		f.append("old save fallback land name should be stable, got '%s' then '%s'" % [a, b])
	if saved.is_empty():
		Game.clear_campaign()
	else:
		Game.from_save_dict(saved)

func _strip_land(v: Variant) -> void:
	if v is Dictionary:
		var d: Dictionary = v
		if d.has("land") and d.has("sigil"):
			d.erase("land")
		for k: Variant in d.keys():
			_strip_land(d[k])
	elif v is Array:
		for x: Variant in v:
			_strip_land(x)

func _generator(f: Array[String]) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 12345
	for i: int in 200:
		var n: String = PlaceNames.generate(rng, "Thornwick")
		if n.to_lower().ends_with("hold") or n.length() > LetterWheel.MAX_LEN or n.length() < 4 or n == "Thornwick":
			f.append("bad generated place name '%s'" % n)
			break
	if PlaceNames.for_seed(99) != PlaceNames.for_seed(99):
		f.append("PlaceNames.for_seed should be stable")
	for n2: String in PlaceNames.pool():
		if n2.to_lower().ends_with("hold"):
			f.append("place name pool contains '%s'" % n2)
			break

func _focus_inside(tree: SceneTree, root: Control) -> bool:
	var fo: Control = tree.root.gui_get_focus_owner()
	return fo != null and root.is_ancestor_of(fo)
