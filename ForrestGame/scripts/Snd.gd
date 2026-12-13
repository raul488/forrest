class_name Snd
## Static front door to the Sfx autoload. Game scripts call Snd.play(...) instead of naming the autoload, because
## class scripts compiled for headless `-s` test runs cannot see autoload names; this looks the node up at run time.
## With no Sfx node (a bare test scene) every call does nothing.

static func _sfx() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null("Sfx") if tree != null else null

static func play(nm: String, vol_db := 0.0, pitch := 1.0, jitter := 0.06) -> void:
	var s := _sfx()
	if s != null:
		s.play(nm, vol_db, pitch, jitter)

static func play_at(nm: String, pos: Vector3, vol_db := 0.0, pitch := 1.0, jitter := 0.06) -> void:
	var s := _sfx()
	if s != null:
		s.play_at(nm, pos, vol_db, pitch, jitter)

## A looping 3D player under `parent`; null if there is no sound system.
static func make_loop(nm: String, parent: Node3D, vol_db := 0.0) -> AudioStreamPlayer3D:
	var s := _sfx()
	return s.make_loop(nm, parent, vol_db) if s != null else null
