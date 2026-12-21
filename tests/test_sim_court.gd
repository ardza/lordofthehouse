extends RefCounted
## Simulation: King's Actions, plots, petitions.

var f: Array[String] = []

func _start(boon: String = "coin_charter", seed_value: int = 99) -> void:
	Game.battle_requests_enabled = false
	Game.new_campaign("House Testwick", {"emblem": "stag", "primary": Color.DARK_GREEN, "secondary": Color.WHITE}, boon, seed_value)

func run(_tree: SceneTree) -> Array[String]:
	var saved: Dictionary = Game.to_save_dict()
	var saved_flag: bool = Game.battle_requests_enabled
	var saved_dir: String = SaveSystem.save_dir
	SaveSystem.save_dir = "user://test_saves_court"
	_test_actions()
	_test_execution_reactions()
	_test_dungeon()
	_test_petitions()
	SaveSystem.delete_slot("auto")
	DirAccess.remove_absolute(SaveSystem.save_dir)
	SaveSystem.save_dir = saved_dir
	Game.battle_requests_enabled = saved_flag
	if saved.is_empty():
		Game.clear_campaign()
	else:
		Game.from_save_dict(saved)
	return f

func _has_action(id: String, act: StringName) -> bool:
	for a: Dictionary in Game.get_available_actions(id):
		if StringName(a["action"]) == act:
			return true
	return false

func _test_actions() -> void:
	_start()
	var avail: Array[Dictionary] = Game.get_characters("available")
	if avail.is_empty():
		f.append("no available characters")
		return
	if Game.get_characters("council").size() != 4:
		f.append("council filter should list 4")
	if Game.get_characters("generals").is_empty():
		f.append("no generals")
	var ch: Dictionary = Game.get_character("aldric_thorne")
	for k: String in ["id", "name", "title", "role", "traits", "loyalty", "ambition", "skill", "status", "seat", "doctrine", "secret_known", "secret_text", "portrait", "land"]:
		if not ch.has(k):
			f.append("character view missing %s" % k)
	# appoint Bertram as Marshal; Aldric is displaced
	var r: Dictionary = Game.king_action(&"appoint", "bertram_vane", "marshal")
	if not bool(r["ok"]) or String(Game.get_council()["marshal"]) != "bertram_vane":
		f.append("appoint failed: %s" % str(r))
	if String(Game.get_character("aldric_thorne")["seat"]) != "":
		f.append("displaced marshal should lose seat")
	r = Game.king_action(&"retire", "bertram_vane")
	if not bool(r["ok"]) or String(Game.get_council()["marshal"]) != "":
		f.append("retire failed")
	if bool(Game.king_action(&"appoint", "ruler", "coin")["ok"]):
		f.append("ruler cannot be appointed")
	# grant title
	r = Game.king_action(&"grant_title", "humphrey_dunmore", "Lord Protector")
	if not bool(r["ok"]) or String(Game.get_character("humphrey_dunmore")["title"]) != "Lord Protector":
		f.append("grant_title failed")
	# exile
	r = Game.king_action(&"exile", "wulfric_greaves")
	if not bool(r["ok"]) or String(Game.get_character("wulfric_greaves")["status"]) == "free" and String(Game.get_character("wulfric_greaves")["side"]) == "player":
		f.append("exile failed")
	# imprison needs a dungeon
	if bool(Game.king_action(&"imprison", "cedric_mallory")["ok"]):
		f.append("imprison without dungeon allowed")
	# grant_land needs an absorbed province
	if _has_action("godfrey_wexley", &"grant_land"):
		f.append("grant_land offered without land")
	var sim: SimCampaign = Game.sim()
	sim.prov("greywood")["owner"] = "player"
	sim.prov("greywood")["absorbed"] = true
	var amb: float = float(Game.get_character("godfrey_wexley")["ambition"])
	r = Game.king_action(&"grant_land", "godfrey_wexley", "greywood")
	if not bool(r["ok"]) or String(Game.get_province("greywood")["warden"]) != "godfrey_wexley":
		f.append("grant_land failed: %s" % str(r))
	if float(Game.get_character("godfrey_wexley")["ambition"]) <= amb:
		f.append("land should raise ambition")

