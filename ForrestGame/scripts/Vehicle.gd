class_name Vehicle
extends RigidBody3D
## Custom raycast car driving the Fiat126P_Rig skeleton (steer yaw, wheel spin, droop).
## The GLB faces +Z; the "Model" node is rotated 180 deg about Y so the car faces Godot -Z.
## Vehicle origin = box centre (model y 0.74). Ground is 0.74 m below the origin at rest.

signal mass_changed(total_kg: float)
signal parts_changed

const GLB := preload("res://assets/fiat126p_game.glb")
const UNDERBODY := preload("res://assets/fiat_underbody.glb")   # floor pan + wheel wells (build_fiat_panels.py)
const BOX := Vector3(1.53, 1.14, 3.02)
const BOX_CENTER_MODEL_Y := 0.74
const WHEEL_ID := ["FL", "FR", "RL", "RR"]
const SPRING_REST := 0.25    # anchor -> hub distance at design load
const SPRING_MAX := 0.40     # fully extended
const ANTI_PITCH := 0.7       # share of the longitudinal tyre force's pitch moment cancelled (anti-squat / anti-dive)
const SPRING_MIN := 0.06     # bump stop
const MU := 1.1
const BASE_COM := Vector3(0, -0.2, 0.15)
# slot centres in vehicle space (origin = box centre, front = -Z, left = -X); wheels use the rig hubs
const SLOT_POS := {
	"engine": Vector3(0, -0.12, 1.08), "gearbox": Vector3(0, -0.29, 0.55), "radiator": Vector3(0, -0.24, -1.32),
	"battery": Vector3(0.12, -0.1, -1.1), "tank": Vector3(0.0, -0.3, -0.95), "seat_driver": Vector3(-0.33, -0.19, -0.1),
	"seat_back": Vector3(0, -0.19, 0.42), "tacho": Vector3(-0.33, 0.11, -0.55),
	"door_L": Vector3(-0.609, 0.012, -0.146), "door_R": Vector3(0.609, 0.012, -0.146), "hood": Vector3(0, -0.004, -1.093),
}

var model: Node3D
var skel: Skeleton3D
var wheel_meshes: Array[MeshInstance3D] = []
var steer_bone: Array[int] = [-1, -1]
var wheel_bone: Array[int] = [-1, -1, -1, -1]
var hub_rest: Array[Vector3] = []        # vehicle space
var bone_rest_pos: Array[Vector3] = []   # local rest origin of steer (0,1) / wheel (2,3)

# --- configuration / state
var parts: Dictionary = {}   # slot -> part id (empty = disassembled)
var start_assembled := true
var chassis_mass := Data.FIAT_CHASSIS_MASS
var fluid_mass := 0.0
var welded: Array[Node3D] = []   # welded cargo roots (meta: part_id, state)
var slot_nodes: Dictionary = {}  # slot -> mounted visual
var slot_state: Dictionary = {}  # slot -> state dict (fluids ...)
var ghosts: Dictionary = {}      # slot -> ghost MeshInstance3D
var cargo_mass := 0.0          # misc extra (tests, Phase 2 welded bodies)
var driven: Array[int] = [2, 3]  # rear-engine, rear-wheel drive
var engine_on := true          # Phase 3 gates this on fuel/oil/battery
var control_from_input := false
var throttle := 0.0            # -1..1
var steer_input := 0.0         # -1..1, left positive
var brake_input := 0.0
var handbrake := false

var temp_c := 30.0
var body_paint := Color(0.75, 0.05, 0.08)
var stall_reason := ""         # why the engine last stopped (shown on HUD)
var _fluid_acc := 0.0
var gear := 0
var rpm := 0.0
var speed_ms := 0.0            # signed, along vehicle forward
var steer_angle := 0.0         # radians, left positive
var spin: Array[float] = [0.0, 0.0, 0.0, 0.0]
var spin_rate: Array[float] = [0.0, 0.0, 0.0, 0.0]
var ext: Array[float] = [SPRING_REST, SPRING_REST, SPRING_REST, SPRING_REST]
var grounded: Array[bool] = [false, false, false, false]
var _prev_s: Array[float] = [SPRING_REST, SPRING_REST, SPRING_REST, SPRING_REST]
var _shift_cd := 0.0
var _accel_lp := Vector3.ZERO
var _prev_vel := Vector3.ZERO

