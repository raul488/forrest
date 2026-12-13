class_name TreeGen
extends RefCounted
## Procedural trees with real geometry: flared bark-textured trunks, individual branches, alpha-cut needle / leaf / frond
## cards layered on top. Three levels of detail per species (0 = near 3000-6000 tris, 1 = mid ~600-1200, 2 = far ~100-300).
## Main thread only (builds ArrayMeshes once and caches them in MeshKit).
##   surface 0 = bark (shaders/bark.gdshader), surface 1 = foliage (shaders/foliage.gdshader); the far LOD has foliage only
##   for the crown and bark for the trunk as well, so every LOD is a 2-surface mesh.

## Growable indexed triangle soup with the attributes the bark / foliage shaders need.
class Acc:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var uv := PackedVector2Array()
	var c := PackedColorArray()
	var t := PackedFloat32Array()
	var idx := PackedInt32Array()

	func vert(p: Vector3, nrm: Vector3, u: Vector2, col: Color, tan := Vector3.RIGHT) -> int:
		v.append(p)
		n.append(nrm)
		uv.append(u)
		c.append(col)
		t.append_array(PackedFloat32Array([tan.x, tan.y, tan.z, 1.0]))
		return v.size() - 1

	## Triangle wound so that its front face (clockwise in Godot) looks along the vertex normals.
	func tri(a: int, b: int, d: int) -> void:
		var cr := (v[b] - v[a]).cross(v[d] - v[a])
		if cr.dot(n[a] + n[b] + n[d]) > 0.0:
			var tmp := b
			b = d
			d = tmp
		idx.append_array(PackedInt32Array([a, b, d]))

	func quad(a: int, b: int, d: int, e: int) -> void:
		tri(a, b, d)
		tri(a, d, e)

	func tris() -> int:
		return idx.size() / 3

	func surface(am: ArrayMesh, mat: Material, with_tangents: bool) -> void:
		if idx.size() == 0:
			return
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = v
		arr[Mesh.ARRAY_NORMAL] = n
		arr[Mesh.ARRAY_TEX_UV] = uv
		arr[Mesh.ARRAY_COLOR] = c
		if with_tangents:
			arr[Mesh.ARRAY_TANGENT] = t
		arr[Mesh.ARRAY_INDEX] = idx
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		am.surface_set_material(am.get_surface_count() - 1, mat)

static func tri_count(m: Mesh) -> int:
	var total := 0
	for s in m.get_surface_count():
		total += (m.surface_get_array_index_len(s) if m.surface_get_array_index_len(s) > 0 else m.surface_get_array_len(s)) / 3
	return total

# ------------------------------------------------------------------ primitives
## Tapered tube along a polyline (parallel-transport frames). `lobe(t, theta) -> float` multiplies the radius (flares, buttress roots).
## Bark UV: u = around (integer repeats), v = metres along the limb / tile. Returns the index of the first ring vertex.
static func tube(a: Acc, pts: PackedVector3Array, radii: PackedFloat32Array, sides: int, tile: float, col: Color, lobe := Callable(), cap_end := false, ao_fn := Callable()) -> int:
	var np := pts.size()
	var first := a.v.size()
	var tang := PackedVector3Array()
	for i in np:
		var d := (pts[mini(i + 1, np - 1)] - pts[maxi(i - 1, 0)]).normalized()
		tang.append(d)
	var nrm0 := Vector3.UP.cross(tang[0])
	if nrm0.length_squared() < 0.01:
		nrm0 = Vector3.RIGHT.cross(tang[0])
	nrm0 = nrm0.normalized()
	var ref_r := maxf(radii[0], 0.03)
	var reps := maxf(1.0, roundf(TAU * ref_r / tile))
	var s_acc := 0.0
	var frame_n := nrm0
	for i in np:
		if i > 0:
			s_acc += pts[i].distance_to(pts[i - 1])
			frame_n = (frame_n - tang[i] * frame_n.dot(tang[i])).normalized()
		var frame_b := tang[i].cross(frame_n)
		var slope := 0.0
		if i < np - 1:
			slope = (radii[i + 1] - radii[i]) / maxf(pts[i + 1].distance_to(pts[i]), 0.001)
		elif i > 0:
			slope = (radii[i] - radii[i - 1]) / maxf(pts[i].distance_to(pts[i - 1]), 0.001)
		var tt := float(i) / maxf(np - 1, 1)
		var shade := 1.0
		if ao_fn.is_valid():
			shade = ao_fn.call(tt)
		var cc := Color(col.r * shade, col.g * shade, col.b * shade, col.a)
		for k in sides + 1:
			var th := TAU * k / sides
			var radial := frame_n * cos(th) + frame_b * sin(th)
			var rr := radii[i]
			if lobe.is_valid():
				rr *= float(lobe.call(tt, th, pts[i].y))
			var nrm := (radial - tang[i] * slope).normalized()
			var tan_u := (-frame_n * sin(th) + frame_b * cos(th)).normalized()
			a.vert(pts[i] + radial * rr, nrm, Vector2(float(k) / sides * reps, s_acc / tile), cc, tan_u)
	var ring := sides + 1
	for i in np - 1:
		for k in sides:
			var q := first + i * ring + k
			a.quad(q, q + 1, q + 1 + ring, q + ring)
	if cap_end:
		var top := first + (np - 1) * ring
		var ctr := a.vert(pts[np - 1] + tang[np - 1] * radii[np - 1] * 0.3, tang[np - 1], Vector2(0.5, s_acc / tile), col)
		for k in sides:
			a.tri(top + k, top + k + 1, ctr)
	return first

