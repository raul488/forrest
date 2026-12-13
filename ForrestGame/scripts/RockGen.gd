class_name RockGen
extends RefCounted
## Detailed boulders: a rounded cube displaced by three noise octaves (fbm + ridged crags + strata terraces), welded across
## the cube faces and smooth-shaded. Texturing is triplanar in shaders/rock.gdshader (no UVs needed).
## Vertex colour: rgb = brightness (noise x strata bands x ground shadow), a = moss bias.

## size: bounding box; res: grid cells per cube edge; amp: displacement; flat: face directions kept undisplaced (tunnel walls);
## ramp: slope the top (ramp rock); strata: terrace strength.
static func build(size: Vector3, seed: int, res: int, amp: float, flat: Array, ramp: bool, strata: float, mat: Material) -> ArrayMesh:
	var n1 := FastNoiseLite.new()
	n1.seed = seed * 7919 + 13
	n1.frequency = 0.9
	n1.noise_type = FastNoiseLite.TYPE_SIMPLEX
	var n2 := FastNoiseLite.new()
	n2.seed = seed * 104729 + 5
	n2.frequency = 2.6
	n2.noise_type = FastNoiseLite.TYPE_SIMPLEX
	var n3 := FastNoiseLite.new()
	n3.seed = seed * 31337 + 7
	n3.frequency = 1.5
	n3.noise_type = FastNoiseLite.TYPE_SIMPLEX
	n3.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	n3.fractal_octaves = 2
	var dirs := [Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN, Vector3.BACK, Vector3.FORWARD]
	var shifty := size.y * 0.5 - size.y * 0.12
	var weld := {}
	var P := PackedVector3Array()
	var Cc := PackedColorArray()
	var idx := PackedInt32Array()
	var detail := clampf(float(res) / 24.0, 0.35, 1.0)      # fine octaves fade out on coarse (far) meshes
	for d: Vector3 in dirs:
		var u := Vector3(d.y, d.z, d.x)
		var vv := d.cross(u)
		var ids := PackedInt32Array()
		ids.resize((res + 1) * (res + 1))
		for j in res + 1:
			for i in res + 1:
				var s := -1.0 + 2.0 * i / res
				var t := -1.0 + 2.0 * j / res
				var c := d + u * s + vv * t
				var key := Vector3i(roundi(c.x * 500.0), roundi(c.y * 500.0), roundi(c.z * 500.0))
				if weld.has(key):
					ids[j * (res + 1) + i] = weld[key]
					continue
				var w := 1.0
				for f in flat:
					if c.dot(f) > 0.999:
						w = 0.0
				var q := c.lerp(c.normalized(), 0.42)          # rounded cube
				if ramp and q.y > 0.0:
					q.y = lerpf(-0.85, 1.0, (q.z + 1.0) * 0.5)
				var nz := n1.get_noise_3d(c.x * 1.6, c.y * 1.6, c.z * 1.6) * 0.62
				nz += n2.get_noise_3d(c.x * 2.3, c.y * 2.3, c.z * 2.3) * 0.26 * detail
				nz -= n3.get_noise_3d(c.x * 1.4, c.y * 1.4, c.z * 1.4) * 0.28 * detail
				q = q * (1.0 + amp * nz * w)
				if strata > 0.0:
					q.y += strata * w * 0.035 * sin(q.y * 7.0 + n1.get_noise_3d(c.x * 0.8, c.y * 0.8, c.z * 0.8) * 2.5)
				var pos := Vector3(q.x * size.x * 0.5, q.y * size.y * 0.5 + shifty, q.z * size.z * 0.5)
				var shade := 0.84 + 0.3 * (n1.get_noise_3d(c.x * 1.1, c.y * 1.1, c.z * 1.1) * 0.5 + 0.5)
				if strata > 0.0:
					shade *= 1.0 + 0.1 * strata * sin(q.y * 11.0 + 1.0)
				shade *= lerpf(0.72, 1.0, smoothstep(-0.1, 0.35, pos.y / maxf(size.y, 0.01) + 0.12))
				var moss_bias := n2.get_noise_3d(c.x * 1.3 + 9.0, c.y * 1.3, c.z * 1.3) * 0.5 + 0.5
				var id := P.size()
				P.append(pos)
				Cc.append(Color(shade, shade, shade, moss_bias))
				weld[key] = id
				ids[j * (res + 1) + i] = id
		for j in res:
			for i in res:
				var a := ids[j * (res + 1) + i]
				var b := ids[j * (res + 1) + i + 1]
				var e := ids[(j + 1) * (res + 1) + i + 1]
				var f2 := ids[(j + 1) * (res + 1) + i]
				_tri(idx, P, a, b, e, Vector3(0, shifty, 0))
				_tri(idx, P, a, e, f2, Vector3(0, shifty, 0))
	var N := PackedVector3Array()
	N.resize(P.size())
	for i in range(0, idx.size(), 3):
		var fn := (P[idx[i + 1]] - P[idx[i]]).cross(P[idx[i + 2]] - P[idx[i]])
		for k in 3:
			N[idx[i + k]] -= fn          # front faces are clockwise: the outward normal is minus the right-hand cross product
	for i in N.size():
		N[i] = N[i].normalized() if N[i].length_squared() > 1e-12 else Vector3.UP
	var am := ArrayMesh.new()
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = P
	arr[Mesh.ARRAY_NORMAL] = N
	arr[Mesh.ARRAY_COLOR] = Cc
	arr[Mesh.ARRAY_INDEX] = idx
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	am.surface_set_material(0, mat)
	return am

## Appends a triangle wound clockwise as seen from outside (rocks are star-shaped around `centre`).
static func _tri(idx: PackedInt32Array, P: PackedVector3Array, a: int, b: int, c: int, centre: Vector3) -> void:
	if a == b or b == c or a == c:
		return
	var cr := (P[b] - P[a]).cross(P[c] - P[a])
	if cr.length_squared() < 1e-14:
		return
	if cr.dot((P[a] + P[b] + P[c]) / 3.0 - centre) > 0.0:
		idx.append_array(PackedInt32Array([a, c, b]))
	else:
		idx.append_array(PackedInt32Array([a, b, c]))
