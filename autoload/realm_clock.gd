extends Node
## Real-time-with-pause clock for the Realm Map.
##
## STRICT PAUSE-STATE MEMORY: entering the City or a Battle calls suspend();
## leaving calls resume(), which restores *exactly* the speed the player had
## set before (paused stays paused). Suspends nest safely (city -> battle).

const SPEEDS: Array[int] = [0, 1, 2, 4]
## Real seconds per in-game day at 1x.
## 1x: a day every 1.6 s, a month every ~48 s (4x: ~12 s). Slow enough that
## a few days of marching between places is felt and can be reacted to.
const SECONDS_PER_DAY: float = 1.6
const DAYS_PER_MONTH: int = 30

var speed: int = 0
var _suspend_stack: Array[int] = []
var _accum: float = 0.0
var running: bool = false   # true only while a campaign is live on the realm map layer

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

func set_speed(new_speed: int) -> void:
	if not SPEEDS.has(new_speed):
		return
	if is_suspended():
		# Player changed speed from inside a suspended context: remember it
		# as the value to restore, but keep the realm frozen for now.
		_suspend_stack[0] = new_speed
		return
	if speed == new_speed:
		return
	speed = new_speed
	EventBus.speed_changed.emit(speed)

func toggle_pause() -> void:
	if effective_speed() == 0:
		set_speed(maxi(1, _last_nonzero))
	else:
		_last_nonzero = speed
		set_speed(0)

var _last_nonzero: int = 1

func cycle_speed() -> void:
	var idx: int = SPEEDS.find(speed)
	set_speed(SPEEDS[(idx + 1) % SPEEDS.size()])

## Speed the player has chosen (ignores suspension).
func chosen_speed() -> int:
	return _suspend_stack[0] if is_suspended() else speed

## Speed actually applied right now.
func effective_speed() -> int:
	return 0 if is_suspended() else speed

func is_suspended() -> bool:
	return not _suspend_stack.is_empty()

## Call when entering City / Battle. Freezes realm time.
func suspend() -> void:
	if _suspend_stack.is_empty():
		_suspend_stack.append(speed)
		if speed != 0:
			speed = 0
			EventBus.speed_changed.emit(0)
	else:
		_suspend_stack.append(_suspend_stack[0])

## Call when leaving City / Battle. Restores the exact prior state.
func resume() -> void:
	if _suspend_stack.is_empty():
		return
	var prior: int = _suspend_stack.pop_back()
	if _suspend_stack.is_empty():
		if speed != prior:
			speed = prior
			EventBus.speed_changed.emit(speed)

func reset() -> void:
	_suspend_stack.clear()
	speed = 0
	_accum = 0.0

func to_dict() -> Dictionary:
	return {"speed": chosen_speed()}

func from_dict(d: Dictionary) -> void:
	reset()
	speed = int(d.get("speed", 0))

func _process(delta: float) -> void:
	if not running or effective_speed() == 0 or get_tree().paused:
		return
	_accum += delta * float(speed)
	while _accum >= SECONDS_PER_DAY:
		_accum -= SECONDS_PER_DAY
		Game.advance_days(1)