func _ready() -> void:
	add_to_group("vehicles")
	parts_changed.connect(_apply_lights)
	collision_layer = Data.L_VEHICLE
	collision_mask = Data.L_WORLD | Data.L_PROPS | Data.L_STRUCT
	can_sleep = false
	# project default damping (0.1) is COMBINEd with body damping and silently capped top speed -> replace it
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.0
	angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	angular_damp = 0.6
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0, -0.2, 0.15)
	var pm := PhysicsMaterial.new()
	pm.friction = 0.3
	physics_material_override = pm

	var cs := CollisionShape3D.new()
	cs.name = "BoxCollision"
	var bs := BoxShape3D.new()
	bs.size = BOX
	cs.shape = bs
	add_child(cs)

	model = Node3D.new()
	model.name = "Model"
	model.rotation.y = PI
	model.position.y = -BOX_CENTER_MODEL_Y
	add_child(model)
	var inst: Node = GLB.instantiate()
	model.add_child(inst)
	model.add_child(UNDERBODY.instantiate())
	skel = inst.find_child("Skeleton3D", true, false) as Skeleton3D
	assert(skel != null, "Fiat GLB has no Skeleton3D")
	for i in 4:
		var wb := skel.find_bone("wheel_" + WHEEL_ID[i])
		wheel_bone[i] = wb
		var mi := skel.get_node_or_null("Wheel_" + WHEEL_ID[i]) as MeshInstance3D
		wheel_meshes.append(mi)
		hub_rest.append(model.transform * skel.get_bone_global_rest(wb).origin)
		if i < 2:
			var sb := skel.find_bone("steer_" + WHEEL_ID[i])
			steer_bone[i] = sb
			bone_rest_pos.append(skel.get_bone_rest(sb).origin)
		else:
			bone_rest_pos.append(skel.get_bone_rest(wb).origin)
	_build_ghosts()
	if start_assembled:
		for slot in Data.default_fiat_parts():
			mount(slot, Data.default_fiat_parts()[slot])
		set_slot_fluid("tank", "gasoline", 12.0)
		set_slot_fluid("engine", "oil", 3.0)
		set_slot_fluid("radiator", "water", 2.5)
	recompute_mass()
	_apply_wheel_visibility()
	rpm = engine_stat("idle_rpm", 900.0)

# ------------------------------------------------------------------ parts / mass
func part_stat(slot: String, key: String, default: Variant = 0.0) -> Variant:
	var id: String = parts.get(slot, "")
	if id == "":
		return default
	return Data.part(id).get(key, default)

func engine_stat(key: String, default: Variant = 0.0) -> Variant:
	return part_stat("engine", key, default)

func mounted_mass() -> float:
	var m := 0.0
	for slot in parts:
		m += float(Data.part(parts[slot]).get("mass", 0.0))
	return m

func welded_mass() -> float:
	var m := 0.0
	for w in welded:
		m += float(w.get_meta("mass"))
	return m

func total_mass() -> float:
	return chassis_mass + mounted_mass() + fluid_mass + welded_mass() + cargo_mass

func recompute_mass() -> void:
	mass = total_mass()
	# welded cargo shifts the centre of mass (it keeps its offset on the car)
	var base := chassis_mass + mounted_mass() + fluid_mass + cargo_mass
	var moment := BASE_COM * base
	for w in welded:
		moment += w.position * float(w.get_meta("mass"))
	center_of_mass = moment / mass
	mass_changed.emit(mass)

# ------------------------------------------------------------------ slots / mounting / welding
func slot_local_pos(slot: String) -> Vector3:
	if slot.begins_with("wheel_"):
		return hub_rest[WHEEL_ID.find(slot.substr(6))]
	return SLOT_POS.get(slot, Vector3.ZERO)

func slot_world_pos(slot: String) -> Vector3:
	return global_transform * slot_local_pos(slot)

func slot_kind(slot: String) -> String:
	return Data.FIAT_SLOTS.get(slot, "")

func can_mount(slot: String, id: String) -> bool:
	return Data.FIAT_SLOTS.has(slot) and not parts.has(slot) and Data.part(id).get("kind", "") == slot_kind(slot)

func mount(slot: String, id: String, state: Dictionary = {}) -> bool:
	if not can_mount(slot, id):
		return false
	parts[slot] = id
	slot_state[slot] = state.duplicate(true)
	if slot == "battery" and not slot_state[slot].get("extra", {}).has("charge"):
		set_battery_charge(slot_cap("battery") * 0.7)
	_update_fluid_mass()
	var kind: String = Data.part(id).get("kind", "")
	if kind == "door" or kind == "hood":
		# doors hinge on their front edge (leaf rearwards, +Z) and swing out sideways; the front lid hinges on its rear
		# edge by the windscreen (leaf forwards, -Z) and lifts. The model is the left door; the right one is mirrored.
		var hd := HingedDoor.new()
		hd.slot = slot
		var hinge: Vector3 = Data.part(id).get("hinge", Vector3.ZERO)
		var vis := PartVisual.build(id, true)
		if kind == "hood":
			hd.label = "hood"
			hd.axis = "x"
			hd.max_angle = deg_to_rad(60.0)
			hd.side = 1.0
		else:
			hd.label = "car door"
			hd.max_angle = deg_to_rad(70.0)
			hd.side = -1.0 if slot == "door_L" else 1.0
			if slot == "door_R":
				hinge.x = -hinge.x
				vis.scale.x = -1.0
		hd.position = slot_local_pos(slot) + hinge
		hd.add_child(vis)
		add_child(hd)
		if painted:
			for mi in vis.find_children("*", "MeshInstance3D", true, false):
				_tint(mi, body_paint)
		slot_nodes[slot] = hd
		hd.set_open(float(slot_state[slot].get("extra", {}).get("open", 0.0)))
	elif not slot.begins_with("wheel_"):
		var v := PartVisual.build(id)
		v.position = slot_local_pos(slot)
		add_child(v)
		slot_nodes[slot] = v
	_apply_wheel_visibility()
	recompute_mass()
	parts_changed.emit()
	return true

