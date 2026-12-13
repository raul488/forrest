class_name MeshBuilder
extends RefCounted
## Tiny flat-shaded low-poly builder with vertex colours. Triangles are oriented automatically so the
## front face (clockwise in Godot) points along the given outward reference direction.

var v := PackedVector3Array()
var n := PackedVector3Array()
var c := PackedColorArray()

func tri(a: Vector3, b: Vector3, d: Vector3, col: Color, out_ref: Vector3) -> void:
	var cr := (b - a).cross(d - a)
	if cr.length_squared() < 1e-12:
		return
	if cr.dot(out_ref) > 0.0:
		var t := b
		b = d
		d = t
		cr = -cr
	var nrm := -cr.normalized()
	v.append_array(PackedVector3Array([a, b, d]))
	n.append_array(PackedVector3Array([nrm, nrm, nrm]))
	c.append_array(PackedColorArray([col, col, col]))

func quad(a: Vector3, b: Vector3, d: Vector3, e: Vector3, col: Color, out_ref: Vector3) -> void:
	tri(a, b, d, col, out_ref)
	tri(a, d, e, col, out_ref)

func box(centre: Vector3, size: Vector3, col: Color, basis := Basis.IDENTITY) -> void:
	var h := size * 0.5
	var p: Array = []
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				p.append(centre + basis * Vector3(h.x * sx, h.y * sy, h.z * sz))
	# index = sx*4 + sy*2 + sz  (0/1 for -1/+1)
	var faces := [[0, 1, 3, 2, Vector3(-1, 0, 0)], [4, 5, 7, 6, Vector3(1, 0, 0)],
		[0, 1, 5, 4, Vector3(0, -1, 0)], [2, 3, 7, 6, Vector3(0, 1, 0)],
		[0, 2, 6, 4, Vector3(0, 0, -1)], [1, 3, 7, 5, Vector3(0, 0, 1)]]
	for f in faces:
		quad(p[f[0]], p[f[1]], p[f[2]], p[f[3]], col, basis * (f[4] as Vector3))

## Frustum (r0 at the base, r1 at the top). r1 = 0 gives a cone.
func cyl(base: Vector3, r0: float, r1: float, height: float, seg: int, col: Color, basis := Basis.IDENTITY, cap_top := true) -> void:
	var top := base + basis * Vector3(0, height, 0)
	for i in seg:
		var a0 := TAU * i / seg
		var a1 := TAU * (i + 1) / seg
		var p0 := base + basis * Vector3(cos(a0) * r0, 0, sin(a0) * r0)
		var p1 := base + basis * Vector3(cos(a1) * r0, 0, sin(a1) * r0)
		var q0 := top + basis * Vector3(cos(a0) * r1, 0, sin(a0) * r1)
		var q1 := top + basis * Vector3(cos(a1) * r1, 0, sin(a1) * r1)
		var mid := basis * Vector3(cos((a0 + a1) * 0.5), 0, sin((a0 + a1) * 0.5))
		if r1 > 0.001:
			quad(p0, p1, q1, q0, col, mid)
		else:
			tri(p0, p1, q0, col, mid)
		if cap_top and r1 > 0.001:
			tri(q0, q1, top, col, basis * Vector3.UP)

## Squashed sphere / blob (sy scales height).
func blob(centre: Vector3, r: float, col: Color, sy := 1.0, seg := 7, rings := 4) -> void:
	for j in rings:
		var t0 := PI * j / rings
		var t1 := PI * (j + 1) / rings
		for i in seg:
			var a0 := TAU * i / seg
			var a1 := TAU * (i + 1) / seg
			var p00 := centre + Vector3(sin(t0) * cos(a0), cos(t0) * sy, sin(t0) * sin(a0)) * r
			var p01 := centre + Vector3(sin(t0) * cos(a1), cos(t0) * sy, sin(t0) * sin(a1)) * r
			var p10 := centre + Vector3(sin(t1) * cos(a0), cos(t1) * sy, sin(t1) * sin(a0)) * r
			var p11 := centre + Vector3(sin(t1) * cos(a1), cos(t1) * sy, sin(t1) * sin(a1)) * r
			var ref := ((p00 + p01 + p10 + p11) * 0.25 - centre)
			if j == 0:
				tri(p00, p10, p11, col, ref)
			elif j == rings - 1:
				tri(p00, p01, p10, col, ref)
			else:
				quad(p00, p01, p11, p10, col, ref)

## Appends this builder as one surface of `m` (a new mesh if null).
func build(m: ArrayMesh = null) -> ArrayMesh:
	if m == null:
		m = ArrayMesh.new()
	if v.size() == 0:
		return m
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_NORMAL] = n
	arr[Mesh.ARRAY_COLOR] = c
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m
