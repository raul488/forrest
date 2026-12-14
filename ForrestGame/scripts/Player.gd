class_name Player
extends CharacterBody3D
## First-person on-foot controller + physics interaction (pick up, drag, push, place, weld) + vehicle seat.

signal entered_vehicle(v: Vehicle)
signal exited_vehicle(v: Vehicle)

const WALK := 4.2
const SPRINT := 7.2
const JUMP_V := 4.6
const REACH := 3.8
const MOUSE_SENS := 0.0025
const DRAG_DELAY := 0.2

var hud: Hud
var head: Node3D
var cam: Camera3D
var chase: ChaseCam
var col: CollisionShape3D
var yaw := 0.0
var pitch := 0.0
var health := 100.0
var coins := 0

var carried: Part
var carry_dist := 1.3
var drag_part: Part
var drag_dist := 2.0
var lmb_down := false
var lmb_t := 0.0
var lmb_pending: Part      # weapon equipped + loose object under crosshair: tap = attack, hold = drag
var rmb_down := false
var look: Dictionary = {}
var look_collider: Object
var seated: Vehicle
var riding: Bike
var flashlight: SpotLight3D
var arsenal: Arsenal       # guns, reserve ammo, firing
var dead := false
var respawn_t := 0.0
var spawn_point := Vector3(0, 0.1, 6)
var spawn_yaw := 0.0
var belt: Array[String] = []   # owned tools (spout)
var pour_status := ""
const POUR_RATE := 2.0
var held_door: HingedDoor
var place_slot := ""
var place_vehicle: Vehicle

func _ready() -> void:
	collision_layer = Data.L_PLAYER
	collision_mask = Data.L_WORLD | Data.L_VEHICLE | Data.L_PROPS | Data.L_STRUCT | Data.L_ZOMBIE
	add_to_group("player")
	col = CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.75
	col.shape = cap
	col.position.y = 0.875
	add_child(col)
	head = Node3D.new()
	head.position.y = 1.6
	add_child(head)
	cam = Camera3D.new()
	cam.fov = 75.0
	cam.far = 1500.0
	cam.near = 0.05
	head.add_child(cam)
	flashlight = SpotLight3D.new()
	flashlight.spot_range = 30.0
	flashlight.spot_angle = 22.0
	flashlight.spot_attenuation = 0.8
	flashlight.light_energy = 6.0
	flashlight.light_color = Color(1.0, 0.95, 0.82)
	flashlight.position = Vector3(0.18, -0.15, -0.1)
	flashlight.visible = false
	cam.add_child(flashlight)
	cam.make_current()
	arsenal = Arsenal.new()
	arsenal.name = "Arsenal"
	add_child(arsenal)
	chase = ChaseCam.new()
	chase.set_process(false)
	add_child(chase)
	chase.top_level = true
	if hud == null:
		hud = Hud.new()
		add_child(hud)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

