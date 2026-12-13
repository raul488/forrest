extends SceneTree
# Prints world-space AABB of an authored part GLB as Godot imports it (axis check with lopsided assets).
func _init() -> void:
	for id in ["gascan", "oilcan", "bigcan", "spout", "sledgehammer", "door_fiat", "hood_fiat", "eng_fiat650", "seat_front"]:
		var ps: PackedScene = load("res://assets/parts/%s.glb" % id)
		var n: Node3D = ps.instantiate()
		root.add_child(n)
		var mn := Vector3(1e9, 1e9, 1e9)
		var mx := Vector3(-1e9, -1e9, -1e9)
		var tris := 0
		for mi in n.find_children("*", "MeshInstance3D", true, false):
			var m := mi as MeshInstance3D
			var a := m.global_transform * m.get_aabb()
			mn = mn.min(a.position); mx = mx.max(a.end)
			for s in m.mesh.get_surface_count():
				tris += m.mesh.surface_get_array_index_len(s) / 3
		print("%-13s min=%s max=%s tris=%d" % [id, mn.snapped(Vector3.ONE * 0.001), mx.snapped(Vector3.ONE * 0.001), tris])
	quit()
