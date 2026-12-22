extends Node
## Owns top-level scene changes and the Realm <-> City/Battle transitions.
##
##   SceneRouter.goto(&"main_menu" | &"campaign_start" | &"realm")
##   SceneRouter.enter_city()            # suspends realm clock
##   SceneRouter.exit_city()             # restores exact prior speed
##   SceneRouter.start_battle(setup)     # autosaves, suspends clock
##   SceneRouter.finish_battle(result)   # applies result, restores clock
##
## The Realm scene is kept alive (removed from tree, not freed) while the
## player is in the City or a Battle, so camera position and selection
## survive the round trip.

const SCENES: Dictionary = {
	&"main_menu": "res://scenes/main_menu/main_menu.tscn",
	&"campaign_start": "res://scenes/campaign_start/campaign_start.tscn",
	&"realm": "res://scenes/realm/realm_map.tscn",
	&"city": "res://scenes/city/city.tscn",
	&"battle": "res://scenes/battle/battle.tscn",
}

## Setup dictionary for the battle being entered (see docs/ARCHITECTURE.md).
var battle_setup: Dictionary = {}
## Where to go back to after a battle (&"realm" or &"city").
var _battle_return: StringName = &"realm"

var _parked_realm: Node = null
var _current_key: StringName = &""

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	EventBus.battle_requested.connect(start_battle)
	EventBus.battle_finished.connect(finish_battle)

func current_key() -> StringName:
	return _current_key

func goto(key: StringName) -> void:
	assert(SCENES.has(key), "Unknown scene key %s" % key)
	get_tree().paused = false
	Overlays.close_all()
	if key != &"realm" and _parked_realm != null and key in [&"main_menu", &"campaign_start"]:
		_parked_realm.queue_free()
		_parked_realm = null
	if key == &"realm" and _parked_realm != null:
		_swap_to_node(_parked_realm)
		_parked_realm = null
	else:
		var ps: PackedScene = load(SCENES[key])
		_swap_to_node(ps.instantiate())
	_current_key = key
	RealmClock.running = key == &"realm"
	EventBus.scene_changed.emit(key)

func enter_city() -> void:
	Trace.mark("router: enter_city")
	RealmClock.suspend()
	_park_realm()
	_load_into(&"city")

func exit_city() -> void:
	goto(&"realm")
	RealmClock.resume()

func start_battle(setup: Dictionary) -> void:
	battle_setup = setup
	SaveSystem.autosave("Before battle: %s" % String(setup.get("location_name", "the field")))
	_battle_return = _current_key if _current_key == &"city" else &"realm"
	RealmClock.suspend()
	if _current_key == &"realm":
		_park_realm()
	_load_into(&"battle")

func finish_battle(result: Dictionary) -> void:
	Game.apply_battle_result(result)
	battle_setup = {}
	if Game.is_game_over():
		RealmClock.reset()
		return
	if _battle_return == &"city":
		_load_into(&"city")
	else:
		goto(&"realm")
	RealmClock.resume()

func _park_realm() -> void:
	var cur: Node = get_tree().current_scene
	if cur == null or _current_key != &"realm":
		return
	get_tree().root.remove_child(cur)
	get_tree().current_scene = null
	_parked_realm = cur

func _load_into(key: StringName) -> void:
	get_tree().paused = false
	Overlays.close_all()
	var ps: PackedScene = load(SCENES[key])
	_swap_to_node(ps.instantiate())
	_current_key = key
	RealmClock.running = false
	EventBus.scene_changed.emit(key)

func _swap_to_node(node: Node) -> void:
	var tree: SceneTree = get_tree()
	var old: Node = tree.current_scene
	if old != null and old != node:
		old.queue_free()
	if node.get_parent() == null:
		tree.root.add_child(node)
	tree.current_scene = node
