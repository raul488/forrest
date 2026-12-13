class_name PartVisual
extends RefCounted
## Primitive stand-ins for every part/prop (Blender GLBs from assets/parts/<id>.glb override them when present).

const KIND_STYLE := {
	"engine": {"shape": "box", "size": Vector3(0.5, 0.42, 0.5), "color": Color(0.35, 0.35, 0.4)},
	"gearbox": {"shape": "box", "size": Vector3(0.3, 0.28, 0.5), "color": Color(0.45, 0.45, 0.48)},
	"radiator": {"shape": "box", "size": Vector3(0.5, 0.45, 0.08), "color": Color(0.12, 0.12, 0.16)},
	"battery": {"shape": "box", "size": Vector3(0.26, 0.2, 0.17), "color": Color(0.1, 0.12, 0.2)},
	"wheel": {"shape": "cyl", "size": Vector3(0.5, 0.19, 0.5), "color": Color(0.06, 0.06, 0.06), "axis": "x"},
	"seat": {"shape": "box", "size": Vector3(0.5, 0.55, 0.5), "color": Color(0.45, 0.2, 0.15)},
	"tank": {"shape": "box", "size": Vector3(0.6, 0.2, 0.35), "color": Color(0.3, 0.4, 0.25)},
	"tacho": {"shape": "cyl", "size": Vector3(0.1, 0.05, 0.1), "color": Color(0.08, 0.08, 0.08), "axis": "z"},
	"door": {"shape": "box", "size": Vector3(0.06, 0.8, 1.0), "color": Color(0.7, 0.1, 0.12)},
	"hood": {"shape": "box", "size": Vector3(0.9, 0.05, 0.7), "color": Color(0.7, 0.1, 0.12)},
}

static func _style(id: String) -> Dictionary:
	var d := Data.item_def(id)
	var st: Dictionary = KIND_STYLE.get(d.get("kind", ""), {})
	var out := {"shape": "box", "size": Vector3(0.3, 0.3, 0.3), "color": Color(0.5, 0.5, 0.5), "axis": "y"}
	out.merge(st, true)
	for k in ["shape", "size", "color", "axis"]:
		if d.has(k):
			out[k] = d[k]
	return out

static func extents(id: String) -> Vector3:
	var st := _style(id)
	var sz: Vector3 = st.size
	if st.shape == "cyl":
		match st.axis:
			"x": return Vector3(sz.y, sz.x, sz.z)
			"z": return Vector3(sz.x, sz.z, sz.y)
	return sz

static func _mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.8
	return m

