extends RefCounted
## Parcels, fiefs, lords, castles, rebellion, housing and shanties.

var f: Array[String] = []

func _start(seed_value: int = 4242) -> SimCampaign:
	Game.battle_requests_enabled = false
	Game.new_campaign("House Testwick", {"emblem": "stag", "primary": Color.DARK_RED, "secondary": Color.WHITE}, "coin_charter", seed_value)
	var c: SimCampaign = Game.sim()
	SimDocket.st(c)["next_day"] = 99999
	return c

func run(_tree: SceneTree) -> Array[String]:
	var saved: Dictionary = Game.to_save_dict()
	var saved_flag: bool = Game.battle_requests_enabled
	_test_parcels()
	_test_contiguity()
	_test_grant_revoke()
	_test_commoner()
	_test_castle()
	_test_rebellion()
	_test_save()
	_test_housing()
	Game.battle_requests_enabled = saved_flag
	if saved.is_empty():
		Game.clear_campaign()
	else:
		Game.from_save_dict(saved)
	return f

func _test_parcels() -> void:
	_start()
	var all: Array[Dictionary] = Game.get_parcels()
	if all.size() < 40:
		f.append("expected 40+ parcels, got %d" % all.size())
	var crown: Array[Dictionary] = Game.get_parcels("capital")
	if crown.is_empty():
		f.append("capital has no parcels")
	for p: Dictionary in crown:
		for k: String in ["id", "name", "province_id", "map_pos", "neighbors", "terrain", "yields", "population", "seat",
				"owner", "crown", "fief_id", "fief_name", "lord_id"]:
			if not p.has(k):
				f.append("parcel missing %s" % k)
				return
		if not (p["map_pos"] is Vector2):
			f.append("parcel map_pos must be Vector2")
		if not bool(p["crown"]):
			f.append("capital parcels are crown land")
	for p: Dictionary in Game.get_parcels("horse_plains"):
		if bool(p["crown"]):
			f.append("unabsorbed provinces are not crown land")

func _test_contiguity() -> void:
	_start()
	if bool(Game.create_fief(["crown_2", "crown_4"])["ok"]):
		f.append("non-touching parcels must be refused")
	if bool(Game.create_fief(["crown_1"])["ok"]):
		f.append("the King's seat cannot be a fief")
	if bool(Game.create_fief(["horse_plains_2"])["ok"]):
		f.append("foreign land cannot be a fief")
	if bool(Game.create_fief([])["ok"]):
		f.append("empty fief must be refused")
	var r: Dictionary = Game.create_fief(["crown_4", "crown_5", "crown_2"])
	if not bool(r["ok"]):
		f.append("contiguous fief refused: %s" % r["message"])
		return
	var fid: String = String(r["fief_id"])
	if bool(Game.create_fief(["crown_5", "crown_7"])["ok"]):
		f.append("overlapping fief must be refused")
	if not bool(Game.edit_fief(fid, ["crown_4", "crown_5"])["ok"]):
		f.append("shrinking a fief should work")
	if bool(Game.edit_fief(fid, ["crown_4", "crown_2"])["ok"]):
		f.append("edit must keep the fief contiguous")
	var fv: Dictionary = Game.get_fief(fid)
	for k: String in ["id", "name", "parcels", "lord_id", "lord_name", "castle", "contract", "loyalty", "ambition", "unrest",
			"levy", "tax", "yields", "population", "map_pos", "rebel", "house", "granted_day"]:
		if not fv.has(k):
			f.append("fief view missing %s" % k)
	if (fv["parcels"] as Array).size() != 2:
		f.append("edit did not apply")
	if not bool(Game.dissolve_fief(fid)["ok"]) or not Game.get_fiefs().is_empty():
		f.append("a lordless fief can be dissolved")

func _lord(c: SimCampaign) -> String:
	for cd: Dictionary in Game.get_lord_candidates():
		if String(cd["kind"]) in ["council", "general", "noble"] and c.ch(String(cd["char_id"])).get("status", "") == "free":
			return String(cd["char_id"])
	return ""