## Removes a mounted part; returns {"id", "state"} (empty if slot empty).
func unmount(slot: String) -> Dictionary:
	if not parts.has(slot):
		return {}
	var out := {"id": parts[slot], "state": slot_state.get(slot, {})}
	if slot_nodes.has(slot) and slot_nodes[slot] is HingedDoor:
		var ex: Dictionary = out.state.get("extra", {})
		ex["open"] = (slot_nodes[slot] as HingedDoor).open
		out.state["extra"] = ex
	parts.erase(slot)
	slot_state.erase(slot)
	_update_fluid_mass()
	if slot_nodes.has(slot):
		slot_nodes[slot].queue_free()
		slot_nodes.erase(slot)
	_apply_wheel_visibility()
	recompute_mass()
	parts_changed.emit()
	return out

## Nearest slot to a world point. kind_filter "" = any; only_occupied/only_free filter by state.
func nearest_slot(world_pos: Vector3, max_dist := 1.0, kind_filter := "", only_occupied := false, only_free := false) -> String:
	var best := ""
	var bd := max_dist
	for slot in Data.FIAT_SLOTS:
		if kind_filter != "" and slot_kind(slot) != kind_filter:
			continue
		if only_occupied and not parts.has(slot):
			continue
		if only_free and parts.has(slot):
			continue
		var d := world_pos.distance_to(slot_world_pos(slot))
		if d < bd:
			bd = d
			best = slot
	return best

func _build_ghosts() -> void:
	for slot in Data.FIAT_SLOTS:
		var g := MeshInstance3D.new()
		var bm := BoxMesh.new()
		var ext_v := Vector3(0.3, 0.3, 0.3)
		for id in Data.PARTS:
			if Data.PARTS[id].kind == slot_kind(slot):
				ext_v = PartVisual.extents(id)
				break
		bm.size = ext_v
		g.mesh = bm
		g.position = slot_local_pos(slot)
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(0, 1, 0, 0.35)
		mat.no_depth_test = true
		g.material_override = mat
		g.visible = false
		add_child(g)
		ghosts[slot] = g

## Shows ghost indicators for slots near `world_pos`: green = this item fits there, red = it does not.
func show_ghosts(item_id: String, world_pos: Vector3, radius := 1.3) -> String:
	var best := ""
	var bd := radius
	for slot in ghosts:
		var d := world_pos.distance_to(slot_world_pos(slot))
		var g: MeshInstance3D = ghosts[slot]
		if item_id == "" or d > radius:
			g.visible = false
			continue
		g.visible = true
		var ok := can_mount(slot, item_id)
		(g.material_override as StandardMaterial3D).albedo_color = Color(0, 1, 0.1, 0.4) if ok else Color(1, 0.1, 0.1, 0.35)
		if ok and d < bd:
			bd = d
			best = slot
	return best

func door_for_slot(slot: String) -> HingedDoor:
	return slot_nodes.get(slot) as HingedDoor

func hide_ghosts() -> void:
	for slot in ghosts:
		ghosts[slot].visible = false

func near_surface(world_pos: Vector3, tol := 0.7) -> bool:
	var l := to_local(world_pos)
	var q := Vector3(maxf(absf(l.x) - BOX.x * 0.5, 0.0), maxf(absf(l.y) - BOX.y * 0.5, 0.0), maxf(absf(l.z) - BOX.z * 0.5, 0.0))
	return q.length() <= tol

## Welds a loose Part onto the car keeping its current world transform (offset preserved).
func weld(part: Part) -> bool:
	if part == null or not near_surface(part.global_position):
		return false
	var xf := part.global_transform
	var holder := Node3D.new()
	holder.name = "Welded_" + part.part_id
	holder.set_meta("part_id", part.part_id)
	holder.set_meta("state", part.get_state())
	holder.set_meta("mass", part.total_mass())
	add_child(holder)
	holder.global_transform = xf
	var shapes: Array[Node] = []
	for c in part.get_children():
		if c is Node3D:
			var t: Transform3D = (c as Node3D).global_transform
			part.remove_child(c)
			# a CollisionShape3D only registers with its DIRECT parent body: under the holder it was a ghost that
			# no ray could hit, so welded cargo could never be looked at (or unwelded). Shapes live on the car.
			var is_shape := c is CollisionShape3D
			(self if is_shape else holder).add_child(c)
			(c as Node3D).global_transform = t
			if is_shape:
				c.set_meta("holder", holder)
				shapes.append(c)
	holder.set_meta("shapes", shapes)
	welded.append(holder)
	part.queue_free()
	recompute_mass()
	parts_changed.emit()
	return true

## Releases welded cargo back into the world as a loose Part (inherits car velocity).
func unweld(holder: Node3D) -> Part:
	if not welded.has(holder):
		return null
	var p := Part.create(holder.get_meta("part_id"))
	var xf := holder.global_transform
	welded.erase(holder)
	for sh: Node in holder.get_meta("shapes", []):
		sh.queue_free()
	holder.queue_free()
	get_parent().add_child(p)
	p.global_transform = xf
	p.set_state(holder.get_meta("state"))
	p.linear_velocity = linear_velocity
	p.angular_velocity = angular_velocity
	recompute_mass()
	parts_changed.emit()
	return p

