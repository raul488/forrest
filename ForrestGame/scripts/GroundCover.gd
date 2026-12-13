class_name GroundCover
extends RefCounted
## Client-side ground cover (grass tufts in meadows, ferns in the forest): deterministic per chunk, read from the terrain mesh
## (splat weights + road offset), NOT part of WorldGen props / chunk_hash and without colliders.

const CELLS := 16                      # 4 m jittered cells per chunk side

## Returns {"grass": PackedFloat32Array, "fern": PackedFloat32Array} in the prop format x, y, z, yaw, scale.
static func scatter(rec: Dictionary) -> Dictionary:
	var key: Vector2i = rec["key"]
	var arrs := (rec["mesh"] as ArrayMesh).surface_get_arrays(0)
	var verts: PackedVector3Array = arrs[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = arrs[Mesh.ARRAY_TEX_UV]
	var cols: PackedColorArray = arrs[Mesh.ARRAY_COLOR]
	var out := {"grass": PackedFloat32Array(), "fern": PackedFloat32Array()}
	if verts.size() < 1089 or uvs.size() != verts.size():
		return out
	var V := WorldGen.N + 1
	var x0 := key.x * WorldGen.CHUNK
	var z0 := key.y * WorldGen.CHUNK
	var r := WorldGen.rng(key.x, key.y, 61)
	var plans: Array = rec["plans"]
	var grass := PackedFloat32Array()
	var fern := PackedFloat32Array()
	var cell := WorldGen.CHUNK / CELLS
	for j in CELLS:
		for i in CELLS:
			var x := x0 + (i + r.randf()) * cell
			var z := z0 + (j + r.randf()) * cell
			var roll := r.randf()
			var roll2 := r.randf()
			var yaw := r.randf() * TAU
			var sc := 0.75 + r.randf() * 0.7
			if sqrt(x * x + z * z) < WorldGen.SPAWN_FLAT + 8.0:
				continue
			var fx := (x - x0) / WorldGen.STEP
			var fz := (z - z0) / WorldGen.STEP
			var ci := clampi(int(fx), 0, V - 2)
			var cj := clampi(int(fz), 0, V - 2)
			var tx := fx - ci
			var tz := fz - cj
			var a := cj * V + ci
			var h := lerpf(lerpf(verts[a].y, verts[a + 1].y, tx), lerpf(verts[a + V].y, verts[a + V + 1].y, tx), tz)
			var rd := absf(lerpf(lerpf(uvs[a].x, uvs[a + 1].x, tx), lerpf(uvs[a + V].x, uvs[a + V + 1].x, tx), tz))
			var c := cols[a].lerp(cols[a + 1], tx).lerp(cols[a + V].lerp(cols[a + V + 1], tx), tz)
			if h < WorldGen.WATER + 0.6 or rd < 4.6 or c.b > 0.15 or c.g > 0.55:
				continue
			var blocked := false
			for pl: Dictionary in plans:
				if absf(x - float(pl["x"])) < float(pl["hx"]) + 4.0 and absf(z - float(pl["z"])) < float(pl["hz"]) + 4.0:
					blocked = true
					break
			if blocked:
				continue
			var meadow := c.r
			if roll < lerpf(0.30, 1.0, meadow):
				grass.append_array(PackedFloat32Array([x, h, z, yaw, sc * lerpf(0.8, 1.15, meadow)]))
			if roll2 < lerpf(0.30, 0.06, meadow):
				fern.append_array(PackedFloat32Array([x + 1.2, h, z + 0.7, yaw, sc * 1.1]))
	out["grass"] = grass
	out["fern"] = fern
	return out
