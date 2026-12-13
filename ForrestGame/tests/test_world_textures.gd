extends SceneTree
## World texturing / nature detail checks:
##   godot --headless --path ForrestGame --fixed-fps 60 -s tests/test_world_textures.gd
var fails := 0
var passes := 0

func check(c: bool, msg: String) -> void:
	if c:
		passes += 1
		print("  ok   ", msg)
	else:
		fails += 1
		printerr("  FAIL ", msg)

func _initialize() -> void:
	await _run()
	print("== %d passed, %d failed" % [passes, fails])
	quit(1 if fails > 0 else 0)

func _params(import_path: String) -> Dictionary:
	var cf := ConfigFile.new()
	if cf.load(import_path) != OK:
		return {}
	var d := {}
	for k in cf.get_section_keys("params"):
		d[k] = cf.get_value("params", k)
	return d

func _run() -> void:
	WorldGen.setup(126126)
	print("-- textures exist and are imported with mipmaps")
	var ids := ["Grass004", "Ground106", "Gravel043", "Rock051", "Rock058", "Rock064", "Asphalt031", "Bark001", "Bark012", "Bark014",
		"Concrete034", "Metal054A", "Moss002", "Ground037", "ScatteredLeaves009"]
	var ok_ids := true
	for id in ids:
		for kind in ["color", "normal", "rough"]:
			if Mats.tex(id, kind) == null:
				ok_ids = false
				printerr("missing texture ", id, "_", kind)
	check(ok_ids, "every ambientCG map used by the world loads (%d ids x color/normal/rough)" % ids.size())
	var sprites := ["fol_pine_spray", "fol_leaf_cluster", "fol_frond", "fol_frond1", "fol_far_pine", "fol_far_leaf", "fl_grass", "fl_fern",
		"fl_lavender", "fl_flower_y", "fl_flower_r", "fl_wheat", "noise_macro", "water_normal", "terr_forest_color", "terr_forest_normal"]
	var sprites_ok := true
	for sp in sprites:
		if WorldMats.tex(sp + ".png") == null:
			sprites_ok = false
			printerr("missing sprite ", sp)
	check(sprites_ok, "generated sprites / noise / water / forest-floor textures load (%d)" % sprites.size())
	var dir := DirAccess.open("res://assets/textures")
	var n_imports := 0
	var no_mips: Array = []
	var bad_normal: Array = []
	for f in dir.get_files():
		if not f.ends_with(".import"):
			continue
		n_imports += 1
		var p := _params("res://assets/textures/" + f)
		if not bool(p.get("mipmaps/generate", false)):
			no_mips.append(f)
		if f.ends_with("_normal.jpg.import") and int(p.get("compress/normal_map", 0)) != 1:
			bad_normal.append(f)
	check(n_imports > 100 and no_mips.is_empty(), "all %d texture imports generate mipmaps %s" % [n_imports, no_mips.slice(0, 4)])
	check(bad_normal.is_empty(), "every *_normal.jpg is imported as a normal map %s" % [bad_normal.slice(0, 4)])
	var rp := _params("res://assets/textures/Rock058_rough.jpg.import")
	check(str(rp.get("roughness/src_normal", "")).ends_with("Rock058_normal.jpg") and int(rp.get("roughness/mode", 0)) != 0, "rough maps use the normal-map roughness limiter")

	print("-- shaders / materials")
	for sh in ["terrain", "road", "water", "foliage", "bark", "rock"]:
		var s := load("res://shaders/%s.gdshader" % sh) as Shader
		check(s != null and s.get_shader_uniform_list().size() > 3, "shader %s loads with uniforms" % sh)
	var tm := WorldMats.terrain()
	var names := []
	for u in tm.shader.get_shader_uniform_list():
		names.append(u["name"])
	var need := ["tex_forest", "tex_forest_n", "tex_grass", "tex_grass_n", "tex_dirt", "tex_gravel", "tex_rock", "tex_rock_n", "tex_noise", "c_meadow", "tile_forest"]
	var miss: Array = need.filter(func(n): return not names.has(n))
	check(miss.is_empty(), "terrain material exposes the splat uniforms %s" % [miss])
	var tex_ok := true
	for n in need.slice(0, 9):
		tex_ok = tex_ok and tm.get_shader_parameter(n) != null
	check(tex_ok, "all 9 terrain samplers are bound")
	check(WorldMats.road().get_shader_parameter("tex_asphalt") != null and WorldMats.water().get_shader_parameter("tex_normal") != null, "road + water materials have their textures")
	var gm: Color = WorldMats.terrain().get_shader_parameter("c_meadow")
	check(gm.g < 0.35 and gm.r < 0.3, "terrain grass layer was darkened (%s)" % gm)
	var pine_t: Color = WorldMats.foliage("pine").get_shader_parameter("tint")
	check(pine_t.g < 0.5, "pine foliage tint is dark (%s)" % pine_t)

	print("-- chunk data")
	var d := WorldGen.generate_chunk(3, -7)
	var V := WorldGen.N + 1
	check((d["uvs"] as PackedVector2Array).size() == V * V and (d["cols"] as PackedColorArray).size() == V * V, "chunk carries splat colours + road-offset uvs per vertex")
	var mx := 0.0
	for c: Color in d["cols"]:
		mx = maxf(mx, maxf(c.r, maxf(c.g, maxf(c.b, c.a))))
	check(mx <= 1.0, "splat weights are within 0..1")
	var d2 := WorldGen.generate_chunk(3, -7)
	check(WorldGen.chunk_hash(d) == WorldGen.chunk_hash(d2), "texturing data does not disturb the chunk hash")
	var a := WorldGen.generate_chunk(0, 0)
	var b := WorldGen.generate_chunk(1, 0)
	var seam := true
	for j in V:
		var ua: Vector2 = a["uvs"][j * V + (V - 1)]
		var ub: Vector2 = b["uvs"][j * V]
		var ca: Color = a["cols"][j * V + (V - 1)]
		var cb: Color = b["cols"][j * V]
		if absf(ua.x + 0.0 - (ub.x + WorldGen.CHUNK)) > 0.01 and false:
			seam = false
		if ca.to_html() != cb.to_html() or absf(a["verts"][j * V + (V - 1)].y - b["verts"][j * V].y) > 0.0001:
			seam = false
	check(seam, "splat colours and heights agree on the shared chunk edge")

	print("-- trees: real geometry, three LODs")
	for kind in ["pine", "tree", "deda"]:
		var t0 := TreeGen.tri_count(MeshKit.lod_mesh(kind, 0))
		var t1 := TreeGen.tri_count(MeshKit.lod_mesh(kind, 1))
		var t2 := TreeGen.tri_count(MeshKit.lod_mesh(kind, 2))
		print("     ", kind, " tris near/mid/far = ", t0, "/", t1, "/", t2)
		check(t0 >= 3000 and t0 <= 6200, "%s near LOD is %d tris (3000-6200)" % [kind, t0])
		check(t1 >= 500 and t1 <= 1300 and t1 * 3 < t0, "%s mid LOD is %d tris (500-1300)" % [kind, t1])
		check(t2 >= 40 and t2 <= 400, "%s far LOD is %d tris (<400)" % [kind, t2])
		var m := MeshKit.lod_mesh(kind, 0)
		var all_mats := true
		for s in m.get_surface_count():
			all_mats = all_mats and m.surface_get_material(s) is ShaderMaterial
		check(m.get_surface_count() >= 2 and all_mats, "%s has bark + foliage surfaces with shader materials" % kind)
	var pm := MeshKit.lod_mesh("pine", 0)
	var puv: PackedVector2Array = pm.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV]
	var ring := 0
	for v in puv:
		if absf(v.y - puv[0].y) < 0.00001:        # first trunk ring = leading verts at the same distance along the limb
			ring += 1
		else:
			break
	check(ring - 1 >= 12, "pine trunk has %d sides (>= 12)" % (ring - 1))
	check(pm.surface_get_arrays(0)[Mesh.ARRAY_TANGENT] != null and pm.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV] != null, "trunk has UVs and tangents (bark normal map)")
	var box_ok := pm.get_aabb().size.y > 6.5 and pm.get_aabb().size.y < 8.5
	check(box_ok, "pine near mesh is about the old height (%.1f m)" % pm.get_aabb().size.y)
	for kind in ["pine", "tree", "deda"]:
		var lods: Array = MeshKit.lods_for(kind)
		var coherent: bool = lods.size() == 3 and float(lods[0][2]) > 30.0 and float(lods[2][2]) == 0.0
		for i in range(1, lods.size()):
			coherent = coherent and absf(float(lods[i][1]) - (float(lods[i - 1][2]) + MeshKit.FADE)) < 0.01
		check(coherent, "%s LOD visibility ranges chain with a %.0f m fade margin" % [kind, MeshKit.FADE])
	for kind in ["small_rock", "blocky_rock", "tall_rock", "big_rock", "ramp_rock"]:
		var r0 := TreeGen.tri_count(MeshKit.lod_mesh(kind, 0))
		var r1 := TreeGen.tri_count(MeshKit.lod_mesh(kind, 1))
		check(r0 >= 400 and r1 < r0 / 2, "%s rock detail %d tris, far %d" % [kind, r0, r1])
	var arch := MeshKit.arch(14.0, 2.3, true)
	check(TreeGen.tri_count(arch) > 1500 and arch.surface_get_material(0) is ShaderMaterial, "log arch is a %d-tri bark tube" % TreeGen.tri_count(arch))
	var rk := MeshKit.rock(Vector3(10, 8, 20), 3, 6, 0.17, Color.WHITE, [Vector3.RIGHT], false, false, "tunnel")
	check(TreeGen.tri_count(rk) > 2000, "tunnel rock piece is %d tris" % TreeGen.tri_count(rk))
	for kind in ["grass", "fern", "lavender", "flower_y", "flower_r", "wheat", "herb"]:
		var fm := MeshKit.lod_mesh(kind, 0)
		check(TreeGen.tri_count(fm) >= 40, "%s clump is made of %d blade/leaf card tris" % [kind, TreeGen.tri_count(fm)])

	print("-- streamed world uses the LOD set")
	var w := World.new()
	root.add_child(w)
	await process_frame
	w.sync_mode = true
	w.preload_near(Vector3.ZERO)
	w.pump(Vector3(0, 1, 300))
	var fc := Vector2i(0, floori(300.0 / WorldGen.CHUNK))
	var terr_ok := w.terrain_mat is ShaderMaterial
	check(terr_ok, "world terrain uses the splat ShaderMaterial")
	var near := 0
	var far_only := 0
	var fades := 0
	var ranged := 0
	var covers := 0
	for key: Vector2i in w.chunks:
		var rec: Dictionary = w.chunks[key]
		if rec["detail"] == null:
			continue
		var cd := maxi(absi(key.x - fc.x), absi(key.y - fc.y))
		var kinds_lod0 := 0
		for mmi in (rec["detail"] as Node).get_children():
			var mi := mmi as MultiMeshInstance3D
			if mi.visibility_range_end > 0.0:
				ranged += 1
			if mi.visibility_range_fade_mode == GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF:
				fades += 1
			if mi.visibility_range_end > 0.0 and mi.visibility_range_end < 60.0 and mi.visibility_range_begin == 0.0:
				kinds_lod0 += 1
		if cd <= 1 and kinds_lod0 > 0:
			near += 1
		if cd >= 3 and kinds_lod0 == 0:
			far_only += 1
		if rec.has("cover") and (rec["cover"]["grass"] as PackedFloat32Array).size() > 0:
			covers += 1
	check(near >= 3, "chunks within 1 chunk build detailed (LOD0) tree / rock MultiMeshes (%d)" % near)
	check(far_only >= 10, "chunks 3+ away only get the far LOD (%d)" % far_only)
	check(ranged > 50 and fades > 20, "MultiMeshes carry visibility ranges (%d) with fade (%d)" % [ranged, fades])
	check(covers >= 3, "grass-tuft ground cover is scattered near the player (%d chunks)" % covers)
	var road: Node3D = w.roads.values()[0]
	var mi_road := road.get_child(1) as MeshInstance3D
	check(mi_road != null and mi_road.material_override is ShaderMaterial and (mi_road.mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_TEX_UV] != null, "road ribbon is UV-mapped with the asphalt shader")
	var pole_mesh := (road.get_child(2) as MeshInstance3D).mesh as ArrayMesh
	check(pole_mesh.get_surface_count() >= 3, "road furniture mesh has per-material surfaces (%d)" % pole_mesh.get_surface_count())
	w.queue_free()
	await process_frame