## Resolve a raycast hit (shape index) to a welded item, or null.
func welded_from_shape(shape_idx: int) -> Node3D:
	var owner_id := shape_find_owner(shape_idx)
	if owner_id < 0:
		return null
	var n := shape_owner_get_owner(owner_id) as Node
	while n != null and n != self:
		if n is Node3D and welded.has(n):
			return n
		if n.has_meta("holder"):
			var h: Node3D = n.get_meta("holder")
			return h if welded.has(h) else null
		n = n.get_parent()
	return null

func _apply_wheel_visibility() -> void:
	if wheel_meshes.size() < 4:
		return
	for i in 4:
		if wheel_meshes[i]:
			wheel_meshes[i].visible = parts.has("wheel_" + WHEEL_ID[i])

func wheel_mounted(i: int) -> bool:
	return parts.has("wheel_" + WHEEL_ID[i])

func tyre_ratio() -> float:
	var s := 0.0
	var n := 0
	for i in 4:
		if wheel_mounted(i):
			s += float(part_stat("wheel_" + WHEEL_ID[i], "ratio", 1.0))
			n += 1
	return s / n if n > 0 else 1.0

func tyre_grip(i: int) -> float:
	return float(part_stat("wheel_" + WHEEL_ID[i], "grip", 1.0))

func tyre_radius(i: int) -> float:
	return float(part_stat("wheel_" + WHEEL_ID[i], "radius", 0.25))

# ------------------------------------------------------------------ fluids / battery
func slot_cap(slot: String) -> float:
	if not parts.has(slot):
		return 0.0
	var d := Data.part(parts[slot])
	match slot:
		"engine": return float(d.get("oil_cap", 0.0))
		"battery": return float(d.get("cap", 0.0))
		_: return float(d.get("cap", 0.0))

func slot_fluid(slot: String) -> Dictionary:
	var st: Dictionary = slot_state.get(slot, {})
	return {"type": st.get("fluid_type", ""), "amount": float(st.get("fluid_amount", 0.0)), "cap": slot_cap(slot)}

func set_slot_fluid(slot: String, type: String, amount: float) -> void:
	if not parts.has(slot):
		return
	var st: Dictionary = slot_state.get(slot, {})
	st["fluid_type"] = type if amount > 0.0001 else ""
	st["fluid_amount"] = clampf(amount, 0.0, slot_cap(slot))
	slot_state[slot] = st
	_update_fluid_mass()

func _update_fluid_mass() -> void:
	var m := 0.0
	for slot in ["tank", "engine", "radiator"]:
		var f := slot_fluid(slot)
		m += f.amount * float(Data.FLUID_DENSITY.get(f.type, 0.0))
	if absf(m - fluid_mass) > 0.05:
		fluid_mass = m
		recompute_mass()

func battery_charge() -> float:
	if not parts.has("battery"):
		return 0.0
	var st: Dictionary = slot_state.get("battery", {})
	var ex: Dictionary = st.get("extra", {})
	return float(ex.get("charge", slot_cap("battery") * 0.7))

func set_battery_charge(c: float) -> void:
	if not parts.has("battery"):
		return
	var st: Dictionary = slot_state.get("battery", {})
	var ex: Dictionary = st.get("extra", {})
	ex["charge"] = clampf(c, 0.0, slot_cap("battery"))
	st["extra"] = ex
	slot_state["battery"] = st

func battery_frac() -> float:
	var cap := slot_cap("battery")
	return battery_charge() / cap if cap > 0.0 else 0.0

func fuel_type() -> String:
	return str(engine_stat("fuel", ""))

## Why the engine cannot be cranked right now ("" = it can).
func start_issue() -> String:
	if not parts.has("engine"):
		return "no engine fitted"
	if not parts.has("gearbox"):
		return "no gearbox fitted"
	var wheels := 0
	for i in 4:
		if wheel_mounted(i):
			wheels += 1
	if wheels < 4:
		return "missing wheels (%d/4)" % wheels
	if not parts.has("battery"):
		return "no battery fitted"
	if battery_charge() < 1.0:
		return "battery is flat"
	return run_issue()

## Conditions that must hold while the engine runs (checked every frame).
func run_issue() -> String:
	if not parts.has("engine"):
		return "no engine fitted"
	var fuel := fuel_type()
	if fuel == "electricity":
		if battery_charge() < 0.5:
			return "battery is flat"
	else:
		if not parts.has("tank"):
			return "no fuel tank fitted"
		var f := slot_fluid("tank")
		if f.amount < 0.02:
			return "fuel tank is empty"
		if f.type != fuel:
			return "wrong fuel: engine needs %s but tank has %s" % [fuel, f.type]
		var oil_cap := float(engine_stat("oil_cap", 0.0))
		if oil_cap > 0.0 and slot_fluid("engine").amount < 0.2 * oil_cap:
			return "engine oil too low (%.1f/%.1f L)" % [slot_fluid("engine").amount, oil_cap]
	if float(engine_stat("heat", 0.0)) > 0.0:
		if not parts.has("radiator"):
			return "no radiator fitted"
		var r := slot_fluid("radiator")
		if r.amount < 0.3 * r.cap:
			return "radiator needs water/coolant (%.1f/%.1f L)" % [r.amount, r.cap]
	if temp_c > 115.0:
		return "engine overheated (%d C) - let it cool" % int(temp_c)
	return ""

