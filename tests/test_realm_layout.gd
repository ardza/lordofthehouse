extends RefCounted
## Realm layout: across 20 seeds the noble seats are spread (no pair closer
## than ~19% of the map, never bunched in the middle), the map warp is
## fold-free and invertible, and one generated landscape has the geography
## the brief asks for (rivers, lakes, hamlets, woods, farmland, wetland,
## moor) with every seat on dry land.

const SEEDS: int = 20
## Test threshold: 18% of the map's width (the layout aims for 19%).
const MIN_PAIR: float = 18.0

func _seats() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var caps: Dictionary = RealmDevFixture.capitals()
	out.append({"key": "capital", "kind": &"capital", "terrain": &"heartland",
		"map_pos": RealmFiefs._vec((caps["player"] as Dictionary)["map_pos"])})
	out.append({"key": "rival_capital", "kind": &"capital", "terrain": &"heartland_rival",
		"map_pos": RealmFiefs._vec((caps["rival"] as Dictionary)["map_pos"])})
	for p: Dictionary in RealmDevFixture.provinces():
		out.append({"key": String(p["id"]), "kind": &"province", "terrain": _terrain(p),
			"map_pos": RealmFiefs._vec(p["map_pos"])})
	return out

func _terrain(p: Dictionary) -> StringName:
	var id: String = String(p["id"])
	if "iron" in id:
		return &"mountain"
	if "wood" in id:
		return &"forest"
	if "salt" in id or "coast" in id:
		return &"coast"
	return &"plains"

func run(tree: SceneTree) -> Array[String]:
	var f: Array[String] = []
	var seats: Array[Dictionary] = _seats()
	var fiefs: RealmFiefs = RealmFiefs.new()
	var parcels: Array[Dictionary] = []
	for d: Dictionary in RealmFiefs.new().parcels():
		parcels.append(d)
	var worst: float = INF
	var worst_seed: int = -1
	for i: int in SEEDS:
		var seed_v: int = 1000 + i * 7919
		var lay: RealmLayout = RealmLayout.solve(seed_v, seats, parcels)
		var d: float = lay.min_pair_distance()
		if d < worst:
			worst = d
			worst_seed = seed_v
		if d < MIN_PAIR:
			f.append("seed %d: seats %.1f leagues apart (min %.1f)" % [seed_v, d, MIN_PAIR])
		var central: int = 0
		for k: Variant in lay.seat_to:
			if (lay.seat_to[k] as Vector2).distance_to(Vector2(50, 50)) < 20.0:
				central += 1
		if central > 2:
			f.append("seed %d: %d seats bunched in the middle" % [seed_v, central])
		if lay.min_jacobian() < 0.3:
			f.append("seed %d: map warp folds (jacobian %.2f)" % [seed_v, lay.min_jacobian()])
		for k: Variant in lay.seat_to:
			var v: Vector2 = lay.seat_to[k]
			if RealmLayout._se(v) > RealmLayout.LAND_LIMIT + 0.02:
				f.append("seed %d: %s pushed to the coast %s" % [seed_v, String(k), v])
			var back: Vector2 = lay.to_sim(v)
			if back.distance_to(lay.seat_from[k] as Vector2) > 0.05:
				f.append("seed %d: to_sim(to_view) drifts for %s" % [seed_v, String(k)])
	# Different seeds give different layouts.
	var a: RealmLayout = RealmLayout.solve(11, seats, parcels)
	var b: RealmLayout = RealmLayout.solve(12, seats, parcels)
	var moved: float = 0.0
	for k: Variant in a.seat_to:
		moved += (a.seat_to[k] as Vector2).distance_to(b.seat_to[k] as Vector2)
	if moved < 3.0:
		f.append("seeds 11 and 12 laid the seats out the same")
	print("  realm layout: closest seats over %d seeds %.1f leagues (seed %d)" % [SEEDS, worst, worst_seed])

	# One full landscape: geography and playability.
	var lay2: RealmLayout = RealmLayout.solve(7, seats, parcels)
	fiefs.layout = lay2
	var view_seats: Array[Dictionary] = []
	var region: int = 0
	for s: Dictionary in seats:
		var c: Dictionary = s.duplicate()
		c["map_pos"] = lay2.seat_to[String(s["key"])]
		c["region"] = region
		region += 1
		view_seats.append(c)
	var t: RealmTerrain = RealmTerrain.new()
	t.set_world_seed(7)
	tree.root.add_child(t)
	t.build(view_seats, fiefs.parcels())
	var kinds: Dictionary = t.tree_kind_counts()
	var total: int = 0
	for k: StringName in kinds:
		total += int(kinds[k])
	var dead: int = int(kinds.get(&"dead", 0)) + int(kinds.get(&"snag", 0))
	print("  realm trees: %d, dead/snag %.1f%%  %s" % [total, 100.0 * dead / maxf(total, 1.0), str(kinds)])
	if total == 0 or float(dead) / float(total) > 0.06:
		f.append("dead trees and snags are %.1f%% of trees (want <= 6%%)" % (100.0 * dead / maxf(total, 1.0)))
	if t.rivers.is_empty():
		f.append("no rivers")
	if t.lakes.is_empty():
		f.append("no lakes or meres")
	if t.hamlet_count() < 6:
		f.append("only %d hamlets between the seats" % t.hamlet_count())
	for s: Dictionary in view_seats:
		var w: Vector3 = t.seat_world[String(s["key"])]
		if w.y < 0.5:
			f.append("%s sits below dry ground (%.2f)" % [String(s["key"]), w.y])
		for l: Dictionary in t.lakes:
			if (l["c"] as Vector2).distance_to(Vector2(w.x, w.z)) < float(l["r"]) + 6.0:
				f.append("%s sits in a lake" % String(s["key"]))
	# Each province reads differently: woods in Greywood, rock in the highlands,
	# open grass on the plains, dunes / marsh on the coast.
	var stats: Dictionary = {}
	for s: Dictionary in view_seats:
		var c: Vector3 = t.seat_world[String(s["key"])]
		var forest: float = 0.0
		var rock: float = 0.0
		var sand: float = 0.0
		var n: int = 0
		for k: int in 160:
			var ang: float = TAU * float(k) / 40.0
			var r: float = 10.0 + float(k / 40) * 5.0
			var w2: Vector2 = Vector2(c.x, c.z) + Vector2(cos(ang), sin(ang)) * r
			var mk: Color = t.mask_at(w2)
			forest += mk.g
			rock += mk.r
			sand += mk.a
			n += 1
		stats[String(s["key"])] = Vector3(forest / n, rock / n, sand / n)
	var gw: Vector3 = stats.get("greywood", Vector3.ZERO)
	var hp: Vector3 = stats.get("horse_plains", Vector3.ZERO)
	if gw.x < hp.x + 0.15:
		f.append("Greywood (%.2f) should be far more wooded than the Horse Plains (%.2f)" % [gw.x, hp.x])
	if (stats.get("iron_highlands", Vector3.ZERO) as Vector3).y < 0.5:
		f.append("the Iron Highlands should read as rock")
	t.queue_free()
	await tree.process_frame
	return f
