extends SceneTree
## Authored weapon + ammo GLBs (assets/parts/<id>.glb, built by assets_source/build_weapons.py), checked headless:
## exists, ONE mesh, <= 2 materials, albedo+normal+roughness textures, tri budget, length range, long axis = Z with the
## muzzle at -Z (guns / sledgehammer head), vertex tint switched on by PartVisual, Data size == real AABB, collision offset.
## Prints "ok  ..." / "FAIL ..." and ends with quit().   Run: godot --headless --path ForrestGame -s tests/test_weapon_models.gd
const IDS := {   # id: [min length, max length, max materials, max tris, is_gun_or_hammer]
	"glock17": [0.17, 0.24, 2, 12000, true], "revolver": [0.26, 0.36, 2, 12000, true], "remington870": [0.90, 1.10, 2, 12000, true],
	"scorpion": [0.40, 0.52, 2, 12000, true], "rpg": [0.90, 1.35, 2, 12000, true], "sledgehammer": [0.80, 0.95, 2, 12000, true],
	"ammo_glock": [0.10, 0.16, 2, 3500, false], "ammo_revolver": [0.06, 0.12, 2, 3500, false], "ammo_shells": [0.05, 0.12, 2, 3500, false],
	"ammo_scorpion": [0.15, 0.22, 2, 3500, false], "ammo_rpg": [0.30, 0.80, 2, 3500, false],
}
var fails := 0

func _init() -> void:
	for id: String in IDS:
		check(id, IDS[id])
	print("DONE fails=%d" % fails)
	quit(1 if fails > 0 else 0)

func report(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
	print(("ok  " if ok else "FAIL ") + msg)

func _xf_aabb(root: Node3D, mi: MeshInstance3D) -> AABB:
	var t := Transform3D.IDENTITY
	var n: Node = mi
	while n != null:
		if n is Node3D:
			t = (n as Node3D).transform * t
		n = n.get_parent()
	return t * mi.get_aabb()

func check(id: String, lim: Array) -> void:
	var path := "res://assets/parts/%s.glb" % id
	if not ResourceLoader.exists(path):
		report(false, "%s: missing %s" % [id, path])
		return
	var root := PartVisual.build(id)     # same path the game uses (also flips vertex-colour albedo on)
	var ms := root.find_children("*", "MeshInstance3D", true, false)
	var box := AABB()
	var first := true
	var tris := 0
	var mats := {}
	var textured := true
	var tinted := true
	for mi: MeshInstance3D in ms:
		var a := _xf_aabb(root, mi)
		box = a if first else box.merge(a)
		first = false
		for s in mi.mesh.get_surface_count():
			var arr := mi.mesh.surface_get_arrays(s)
			tris += (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
			var m := mi.mesh.surface_get_material(s) as BaseMaterial3D
			mats[m.resource_name if m else "none"] = true
			if m == null or m.albedo_texture == null or m.normal_texture == null or m.roughness_texture == null:
				textured = false
			if m == null or not m.vertex_color_use_as_albedo or arr[Mesh.ARRAY_COLOR] == null:
				tinted = false
	var sz := box.size
	var long_dim: float = maxf(sz.z, sz.x)
	if not bool(lim[4]):
		long_dim = maxf(long_dim, sz.y)   # magazines stand upright
	report(ms.size() == 1, "%s: one mesh (%d)" % [id, ms.size()])
	report(long_dim >= lim[0] and long_dim <= lim[1], "%s: length %.3f in [%.2f..%.2f]  size=(%.3f %.3f %.3f) pos=(%.3f %.3f %.3f)" % [id, long_dim, lim[0], lim[1], sz.x, sz.y, sz.z, box.position.x, box.position.y, box.position.z])
	if bool(lim[4]):
		report(sz.z >= sz.x and sz.z >= sz.y * 0.5, "%s: long axis is Z" % id)
		report(-box.position.z > box.end.z, "%s: muzzle/head towards -Z (fwd %.3f > back %.3f)" % [id, -box.position.z, box.end.z])
	report(mats.size() <= lim[2], "%s: %d materials %s" % [id, mats.size(), str(mats.keys())])
	report(textured, "%s: albedo + normal + roughness textures" % id)
	report(tinted, "%s: vertex tint on every surface" % id)
	report(tris <= lim[3], "%s: %d tris" % [id, tris])
	var d := Data.item_def(id)
	var ds: Vector3 = d.get("size", Vector3.ZERO)
	report(absf(ds.x - sz.x) < 0.012 and absf(ds.y - sz.y) < 0.012 and absf(ds.z - sz.z) < 0.012, "%s: Data size (%.3f %.3f %.3f) matches model AABB" % [id, ds.x, ds.y, ds.z])
	var cs := PartVisual.collision_shape(id)
	var want := box.get_center()
	report(cs.position.distance_to(want) < 0.01, "%s: collision centred on the model (%.3f %.3f %.3f)" % [id, cs.position.x, cs.position.y, cs.position.z])
	cs.free()
	root.free()
