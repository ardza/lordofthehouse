class_name SimEconomy
extends RefCounted
## Monthly economy: buildings, jobs, population, food, fun, order, upkeep,
## recruiting. compute_month() is pure (no mutation) so the UI projection
## (Game.get_monthly_delta) and the real tick share one formula.

const TAX_PER_CITIZEN: float = 0.55
const FOOD_PER_CIVILIAN: float = 0.8
const FOOD_PER_SOLDIER: float = 1.0
const WORKFORCE_SHARE: float = 0.6
const FUN_PER_CITIZEN: float = 0.5
const ARMY_CAP: int = 160

# ------------------------------------------------------------------ jobs
## {"housing", "jobs", "workforce", "employed", "idle", "staffing"}
static func labour(c: SimCampaign) -> Dictionary:
	var housing: int = 0
	var jobs: int = 0
	for b: Variant in c.s["buildings"]:
		var d: Dictionary = c.defs.ref("buildings", String((b as Dictionary)["def_id"]))
		housing += int(d.get("housing", 0))
		jobs += int(d.get("workers", 0))
	var civ: float = c.civilians()
	var workforce: int = int(floor(civ * WORKFORCE_SHARE))
	var employed: int = mini(workforce, jobs)
	var staffing: float = 1.0 if jobs == 0 else float(employed) / float(jobs)
	return {"housing": housing, "jobs": jobs, "workforce": workforce, "employed": employed,
		"idle": maxi(0, int(floor(civ)) - employed), "staffing": staffing}

static func population(c: SimCampaign) -> Dictionary:
	var l: Dictionary = labour(c)
	var sol: int = c.all_soldiers()
	return {"total": int(floor(c.civilians())) + sol, "housing": int(l["housing"]), "workers": int(l["employed"]),
		"idle": int(l["idle"]), "soldiers": sol, "jobs": int(l["jobs"]), "manpower": c.manpower()}

# ------------------------------------------------------------------ month
static func production_mult(c: SimCampaign, r: String) -> float:
	var m: float = float((c.boon().get("production_mult", {}) as Dictionary).get(r, 1.0))
	m *= 1.0 + (c.seat_skill("steward") - 0.4) * 0.25
	var cd: Dictionary = c.crisis_def()
	m *= float((cd.get("production_mult", {}) as Dictionary).get(r, 1.0))
	if c.approval("commoners") < 20.0:
		m *= 0.75   # strikes
	return maxf(0.1, m)

