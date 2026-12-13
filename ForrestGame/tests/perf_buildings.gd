extends SceneTree
## Prints triangles, surfaces and collision shapes per building type (feeds Performance.md):
##   godot --headless --path ForrestGame -s tests/perf_buildings.gd
func _initialize() -> void:
	WorldGen.setup(126126)
	var total_tris := 0
	for type in BuildingData.TYPES:
		var pl := WorldGen._finish_plan(type, "perf_" + type, 0.0, 9000.0, 0, 777, false)
		var t0 := Time.get_ticks_usec()
		var res := BuildingGen.build(pl)
		var ms := (Time.get_ticks_usec() - t0) / 1000.0
		var tris := 0
		var surfaces := 0
		var shapes := 0
		for n in (res["root"] as Node).find_children("*", "MeshInstance3D", true, false):
			var m := (n as MeshInstance3D).mesh
			if m is ArrayMesh:
				surfaces += m.get_surface_count()
				for i in m.get_surface_count():
					tris += int((m.surface_get_arrays(i)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3)
		for n in (res["root"] as Node).find_children("*", "CollisionShape3D", true, false):
			shapes += 1
		total_tris += tris
		print("%-20s %7d tris %2d surfaces %4d shapes  build %.0f ms" % [type, tris, surfaces, shapes, ms])
		(res["root"] as Node).free()
	print("total %d tris over %d types" % [total_tris, BuildingData.TYPES.size()])
	quit()
