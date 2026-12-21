extends Node
## Versioned JSON saves in user://saves/. Slots "slot_1".."slot_3" + "auto".
##
##   SaveSystem.save_to(slot) -> bool
##   SaveSystem.load_from(slot) -> bool   (restores Game + RealmClock, then goto realm)
##   SaveSystem.autosave(reason)          (before battles & major Throne Room decisions)
##   SaveSystem.list_slots() -> [{slot, exists, label, house_name, date_text, saved_at}]
##   SaveSystem.delete_slot(slot)
##
## STUB: replaced by the Simulation agent. Signatures are final.

const SAVE_VERSION: int = 1
const SLOTS: Array[String] = ["auto", "slot_1", "slot_2", "slot_3"]

func save_to(slot: String) -> bool:
	return false

func load_from(slot: String) -> bool:
	return false

func autosave(reason: String) -> void:
	pass

func list_slots() -> Array[Dictionary]:
	return []

func delete_slot(slot: String) -> void:
	pass

func has_any_save() -> bool:
	return false
