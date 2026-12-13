extends SceneTree
## Authored car-part GLBs (assets/parts/<id>.glb, built by assets_source/build_parts.py), checked headless through
## PartVisual.build (the path the game uses): exists, one mesh, <= 2 materials, albedo+normal+roughness textures, vertex
## tint on every surface, tri budget, AABB == PartVisual.extents(id) and centred on the origin (so collision shapes and
## slot ghosts still line up), seat backrest and tacho dial face +Z.
## Run: godot --headless --path ForrestGame -s tests/test_part_models.gd
const IDS := ["eng_diesel", "eng_v8", "eng_electric", "gb_fiat4", "gb_5", "gb_ev", "rad_low", "rad_med", "rad_high",
	"bat_small", "bat_large", "tyre_fiat", "tyre_off", "tyre_small", "seat_back", "tank_fiat", "tacho", "coolcan",
	"eng_fiat650", "seat_front", "gascan", "oilcan", "bigcan", "spout"]
const MAX_TRIS := 7000
var fails := 0
var passes := 0

func _init() -> void:
	for id: String in IDS:
		check(id)
	var w := Data.item_def("tyre_off")
	report(absf(PartVisual.extents("tyre_off").y - float(w.radius) * 2.0) < 0.005, "tyre_off: loose wheel diameter matches its radius")
	w = Data.item_def("tyre_small")
	report(absf(PartVisual.extents("tyre_small").y - float(w.radius) * 2.0) < 0.005, "tyre_small: loose wheel diameter matches its radius")
	print("DONE passed=%d fails=%d" % [passes, fails])
	quit(1 if fails > 0 else 0)

func report(ok: bool, msg: String) -> void:
	if ok:
		passes += 1
	else:
		fails += 1
	print(("ok  " if ok else "FAIL ") + msg)

func _xf(root: Node3D, mi: Node3D) -> Transform3D:
	var t := Transform3D.IDENTITY
	var n: Node = mi
	while n != null and n != root.get_parent():
		if n is Node3D:
			t = (n as Node3D).transform * t
		n = n.get_parent()
	return t

func check(id: String) -> void:
	var path := "res://assets/parts/%s.glb" % id
	if not ResourceLoader.exists(path):
		report(false, "%s: missing %s" % [id, path])
		return
	var root := PartVisual.build(id)
	var ms := root.find_children("*", "MeshInstance3D", true, false)
	var box := AABB()
	var first := true
	var tris := 0
	var mats := {}
	var textured := true
	var tinted := true
	var bright_z := 0.0
	var bright_n := 0
	var top_z := 0.0
	var top_n := 0
	for mi: MeshInstance3D in ms:
		var xf := _xf(root, mi)
		var a := xf * mi.get_aabb()
		box = a if first else box.merge(a)
		first = false
		for s in mi.mesh.get_surface_count():
			var arr := mi.mesh.surface_get_arrays(s)
			tris += (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
			var m := mi.mesh.surface_get_material(s) as BaseMaterial3D
			mats[m.resource_name if m else "none"] = true
			if m == null or m.albedo_texture == null or m.normal_texture == null or m.roughness_texture == null:
				textured = false
			if m == null or not m.vertex_color_use_as_albedo or arr[Mesh.ARRAY_COLOR] == null:
				tinted = false
				continue
			var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var cs: PackedColorArray = arr[Mesh.ARRAY_COLOR]
			for i in vs.size():
				var p: Vector3 = xf * vs[i]
				if cs[i].r > 0.8 and cs[i].g > 0.8 and cs[i].b > 0.8:
					bright_z += p.z
					bright_n += 1
				if p.y > 0.2:
					top_z += p.z
					top_n += 1
	var want := PartVisual.extents(id)
	var sz := box.size
	report(ms.size() == 1, "%s: one mesh (%d)" % [id, ms.size()])
	report(mats.size() <= 2, "%s: %d materials %s" % [id, mats.size(), str(mats.keys())])
	report(textured, "%s: albedo + normal + roughness textures" % id)
	report(tinted, "%s: vertex tint on every surface" % id)
	report(tris <= MAX_TRIS, "%s: %d tris" % [id, tris])
	report((sz - want).abs().length() < 0.01, "%s: size (%.3f %.3f %.3f) == extents (%.3f %.3f %.3f)" % [id, sz.x, sz.y, sz.z, want.x, want.y, want.z])
	report(box.get_center().length() < 0.006, "%s: centred on the origin (%.3f %.3f %.3f)" % [id, box.get_center().x, box.get_center().y, box.get_center().z])
	if id == "tacho":
		report(bright_n > 0 and bright_z / bright_n > 0.0, "tacho: white ticks on the +Z face (towards the driver)")
	if id == "seat_back" or id == "seat_front":
		report(top_n > 0 and top_z / top_n > 0.05, id + ": backrest at +Z like the front seat")
	root.free()