## Pure. Returns {"income": {res: amt}, "expense": {res: amt}, "fun_target", "order_target",
##   "starving": bool, "food_need": float, "notes": [String]}
static func compute_month(c: SimCampaign) -> Dictionary:
	var inc: Dictionary = {}
	var outgo: Dictionary = {}
	var notes: Array[String] = []
	var l: Dictionary = labour(c)
	var staffing: float = float(l["staffing"])
	var fun_supply: float = 0.0
	var bld_order: float = 0.0
	var tm: float = c.trade_mult()
	for b: Variant in c.s["buildings"]:
		var d: Dictionary = c.defs.ref("buildings", String((b as Dictionary)["def_id"]))
		var ratio: float = staffing if int(d.get("workers", 0)) > 0 else 1.0
		var prod: Dictionary = d.get("produces", {})
		for r: String in prod:
			var amt: float = float(prod[r]) * ratio * production_mult(c, r)
			if r == "gold" and String(d["id"]) in ["market", "tavern"]:
				amt *= tm
			_add(inc, r, amt)
		var up: Dictionary = d.get("upkeep", {})
		for r: String in up:
			_add(outgo, r, float(up[r]))
		fun_supply += float(d.get("fun", 0)) * ratio
		bld_order += float(d.get("order", 0))
	# Taxes
	var coin: float = 1.0 + (c.seat_skill("coin") - 0.4) * 0.4
	_add(inc, "gold", c.civilians() * TAX_PER_CITIZEN * c.edict_mult("tax_mult") * coin)
	# Embezzling greedy councillors with the embezzler secret skim gold.
	for seat: String in SimCampaign.SEATS:
		var holder: String = c.seat_holder(seat)
		if holder != "" and String(c.ch(holder).get("secret_id", "")) == "embezzler":
			_add(outgo, "gold", 12.0)
	# Edict upkeep
	for e: Variant in c.s["edicts"]:
		var up: Dictionary = c.defs.ref("edicts", String(e)).get("upkeep", {})
		for r: String in up:
			_add(outgo, r, float(up[r]))
	# Army upkeep
	var army: Dictionary = (c.s["army"] as Dictionary).duplicate()
	var ft: Dictionary = c.field_troops()
	for t: String in ft:
		army[t] = int(army.get(t, 0)) + int(ft[t])
	for t: String in army:
		_add(outgo, "gold", float(army[t]) * float(c.defs.ref("troops", t).get("upkeep_gold", 0.5)))
	# Provinces
	for pid: String in c.province_ids():
		var p: Dictionary = c.prov(pid)
		var pd: Dictionary = c.defs.ref("provinces", pid)
		if String(p["owner"]) == "player":
			var ab: Dictionary = pd.get("absorption_benefits", {})
			var unrest_f: float = 1.0 - clampf(float(p["unrest"]) / 100.0, 0.0, 0.6)
			_add(inc, "gold", float(ab.get("tax_gold", 0)) * unrest_f)
			var pp: Dictionary = ab.get("produces", {})
			for r: String in pp:
				_add(inc, r, float(pp[r]) * unrest_f)
			_add(outgo, "gold", float(ab.get("garrison_upkeep", 10)))
		elif c.is_loyal_to_player(pid):
			var f: float = clampf((float(p["loyalty"]) - 40.0) / 60.0, 0.0, 1.0)
			var lb: Dictionary = pd.get("loyalty_benefits", {})
			_add(inc, "gold", float(lb.get("tariff_gold", 0)) * f * tm * SimRoads.trade_bonus(c, pid))
			var sh: Dictionary = lb.get("shipment", {})
			for r: String in sh:
				_add(inc, r, float(sh[r]) * f)
		if String(p["owner"]) == "independent" and int(p.get("trade_until", 0)) > c.day():
			_add(inc, "gold", 15.0 * tm * SimRoads.trade_bonus(c, pid))
		if int(p.get("protected_until", 0)) > c.day():
			_add(outgo, "gold", 8.0)
	# Crown lands (parcels): demesne yields plus vassal taxes
	var land: Dictionary = SimLand.crown_income(c)
	for r: String in land:
		_add(inc, r, float(land[r]))
	# Crisis raids
	var cd: Dictionary = c.crisis_def()
	var raid: Dictionary = cd.get("monthly_raid", {})
	if not raid.is_empty() and bool(c.prov(String(cd.get("province", ""))).get("bandits", false)):
		for r: String in raid:
			_add(outgo, r, float(raid[r]))
	# Food
	var steward_save: float = 1.0 - c.seat_skill("steward") * 0.1
	var need: float = (c.civilians() * FOOD_PER_CIVILIAN + float(c.all_soldiers()) * FOOD_PER_SOLDIER) * steward_save
	_add(outgo, "food", need)
	var food_after: float = c.res("food") + float(inc.get("food", 0.0)) - float(outgo.get("food", 0.0))
	var starving: bool = food_after < 0.0
	if starving:
		notes.append("Granaries empty")
	# Fun
	var demand: float = maxf(1.0, c.civilians() * FUN_PER_CITIZEN)
	var fun_target: float = 20.0 + 60.0 * minf(fun_supply / demand, 1.3)
	fun_target += c.edict_sum("fun_mod") + float(cd.get("fun_mod", 0))
	fun_target = clampf(fun_target, 0.0, 100.0)
	# Order
	var order_target: float = 45.0 + bld_order + c.edict_sum("order_mod")
	order_target += (c.res("fun") - 50.0) * 0.3
	order_target += (c.avg_approval() - 50.0) * 0.5
	order_target += c.seat_skill("steward") * 5.0
	if starving:
		order_target -= 25.0
	var unrest_total: float = 0.0
	for pid: String in c.player_absorbed():
		unrest_total += float(c.prov(pid)["unrest"])
	order_target -= unrest_total * 0.05
	var sh: Dictionary = shanties(c)
	order_target -= 10.0 * float(sh["severity"])
	if float(sh["severity"]) > 0.0:
		notes.append("Shanty towns at the walls")
	order_target = clampf(order_target, 0.0, 100.0)
	return {"income": inc, "expense": outgo, "fun_target": fun_target, "order_target": order_target,
		"starving": starving, "food_need": need, "notes": notes, "staffing": staffing}

static func _add(d: Dictionary, k: String, v: float) -> void:
	d[k] = float(d.get(k, 0.0)) + v