## Folded card strip along a polyline. Verts per point: left edge, centre (raised by `fold` * width), right edge.
## UV u runs 0..1 along the strip, v across. Lighting normal = blend of the card normal and `nrm_fn(p)` (crown-shaped).
static func strip(a: Acc, pts: PackedVector3Array, widths: PackedFloat32Array, fold: float, ao0: float, ao1: float, nrm_fn: Callable, blend: float, flut := 1.0, roll := 0.0) -> void:
	var np := pts.size()
	var first := a.v.size()
	for i in np:
		var d := (pts[mini(i + 1, np - 1)] - pts[maxi(i - 1, 0)]).normalized()
		var side := d.cross(Vector3.UP)
		if side.length_squared() < 0.01:
			side = d.cross(Vector3.RIGHT)
		side = side.normalized()
		if roll != 0.0:
			side = side.rotated(d, roll)
		var up := side.cross(d).normalized()
		if up.y < 0.0:
			up = -up
		var u := float(i) / maxf(np - 1, 1)
		var w := widths[i]
		var ao := lerpf(ao0, ao1, u)
		for k in 3:
			var vv := float(k) * 0.5
			var off := (vv - 0.5) * w
			var p := pts[i] + side * off + up * (fold * w * (1.0 - absf(vv - 0.5) * 2.0))
			var nc: Vector3 = nrm_fn.call(p)
			var nn := (nc * blend + up * (1.0 - blend)).normalized()
			a.vert(p, nn, Vector2(u, vv), Color(ao, flut, 0.0, 1.0))
	for i in np - 1:
		for k in 2:
			var q := first + i * 3 + k
			a.quad(q, q + 1, q + 4, q + 3)

## Small bent card (2x2 cells) oriented by `face` with a random roll; used for leaf clusters.
static func leaf_card(a: Acc, centre: Vector3, face: Vector3, size: float, aspect: float, roll: float, nrm: Vector3, ao: float, bend := 0.18) -> void:
	var f := face.normalized()
	var r := f.cross(Vector3.UP)
	if r.length_squared() < 0.01:
		r = f.cross(Vector3.RIGHT)
	r = r.normalized().rotated(f, roll)
	var u := f.cross(r).normalized()
	var first := a.v.size()
	for j in 3:
		for i in 3:
			var x := (float(i) - 1.0) * 0.5 * size
			var y := (float(j) - 1.0) * 0.5 * size * aspect
			var lift := bend * size * (1.0 - absf(float(i) - 1.0) * 0.6) * (1.0 - absf(float(j) - 1.0) * 0.4)
			var p := centre + r * x + u * y + f * lift
			a.vert(p, nrm, Vector2(i * 0.5, 1.0 - j * 0.5), Color(ao, 1.0, 0.0, 1.0))
	for j in 2:
		for i in 2:
			var q := first + j * 3 + i
			a.quad(q, q + 1, q + 4, q + 3)

static func _crown_normal(centre: Vector3, up_bias: float) -> Callable:
	return func(p: Vector3) -> Vector3:
		var d := p - centre
		d.y = d.y * 0.6 + up_bias
		return d.normalized()

# ------------------------------------------------------------------ pine (spruce-like conifer)
const PINE_H := 7.0

static func _pine_axis(y: float) -> Vector3:
	var k := clampf(y / PINE_H, 0.0, 1.0)
	return Vector3(0.12 * sin(y * 0.9 + 1.0) * k, y, 0.09 * sin(y * 0.7))

static func _pine_radius(y: float) -> float:
	var k := clampf(y / PINE_H, 0.0, 1.0)
	return lerpf(0.29, 0.035, pow(k, 0.8)) * (1.0 + 0.8 * exp(-maxf(y, 0.0) / 0.2))

