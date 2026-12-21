extends Node
## Music, ambience, UI sounds and positional battle SFX.
##
##   AudioDirector.play_music(&"menu" | &"realm" | &"city" | &"court" | &"battle" | &"victory" | &"defeat")
##   AudioDirector.set_ambience(&"none" | &"wind" | &"town" | &"tavern" | &"battle" | &"rain")
##   AudioDirector.ui(&"move" | &"confirm" | &"back" | &"snap" | &"decree" | &"error" | &"page")
##   AudioDirector.sfx(&"horn" | &"clash" | &"volley" | &"arrow_hit" | &"march" | &"death" | &"rout" | &"cheer" | &"build", pos: Vector3, parent: Node3D)
##        -> plays an AudioStreamPlayer3D at pos under parent (directional for headphones)
##   AudioDirector.sfx_2d(id)   # non-positional variant
##
## STUB: replaced by the Assets & Audio agent. Signatures are final.

func play_music(track: StringName) -> void:
	pass

func set_ambience(id: StringName) -> void:
	pass

func ui(id: StringName) -> void:
	pass

func sfx(id: StringName, pos: Vector3, parent: Node3D, volume_db: float = 0.0) -> void:
	pass

func sfx_2d(id: StringName, volume_db: float = 0.0) -> void:
	pass
