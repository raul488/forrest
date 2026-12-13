extends SceneTree
func _initialize() -> void:
	var w := World.new()
	root.add_child(w)
	w.sync_mode = true
	var t := Time.get_ticks_usec()
	var lap := func(label: String) -> void:
		print(label, " ", (Time.get_ticks_usec() - t) / 1000.0, " ms")
		t = Time.get_ticks_usec()
	var f := Vector3(-26, 1, 120)
	w.preload_near(f)
	lap.call("preload")
	w._request_terrain(Vector2i(-1, 1))
	lap.call("request")
	w._collect_ready(0)
	lap.call("collect chunks=%d" % w.chunks.size())
	w._maintain(Vector2i(-1, 1), f, 0)
	lap.call("maintain")
	w._roads(f, 0)
	lap.call("roads=%d" % w.roads.size())
	w._landmarks(f, 0)
	lap.call("landmarks=%d" % w.landmarks.size())
	var rec := w.chunk_record(-1, 1)
	for k in rec["props"]:
		print(k, " ", rec["props"][k].size() / 5)
	quit()
