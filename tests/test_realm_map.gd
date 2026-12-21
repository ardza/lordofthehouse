extends RefCounted
## Realm map: D-pad cycling selects every seat, parking (remove/add child)
## keeps camera + selection, the speed widget mirrors RealmClock, ownership
## changes recolour banners, the rival army token marches.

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
	realm.queue_free()
	await tree.process_frame
	RealmClock.reset()
	return f
