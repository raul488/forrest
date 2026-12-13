extends Node
## Sound effects. Every sound is a small procedural WAV in res://assets/sounds (made by assets_source/make_sounds.py).
## One-shots share small pools of players (positional for the world, flat for the player's own sounds), so the cost
## stays fixed however many zombies or props make noise. Names ending in _1.._N are variants picked at random:
## play("step_grass") picks one of step_grass_1..4.

const DIR := "res://assets/sounds/"
const POOL_3D := 14
const POOL_2D := 6
const MAX_DIST := 45.0

var streams := {}        # name -> AudioStream
var variants := {}       # base name -> [names]
var pool3d: Array[AudioStreamPlayer3D] = []
var pool2d: Array[AudioStreamPlayer] = []
var _next3d := 0
var _next2d := 0
var played := {}         # name -> count (tests read this; also handy for debugging)

func _ready() -> void:
	for f in ResourceLoader.list_directory(DIR) if ResourceLoader.has_method("list_directory") else DirAccess.get_files_at(DIR):
		var fname := String(f).trim_suffix(".import").trim_suffix(".remap")
		if not fname.ends_with(".wav"):
			continue
		var nm := fname.get_basename()
		if streams.has(nm):
			continue
		var s: AudioStream = load(DIR + fname)
		if s == null:
			continue
		streams[nm] = s
		var parts := nm.rsplit("_", true, 1)
		if parts.size() == 2 and parts[1].is_valid_int():
			if not variants.has(parts[0]):
				variants[parts[0]] = []
			variants[parts[0]].append(nm)
	for i in POOL_3D:
		var p := AudioStreamPlayer3D.new()
		p.max_distance = MAX_DIST
		p.unit_size = 6.0
		p.attenuation_filter_cutoff_hz = 20500.0   # no distance low-pass: one less filter per voice
		p.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
		add_child(p)
		pool3d.append(p)
	for i in POOL_2D:
		var p := AudioStreamPlayer.new()
		add_child(p)
		pool2d.append(p)

func stream(nm: String) -> AudioStream:
	if variants.has(nm):
		var v: Array = variants[nm]
		return streams[v[randi() % v.size()]]
	return streams.get(nm)

## A sound at a place in the world.
func play_at(nm: String, pos: Vector3, vol_db := 0.0, pitch := 1.0, pitch_jitter := 0.06) -> void:
	var s := stream(nm)
	if s == null:
		return
	played[nm] = int(played.get(nm, 0)) + 1
	var p := _free3d()
	p.stream = s
	p.global_position = pos
	p.volume_db = vol_db
	p.pitch_scale = maxf(pitch * (1.0 + randf_range(-pitch_jitter, pitch_jitter)), 0.05)
	p.play()

## A sound heard "in your head": the player's own footsteps, shots, pick-ups.
func play(nm: String, vol_db := 0.0, pitch := 1.0, pitch_jitter := 0.06) -> void:
	var s := stream(nm)
	if s == null:
		return
	played[nm] = int(played.get(nm, 0)) + 1
	var p: AudioStreamPlayer = null
	for i in POOL_2D:
		var c := pool2d[(_next2d + i) % POOL_2D]
		if not c.playing:
			p = c
			break
	if p == null:
		p = pool2d[_next2d]
	_next2d = (_next2d + 1) % POOL_2D
	p.stream = s
	p.volume_db = vol_db
	p.pitch_scale = maxf(pitch * (1.0 + randf_range(-pitch_jitter, pitch_jitter)), 0.05)
	p.play()

func _free3d() -> AudioStreamPlayer3D:
	for i in POOL_3D:
		var c := pool3d[(_next3d + i) % POOL_3D]
		if not c.playing:
			_next3d = (_next3d + i + 1) % POOL_3D
			return c
	# all busy: steal the oldest slot
	var p := pool3d[_next3d]
	_next3d = (_next3d + 1) % POOL_3D
	return p

## A looping positional player owned by `parent` (engine hum, running tap). Starts stopped.
func make_loop(nm: String, parent: Node3D, vol_db := 0.0) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	var s := stream(nm)
	if s is AudioStreamWAV:
		s = (s as AudioStreamWAV).duplicate()
		(s as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_FORWARD
		(s as AudioStreamWAV).loop_begin = 0
		(s as AudioStreamWAV).loop_end = int(s.get_length() * float((s as AudioStreamWAV).mix_rate))
	p.stream = s
	p.volume_db = vol_db
	p.max_distance = MAX_DIST
	p.unit_size = 6.0
	p.attenuation_filter_cutoff_hz = 20500.0
	p.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
	parent.add_child(p)
	return p
