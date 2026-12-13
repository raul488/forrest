class_name Trailer
extends Part
## Two-wheeled tray trailer on raycast wheels. Carry it so the drawbar tip is at a car's rear hitch and press E:
## a PinJoint3D ties it to the car (it then follows and loads the car's mass physically). F unhitches.

const WHEEL_X := 0.84
const WHEEL_Z := 0.3
const WHEEL_R := 0.3
const REST := 0.38                 # suspension mount to ground at rest
const K := 15000.0                 # N/m per wheel
const BALL := Vector3(0.0, -0.02, -1.62)

var hitched_to: Vehicle
var joint: PinJoint3D
var _wheels: Array[Node3D] = []
var _tyre_mat: StandardMaterial3D

func _build_body() -> void:
	var paint := Mats.pbr("CorrugatedSteel007A", 0.8, Color(0.32, 0.45, 0.34)) if Mats.has("CorrugatedSteel007A") else null
	var steel := _steel()
	_tyre_mat = Mats.pbr("Rubber004", 0.4, Color(0.9, 0.9, 0.9)) if Mats.has("Rubber004") else null
	var vis := Node3D.new()
	vis.name = "Visual"
	add_child(vis)
	# tray: deck + four rails (each with a collision box so loose cargo stays in)
	for b in [
			[Vector3(1.5, 0.1, 2.2), Vector3(0, 0, 0), paint],
			[Vector3(0.05, 0.3, 2.2), Vector3(-0.725, 0.2, 0), paint],
			[Vector3(0.05, 0.3, 2.2), Vector3(0.725, 0.2, 0), paint],
			[Vector3(1.5, 0.3, 0.05), Vector3(0, 0.2, 1.075), paint],
			[Vector3(1.5, 0.3, 0.05), Vector3(0, 0.2, -1.075), paint]]:
		_box(vis, b[0], b[1], b[2], true)
	# A-frame drawbar and the coupling at the tip
	_box(vis, Vector3(0.06, 0.06, 0.62), Vector3(-0.2, -0.02, -1.42), steel, false).rotation.y = -0.33
	_box(vis, Vector3(0.06, 0.06, 0.62), Vector3(0.2, -0.02, -1.42), steel, false).rotation.y = 0.33
	_box(vis, Vector3(0.1, 0.1, 0.12), BALL + Vector3(0, 0, 0.04), steel, false)
	# wheels (spun and lifted by the raycasts)
	for sx in [-1.0, 1.0]:
		var w := Node3D.new()
		w.position = Vector3(sx * WHEEL_X, -0.08, WHEEL_Z)
		var tyre := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = WHEEL_R
		cm.bottom_radius = WHEEL_R
		cm.height = 0.16
		cm.radial_segments = 28
		tyre.mesh = cm
		tyre.rotation.z = PI * 0.5
		tyre.material_override = _tyre_mat if _tyre_mat != null else _plain(Color(0.05, 0.05, 0.05))
		w.add_child(tyre)
		var hub := MeshInstance3D.new()
		var hm := CylinderMesh.new()
		hm.top_radius = 0.14
		hm.bottom_radius = 0.14
		hm.height = 0.18
		hm.radial_segments = 16
		hub.mesh = hm
		hub.rotation.z = PI * 0.5
		hub.material_override = steel if steel != null else _plain(Color(0.7, 0.7, 0.72))
		w.add_child(hub)
		vis.add_child(w)
		_wheels.append(w)

func _steel() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.42, 0.43, 0.46)
	m.metallic = 0.8
	m.roughness = 0.4
	return m

func _plain(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	return m

func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, solid: bool) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat if mat != null else _plain(Color(0.45, 0.55, 0.45))
	mi.position = pos
	parent.add_child(mi)
	if solid:
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = size
		cs.shape = sh
		cs.position = pos
		add_child(cs)
	return mi

func ball_world() -> Vector3:
	return to_global(BALL)

func nearest_hitch() -> Vehicle:
	var best: Vehicle = null
	var bd := 1.6
	for v in get_tree().get_nodes_in_group("vehicles"):
		var veh := v as Vehicle
		if veh.trailer == null or not is_instance_valid(veh.trailer):
			var d := veh.hitch_point().distance_to(ball_world())
			if d < bd:
				bd = d
				best = veh
	return best

## Snaps the drawbar onto the car's ball (trailer straight behind the car) and pins it there.
func hitch(v: Vehicle) -> void:
	unhitch()
	set_carried(false)
	global_transform = v.global_transform * Transform3D(Basis(), Vector3(0, 0, 0) + Vehicle.HITCH_LOCAL - BALL)
	linear_velocity = v.linear_velocity
	angular_velocity = Vector3.ZERO
	add_collision_exception_with(v)
	joint = PinJoint3D.new()
	get_parent().add_child(joint)
	joint.global_position = v.hitch_point()
	joint.node_a = joint.get_path_to(v)
	joint.node_b = joint.get_path_to(self)
	hitched_to = v
	v.trailer = self
	can_sleep = false

func unhitch() -> void:
	if hitched_to != null and is_instance_valid(hitched_to):
		remove_collision_exception_with(hitched_to)
		hitched_to.trailer = null
	hitched_to = null
	if joint != null and is_instance_valid(joint):
		joint.queue_free()
	joint = null
	can_sleep = true

func on_grab() -> void:
	unhitch()

func _exit_tree() -> void:
	unhitch()

func get_prompt(player: Node) -> String:
	if hitched_to != null:
		return "[F] unhitch and pick up the trailer   [LMB hold] drag"
	return super.get_prompt(player) + "   (carry the drawbar to a car's rear bumper, [E] hitches it)"

func _physics_process(dt: float) -> void:
	if carried or freeze or not is_inside_tree():
		return
	var space := get_world_3d().direct_space_state
	var xf := global_transform
	var up := xf.basis.y
	var right := xf.basis.x
	var fwd := -xf.basis.z
	for i in 2:
		var w := _wheels[i]
		var mount := xf * Vector3(w.position.x, 0.0, WHEEL_Z)
		var q := PhysicsRayQueryParameters3D.create(mount, mount - up * (REST + 0.25), Data.L_WORLD | Data.L_STRUCT)
		q.exclude = [get_rid()]
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			w.position.y = lerpf(w.position.y, WHEEL_R - REST - 0.25, 0.3)
			continue
		var dist := mount.distance_to(hit.position)
		w.position.y = WHEEL_R - dist
		var arm: Vector3 = hit.position - global_position
		var pv := linear_velocity + angular_velocity.cross(arm)
		var c := 0.5 * 2.0 * sqrt(K * mass * 0.5)
		var f := maxf(K * (REST - dist) - c * pv.dot(up), 0.0)
		apply_force(up * f, mount - global_position)
		# side grip (friction cone) + a little rolling drag; wheels spin with forward speed
		var vl := pv.dot(right)
		var side := clampf(-vl * mass * 0.5 / dt, -1.2 * f, 1.2 * f)
		var vf := pv.dot(fwd)
		apply_force(right * side - fwd * vf * mass * 0.02, hit.position - global_position)
		w.rotate_x(-vf * dt / WHEEL_R)