static func pine(lod: int) -> ArrayMesh:
	if lod == 2:
		return _pine_far()
	var rnd := RandomNumberGenerator.new()
	rnd.seed = 4711 + lod
	var bark := Acc.new()
	var fol := Acc.new()
	var rings := 22 if lod == 0 else 9
	var sides := 14 if lod == 0 else 8
	var pts := PackedVector3Array()
	var rad := PackedFloat32Array()
	for i in rings:
		var y := -0.25 + (PINE_H + 0.25) * pow(float(i) / (rings - 1), 1.35)
		pts.append(_pine_axis(y))
		rad.append(_pine_radius(y))
	var lobe := func(_t: float, th: float, y: float) -> float:
		var root := exp(-maxf(y, 0.0) / 0.5) * pow(maxf(0.0, cos(5.0 * th + 0.7)), 2.0) * 0.45
		return 1.0 + root + 0.05 * sin(3.0 * th + y * 2.1) + 0.03 * sin(7.0 * th - y * 5.0)
	var ao_trunk := func(t: float) -> float:
		return lerpf(0.75, 1.0, t)
	tube(bark, pts, rad, sides, 1.3, Color(1, 1, 1, 0), lobe, true, ao_trunk)
	var nrm_fn := _crown_normal(Vector3(0, 2.8, 0), 0.25)
	# dead branch stubs low on the trunk (knots)
	if lod == 0:
		for i in 11:
			var y := 0.55 + i * 0.11 + rnd.randf() * 0.1
			var th := rnd.randf() * TAU
			var ax := _pine_axis(y)
			var dirv := Vector3(cos(th), 0.25 + rnd.randf() * 0.2, sin(th)).normalized()
			var sp := PackedVector3Array([ax + dirv * (_pine_radius(y) * 0.8), ax + dirv * (_pine_radius(y) + 0.1), ax + dirv * (_pine_radius(y) + 0.19 + rnd.randf() * 0.12)])
			tube(bark, sp, PackedFloat32Array([0.045, 0.034, 0.02]), 6, 0.6, Color(0.8, 0.75, 0.7, 0), Callable(), true)
	# whorls of branches
	var nw := 18 if lod == 0 else 14
	for k in nw:
		var t := float(k) / (nw - 1)
		var y := lerpf(1.35, PINE_H - 0.5, pow(t, 0.9))
		var nb := int(round(lerpf(8.0 if lod == 0 else 6.0, 4.0 if lod == 0 else 3.0, t)))
		var phase := k * 2.39996
		for i in nb:
			var th := phase + TAU * i / nb + rnd.randf_range(-0.25, 0.25)
			var Lb := lerpf(2.15, 0.5, pow(t, 0.8)) * rnd.randf_range(0.85, 1.12)
			var tilt := lerpf(-0.3, 0.55, t) + rnd.randf_range(-0.1, 0.1)
			var dh := Vector3(cos(th), 0.0, sin(th))
			var dirv := Vector3(dh.x * cos(tilt), sin(tilt), dh.z * cos(tilt))
			var ax := _pine_axis(y + rnd.randf_range(-0.12, 0.12))
			var start := ax + dh * (_pine_radius(y) * 0.7)
			var bp := PackedVector3Array()
			var nseg := 3 if lod == 0 else 3
			for s in nseg + 1:
				var f := float(s) / nseg * 0.78
				bp.append(start + dirv * (Lb * f) + Vector3(0, -0.34 * Lb * f * f, 0))
			if lod == 0 and t < 0.55 and Lb > 0.85:
				var r0 := lerpf(0.05, 0.02, t) * (Lb / 1.4 + 0.5)
				tube(bark, bp, PackedFloat32Array([r0, r0 * 0.7, r0 * 0.4, r0 * 0.18]), 4, 0.5, Color(0.85, 0.8, 0.75, 0), Callable(), true)
			var ao0 := lerpf(0.55, 0.95, t)
			var wdt := Lb * lerpf(0.95, 0.8, t)
			var ps := PackedVector3Array()
			var ws := PackedFloat32Array()
			var segs := 3 if lod == 0 else 2
			for s in segs + 1:
				var f := float(s) / segs
				ps.append(start + dirv * (Lb * (0.08 + 0.97 * f)) + Vector3(0, -0.34 * Lb * f * f * 0.95, 0))
				ws.append(wdt * (0.35 + 0.65 * sin(PI * clampf(f * 0.9 + 0.12, 0.0, 1.0))) + 0.05)
			strip(fol, ps, ws, 0.1, ao0, minf(1.0, ao0 + 0.35), nrm_fn, 0.75)
			if lod == 0:
				# second, smaller spray stacked above (layered boughs) and two side sprays
				var ps2 := PackedVector3Array()
				var ws2 := PackedFloat32Array()
				for s in 3:
					var f := float(s) / 2.0
					ps2.append(start + dirv * (Lb * (0.2 + 0.7 * f)) + Vector3(0, 0.07 * Lb + -0.3 * Lb * f * f * 0.6, 0))
					ws2.append(wdt * 0.62 * (0.5 + 0.5 * sin(PI * (f * 0.85 + 0.1))) + 0.04)
				strip(fol, ps2, ws2, 0.15, ao0 + 0.1, minf(1.0, ao0 + 0.4), nrm_fn, 0.75, 1.0, rnd.randf_range(-0.5, 0.5))
				for sgn in [-1.0, 1.0]:
					var yaw: float = th + sgn * rnd.randf_range(0.5, 0.8)
					var d2 := Vector3(cos(yaw) * cos(tilt), sin(tilt) - 0.05, sin(yaw) * cos(tilt))
					var o2 := start + dirv * (Lb * 0.42)
					var pp := PackedVector3Array([o2, o2 + d2 * Lb * 0.6 + Vector3(0, -0.1 * Lb, 0)])
					strip(fol, pp, PackedFloat32Array([0.2 * Lb, 0.28 * Lb]), 0.12, ao0, ao0 + 0.3, nrm_fn, 0.75)
	# leader (top shoot): vertical cluster of sprays
	var top := _pine_axis(PINE_H - 0.1)
	for i in (6 if lod == 0 else 3):
		var th := TAU * i / (6 if lod == 0 else 3) + 0.3
		var dirv := Vector3(cos(th) * 0.35, 0.93, sin(th) * 0.35).normalized()
		var pp := PackedVector3Array([top + Vector3(0, -0.5, 0), top + dirv * 0.35, top + dirv * 0.85])
		strip(fol, pp, PackedFloat32Array([0.3, 0.46, 0.05]), 0.1, 0.8, 1.0, nrm_fn, 0.6)
	var am := ArrayMesh.new()
	bark.surface(am, WorldMats.bark("pine"), true)
	fol.surface(am, WorldMats.foliage("pine"), false)
	return am

