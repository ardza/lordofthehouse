extends RefCounted
## Every id AudioDirector knows resolves to a loadable stream of the right kind:
## music/ambience loop as Ogg Vorbis, UI/SFX are WAV; clash has variants; the
## audio folder stays inside its size budget.

const BUDGET_BYTES: int = 60 * 1024 * 1024

func run(_tree: SceneTree) -> Array[String]:
	var f: Array[String] = []
	var paths: Dictionary = AudioDirector.all_paths()
	for id: String in ["music:menu", "music:realm", "music:city", "music:court", "music:battle",
			"music:victory", "music:defeat", "ambience:wind", "ambience:town", "ambience:tavern",
			"ambience:battle", "ambience:rain", "ui:move", "ui:confirm", "ui:back", "ui:snap",
			"ui:decree", "ui:error", "ui:page", "sfx:horn", "sfx:clash", "sfx:volley", "sfx:arrow_hit",
			"sfx:march", "sfx:death", "sfx:rout", "sfx:cheer", "sfx:build"]:
		if not paths.has(id):
			f.append("missing audio id " + id)
	if (paths.get("sfx:clash", []) as Array).size() < 3:
		f.append("clash needs several variants")
	var total: int = 0
	for id: String in paths:
		for p: Variant in paths[id] as Array:
			var path: String = String(p)
			if not ResourceLoader.exists(path):
				f.append("%s: file missing %s" % [id, path])
				continue
			var s: AudioStream = load(path) as AudioStream
			if s == null:
				f.append("%s: not an AudioStream %s" % [id, path])
				continue
			var long_form: bool = id.begins_with("music:") or id.begins_with("ambience:")
			if long_form and not (s is AudioStreamOggVorbis):
				f.append("%s should be .ogg (%s)" % [id, path])
			if not long_form and not (s is AudioStreamWAV):
				f.append("%s should be .wav (%s)" % [id, path])
			if s.get_length() <= 0.01:
				f.append("%s: empty stream %s" % [id, path])
			var fa: FileAccess = FileAccess.open(path, FileAccess.READ)
			if fa != null:
				total += fa.get_length()
	if total > BUDGET_BYTES:
		f.append("audio over budget: %d bytes" % total)
	return f
