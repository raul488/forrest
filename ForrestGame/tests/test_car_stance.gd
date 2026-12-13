extends SceneTree
## Fiat stance: every wheel mesh's axle runs along X (the source model had the fronts baked 20 deg steered), the
## assembled car settles level on flat ground (per-axle spring rates), and a full-throttle standing start lifts the nose
## only a little (anti-squat), so the front wheels stay in their arches. Run:
##   godot --headless --path ForrestGame --fixed-fps 60 -s tests/test_car_stance.gd
var v
var t := 0.0
var fails := 0
var passed := 0
var peak := 0.0
var front_max := 0.0

func check(ok: bool, what: String) -> void:
	if ok:
		passed += 1
		print("  ok   ", what)
	else:
		fails += 1
		print("  FAIL ", what)

func _init() -> void:
	var inst: Node = load("res://scripts/Vehicle.gd").GLB.instantiate()
	var sk: Skeleton3D = inst.find_child("Skeleton3D", true, false)
	for nm in ["Wheel_FL", "Wheel_FR", "Wheel_RL", "Wheel_RR"]:
		var mi: MeshInstance3D = sk.get_node(nm)
		var pts := PackedVector3Array()
		for s in mi.mesh.get_surface_count():
			pts.append_array(mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX])
		var c := Vector3()
		for p in pts:
			c += p
		c /= pts.size()
		# a straight wheel is symmetric about the axle: no X/Z or X/Y covariance
		var xx := 0.0; var zz := 0.0; var xz := 0.0; var xy := 0.0
		for p in pts:
			var d := p - c
			xx += d.x * d.x; zz += d.z * d.z; xz += d.x * d.z; xy += d.x * d.y
		var yaw := rad_to_deg(0.5 * atan2(2.0 * xz, zz - xx))
		check(absf(yaw) < 1.0, "%s axle along X (yaw %.2f deg)" % [nm, yaw])
		check(absf(xy) / pts.size() < 2e-5, "%s not cambered" % nm)
	inst.free()
	var g := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(100, 1, 100)
	cs.shape = b
	g.add_child(cs)
	g.position.y = -0.5
	root.add_child(g)
	v = load("res://scripts/Vehicle.gd").new()
	v.start_assembled = true
	root.add_child(v)
	v.position = Vector3(0, 0.75, 0)

func _physics_process(dt: float) -> bool:
	t += dt
	if t > 4.0 and t - dt <= 4.0:
		check(absf(v.rotation_degrees.x) < 0.3, "assembled car rests level (pitch %.2f deg)" % v.rotation_degrees.x)
		check(absf(v.ext[0] - v.ext[2]) < 0.01, "front and rear springs sit at the same height (%.3f / %.3f)" % [v.ext[0], v.ext[2]])
		v.engine_on = true
		v.control_from_input = false
		v.throttle = 1.0
	if t > 4.0:
		peak = maxf(peak, v.rotation_degrees.x)
		front_max = maxf(front_max, v.ext[0])
	if t > 7.0:
		check(v.speed_kmh() > 25.0, "car pulls away (%.1f km/h after 3 s)" % v.speed_kmh())
		check(peak < 3.0, "nose lifts under 3 deg on a full-throttle start (peak %.2f deg)" % peak)
		check(front_max < 0.30, "front wheels droop under 5 cm (spring %.3f m, rest 0.25)" % front_max)
		print("== %d passed, %d failed" % [passed, fails])
		quit(1 if fails > 0 else 0)
	return false
