extends RefCounted
## Full headless battles for two doctrine pairings: each must end, emit a
## §6-shaped result, and losses must not exceed starting counts.

const PAIRS: Array = [["ridge_holder", "flanker", 1234], ["tactician", "brawler", 777]]

func run(tree: SceneTree) -> Array[String]:
	var f: Array[String] = []
	var saved_scale: float = Engine.time_scale
	for pair: Array in PAIRS:
		var setup: Dictionary = BattleDevData.test_setup(String(pair[0]), String(pair[1]), int(pair[2]))
		var ps: PackedScene = load("res://scenes/battle/battle.tscn")
		var b: BattleField = ps.instantiate() as BattleField
		b.visuals = false
		b.setup = setup
		var got: Array[Dictionary] = []
		b.resolved.connect(func(r: Dictionary) -> void: got.append(r))
		tree.root.add_child(b)
		b.simulate_seconds(BattleField.TIME_CAP + 5.0)
		var tag: String = "%s vs %s" % [pair[0], pair[1]]
		if b.phase != BattleField.Phase.ENDED:
			f.append("%s: battle did not end" % tag)
		if got.size() != 1:
			f.append("%s: resolved emitted %d times" % [tag, got.size()])
		var r: Dictionary = b.result
		for k: String in ["battle_id", "province_id", "winner", "player_losses", "enemy_losses",
				"player_general_fell", "enemy_general_fell", "summary_lines"]:
			if not r.has(k):
				f.append("%s: result missing %s" % [tag, k])
		if r.get("winner", "") not in ["player", "enemy"]:
			f.append("%s: bad winner %s" % [tag, str(r.get("winner"))])
		if r.get("province_id", "") != setup["province_id"]:
			f.append("%s: province_id not echoed" % tag)
		var lines: Array = r.get("summary_lines", []) as Array
		if lines.size() < 2 or lines.size() > 3:
			f.append("%s: expected 2-3 summary lines, got %d" % [tag, lines.size()])
		for side: String in ["player", "enemy"]:
			var start: Dictionary = {}
			for e: Variant in ((setup[side] as Dictionary)["army"] as Array):
				start[String((e as Dictionary)["troop_id"])] = int((e as Dictionary)["count"])
			var losses: Dictionary = r.get(side + "_losses", {}) as Dictionary
			for t: Variant in losses.keys():
				if int(losses[t]) > int(start.get(String(t), 0)) or int(losses[t]) < 0:
					f.append("%s: %s losses of %s out of range" % [tag, side, str(t)])
		print("    battle %s -> %s in %ds, losses P%s E%s: %s" % [tag, r.get("winner"), int(b.time),
			str(r.get("player_losses")), str(r.get("enemy_losses")), " / ".join(PackedStringArray(lines))])
		b.queue_free()
		await tree.process_frame
	Engine.time_scale = saved_scale
	return f
