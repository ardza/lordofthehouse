extends Node
## Versioned JSON saves in user://saves/. Slots "slot_1".."slot_3" + "auto".
##
##   SaveSystem.save_to(slot) -> bool
##   SaveSystem.load_from(slot) -> bool   (restores Game + RealmClock, then goto realm)
##   SaveSystem.autosave(reason)          (before battles & major Throne Room decisions)
##   SaveSystem.list_slots() -> [{slot, exists, label, house_name, date_text, saved_at}]
##   SaveSystem.delete_slot(slot)
##
## File: {"version", "saved_at" (unix), "label", "house_name", "date_text",
##        "game": Game.to_save_dict(), "clock": RealmClock.to_dict()}

const SAVE_VERSION: int = 1
const SLOTS: Array[String] = ["auto", "slot_1", "slot_2", "slot_3"]

## Directory for save files. Tests point this elsewhere and restore it.
var save_dir: String = "user://saves"
## Label of the last autosave reason (for the HUD / load screen).
var last_autosave_reason: String = ""

func _path(slot: String) -> String:
	return save_dir.path_join(slot + ".json")

func save_to(slot: String) -> bool:
	return _write(slot, "Saved by hand" if slot != "auto" else "Autosave")

func _write(slot: String, label: String) -> bool:
	if slot.strip_edges() == "" or slot.contains("/") or slot.contains(".."):
		return false
	if not Game.has_campaign():
		return false
	DirAccess.make_dir_recursive_absolute(save_dir)
	var data: Dictionary = {
		"version": SAVE_VERSION,
		"saved_at": int(Time.get_unix_time_from_system()),
		"label": label,
		"house_name": String(Game.get_player_house().get("name", "")),
		"date_text": Game.get_date_text(),
		"game": Game.to_save_dict(),
		"clock": RealmClock.to_dict(),
	}
	var tmp: String = _path(slot) + ".tmp"
	var f: FileAccess = FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		push_warning("SaveSystem: cannot write %s" % tmp)
		return false
	f.store_string(JSON.stringify(data, "", true, true))
	f.close()
	# Write-then-rename so a crash mid-save never corrupts the old file.
	if FileAccess.file_exists(_path(slot)):
		DirAccess.remove_absolute(_path(slot))
	return DirAccess.rename_absolute(tmp, _path(slot)) == OK

## Reads and migrates a save file. Returns {} if missing or unreadable.
func read_slot(slot: String) -> Dictionary:
	if not FileAccess.file_exists(_path(slot)):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(_path(slot)))
	if not (parsed is Dictionary):
		push_warning("SaveSystem: corrupt save %s" % slot)
		return {}
	return _migrate(parsed)

## Version migration hook. Each step upgrades one version.
func _migrate(d: Dictionary) -> Dictionary:
	var v: int = int(d.get("version", 1))
	while v < SAVE_VERSION:
		match v:
			_:
				pass   # future: upgrade v -> v+1 here
		v += 1
	d["version"] = SAVE_VERSION
	return d

## Restores Game + RealmClock from a slot without changing scenes.
func restore(slot: String) -> bool:
	var d: Dictionary = read_slot(slot)
	if d.is_empty() or not (d.get("game", null) is Dictionary) or (d["game"] as Dictionary).is_empty():
		return false
	Game.from_save_dict(d["game"])
	RealmClock.from_dict(d.get("clock", {}))
	EventBus.campaign_loaded.emit()
	EventBus.resources_changed.emit()
	EventBus.council_changed.emit()
	EventBus.factions_changed.emit()
	return true

func load_from(slot: String) -> bool:
	if not restore(slot):
		return false
	SceneRouter.goto(&"realm")
	return true

func autosave(reason: String) -> void:
	last_autosave_reason = reason
	_write("auto", reason)

func list_slots() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for slot: String in SLOTS:
		var info: Dictionary = {"slot": slot, "exists": false, "label": "", "house_name": "", "date_text": "", "saved_at": 0}
		if FileAccess.file_exists(_path(slot)):
			var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(_path(slot)))
			if parsed is Dictionary:
				var d: Dictionary = parsed
				info["exists"] = true
				info["label"] = String(d.get("label", ""))
				info["house_name"] = String(d.get("house_name", ""))
				info["date_text"] = String(d.get("date_text", ""))
				info["saved_at"] = int(d.get("saved_at", 0))
		out.append(info)
	return out

func delete_slot(slot: String) -> void:
	if FileAccess.file_exists(_path(slot)):
		DirAccess.remove_absolute(_path(slot))

func has_any_save() -> bool:
	for slot: String in SLOTS:
		if FileAccess.file_exists(_path(slot)):
			return true
	return false