static func _pine_far() -> ArrayMesh:
	var bark := Acc.new()
	var fol := Acc.new()
	var pts := PackedVector3Array([_pine_axis(-0.2), _pine_axis(1.5), _pine_axis(3.2)])
	tube(bark, pts, PackedFloat32Array([0.34, 0.2, 0.12]), 5, 1.3, Color(1, 1, 1, 0), Callable(), false)
	var rnd := RandomNumberGenerator.new()
	rnd.seed = 99
	var tiers := [[1.2, 2.05, 3.1, 0.0], [2.7, 1.7, 2.7, 0.4], [4.1, 1.3, 2.4, 0.8], [5.4, 0.85, 2.0, 1.2], [6.5, 0.45, 1.0, 1.6]]
	for ti in tiers.size():
		var tr: Array = tiers[ti]
		var y0: float = tr[0]
		var rr: float = tr[1]
		var hh: float = tr[2]
		var sides := 9
		var apex := fol.vert(_pine_axis(y0 + hh) + Vector3(0, 0, 0), Vector3.UP, Vector2(0.5, 0.0), Color(1, 1, 1, 1))
		var ring_a := PackedInt32Array()
		var ring_b := PackedInt32Array()
		for k in sides + 1:
			var th: float = TAU * k / sides + float(tr[3])
			var jr := rr * (1.0 + 0.12 * sin(k * 2.7 + ti))
			var ax := _pine_axis(y0)
			var pa := ax + Vector3(cos(th) * jr, -0.18, sin(th) * jr)
			var nn := Vector3(cos(th), 0.5, sin(th)).normalized()
			ring_a.append(fol.vert(pa, nn, Vector2(float(k) / sides * 3.0, 1.0), Color(0.55, 0, 0, 1)))
			var pb := ax + Vector3(cos(th + 0.35) * jr * 0.6, hh * 0.0 + 0.55, sin(th + 0.35) * jr * 0.6)
			ring_b.append(fol.vert(pb, Vector3(cos(th), 0.65, sin(th)).normalized(), Vector2(float(k) / sides * 3.0, 0.45), Color(0.8, 0, 0, 1)))
		for k in sides:
			fol.tri(apex, ring_b[k + 1], ring_b[k])
			fol.quad(ring_b[k], ring_b[k + 1], ring_a[k + 1], ring_a[k])
	var am := ArrayMesh.new()
	bark.surface(am, WorldMats.bark("pine"), true)
	fol.surface(am, WorldMats.foliage("far_pine"), false)
	return am

# ------------------------------------------------------------------ broadleaf tree
static func _tree_axis(y: float) -> Vector3:
	return Vector3(0.09 * sin(y * 1.3), y, 0.07 * sin(y * 1.1 + 1.0))

static func tree(lod: int) -> ArrayMesh:
	if lod == 2:
		return _tree_far()
	var rnd := RandomNumberGenerator.new()
	rnd.seed = 2025 + lod
	var bark := Acc.new()
	var fol := Acc.new()
	var crown_c := Vector3(0.0, 4.5, 0.0)
	var crown_r := Vector3(2.45, 1.95, 2.45)
	var nrm_fn := _crown_normal(crown_c, 0.2)
	var rings := 16 if lod == 0 else 6
	var sides := 14 if lod == 0 else 8
	var fork_y := 2.55
	var pts := PackedVector3Array()
	var rad := PackedFloat32Array()
	for i in rings:
		var y := -0.25 + (fork_y + 0.25) * pow(float(i) / (rings - 1), 1.25)
		pts.append(_tree_axis(y))
		rad.append(lerpf(0.33, 0.21, clampf(y / fork_y, 0.0, 1.0)) * (1.0 + 0.7 * exp(-maxf(y, 0.0) / 0.22)))
	var lobe := func(_t: float, th: float, y: float) -> float:
		return 1.0 + exp(-maxf(y, 0.0) / 0.55) * pow(maxf(0.0, cos(4.0 * th + 1.3)), 2.0) * 0.5 + 0.06 * sin(3.0 * th + y * 1.7) + 0.035 * sin(8.0 * th + y * 3.0)
	tube(bark, pts, rad, sides, 1.4, Color(1, 1, 1, 0), lobe, true, func(t: float) -> float: return lerpf(0.8, 1.0, t))
	var fork := _tree_axis(fork_y)
	if lod == 0:
		for i in 9:
			var y := 0.5 + i * 0.2 + rnd.randf() * 0.12
			var th := rnd.randf() * TAU
			var ax := _tree_axis(y)
			var dirv := Vector3(cos(th), 0.3, sin(th)).normalized()
			var sp := PackedVector3Array([ax + dirv * 0.28, ax + dirv * 0.36, ax + dirv * (0.46 + rnd.randf() * 0.1)])
			tube(bark, sp, PackedFloat32Array([0.05, 0.038, 0.022]), 6, 0.6, Color(0.8, 0.78, 0.74, 0), Callable(), true)
	# main limbs from the fork, each with sub-branches that carry leaf clusters
	var nl := 5 if lod == 0 else 3
	var leaf_pts: Array = []
	for i in nl:
		var th := TAU * i / nl + rnd.randf_range(-0.3, 0.3)
		var out := Vector3(cos(th), 0.0, sin(th))
		var L := rnd.randf_range(2.0, 2.6)
		var up := rnd.randf_range(0.75, 1.1)
		var lp := PackedVector3Array()
		var lr := PackedFloat32Array()
		var segs := 6 if lod == 0 else 3
		for s in segs + 1:
			var f := float(s) / segs
			lp.append(fork + out * (L * 0.7 * f + 0.1 * sin(f * 3.0)) + Vector3(0, up * L * f - 0.45 * L * f * f * 0.45, 0) + Vector3(-out.z, 0, out.x) * 0.25 * sin(f * 4.0 + i))
			lr.append(lerpf(0.17, 0.035, pow(f, 0.9)))
		tube(bark, lp, lr, 8 if lod == 0 else 5, 1.2, Color(0.95, 0.92, 0.88, 0), Callable(), true)
		leaf_pts.append(lp[lp.size() - 1])
		leaf_pts.append(lp[lp.size() - 2])
		if lod == 0:
			for j in 3:
				var f0 := 0.35 + j * 0.2
				var si := int(f0 * segs)
				var th2 := th + rnd.randf_range(-1.1, 1.1)
				var o2 := Vector3(cos(th2), 0.0, sin(th2))
				var sp := PackedVector3Array()
				var srd := PackedFloat32Array()
				var base := lp[si]
				var L2 := rnd.randf_range(0.9, 1.5)
				for s in 4:
					var f := float(s) / 3.0
					sp.append(base + o2 * (L2 * f) + Vector3(0, L2 * 0.55 * f - 0.2 * L2 * f * f, 0))
					srd.append(lerpf(0.055, 0.012, f))
				tube(bark, sp, srd, 5, 0.9, Color(0.95, 0.92, 0.88, 0), Callable(), true)
				leaf_pts.append(sp[3])
				leaf_pts.append(sp[2])
	# leaf clusters: around the branch tips first, then scattered through the crown volume
	var n_cards := 300 if lod == 0 else 54
	for i in n_cards:
		var p: Vector3
		if i < leaf_pts.size() * 3 and leaf_pts.size() > 0:
			p = (leaf_pts[i % leaf_pts.size()] as Vector3) + Vector3(rnd.randf_range(-0.55, 0.55), rnd.randf_range(-0.2, 0.55), rnd.randf_range(-0.55, 0.55))
		else:
			var dv := Vector3(rnd.randfn(), rnd.randfn(), rnd.randfn()).normalized()
			p = crown_c + dv * crown_r * pow(rnd.randf(), 0.42)
		var outward := (p - crown_c).normalized()
		var face := (outward * 0.7 + Vector3(rnd.randfn(), rnd.randfn(), rnd.randfn()).normalized() * 0.6 + Vector3(0, 0.25, 0)).normalized()
		var depth := clampf(((p - crown_c) / crown_r).length(), 0.0, 1.0)
		var nrm: Vector3 = nrm_fn.call(p)
		var sz := rnd.randf_range(1.0, 1.55) if lod == 0 else rnd.randf_range(1.5, 2.2)
		leaf_card(fol, p, face, sz, 1.0, rnd.randf() * TAU, nrm, lerpf(0.5, 1.0, pow(depth, 0.8)), 0.16)
	# opaque core so the crown has no see-through holes
	var core := Acc.new()
	_blob(core, crown_c + Vector3(0, -0.1, 0), crown_r * 0.62, 10 if lod == 0 else 7, 6 if lod == 0 else 4, 0.5, rnd, 0.9)
	var am := ArrayMesh.new()
	bark.surface(am, WorldMats.bark("tree"), true)
	fol.surface(am, WorldMats.foliage("tree"), false)
	core.surface(am, WorldMats.foliage("far_tree"), false)
	return am

