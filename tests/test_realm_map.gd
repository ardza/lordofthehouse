extends RefCounted
## Realm map: D-pad cycling selects every seat, parking (remove/add child)
## keeps camera + selection, the speed widget mirrors RealmClock, ownership
## changes recolour banners, the rival army token marches. V2: Divide Lands
## enforces crown land + contiguity, roads ease in (never pop), hosts march.

func _press(node: Node, action: StringName) -> void:
	var ev: InputEventAction = InputEventAction.new()
	ev.action = action
	ev.pressed = true
	node.call("_unhandled_input", ev)

func run(tree: SceneTree) -> Array[String]:
	var f: Array[String] = []
	RealmClock.reset()
	var ps: PackedScene = load("res://scenes/realm/realm_map.tscn")
	var realm: Node3D = ps.instantiate() as Node3D
	tree.root.add_child(realm)
	for i: int in 3:
		await tree.process_frame
	var order: Array[String] = realm.get("cycle_order")
	var expected: int = 2 + (Game.get_provinces().size() if Game.has_campaign() else RealmDevFixture.provinces().size())
	if order.size() != expected:
		f.append("expected %d selectable seats, got %d" % [expected, order.size()])
	for id: String in ["capital", "rival_capital", "iron_highlands", "horse_plains", "saltmere_coast", "greywood"]:
		if not order.has(id):
			f.append("seat missing from cycle: " + id)
	# D-pad right visits every seat exactly once per lap.
	var seen: Dictionary = {}
	for i: int in order.size():
		_press(realm, &"dpad_right")
		seen[String(realm.get("selected_key"))] = true
		var hud: RealmHUD = realm.get("hud")
		if not hud.card.visible or hud.card_name.text == "":
			f.append("info card not shown for " + String(realm.get("selected_key")))
	if seen.size() != order.size():
		f.append("D-pad cycle visited %d of %d seats" % [seen.size(), order.size()])
	_press(realm, &"dpad_left")
	_press(realm, &"dpad_right")
	# Select a province, let the camera glide, then park / unpark.
	realm.call("select", "greywood")
	realm.set("zoom", 22.0)
	realm.set("yaw", 12.0)
	for i: int in 20:
		await tree.process_frame
	var seat_pos: Vector3 = realm.call("_seat_pos", "greywood")
	var d_before: float = (realm.get("focus") as Vector3).distance_to(seat_pos)
	var cam: Camera3D = realm.get("camera")
	tree.root.remove_child(realm)
	await tree.process_frame
	if realm.is_inside_tree():
		f.append("realm should be out of the tree while parked")
	RealmClock.set_speed(2)   # changes while parked must show on return
	tree.root.add_child(realm)
	for i: int in 3:
		await tree.process_frame
	if String(realm.get("selected_key")) != "greywood":
		f.append("selection lost across park/unpark")
	if float(realm.get("zoom")) != 22.0 or float(realm.get("yaw")) != 12.0:
		f.append("camera zoom/yaw lost across park/unpark")
	if (realm.get("focus") as Vector3).distance_to(seat_pos) > d_before + 0.5:
		f.append("camera focus jumped away across park/unpark")
	if not cam.current:
		f.append("realm camera not current after unpark")
	if realm.call("speed_widget_index") != 2:
		f.append("speed widget should show 2x after unpark, shows index %d" % int(realm.call("speed_widget_index")))
	# Speed widget follows RealmClock via the input code paths.
	_press(realm, &"map")          # 2x -> 4x
	if RealmClock.chosen_speed() != 4 or realm.call("speed_widget_index") != 3:
		f.append("Create should cycle to 4x and widget show it")
	_press(realm, &"stick_r3")     # quick pause
	if RealmClock.chosen_speed() != 0 or realm.call("speed_widget_index") != 0:
		f.append("R3 should pause and widget show Paused")
	_press(realm, &"stick_r3")
	if RealmClock.chosen_speed() != 4:
		f.append("R3 again should restore 4x, got %d" % RealmClock.chosen_speed())
	RealmClock.suspend()
	if realm.call("speed_widget_index") != 3:
		f.append("widget must show chosen speed (4x) while suspended")
	RealmClock.resume()
	# Ownership change animates the banner to the new owner's colours.
	var seats: Array[Dictionary] = realm.get("seats")
	for s: Dictionary in seats:
		if s["key"] == "horse_plains":
			realm.call("_apply_owner", s, "player")
	var pc: Color = (Game.get_house_colors("player") if Game.has_campaign() else RealmDevFixture.house_colors("player"))["primary"]
	if not (realm.call("banner_color", "horse_plains") as Color).is_equal_approx(pc):
		f.append("banner did not switch to the player's colours")
	# Rival raises troops -> army token marches out of Blackmere.
	var fx: RealmFx = realm.get("fx")
	realm.call("march_rival_army")
	if fx.army_count() != 1:
		f.append("expected a marching army token")
	await _fief_editor(realm, tree, f)
	_roads_ease(realm, f)
	await _march(realm, tree, f)
	realm.queue_free()
	await tree.process_frame
	RealmClock.reset()
	return f

