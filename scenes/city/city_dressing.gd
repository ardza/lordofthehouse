class_name CityDressing
extends RefCounted
## Street life that isn't a building: fenced back yards with barrels, crates,
## hay and carts behind homes and workshops, the market square's stalls and
## well. Everything comes from the bundled MegaKit / Village props and is
## returned as world-space pieces for a CityBatch entry. Props only go on free
## ground (never on a street, another plot or water) and are regenerated when
## a neighbour is built, so later plots cleanly take over yard space.

const V: String = "res://assets/buildings/village/"
const M: String = "res://assets/buildings/megakit/"
const B: String = "res://scenes/shared/buildings/"

## prop id -> [scene path, scale]
const PROPS: Dictionary = {
	&"barrel": [V + "Barrel.glb", 4.5],
	&"crate": [V + "Crate.glb", 4.4],
	&"crate_big": [M + "Prop_Crate.gltf", 0.8],
	&"hay": [V + "Hay.glb", 4.6],
	&"sacks": [V + "Bags.glb", 4.2],
	&"cart": [V + "Cart.glb", 3.3],
	&"wagon": [M + "Prop_Wagon.gltf", 0.9],
	&"fence": [M + "Prop_WoodenFence_Single.gltf", 1.0],
	&"fence_x": [M + "Prop_WoodenFence_Extension1.gltf", 1.0],
	&"stall_a": [V + "MarketStand_1.glb", 3.3],
	&"stall_b": [V + "MarketStand_2.glb", 3.3],
	&"fire": [V + "Bonfire_Lit.glb", 3.4],
	&"well": [B + "well.tscn", 1.0],
}

const HOMES: Array[String] = ["hovel", "house", "townhouse"]

static func prop_pieces(id: StringName) -> Array[Dictionary]:
	var spec: Array = PROPS[id]
	return CityBuildings.pieces(String(spec[0]))

static func prop_scale(id: StringName) -> float:
	return float((PROPS[id] as Array)[1])

## Appends a prop's pieces at world xz / yaw (on the ground) to `out`.
static func put(out: Array[Dictionary], id: StringName, p: Vector2, yaw: float, terrain: CityTerrain, extra_scale: float = 1.0, lift: float = 0.0) -> void:
	var s: float = prop_scale(id) * extra_scale
	var xf: Transform3D = Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3(s, s, s)), Vector3(p.x, terrain.height_at(p.x, p.y) - 0.03 + lift, p.y))
	for pc: Dictionary in prop_pieces(id):
		out.append({"mesh": pc["mesh"], "xform": xf * (pc["xform"] as Transform3D)})

# ------------------------------------------------------------------ farm pens
## The stock pen beside a farm (the side away from the cart), or {} when the
## ground there is taken: {c, size, rot}.
static func farm_pen(c: Vector2, fp: Vector2, rot: float, roads: CityRoads, terrain: CityTerrain) -> Dictionary:
	var ax: Vector2 = Vector2(cos(rot), -sin(rot))
	var az: Vector2 = Vector2(sin(rot), cos(rot))
	# Beside the farmhouse (either side), else behind it.
	var options: Array[Array] = []
	for side: float in [1.0, -1.0]:
		var size: Vector2 = Vector2(7.0, maxf(fp.y * 0.85, 7.0))
		options.append([c + ax * side * (fp.x * 0.5 + 1.0 + size.x * 0.5) - az * 0.5, size])
	var back: Vector2 = Vector2(maxf(fp.x * 0.8, 8.0), 6.5)
	options.append([c - az * (fp.y * 0.5 + 1.2 + back.y * 0.5), back])
	for o: Array in options:
		var pc: Vector2 = o[0]
		var size: Vector2 = o[1]
		var ok: bool = true
		for k: Vector2 in CityBuilder.corners(pc, size, rot) + [pc]:
			if not roads.is_clear(k, 0.0) or terrain.is_water(k.x, k.y):
				ok = false
				break
		if ok and absf(terrain.height_at(pc.x, pc.y) - terrain.pad_height(pc, size, rot)) < 0.8:
			return {"c": pc, "size": size, "rot": rot}
	return {}

## Fence panels round an oriented rectangle, a gate gap in the middle of side
## `gate` (0 back, 1 right, 2 front, 3 left).
static func fence_rect(out: Array[Dictionary], c: Vector2, size: Vector2, rot: float, terrain: CityTerrain, rng: RandomNumberGenerator, gate: int = 2) -> void:
	var ax: Vector2 = Vector2(cos(rot), -sin(rot))
	var az: Vector2 = Vector2(sin(rot), cos(rot))
	var hs: Vector2 = size * 0.5
	var corners: Array[Vector2] = [c - ax * hs.x - az * hs.y, c + ax * hs.x - az * hs.y, c + ax * hs.x + az * hs.y, c - ax * hs.x + az * hs.y]
	for si: int in 4:
		var p0: Vector2 = corners[si]
		var p1: Vector2 = corners[(si + 1) % 4]
		var l: float = p0.distance_to(p1)
		var n: int = maxi(int(round(l / 2.06)), 1)
		var d: Vector2 = (p1 - p0) / float(n)
		var yaw: float = atan2(d.x, d.y) + PI * 0.5
		for k: int in n:
			if si == gate and k == n / 2:
				continue
			put(out, &"fence", p0 + d * (float(k) + 0.5), yaw + rng.randf_range(-0.04, 0.04), terrain, l / float(n) / 2.06)

