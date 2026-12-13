class_name Bike
extends Part
## Bicycle frame. Carry a rim to a wheel slot and press E, then a tyre onto that rim; with both wheels on it stands
## on its own (two raycast wheels + an upright spring) and Q gets you on: W/S pedal and brake, A/D steer, Shift sprints.

const SLOTS := {"front": Vector3(0.0, 0.07, -0.55), "rear": Vector3(0.0, 0.07, 0.55)}
const WHEEL_R := 0.34
const REST := 0.36
const K := 22000.0
const RIDER_KG := 75.0
const WHEELBASE := 1.1
const HEAD := Vector3(0.0, 0.5, -0.41)     # steering axis pivot

var rider: Node3D
var _vis: Node3D
var _steer: Node3D                         # fork + bars + front wheel, turns about the head tube
var _cranks: Node3D
var _wheel_nodes := {}                     # slot -> {"root": Node3D, "spin": Node3D, "rim": Node3D, "tyre": Node3D}
var _steer_angle := 0.0
var _contact := false

func complete() -> bool:
	return int(extra.get("front", 0)) == 2 and int(extra.get("rear", 0)) == 2

func total_mass() -> float:
	var m := base_mass()
	for s in SLOTS:
		var n := int(extra.get(s, 0))
		m += (float(Data.item_def("bike_rim").mass) if n >= 1 else 0.0) + (float(Data.item_def("bike_tyre").mass) if n >= 2 else 0.0)
	return m + (RIDER_KG if rider != null else 0.0)

func set_state(st: Dictionary) -> void:
	super.set_state(st)
	_refresh()

# ------------------------------------------------------------------ assembly
## Which empty slot the held rim/tyre is next to ("" = none).
func fit_slot(p: Part) -> String:
	var want := 1 if p.part_id == "bike_rim" else (2 if p.part_id == "bike_tyre" else 0)
	var best := ""
	var bd := 1.3
	if want == 0:
		return best
	for s in SLOTS:
		if int(extra.get(s, 0)) == want - 1:
			var d := to_global(SLOTS[s]).distance_to(p.global_position)
			if d < bd:
				bd = d
				best = s
	return best

func fit(slot: String, p: Part) -> String:
	extra[slot] = int(extra.get(slot, 0)) + 1
	_refresh()
	var what := "rim" if p.part_id == "bike_rim" else "tyre"
	if complete():
		return "Fitted the %s. The bicycle is complete: Q to ride (W/S pedal and brake, A/D steer)" % what
	return "Fitted the %s on the %s wheel" % [what, slot]

func get_prompt(player: Node) -> String:
	if complete():
		return "[Q] ride   [F] pick up   [LMB hold] drag"
	return super.get_prompt(player) + "   (rims, then tyres, go on with [E])"

func _refresh() -> void:
	if _vis == null:
		return
	for s in SLOTS:
		var n := int(extra.get(s, 0))
		var w: Dictionary = _wheel_nodes[s]
		w.root.visible = n >= 1
		w.tyre.visible = n >= 2
	refresh_mass()
	if complete():
		add_to_group("bikes_ready")
	else:
		remove_from_group("bikes_ready")

# ------------------------------------------------------------------ body
func _m(id: String, tint: Color, metal := 0.0, tile := 0.6) -> StandardMaterial3D:
	if Mats.has(id):
		return Mats.pbr(id, tile, tint, true, false, metal)
	var m := StandardMaterial3D.new()
	m.albedo_color = tint
	m.metallic = metal
	m.roughness = 0.6
	return m

func _tube(parent: Node3D, a: Vector3, b: Vector3, r: float, mat: Material, segs := 14) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = a.distance_to(b)
	cm.radial_segments = segs
	cm.rings = 1
	mi.mesh = cm
	mi.material_override = mat
	var dir := (b - a).normalized()
	mi.transform = Transform3D(Basis(Quaternion(Vector3.UP, dir)), (a + b) * 0.5)
	parent.add_child(mi)
	return mi

