extends SceneTree
## Prints the README controls tables from ControlsGlossary (live InputMap).
##   godot --headless --path . -s res://ui/dev/controls_markdown.gd

func _initialize() -> void:
	await process_frame
	print(ControlsGlossary.markdown())
	quit()
