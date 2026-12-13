class_name Build
extends RefCounted
## Static-geometry helpers: boxes with collision, walls with openings, cylinders, labels.

static func box(parent: Node, centre: Vector3, size: Vector3, mat: Material, collide := true, layer := Data.L_STRUCT, nm := "") -> Node3D:
	var n: Node3D
	if collide:
		var b := StaticBody3D.new()
		b.collision_layer = layer
		b.collision_mask = 0
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = size
		cs.shape = sh
		b.add_child(cs)
		n = b
	else:
		n = Node3D.new()
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	n.add_child(mi)
	n.position = centre
	if nm != "":
		n.name = nm
	parent.add_child(n)
	return n

static func cyl(parent: Node, centre: Vector3, radius: float, height: float, mat: Material, collide := true, nm := "") -> Node3D:
	var n: Node3D
	if collide:
		var b := StaticBody3D.new()
		b.collision_layer = Data.L_STRUCT
		b.collision_mask = 0
		var cs := CollisionShape3D.new()
		var sh := CylinderShape3D.new()
		sh.radius = radius
		sh.height = height
		cs.shape = sh
		b.add_child(cs)
		n = b
	else:
		n = Node3D.new()
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = height
	mi.mesh = cm
	mi.material_override = mat
	n.add_child(mi)
	n.position = centre
	if nm != "":
		n.name = nm
	parent.add_child(n)
	return n

## Wall along `dir` (1,0) or (0,1) starting at `start` (x,z). openings: [[u0,u1,v0,v1], ...] (u along wall, v up from y0).
static func wall(parent: Node, start: Vector2, dir: Vector2, length: float, y0: float, h: float, t: float, mat: Material, openings: Array = []) -> void:
	var cuts := openings.duplicate()
	cuts.sort_custom(func(a, b): return a[0] < b[0])
	var u := 0.0
	for o in cuts:
		if o[0] > u:
			_seg(parent, start, dir, u, o[0], y0, 0.0, h, t, mat)
		if o[2] > 0.0:
			_seg(parent, start, dir, o[0], o[1], y0, 0.0, o[2], t, mat)
		if o[3] < h:
			_seg(parent, start, dir, o[0], o[1], y0, o[3], h, t, mat)
		u = o[1]
	if u < length:
		_seg(parent, start, dir, u, length, y0, 0.0, h, t, mat)

static func _seg(parent: Node, start: Vector2, dir: Vector2, u0: float, u1: float, y0: float, v0: float, v1: float, t: float, mat: Material) -> void:
	var mid := start + dir * ((u0 + u1) * 0.5)
	var along := u1 - u0
	var size := Vector3(along if dir.x != 0.0 else t, v1 - v0, t if dir.x != 0.0 else along)
	box(parent, Vector3(mid.x, y0 + (v0 + v1) * 0.5, mid.y), size, mat)

static func label3d(parent: Node, text: String, pos: Vector3, size := 0.02, rot := Vector3.ZERO, col := Color.WHITE) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.pixel_size = size
	l.position = pos
	l.rotation_degrees = rot
	l.modulate = col
	l.outline_size = 4
	l.double_sided = true
	parent.add_child(l)
	return l