static func _tree_far() -> ArrayMesh:
	var rnd := RandomNumberGenerator.new()
	rnd.seed = 31
	var bark := Acc.new()
	var fol := Acc.new()
	var pts := PackedVector3Array([_tree_axis(-0.2), _tree_axis(1.4), _tree_axis(3.0)])
	tube(bark, pts, PackedFloat32Array([0.36, 0.25, 0.2]), 6, 1.4, Color(1, 1, 1, 0), Callable(), true)
	_blob(fol, Vector3(0, 4.55, 0), Vector3(2.5, 2.0, 2.5), 9, 5, 0.22, rnd, 1.0)
	_blob(fol, Vector3(0.95, 3.8, 0.55), Vector3(1.5, 1.2, 1.5), 8, 4, 0.2, rnd, 0.9)
	_blob(fol, Vector3(-0.8, 3.95, -0.7), Vector3(1.4, 1.1, 1.4), 7, 4, 0.2, rnd, 0.85)
	var am := ArrayMesh.new()
	bark.surface(am, WorldMats.bark("tree"), true)
	fol.surface(am, WorldMats.foliage("far_tree"), false)
	return am

## Lumpy ellipsoid (radially noisy) used for crown cores and far-LOD crowns.
static func _blob(a: Acc, centre: Vector3, radii: Vector3, seg: int, rings: int, lump: float, rnd: RandomNumberGenerator, ao: float) -> void:
	var ph := rnd.randf() * 10.0
	var grid: Array = []
	for j in rings + 1:
		var t := PI * j / rings
		var row := PackedInt32Array()
		for i in seg + 1:
			var th := TAU * i / seg
			var d := Vector3(sin(t) * cos(th), cos(t), sin(t) * sin(th))
			var rr := 1.0 + lump * (sin(th * 3.0 + ph + t * 2.0) * 0.5 + sin(th * 5.0 - ph * 1.3 + t * 3.0) * 0.5) * sin(t)
			var p := centre + d * radii * rr
			var nn := (d / radii).normalized()
			nn = Vector3(nn.x, nn.y * 0.8 + 0.15, nn.z).normalized()
			row.append(a.vert(p, nn, Vector2(float(i) / seg * 2.0, float(j) / rings * 1.2), Color(lerpf(0.55, ao, clampf(d.y * 0.5 + 0.7, 0.0, 1.0)), 0.0, 0.0, 1.0)))
		grid.append(row)
	for j in rings:
		for i in seg:
			a.quad(grid[j][i], grid[j][i + 1], grid[j + 1][i + 1], grid[j + 1][i])

