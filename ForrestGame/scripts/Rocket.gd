class_name Rocket
extends Node3D
## RPG warhead: flies straight, explodes on the first thing it touches. Kills every zombie inside the blast and
## hurts / pushes the rest (including the shooter when too close).

const SPEED := 55.0
const BLAST := 7.0
var dir := Vector3.FORWARD
var shooter: Node
var life := 0.0
static var last_blast := Vector3.INF      # where the latest warhead went off (tests, debugging)

func _ready() -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.05
	cm.bottom_radius = 0.07
	cm.height = 0.5
	mi.mesh = cm
	mi.rotation_degrees.x = 90
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.3, 0.32, 0.25)
	mi.material_override = m
	add_child(mi)
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.6, 0.2)
	l.omni_range = 5.0
	add_child(l)

func _physics_process(dt: float) -> void:
	life += dt
	var to := global_position + dir * SPEED * dt
	var q := PhysicsRayQueryParameters3D.create(global_position, to, Arsenal.MASK)
	if shooter is CollisionObject3D:
		q.exclude = [(shooter as CollisionObject3D).get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		global_position = hit["position"]
		explode()
	elif life > 4.0:
		explode()
	else:
		global_position = to

func explode() -> void:
	var c := global_position
	last_blast = c
	Snd.play_at("explosion", c, 8.0, 1.0, 0.05)
	for n in get_tree().get_nodes_in_group("zombies"):
		var z := n as Zombie
		if z != null and not z.dead and z.global_position.distance_to(c) < BLAST:
			z.take_damage(9999.0, z.global_position, (z.global_position - c).normalized())
	for n in get_tree().get_nodes_in_group("parts"):
		var p := n as RigidBody3D
		var d := p.global_position.distance_to(c)
		if d < BLAST and not (p as Part).carried:
			p.apply_central_impulse((p.global_position - c).normalized() * 40.0 * (1.0 - d / BLAST) * minf(p.mass, 30.0))
	for v in get_tree().get_nodes_in_group("vehicles"):
		var d2: float = (v as Node3D).global_position.distance_to(c)
		if d2 < BLAST:
			(v as RigidBody3D).apply_central_impulse((((v as Node3D).global_position - c).normalized() + Vector3.UP * 0.4) * 900.0 * (1.0 - d2 / BLAST))
	var pl := shooter as Player
	if pl != null:
		var dp := pl.global_position.distance_to(c)
		if dp < BLAST * 0.7:
			pl.take_damage(90.0 * (1.0 - dp / (BLAST * 0.7)))
	# visuals: expanding fireball
	var fb := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	fb.mesh = sm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(1.0, 0.55, 0.15, 0.8)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fb.material_override = m
	get_parent().add_child(fb)
	fb.global_position = c
	var tw := fb.create_tween()
	tw.tween_property(fb, "scale", Vector3.ONE * BLAST * 0.6, 0.35)
	tw.parallel().tween_property(m, "albedo_color:a", 0.0, 0.35)
	tw.tween_callback(fb.queue_free)
	queue_free()
