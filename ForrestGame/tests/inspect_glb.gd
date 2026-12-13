extends SceneTree
# Prints node tree, skeleton bones (rest + global rest) and mesh AABBs of the Fiat GLB as imported by Godot.
func _init() -> void:
	var ps: PackedScene = load("res://assets/fiat126p_game.glb")
	var n: Node = ps.instantiate()
	root.add_child(n)
	_dump(n, 0)
	quit()

func _dump(n: Node, d: int) -> void:
	var s := "  ".repeat(d) + n.name + " [" + n.get_class() + "]"
	if n is Node3D: s += " pos=" + str((n as Node3D).position) + " rot=" + str((n as Node3D).rotation_degrees)
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		s += " aabb=" + str(mi.get_aabb()) + " surfs=" + str(mi.mesh.get_surface_count()) + " skin=" + str(mi.skin != null) + " skel=" + str(mi.skeleton)
	print(s)
	if n is Skeleton3D:
		var sk := n as Skeleton3D
		for i in sk.get_bone_count():
			print("  ".repeat(d + 1), "BONE ", i, " ", sk.get_bone_name(i), " parent=", sk.get_bone_parent(i), " rest.origin=", sk.get_bone_rest(i).origin, " global_rest.origin=", sk.get_bone_global_rest(i).origin)
	for c in n.get_children(): _dump(c, d + 1)