## Projected change per month for each resource id.
static func monthly_delta(c: SimCampaign) -> Dictionary:
	var m: Dictionary = compute_month(c)
	var out: Dictionary = {}
	for r: String in SimCampaign.RESOURCE_IDS:
		out[StringName(r)] = snappedf(float((m["income"] as Dictionary).get(r, 0.0)) - float((m["expense"] as Dictionary).get(r, 0.0)), 0.1)
	out[&"fun"] = snappedf((float(m["fun_target"]) - c.res("fun")) * 0.5, 0.1)
	out[&"order"] = snappedf((float(m["order_target"]) - c.res("order")) * 0.4, 0.1)
	var lev: int = int(c.edict_sum("levy_per_month"))
	out[&"manpower"] = snappedf(-float(lev) * 1.0, 0.1)
	return out

## Applies one month. Called by SimCampaignTick on day % 30 == 0.
static func tick_month(c: SimCampaign) -> void:
	var m: Dictionary = compute_month(c)
	var inc: Dictionary = m["income"]
	var outgo: Dictionary = m["expense"]
	for r: String in inc:
		if r != "food":
			c.add_res(r, float(inc[r]))
	# Food with starvation
	var food: float = c.res("food") + float(inc.get("food", 0.0)) - float(outgo.get("food", 0.0))
	if food < 0.0:
		var lost: float = minf(c.civilians() * 0.25, ceilf(-food / 2.0))
		c.add_civilians(-lost)
		c.set_res("food", 0.0)
		c.faction_add("commoners", -8.0, "Children are going hungry.", true)
		c.faction_add("army", -4.0, "Half rations in the barracks.", true)
		c.notify("Famine: %d of your people starved or fled." % int(lost), "bad")
		SimEpithets.bump(c, "starvation_months")
		SimEpithets.bump(c, "starvation_deaths", lost)
		SimEpithets.set_max(c, "famine_peak", lost)
	else:
		c.set_res("food", food)
	# Other expenses
	var unpaid: float = 0.0
	for r: String in outgo:
		if r == "food":
			continue
		var have: float = c.res(r)
		var cost: float = float(outgo[r])
		if cost > have:
			if r == "gold":
				unpaid = cost - have
			c.set_res(r, 0.0)
		else:
			c.add_res(r, -cost)
	if unpaid > 0.0:
		_unpaid_army(c, unpaid)
	# Fun & order move toward targets
	c.set_res("fun", c.res("fun") + (float(m["fun_target"]) - c.res("fun")) * 0.5)
	c.set_res("order", c.res("order") + (float(m["order_target"]) - c.res("order")) * 0.4)
	_population(c, bool(m["starving"]))
	_edict_monthly(c)
	_barracks(c)
	_faction_drift(c)
	_riots(c)
	c.emit("resources_changed")
	c.emit("factions_changed")

static func _unpaid_army(c: SimCampaign, unpaid: float) -> void:
	c.faction_add("army", -8.0, "The soldiers have not been paid.", true)
	var army: Dictionary = c.s["army"]
	var deserted: int = 0
	for t: String in army:
		var n: int = int(ceil(float(army[t]) * 0.1))
		n = mini(n, int(army[t]))
		army[t] = int(army[t]) - n
		deserted += n
	c.add_civilians(float(deserted))
	c.notify("The treasury is empty. %d unpaid soldiers walked home." % deserted, "bad")
	if unpaid > 50.0:
		c.faction_add("merchants", -4.0, "Crown debts go unpaid.", true)

## Shanty towns: people the houses cannot hold squat at the town edge.
## {count (shacks), people, severity 0..1}
static func shanties(c: SimCampaign) -> Dictionary:
	var housing: float = float(labour(c)["housing"])
	var over: float = maxf(0.0, floorf(c.civilians() - housing))
	var cap: float = shanty_cap(housing)
	return {"count": int(ceil(over / 5.0)), "people": int(over), "severity": snappedf(clampf(over / maxf(1.0, cap), 0.0, 1.0), 0.01)}

## Most squatters a town tolerates: ~40% of its housing.
static func shanty_cap(housing: float) -> float:
	return ceilf(housing * 0.4) + 4.0

