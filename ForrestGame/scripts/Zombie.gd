class_name Zombie
extends CharacterBody3D
## Shambling zombie. Idles around its spawn, notices the player by sight or by being close, chases and claws.
## Frozen while far from the player (the terrain collider only exists near them). Dies from bullets, rockets,
## melee and being run over; the World remembers kills so a rebuilt building does not respawn them.

signal died(z: Zombie)

const HP := 100.0
const SIGHT := 32.0
const NOTICE_CLOSE := 9.0
const ACTIVE := 95.0
const GRAV := 20.0

var hp := HP
var dead := false
var building_id := ""
var spawn_idx := 0
var variant := 0                     # seeds colour + speed
var speed := 3.2
var state := "idle"
var target: Player
var attack_cd := 0.5
var home := Vector3.ZERO
var wander_dir := Vector3.ZERO
var wander_t := 0.0
var sense_t := 0.0
var anim_t := 0.0
var stuck_t := 0.0
var strafe_t := 0.0
var strafe_dir := 1.0
var veh_cd := 0.0
var lunge := 0.0
var rig: Node3D
var legs: Array[Node3D] = []
var arms: Array[Node3D] = []
var anim: AnimationPlayer             # set when the Blender model (assets/parts/zombie.glb) is used
var _last := Vector3.ZERO

const MODEL := "res://assets/parts/zombie.glb"
const WALK_REF := 1.1                 # m/s at which the authored walk cycle has no foot sliding
static var _model: PackedScene
static var _model_tried := false
static var _mats := {}                # variant tint key -> [cloth, skin] materials, shared between zombies

var groan_t := randf_range(1.0, 8.0)
func _ready() -> void:
	collision_layer = Data.L_ZOMBIE
	collision_mask = Data.L_WORLD | Data.L_STRUCT | Data.L_VEHICLE | Data.L_PLAYER
	add_to_group("zombies")
	var r := RandomNumberGenerator.new()
	r.seed = variant * 7919 + 13
	speed = r.randf_range(2.6, 4.0)
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.32
	cap.height = 1.75
	cs.shape = cap
	cs.position.y = 0.875
	add_child(cs)
	rig = Node3D.new()
	add_child(rig)
	if _build_model(r):
		wander_t = r.randf_range(0.0, 3.0)
		_last = global_position
		return
	var skin := Color(0.5, 0.62, 0.46).lerp(Color(0.62, 0.58, 0.5), r.randf())
	var shirt := Color.from_hsv(r.randf(), r.randf_range(0.1, 0.4), r.randf_range(0.2, 0.45))
	var pants := Color(0.15, 0.15, 0.2).lerp(Color(0.3, 0.25, 0.18), r.randf())
	_box(Vector3(0, 1.17, 0), Vector3(0.5, 0.66, 0.26), shirt, rig)
	_box(Vector3(0, 1.62, 0), Vector3(0.26, 0.28, 0.26), skin, rig)
	for sx in [-1.0, 1.0]:
		var arm := Node3D.new()
		arm.position = Vector3(sx * 0.35, 1.45, 0)
		arm.rotation.x = -1.35
		_box(Vector3(0, -0.28, 0), Vector3(0.13, 0.62, 0.13), skin, arm)
		rig.add_child(arm)
		arms.append(arm)
		var leg := Node3D.new()
		leg.position = Vector3(sx * 0.13, 0.82, 0)
		_box(Vector3(0, -0.41, 0), Vector3(0.17, 0.82, 0.17), pants, leg)
		rig.add_child(leg)
		legs.append(leg)
	wander_t = r.randf_range(0.0, 3.0)
	_last = global_position

## The rigged Blender zombie (build_zombie.py). Returns false when the model is missing so the box body is used.
func _build_model(r: RandomNumberGenerator) -> bool:
	if not _model_tried:
		_model_tried = true
		if ResourceLoader.exists(MODEL):
			_model = load(MODEL) as PackedScene
	if _model == null:
		return false
	var m := _model.instantiate()
	rig.add_child(m)
	anim = m.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if anim == null:
		m.queue_free()
		return false
	for n in ["idle", "walk"]:
		if anim.has_animation(n):
			anim.get_animation(n).loop_mode = Animation.LOOP_LINEAR
	# per-zombie look: one of 8 clothing tints x 3 skin tones, materials shared by every zombie with the same look
	var key := (variant % 8) * 3 + int(r.randi() % 3)
	var mi := m.find_child("Zombie", true, false) as MeshInstance3D
	if mi != null and mi.mesh != null and mi.mesh.get_surface_count() >= 2:
		if not _mats.has(key):
			var t := RandomNumberGenerator.new()
			t.seed = key * 104729 + 7
			var cloth := (mi.mesh.surface_get_material(0) as BaseMaterial3D).duplicate() as BaseMaterial3D
			cloth.albedo_color = Color.from_hsv(t.randf(), t.randf_range(0.15, 0.45), t.randf_range(0.7, 1.0))
			var skin := (mi.mesh.surface_get_material(1) as BaseMaterial3D).duplicate() as BaseMaterial3D
			skin.albedo_color = [Color(1, 1, 1), Color(1.0, 0.93, 0.88), Color(0.88, 0.95, 0.86)][key % 3]
			_mats[key] = [cloth, skin]
		mi.set_surface_override_material(0, _mats[key][0])
		mi.set_surface_override_material(1, _mats[key][1])
	anim.play("idle")
	anim.seek(r.randf_range(0.0, 2.0), true)     # out of step with its neighbours
	return true