static func _mesh(shape: String, size: Vector3, axis: String, c: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	if shape == "cyl":
		var cm := CylinderMesh.new()
		cm.top_radius = size.x * 0.5
		cm.bottom_radius = size.x * 0.5
		cm.height = size.y
		cm.radial_segments = 20
		mi.mesh = cm
		if axis == "x":
			mi.rotation_degrees.z = 90
		elif axis == "z":
			mi.rotation_degrees.x = 90
	else:
		var bm := BoxMesh.new()
		bm.size = size
		mi.mesh = bm
	mi.material_override = _mat(c)
	return mi

## Visual root for an item id. Uses an authored GLB (assets/parts/<id>.glb, built in Blender) if present.
## hinged=true -> node origin is the HINGE edge (doors swing about it); otherwise the box centre.
static func build(id: String, hinged := false) -> Node3D:
	var d := Data.item_def(id)
	var path := "res://assets/parts/%s.glb" % id
	var node: Node3D = null
	var authored := false
	if ResourceLoader.exists(path):
		var ps := load(path) as PackedScene
		if ps:
			node = ps.instantiate() as Node3D
			authored = true
			fix_vertex_colors(node)
	if node == null:
		node = _primitive(id)
	node.name = "Visual"
	if d.has("hinge"):
		var hinge: Vector3 = d.hinge
		if authored and not hinged:
			# authored GLB origin = hinge; shift so the body origin is the box centre
			var w := Node3D.new()
			w.name = "Visual"
			node.position = -hinge
			w.add_child(node)
			return w
		if not authored and hinged:
			var w2 := Node3D.new()
			w2.name = "Visual"
			node.position = -hinge   # primitive is centred: move so the hinge edge sits at the origin
			w2.add_child(node)
			return w2
	return node

## Authored GLBs tint every part through COLOR_0 (one base-colour texture per material). Godot's glTF importer only turns
## "vertex colour as albedo" on for surfaces after the first one, so switch it on for all surfaces here.
static func fix_vertex_colors(n: Node) -> void:
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
		var mesh := (n as MeshInstance3D).mesh
		for s in mesh.get_surface_count():
			var m := mesh.surface_get_material(s) as BaseMaterial3D
			if m != null:
				m.vertex_color_use_as_albedo = true
	for c in n.get_children():
		fix_vertex_colors(c)

static var _aabb_centre := {}

## Centre of an authored model's mesh bounds (its origin is the grip / handle pivot, not the middle) - cached; ZERO for primitives.
static func authored_centre(id: String) -> Vector3:
	if _aabb_centre.has(id):
		return _aabb_centre[id]
	var c := Vector3.ZERO
	var path := "res://assets/parts/%s.glb" % id
	if ResourceLoader.exists(path):
		var ps := load(path) as PackedScene
		if ps:
			var n := ps.instantiate()
			var box := AABB()
			var first := true
			for mi in n.find_children("*", "MeshInstance3D", true, false):
				var a := (mi as MeshInstance3D).get_aabb()
				box = a if first else box.merge(a)
				first = false
			if not first:
				c = box.get_center()
			n.free()
	_aabb_centre[id] = c
	return c

static func _primitive(id: String) -> Node3D:
	var st := _style(id)
	var root := Node3D.new()
	if id == "bike_rim" or id == "bike_tyre":     # torus rings, same dimensions the assembled Bike uses
		var ring := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 0.255 if id == "bike_rim" else 0.272
		tm.outer_radius = 0.285 if id == "bike_rim" else 0.34
		tm.rings = 48
		tm.ring_segments = 14
		ring.mesh = tm
		ring.rotation.z = PI * 0.5
		var rm := Mats.pbr("Metal038", 0.6, Color(0.8, 0.8, 0.82), true, false, 0.8) if id == "bike_rim" and Mats.has("Metal038") \
			else (Mats.pbr("Rubber004", 0.3) if id == "bike_tyre" and Mats.has("Rubber004") else _mat(st.color))
		ring.material_override = rm
		root.add_child(ring)
		return root
	root.add_child(_mesh(st.shape, st.size, st.axis, st.color))
	var kind: String = Data.item_def(id).get("kind", "")
	if kind == "wheel":
		var rim := _mesh("cyl", Vector3(st.size.x * 0.55, st.size.y + 0.01, st.size.z), "x", Color(0.7, 0.7, 0.72))
		root.add_child(rim)
	elif kind == "seat":
		var base := root.get_child(0) as MeshInstance3D
		(base.mesh as BoxMesh).size = Vector3(st.size.x, 0.12, st.size.z)
		base.position.y = -st.size.y * 0.5 + 0.06
		var rest := _mesh("box", Vector3(st.size.x, st.size.y, 0.1), "y", st.color.darkened(0.15))
		rest.position = Vector3(0, 0, st.size.z * 0.5 - 0.05)
		root.add_child(rest)
	return root

static func collision_shape(id: String) -> CollisionShape3D:
	var st := _style(id)
	var cs := CollisionShape3D.new()
	if st.shape == "cyl":
		var sh := CylinderShape3D.new()
		sh.radius = st.size.x * 0.5
		sh.height = st.size.y
		cs.shape = sh
		if st.axis == "x":
			cs.rotation_degrees.z = 90
		elif st.axis == "z":
			cs.rotation_degrees.x = 90
	else:
		var sh2 := BoxShape3D.new()
		sh2.size = st.size
		cs.shape = sh2
	if Data.item_def(id).get("kind", "") in ["weapon", "ammo"]:
		cs.position = authored_centre(id)   # guns/ammo are modelled around the grip, not the middle
	return cs
