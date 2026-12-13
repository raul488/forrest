extends SceneTree
## Dev viewer (not a test): renders res://assets/parts/<id>.glb from 4 angles into one PNG (needs a display, e.g. Xvfb :99).
##   godot --path ForrestGame --rendering-driver opengl3 --resolution 1280x720 -s tests/weapon_viewer.gd -- --id=glock17 --out=/path/x.png
var id := "glock17"
var out := "/tmp/view.png"
var dist := 1.4
var subs: Array[SubViewport] = []

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--id="): id = a.substr(5)
		if a.begins_with("--out="): out = a.substr(6)
		if a.begins_with("--dist="): dist = float(a.substr(7))
	root.size = Vector2i(1280, 720)
	var env := Environment.new()
	var sky := Sky.new(); sky.sky_material = ProceduralSkyMaterial.new()
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.ambient_light_energy = 1.0
	var we := WorldEnvironment.new(); we.environment = env; root.add_child(we)
	var sun := DirectionalLight3D.new(); sun.rotation_degrees = Vector3(-50, -35, 0); sun.light_energy = 1.4; root.add_child(sun)
	var fill := DirectionalLight3D.new(); fill.rotation_degrees = Vector3(-20, 150, 0); fill.light_energy = 0.5; root.add_child(fill)
	var m := PartVisual.build(id)
	root.add_child(m)
	var box := AABB(); var first := true
	for mi in m.find_children("*", "MeshInstance3D", true, false):
		var a := (mi as MeshInstance3D).get_aabb()
		box = a if first else box.merge(a); first = false
	var c := box.get_center(); var r := box.size.length()
	# views: side (from +X), top, front/muzzle (from -Z), iso
	var dirs := [Vector3(1, 0.05, 0), Vector3(0.001, 1, 0.001), Vector3(0.05, 0.1, -1), Vector3(0.8, 0.55, 0.9)]
	var ups := [Vector3.UP, Vector3(0, 0, -1), Vector3.UP, Vector3.UP]
	for i in 4:
		var sv := SubViewport.new(); sv.size = Vector2i(640, 360); sv.own_world_3d = false
		sv.world_3d = root.world_3d; sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		var cam := Camera3D.new(); cam.fov = 28
		sv.add_child(cam); root.add_child(sv)
		cam.look_at_from_position(c + (dirs[i] as Vector3).normalized() * r * dist, c, ups[i])
		subs.append(sv)
	for i in 6: await process_frame
	var img := Image.create(1280, 720, false, Image.FORMAT_RGB8)
	for i in 4:
		var t := subs[i].get_texture().get_image(); t.convert(Image.FORMAT_RGB8)
		img.blit_rect(t, Rect2i(0, 0, 640, 360), Vector2i((i % 2) * 640, (i / 2) * 360))
	img.save_png(out)
	print("saved ", out, " aabb ", box)
	quit()