func _box(pos: Vector3, size: Vector3, c: Color, parent: Node3D) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.9
	mi.material_override = m
	parent.add_child(mi)

func _physics_process(dt: float) -> void:
	if dead:
		return
	if target == null or not is_instance_valid(target):
		target = get_tree().get_first_node_in_group("player") as Player
	if target == null:
		return
	var tp := target.global_position
	var dist := global_position.distance_to(tp)
	visible = dist < ACTIVE + 15.0
	if anim != null:
		anim.active = visible
	if dist > ACTIVE:
		return
	groan_t -= dt
	if groan_t <= 0.0:
		groan_t = randf_range(3.0, 7.0) if state == "chase" else randf_range(8.0, 18.0)
		if dist < 30.0:
			Snd.play_at("zombie_groan", global_position + Vector3(0, 1.6, 0), -2.0 if state == "chase" else -8.0, randf_range(0.85, 1.1))
	attack_cd = maxf(attack_cd - dt, 0.0)
	veh_cd = maxf(veh_cd - dt, 0.0)
	lunge = maxf(lunge - dt * 3.0, 0.0)
	_senses(tp, dist, dt)
	var to := tp - global_position
	to.y = 0.0
	var flat := to.length()
	var want := Vector3.ZERO
	var reach := 2.5 if target.seated != null else 1.5
	if state == "chase":
		if flat > reach - 0.2:
			want = to.normalized() * speed
		if flat <= reach and absf(tp.y - global_position.y) < 2.2 and attack_cd <= 0.0 and not target.dead:
			_claw()
	else:
		wander_t -= dt
		if wander_t <= 0.0:
			wander_t = randf_range(2.0, 6.0)
			wander_dir = Vector3.ZERO if randf() < 0.4 else Vector3.RIGHT.rotated(Vector3.UP, randf() * TAU)
		var back := home - global_position
		back.y = 0.0
		want = (back.normalized() if back.length() > 12.0 else wander_dir) * 0.9
	if want.length() > 0.1:
		stuck_t += dt
		if stuck_t > 0.6:
			stuck_t = 0.0
			if global_position.distance_to(_last) < 0.2:
				strafe_t = 0.9
				strafe_dir = -strafe_dir
			_last = global_position
		if strafe_t > 0.0:
			strafe_t -= dt
			want = want.rotated(Vector3.UP, strafe_dir * 1.2)
		rotation.y = lerp_angle(rotation.y, atan2(-want.x, -want.z), minf(dt * 8.0, 1.0))
	velocity.x = move_toward(velocity.x, want.x, 30.0 * dt)
	velocity.z = move_toward(velocity.z, want.z, 30.0 * dt)
	velocity.y = -2.0 if is_on_floor() else velocity.y - GRAV * dt
	move_and_slide()
	_run_over()
	_animate(dt, Vector2(velocity.x, velocity.z).length())

func _senses(tp: Vector3, dist: float, dt: float) -> void:
	if target.dead:
		state = "idle"
		return
	sense_t -= dt
	if sense_t > 0.0:
		return
	sense_t = 0.25
	if state == "chase":
		if dist > SIGHT * 2.0:
			state = "idle"
		return
	if dist < NOTICE_CLOSE or (dist < SIGHT and _sees(tp)):
		state = "chase"

func _sees(tp: Vector3) -> bool:
	var from := global_position + Vector3(0, 1.6, 0)
	var q := PhysicsRayQueryParameters3D.create(from, tp + Vector3(0, 1.4, 0), Data.L_WORLD | Data.L_STRUCT)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()

func _claw() -> void:
	attack_cd = 1.1
	Snd.play_at("zombie_attack", global_position + Vector3(0, 1.5, 0), 0.0, randf_range(0.9, 1.1))
	lunge = 1.0
	if anim != null:
		anim.speed_scale = 1.0
		anim.play("attack", 0.1)
	var v := target.seated
	if v != null and v.linear_velocity.length() > 5.0:
		return                          # you cannot be clawed through a car doing 18+ km/h
	target.take_damage(randf_range(8.0, 14.0) * (0.5 if v != null else 1.0), global_position)

