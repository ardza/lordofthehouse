class_name SimDefs
extends RefCounted
## Read-only static game data loaded from res://data/*.json.
## List files are {"items": [{"id": ...}, ...]}; doc files are plain objects.

var _docs: Dictionary = {}      # file name (no ext) -> Dictionary
var _index: Dictionary = {}     # file name -> {id -> Dictionary}

static func load_dir(dir_path: String = "res://data") -> SimDefs:
	var defs: SimDefs = SimDefs.new()
	var d: DirAccess = DirAccess.open(dir_path)
	if d == null:
		push_warning("SimDefs: cannot open %s" % dir_path)
		return defs
	for f: String in d.get_files():
		if f.ends_with(".json"):
			defs._load_file(dir_path.path_join(f))
	return defs

func _load_file(path: String) -> void:
	var txt: String = FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(txt)
	if not (parsed is Dictionary):
		push_warning("SimDefs: bad JSON in %s" % path)
		return
	var key: String = path.get_file().get_basename()
	var doc: Dictionary = parsed
	_docs[key] = doc
	var idx: Dictionary = {}
	var items: Variant = doc.get("items", null)
	if items is Array:
		for it: Variant in items:
			if it is Dictionary and (it as Dictionary).has("id"):
				idx[String((it as Dictionary)["id"])] = it
	_index[key] = idx

func table(table_name: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var doc: Dictionary = _docs.get(table_name, {})
	var items: Variant = doc.get("items", [])
	if items is Array:
		for it: Variant in items:
			if it is Dictionary:
				out.append((it as Dictionary).duplicate(true))
	return out

## Read-only reference (not copied). Sim code must never mutate it.
func ref(table_name: String, id: String) -> Dictionary:
	var idx: Dictionary = _index.get(table_name, {})
	return idx.get(id, {})

func get_def(table_name: String, id: String) -> Dictionary:
	return ref(table_name, id).duplicate(true)

func ids(table_name: String) -> Array[String]:
	var out: Array[String] = []
	var doc: Dictionary = _docs.get(table_name, {})
	var items: Variant = doc.get("items", [])
	if items is Array:
		for it: Variant in items:
			if it is Dictionary and (it as Dictionary).has("id"):
				out.append(String((it as Dictionary)["id"]))
	return out

func doc_ref(file_name: String) -> Dictionary:
	return _docs.get(file_name, {})

func doc(file_name: String) -> Dictionary:
	return doc_ref(file_name).duplicate(true)