# ------------------------------------------------------------------ deda: tall pale trunk, flat umbrella crown
const DEDA_H := 9.2

static func _deda_axis(y: float) -> Vector3:
	return Vector3(0.28 * sin(y * 0.55) * clampf(y / DEDA_H, 0.0, 1.0), y, 0.22 * sin(y * 0.43 + 1.0) * clampf(y / DEDA_H, 0.0, 1.0))

static func _deda_radius(y: float) -> float:
	var k := clampf(y / DEDA_H, 0.0, 1.0)
	return lerpf(0.72, 0.26, pow(k, 0.7)) * (1.0 + 0.55 * exp(-maxf(y, 0.0) / 0.3))

static func deda(lod: int) -> ArrayMesh:
	if lod == 2:
		return _deda_far()
	var rnd := RandomNumberGenerator.new()
	rnd.seed = 777 + lod
	var bark := Acc.new()
	var fol := Acc.new()
	var disc := Acc.new()
	var rings := 28 if lod == 0 else 7
	var sides := 16 if lod == 0 else 8
	var pts := PackedVector3Array()
	var rad := PackedFloat32Array()
	for i in rings:
		var y := -0.3 + (DEDA_H + 0.3) * pow(float(i) / (rings - 1), 1.15)
		pts.append(_deda_axis(y))
		rad.append(_deda_radius(y))
	var lobe := func(_t: float, th: float, y: float) -> float:
		return 1.0 + exp(-maxf(y, 0.0) / 0.7) * pow(maxf(0.0, cos(6.0 * th + 0.4)), 2.0) * 0.5 + 0.04 * sin(3.0 * th + y * 1.1) + 0.025 * sin(9.0 * th + y * 4.0)
	tube(bark, pts, rad, sides, 1.6, Color(1, 1, 1, 0), lobe, true, func(t: float) -> float: return lerpf(0.8, 1.0, t))
	var top := _deda_axis(DEDA_H)
	var canopy_y := 10.0
	var nrm_fn := func(p: Vector3) -> Vector3:
		var d := Vector3(p.x, (p.y - 6.5) * 1.0, p.z)
		return d.normalized()
	if lod == 0:
		for i in 14:
			var y := 0.7 + i * 0.35 + rnd.randf() * 0.2
			var th := rnd.randf() * TAU
			var ax := _deda_axis(y)
			var dirv := Vector3(cos(th), 0.2, sin(th)).normalized()
			var r := _deda_radius(y)
			var sp := PackedVector3Array([ax + dirv * r * 0.8, ax + dirv * (r + 0.1), ax + dirv * (r + 0.2 + rnd.randf() * 0.1)])
			tube(bark, sp, PackedFloat32Array([0.07, 0.05, 0.03]), 6, 0.7, Color(0.8, 0.78, 0.74, 0), Callable(), true)
	# radial limbs holding the umbrella; fronds hang off them
	var nlimb := 7 if lod == 0 else 4
	var limb_ends: Array = []
	for i in nlimb:
		var th := TAU * i / nlimb + rnd.randf_range(-0.2, 0.2)
		var out := Vector3(cos(th), 0.0, sin(th))
		var L := rnd.randf_range(3.4, 4.3)
		var lp := PackedVector3Array()
		var lr := PackedFloat32Array()
		var segs := 6 if lod == 0 else 3
		var base := _deda_axis(7.7 + rnd.randf() * 0.7)
		for s in segs + 1:
			var f := float(s) / segs
			lp.append(base + out * (L * f) + Vector3(0, 2.4 * f - 0.8 * f * f, 0))
			lr.append(lerpf(0.2, 0.04, pow(f, 0.8)))
		tube(bark, lp, lr, 7 if lod == 0 else 5, 1.4, Color(1, 1, 1, 0), Callable(), true)
		limb_ends.append([lp, th])
		if lod == 0:
			for j in 3:
				var si := 2 + j
				var th2 := th + rnd.randf_range(-0.9, 0.9)
				var o2 := Vector3(cos(th2), 0.0, sin(th2))
				var sp := PackedVector3Array()
				for s in 4:
					var f := float(s) / 3.0
					sp.append(lp[mini(si, segs)] + o2 * (1.3 * f) + Vector3(0, 0.5 * f, 0))
				tube(bark, sp, PackedFloat32Array([0.07, 0.05, 0.03, 0.015]), 5, 0.8, Color(1, 1, 1, 0), Callable(), true)
	# canopy: stacked frond rosettes (opaque-ish discs) + individual hanging fronds
	var layers := [[canopy_y - 0.3, 4.7, 0.2], [canopy_y + 0.45, 3.7, 0.9], [canopy_y + 1.0, 2.4, 1.7]]
	for li in layers.size():
		var Ly: Array = layers[li]
		_disc(disc, Vector3(top.x, float(Ly[0]), top.z), float(Ly[1]), 14 if lod == 0 else 9, 3 if lod == 0 else 2, float(Ly[2]), 0.55 + 0.2 * li, 1.0)
	if true:
		var nf := 112 if lod == 0 else 40
		for i in nf:
			var e: Array = limb_ends[i % limb_ends.size()]
			var lp: PackedVector3Array = e[0]
			var f0 := rnd.randf_range(0.55, 1.0)
			var origin: Vector3 = lp[int(f0 * (lp.size() - 1))]
			var th: float = float(e[1]) + rnd.randf_range(-0.8, 0.8)
			var out := Vector3(cos(th), 0.0, sin(th))
			var Lf := rnd.randf_range(1.6, 2.5)
			var fp := PackedVector3Array()
			var fw := PackedFloat32Array()
			var fn := 5 if lod == 0 else 3
			for s in fn:
				var f := float(s) / (fn - 1)
				fp.append(origin + out * (Lf * f) + Vector3(0, 0.35 * Lf * f - 0.55 * Lf * f * f, 0))
				fw.append(Lf * 0.32 * (0.5 + 0.5 * sin(PI * clampf(f * 0.85 + 0.1, 0.0, 1.0))) + 0.05)
			strip(fol, fp, fw, 0.08, 0.6, 1.0, nrm_fn, 0.7, 1.0, rnd.randf_range(-0.3, 0.3))
	var am := ArrayMesh.new()
	bark.surface(am, WorldMats.bark("deda"), true)
	disc.surface(am, WorldMats.foliage("deda_disc"), false)
	fol.surface(am, WorldMats.foliage("deda"), false)
	return am