# ------------------------------------------------------------------ yards
## Yard dressing for one building. `free_at(p, pad)` -> bool tells whether a
## spot is clear (roads grid + other plots).
static func yard(def_id: String, uid: int, c: Vector2, fp: Vector2, rot: float, roads: CityRoads, terrain: CityTerrain, radius: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if def_id == "wall" or def_id == "keep" or def_id == "dungeon":
		return out
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = uid * 7717 + 31
	var ax: Vector2 = Vector2(cos(rot), -sin(rot))
	var az: Vector2 = Vector2(sin(rot), cos(rot))
	var to_w: Callable = func(lx: float, lz: float) -> Vector2: return c + ax * lx + az * lz
	var ok: Callable = func(p: Vector2, pad: float) -> bool:
		return p.length() < radius + 6.0 and roads.is_clear(p, pad) and not terrain.is_water(p.x, p.y) and terrain.slope_at(p.x, p.y) < 0.5
	var home: bool = HOMES.has(def_id)
	# Back yard: fenced strip behind the plot.
	var depth: float = 3.2 if def_id == "hovel" else (4.0 if home else 5.0)
	var hx: float = fp.x * 0.5
	var back: float = -fp.y * 0.5
	var fence_ok: bool = true
	for t: float in [-0.9, 0.0, 0.9]:
		if not ok.call(to_w.call(hx * t, back - depth * 0.5), 0.2):
			fence_ok = false
	if fence_ok and def_id != "farm" and (home or rng.randf() < 0.6):
		# Fence: along the back and down both sides, 2 m panels, the odd gap.
		var panels: Array[Array] = []
		var nx: int = maxi(1, int(round(fp.x / 2.05)))
		for i: int in nx:
			var lx: float = -hx + (float(i) + 0.5) * fp.x / float(nx)
			panels.append([lx, back - depth, 0.0, fp.x / float(nx) / 2.05])
		var nz: int = maxi(1, int(round(depth / 2.05)))
		for side: float in [-1.0, 1.0]:
			for i: int in nz:
				var lz: float = back - (float(i) + 0.5) * depth / float(nz)
				panels.append([hx * side, lz, PI * 0.5, depth / float(nz) / 2.05])
		for pnl: Array in panels:
			if rng.randf() < 0.08:
				continue   # a broken panel
			var p: Vector2 = to_w.call(float(pnl[0]), float(pnl[1]))
			if not ok.call(p, 0.0):
				continue
			var yaw: float = rot + float(pnl[2]) + rng.randf_range(-0.05, 0.05)
			var id: StringName = &"fence" if rng.randf() < 0.6 else &"fence_x"
			var s: float = prop_scale(id)
			var xf: Transform3D = Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3(s * float(pnl[3]), s * rng.randf_range(0.92, 1.05), s)), Vector3(p.x, terrain.height_at(p.x, p.y) - 0.05, p.y))
			for pc: Dictionary in prop_pieces(id):
				out.append({"mesh": pc["mesh"], "xform": xf * (pc["xform"] as Transform3D)})
		# Inside the yard: what a household keeps.
		var picks: Array[StringName] = [&"barrel", &"crate", &"hay", &"sacks", &"crate_big"]
		var n: int = 1 + rng.randi_range(0, 2) + (1 if not home else 0)
		for i: int in n:
			var lx: float = rng.randf_range(-hx + 0.8, hx - 0.8)
			var lz: float = back - rng.randf_range(0.7, depth - 0.7)
			var p: Vector2 = to_w.call(lx, lz)
			if ok.call(p, 0.0):
				put(out, picks[rng.randi() % picks.size()], p, rng.randf() * TAU, terrain)
		if not home and rng.randf() < 0.5:
			var cp: Vector2 = to_w.call(rng.randf_range(-hx * 0.5, hx * 0.5), back - depth * 0.5)
			if ok.call(cp, 1.0):
				put(out, &"cart", cp, rot + PI * 0.5 + rng.randf_range(-0.3, 0.3), terrain)
	# Beside the door, against the wall: a barrel, a crate stack or sacks.
	var front: float = fp.y * 0.5 + 0.55
	var spots: Array[float] = [-hx + 0.7, hx - 0.7]
	for lx: float in spots:
		if rng.randf() < (0.45 if home else 0.8):
			var p: Vector2 = to_w.call(lx, front)
			if ok.call(p, 0.0):
				var id: StringName = [&"barrel", &"crate", &"sacks", &"barrel"][rng.randi() % 4]
				put(out, id, p, rng.randf() * TAU, terrain)
				if id == &"crate" and rng.randf() < 0.5:
					put(out, &"crate", p, rng.randf() * TAU, terrain, 0.9, 0.7)
	# Workshops spill out along their sides.
	if not home:
		for i: int in 3:
			var side: float = -1.0 if i % 2 == 0 else 1.0
			var p: Vector2 = to_w.call(side * (hx + 0.8), rng.randf_range(-fp.y * 0.3, fp.y * 0.3))
			if ok.call(p, 0.0):
				var id: StringName = [&"barrel", &"crate_big", &"hay", &"crate"][rng.randi() % 4]
				if def_id == "farm":
					id = &"hay"
				put(out, id, p, rng.randf() * TAU, terrain)
		if def_id == "farm":
			var pen: Dictionary = farm_pen(c, fp, rot, roads, terrain)
			if not pen.is_empty():
				fence_rect(out, pen["c"] as Vector2, pen["size"] as Vector2, rot, terrain, rng, 3)
				put(out, &"hay", (pen["c"] as Vector2) + az * ((pen["size"] as Vector2).y * 0.5 - 1.0), rng.randf() * TAU, terrain)
		if def_id == "smithy" or def_id == "lumber_mill" or def_id == "farm":
			var wp: Vector2 = to_w.call(-hx - 2.0, 0.0)
			if ok.call(wp, 1.4):
				put(out, &"wagon" if def_id != "farm" else &"cart", wp, rot + rng.randf_range(-0.4, 0.4), terrain)
	return out

