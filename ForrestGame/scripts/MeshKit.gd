class_name MeshKit
extends RefCounted
## Procedural low-poly meshes + collision shapes for the world props (all vertex-coloured, one shared material).
## Main thread only (caches resources).

static var _mesh_cache := {}
static var _shape_cache := {}
static var _mat: StandardMaterial3D

## kind -> collision: "cyl" (r, h) | "box" (unit size, burial fraction) | "" none ; shadow: cast shadows?
const KINDS := {
	"pine": {"col": "cyl", "r": 0.32, "h": 4.5, "shadow": true},
	"tree": {"col": "cyl", "r": 0.36, "h": 3.5, "shadow": true},
	"deda": {"col": "cyl", "r": 0.75, "h": 9.0, "shadow": true},
	"small_rock": {"col": "box", "size": Vector3(1.1, 0.8, 1.0), "shadow": false},
	"blocky_rock": {"col": "box", "size": Vector3(2.2, 1.6, 2.0), "shadow": true},
	"tall_rock": {"col": "box", "size": Vector3(1.6, 6.5, 1.6), "shadow": true},
	"big_rock": {"col": "box", "size": Vector3(6.0, 4.2, 5.5), "shadow": true},
	"ramp_rock": {"col": "ramp", "size": Vector3(8.0, 3.2, 10.0), "shadow": true},
	"lavender": {"col": "", "shadow": false},
	"flower_y": {"col": "", "shadow": false},
	"flower_r": {"col": "", "shadow": false},
	"wheat": {"col": "", "shadow": false},
	"herb": {"col": "", "shadow": false},
	"grass": {"col": "", "shadow": false},
	"fern": {"col": "", "shadow": false},
}

## Rock kinds: size, noise seed, base grid (cells per cube edge at the far LOD; near = x3), amplitude, extras, rock material variant.
const ROCKS := {
	"small_rock": {"size": Vector3(1.1, 0.8, 1.0), "seed": 1, "sub": 2, "amp": 0.28, "mat": "stone_a", "strata": 0.4},
	"blocky_rock": {"size": Vector3(2.2, 1.6, 2.0), "seed": 2, "sub": 3, "amp": 0.16, "mat": "block", "strata": 0.8},
	"tall_rock": {"size": Vector3(1.6, 6.5, 1.6), "seed": 3, "sub": 4, "amp": 0.14, "mat": "stone_b", "strata": 1.0},
	"big_rock": {"size": Vector3(6.0, 4.2, 5.5), "seed": 4, "sub": 5, "amp": 0.2, "mat": "stone_a", "strata": 0.6},
	"ramp_rock": {"size": Vector3(8.0, 3.2, 10.0), "seed": 5, "sub": 5, "amp": 0.1, "mat": "stone_b", "strata": 0.5, "ramp": true},
}

static func material() -> StandardMaterial3D:
	if _mat == null:
		_mat = StandardMaterial3D.new()
		_mat.vertex_color_use_as_albedo = true
		_mat.roughness = 1.0
		_mat.cull_mode = BaseMaterial3D.CULL_BACK
	return _mat

## Level-of-detail table per kind: [lod mesh index, visibility begin, visibility end (0 = world detail range), minimum chunk tier].
## Chunk tier: 2 = within 1 chunk of the focus (split into 32 m cells, every LOD), 1 = 2 chunks away (cells, mid + far), 0 = beyond (far only).
## begin = previous end + fade margin so the dithered cross-fade [end, end + margin] of one LOD is the fade-in of the next.
const FADE := 8.0
const LODS := {
	"pine": [[0, 0.0, 50.0, 2], [1, 58.0, 120.0, 1], [2, 128.0, 0.0, 0]],
	"tree": [[0, 0.0, 50.0, 2], [1, 58.0, 120.0, 1], [2, 128.0, 0.0, 0]],
	"deda": [[0, 0.0, 56.0, 2], [1, 64.0, 130.0, 1], [2, 138.0, 0.0, 0]],
	"small_rock": [[0, 0.0, 70.0, 1], [1, 78.0, 0.0, 0]],
	"blocky_rock": [[0, 0.0, 80.0, 1], [1, 88.0, 0.0, 0]],
	"tall_rock": [[0, 0.0, 90.0, 1], [1, 98.0, 0.0, 0]],
	"big_rock": [[0, 0.0, 100.0, 1], [1, 108.0, 0.0, 0]],
	"ramp_rock": [[0, 0.0, 100.0, 1], [1, 108.0, 0.0, 0]],
	"lavender": [[0, 0.0, 70.0, 1]],
	"flower_y": [[0, 0.0, 60.0, 1]],
	"flower_r": [[0, 0.0, 60.0, 1]],
	"wheat": [[0, 0.0, 70.0, 1]],
	"herb": [[0, 0.0, 60.0, 1]],
	"grass": [[0, 0.0, 55.0, 1]],
	"fern": [[0, 0.0, 55.0, 1]],
}