## Dished rosette disc: ring grid with the frond rosette texture mapped radially.
static func _disc(a: Acc, centre: Vector3, R: float, sides: int, rings: int, rot: float, ao: float, flut: float) -> void:
	var grid: Array = []
	for j in rings + 1:
		var f := float(j) / rings
		var row := PackedInt32Array()
		for i in sides + 1:
			var th := TAU * i / sides + rot
			var dx := cos(th)
			var dz := sin(th)
			var rr := R * f
			var droop := -0.18 * R * f * f * f + 0.12 * R * (1.0 - f)
			var p := centre + Vector3(dx * rr, droop, dz * rr)
			var nn := Vector3(dx * f * 0.8, 1.0, dz * f * 0.8).normalized()
			var uvp := Vector2(0.5 + 0.5 * f * cos(TAU * i / sides), 0.5 + 0.5 * f * sin(TAU * i / sides))
			row.append(a.vert(p, nn, uvp, Color(lerpf(ao * 0.8, 1.0, f), flut, 0.0, 1.0)))
		grid.append(row)
	for j in rings:
		for i in sides:
			a.quad(grid[j][i], grid[j][i + 1], grid[j + 1][i + 1], grid[j + 1][i])

static func _deda_far() -> ArrayMesh:
	var bark := Acc.new()
	var fol := Acc.new()
	var pts := PackedVector3Array([_deda_axis(-0.3), _deda_axis(3.5), _deda_axis(7.0), _deda_axis(10.0)])
	tube(bark, pts, PackedFloat32Array([0.8, 0.5, 0.36, 0.28]), 6, 1.6, Color(1, 1, 1, 0), Callable(), true)
	var top := _deda_axis(DEDA_H)
	for li in 2:
		var R := 4.7 - li * 1.2
		var y := 9.7 + li * 0.7
		var grid: Array = []
		var seg := 10
		var ctr := fol.vert(Vector3(top.x, y + 0.25, top.z), Vector3.UP, Vector2(0.5, 0.5), Color(1, 0, 0, 1))
		var ring := PackedInt32Array()
		for i in seg + 1:
			var th := TAU * i / seg
			ring.append(fol.vert(Vector3(top.x + cos(th) * R, y - 0.45, top.z + sin(th) * R), Vector3(cos(th) * 0.7, 0.7, sin(th) * 0.7).normalized(), Vector2(0.5 + 0.5 * cos(th), 0.5 + 0.5 * sin(th)), Color(0.7, 0, 0, 1)))
		for i in seg:
			fol.tri(ctr, ring[i + 1], ring[i])
			var lower := fol.vert(Vector3(top.x + cos(TAU * (i + 0.5) / seg) * R * 0.8, y - 0.9, top.z + sin(TAU * (i + 0.5) / seg) * R * 0.8), Vector3.DOWN, Vector2(0.5, 0.5), Color(0.4, 0, 0, 1))
			fol.tri(ring[i], ring[i + 1], lower)
	var am := ArrayMesh.new()
	bark.surface(am, WorldMats.bark("deda"), true)
	fol.surface(am, WorldMats.foliage("far_deda"), false)
	return am

# ------------------------------------------------------------------ textured box (poles, decks, rails)
## UV in metres / tile on every face; tangent along the face's u axis.
static func box(a: Acc, centre: Vector3, size: Vector3, basis: Basis, tile: float, col := Color(1, 1, 1, 0)) -> void:
	var h := size * 0.5
	for k in 3:
		for sg in [-1.0, 1.0]:
			var nl := Vector3.ZERO
			nl[k] = sg
			var tl := Vector3.ZERO
			tl[(k + 1) % 3] = 1.0
			var bl := Vector3.ZERO
			bl[(k + 2) % 3] = 1.0
			var ht := h[(k + 1) % 3]
			var hb := h[(k + 2) % 3]
			var nw := (basis * nl).normalized()
			var tw := (basis * tl).normalized()
			var ids := PackedInt32Array()
			for sv in [-1.0, 1.0]:
				for su in [-1.0, 1.0]:
					var pl: Vector3 = nl * h[k] + tl * su * ht + bl * sv * hb
					var uvp := Vector2((su * ht + ht) / tile, (sv * hb + hb) / tile)
					ids.append(a.vert(centre + basis * pl, nw, uvp, col, tw))
			a.quad(ids[0], ids[1], ids[3], ids[2])