# ------------------------------------------------------------------ market square
## Stalls, well, carts and goods on the square in front of the keep.
static func market_square(terrain: CityTerrain) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var r: Rect2 = CityRoads.PLAZA
	var cx: float = r.get_center().x
	var cz: float = r.get_center().y
	put(out, &"well", Vector2(cx + 4.8, cz - 3.6), 0.3, terrain)
	# Two rows of stalls along the east and west sides, awnings facing in.
	var stalls: Array[Array] = [
		[&"stall_a", Vector2(r.position.x + 2.6, cz - 5.2), PI * 0.5],
		[&"stall_b", Vector2(r.position.x + 2.6, cz - 1.4), PI * 0.5],
		[&"stall_a", Vector2(r.position.x + 2.6, cz + 4.6), PI * 0.5],
		[&"stall_b", Vector2(r.end.x - 2.6, cz + 1.8), -PI * 0.5],
		[&"stall_a", Vector2(r.end.x - 2.6, cz + 5.6), -PI * 0.5],
	]
	for s: Array in stalls:
		put(out, s[0] as StringName, s[1] as Vector2, float(s[2]), terrain)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 404
	var goods: Array[StringName] = [&"barrel", &"crate", &"sacks", &"crate", &"hay", &"barrel", &"sacks"]
	for s: Array in stalls:
		var sp: Vector2 = s[1]
		var inward: Vector2 = Vector2(sin(float(s[2])), cos(float(s[2])))
		for k: int in 2:
			var p: Vector2 = sp + inward * rng.randf_range(1.6, 2.3) + inward.orthogonal() * rng.randf_range(-1.4, 1.4)
			put(out, goods[rng.randi() % goods.size()], p, rng.randf() * TAU, terrain)
	put(out, &"cart", Vector2(r.end.x - 3.0, r.position.y + 3.2), 0.4, terrain)
	put(out, &"cart", Vector2(cx - 6.5, r.end.y - 2.4), -1.2, terrain)
	put(out, &"crate_big", Vector2(r.end.x - 1.6, cz - 3.0), 0.2, terrain)
	put(out, &"barrel", Vector2(r.end.x - 1.4, cz - 4.6), 0.0, terrain)
	put(out, &"barrel", Vector2(r.end.x - 2.3, cz - 4.3), 0.0, terrain)
	return out

## Spots on the square where townsfolk loiter (market crowd).
static func market_spots() -> Array[Vector2]:
	var r: Rect2 = CityRoads.PLAZA
	var cz: float = r.get_center().y
	return [Vector2(r.position.x + 5.2, cz - 5.0), Vector2(r.position.x + 5.4, cz - 1.0), Vector2(r.position.x + 5.0, cz + 4.4),
		Vector2(r.end.x - 5.3, cz + 2.0), Vector2(r.end.x - 5.0, cz + 5.4), Vector2(r.get_center().x + 3.0, cz - 1.8),
		Vector2(r.get_center().x - 2.5, cz + 2.0)]