func _test_grant_revoke() -> void:
	var c: SimCampaign = _start()
	var fid: String = String(Game.create_fief(["crown_8", "crown_9"])["fief_id"])
	var cid: String = _lord(c)
	if cid == "":
		f.append("no noble candidates")
		return
	var loy0: float = float(c.ch(cid)["loyalty"])
	var r: Dictionary = Game.grant_fief(fid, cid, {"tax_share": 0.9, "levy_share": 0.1, "title": ""})
	if not bool(r["ok"]):
		f.append("grant failed: %s" % r["message"])
		return
	if not r.has("reactions"):
		f.append("grant should list reactions")
	var fv: Dictionary = Game.get_fief(fid)
	if String(fv["lord_id"]) != cid or float((fv["contract"] as Dictionary)["tax_share"]) > 0.5:
		f.append("grant did not set lord or clamp contract")
	if float(c.ch(cid)["loyalty"]) <= loy0:
		f.append("land should buy loyalty")
	if not String(c.ch(cid)["title"]).contains(String(fv["name"])):
		f.append("lord should take a title")
	if String((fv["house"] as Dictionary).get("name", "")) == "":
		f.append("a cadet house should be founded")
	if bool(Game.dissolve_fief(fid)["ok"]):
		f.append("a held fief cannot be dissolved")
	if bool(Game.grant_fief(fid, cid, {})["ok"]):
		f.append("double grant must fail")
	# Greedy contract -> loyalty drifts down.
	Game.set_fief_contract(fid, {"tax_share": 0.5, "levy_share": 0.5})
	var l1: float = float(c.ch(cid)["loyalty"])
	for i: int in 6:
		SimLand.tick_month(c)
	if float(c.ch(cid)["loyalty"]) >= l1:
		f.append("a greedy contract should sour the lord")
	# Codex shows the vassal house.
	var found: bool = false
	for h: Dictionary in Game.get_codex()["houses"]:
		if String(h["id"]) == "vassal:" + fid:
			found = true
	if not found:
		f.append("vassal house missing from codex")
	# Revoke (low stage: no rebellion).
	var rv: Dictionary = Game.revoke_fief(fid)
	if not bool(rv["ok"]) or String(Game.get_fief(fid)["lord_id"]) != "":
		f.append("revoke failed")
	if int(SimEpithets.ledger(c).get("revocations", 0)) < 1:
		f.append("revocations not counted")
	if int(SimEpithets.ledger(c).get("fiefs_granted", 0)) < 1:
		f.append("fiefs_granted not counted")

func _test_commoner() -> void:
	var c: SimCampaign = _start()
	var fid: String = String(Game.create_fief(["crown_4"])["fief_id"])
	var com: String = ""
	for cd: Dictionary in Game.get_lord_candidates(fid):
		if String(cd["kind"]) == "commoner":
			com = String(cd["char_id"])
	if com == "":
		f.append("no commoner candidates")
		return
	var nob0: float = float((c.s["factions"] as Dictionary)["nobles"])
	var r: Dictionary = Game.grant_fief(fid, com, {"tax_share": 0.2, "levy_share": 0.2, "title": ""})
	if not bool(r["ok"]):
		f.append("raising a commoner failed: %s" % r["message"])
		return
	var lid: String = String(r["lord_id"])
	if c.ch(lid).is_empty() or String(c.ch(lid)["side"]) != "player":
		f.append("raised commoner should become a character")
	if float((c.s["factions"] as Dictionary)["nobles"]) >= nob0:
		f.append("nobles should resent a raised commoner")