# ------------------------------------------------------------------ input
func _unhandled_input(e: InputEvent) -> void:
	if dead:
		return
	if e is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and seated == null and riding == null:
		yaw -= e.relative.x * MOUSE_SENS
		pitch = clampf(pitch - e.relative.y * MOUSE_SENS, -1.5, 1.5)
		rotation.y = yaw
		head.rotation.x = pitch
	elif e is InputEventMouseButton:
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			if e.pressed:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			return
		_mouse_button(e)
	elif e.is_action_pressed("release_mouse"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif e.is_action_pressed("toggle_help"):
		hud.toggle_help()
	elif e.is_action_pressed("toggle_debug"):
		hud.debug.visible = not hud.debug.visible
	elif e.is_action_pressed("flashlight") and seated == null and riding == null:
		flashlight.visible = not flashlight.visible
		Snd.play("click", -8.0)
		hud.show_toast("Flashlight on" if flashlight.visible else "Flashlight off", 1.2)
	elif e.is_action_pressed("headlights") and seated != null:
		Snd.play("click", -8.0)
		hud.show_toast(seated.toggle_headlights(), 1.5)
	elif e.is_action_pressed("enter_vehicle"):
		if seated:
			exit_vehicle()
		elif riding != null:
			dismount_bike()
		else:
			try_enter_vehicle()
	elif seated != null or riding != null:
		if e.is_action_pressed("start_engine") and seated != null:
			if seated.has_method("toggle_engine"):
				var msg: String = seated.toggle_engine()
				if msg != "":
					hud.show_toast(msg)
	elif e.is_action_pressed("interact"):
		do_interact()
	elif e.is_action_pressed("place"):
		do_place()
	elif e.is_action_pressed("weld"):
		do_weld()
	elif e.is_action_pressed("start_engine"):
		arsenal.reload()               # R on foot = reload (R in a driver seat starts the engine)
	elif e.is_action_pressed("drop_weapon"):
		arsenal.drop_current()
	elif e is InputEventKey and e.pressed and e.physical_keycode >= KEY_1 and e.physical_keycode <= KEY_9:
		arsenal.select(e.physical_keycode - KEY_1)

func _mouse_button(e: InputEventMouseButton) -> void:
	if e.button_index == MOUSE_BUTTON_LEFT:
		lmb_down = e.pressed
		if e.pressed and seated == null and riding == null and carried != null and carried.has_method("use"):
			carried.use(self)
		elif e.pressed and seated == null and riding == null:
			lmb_t = 0.0
			var p := look_collider as Part
			if arsenal.equipped():
				if p != null and carried == null:
					lmb_pending = p
				else:
					attack()
			elif p != null and carried == null:
				start_drag(p)
		elif not e.pressed:
			if lmb_pending != null:
				if lmb_t < DRAG_DELAY:
					attack()
				lmb_pending = null
			stop_drag()
	elif e.button_index == MOUSE_BUTTON_RIGHT:
		rmb_down = e.pressed
	elif e.pressed and (e.button_index == MOUSE_BUTTON_WHEEL_UP or e.button_index == MOUSE_BUTTON_WHEEL_DOWN):
		var d := 0.1 if e.button_index == MOUSE_BUTTON_WHEEL_UP else -0.1
		if held_door != null:
			held_door.add_open(d * 1.5)
		elif carried:
			carry_dist = clampf(carry_dist + d, 0.7, 2.6)
		elif drag_part:
			drag_dist = clampf(drag_dist + d, 0.8, REACH)
		elif look_collider != null and look_collider.has_method("scroll"):
			look_collider.scroll(self, d)
		else:
			arsenal.cycle(-1 if d > 0.0 else 1)

func attack() -> void:
	arsenal.fire()

# ------------------------------------------------------------------ pick up / drag / push
func start_drag(p: Part) -> void:
	p.on_grab()
	drag_part = p
	drag_dist = clampf(cam.global_position.distance_to(p.global_position), 0.8, REACH)
	p.sleeping = false

func stop_drag() -> void:
	drag_part = null

func pickup(p: Part) -> void:
	if carried != null or p == null:
		return
	stop_drag()
	p.on_grab()
	carried = p
	p.set_carried(true)
	Snd.play("pickup", -8.0)
	carry_dist = clampf(cam.global_position.distance_to(p.global_position), 0.8, 1.6)

func drop() -> void:
	if carried == null:
		return
	var p := carried
	carried = null
	p.set_carried(false)
	p.linear_velocity = velocity * 0.8
	if place_vehicle:
		place_vehicle.hide_ghosts()

## Where a held, dragged or dropped part can sit without poking into a wall, a floor or the car. A ray goes from the
## eyes towards `want`; the part's centre stops short of the first hit by its own reach along that line, then backs
## off towards the eyes while its shape still overlaps something. (A shape sweep is not enough: it ignores anything
## the shape already touches at the start, so long parts like the sledgehammer went straight through walls.)
## Dragging a part into the garage floor used to push it under the slab, out of sight, which is how a jerry can vanished.
func clear_spot(p: Part, b: Basis, want: Vector3) -> Vector3:
	var from := cam.global_position
	var cs: CollisionShape3D = null
	for c in p.get_children():
		if c is CollisionShape3D:
			cs = c
			break
	if cs == null or cs.shape == null or from.distance_to(want) < 0.01:
		return want
	var mask := Data.L_WORLD | Data.L_STRUCT | Data.L_VEHICLE | Data.L_PROPS
	var space := get_world_3d().direct_space_state
	var dir := (want - from).normalized()
	var sb := b * cs.transform.basis
	var off := b * cs.transform.origin
	var half := cs.shape.get_debug_mesh().get_aabb().size * 0.5
	var reach := absf(dir.dot(sb.x)) * half.x + absf(dir.dot(sb.y)) * half.y + absf(dir.dot(sb.z)) * half.z
	var dist := from.distance_to(want)
	var rq := PhysicsRayQueryParameters3D.create(from, from + dir * (dist + reach + off.dot(dir)), mask, [get_rid(), p.get_rid()])
	var hit := space.intersect_ray(rq)
	if not hit.is_empty():
		dist = minf(dist, maxf(from.distance_to(hit.position) - reach - off.dot(dir) - 0.02, 0.0))
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = cs.shape
	q.collision_mask = mask
	q.exclude = [get_rid(), p.get_rid()]
	for step in 6:
		var pos := from + dir * dist
		q.transform = Transform3D(b, pos) * cs.transform
		if space.intersect_shape(q, 1).is_empty():
			return pos
		dist *= 0.6
	return from + dir * dist

func held_part() -> Part:
	return carried if carried != null else drag_part

func hold_door(d: HingedDoor) -> void:
	held_door = d
	hud.show_toast("Holding the %s: mouse wheel opens/closes, F lets go" % d.label, 4.0)

func has_tool(id: String) -> bool:
	return belt.has(id)

func do_interact() -> void:
	if held_door != null:
		held_door = null
		return
	if carried != null:
		drop()
		return
	var c := look_collider
	if c is Part:
		if (c as Part).kind() == "weapon":
			hud.show_toast(arsenal.add_weapon(c as Part), 5.0)
			return
		if (c as Part).kind() == "ammo":
			hud.show_toast(arsenal.add_ammo((c as Part).part_id), 2.5)
			(c as Part).queue_free()
			return
		if (c as Part).kind() == "coin":
			var cv := Loot.coin_value(c as Part)
			coins += cv
			hud.show_toast("+%d coins (%d)" % [cv, coins], 2.0)
			(c as Part).queue_free()
			return
		if (c as Part).part_id == "spout":
			belt.append("spout")
			(c as Part).queue_free()
			hud.show_toast("Spout added to your tool belt: carry a container, aim at a target, hold T = pour, Y = draw", 6.0)
			return
		pickup(c)
	elif c is Vehicle:
		var v := c as Vehicle
		var w := v.welded_from_shape(look.get("shape", 0))
		if w != null:
			var p := v.unweld(w)
			if p != null:
				pickup(p)
			return
		var slot := v.nearest_slot(look.position, 0.9, "", true)
		if slot != "" and v.slot_kind(slot) in ["door", "hood"] and not Input.is_key_pressed(KEY_SHIFT):
			hold_door(v.door_for_slot(slot))   # F holds a mounted door or hood; Shift+F removes it
			return
		if slot != "":
			var r := v.unmount(slot)
			if not r.is_empty():
				Snd.play_at("unbolt", look.position, -2.0)
				var p2 := Part.create(r.id)
				v.get_parent().add_child(p2)
				p2.global_position = look.position
				p2.set_state(r.state)
				pickup(p2)
	elif c != null and c.has_method("interact"):
		c.interact(self)

func do_place() -> void:
	var p := held_part()
	if p != null and p.part_id in ["bike_rim", "bike_tyre"]:
		for b in get_tree().get_nodes_in_group("bikes"):
			var slot: String = (b as Bike).fit_slot(p)
			if slot != "":
				hud.show_toast((b as Bike).fit(slot, p), 4.0)
				if carried == p:
					carried = null
				drag_part = null
				p.queue_free()
				return
		hud.show_toast("Hold it against an empty wheel slot of the bicycle frame (rim first, then tyre)", 3.0)
		return
	if p is Trailer:
		var hv := (p as Trailer).nearest_hitch()
		if hv != null:
			if carried == p:
				carried = null
			drag_part = null
			(p as Trailer).hitch(hv)
			hud.show_toast("Trailer hitched. F on it unhitches.", 3.0)
		else:
			hud.show_toast("Bring the drawbar tip to a car's rear bumper to hitch", 3.0)
		return
	if p == null or place_vehicle == null or place_slot == "":
		return
	if place_vehicle.mount(place_slot, p.part_id, p.get_state()):
		Snd.play_at("ratchet", p.global_position, -2.0)
		hud.show_toast("Mounted %s" % p.display_name())
		if carried == p:
			carried = null
		drag_part = null
		p.queue_free()
		place_vehicle.hide_ghosts()
		place_vehicle = null
		place_slot = ""

func do_weld() -> void:
	var target: Part = carried if carried != null else (look_collider as Part)
	if target != null:
		for v in get_tree().get_nodes_in_group("vehicles"):
			if (v as Vehicle).near_surface(target.global_position):
				if carried == target:
					carried = null
				if drag_part == target:
					drag_part = null
				if (v as Vehicle).weld(target):
					hud.show_toast("Welded %s  (car mass %.0f kg)" % [target.display_name(), (v as Vehicle).mass])
					return
				return
		hud.show_toast("Too far from a vehicle to weld")
	elif look_collider is Vehicle:
		var v2 := look_collider as Vehicle
		var w := v2.welded_from_shape(look.get("shape", 0))
		if w != null:
			var p := v2.unweld(w)
			hud.show_toast("Unwelded %s  (car mass %.0f kg)" % [p.display_name(), v2.mass])

# ------------------------------------------------------------------ vehicle seat
func try_enter_vehicle() -> void:
	for b in get_tree().get_nodes_in_group("bikes_ready"):
		if (b as Bike).global_position.distance_to(global_position) < 2.4 and (b as Bike).rider == null:
			mount_bike(b as Bike)
			return
	for v in get_tree().get_nodes_in_group("vehicles"):
		if (v as Vehicle).near_surface(global_position, 1.6):
			var issue: String = (v as Vehicle).seat_issue() if v.has_method("seat_issue") else ""
			if issue != "":
				hud.show_toast(issue)
				return
			enter_vehicle(v)
			return

func mount_bike(b: Bike) -> void:
	drop()
	stop_drag()
	b.set_carried(false)
	riding = b
	b.rider = self
	b.refresh_mass()
	b.sleeping = false
	col.disabled = true
	visible = false
	velocity = Vector3.ZERO
	chase.dist = 3.6
	chase.activate(b)

func dismount_bike() -> void:
	var b := riding
	if b == null:
		return
	riding = null
	if is_instance_valid(b):
		b.rider = null
		b.refresh_mass()
		global_position = b.global_position + b.global_transform.basis.x * -1.0 + Vector3(0, 0.3, 0)
		yaw = atan2(b.global_transform.basis.z.x, b.global_transform.basis.z.z)
		rotation.y = yaw
	chase.deactivate()
	chase.dist = 6.5
	col.disabled = false
	visible = true
	cam.make_current()

func enter_vehicle(v: Vehicle) -> void:
	drop()
	stop_drag()
	seated = v
	_peak = 0.0
	Snd.play_at("car_door_shut", v.global_position, -4.0)
	v.control_from_input = true
	v.handbrake = false
	col.disabled = true
	visible = false
	velocity = Vector3.ZERO
	chase.activate(v)
	entered_vehicle.emit(v)

func exit_vehicle() -> void:
	var v := seated
	if v == null:
		return
	seated = null
	v.control_from_input = false
	v.throttle = 0.0
	v.steer_input = 0.0
	v.handbrake = true
	Snd.play_at("car_door_shut", v.global_position, -4.0)
	chase.deactivate()
	col.disabled = false
	visible = true
	global_position = v.global_position + v.global_transform.basis.x * -1.4 + Vector3(0, 0.2, 0)
	yaw = atan2(v.global_transform.basis.z.x, v.global_transform.basis.z.z)
	rotation.y = yaw
	cam.make_current()
	exited_vehicle.emit(v)

# ------------------------------------------------------------------ per-frame
func take_damage(amount: float, _from := Vector3.ZERO) -> void:
	if dead:
		return
	health -= amount
	Snd.play("player_hurt", -3.0, 1.0, 0.1)
	hud.flash(Color(0.8, 0.0, 0.0, 0.45))
	if health <= 0.0:
		die()

## Hitting something hard in a car throws you through the windscreen. Normal braking sheds < 12 m/s per second, so a
## speed that falls more than CRASH_DV below its recent peak (peak decays at 25 m/s^2) can only be a collision.
const CRASH_DV := 8.0
var _peak := 0.0
var _seat_vel := Vector3.ZERO
func _check_crash(dt: float) -> void:
	var v := seated
	var spd := v.linear_velocity.length()
	if spd >= _peak:
		_peak = spd
		_seat_vel = v.linear_velocity
	else:
		_peak = maxf(_peak - 25.0 * dt, spd)
	if _peak - spd < CRASH_DV or _peak < 12.0:
		return
	var dv := _peak - spd
	var fwd := Vector3(_seat_vel.x, 0.0, _seat_vel.z).normalized()
	var launch := _seat_vel * 0.8
	_peak = 0.0
	v.break_windows()
	exit_vehicle()
	global_position = v.global_position + fwd * 1.0 + Vector3(0, 1.6, 0)
	velocity = launch + Vector3(0, 2.0, 0)
	Snd.play("land", 4.0)
	take_damage(clampf((dv - 4.0) * 4.0, 5.0, 100.0))

## Death: everything carried falls where you died; you wake up again at the starter house.
func die() -> void:
	if dead:
		return
	dead = true
	respawn_t = 4.0
	health = 0.0
	if seated != null:
		exit_vehicle()
	if riding != null:
		dismount_bike()
	drop()
	stop_drag()
	held_door = null
	arsenal.drop_all()
	velocity = Vector3.ZERO
	head.position.y = 0.45
	head.rotation.z = 1.2
	hud.show_death("YOU DIED\nYour things lie where you fell. Waking up at the starter house...")

func respawn() -> void:
	dead = false
	health = 100.0
	head.position.y = 1.6
	head.rotation.z = 0.0
	global_position = spawn_point
	yaw = spawn_yaw
	rotation.y = yaw
	velocity = Vector3.ZERO
	hud.hide_death()

func _physics_process(dt: float) -> void:
	hud.set_health(health)
	hud.set_weapon(arsenal.status())
	if _pour_snd != null and _pour_snd.playing and (seated != null or riding != null or dead):
		_pour_snd.stop()
	if dead:
		respawn_t -= dt
		velocity.x = 0.0
		velocity.z = 0.0
		velocity.y -= 9.8 * dt
		move_and_slide()
		if respawn_t <= 0.0:
			respawn()
		return
	hud.coords.text = "X %.0f  Y %.0f  Z %.0f" % [global_position.x, global_position.y, global_position.z]
	hud.set_coins(coins)
	if riding != null:
		if not is_instance_valid(riding):
			riding = null
			dismount_bike()
			return
		global_position = riding.global_position + Vector3(0, 0.9, 0)
		hud.prompt.text = "[W] pedal  [S] brake  [A/D] steer  [Shift] sprint  [Q] get off"
		hud.carried.text = ""
		hud.hide_drive()
		return
	if seated != null:
		global_position = seated.global_position
		_check_crash(dt)
		if seated == null:
			return
		hud.prompt.text = "[R] start/stop engine   [Q] exit   [Space] handbrake"
		hud.carried.text = ""
		hud.update_drive(seated)
		return
	hud.hide_drive()
	_move(dt)
	_update_look()
	if held_door != null and (not is_instance_valid(held_door) or held_door.global_position.distance_to(global_position) > 4.5):
		held_door = null
	if lmb_pending != null and lmb_down:
		lmb_t += dt
		if lmb_t >= DRAG_DELAY and drag_part == null:
			start_drag(lmb_pending)
			lmb_pending = null
	_update_carry_and_drag(dt)
	_update_push()
	_update_ghosts()
	_update_fluids(dt)
	_update_prompt()

func _move(dt: float) -> void:
	var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var dir := (transform.basis * Vector3(input.x, 0, input.y)).normalized()
	var spd := SPRINT if Input.is_action_pressed("sprint") else WALK
	var target := dir * spd
	var accel := 40.0 if is_on_floor() else 8.0
	velocity.x = move_toward(velocity.x, target.x, accel * dt)
	velocity.z = move_toward(velocity.z, target.z, accel * dt)
	if not is_on_floor():
		velocity.y -= 9.8 * dt
	elif Input.is_action_just_pressed("jump"):
		velocity.y = JUMP_V
	var fall_v := velocity.y
	var was_air := not is_on_floor()
	move_and_slide()
	_footsteps(dt, was_air, fall_v)
	for i in get_slide_collision_count():
		var c := get_slide_collision(i)
		var rb := c.get_collider() as Part
		if rb != null:
			rb.apply_central_impulse(-c.get_normal() * minf(rb.mass, 30.0) * 0.6)

## Footsteps every stride while walking; a thump when landing. Under a roof (houses, garage, basement, crawl space) or
## on the car the steps knock on boards; out in the open they rustle on grass and dirt.
var _stride := 0.0
func _footsteps(dt: float, was_air: bool, fall_v: float) -> void:
	if not is_on_floor():
		return
	if was_air and fall_v < -3.0:
		Snd.play("land", -6.0 + clampf(-fall_v - 3.0, 0.0, 6.0))
		_stride = 0.0
		return
	var spd := Vector2(velocity.x, velocity.z).length()
	if spd < 0.5:
		_stride = 0.45
		return
	_stride += spd * dt
	var stride_len := 0.95 if spd > WALK + 0.5 else 0.75
	if _stride < stride_len:
		return
	_stride = 0.0
	var surface := "step_grass"
	var fc := get_last_slide_collision()
	if fc != null and fc.get_collider() is CollisionObject3D and ((fc.get_collider() as CollisionObject3D).collision_layer & (Data.L_STRUCT | Data.L_VEHICLE)) != 0:
		surface = "step_wood"
	else:
		var q := PhysicsRayQueryParameters3D.create(global_position + Vector3(0, 1.0, 0), global_position + Vector3(0, 8.0, 0), Data.L_STRUCT)
		if not get_world_3d().direct_space_state.intersect_ray(q).is_empty():
			surface = "step_wood"
	Snd.play(surface, -12.0 if spd <= WALK + 0.5 else -9.0, 1.0, 0.1)

func _update_look() -> void:
	var from := cam.global_position
	var to := from + (-cam.global_transform.basis.z) * REACH
	var q := PhysicsRayQueryParameters3D.create(from, to, Data.L_WORLD | Data.L_VEHICLE | Data.L_PROPS | Data.L_STRUCT)
	q.exclude = [get_rid()]
	look = get_world_3d().direct_space_state.intersect_ray(q)
	look_collider = look.get("collider")

func _update_carry_and_drag(dt: float) -> void:
	var fwd := -cam.global_transform.basis.z
	if carried != null:
		var d := carry_dist
		if not look.is_empty():
			d = minf(d, maxf(cam.global_position.distance_to(look.position) - 0.35, 0.6))
		var pos := cam.global_position + fwd * d + Vector3(0, -0.2, 0)
		var b := Basis(Vector3.UP, yaw)
		carried.global_transform = Transform3D(b, clear_spot(carried, b, pos))
	if drag_part != null:
		if not is_instance_valid(drag_part) or not lmb_down:
			drag_part = null
			return
		var target := clear_spot(drag_part, drag_part.global_basis, cam.global_position + fwd * drag_dist)
		var to_t := target - drag_part.global_position
		var gain := 12.0 * clampf(25.0 / maxf(drag_part.mass, 1.0), 0.15, 1.0)
		drag_part.linear_velocity = (to_t * gain).limit_length(14.0)
		drag_part.angular_velocity *= 0.85

func _update_push() -> void:
	if not rmb_down or look_collider == null:
		return
	var rb := look_collider as RigidBody3D
	if rb == null:
		return
	var f := -cam.global_transform.basis.z
	f.y = 0.0
	f = f.normalized()
	var mag := 2500.0 if rb is Vehicle else 450.0
	rb.sleeping = false
	rb.apply_force(f * mag, look.position - rb.global_position)

func _fluid_target(pouring: bool, held: FluidPort) -> FluidPort:
	var c := look_collider
	if c is Part and c != carried:
		return FluidPort.of_part(c)
	if c is Vehicle:
		var v := c as Vehicle
		if pouring:
			var slot := FluidPort.slot_for_fluid(held.type())
			if slot == "":
				FluidPort.last_error = "container is empty"
				return null
			var fp := FluidPort.of_vehicle(v, slot)
			if fp == null:
				FluidPort.last_error = "no %s fitted" % slot
			return fp
		var best: FluidPort = null
		var bd := 9.0
		for slot in ["tank", "radiator", "engine"]:
			var fp2 := FluidPort.of_vehicle(v, slot)
			if fp2 != null and fp2.amount() > 0.0:
				var d: float = look.position.distance_to(v.slot_world_pos(slot))
				if d < bd:
					bd = d
					best = fp2
		if best == null:
			FluidPort.last_error = "nothing to draw from the vehicle"
		return best
	FluidPort.last_error = "aim at a vehicle tank/engine/radiator or a container"
	return null

var _pour_snd: AudioStreamPlayer3D
func _update_fluids(dt: float) -> void:
	var flowing := _flow_fluids(dt)
	if flowing and _pour_snd == null:
		_pour_snd = Snd.make_loop("pour_loop", cam, -10.0)
	if _pour_snd != null and flowing != _pour_snd.playing:
		if flowing:
			_pour_snd.play()
		else:
			_pour_snd.stop()

## Moves liquid while T/Y is held; true while something actually flows.
func _flow_fluids(dt: float) -> bool:
	pour_status = ""
	var pouring := Input.is_action_pressed("pour")
	var drawing := Input.is_action_pressed("draw")
	if not (pouring or drawing):
		return false
	if not has_tool("spout"):
		pour_status = "You need the Spout to move liquids (it is in the lounge)"
		return false
	var held := FluidPort.of_part(carried) if carried != null else null
	if held == null:
		pour_status = "Carry a container (jerry can, oil container, barrel) to use the Spout"
		return false
	var target := _fluid_target(pouring, held)
	if target == null:
		pour_status = FluidPort.last_error
		return false
	var src := held if pouring else target
	var dst := target if pouring else held
	var moved := FluidPort.transfer(src, dst, POUR_RATE * dt)
	if moved <= 0.0:
		pour_status = FluidPort.last_error
		return false
	else:
		pour_status = "%s %.1f L %s  (%.1f/%.1f L -> %.1f/%.1f L)" % ["Pouring" if pouring else "Drawing", moved, src.type(), src.amount(), src.cap, dst.amount(), dst.cap]
	return true


func _update_ghosts() -> void:
	var p := held_part()
	place_slot = ""
	var best_d := 99.0
	var best_v: Vehicle = null
	for v in get_tree().get_nodes_in_group("vehicles"):
		var veh := v as Vehicle
		if p == null:
			veh.hide_ghosts()
			continue
		var s := veh.show_ghosts(p.part_id, p.global_position)
		if s != "":
			var d := p.global_position.distance_to(veh.slot_world_pos(s))
			if d < best_d:
				best_d = d
				place_slot = s
				best_v = veh
	place_vehicle = best_v

func _update_prompt() -> void:
	var t := ""
	var c := ""
	if carried != null:
		c = "Carrying: %s (%.1f kg)" % [carried.display_name(), carried.total_mass()]
		t = "[F] drop   [Wheel] distance"
		if place_slot != "":
			t += "   [E] place on %s" % place_slot.replace("_", " ")
		if carried.part_id in ["bike_rim", "bike_tyre"]:
			for b in get_tree().get_nodes_in_group("bikes"):
				var bs: String = (b as Bike).fit_slot(carried)
				if bs != "":
					t += "   [E] fit to the %s wheel" % bs
					break
		if carried is Trailer and (carried as Trailer).nearest_hitch() != null:
			t += "   [E] hitch to car"
		for v in get_tree().get_nodes_in_group("vehicles"):
			if (v as Vehicle).near_surface(carried.global_position):
				t += "   [Z] weld to car"
				break
	elif held_door != null:
		c = "Holding the %s (%d%% open)" % [held_door.label, int(held_door.open * 100.0)]
		t = "[Wheel] open / close   [F] let go"
	elif drag_part != null:
		c = "Dragging: %s" % drag_part.display_name()
		if place_slot != "":
			t = "[E] place on %s" % place_slot.replace("_", " ")
	elif look_collider != null:
		if look_collider is Part:
			t = (look_collider as Part).get_prompt(self)
		elif look_collider is Vehicle:
			var v := look_collider as Vehicle
			var w := v.welded_from_shape(look.get("shape", 0))
			if w != null:
				t = "[Z] unweld %s   [F] take it" % Data.item_def(w.get_meta("part_id")).get("name", "cargo")
			else:
				var s := v.nearest_slot(look.position, 0.9, "", true)
				t = "[Q] get in   [RMB hold] push"
				if s != "":
					if v.slot_kind(s) in ["door", "hood"]:
						t = "[F] hold the %s (wheel opens/closes)   [Shift+F] remove it   " % v.slot_kind(s) + t
					else:
						t = "[F] remove %s   " % Data.part(v.parts[s]).get("name", s) + t
		elif look_collider.has_method("get_prompt"):
			t = look_collider.get_prompt(self)
	if pour_status != "":
		t = pour_status
	elif carried != null and FluidPort.of_part(carried) != null and has_tool("spout"):
		var fp := FluidPort.of_part(carried)
		c += "   [%.1f/%.1f L %s]  T pour / Y draw" % [fp.amount(), fp.cap, fp.type() if fp.type() != "" else "empty"]
	hud.prompt.text = t
	hud.carried.text = c
	if hud.debug.visible:
		hud.debug.text = "pos %s\nfps %d\nvehicles: %s" % [global_position.snapped(Vector3(0.1, 0.1, 0.1)), Engine.get_frames_per_second(), _veh_info()]

func _veh_info() -> String:
	var s := ""
	for v in get_tree().get_nodes_in_group("vehicles"):
		var veh := v as Vehicle
		s += "mass %.0f kg (chassis %.0f, parts %.0f, welded %.0f) top %.1f km/h  " % [veh.mass, veh.chassis_mass, veh.mounted_mass(), veh.welded_mass(), veh.top_speed_kmh()]
	return s
