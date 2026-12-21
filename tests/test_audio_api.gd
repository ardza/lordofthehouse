extends RefCounted
## Every AudioDirector entry point runs headless without errors: music and
## ambience crossfades (including "none"), UI pool and move rate limit,
## positional SFX under a 3D parent, the 2D fallback and freed parents.

func run(tree: SceneTree) -> Array[String]:
	var f: Array[String] = []
	if AudioDirector.process_mode != Node.PROCESS_MODE_ALWAYS:
		f.append("AudioDirector must run while paused (PROCESS_MODE_ALWAYS)")
	for m: StringName in [&"menu", &"realm", &"city", &"court", &"battle", &"victory", &"defeat"]:
		AudioDirector.play_music(m)
		if AudioDirector.current_music() != m:
			f.append("music did not switch to " + String(m))
	AudioDirector.play_music(&"menu")
	AudioDirector.play_music(&"menu")   # same track again: no restart
	AudioDirector.play_music(&"none")
	for a: StringName in [&"wind", &"town", &"tavern", &"battle", &"rain", &"none"]:
		AudioDirector.set_ambience(a)
		if AudioDirector.current_ambience() != a:
			f.append("ambience did not switch to " + String(a))
	for u: StringName in [&"move", &"move", &"move", &"confirm", &"back", &"snap", &"decree", &"error", &"page"]:
		AudioDirector.ui(u)
	var world := Node3D.new()
	tree.root.add_child(world)
	for s: StringName in [&"horn", &"clash", &"volley", &"arrow_hit", &"march", &"death", &"rout", &"cheer", &"build"]:
		AudioDirector.sfx(s, Vector3(3, 0, -4), world)
		AudioDirector.sfx(s, Vector3(-3, 0, 4), world, -6.0)
		AudioDirector.sfx_2d(s)
	# A 200-man melee: the per-id limiter and the pool must cope.
	for i: int in 200:
		AudioDirector.sfx(&"clash", Vector3(float(i % 20), 0, float(i / 20)), world)
	var players: int = world.find_children("*", "AudioStreamPlayer3D", false, false).size()
	if players == 0:
		f.append("sfx did not create positional players under the parent")
	if players > 32:
		f.append("3D pool exceeded its cap: %d" % players)
	world.free()
	# Parent freed with pooled players inside: next call must still work.
	var world2 := Node3D.new()
	tree.root.add_child(world2)
	AudioDirector.sfx(&"horn", Vector3.ZERO, world2)
	world2.free()
	AudioDirector.sfx(&"death", Vector3.ZERO, null)
	AudioDirector.stop_all()
	if AudioDirector.current_music() != &"":
		f.append("stop_all should clear the current track")
	return f
