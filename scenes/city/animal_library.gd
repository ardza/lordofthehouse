class_name AnimalLibrary
extends RefCounted
## The one place that knows where the farm animals live and how each model is
## built (CC0, see CREDITS.md). Moving the files is a one-line change to DIR.
##   scale    model units -> metres
##   yaw      added to the facing so the model looks along +Z (our facing 0)
##   idle     looping grazing / standing clips (one picked per animal)
##   walk     looping walk clip, "" = none (the animal hops instead)
##   hop      one-shot clip played now and then, "" = none
##   speed    walking pace, m/s

const DIR: String = "res://assets/animals/"

const SPECS: Dictionary = {
	&"cow": {"file": "Cow.fbx", "scale": 0.26, "yaw": 0.0,
		"idle": ["Armature|Idle"], "walk": "Armature|WalkSlow", "hop": "", "speed": 0.45},
	&"pig": {"file": "Pig.fbx", "scale": 0.20, "yaw": 0.0,
		"idle": ["Armature|Idle"], "walk": "", "hop": "Armature|Jump", "speed": 0.0},
	&"sheep": {"file": "Sheep.fbx", "scale": 0.235, "yaw": 0.0,
		"idle": ["Armature|Idle"], "walk": "", "hop": "Armature|Jump", "speed": 0.0},
	&"chicken": {"file": "chicken.glb", "scale": 0.036, "yaw": 0.0,
		"idle": ["Idle1", "Idle2", "Eating", "Pecking1"], "walk": "Walk", "hop": "", "speed": 0.35},
	&"goose": {"file": "goose.glb", "scale": 0.30, "yaw": -PI * 0.5,
		"idle": ["Peck"], "walk": "Waddle", "hop": "", "speed": 0.45},
	&"dog": {"file": "dog.glb", "scale": 0.175, "yaw": -PI * 0.5,
		"idle": ["Idle"], "walk": "Walking", "hop": "", "speed": 1.35},
}

static var _scenes: Dictionary = {}

static func spec(kind: StringName) -> Dictionary:
	return SPECS.get(kind, {}) as Dictionary

static func path(kind: StringName) -> String:
	return DIR + String(spec(kind).get("file", ""))

## A fresh instance of the animal's scene (scaled), or null.
static func instance(kind: StringName) -> Node3D:
	var p: String = path(kind)
	var ps: PackedScene = _scenes.get(p) as PackedScene
	if ps == null:
		if not ResourceLoader.exists(p):
			return null
		ps = load(p) as PackedScene
		_scenes[p] = ps
	var n: Node3D = ps.instantiate() as Node3D
	n.scale = Vector3.ONE * float(spec(kind).get("scale", 1.0))
	return n