func _build_body() -> void:
	add_to_group("bikes")
	_vis = Node3D.new()
	_vis.name = "Visual"
	add_child(_vis)
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(0.12, 0.7, 1.3)
	cs.shape = sh
	cs.position = Vector3(0, 0.18, 0)
	add_child(cs)
	var paint := _m("PaintedMetal004", Color(0.12, 0.32, 0.65), 0.35, 0.5)
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.7, 0.71, 0.74)
	steel.metallic = 0.85
	steel.roughness = 0.32
	var rubber := _m("Rubber004", Color(0.85, 0.85, 0.85), 0.0, 0.3)
	var leather := _m("Leather037", Color(0.7, 0.55, 0.45), 0.0, 0.3)
	var bb := Vector3(0, 0, 0.03)
	var seat := Vector3(0, 0.47, 0.17)
	var head_top := HEAD + Vector3(0, 0.03, 0.0)
	var head_bot := Vector3(0, 0.41, -0.43)
	var rear := SLOTS["rear"] as Vector3
	var front := SLOTS["front"] as Vector3
	# main triangle + stays
	_tube(_vis, seat, head_top, 0.017, paint)        # top tube
	_tube(_vis, bb, head_bot, 0.021, paint)          # down tube
	_tube(_vis, bb, seat + Vector3(0, 0.05, 0.012), 0.017, paint)   # seat tube
	_tube(_vis, head_bot, head_top, 0.025, paint)    # head tube
	for sx in [-0.055, 0.055]:
		_tube(_vis, bb + Vector3(sx * 0.2, 0, 0), rear + Vector3(sx, 0, 0), 0.012, paint)       # chain stays
		_tube(_vis, seat, rear + Vector3(sx, 0, 0), 0.010, paint)                                # seat stays
	_tube(_vis, seat, seat + Vector3(0, 0.1, 0.03), 0.014, steel)   # seat post
	# saddle
	var sd := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.5
	sm.height = 1.0
	sm.radial_segments = 20
	sm.rings = 10
	sd.mesh = sm
	sd.scale = Vector3(0.15, 0.06, 0.27)
	sd.position = seat + Vector3(0, 0.12, 0.04)
	sd.material_override = leather
	_vis.add_child(sd)
	# front end: pivots about the head tube
	_steer = Node3D.new()
	_steer.position = HEAD
	_vis.add_child(_steer)
	var fork_top := Vector3(0, 0.04, 0.0)
	var fork_axle := front - HEAD
	for sx in [-0.05, 0.05]:
		_tube(_steer, fork_top + Vector3(sx, 0, 0), fork_axle + Vector3(sx, 0, 0), 0.011, steel)
	_tube(_steer, fork_top + Vector3(-0.05, 0, 0), fork_top + Vector3(0.05, 0, 0), 0.012, steel)   # crown
	_tube(_steer, Vector3(0, -0.02, 0), Vector3(0, 0.1, -0.02), 0.012, steel)                        # steerer + stem
	_tube(_steer, Vector3(-0.28, 0.12, -0.04), Vector3(0.28, 0.12, -0.04), 0.011, steel)            # bars
	for sx in [-0.28, 0.28]:
		_tube(_steer, Vector3(sx, 0.12, -0.04), Vector3(sx, 0.12, 0.07), 0.016, rubber, 10)         # grips
		_tube(_steer, Vector3(sx, 0.12, -0.04), Vector3(sx * 0.93, 0.09, -0.12), 0.009, steel, 8)   # brake levers
	# crank set + pedals
	_cranks = Node3D.new()
	_cranks.position = bb
	_vis.add_child(_cranks)
	_tube(_cranks, Vector3(-0.07, 0, 0), Vector3(0.07, 0, 0), 0.02, steel)
	_tube(_cranks, Vector3(0.075, 0, 0), Vector3(0.075, -0.17, 0), 0.01, steel, 8)
	_tube(_cranks, Vector3(-0.075, 0, 0), Vector3(-0.075, 0.17, 0), 0.01, steel, 8)
	for pd in [[0.1, -0.17], [-0.1, 0.17]]:
		var pm := MeshInstance3D.new()
		var pb := BoxMesh.new()
		pb.size = Vector3(0.07, 0.015, 0.1)
		pm.mesh = pb
		pm.position = Vector3(pd[0], pd[1], 0)
		pm.material_override = rubber
		_cranks.add_child(pm)
	var ring := MeshInstance3D.new()
	var rc := CylinderMesh.new()
	rc.top_radius = 0.085
	rc.bottom_radius = 0.085
	rc.height = 0.006
	rc.radial_segments = 32
	ring.mesh = rc
	ring.rotation.z = PI * 0.5
	ring.position = Vector3(0.05, 0, 0)
	ring.material_override = steel
	_cranks.add_child(ring)
	# wheels (rim + tyre meshes appear as they are fitted)
	for s in SLOTS:
		var p: Vector3 = SLOTS[s]
		var root := Node3D.new()
		(_steer if s == "front" else _vis).add_child(root)
		root.position = (p - HEAD) if s == "front" else p
		var spin := Node3D.new()
		root.add_child(spin)
		var rim := Node3D.new()
		spin.add_child(rim)
		var tyre := Node3D.new()
		spin.add_child(tyre)
		var rm := MeshInstance3D.new()
		var rt := TorusMesh.new()
		rt.inner_radius = 0.255
		rt.outer_radius = 0.285
		rt.rings = 48
		rt.ring_segments = 12
		rm.mesh = rt
		rm.rotation.z = PI * 0.5
		rm.material_override = steel
		rim.add_child(rm)
		var hub := MeshInstance3D.new()
		var hc := CylinderMesh.new()
		hc.top_radius = 0.03
		hc.bottom_radius = 0.03
		hc.height = 0.11
		hc.radial_segments = 14
		hub.mesh = hc
		hub.rotation.z = PI * 0.5
		hub.material_override = steel
		rim.add_child(hub)
		for i in 18:
			var a := TAU * float(i) / 18.0
			var dir := Vector3(0, cos(a), sin(a))
			var off := Vector3(0.012 if i % 2 == 0 else -0.012, 0, 0)
			_tube(rim, off + dir * 0.03, dir * 0.262, 0.0013, steel, 4)
		var tm := MeshInstance3D.new()
		var tt := TorusMesh.new()
		tt.inner_radius = 0.272
		tt.outer_radius = 0.34
		tt.rings = 56
		tt.ring_segments = 16
		tm.mesh = tt
		tm.rotation.z = PI * 0.5
		tm.material_override = rubber
		tyre.add_child(tm)
		_wheel_nodes[s] = {"root": root, "spin": spin, "rim": rim, "tyre": tyre}
	_refresh()