static func lods_for(kind: String) -> Array:
	return LODS.get(kind, [[0, 0.0, 0.0, 0]])

## True if the mesh carries its own surface materials (the MultiMesh must not use the shared vertex-colour override).
static func own_material(kind: String) -> bool:
	return LODS.has(kind)

static func lod_mesh(kind: String, lod: int) -> ArrayMesh:
	var key := "%s#%d" % [kind, lod]
	if _mesh_cache.has(key):
		return _mesh_cache[key]
	var m: ArrayMesh
	match kind:
		"pine": m = TreeGen.pine(lod)
		"tree": m = TreeGen.tree(lod)
		"deda": m = TreeGen.deda(lod)
		"small_rock", "blocky_rock", "tall_rock", "big_rock", "ramp_rock":
			var r: Dictionary = ROCKS[kind]
			var sub: int = r["sub"]
			m = RockGen.build(r["size"], r["seed"], clampi(sub * 3, 6, 24) if lod == 0 else maxi(3, sub), r["amp"], [], r.get("ramp", false), r["strata"], WorldMats.rock(r["mat"]))
		"lavender", "flower_y", "flower_r", "wheat", "herb", "grass", "fern": m = TreeGen.flora(kind, lod)
		_: m = mesh_for(kind)
	_mesh_cache[key] = m
	return m

static func mesh_for(kind: String) -> ArrayMesh:
	if LODS.has(kind):
		return lod_mesh(kind, 0)
	if _mesh_cache.has(kind):
		return _mesh_cache[kind]
	return _cache(kind, MeshBuilder.new().build())          # unknown kind: empty mesh

static func _cache(kind: String, m: ArrayMesh) -> ArrayMesh:
	_mesh_cache[kind] = m
	return m

## Collision shape for one instance of `kind` at `scale`; returns {shape, offset_y} or {} (cached by rounded scale).
static func shape_for(kind: String, scale: float) -> Dictionary:
	var info: Dictionary = KINDS[kind]
	var col: String = info["col"]
	if col == "":
		return {}
	var key := "%s_%d" % [kind, roundi(scale * 8.0)]
	if _shape_cache.has(key):
		return _shape_cache[key]
	var s: Shape3D
	var off := 0.0
	if col == "cyl":
		var cs := CylinderShape3D.new()
		cs.radius = float(info["r"]) * scale
		cs.height = float(info["h"]) * scale
		s = cs
		off = cs.height * 0.5
	elif col == "box":
		var bs := BoxShape3D.new()
		bs.size = (info["size"] as Vector3) * scale * 0.88
		s = bs
		off = bs.size.y * 0.5 - 0.1 * scale
	else:   # ramp: convex hull of the visual
		var m := mesh_for(kind)
		s = m.create_convex_shape(true, true)
		off = 0.0
	var res := {"shape": s, "off": off}
	_shape_cache[key] = res
	return res

## Detailed rock, base at y=0 (buried 12 %). `flat` = unit-cube face normals kept undisplaced (tunnel walls).
## subdiv = base grid cells per cube edge (rendered x3), mat = WorldMats.rock variant ("" picks stone_a / mossy).
static func rock(size: Vector3, seed: int, subdiv: int, amp: float, _base := Color(0.4, 0.4, 0.38), flat := [], ramp := false, mossy := false, mat := "") -> ArrayMesh:
	var variant := mat if mat != "" else ("mossy" if mossy else "stone_a")
	return RockGen.build(size, seed, clampi(subdiv * 3, 6, 26), amp, flat, ramp, 0.6, WorldMats.rock(variant))

## Fallen-log arch: bark-textured tube along a semicircle in the XY plane (apex y = radius), buried at both feet.
static func arch(radius: float, tube: float, mossy: bool) -> ArrayMesh:
	return TreeGen.arch(radius, tube, mossy)

static func arch_shapes(radius: float, tube: float) -> Array:
	var out := []
	var segs := 14
	var a_lo := deg_to_rad(-10.0)
	var a_hi := deg_to_rad(190.0)
	for i in segs:
		var t0 := lerpf(a_lo, a_hi, float(i) / segs)
		var t1 := lerpf(a_lo, a_hi, float(i + 1) / segs)
		var p0 := Vector3(cos(t0), sin(t0), 0) * radius
		var p1 := Vector3(cos(t1), sin(t1), 0) * radius
		var cs := CylinderShape3D.new()
		cs.radius = tube * 0.95
		cs.height = p0.distance_to(p1) + 0.4
		# cylinder axis is local Y; rotate it onto the segment direction
		var dir := (p1 - p0).normalized()
		var basis := Basis(Quaternion(Vector3.UP, dir))
		out.append({"shape": cs, "xf": Transform3D(basis, (p0 + p1) * 0.5)})
	return out
