extends RefCounted
## Earned names: one permanent epithet per ruler, never before 12 months
## unless a defining deed, whispers before, variety across campaigns.

var f: Array[String] = []

func _start(seed_value: int) -> SimCampaign:
	Game.battle_requests_enabled = false
	Game.new_campaign("House Testwick", {"emblem": "boar", "primary": Color.DARK_GREEN, "secondary": Color.GOLD}, "coin_charter", seed_value)
	return Game.sim()

func run(_tree: SceneTree) -> Array[String]:
	var saved: Dictionary = Game.to_save_dict()
	var saved_flag: bool = Game.battle_requests_enabled
	_test_not_early()
	_test_permanent()
	_test_deed()
	_test_save()
	_test_succession()
	_test_variety()
	_test_data()
	Game.battle_requests_enabled = saved_flag
	if saved.is_empty():
		Game.clear_campaign()
	else:
		Game.from_save_dict(saved)
	return f

func _test_not_early() -> void:
	var c: SimCampaign = _start(11)
	for k: String in ["tag_just", "mercy_acts", "tag_jest"]:
		SimEpithets.bump(c, k, 10.0)
	for i: int in 11:
		SimEpithets.tick_month(c)
	if not Game.get_epithet().is_empty():
		f.append("no name before 12 months without a deed")
	if Game.get_epithet_progress().is_empty():
		f.append("whispers should hint at the coming name")

func _test_permanent() -> void:
	var c: SimCampaign = _start(12)
	SimEpithets.bump(c, "tag_jest", 12.0)
	for i: int in 31:
		SimEpithets.tick_month(c)
	var e: Dictionary = Game.get_epithet()
	if e.is_empty():
		f.append("a name must be given by month 30")
		return
	var first: String = String(e["id"])
	if not Game.get_epithet_progress().is_empty():
		f.append("whispers should be empty once named")
	SimEpithets.bump(c, "executions", 50.0)
	SimEpithets.bump(c, "rival_capital_taken", 1.0)
	for i: int in 24:
		SimEpithets.tick_month(c)
	SimEpithets.check_deeds(c)
	if String(Game.get_epithet()["id"]) != first:
		f.append("the name must never change once earned")
	if Game.get_epithets_earned().size() != 1:
		f.append("exactly one name per ruler")
	if String(Game.get_player_house()["display_title"]).find(String(e["name"])) < 0:
		f.append("display title should carry the name")

func _test_deed() -> void:
	var c: SimCampaign = _start(13)
	var got: Array[String] = []
	var cb: Callable = func(_cid: String, eid: String, forced: bool) -> void:
		if forced:
			got.append(eid)
	EventBus.epithet_earned.connect(cb)
	SimEpithets.bump(c, "sieges_survived")
	SimEpithets.check_deeds(c)
	Game.advance_days(1)
	EventBus.epithet_earned.disconnect(cb)
	if String(Game.get_epithet().get("id", "")) != "unbowed":
		f.append("surviving a siege should name you at once")
	if not got.has("unbowed"):
		f.append("epithet_earned should fire with forced=true for deeds")

func _test_save() -> void:
	var c: SimCampaign = _start(14)
	SimEpithets.bump(c, "sieges_survived")
	SimEpithets.check_deeds(c)
	var d1: Dictionary = Game.to_save_dict()
	Game.from_save_dict(d1)
	if String(Game.get_epithet().get("id", "")) != "unbowed":
		f.append("name lost across save/load")
	if JSON.stringify(d1) != JSON.stringify(Game.to_save_dict()):
		f.append("epithet state should round-trip")

func _test_succession() -> void:
	var c: SimCampaign = _start(15)
	SimEpithets.bump(c, "sieges_survived")
	SimEpithets.check_deeds(c)
	SimCourt.ruler_dies(c, "A test death.")
	if c.is_over():
		return
	if not Game.get_epithet().is_empty():
		f.append("the heir starts unnamed")
	if String(Game.get_player_house()["epithet"]) == "":
		f.append("the heir should inherit a 'Son/Daughter of' reputation")

## ~20 campaigns with varied scripted play: names must vary.
func _test_variety() -> void:
	var counts: Dictionary = {}
	var styles: Array[Array] = [
		["tag_just", "advice_followed"], ["mercy_acts", "pardons"], ["cruelty", "executions"], ["tag_thrift", "wealth_months"],
		["tag_generous", "favours"], ["tag_jest", "feast_months"], ["buildings_built", "stonework"], ["battles_won", "attack_wins"],
		["defensive_wins", "peace_months"], ["secrets_uncovered", "houses_known"], ["edict_changes", "busy_months"],
		["neglect", "defers"], ["eerie", "omens"], ["provinces_absorbed", "land_grants"], ["routs", "misfortunes"],
	]
	var n: int = 20
	for i: int in n:
		var c: SimCampaign = _start(1000 + i * 37)
		var style: Array = styles[i % styles.size()]
		var mix: Array = styles[(i * 7 + 3) % styles.size()]
		for m: int in 30:
			# Monthly, a ruler mostly does their thing, sometimes something else.
			for k: Variant in style:
				if c.rf() < 0.45:
					SimEpithets.bump(c, String(k), c.rng.randf_range(0.3, 1.2) * _scale(String(k)))
			for k: Variant in mix:
				if c.rf() < 0.25:
					SimEpithets.bump(c, String(k), c.rng.randf_range(0.2, 0.8) * _scale(String(k)))
			if c.rf() < 0.2:
				SimEpithets.bump(c, String(c.pick(["tag_just", "tag_jest", "mercy_acts", "cruelty", "edict_changes"])))
			SimEpithets.tick_month(c)
			if SimEpithets.is_named(c):
				break
		var id: String = String(Game.get_epithet().get("id", ""))
		if id == "":
			f.append("seed %d ended 30 months unnamed" % i)
			continue
		counts[id] = int(counts.get(id, 0)) + 1
	if counts.size() < 6:
		f.append("only %d distinct names across %d campaigns: %s" % [counts.size(), n, counts])
	for k: String in counts:
		if float(counts[k]) / float(n) > 0.35:
			f.append("name %s too common: %s" % [k, counts])

func _scale(k: String) -> float:
	return {"buildings_built": 2.0, "stonework": 2.0, "peace_months": 2.0, "wealth_months": 0.7}.get(k, 0.5)

func _test_data() -> void:
	var ids: Dictionary = {}
	for d: Dictionary in Data.table("epithets"):
		if ids.has(d["id"]):
			f.append("duplicate epithet %s" % d["id"])
		ids[d["id"]] = true
		for k: String in ["name", "flavor", "effect_text"]:
			if String(d.get(k, "")) == "":
				f.append("epithet %s missing %s" % [d["id"], k])
		if String(d.get("flavor", "")).length() > 90:
			f.append("epithet %s flavor too long" % d["id"])
	if ids.size() < 40:
		f.append("want 40+ epithets, have %d" % ids.size())
