extends Node
## Opens full-screen / modal UI overlays on top of any scene and restores
## controller focus when they close.
##
##   Overlays.open(&"council")          # Royal Council + King's Actions
##   Overlays.open(&"throne_room")      # pending petition
##   Overlays.open(&"edicts")
##   Overlays.open(&"province", {"province_id": "iron_highlands"})
##   Overlays.open(&"pause")            # resume / save / load / settings / quit
##   Overlays.open(&"settings")
##   Overlays.open(&"save_load", {"mode": "save"|"load"})
##   Overlays.open(&"game_over", {"reason":..., "text":...})
##   Overlays.toast(text, kind)          # short non-blocking notification
##   Overlays.hint(hint_id)              # tutorial popup if not seen
##
## STUB: replaced by the UI agent. Signatures are final.

signal overlay_closed(key: StringName)

func open(key: StringName, args: Dictionary = {}) -> Control:
	return null

func close_top() -> void:
	pass

func close_all() -> void:
	pass

func is_open(key: StringName = &"") -> bool:
	return false

func toast(text: String, kind: StringName = &"info") -> void:
	pass

func hint(hint_id: String) -> void:
	pass
