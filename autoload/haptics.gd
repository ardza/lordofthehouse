extends Node
## DualSense rumble. Godot drives DualSense motors via SDL. Every call is a
## no-op when rumble is disabled in Settings or no pad is connected.
##
## Haptics.pulse(&"snap")    building snaps into place
## Haptics.pulse(&"decree")  edict / king's action sealed
## Haptics.pulse(&"horn")    war horn: battle starts / realm alarm
## Haptics.pulse(&"clash")   melee lines collide
## Haptics.pulse(&"rout")    a regiment breaks
## Haptics.pulse(&"tick")    tiny UI focus tick (very light)

## kind -> [weak_magnitude, strong_magnitude, duration_seconds]
const PROFILES: Dictionary = {
	&"tick": [0.08, 0.0, 0.03],
	&"confirm": [0.25, 0.0, 0.06],
	&"snap": [0.45, 0.25, 0.09],
	&"decree": [0.35, 0.55, 0.22],
	&"horn": [0.6, 0.35, 0.9],
	&"clash": [0.5, 0.85, 0.28],
	&"rout": [0.3, 0.6, 0.5],
	&"bad": [0.2, 0.7, 0.35],
}

func pulse(kind: StringName, scale: float = 1.0) -> void:
	if not Settings.rumble_enabled:
		return
	var p: Array = PROFILES.get(kind, PROFILES[&"confirm"])
	var s: float = clampf(Settings.rumble_strength * scale, 0.0, 1.0)
	for device: int in Input.get_connected_joypads():
		Input.start_joy_vibration(device, float(p[0]) * s, float(p[1]) * s, float(p[2]))

func stop() -> void:
	for device: int in Input.get_connected_joypads():
		Input.stop_joy_vibration(device)
