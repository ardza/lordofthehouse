extends RefCounted
## Strict pause-state memory: exiting city/battle restores the exact prior speed.

func run(_tree: SceneTree) -> Array[String]:
	var f: Array[String] = []
	RealmClock.reset()
	RealmClock.set_speed(2)
	RealmClock.suspend()
	if RealmClock.effective_speed() != 0:
		f.append("suspend should freeze time")
	RealmClock.suspend()          # nested: city -> battle
	RealmClock.resume()
	if RealmClock.effective_speed() != 0:
		f.append("still inside city after battle: should stay frozen")
	RealmClock.resume()
	if RealmClock.effective_speed() != 2:
		f.append("expected 2x restored, got %d" % RealmClock.effective_speed())
	RealmClock.set_speed(0)
	RealmClock.suspend()
	RealmClock.resume()
	if RealmClock.effective_speed() != 0:
		f.append("paused before entering must stay paused on exit")
	RealmClock.set_speed(4)
	RealmClock.suspend()
	RealmClock.set_speed(1)       # changed inside city via HUD
	RealmClock.resume()
	if RealmClock.effective_speed() != 1:
		f.append("speed chosen while suspended should apply on exit")
	RealmClock.reset()
	return f