static func _population(c: SimCampaign, starving: bool) -> void:
	var l: Dictionary = labour(c)
	var housing: float = float(l["housing"])
	var civ: float = c.civilians()
	var growth_mult: float = float(c.crisis_def().get("growth_mult", 1.0))
	var cap: float = shanty_cap(housing)
	if not starving and c.res("order") > 30.0 and civ < housing:
		var g: float = minf(housing - civ, maxf(2.0, civ * 0.08)) * growth_mult
		if c.res("fun") > 60.0:
			g *= 1.25
		c.add_civilians(floorf(g))
	elif not starving and c.res("order") > 40.0 and civ < housing + cap:
		# The town still draws people; without roofs they build shacks.
		c.add_civilians(floorf(maxf(1.0, civ * 0.03) * growth_mult))
	elif civ > housing + cap:
		var leave: float = ceilf((civ - housing - cap) * 0.6)
		c.add_civilians(-leave)
		if leave >= 2.0:
			c.notify("%d families left for want of a roof." % int(leave), "info")
	var sh: Dictionary = shanties(c)
	if float(sh["severity"]) > 0.25:
		c.faction_add("commoners", -1.5 * float(sh["severity"]), "Commoners: 'Shacks in the ditch, and the crown builds walls.'", float(sh["severity"]) > 0.6)
	# Townhouses please the merchants.
	var th: int = c.building_count("townhouse")
	if th > 0:
		c.faction_add("merchants", minf(1.5, 0.15 * float(th)))

static func _edict_monthly(c: SimCampaign) -> void:
	for e: Variant in c.s["edicts"]:
		var ed: Dictionary = c.defs.ref("edicts", String(e))
		var mf: Dictionary = ed.get("monthly_factions", {})
		for fid: String in mf:
			c.faction_add(fid, float(mf[fid]))
	var lev: int = int(c.edict_sum("levy_per_month"))
	if lev > 0:
		var n: int = mini(lev, c.manpower())
		n = mini(n, maxi(0, ARMY_CAP - c.all_soldiers()))
		if n > 0:
			c.add_civilians(-float(n))
			c.add_troops("levy_spear", n)

static func _barracks(c: SimCampaign) -> void:
	var n_b: int = c.building_count("barracks")
	if n_b == 0:
		return
	var drill: int = n_b * 4
	drill = mini(drill, c.army_count("levy_spear"))
	drill = mini(drill, int(c.res("iron") / 4.0))
	if drill > 0:
		c.add_troops("levy_spear", -drill)
		c.add_troops("men_at_arms", drill)
		c.add_res("iron", -4.0 * float(drill))

static func _faction_drift(c: SimCampaign) -> void:
	for fd: Dictionary in c.defs.table("factions"):
		var fid: String = String(fd["id"])
		var base: float = float(fd.get("baseline", 50))
		var cur: float = c.approval(fid)
		c.faction_add(fid, (base - cur) * 0.04)
	for b: Variant in c.s["buildings"]:
		var bf: Dictionary = c.defs.ref("buildings", String((b as Dictionary)["def_id"])).get("faction", {})
		for fid: String in bf:
			if c.approval(fid) < 70.0:
				c.faction_add(fid, float(bf[fid]) * 0.3)
	if c.res("fun") < 25.0:
		c.faction_add("commoners", -2.0)
	if c.res("order") > 70.0:
		c.faction_add("merchants", 1.0)
	var marshal: float = c.seat_skill("marshal")
	c.faction_add("army", (marshal - 0.4) * 3.0)

static func _riots(c: SimCampaign) -> void:
	if bool(c.edict_sum("no_riots") > 0.0):
		return
	if c.res("order") < 20.0 or (c.approval("commoners") < 12.0 and c.res("order") < 40.0):
		c.add_res("gold", -c.res("gold") * 0.1)
		c.add_res("food", -c.res("food") * 0.1)
		c.faction_add("merchants", -3.0, "Shops were looted.", true)
		c.notify("Riots in the capital. Shops burned, granaries looted.", "bad")
		SimEpithets.bump(c, "emergencies")
	elif c.approval("commoners") < 20.0:
		c.notify("Workers are striking. Output has fallen by a quarter.", "bad")

