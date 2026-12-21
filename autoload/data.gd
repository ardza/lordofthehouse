extends Node
## Loads all static game data from res://data/*.json once at startup.
##
##   Data.table("buildings") -> Array[Dictionary]   (file's top-level "items" array)
##   Data.get_def("buildings", "farm") -> Dictionary
##   Data.doc("names") -> Dictionary                (whole file, for non-list data)
##
## STUB: replaced by the Simulation agent. Signatures are final.

func table(table_name: String) -> Array[Dictionary]:
	return []

func get_def(table_name: String, id: String) -> Dictionary:
	return {}

func doc(file_name: String) -> Dictionary:
	return {}