func _test_execution_reactions() -> void:
	_start()
	var nobles0: float = float(Game.get_factions()["nobles"]["approval"])
	# Unjust: a loyal man with no known secret.
	var sim: SimCampaign = Game.sim()
	sim.ch("godfrey_wexley")["secret_known"] = false
	var r: Dictionary = Game.king_action(&"execute", "godfrey_wexley")
	if not bool(r["ok"]) or String(Game.get_character("godfrey_wexley")["status"]) != "dead":
		f.append("execute failed")
	var unjust_drop: float = nobles0 - float(Game.get_factions()["nobles"]["approval"])
	if (r["reactions"] as Array).is_empty() or unjust_drop < 10.0:
		f.append("unjust execution should anger nobles strongly (%f)" % unjust_drop)
	_start()
	sim = Game.sim()
	var ch: Dictionary = sim.ch("cedric_mallory")
	ch["secret_id"] = "rival_gold"
	ch["secret_known"] = true
	nobles0 = float(Game.get_factions()["nobles"]["approval"])
	r = Game.king_action(&"execute", "cedric_mallory")
	var just_drop: float = nobles0 - float(Game.get_factions()["nobles"]["approval"])
	if just_drop >= unjust_drop or just_drop > 5.0:
		f.append("just execution should be mild (%f vs %f)" % [just_drop, unjust_drop])
	if bool(Game.king_action(&"execute", "ruler")["ok"]):
		f.append("cannot execute yourself")

func _test_dungeon() -> void:
	_start()
	Game.place_building("dungeon", Vector3(12, 0, 12), 0.0)
	var r: Dictionary = Game.king_action(&"imprison", "rowena_beauclerc")
	if not bool(r["ok"]) or String(Game.get_character("rowena_beauclerc")["status"]) != "dungeon":
		f.append("imprison failed: %s" % str(r))
	if Game.get_characters("dungeon").size() != 1:
		f.append("dungeon filter wrong")
	var gold: float = Game.get_resource(&"gold")
	r = Game.king_action(&"ransom", "rowena_beauclerc")
	if not bool(r["ok"]) or Game.get_resource(&"gold") <= gold:
		f.append("ransom should pay gold")
	if String(Game.get_character("rowena_beauclerc")["status"]) != "free":
		f.append("ransomed prisoner should be free")
	Game.king_action(&"imprison", "humphrey_dunmore")
	r = Game.king_action(&"pardon", "humphrey_dunmore")
	if not bool(r["ok"]) or String(Game.get_character("humphrey_dunmore")["status"]) != "free":
		f.append("pardon failed")
	# Spymaster eventually uncovers the planted traitor over two years.
	var uncovered: Array[String] = []
	var cb: Callable = func(cid: String, _t: String) -> void: uncovered.append(cid)
	EventBus.plot_uncovered.connect(cb)
	Game.sim().ch("maud_ashcombe")["skill"] = 1.0
	Game.sim().ch("maud_ashcombe")["loyalty"] = 100.0
	for i: int in 24:
		Game.advance_days(30)
		if Game.is_game_over():
			break
	EventBus.plot_uncovered.disconnect(cb)
	var known: int = 0
	for c: Dictionary in Game.get_characters("all"):
		if bool(c["secret_known"]):
			known += 1
	if known == 0:
		f.append("a skilled spymaster should uncover something in two years")

func _test_petitions() -> void:
	_start()
	var arrived: Array[String] = []
	var cb: Callable = func(pid: String) -> void: arrived.append(pid)
	EventBus.petition_arrived.connect(cb)
	Game.advance_days(20)
	EventBus.petition_arrived.disconnect(cb)
	if not Game.has_pending_petition() or arrived.is_empty():
		f.append("a petition should arrive within 20 days")
		return
	var p: Dictionary = Game.get_pending_petition()
	if (p["lines"] as Array).size() > 3 or (p["choices"] as Array).size() < 2:
		f.append("petition shape wrong")
	for l: Variant in p["lines"]:
		if String(l).length() > 95:
			f.append("petition line too long: %s" % l)
	var r: Dictionary = Game.resolve_petition(String(p["id"]), 0)
	if String(r.get("message", "")) == "" or Game.has_pending_petition():
		f.append("petition resolution failed")
	# Major petitions autosave before resolving.
	var sim: SimCampaign = Game.sim()
	(sim.s["petition"] as Dictionary)["pending"] = "envoy_in_black"
	SaveSystem.delete_slot("auto")
	var agg: float = float(Game.get_rival()["aggression"])
	Game.resolve_petition("envoy_in_black", 2)
	if SaveSystem.read_slot("auto").is_empty():
		f.append("major petition should autosave first")
	if float(Game.get_rival()["aggression"]) <= agg:
		f.append("beheading the envoy should anger the rival")
	var all: Array[Dictionary] = Data.table("petitions")
	var majors: int = 0
	for d: Dictionary in all:
		if bool(d.get("major", false)):
			majors += 1
		for ch: Variant in d["choices"]:
			for l: Variant in (ch as Dictionary).get("result", []):
				if String(l).length() > 95:
					f.append("result line too long in %s" % d["id"])
	if all.size() < 6 or majors < 1:
		f.append("need >= 6 petitions and a major one")