# ------------------------------------------------------------------ physics
func _physics_process(dt: float) -> void:
	if carried or freeze or not is_inside_tree() or not complete():
		return
	var space := get_world_3d().direct_space_state
	var xf := global_transform
	var up := xf.basis.y
	var right := xf.basis.x
	var fwd := -xf.basis.z
	var normal_sum := Vector3.ZERO
	var hits := 0
	var speed := linear_velocity.dot(fwd)
	var steer := 0.0
	var throttle := 0.0
	var sprint := false
	if rider != null:
		steer = Input.get_axis("steer_left", "steer_right")
		throttle = Input.get_axis("brake_reverse", "accelerate")
		sprint = Input.is_action_pressed("sprint")
	var lock := 0.36 * clampf(1.0 - absf(speed) / 14.0, 0.25, 1.0)
	_steer_angle = lerpf(_steer_angle, -steer * lock, clampf(8.0 * dt, 0.0, 1.0))
	_steer.rotation.y = _steer_angle
	for s in SLOTS:
		var mount := xf * (SLOTS[s] as Vector3)
		var q := PhysicsRayQueryParameters3D.create(mount, mount - up * (REST + 0.2), Data.L_WORLD | Data.L_STRUCT)
		q.exclude = [get_rid()]
		var hit := space.intersect_ray(q)
		var w: Dictionary = _wheel_nodes[s]
		if hit.is_empty():
			continue
		var dist := mount.distance_to(hit.position)
		normal_sum += hit.normal
		hits += 1
		var arm: Vector3 = hit.position - global_position
		var pv := linear_velocity + angular_velocity.cross(arm)
		var c := 0.4 * 2.0 * sqrt(K * mass * 0.5)
		var f := maxf(K * (REST - dist) - c * pv.dot(up), 0.0)
		apply_force(up * f, mount - global_position)
		# wheel heading: the front wheel follows the fork
		var wf := fwd.rotated(up, _steer_angle) if s == "front" else fwd
		var wr := wf.cross(up) * -1.0
		var vl := pv.dot(wr)
		var side := clampf(-vl * mass * 0.5 / dt, -1.3 * f, 1.3 * f)
		var drive := 0.0
		if s == "rear" and rider != null:
			var target := (11.0 if sprint else 7.0) * throttle if throttle > 0.0 else 0.0
			drive = clampf((target - speed) * mass * 2.0, -mass * 4.0, mass * 3.0)
			if throttle < 0.0:
				drive = -clampf(speed, -1.0, 1.0) * mass * 6.0 * -throttle     # brakes
		var rolling := -pv.dot(wf) * mass * (0.012 if rider != null else 0.08)
		apply_force(wr * side + fwd * (drive + rolling), hit.position - global_position)
		(w.spin as Node3D).rotate_x(-pv.dot(wf) * dt / WHEEL_R)
	_contact = hits > 0
	if hits == 0:
		return
	# stay upright: spring the bike's up vector toward the ground normal (no tipping over, even riderless)
	var target_up := (normal_sum / float(hits)).normalized()
	var inertia := mass * 0.2
	var err := up.cross(target_up)
	var w_perp := angular_velocity - up * angular_velocity.dot(up)
	apply_torque(inertia * (err * 70.0 - w_perp * 11.0))
	# steering: bicycle model yaw rate about the bike's own up axis
	if rider != null:
		var yaw_t := speed * tan(_steer_angle) / WHEELBASE
		apply_torque(up * inertia * (yaw_t - angular_velocity.dot(up)) * 12.0)
		_cranks.rotate_x(-speed * dt * 2.2)