func _test_castle() -> void:
	var c: SimCampaign = _start()
	var fid: String = String(Game.create_fief(["crown_8", "crown_9"])["fief_id"])
	var cid: String = _lord(c)
	Game.grant_fief(fid, cid, {"tax_share": 0.1, "levy_share": 0.1, "title": ""})
	var cs: Dictionary = Game.get_castle(fid)
	for k: String in ["fief_id", "stage", "stage_name", "next_stage", "progress", "name", "name_status", "proposed", "parcel_id",
			"map_pos", "garrison", "defense"]:
		if not cs.has(k):
			f.append("castle view missing %s" % k)
	if String(cs["stage"]) != "staked":
		f.append("a granted fief starts with staked ground")
	var stages: Array[String] = []
	for i: int in 40:
		c.ch(cid)["loyalty"] = 80.0
		SimLand.tick_month(c)
		var st: String = String(Game.get_castle(fid)["stage"])
		if not stages.has(st):
			stages.append(st)
	if not (stages.has("palisade") and stages.has("keep") and stages.has("castle")):
		f.append("castle should rise staked->palisade->keep->castle, got %s" % str(stages))
	var letter: String = ""
	for it: Dictionary in Game.get_docket():
		if String(it["petition_id"]) == "castle_name":
			letter = String(it["id"])
	cs = Game.get_castle(fid)
	if String(cs["name_status"]) != "proposed" or letter == "":
		f.append("lord should propose a name by letter (%s)" % cs["name_status"])
		return
	var h: Dictionary = Game.get_hearing(letter)
	if not h.has("castle_name"):
		f.append("hearing should carry castle_name")
	var r: Dictionary = Game.approve_castle_name(fid, false, "Gallowmere")
	if not bool(r["ok"]) or String(Game.get_castle(fid)["name"]) != "Gallowmere":
		f.append("crown naming failed")
	if not SimDocket.item(c, letter).is_empty():
		f.append("answered name letter should leave the docket")
	if bool(Game.approve_castle_name(fid, true)["ok"]):
		f.append("no name should be pending now")
	if not bool(Game.name_castle(fid, "Hollowfast")["ok"]) or String(Game.get_castle(fid)["name"]) != "Hollowfast":
		f.append("rename failed")
	# Gen names vary and are not empty.
	if SimLand.gen_castle_name(c, fid) == "":
		f.append("castle name generator empty")

func _test_rebellion() -> void:
	var c: SimCampaign = _start()
	var fid: String = String(Game.create_fief(["crown_8", "crown_9", "crown_7"])["fief_id"])
	var cid: String = _lord(c)
	Game.grant_fief(fid, cid, {"tax_share": 0.5, "levy_share": 0.5, "title": ""})
	var fd: Dictionary = SimLand.fief(c, fid)
	(fd["castle"] as Dictionary)["stage"] = "keep"
	(fd["castle"] as Dictionary)["progress"] = 9.0
	var rebelled: bool = false
	for i: int in 60:
		c.ch(cid)["loyalty"] = 10.0
		c.ch(cid)["ambition"] = 90.0
		SimLand.tick_month(c)
		if bool(SimLand.fief(c, fid)["rebel"]):
			rebelled = true
			break
	if not rebelled:
		f.append("a bitter, ambitious lord in a keep should rebel")
		return
	var host: bool = false
	for a: Dictionary in Game.get_armies():
		if String(a["owner"]) == "rebel":
			host = true
	if not host:
		f.append("rebellion should put a host on the map")
	# The host marches on the capital and is fought (auto-resolved in tests).
	for i: int in 60:
		Game.advance_days(1)
		if not bool(SimLand.fief(c, fid).get("rebel", false)) or Game.is_game_over():
			break
	if bool(SimLand.fief(c, fid).get("rebel", false)) and not Game.is_game_over():
		f.append("rebellion should end in a battle")
	if String(Game.last_battle_setup.get("kind", "")) != "rebellion":
		f.append("rebellion battle kind missing (%s)" % Game.last_battle_setup.get("kind", ""))

