extends SceneTree
## Screenshot of authored part GLBs on a floor (visual check, not a test). Run with a display, e.g.
## xvfb-run -a godot --path ForrestGame --rendering-driver opengl3 -s tests/shot_parts.gd -- --out=/tmp/p.png [--only=id,id] [--cam=px,py,pz,tx,ty,tz]
var frames := 0
var cam: Camera3D
var out := ""
func _init() -> void:
	var only := []
	var cp := Vector3(0, 2.3, 2.4)
	var tgt := Vector3(0, 0.1, -0.5)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="): out = a.substr(6)
		if a.begins_with("--only="): only = a.substr(7).split(",")
		if a.begins_with("--cam="): var c = a.substr(6).split(","); cp = Vector3(float(c[0]), float(c[1]), float(c[2])); tgt = Vector3(float(c[3]), float(c[4]), float(c[5]))
	var ids := ["eng_diesel", "eng_v8", "eng_electric", "gb_fiat4", "gb_5", "gb_ev", "rad_low", "rad_med", "rad_high",
		"bat_small", "bat_large", "tyre_fiat", "tyre_off", "tyre_small", "seat_back", "tank_fiat", "tacho", "coolcan"]
	if only.size() > 0: ids = only
	var root := Node3D.new()
	get_root().add_child(root)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_SKY
	var sky := Sky.new(); sky.sky_material = ProceduralSkyMaterial.new(); e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -35, 0)
	sun.light_energy = 1.4
	sun.shadow_enabled = true
	root.add_child(sun)
	var fl := MeshInstance3D.new()
	var pm := PlaneMesh.new(); pm.size = Vector2(20, 20); fl.mesh = pm
	var fm := StandardMaterial3D.new(); fm.albedo_color = Color(0.35, 0.33, 0.3); fl.material_override = fm
	root.add_child(fl)
	for i in ids.size():
		var v := PartVisual.build(ids[i])
		var ext := PartVisual.extents(ids[i])
		var s := 1.0
		if ids[i] == "tacho": s = 3.0
		v.scale = Vector3.ONE * s
		var cols := mini(ids.size(), 6)
		v.position = Vector3(-(cols - 1) * 0.95 * 0.5 + (i % 6) * 0.95, ext.y * 0.5 * s, -1.6 + (i / 6) * 1.0)
		v.rotation_degrees.y = 35
		root.add_child(v)
	cam = Camera3D.new()
	root.add_child(cam)
	cam.transform = Transform3D(Basis.looking_at(tgt - cp), cp)
	cam.fov = 55
func _process(_d: float) -> bool:
	frames += 1
	if frames == 30:
		get_root().get_texture().get_image().save_png(out)
		return true
	return false
