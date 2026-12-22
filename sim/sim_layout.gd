class_name SimLayout
extends RefCounted
## Where the noble seats and every parcel sit on THIS campaign's map.
## The fixed league positions in data/provinces.json and data/parcels.json are
## only the template: at campaign start RealmLayout spreads the seats per seed
## (farthest-point, never bunched) and bends the land smoothly to match. The
## warped positions are stored in s["layout"] and are what the Simulation uses
## for distances, travel, armies and roads, and what the map draws.
## Saves without a stored layout recompute it from the seed (deterministic).

## seats: capitals + provinces in template positions; parcels likewise.
static func _inputs(c: SimCampaign) -> Dictionary:
	var seats: Array[Dictionary] = []
	var caps: Dictionary = c.defs.doc_ref("provinces").get("capitals", {})
	for side: String in ["player", "rival"]:
		var cd: Dictionary = caps.get(side, {})
		var mp: Array = cd.get("map_pos", [30, 60] if side == "player" else [75, 30])
		seats.append({"key": "capital" if side == "player" else "rival_capital", "map_pos": Vector2(float(mp[0]), float(mp[1])), "kind": &"capital"})
	for pd: Dictionary in c.defs.table("provinces"):
		var mp: Array = pd.get("map_pos", [50, 50])
		seats.append({"key": String(pd["id"]), "map_pos": Vector2(float(mp[0]), float(mp[1])), "kind": &"province"})
	var parcels: Array[Dictionary] = []
	for d: Dictionary in c.defs.table("parcels"):
		var mp: Array = d.get("map_pos", [50, 50])
		parcels.append({"id": String(d["id"]), "province_id": String(d.get("province_id", "")),
			"map_pos": Vector2(float(mp[0]), float(mp[1])), "seat": bool(d.get("seat", false))})
	return {"seats": seats, "parcels": parcels}

static func compute(c: SimCampaign) -> void:
	var inp: Dictionary = _inputs(c)
	var seats: Array[Dictionary] = inp["seats"]
	var parcels: Array[Dictionary] = inp["parcels"]
	var seed_v: int = int(c.s.get("seed", 0))
	var lay: RealmLayout = RealmLayout.solve(seed_v, seats, parcels)
	var sp: Dictionary = {}
	for s: Dictionary in seats:
		sp[String(s["key"])] = _arr(lay.to_view(s["map_pos"] as Vector2))
	var pp: Dictionary = {}
	for p: Dictionary in parcels:
		# A seat parcel sits exactly on its seat.
		if bool(p["seat"]) and sp.has(String(p["province_id"])):
			pp[String(p["id"])] = (sp[String(p["province_id"])] as Array).duplicate()
		else:
			pp[String(p["id"])] = _arr(lay.to_view(p["map_pos"] as Vector2))
	c.s["layout"] = {"seed": float(seed_v), "seats": sp, "parcels": pp}

static func _arr(v: Vector2) -> Array:
	return [snappedf(v.x, 0.01), snappedf(v.y, 0.01)]

static func ensure(c: SimCampaign) -> void:
	if not c.s.has("layout") or ((c.s["layout"] as Dictionary).get("parcels", {}) as Dictionary).is_empty():
		compute(c)

static func _lookup(c: SimCampaign, group: String, id: String) -> Variant:
	var l: Dictionary = c.s.get("layout", {})
	return (l.get(group, {}) as Dictionary).get(id, null)

## Campaign position of a seat ("capital", "rival_capital", province id); fallback = template.
static func seat_pos(c: SimCampaign, key: String, fallback: Vector2) -> Vector2:
	var v: Variant = _lookup(c, "seats", key)
	if v is Array and (v as Array).size() == 2:
		return Vector2(float(v[0]), float(v[1]))
	return fallback

static func parcel_pos(c: SimCampaign, parcel_id: String, fallback: Vector2) -> Vector2:
	var v: Variant = _lookup(c, "parcels", parcel_id)
	if v is Array and (v as Array).size() == 2:
		return Vector2(float(v[0]), float(v[1]))
	return fallback
