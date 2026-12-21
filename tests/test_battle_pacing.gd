extends RefCounted
## Pacing: seeded battles of ~40, ~80 and ~120 a side must last roughly
## 3-5 minutes of fighting at 1x (bounds are a little wider than the target
## so doctrine variety doesn't make this flaky), and carry the §6 result plus
## player_fled / enemy_fled.

## [size, seed, player doctrine, enemy doctrine]
const CASES: Array = [["small", 4242, "tactician", "flanker"], ["medium", 4242, "ridge_holder", "brawler"],
	["large", 913, "flanker", "tactician"]]
const MIN_T: float = 150.0
const MAX_T: float = 360.0

func run(tree: SceneTree) -> Array[String]:
	var f: Array[String] = []
	for c: Array in CASES:
		var size: String = String(c[0])
		var setup: Dictionary = BattleDevData.sized_setup(size, int(c[1]), String(c[2]), String(c[3]))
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
		print("    pacing %-6s %-12s v %-12s %3d v %3d -> %s at %3ds (lines met %3ds), sim %d ms" % [size, c[2], c[3], b._start_counts[0], b._start_counts[1],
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