func radiator_rating() -> float:
	if not parts.has("radiator"):
		return 0.0
	var r := slot_fluid("radiator")
	var base := float(part_stat("radiator", "rating", 0.0))
	var fill := clampf(r.amount / maxf(r.cap, 0.1) / 0.6, 0.0, 1.0)
	return base * fill * (1.3 if r.type == "coolant" else 1.0)

func _simulate_engine(dt: float) -> void:
	var load := clampf(absf(throttle), 0.0, 1.0)
	var heat := float(engine_stat("heat", 0.0))
	var amb := 30.0
	if engine_on:
		var hp := float(engine_stat("hp", 0.0))
		var fuel := fuel_type()
		if fuel == "electricity":
			set_battery_charge(battery_charge() - hp * (0.05 + 0.95 * load) * 0.004 * dt)
		else:
			var rate := hp * (0.1 + 0.9 * load) * Data.FUEL_RATE * (0.8 if fuel == "diesel" else 1.0)
			var tf := slot_fluid("tank")
			set_slot_fluid("tank", tf.type, tf.amount - rate * dt)
			var of := slot_fluid("engine")
			if of.cap > 0.0:
				set_slot_fluid("engine", of.type, of.amount - 0.0004 * (0.2 + load) * dt)
		var issue := run_issue()
		if issue != "":
			engine_on = false
			stall_reason = issue
			Snd.play_at("engine_stop", _engine_pos(), 0.0)
	# thermal: equilibrium rises with heat output, falls with radiator rating and airflow
	if heat > 0.0:
		var rating := maxf(radiator_rating(), 0.02)
		var heat_in := heat * (0.05 + 0.95 * load) if engine_on else 0.0
		var t_eq := amb + 70.0 * heat_in / (rating * (1.0 + absf(speed_ms) / 60.0))
		t_eq = minf(t_eq, 160.0)
		temp_c = move_toward(temp_c, t_eq, absf(t_eq - temp_c) * dt / 25.0 + 0.01 * dt)

# ------------------------------------------------------------------ paint
const PAINTS := [Color(0.75, 0.05, 0.08), Color(0.1, 0.25, 0.7), Color(0.92, 0.92, 0.9), Color(0.95, 0.75, 0.1), Color(0.1, 0.45, 0.2), Color(0.08, 0.08, 0.08), Color(0.9, 0.4, 0.08)]
var paint_idx := 0

func cycle_paint() -> void:
	paint_idx = (paint_idx + 1) % PAINTS.size()
	set_paint(PAINTS[paint_idx])

## Tints the body: replaces the baked red albedo with a flat colour but keeps normal/roughness/clearcoat.
func set_paint(c: Color) -> void:
	body_paint = c
	painted = true
	var body := skel.get_node_or_null("Body") as MeshInstance3D
	if body != null:
		_tint(body, c)
	for slot in slot_nodes:
		if slot_nodes[slot] is HingedDoor:
			for mi in (slot_nodes[slot] as Node).find_children("*", "MeshInstance3D", true, false):
				_tint(mi, c)

var painted := false

## Paint colour on every car-paint surface of one mesh (the body, or a mounted door / hood cut from the same model).
func _tint(mi: MeshInstance3D, c: Color) -> void:
	if mi.mesh == null:
		return
	for i in mi.mesh.get_surface_count():
		var m := mi.mesh.surface_get_material(i) as StandardMaterial3D
		if m != null and m.resource_name.find("Car_paint") >= 0:
			var dup := m.duplicate() as StandardMaterial3D
			dup.albedo_texture = null
			dup.albedo_color = c
			mi.set_surface_override_material(i, dup)

# ------------------------------------------------------------------ windows (sledgehammer / bullets)
var windows_broken := false

## A hit above the beltline shatters the windows (one shared glass material). Returns true the first time.
func hit_at(pos: Vector3) -> bool:
	if windows_broken or to_local(pos).y < 0.62:
		return false
	break_windows()
	return true

func break_windows() -> void:
	windows_broken = true
	if is_inside_tree():
		Snd.play_at("glass_break", global_position + global_basis.y * 0.8, 2.0)
	var body := skel.get_node_or_null("Body") as MeshInstance3D
	if body == null:
		return
	var img := Image.create(128, 128, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.8, 0.88, 0.92, 0.22))
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var c := Vector2(rng.randf_range(40, 88), rng.randf_range(40, 88))
	for i in 16:
		var d := Vector2.from_angle(TAU * i / 16.0 + rng.randf() * 0.25)
		for t in 128:
			var q := c + d * t
			if q.x < 0 or q.y < 0 or q.x >= 128 or q.y >= 128:
				break
			img.set_pixelv(q, Color(1, 1, 1, 0.95))
	for ring: float in [9.0, 20.0, 34.0, 50.0]:
		for k in 120:
			var q := c + Vector2.from_angle(TAU * k / 120.0) * (ring + rng.randf_range(-1.5, 1.5))
			if q.x >= 0 and q.y >= 0 and q.x < 128 and q.y < 128:
				img.set_pixelv(q, Color(1, 1, 1, 0.9))
	var tex := ImageTexture.create_from_image(img)
	for i in body.mesh.get_surface_count():
		var m := body.mesh.surface_get_material(i) as StandardMaterial3D
		if m != null and m.resource_name.find("Windows") >= 0:
			var dup := m.duplicate() as StandardMaterial3D
			dup.albedo_texture = tex
			dup.albedo_color = Color.WHITE
			dup.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			body.set_surface_override_material(i, dup)

