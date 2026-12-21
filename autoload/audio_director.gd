extends Node
## Music, ambience, UI sounds and positional battle SFX.
##
##   AudioDirector.play_music(&"menu" | &"realm" | &"city" | &"court" | &"battle" | &"victory" | &"defeat")
##   AudioDirector.set_ambience(&"none" | &"wind" | &"town" | &"tavern" | &"battle" | &"rain")
##   AudioDirector.ui(&"move" | &"confirm" | &"back" | &"snap" | &"decree" | &"error" | &"page")
##   AudioDirector.sfx(&"horn" | &"clash" | &"volley" | &"arrow_hit" | &"march" | &"death" | &"rout" | &"cheer" | &"build", pos: Vector3, parent: Node3D)
##        -> plays an AudioStreamPlayer3D at pos under parent (directional for headphones)
##   AudioDirector.sfx_2d(id)   # non-positional variant
##
## Music and ambience crossfade (MUSIC_FADE seconds) on the Music / Ambience
## buses; play_music(&"none") or set_ambience(&"none") fades out. UI sounds use
## a small pool on the UI bus ("move" is rate-limited so scrolling a list
## doesn't machine-gun). Battle SFX use a pool of AudioStreamPlayer3D that are
## re-parented under the caller's 3D node; each play picks a random variant
## and a +-6% pitch so massed fights don't sound looped. Everything runs with
## PROCESS_MODE_ALWAYS so menus over a paused game still have sound.
## Asset sources and licences: CREDITS.md. Buses are created by Settings.

const MUSIC_FADE: float = 1.5
const AMBIENCE_FADE: float = 2.0
const SILENT_DB: float = -60.0

const MUSIC: Dictionary = {
	&"menu": "res://audio/music/menu.ogg",
	&"realm": "res://audio/music/realm.ogg",
	&"city": "res://audio/music/city.ogg",
	&"court": "res://audio/music/court.ogg",
	&"battle": "res://audio/music/battle.ogg",
	&"victory": "res://audio/music/victory.ogg",
	&"defeat": "res://audio/music/defeat.ogg",
}
## Per-track trim so the themes sit at one perceived loudness (measured mean
## levels of the encoded files, see audio/build_audio.py).
const MUSIC_DB: Dictionary = {&"menu": -4.5, &"realm": -4.0, &"city": -8.5, &"court": -2.5,
	&"battle": -5.0, &"victory": -5.5, &"defeat": -6.5}

const AMBIENCE: Dictionary = {
	&"wind": "res://audio/ambience/wind.ogg",
	&"town": "res://audio/ambience/town.ogg",
	&"tavern": "res://audio/ambience/tavern.ogg",
	&"battle": "res://audio/ambience/battle.ogg",
	&"rain": "res://audio/ambience/rain.ogg",
}
const AMBIENCE_DB: Dictionary = {&"wind": -7.0, &"town": -11.0, &"tavern": -12.0, &"battle": -16.0, &"rain": -5.0}

const UI: Dictionary = {
	&"move": ["res://audio/ui/move.wav"],
	&"confirm": ["res://audio/ui/confirm.wav"],
	&"back": ["res://audio/ui/back.wav"],
	&"snap": ["res://audio/ui/snap.wav"],
	&"decree": ["res://audio/ui/decree.wav"],
	&"error": ["res://audio/ui/error.wav"],
	&"page": ["res://audio/ui/page_1.wav", "res://audio/ui/page_2.wav"],
}
const UI_DB: Dictionary = {&"move": -10.0, &"confirm": -5.0, &"back": -6.0, &"snap": -6.0,
	&"decree": -3.0, &"error": -6.0, &"page": -7.0}
const MOVE_INTERVAL: float = 0.045

const SFX: Dictionary = {
	&"horn": ["res://audio/sfx/horn_1.wav", "res://audio/sfx/horn_2.wav"],
	&"clash": ["res://audio/sfx/clash_1.wav", "res://audio/sfx/clash_2.wav", "res://audio/sfx/clash_3.wav",
		"res://audio/sfx/clash_4.wav", "res://audio/sfx/clash_5.wav", "res://audio/sfx/clash_6.wav"],
	&"volley": ["res://audio/sfx/volley_1.wav", "res://audio/sfx/volley_2.wav"],
	&"arrow_hit": ["res://audio/sfx/arrow_hit_1.wav", "res://audio/sfx/arrow_hit_2.wav", "res://audio/sfx/arrow_hit_3.wav"],
	&"march": ["res://audio/sfx/march_1.wav", "res://audio/sfx/march_2.wav"],
	&"death": ["res://audio/sfx/death_1.wav", "res://audio/sfx/death_2.wav", "res://audio/sfx/death_3.wav", "res://audio/sfx/death_4.wav"],
	&"rout": ["res://audio/sfx/rout_1.wav"],
	&"cheer": ["res://audio/sfx/cheer_1.wav", "res://audio/sfx/cheer_2.wav"],
	&"build": ["res://audio/sfx/build_1.wav", "res://audio/sfx/build_2.wav", "res://audio/sfx/build_3.wav"],
}
const SFX_DB: Dictionary = {&"horn": -3.0, &"clash": -1.0, &"volley": 0.0, &"arrow_hit": -3.0,
	&"march": -9.0, &"death": -5.0, &"rout": -10.0, &"cheer": -9.0, &"build": -2.0}