## Vertical card (flora): u across, v from the tip (0) down to the base (1) like the sprites. `lean` bends the tip.
static func vcard(a: Acc, base: Vector3, yaw: float, height: float, width: float, lean: Vector3, segs: int, fold: float, ao0: float, up_blend: float) -> void:
	var side := Vector3(cos(yaw), 0.0, sin(yaw))
	var face := Vector3(-sin(yaw), 0.0, cos(yaw))
	var first := a.v.size()
	for i in segs + 1:
		var t := float(i) / segs
		var c := base + Vector3(0, height * t, 0) + lean * (t * t)
		for k in 3:
			var sx := (float(k) - 1.0) * 0.5
			var p := c + side * (sx * width) + face * (fold * width * (1.0 - absf(sx) * 2.0) * t)
			var nn := (face * (1.0 - up_blend) + Vector3.UP * up_blend).normalized()
			a.vert(p, nn, Vector2(float(k) * 0.5, 1.0 - t), Color(lerpf(ao0, 1.0, t), t, 0.0, 1.0))
	for i in segs:
		for k in 2:
			var q := first + i * 3 + k
			a.quad(q, q + 1, q + 4, q + 3)

## Flora clumps made of crossed / fanned cards. kind: grass fern lavender flower_y flower_r wheat herb
static func flora(kind: String, lod := 0) -> ArrayMesh:
	var a := Acc.new()
	var rnd := RandomNumberGenerator.new()
	rnd.seed = hash(kind) & 0xFFFF
	var mat_kind := kind
	var count := 5
	var height := 0.5
	var width := 0.6
	var lean := 0.12
	var segs := 3
	match kind:
		"grass":
			count = 7; height = 0.6; width = 0.7; lean = 0.18
		"fern", "herb":
			mat_kind = "fern"
			count = 6; height = 0.5; width = 0.85; lean = 0.2
		"lavender":
			count = 5; height = 0.8; width = 0.62; lean = 0.08
		"flower_y", "flower_r":
			count = 4; height = 0.52; width = 0.55; lean = 0.08
		"wheat":
			count = 6; height = 0.95; width = 0.6; lean = 0.14
	if lod > 0:
		count = maxi(2, count / 2)
		segs = 2
	for i in count:
		var yaw := PI * i / count + rnd.randf_range(-0.2, 0.2)
		var ang := rnd.randf() * TAU
		var off := Vector3(cos(ang), 0.0, sin(ang)) * rnd.randf_range(0.0, 0.1)
		var lv := Vector3(cos(yaw + PI * 0.5 + rnd.randf_range(-1.0, 1.0)), 0.0, sin(yaw + PI * 0.5)) * (lean * rnd.randf_range(0.2, 1.0))
		vcard(a, off, yaw, height * rnd.randf_range(0.8, 1.1), width * rnd.randf_range(0.85, 1.1), lv, segs, 0.06, 0.55, 0.5)
	var am := ArrayMesh.new()
	a.surface(am, WorldMats.foliage(mat_kind), false)
	return am

# ------------------------------------------------------------------ fallen-log arch
## Semicircular log in the XY plane (apex y = radius), buried at both feet; bark UV tube plus broken-off branch stubs.
static func arch(radius: float, tube_r: float, mossy: bool, rings := 44, sides := 20) -> ArrayMesh:
	var a := Acc.new()
	var rnd := RandomNumberGenerator.new()
	rnd.seed = 1789 + int(radius * 10.0)
	var a_lo := deg_to_rad(-14.0)
	var a_hi := deg_to_rad(194.0)
	var pts := PackedVector3Array()
	var rad := PackedFloat32Array()
	for i in rings + 1:
		var f := float(i) / rings
		var th := lerpf(a_lo, a_hi, f)
		pts.append(Vector3(cos(th), sin(th), 0.0) * radius + Vector3(0, 0, 0.5 * sin(f * 9.0) + 0.3 * sin(f * 3.0)))
		rad.append(tube_r * (1.0 + 0.07 * sin(f * 23.0) + 0.1 * sin(f * 7.0) + 0.3 * exp(-f * 18.0) + 0.3 * exp(-(1.0 - f) * 18.0)))
	var lobe := func(_t: float, th: float, y: float) -> float:
		return 1.0 + 0.05 * sin(5.0 * th + y * 0.7) + 0.035 * sin(11.0 * th - y * 1.9) + 0.03 * sin(3.0 * th + y * 0.31)
	tube(a, pts, rad, sides, 3.0, Color(1, 1, 1, 0.5), lobe, true)
	# broken branch stubs along the upper half
	for i in 11:
		var f := rnd.randf_range(0.18, 0.82)
		var k := int(f * rings)
		var p := pts[k]
		var radial := Vector3(p.x, p.y, 0.0).normalized()
		var dirv := (radial * 0.8 + Vector3(0, 0, rnd.randf_range(-0.8, 0.8)) + Vector3(0, 0.3, 0)).normalized()
		var L := rnd.randf_range(1.0, 2.6)
		var r0 := rnd.randf_range(0.22, 0.4)
		var sp := PackedVector3Array()
		for s in 4:
			var t := float(s) / 3.0
			sp.append(p + radial * rad[k] * 0.8 + dirv * (L * t) + Vector3(0, -0.25 * L * t * t, 0))
		tube(a, sp, PackedFloat32Array([r0, r0 * 0.8, r0 * 0.6, r0 * 0.4]), 8, 1.2, Color(1, 1, 1, 0.5), Callable(), true)
	var am := ArrayMesh.new()
	a.surface(am, WorldMats.bark("arch_moss" if mossy else "arch"), true)
	return am