# ------------------------------------------------------------------ trailer hitch
var trailer: Part = null           # the Trailer pinned to the rear ball, if any
const HITCH_LOCAL := Vector3(0.0, 0.34, 1.62)

func hitch_point() -> Vector3:
	return to_global(HITCH_LOCAL)

# ------------------------------------------------------------------ lights (H)
var headlights_on := false
var _head_spots: Array[SpotLight3D] = []
var _light_mats := {}                # "head" / "brake" -> this vehicle's own copy of the GLB material
var _brake_lit := false

func toggle_headlights() -> String:
	if not headlights_on and battery_frac() <= 0.02:
		return "No battery power for the lights"
	headlights_on = not headlights_on
	_apply_lights()
	return "Headlights on" if headlights_on else "Headlights off"

## Duplicates the shared GLB material whose name contains `key` so only this car glows.
func _light_material(slot: String, key: String) -> StandardMaterial3D:
	if _light_mats.has(slot):
		return _light_mats[slot]
	for mi in skel.get_children():
		var m := mi as MeshInstance3D
		if m == null or m.mesh == null:
			continue
		for i in m.mesh.get_surface_count():
			var src := m.mesh.surface_get_material(i) as StandardMaterial3D
			if src != null and src.resource_name.find(key) >= 0:
				var dup := src.duplicate() as StandardMaterial3D
				m.set_surface_override_material(i, dup)
				_light_mats[slot] = dup
				return dup
	return null

func _apply_lights() -> void:
	if skel == null:
		return
	var lit := headlights_on and battery_frac() > 0.02
	if lit and _head_spots.is_empty():
		for sx in [-1.0, 1.0]:
			var sp := SpotLight3D.new()
			sp.position = Vector3(sx * 0.5, -0.2, -1.5)
			sp.rotation.x = deg_to_rad(-2.0)
			sp.spot_range = 42.0
			sp.spot_angle = 32.0
			sp.spot_attenuation = 0.9
			sp.light_energy = 5.0
			sp.light_color = Color(1.0, 0.93, 0.78)
			add_child(sp)
			_head_spots.append(sp)
	for sp in _head_spots:
		sp.visible = lit
	var hm := _light_material("head", "Headlight")
	if hm != null:
		hm.emission_enabled = lit
		hm.emission = Color(1.0, 0.92, 0.7)
		hm.emission_energy_multiplier = 3.0
	var bm := _light_material("brake", "Brake_Lights")
	if bm != null:
		var on := lit or (_brake_lit and battery_frac() > 0.02)
		bm.emission_enabled = on
		bm.emission = Color(1.0, 0.05, 0.03)
		bm.emission_energy_multiplier = 2.5 if _brake_lit else 0.7

# ------------------------------------------------------------------ driveability
func seat_issue() -> String:
	return "" if parts.has("seat_driver") else "No driver seat fitted"

func toggle_engine() -> String:
	if engine_on:
		engine_on = false
		stall_reason = ""
		Snd.play_at("engine_stop", _engine_pos(), 0.0)
		return "Engine off"
	var issue := start_issue()
	if issue != "":
		stall_reason = issue
		# a starter needs a charged battery to turn; with one it cranks but the engine does not catch
		var cranks := parts.has("battery") and battery_frac() > 0.02 and parts.has("engine")
		Snd.play_at("engine_crank_fail" if cranks else "battery_click", _engine_pos(), 0.0, 1.0, 0.0)
		return "Won't start: " + issue
	if parts.has("battery"):
		set_battery_charge(battery_charge() - 1.0)
	Snd.play_at("engine_start", _engine_pos(), 0.0, 1.0, 0.0)
	_engine_quiet = 0.85          # the start sample already holds the first idle beats; let it finish them
	engine_on = true
	stall_reason = ""
	return "Engine started"

# ------------------------------------------------------------------ gearbox / limits
func ratios() -> Array:
	return part_stat("gearbox", "ratios", [1.0])

func gear_ratio(g: int = -2) -> float:
	var r := ratios()
	if g == -2:
		g = gear
	if g < 0:
		return float(part_stat("gearbox", "reverse", 6.0))
	return float(r[clampi(g, 0, r.size() - 1)])

func aero_limit() -> float:
	return Data.aero_limit_kmh(float(engine_stat("hp", 1.0)))

func rev_limit(g: int = -2) -> float:
	return Data.rev_limit_kmh(float(engine_stat("max_rpm", 5000.0)), gear_ratio(g), tyre_ratio())

func top_speed_kmh() -> float:
	## Top gear: lower of rev limiter and aero limit.
	return minf(rev_limit(ratios().size() - 1), aero_limit())

func current_limit_kmh() -> float:
	return minf(rev_limit(), aero_limit())

func speed_kmh() -> float:
	return speed_ms * 3.6

func steer_lock() -> float:
	return deg_to_rad(Data.FULL_LOCK_DEG) * Data.steer_factor(speed_kmh(), top_speed_kmh())