const POOL_UI: int = 6
const POOL_2D: int = 8
const POOL_3D: int = 32
## At most this many plays of one SFX id per SAME_ID_WINDOW seconds (a 200-man
## melee would otherwise stack hundreds of identical clangs).
const SAME_ID_MAX: int = 4
const SAME_ID_WINDOW: float = 0.08
const PITCH_JITTER: float = 0.06

var _streams: Dictionary = {}
var _warned: Dictionary = {}
var _music: Array[AudioStreamPlayer] = []
var _music_cur: int = 0
var _music_id: StringName = &""
var _amb: Array[AudioStreamPlayer] = []
var _amb_cur: int = 0
var _amb_id: StringName = &""
var _ui_pool: Array[AudioStreamPlayer] = []
var _pool_2d: Array[AudioStreamPlayer] = []
var _pool_3d: Array[AudioStreamPlayer3D] = []
var _next_3d: int = 0
var _last_move: float = -1.0
var _recent: Dictionary = {}   # id -> Array[float] of recent play times
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.randomize()
	for i: int in 2:
		_music.append(_player(&"Music", "Music%d" % i))
		_amb.append(_player(&"Ambience", "Ambience%d" % i))
	for i: int in POOL_UI:
		_ui_pool.append(_player(&"UI", "UI%d" % i))
	for i: int in POOL_2D:
		_pool_2d.append(_player(&"SFX", "Sfx2D%d" % i))

func _exit_tree() -> void:
	stop_all()

## Silences everything at once (quit, hard scene resets, tests).
func stop_all() -> void:
	_music_id = &""
	_amb_id = &""
	for p: AudioStreamPlayer in _music + _amb + _ui_pool + _pool_2d:
		if p.has_meta(&"tween"):
			var t: Tween = p.get_meta(&"tween") as Tween
			if t != null and t.is_valid():
				t.kill()
		p.stop()
		p.stream = null
	for p3: AudioStreamPlayer3D in _pool_3d:
		if is_instance_valid(p3):
			p3.stop()
			p3.stream = null

# ---------------------------------------------------------------- music

func play_music(track: StringName) -> void:
	if track == _music_id:
		return
	_music_id = track
	var stream: AudioStream = null
	if MUSIC.has(track):
		stream = _load(String(MUSIC[track]), true)
	_crossfade(_music, true, stream, float(MUSIC_DB.get(track, 0.0)), MUSIC_FADE)

func current_music() -> StringName:
	return _music_id

func set_ambience(id: StringName) -> void:
	if id == _amb_id:
		return
	_amb_id = id
	var stream: AudioStream = null
	if AMBIENCE.has(id):
		stream = _load(String(AMBIENCE[id]), true)
	_crossfade(_amb, false, stream, float(AMBIENCE_DB.get(id, 0.0)), AMBIENCE_FADE)

func current_ambience() -> StringName:
	return _amb_id

func _crossfade(pair: Array[AudioStreamPlayer], is_music: bool, stream: AudioStream, db: float, fade: float) -> void:
	var cur: int = _music_cur if is_music else _amb_cur
	var old: AudioStreamPlayer = pair[cur]
	var nxt: AudioStreamPlayer = pair[1 - cur]
	_fade_to(old, SILENT_DB, fade, true)
	if stream == null:
		return
	nxt.stream = stream
	nxt.volume_db = SILENT_DB
	nxt.play()
	_fade_to(nxt, db, fade, false)
	if is_music:
		_music_cur = 1 - cur
	else:
		_amb_cur = 1 - cur

func _fade_to(p: AudioStreamPlayer, db: float, time: float, stop_after: bool) -> void:
	if p.has_meta(&"tween"):
		var old_t: Tween = p.get_meta(&"tween") as Tween
		if old_t != null and old_t.is_valid():
			old_t.kill()
	if not p.playing and stop_after:
		return
	var t: Tween = create_tween()
	t.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	t.tween_property(p, "volume_db", db, time).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	if stop_after:
		t.tween_callback(p.stop)
	p.set_meta(&"tween", t)

# ---------------------------------------------------------------- UI

func ui(id: StringName) -> void:
	if not UI.has(id):
		_warn_once("ui:" + String(id), "AudioDirector.ui: unknown id " + String(id))
		return
	var now: float = _now()
	if id == &"move":
		if now - _last_move < MOVE_INTERVAL:
			return
		_last_move = now
	var stream: AudioStream = _pick(UI[id] as Array)
	if stream == null:
		return
	var p: AudioStreamPlayer = _free_player(_ui_pool)
	p.stream = stream
	p.volume_db = float(UI_DB.get(id, 0.0))
	p.pitch_scale = 1.0 + _rng.randf_range(-0.02, 0.02)
	p.play()