func _fief_editor(realm: Node3D, tree: SceneTree, f: Array[String]) -> void:
	var terrain: RealmTerrain = realm.get("terrain")
	realm.call("select", "capital")
	_press(realm, &"action_square")
	if int(realm.get("mode")) != 1:
		f.append("Square on the capital should open Divide Lands")
		return
	var hud: RealmHUD = realm.get("hud")
	if not hud.mode_banner.visible or not hud.footer_texts.has("Grant Lordship"):
		f.append("Divide Lands needs its banner and footer prompts")
	# Find two adjacent free crown parcels and one non-adjacent one.
	var free: Array[int] = []
	for i: int in terrain.parcels.size():
		var p: Dictionary = terrain.parcels[i]
		if String(p["province_id"]) == "capital" and not bool(p.get("seat", false)) and String(p.get("fief_id", "")) == "":
			free.append(i)
	var a: int = -1
	var b: int = -1
	for i: int in free:
		for n: int in terrain.parcel_adj[i]:
			if free.has(n):
				a = i
				b = n
				break
		if a >= 0:
			break
	if a < 0:
		f.append("no adjacent free crown parcels to test the editor with")
		_press(realm, &"back")
		return
	if not bool(realm.call("toggle_parcel", a)) or not bool(realm.call("toggle_parcel", b)):
		f.append("adjacent crown parcels should join the draft")
	# A parcel of a foreign province must be refused.
	var foreign: int = -1
	for i: int in terrain.parcels.size():
		if String(terrain.parcels[i]["province_id"]) == "rival_capital":
			foreign = i
			break
	if foreign >= 0 and bool(realm.call("toggle_parcel", foreign)):
		f.append("foreign land must not be grantable")
	# A parcel not touching the draft must be refused (contiguity).
	for i: int in free:
		if i == a or i == b or terrain.parcel_adj[a].has(i) or terrain.parcel_adj[b].has(i):
			continue
		if bool(realm.call("toggle_parcel", i)):
			f.append("non-contiguous parcel accepted")
		break
	var draft: Array[int] = realm.get("draft")
	if draft.size() != 2:
		f.append("draft should hold 2 parcels, has %d" % draft.size())
	var before: int = (realm.get("castles") as Dictionary).size()
	var id: String = realm.call("grant_lordship")
	if id == "":
		f.append("grant_lordship failed")
	await tree.process_frame
	Overlays.close_all()
	var fl: Array[Dictionary] = (realm.get("fiefs") as RealmFiefs).fiefs()
	var found: bool = false
	for fd: Dictionary in fl:
		if String(fd["id"]) == id:
			found = (fd["parcel_ids"] as Array).size() == 2
	if not found:
		f.append("granted fief not stored with its parcels")
	if (realm.get("castles") as Dictionary).size() != before:
		f.append("an ungranted fief (no lord yet) should not raise a castle")
	_press(realm, &"back")
	if int(realm.get("mode")) != 0:
		f.append("Circle should leave Divide Lands")

func _roads_ease(realm: Node3D, f: Array[String]) -> void:
	var terrain: RealmTerrain = realm.get("terrain")
	var road: Array[Dictionary] = [{"key": "test|road", "a_pos": Vector2(30, 60), "b_pos": Vector2(52, 62), "level": 2, "wear": 50.0}]
	terrain.set_roads(road)
	if terrain.road_level("test|road") > 0.01:
		f.append("a new road must fade in, not pop")
	terrain.update_roads(0.5)
	var l1: float = terrain.road_level("test|road")
	if l1 <= 0.0 or l1 > 0.5:
		f.append("road should ease in gradually (got %.2f)" % l1)
	road[0]["level"] = 3
	terrain.settle_roads()
	terrain.set_roads(road)
	var before: float = terrain.road_level("test|road")
	terrain.update_roads(0.1)
	if terrain.road_level("test|road") - before > 0.1:
		f.append("road level jumped instead of easing")

func _march(realm: Node3D, tree: SceneTree, f: Array[String]) -> void:
	if Game.has_campaign():
		return
	var fx: RealmFx = realm.get("fx")
	if fx.host_count() < 1:
		f.append("hosts should be on the map")
	if fx.token_count() < 1:
		f.append("travelers should be on the map")
	realm.call("enter_march", "host_royal")
	if int(realm.get("mode")) != 2:
		f.append("enter_march should switch to March mode")
		return
	var dest: Vector3 = realm.call("_seat_pos", "horse_plains")
	realm.set("focus", dest)
	realm.call("_update_march_preview")
	if not fx.preview_visible() or int(realm.get("march_eta")) < 1:
		f.append("march preview should show a route and ETA")
	if not bool(realm.call("confirm_march")):
		f.append("confirm_march failed")
	var a: Dictionary = realm.call("_army", "host_royal")
	if String(a.get("state", "")) != "marching" or String(a.get("dest", "")) != "horse_plains":
		f.append("host should be marching to horse_plains")
	var eta: int = int(a.get("eta_days", 0))
	if eta < 2 or eta > 6:
		f.append("capital -> Horse Plains should take 2-6 days, got %d" % eta)
	await tree.process_frame