# ------------------------------------------------------------------ physics
func _physics_process(dt: float) -> void:
	_simulate_engine(dt)
	if control_from_input:
		throttle = Input.get_axis("brake_reverse", "accelerate")
		steer_input = Input.get_axis("steer_right", "steer_left")
		handbrake = Input.is_action_pressed("handbrake")
	var gxf := global_transform
	var fwd_v := -gxf.basis.z
	speed_ms = linear_velocity.dot(fwd_v)

	# steering
	var target := steer_input * steer_lock()
	steer_angle = move_toward(steer_angle, target, 2.2 * dt)

	_update_gear(dt)

	var m := mass
	var space := get_world_3d().direct_space_state
	# spring rates tuned so DESIGN_MASS sits exactly at SPRING_REST on every corner; heavier loads sag visibly.
	# The car is rear-heavy (engine behind the rear axle), so each axle's rate follows its share of the static load:
	# with one shared rate the nose rode ~2.4 deg high.
	var zf: float = hub_rest[0].z
	var zr: float = hub_rest[2].z
	var front_share := clampf((zr - BASE_COM.z) / (zr - zf), 0.2, 0.8)
	var up := gxf.basis.y
	var space_fwd_force := _drive_force_total()
	var n_driven := 0
	for d in driven:
		if wheel_mounted(d) and grounded[d]:
			n_driven += 1
	n_driven = maxi(n_driven, 1)

	var loads: Array[float] = [0.0, 0.0, 0.0, 0.0]
	var hits: Array = [null, null, null, null]
	for i in 4:
		grounded[i] = false
		if not wheel_mounted(i):
			ext[i] = lerpf(ext[i], SPRING_MAX, 0.2)
			continue
		var r := tyre_radius(i)
		var anchor := gxf * (hub_rest[i] + Vector3(0, SPRING_REST, 0))
		var q := PhysicsRayQueryParameters3D.create(anchor, anchor - up * (SPRING_MAX + r))
		q.exclude = [get_rid()]
		q.collision_mask = 1 | 8
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			ext[i] = lerpf(ext[i], SPRING_MAX, 0.25)
			_prev_s[i] = ext[i]
			continue
		var d: float = anchor.distance_to(hit.position)
		var s := clampf(d - r, 0.0, SPRING_MAX)
		ext[i] = s
		grounded[i] = true
		var comp := SPRING_MAX - s
		var comp_vel := (_prev_s[i] - s) / dt
		_prev_s[i] = s
		var share := front_share if i < 2 else 1.0 - front_share
		var kk := Data.DESIGN_MASS * 9.8 * share / 2.0 / (SPRING_MAX - SPRING_REST)
		var c := 2.0 * 0.32 * sqrt(kk * m * share / 2.0)
		var force := kk * comp + c * comp_vel
		if s < SPRING_MIN:
			force += 80000.0 * (SPRING_MIN - s)
		force = maxf(force, 0.0)
		loads[i] = force
		hits[i] = hit
		var n: Vector3 = hit.normal
		apply_force(n * force, hit.position - gxf.origin)

	# tyre forces
	for i in 4:
		var hit: Variant = hits[i]
		if hit == null:
			spin_rate[i] = lerpf(spin_rate[i], 0.0, 0.02)
			continue
		var n: Vector3 = hit.normal
		var delta := steer_angle if i < 2 else 0.0
		var wf_l := Vector3(-sin(delta), 0, -cos(delta))
		var wf := (gxf.basis * wf_l)
		wf = (wf - n * wf.dot(n)).normalized()
		var wr := wf.cross(n).normalized()
		var rel: Vector3 = hit.position - gxf.origin
		var v := linear_velocity + angular_velocity.cross(rel)
		var v_long := v.dot(wf)
		var v_lat := v.dot(wr)
		var grip := MU * tyre_grip(i)
		var maxf_ := grip * loads[i]
		var f_lat := clampf(-v_lat * (m / 4.0) * 18.0, -maxf_, maxf_)
		if handbrake and i >= 2:
			f_lat *= 0.45
		var f_long := 0.0
		if driven.has(i):
			f_long += space_fwd_force / n_driven
		var brk := brake_input
		if throttle < -0.05 and speed_ms > 1.0:
			brk = maxf(brk, -throttle)
		if handbrake and i >= 2:
			brk = 1.0
		if brk > 0.0:
			var stop := clampf(-v_long * (m / 4.0) / dt, -maxf_ * 0.9 * brk, maxf_ * 0.9 * brk)
			f_long += stop
		f_long += -v_long * 0.015 * (m / 4.0) # rolling resistance
		# friction circle
		var tot := Vector2(f_long, f_lat)
		if tot.length() > maxf_ and maxf_ > 0.0:
			tot = tot.normalized() * maxf_
		# lateral force acts at COM height (arcade anti-roll): at track 0.87 / COM 0.54 m the real
		# contact-point lever tips the car over at mu 1.1
		var com_off := gxf.basis * center_of_mass
		var lat_pos := rel - up * (rel - com_off).dot(up)
		# drive / brake force acts partly up toward COM height (anti-squat / anti-dive geometry): at the contact
		# point the soft springs let the nose lift ~7 deg on a standing start and the front wheels hang out of the arches
		var long_pos := rel - up * (rel - com_off).dot(up) * ANTI_PITCH
		apply_force(wf * tot.x, long_pos)
		apply_force(wr * tot.y, lat_pos)
		spin_rate[i] = v_long / tyre_radius(i)

	# aero drag tied to the aero-limit formula (balances full power at v_aero)
	var v_aero_ms := aero_limit() / 3.6
	var cd := float(engine_stat("hp", 1.0)) * 745.7 * Data.DRIVETRAIN_EFF / maxf(pow(v_aero_ms, 3.0), 1.0)
	var vv := linear_velocity
	apply_central_force(-vv.normalized() * cd * vv.length_squared())

	_accel_lp = _accel_lp.lerp((linear_velocity - _prev_vel) / dt, 0.1)
	_prev_vel = linear_velocity