# ---------------------------------------------------------------- SFX

func sfx(id: StringName, pos: Vector3, parent: Node3D, volume_db: float = 0.0) -> void:
	if parent == null or not is_instance_valid(parent) or not parent.is_inside_tree():
		sfx_2d(id, volume_db)
		return
	var stream: AudioStream = _sfx_stream(id)
	if stream == null:
		return
	var p: AudioStreamPlayer3D = _player_3d()
	if p.get_parent() != parent:
		if p.get_parent() != null:
			p.get_parent().remove_child(p)
		parent.add_child(p)
	p.global_position = pos
	p.stream = stream
	p.volume_db = float(SFX_DB.get(id, 0.0)) + volume_db
	p.pitch_scale = 1.0 + _rng.randf_range(-PITCH_JITTER, PITCH_JITTER)
	p.play()

func sfx_2d(id: StringName, volume_db: float = 0.0) -> void:
	var stream: AudioStream = _sfx_stream(id)
	if stream == null:
		return
	var p: AudioStreamPlayer = _free_player(_pool_2d)
	p.stream = stream
	p.volume_db = float(SFX_DB.get(id, 0.0)) + volume_db
	p.pitch_scale = 1.0 + _rng.randf_range(-PITCH_JITTER, PITCH_JITTER)
	p.play()

func _sfx_stream(id: StringName) -> AudioStream:
	if not SFX.has(id):
		_warn_once("sfx:" + String(id), "AudioDirector.sfx: unknown id " + String(id))
		return null
	var now: float = _now()
	var times: Array = _recent.get(id, []) as Array
	while not times.is_empty() and now - float(times[0]) > SAME_ID_WINDOW:
		times.pop_front()
	if times.size() >= SAME_ID_MAX:
		return null
	times.append(now)
	_recent[id] = times
	return _pick(SFX[id] as Array)

func _player_3d() -> AudioStreamPlayer3D:
	# Drop players freed along with a scene they were parented under.
	for i: int in range(_pool_3d.size() - 1, -1, -1):
		if not is_instance_valid(_pool_3d[i]):
			_pool_3d.remove_at(i)
	for p: AudioStreamPlayer3D in _pool_3d:
		if not p.playing:
			return p
	if _pool_3d.size() < POOL_3D:
		var n := AudioStreamPlayer3D.new()
		n.name = "Sfx3D%d" % _pool_3d.size()
		n.bus = &"SFX"
		n.unit_size = 8.0
		n.max_distance = 180.0
		n.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		n.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
		n.panning_strength = 1.0
		n.max_polyphony = 1
		n.process_mode = Node.PROCESS_MODE_ALWAYS
		_pool_3d.append(n)
		return n
	# Pool exhausted: steal round-robin (the oldest sounds are mostly tails).
	_next_3d = (_next_3d + 1) % _pool_3d.size()
	return _pool_3d[_next_3d]

# ---------------------------------------------------------------- helpers

## Every asset path the director can play, keyed "music:menu", "sfx:clash" ...
## (one entry per variant). Used by tests and the credits check.
static func all_paths() -> Dictionary:
	var out: Dictionary = {}
	for k: StringName in MUSIC:
		out["music:" + String(k)] = [MUSIC[k]]
	for k: StringName in AMBIENCE:
		out["ambience:" + String(k)] = [AMBIENCE[k]]
	for k: StringName in UI:
		out["ui:" + String(k)] = UI[k]
	for k: StringName in SFX:
		out["sfx:" + String(k)] = SFX[k]
	return out

func _player(bus: StringName, n: String) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.name = n
	p.bus = bus if AudioServer.get_bus_index(bus) >= 0 else &"Master"
	p.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(p)
	return p

func _free_player(pool: Array[AudioStreamPlayer]) -> AudioStreamPlayer:
	var best: AudioStreamPlayer = pool[0]
	var best_pos: float = -1.0
	for p: AudioStreamPlayer in pool:
		if not p.playing:
			return p
		var pos: float = p.get_playback_position()
		if pos > best_pos:
			best_pos = pos
			best = p
	return best

func _pick(paths: Array) -> AudioStream:
	if paths.is_empty():
		return null
	return _load(String(paths[_rng.randi_range(0, paths.size() - 1)]), false)

func _load(path: String, loop: bool) -> AudioStream:
	if _streams.has(path):
		return _streams[path] as AudioStream
	if not ResourceLoader.exists(path):
		_warn_once(path, "AudioDirector: missing audio " + path)
		return null
	var s: AudioStream = load(path) as AudioStream
	if s is AudioStreamOggVorbis:
		(s as AudioStreamOggVorbis).loop = loop
	_streams[path] = s
	return s

func _warn_once(key: String, msg: String) -> void:
	if _warned.has(key):
		return
	_warned[key] = true
	push_warning(msg)

func _now() -> float:
	return float(Time.get_ticks_msec()) / 1000.0