func _test_save() -> void:
	var c: SimCampaign = _start(99)
	var fid: String = String(Game.create_fief(["crown_8", "crown_9"])["fief_id"])
	Game.grant_fief(fid, _lord(c), {"tax_share": 0.2, "levy_share": 0.2, "title": ""})
	Game.dispatch_army("", {}, "horse_plains")
	Game.province_action("greywood", &"envoy")
	Game.advance_days(40)
	var before: Dictionary = Game.to_save_dict()
	Game.from_save_dict(JSON.parse_string(JSON.stringify(before, "", true, true)))
	var after: Dictionary = Game.to_save_dict()
	if JSON.stringify(before, "", true, true) != JSON.stringify(after, "", true, true):
		f.append("land/roads/armies save round-trip mismatch")
		_diff(before, after, "")
		var sa: String = JSON.stringify(before, "", true, true)
		var sb: String = JSON.stringify(after, "", true, true)
		for i: int in mini(sa.length(), sb.length()):
			if sa[i] != sb[i]:
				f.append("  at: %s | %s" % [sa.substr(maxi(0, i - 120), 200), sb.substr(maxi(0, i - 120), 200)])
				break
	if Game.get_fiefs().is_empty() or Game.get_roads().is_empty():
		f.append("fiefs/roads lost on load")

func _test_housing() -> void:
	var c: SimCampaign = _start()
	var hv: Dictionary = Data.get_def("buildings", "hovel")
	var ct: Dictionary = Data.get_def("buildings", "house")
	var th: Dictionary = Data.get_def("buildings", "townhouse")
	if hv.is_empty() or th.is_empty() or String(ct.get("name", "")) != "Cottage":
		f.append("hovel/cottage/townhouse defs missing")
		return
	if not (int(hv["housing"]) < int(ct["housing"]) and int(ct["housing"]) < int(th["housing"])):
		f.append("housing should grow hovel < cottage < townhouse")
	c.add_res("lumber", 500.0)
	c.add_res("stone", 500.0)
	c.add_res("gold", 500.0)
	var uid: int = Game.place_building("hovel", Vector3(14, 0, 14), 0.0)
	if uid < 0:
		f.append("could not place a hovel")
		return
	var r: Dictionary = Game.upgrade_building(uid)
	if not bool(r["ok"]):
		f.append("hovel upgrade failed: %s" % r["message"])
	if not bool(Game.upgrade_building(uid)["ok"]):
		f.append("cottage -> townhouse failed")
	if bool(Game.upgrade_building(uid)["ok"]):
		f.append("townhouse should be the top")
	# Shanties: more people than roofs.
	var sh: Dictionary = Game.get_shanties()
	for k: String in ["count", "people", "severity"]:
		if not sh.has(k):
			f.append("shanties missing %s" % k)
	var housing: int = int(Game.get_population()["housing"])
	c.add_civilians(float(housing) + 20.0 - c.civilians())
	sh = Game.get_shanties()
	if int(sh["people"]) < 15 or int(sh["count"]) < 3 or float(sh["severity"]) <= 0.0:
		f.append("overflow should squat in shanties: %s" % str(sh))
	c.add_civilians(float(housing) - 5.0 - c.civilians())
	if int(Game.get_shanties()["people"]) != 0:
		f.append("shanties should clear once housing catches up")

func _diff(a: Variant, b: Variant, path: String) -> void:
	if a is Dictionary and b is Dictionary:
		for k: Variant in (a as Dictionary).keys():
			if (b as Dictionary).has(k):
				_diff(a[k], b[k], path + "/" + str(k))
			else:
				f.append("  missing %s/%s" % [path, k])
	elif a is Array and b is Array and (a as Array).size() == (b as Array).size():
		for i: int in (a as Array).size():
			_diff(a[i], b[i], path + "/" + str(i))
	elif JSON.stringify(a) != JSON.stringify(b):
		f.append("  diff %s: %s vs %s" % [path, JSON.stringify(a).left(80), JSON.stringify(b).left(80)])