func _drive_force_total() -> float:
	if not engine_on:
		return 0.0
	var hp := float(engine_stat("hp", 0.0))
	var max_rpm := float(engine_stat("max_rpm", 5000.0))
	var p_w := hp * 745.7 * Data.DRIVETRAIN_EFF * Data.power_curve(rpm, max_rpm)
	var lim_ms := current_limit_kmh() / 3.6
	if throttle > 0.02:
		var v := maxf(speed_ms, 2.0)
		var fade := clampf((lim_ms - maxf(speed_ms, 0.0)) / (0.04 * lim_ms), 0.0, 1.0)
		return throttle * p_w / v * fade
	if throttle < -0.02 and speed_ms <= 1.0:
		var v2 := maxf(-speed_ms, 2.0)
		var rev_lim := 0.3 * lim_ms
		var fade2 := clampf((rev_lim + speed_ms) / (0.1 * rev_lim), 0.0, 1.0)
		return throttle * 0.6 * p_w / v2 * fade2
	return 0.0

func _update_gear(dt: float) -> void:
	var tr := tyre_ratio()
	var max_rpm := float(engine_stat("max_rpm", 5000.0))
	var idle := float(engine_stat("idle_rpm", 900.0))
	_shift_cd = maxf(_shift_cd - dt, 0.0)
	var top := ratios().size() - 1
	if throttle < -0.02 and speed_ms <= 1.0:
		gear = -1
	elif gear < 0:
		gear = 0
	if gear >= 0 and _shift_cd <= 0.0:
		var rpm_now := Data.rpm_for_speed(speed_kmh(), gear_ratio(gear), tr)
		if gear < top and rpm_now > 0.88 * max_rpm:
			gear += 1
			_shift_cd = 0.35
		elif gear > 0 and rpm_now < 0.4 * max_rpm and Data.rpm_for_speed(speed_kmh(), gear_ratio(gear - 1), tr) < 0.85 * max_rpm:
			gear -= 1
			_shift_cd = 0.35
	var rpm_w := Data.rpm_for_speed(speed_kmh(), gear_ratio(gear), tr)
	var rpm_slip := lerpf(idle, 0.5 * max_rpm, clampf(absf(throttle), 0.0, 1.0))
	var target := clampf(maxf(rpm_w, rpm_slip), idle, max_rpm) if engine_on else 0.0
	rpm = lerpf(rpm, target, clampf(8.0 * dt, 0.0, 1.0))

# ------------------------------------------------------------------ sound
## Engine hum: one looping 1500 rpm sample whose pitch follows rpm; louder under throttle. The engine sits in the
## tail (rear-engined Fiat), so the sound comes from there.
var engine_snd: AudioStreamPlayer3D
var _engine_quiet := 0.0

func _engine_pos() -> Vector3:
	return to_global(Vector3(0, -0.1, 1.3)) if is_inside_tree() else Vector3.ZERO

func _update_engine_sound(dt: float) -> void:
	_engine_quiet = maxf(_engine_quiet - dt, 0.0)
	var running := engine_on and parts.has("engine") and _engine_quiet <= 0.0
	if not running:
		if engine_snd != null and engine_snd.playing:
			engine_snd.stop()
		return
	if engine_snd == null:
		engine_snd = Snd.make_loop("engine_loop", self, -6.0)
		if engine_snd == null:
			return
		engine_snd.position = Vector3(0, -0.1, 1.3)
	if not engine_snd.playing:
		engine_snd.play()
	engine_snd.pitch_scale = clampf(maxf(rpm, 600.0) / 1500.0, 0.35, 3.5)
	engine_snd.volume_db = lerpf(-8.0, -1.0, clampf(absf(throttle), 0.0, 1.0))

# ------------------------------------------------------------------ visuals
func _process(_dt: float) -> void:
	_update_engine_sound(_dt)
	if skel == null:
		return
	var braking := brake_input > 0.1 or handbrake or (control_from_input and throttle < -0.1 and speed_ms > 1.0)
	if braking != _brake_lit:
		_brake_lit = braking
		_apply_lights()
	for i in 4:
		spin[i] = fposmod(spin[i] + spin_rate[i] * _dt, TAU)
		var droop := ext[i] - SPRING_REST   # + = wheel hangs lower than at rest
		var base: Vector3 = bone_rest_pos[i]
		var pos := base + Vector3(0, -droop, 0)
		var spin_q := Quaternion(Vector3.RIGHT, spin[i])
		if i < 2:
			skel.set_bone_pose_position(steer_bone[i], pos)
			skel.set_bone_pose_rotation(steer_bone[i], Quaternion(Vector3.UP, steer_angle))
			skel.set_bone_pose_rotation(wheel_bone[i], spin_q)
		else:
			skel.set_bone_pose_position(wheel_bone[i], pos)
			skel.set_bone_pose_rotation(wheel_bone[i], spin_q)
