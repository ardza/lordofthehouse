extends RefCounted
## The Docket & The Hall: a letter goes from the docket into the hall,
## through petition, whispers and judgement, and leaves the docket when
## judged. Focus stays inside the screens the whole way.

func run(tree: SceneTree) -> Array[String]:
	var f: Array[String] = []
	var ov: Node = tree.root.get_node("Overlays")
	var game: Node = tree.root.get_node("Game")
	var settings: Node = tree.root.get_node("Settings")
	var tips: bool = bool(settings.get("tutorials_enabled"))
	var battles: bool = bool(game.get("battle_requests_enabled"))
	var prev_victory: bool = bool(ov.get("_victory_shown"))
	settings.set("tutorials_enabled", false)
	game.set("battle_requests_enabled", false)
	ov.call("close_all")
	var started: bool = false
	if not bool(game.call("has_campaign")):
		game.call("new_campaign", "House Test", {"emblem": "tower", "primary": Color(0.2, 0.3, 0.6), "secondary": Color(0.85, 0.75, 0.5)}, "coin_charter", 11)
		started = true
	ov.set("_victory_shown", true)
	for i: int in 60:
		if not CourtApi.docket().is_empty():
			break
		game.call("advance_days", 3)
	ov.call("close_all")
	var letters: Array[Dictionary] = CourtApi.docket()
	if letters.is_empty():
		f.append("no letter reached the docket after 180 days")
	else:
		await _flow(tree, ov, letters, f)
	ov.call("close_all")
	await tree.process_frame
	if started:
		game.call("clear_campaign")
	settings.set("tutorials_enabled", tips)
	game.set("battle_requests_enabled", battles)
	ov.set("_victory_shown", prev_victory)
	return f

func _focus_inside(tree: SceneTree, o: Control) -> bool:
	var fo: Control = tree.root.gui_get_focus_owner()
	return fo != null and o.is_ancestor_of(fo)

func _flow(tree: SceneTree, ov: Node, letters: Array[Dictionary], f: Array[String]) -> void:
	var docket: Control = ov.call("open", &"throne_room")
	await _frames(tree, 3)
	if docket == null or not bool(ov.call("is_open", &"docket")):
		f.append("the old throne_room key should open the docket")
		return
	if not _focus_inside(tree, docket):
		f.append("docket: focus is not on a letter")
	var card: Control = tree.root.gui_get_focus_owner()
	if not (card is LetterCard):
		f.append("docket: focus should start on a letter card")
		return
	(card as LetterCard).emit_signal(&"pressed")
	await _frames(tree, 4)
	var hall: Control = ov.call("top")
	if hall == null or not bool(ov.call("is_open", &"hall")):
		f.append("Cross on a letter should open the hall")
		return
	if str(hall.call("phase_name")) != "speak":
		f.append("hall should open on the petitioner's speech (got %s)" % hall.call("phase_name"))
	# Cross through speech (first press finishes typing) and every whisper.
	var guard: int = 0
	while str(hall.call("phase_name")) in ["speak", "whisper"] and guard < 20:
		guard += 1
		if not _focus_inside(tree, hall):
			f.append("hall: focus lost during %s" % hall.call("phase_name"))
			return
		var b: Control = tree.root.gui_get_focus_owner()
		if b is BaseButton:
			(b as BaseButton).emit_signal(&"pressed")
		await _frames(tree, 2)
	if str(hall.call("phase_name")) != "decide":
		f.append("hall should reach judgement (got %s)" % hall.call("phase_name"))
		return
	await _frames(tree, 2)
	var v: Control = tree.root.gui_get_focus_owner()
	if not (v is CardButton) or not hall.is_ancestor_of(v):
		f.append("hall: focus should be on the first verdict")
		return
	(v as CardButton).emit_signal(&"pressed")
	await _frames(tree, 3)
	var ph: String = str(hall.call("phase_name"))
	if ph == "duel":
		for i: int in 600:
			await tree.process_frame
			if str(hall.call("phase_name")) != "duel":
				break
		ph = str(hall.call("phase_name"))
	if ph != "result":
		f.append("a verdict should show the result (got %s)" % ph)
		return
	if not _focus_inside(tree, hall):
		f.append("hall: focus lost on the result")
	var back: Control = tree.root.gui_get_focus_owner()
	if back is BaseButton:
		(back as BaseButton).emit_signal(&"pressed")
	await _frames(tree, 6)
	if bool(ov.call("is_open", &"hall")):
		f.append("Return to the docket should close the hall")
	if not _focus_inside(tree, docket):
		f.append("docket: focus should come back after the hall closes")
	var left: Array[Dictionary] = CourtApi.docket()
	for l: Dictionary in left:
		if UiStyle.s(l, "id") == UiStyle.s(letters[0], "id"):
			f.append("the judged letter should leave the docket")

func _frames(tree: SceneTree, n: int) -> void:
	for i: int in n:
		await tree.process_frame
