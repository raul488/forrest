extends SceneTree
## Main-thread streaming cost on a fast drive down the road (feeds Performance.md; a measurement, not a pass/fail test):
##   godot --headless --path ForrestGame -s tests/perf_drive.gd [-- --speed=30 --secs=90]
## Moves the streaming focus along the road at --speed m/s, runs World.pump once per 1/60 s frame and reports the
## frame-time spread. Headless: no rendering cost, worker threads still generate terrain in the background.
var w: World
var t := 0.0
var z := 0.0
var speed := 30.0
var secs := 90.0
var times: Array[float] = []
var slow: Array[String] = []

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--speed="): speed = float(a.substr(8))
		elif a.begins_with("--secs="): secs = float(a.substr(7))
	w = World.new()
	WorldGen.setup(w.world_seed)
	w.focus_fn = func() -> Vector3: return Vector3(WorldGen.road_x(z), 1.0, z)
	var tb := Time.get_ticks_usec()
	w._warm_models()                 # normally from World._ready; timed here
	print("model warm-up at boot: %.0f ms (%d models)" % [(Time.get_ticks_usec() - tb) / 1000.0, World._warm.size()])
	root.add_child(w)
	w.preload_near(Vector3(WorldGen.road_x(0.0), 1.0, 0.0))

func _process(_d: float) -> bool:
	var dt := 1.0 / 60.0
	t += dt
	z += speed * dt
	var t0 := Time.get_ticks_usec()
	var parts := _pump_split(w.focus_pos(), dt)
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	times.append(ms)
	if ms > 16.0:
		slow.append("%.0f m: %.1f ms %s" % [z, ms, parts])
	if t < secs:
		return false
	var s := times.duplicate()
	s.sort()
	var n := s.size()
	var sum := 0.0
	for v in s: sum += v
	print("drive %.0f m at %.0f m/s, %d frames" % [z, speed, n])
	print("pump ms: mean %.2f  p50 %.2f  p95 %.2f  p99 %.2f  max %.1f" % [sum / n, s[n / 2], s[int(n * 0.95)], s[int(n * 0.99)], s[n - 1]])
	print("frames over 16 ms: %d %s" % [slow.size(), str(slow.slice(0, 12))])
	print("live: chunks %d, roads %d, buildings %d" % [w.chunks.size(), w.roads.size(), w.bld_nodes.size()])
	return true

## World.pump, step by step, so a slow frame says which step it was.
func _pump_split(f: Vector3, dt: float) -> String:
	var fc := Vector2i(floori(f.x / WorldGen.CHUNK), floori(f.z / WorldGen.CHUNK))
	var t0 := Time.get_ticks_usec()
	var out := ""
	var lap := t0
	w._collect_ready(t0)
	out += "collect %.0f " % ((Time.get_ticks_usec() - lap) / 1000.0); lap = Time.get_ticks_usec()
	if fc != w.focus_chunk:
		w.focus_chunk = fc
		w._request_terrain(fc)
	w._tick += dt
	if w._tick > 0.2:
		w._tick = 0.0
		w._maintain(fc, f, t0)
	out += "maintain %.0f " % ((Time.get_ticks_usec() - lap) / 1000.0); lap = Time.get_ticks_usec()
	w._roads(f, t0)
	out += "roads %.0f " % ((Time.get_ticks_usec() - lap) / 1000.0); lap = Time.get_ticks_usec()
	w._landmarks(f, t0)
	out += "landmarks %.0f" % ((Time.get_ticks_usec() - lap) / 1000.0)
	return out