# ------------------------------------------------------------------ building
static func can_place(c: SimCampaign, def_id: String, pos: Vector3, _rot_y: float) -> Dictionary:
	var d: Dictionary = c.defs.ref("buildings", def_id)
	if d.is_empty():
		return {"ok": false, "reason": "Unknown building."}
	if def_id == "keep":
		return {"ok": false, "reason": "You already have a keep."}
	if bool(d.get("unique", false)) and c.has_building(def_id):
		return {"ok": false, "reason": "Only one %s may be built." % String(d["name"])}
	var flat: Vector2 = Vector2(pos.x, pos.z)
	if flat.length() > c.buildable_radius():
		return {"ok": false, "reason": "Beyond your lands. Absorb provinces to grow."}
	var fp: Array = d.get("footprint", [4, 4])
	var mine: float = minf(float(fp[0]), float(fp[1]))
	for b: Variant in c.s["buildings"]:
		var bd: Dictionary = b
		var od: Dictionary = c.defs.ref("buildings", String(bd["def_id"]))
		var ofp: Array = od.get("footprint", [4, 4])
		var theirs: float = minf(float(ofp[0]), float(ofp[1]))
		var bp: Array = bd["pos"]
		if flat.distance_to(Vector2(float(bp[0]), float(bp[2]))) < 0.45 * (mine + theirs):
			return {"ok": false, "reason": "Too close to another building."}
	if not can_afford(c, d.get("cost", {})):
		return {"ok": false, "reason": "Not enough resources."}
	return {"ok": true, "reason": ""}

static func can_afford(c: SimCampaign, cost: Dictionary) -> bool:
	for k: Variant in cost:
		if c.res(String(k)) + 0.001 < float(cost[k]):
			return false
	return true

static func spend(c: SimCampaign, cost: Dictionary) -> bool:
	if not can_afford(c, cost):
		return false
	for k: Variant in cost:
		c.add_res(String(k), -float(cost[k]))
	c.emit("resources_changed")
	return true

static func place(c: SimCampaign, def_id: String, pos: Vector3, rot_y: float) -> int:
	var chk: Dictionary = can_place(c, def_id, pos, rot_y)
	if not bool(chk["ok"]):
		return -1
	var d: Dictionary = c.defs.ref("buildings", def_id)
	spend(c, d.get("cost", {}))
	var uid: int = int(c.s["next_uid"])
	c.s["next_uid"] = uid + 1
	(c.s["buildings"] as Array).append({"uid": uid, "def_id": def_id, "pos": [pos.x, pos.y, pos.z], "rot_y": rot_y})
	c.emit("building_placed", [uid, def_id])
	if def_id != "keep":
		SimEpithets.bump(c, "buildings_built")
		SimEpithets.bump(c, "stonework", float({"wall": 1, "quarry": 3, "tower": 2}.get(def_id, 0)))
	c.emit("resources_changed")
	return uid

## Upgrade a dwelling in place (hovel -> cottage -> townhouse); pays the cost difference.
static func upgrade(c: SimCampaign, uid: int) -> Dictionary:
	for b: Variant in c.s["buildings"]:
		var bd: Dictionary = b
		if int(bd["uid"]) != uid:
			continue
		var d: Dictionary = c.defs.ref("buildings", String(bd["def_id"]))
		var to: String = String(d.get("upgrades_to", ""))
		if to == "":
			return {"ok": false, "message": "%s cannot be improved further." % String(d.get("name", "It"))}
		var nd: Dictionary = c.defs.ref("buildings", to)
		var cost: Dictionary = {}
		var nc: Dictionary = nd.get("cost", {})
		var oc: Dictionary = d.get("cost", {})
		for k: String in nc:
			var diff: float = float(nc[k]) - float(oc.get(k, 0))
			if diff > 0.0:
				cost[k] = diff
		if not can_afford(c, cost):
			return {"ok": false, "message": "Not enough materials to rebuild it as a %s." % String(nd["name"]).to_lower()}
		spend(c, cost)
		bd["def_id"] = to
		SimEpithets.bump(c, "buildings_built")
		if to == "townhouse":
			SimEpithets.bump(c, "stonework")
		c.emit("building_removed", [uid])
		c.emit("building_placed", [uid, to])
		c.emit("resources_changed")
		return {"ok": true, "message": "The %s is rebuilt as a %s." % [String(d["name"]).to_lower(), String(nd["name"]).to_lower()], "def_id": to}
	return {"ok": false, "message": "No such building."}

static func remove(c: SimCampaign, uid: int) -> void:
	var arr: Array = c.s["buildings"]
	for i: int in arr.size():
		var b: Dictionary = arr[i]
		if int(b["uid"]) == uid:
			var d: Dictionary = c.defs.ref("buildings", String(b["def_id"]))
			if not bool(d.get("removable", true)):
				return
			if String(b["def_id"]) == "dungeon" and c.building_count("dungeon") == 1:
				# Prisoners walk free when the dungeon is pulled down.
				for cid: String in c.char_ids():
					if String(c.ch(cid)["status"]) == "dungeon":
						SimCourt.release(c, cid)
			arr.remove_at(i)
			# Half the materials come back.
			var cost: Dictionary = d.get("cost", {})
			for k: String in cost:
				if k != "gold":
					c.add_res(k, floorf(float(cost[k]) * 0.5))
			c.emit("building_removed", [uid])
			c.emit("resources_changed")
			return

