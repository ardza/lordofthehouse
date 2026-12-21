extends Node
## DEV ONLY: sample SaveSystem for screenshots.
const SAVE_VERSION: int = 1
const SLOTS: Array[String] = ["auto", "slot_1", "slot_2", "slot_3"]
func save_to(_slot: String) -> bool:
	return true
func load_from(_slot: String) -> bool:
	return false
func autosave(_reason: String) -> void:
	pass
func list_slots() -> Array[Dictionary]:
	return [
		{"slot": "auto", "exists": true, "label": "Before battle: Greyford Crossing", "house_name": "Varn", "date_text": "Summer, Year 2 — Day 4", "saved_at": 1797850800},
		{"slot": "slot_1", "exists": true, "label": "", "house_name": "Varn", "date_text": "Spring, Year 2 — Day 27", "saved_at": 1797760000},
		{"slot": "slot_2", "exists": false},
		{"slot": "slot_3", "exists": false},
	]
func delete_slot(_slot: String) -> void:
	pass
func has_any_save() -> bool:
	return true
