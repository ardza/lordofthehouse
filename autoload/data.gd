extends Node
## Loads all static game data from res://data/*.json once at startup.
##
##   Data.table("buildings") -> Array[Dictionary]   (file's top-level "items" array)
##   Data.get_def("buildings", "farm") -> Dictionary
##   Data.doc("names") -> Dictionary                (whole file, for non-list data)
##
## Returned values are deep copies; mutate freely. Implemented on SimDefs.

var defs: SimDefs = null

func _ready() -> void:
	_ensure()

func _ensure() -> void:
	if defs == null:
		defs = SimDefs.load_dir("res://data")

func table(table_name: String) -> Array[Dictionary]:
	_ensure()
	return defs.table(table_name)

func get_def(table_name: String, id: String) -> Dictionary:
	_ensure()
	return defs.get_def(table_name, id)

func doc(file_name: String) -> Dictionary:
	_ensure()
	return defs.doc(file_name)