# ------------------------------------------------------------------ army
static func troop_cost(c: SimCampaign, troop_id: String) -> Dictionary:
	var td: Dictionary = c.defs.ref("troops", troop_id)
	var cost: Dictionary = (td.get("cost", {}) as Dictionary).duplicate()
	var disc: float = float(c.boon().get("recruit_discount", 0.0)) + c.seat_skill("marshal") * 0.1
	for k: String in ["gold", "iron"]:
		if cost.has(k):
			cost[k] = float(cost[k]) * (1.0 - disc)
	for pid: String in c.player_absorbed():
		var td_all: Dictionary = c.defs.ref("provinces", pid).get("absorption_benefits", {}).get("troop_discounts", {})
		var mine: Dictionary = td_all.get(troop_id, {})
		for k: String in mine:
			if cost.has(k):
				cost[k] = float(cost[k]) * (1.0 - float(mine[k]))
	for k: String in cost:
		cost[k] = snappedf(float(cost[k]), 0.1)
	return cost

static func troop_unlocked(c: SimCampaign, troop_id: String) -> bool:
	var td: Dictionary = c.defs.ref("troops", troop_id)
	if td.is_empty():
		return false
	var req: String = String(td.get("requires_province", ""))
	return req == "" or String(c.prov(req).get("owner", "")) == "player"

static func recruit(c: SimCampaign, troop_id: String, count: int) -> Dictionary:
	if count <= 0:
		return {"ok": false, "message": "Raise how many?"}
	if not troop_unlocked(c, troop_id):
		return {"ok": false, "message": "You lack the horses. Absorb the Horse Plains first."}
	if c.all_soldiers() + count > ARMY_CAP:
		return {"ok": false, "message": "The realm cannot feed a larger host."}
	var unit: Dictionary = troop_cost(c, troop_id)
	var total: Dictionary = {}
	for k: String in unit:
		total[k] = float(unit[k]) * float(count)
	if not can_afford(c, total):
		return {"ok": false, "message": "Not enough gold, iron or able men."}
	for k: String in total:
		c.add_res(k, -float(total[k]))  # manpower -> civilians
	c.add_troops(troop_id, count)
	c.emit("resources_changed")
	return {"ok": true, "message": "%d %s answer the call. Fewer hands at the ploughs." % [count, String(c.defs.ref("troops", troop_id)["name"])]}

static func dismiss(c: SimCampaign, troop_id: String, count: int) -> Dictionary:
	var n: int = mini(count, c.army_count(troop_id))
	if n <= 0:
		return {"ok": false, "message": "None to send home."}
	c.add_troops(troop_id, -n)
	c.add_civilians(float(n))
	c.emit("resources_changed")
	return {"ok": true, "message": "%d men go home to their fields." % n}

# ------------------------------------------------------------------ edicts
static func edicts_view(c: SimCampaign) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for d: Dictionary in c.defs.table("edicts"):
		var id: String = String(d["id"])
		out.append({"id": id, "name": String(d.get("name", id)), "desc": String(d.get("desc", "")),
			"effects_text": String(d.get("effects_text", "")), "active": c.edict_active(id)})
	return out

static func set_edict(c: SimCampaign, id: String, on: bool) -> String:
	var d: Dictionary = c.defs.ref("edicts", id)
	if d.is_empty():
		return "No such edict."
	var arr: Array = c.s["edicts"]
	if arr.has(id) == on:
		return "%s is already %s." % [String(d["name"]), "in force" if on else "repealed"]
	if on:
		arr.append(id)
	else:
		arr.erase(id)
	# Immediate faction jolt: the first month's reaction, felt at once.
	var mf: Dictionary = d.get("monthly_factions", {})
	for fid: String in mf:
		var delta: float = float(mf[fid]) * (1.0 if on else -0.5)
		var nm: String = String(c.defs.ref("factions", fid).get("name", fid))
		c.faction_add(fid, delta, "%s %s the %s." % [nm, "welcome" if (delta > 0.0) else "resent", String(d["name"])], true)
	c.emit("edict_changed", [id, on])
	SimEpithets.bump(c, "edict_changes")
	c.emit("resources_changed")
	c.emit("factions_changed")
	return String(d.get("enact_text" if on else "repeal_text", ""))
