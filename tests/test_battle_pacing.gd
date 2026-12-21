extends RefCounted
## Pacing: seeded battles of ~40, ~80 and ~120 a side must last roughly
## 3-5 minutes of fighting at 1x (bounds are a little wider than the target
## so doctrine variety doesn't make this flaky), and carry the §6 result plus
## player_fled / enemy_fled.

const SIZES: Array[String] = ["small", "medium", "large"]
const MIN_T: float = 150.0
const MAX_T: float = 360.0

func run(tree: SceneTree) -> Array[String]:
	var f: Array[String] = []
	for size: String in SIZES:
		var setup: Dictionary = BattleDevData.sized_setup(size)
		var b: BattleField = (load("res://scenes/battle/battle.tscn") as PackedScene).instantiate() as BattleField
		b.visuals = false
		b.setup = setup
		tree.root.add_child(b)
		var t0: int = Time.get_ticks_msec()
		b.simulate_seconds(BattleField.TIME_CAP + 5.0)
		var ms: int = Time.get_ticks_msec() - t0
		var r: Dictionary = b.result
		var clash: float = -1.0
		for e: Dictionary in b.events:
			if String(e["kind"]) == "clash":
				clash = float(e["time"])
				break
		print("    pacing %-6s %3d v %3d -> %s at %3ds (lines met %3ds), sim %d ms" % [size, b._start_counts[0], b._start_counts[1],
			r.get("winner", "?"), int(b.time), int(clash), ms])
		if b.phase != BattleField.Phase.ENDED:
			f.append("%s: did not end" % size)
		elif b.time < MIN_T or b.time > MAX_T:
			f.append("%s: lasted %ds (want %d-%d)" % [size, int(b.time), int(MIN_T), int(MAX_T)])
		for k: String in ["player_fled", "enemy_fled"]:
			if not (r.get(k, null) is Dictionary):
				f.append("%s: result missing %s" % [size, k])
		b.queue_free()
		await tree.process_frame
	return f