func _run_over() -> void:
	if veh_cd > 0.0:
		return
	for n in get_tree().get_nodes_in_group("vehicles"):
		var v := n as Vehicle
		var spd := v.linear_velocity.length()
		if spd < 3.5:
			continue
		var lp := v.to_local(global_position)
		if absf(lp.x) < 1.15 and absf(lp.z) < 2.0 and lp.y > -1.2 and lp.y < 1.6:
			veh_cd = 0.6
			Snd.play_at("thud_heavy", global_position + Vector3(0, 1.0, 0), 4.0)
			take_damage(spd * 3.6 * 2.5, global_position, v.linear_velocity.normalized())
			return

func _animate(dt: float, spd: float) -> void:
	if anim != null:
		anim.active = visible
		if anim.current_animation == "attack" and anim.is_playing():
			return
		if spd > 0.25:
			if anim.current_animation != "walk":
				anim.play("walk", 0.25)
			anim.speed_scale = clampf(spd / WALK_REF, 0.5, 3.2)
		else:
			if anim.current_animation != "idle":
				anim.play("idle", 0.35)
			anim.speed_scale = 1.0
		rig.rotation.x = 0.0
		return
	anim_t += dt * (2.0 + spd * 2.2)
	var sw := sin(anim_t) * clampf(spd * 0.5, 0.0, 0.9)
	legs[0].rotation.x = sw
	legs[1].rotation.x = -sw
	arms[0].rotation.x = -1.35 + sin(anim_t * 0.7) * 0.12 - lunge * 0.5
	arms[1].rotation.x = -1.35 - sin(anim_t * 0.7) * 0.12 - lunge * 0.5
	rig.rotation.x = -0.12 * lunge + (0.1 if state == "chase" else 0.0)

func take_damage(dmg: float, _pos := Vector3.ZERO, dir := Vector3.ZERO) -> void:
	if dead:
		return
	hp -= dmg
	if state != "chase":
		state = "chase"
	velocity += dir * minf(dmg * 0.03, 5.0)
	if hp <= 0.0:
		die(dir * minf(dmg * 0.08, 14.0) + Vector3.UP * (3.0 if dir != Vector3.ZERO else 0.0))   # a car sends the body flying

func die(push := Vector3.ZERO) -> void:
	dead = true
	Snd.play_at("zombie_die", global_position + Vector3(0, 1.2, 0), 0.0, randf_range(0.9, 1.1))
	collision_layer = 0
	collision_mask = 0
	var w := get_parent()
	if w != null and w.has_method("zombie_killed"):
		w.zombie_killed(building_id, spawn_idx)
	if randf() < 0.35 and w != null:
		var c := Loot.make_part("coin")
		c.extra["value"] = randi_range(3, 15)
		w.add_child(c)
		c.global_position = global_position + Vector3(0, 0.6, 0)
	died.emit(self)
	var tw := create_tween()
	var sk := rig.find_child("Skeleton3D", true, false) as Skeleton3D if anim != null else null
	if sk != null:
		anim.active = false
		_ragdoll.call_deferred(sk, push)       # new bodies must not be added while physics queries flush
	elif anim != null:
		anim.speed_scale = 1.0
		anim.active = true
		anim.play("die", 0.12)
	else:
		tw.tween_property(rig, "rotation:x", -PI * 0.5, 0.45)
		tw.tween_property(rig, "position:y", 0.12, 0.2)
	tw.tween_interval(10.0)
	tw.tween_callback(queue_free)

## Physical skeleton built from the rig: a capsule per bone along the bone's +Y (toward its first child) pinned to its
## parent. Collides with the world only, so shots and cars pass through corpses.
func _ragdoll(sk: Skeleton3D, push: Vector3) -> void:
	if not is_instance_valid(sk) or not sk.is_inside_tree():
		return
	var sim := PhysicalBoneSimulator3D.new()
	sk.add_child(sim)
	for i in sk.get_bone_count():
		var kids := sk.get_bone_children(i)
		var len := 0.15                                     # leaf bones (head, hands, feet) have no child to measure to
		if kids.size() > 0:
			len = sk.get_bone_global_rest(kids[0]).origin.distance_to(sk.get_bone_global_rest(i).origin)
		var r := 0.12 if sk.get_bone_name(i) in ["hips", "spine", "chest", "head"] else 0.07
		var cap := CapsuleShape3D.new()
		cap.radius = r
		cap.height = maxf(len, r * 2.0 + 0.02)
		var cs := CollisionShape3D.new()
		cs.shape = cap
		cs.position.y = len * 0.5
		var pb := PhysicalBone3D.new()
		pb.bone_name = sk.get_bone_name(i)
		pb.joint_type = PhysicalBone3D.JOINT_TYPE_NONE if sk.get_bone_parent(i) < 0 else PhysicalBone3D.JOINT_TYPE_PIN
		pb.collision_layer = 0
		pb.collision_mask = Data.L_WORLD | Data.L_STRUCT | Data.L_VEHICLE
		pb.mass = 4.0
		pb.add_child(cs)
		sim.add_child(pb)
	sim.physical_bones_start_simulation()
	for b in sim.get_children():
		(b as PhysicalBone3D).linear_velocity = push
