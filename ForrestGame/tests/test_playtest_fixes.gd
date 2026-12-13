extends SceneTree
## Playtest fixes (Dec 13, 2026): dragged/carried parts can't be pushed through floors, dropped weapons
## don't land inside walls, and a part that still slips under the ground is put back on top.
## Run: godot --headless --path . --fixed-fps 60 -s tests/test_playtest_fixes.gd

var fails := 0

func check(ok: bool, msg: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + msg)
	if not ok:
		fails += 1

func _initialize() -> void:
	var main: Node = (load("res://scenes/Main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	for i in 120:
		await physics_frame
	var pl: Player = main.player
	var gas: Part = get_nodes_in_group("parts").filter(func(p): return p.part_id == "gascan")[0]
	var garage := Vector3(-2.5, 0.05, -1.0)

	print("-- dragging the jerry can while looking down")
	for pitch in [-1.0, -1.5]:
		pl.global_position = garage
		pl.velocity = Vector3.ZERO
		pl.pitch = pitch
		pl.head.rotation.x = pitch
		gas.global_position = garage + Vector3(0, 0.6, 0.9)
		gas.linear_velocity = Vector3.ZERO
		for i in 20:
			await physics_frame
		pl.lmb_down = true
		pl.start_drag(gas)
		pl.drag_dist = 2.5
		var lo := 99.0
		for i in 120:
			await physics_frame
			lo = minf(lo, gas.global_position.y)
		pl.lmb_down = false
		for i in 90:
			await physics_frame
		check(lo > 0.15 and gas.global_position.y > 0.15, "garage, pitch %.1f: can stays above the floor (lowest %.2f, rest %.2f)" % [pitch, lo, gas.global_position.y])

	print("-- carrying it while looking down")
	pl.global_position = garage
	pl.velocity = Vector3.ZERO
	pl.pitch = -1.3
	pl.head.rotation.x = -1.3
	gas.global_position = garage + Vector3(0, 0.4, 0.8)
	gas.linear_velocity = Vector3.ZERO
	for i in 20:
		await physics_frame
	pl.pickup(gas)
	for i in 20:
		await physics_frame
	var held_y := gas.global_position.y
	pl.drop()
	for i in 120:
		await physics_frame
	check(held_y > 0.2 and gas.global_position.y > 0.15, "held can stays out of the floor (held %.2f, rest %.2f)" % [held_y, gas.global_position.y])

	print("-- dropping a weapon facing a wall")
	var hammer: Part = get_nodes_in_group("parts").filter(func(p): return p.part_id == "sledgehammer")[0]
	pl.arsenal.add_weapon(hammer)
	await physics_frame
	check(pl.arsenal.equipped(), "sledgehammer equipped")
	check(pl.arsenal.status().find("[G] drop") >= 0, "HUD names the drop key")
	pl.global_position = Vector3(-6.4, 0.05, 0.6)
	pl.velocity = Vector3.ZERO
	pl.yaw = PI / 2.0
	pl.rotation.y = pl.yaw
	pl.pitch = 0.0
	pl.head.rotation.x = 0.0
	for i in 10:
		await physics_frame
	var dropped := pl.arsenal.drop_current()
	for i in 120:
		await physics_frame
	check(not pl.arsenal.equipped(), "weapon left the hands")
	check(is_instance_valid(dropped) and dropped.global_position.x > -6.95 and dropped.global_position.y > -0.1,
		"dropped hammer lands inside the garage, not in the wall (%s)" % (dropped.global_position if is_instance_valid(dropped) else "gone"))

	print("-- safety net under the ground")
	gas.global_position = Vector3(-2.5, -20.0, -1.0)
	gas.linear_velocity = Vector3.ZERO
	for i in 60:
		await physics_frame
	check(gas.global_position.y > -1.0, "a part that slipped under the ground comes back on top (y %.2f)" % gas.global_position.y)
	var basement: Part = get_nodes_in_group("parts").filter(func(p): return p.part_id == "paint_can")[0]
	var by := basement.global_position.y
	for i in 60:
		await physics_frame
	check(absf(basement.global_position.y - by) < 0.2, "basement items are left where they are (%.2f)" % basement.global_position.y)

	print("-- crawl-space entrance")
	pl.global_position = Vector3(-0.5, 2.45, -2.6)
	pl.velocity = Vector3.ZERO
	pl.yaw = -PI / 2.0
	pl.rotation.y = pl.yaw
	for i in 10:
		await physics_frame
	check(pl.is_on_floor() and pl.global_position.y > 2.3, "player stands on the top shelf (y %.2f)" % pl.global_position.y)
	Input.action_press("move_forward")
	for i in 90:
		await physics_frame
	Input.action_release("move_forward")
	for i in 10:
		await physics_frame
	check(pl.global_position.x > 1.0 and pl.global_position.y > 2.3, "player walks from the shelf into the crawl space (%s)" % pl.global_position)


	print("-- Fiat doors, hood and floor")
	var car: Vehicle = main.vehicle
	var body_tris := 0
	for mi in car.model.find_children("Body*", "MeshInstance3D", true, false):
		var m: Mesh = (mi as MeshInstance3D).mesh
		for si in m.get_surface_count():
			var arr := m.surface_get_arrays(si)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
			for t in range(0, idx.size(), 3):
				if (v[idx[t + 1]] - v[idx[t]]).cross(v[idx[t + 2]] - v[idx[t]]).length() > 1e-9:
					body_tris += 1
	check(body_tris > 20000 and body_tris < 30000, "body shell has the doors and hood cut out (%d live triangles, was 34459)" % body_tris)
	var under := car.model.find_children("*", "MeshInstance3D", true, false).filter(
		func(n): return (n as MeshInstance3D).mesh.get_surface_count() > 0 and String((n as MeshInstance3D).mesh.surface_get_material(0).resource_name).begins_with("Fiat_Underbody"))
	check(under.size() > 0, "floor pan and wheel wells are part of the car")
	for s in ["door_L", "door_R", "hood"]:
		if car.parts.has(s):
			car.unmount(s)
	await physics_frame
	check(car.mount("hood", "hood_fiat") and car.door_for_slot("hood") != null, "hood mounts as a hinged lid")
	var hood := car.door_for_slot("hood")
	var front := func() -> float:
		var aabb := AABB()
		var first := true
		for mi in hood.find_children("*", "MeshInstance3D", true, false):
			var b: AABB = (mi as MeshInstance3D).global_transform * (mi as MeshInstance3D).get_aabb()
			aabb = b if first else aabb.merge(b)
			first = false
		return aabb.end.y
	var shut_top: float = front.call()
	hood.set_open(1.0)
	var open_top: float = front.call()
	check(open_top > shut_top + 0.35, "opening the hood lifts its front edge (%.2f -> %.2f)" % [shut_top, open_top])
	hood.set_open(0.0)
	check(car.mount("door_L", "door_fiat") and car.mount("door_R", "door_fiat"), "both doors mount")
	var dl := car.door_for_slot("door_L")
	var dr2 := car.door_for_slot("door_R")
	check(dl.position.x < -0.5 and dr2.position.x > 0.5 and absf(dl.position.x + dr2.position.x) < 0.01, "doors hang on opposite sides, mirrored (%.2f, %.2f)" % [dl.position.x, dr2.position.x])
	var cx := func(d: Node3D) -> float:
		var sum := 0.0
		var n := 0
		for mi in d.find_children("*", "MeshInstance3D", true, false):
			sum += car.to_local(((mi as MeshInstance3D).global_transform * (mi as MeshInstance3D).get_aabb()).get_center()).x
			n += 1
		return sum / maxf(n, 1)
	var l0: float = cx.call(dl)
	var r0: float = cx.call(dr2)
	dl.set_open(1.0)
	dr2.set_open(1.0)
	var l1: float = cx.call(dl)
	var r1: float = cx.call(dr2)
	check(l1 < l0 - 0.2 and r1 > r0 + 0.2, "both doors swing outwards (left %.2f -> %.2f, right %.2f -> %.2f)" % [l0, l1, r0, r1])
	dl.set_open(0.0)
	dr2.set_open(0.0)

	print("-- sounds")
	var sfx: Node = root.get_node("Sfx")
	check(sfx.streams.size() >= 40, "sound effects loaded (%d)" % sfx.streams.size())
	check(sfx.variants.has("step_grass") and sfx.variants["step_grass"].size() == 4, "footstep variants found")
	sfx.played.clear()
	pl.global_position = Vector3(0, 0.1, 8)
	pl.velocity = Vector3.ZERO
	pl.yaw = PI                 # away from the house, over open ground
	pl.rotation.y = PI
	for i in 10:
		await physics_frame
	Input.action_press("move_forward")
	for i in 90:
		await physics_frame
	Input.action_release("move_forward")
	check(int(sfx.played.get("step_grass", 0)) + int(sfx.played.get("step_wood", 0)) >= 3, "walking makes footsteps (%s, at %s)" % [str(sfx.played), pl.global_position])
	sfx.played.clear()
	pl.global_position = Vector3(2.0, 2.45, -2.6)     # crawl space under the roof
	pl.velocity = Vector3.ZERO
	pl.yaw = -PI / 2.0
	pl.rotation.y = pl.yaw
	for i in 10:
		await physics_frame
	Input.action_press("move_forward")
	for i in 45:
		await physics_frame
	Input.action_release("move_forward")
	check(int(sfx.played.get("step_wood", 0)) >= 1 and int(sfx.played.get("step_grass", 0)) == 0, "steps indoors knock on the floor (%s)" % str(sfx.played))
	var glock := Part.create("glock17")
	main.add_child(glock)
	glock.global_position = pl.global_position + Vector3(0, 0.5, 0)
	await physics_frame
	pl.arsenal.add_weapon(glock)
	await physics_frame
	pl.arsenal.select(pl.arsenal.guns.size() - 1)
	await physics_frame
	pl.arsenal.cd = 0.0
	var before := int(sfx.played.get("shot_pistol", 0))
	pl.arsenal.fire()
	check(int(sfx.played.get("shot_pistol", 0)) == before + 1, "a pistol shot is heard")
	var z: Zombie = get_nodes_in_group("zombies")[0] if get_nodes_in_group("zombies").size() > 0 else null
	if z != null:
		z.target = pl
		z._claw()
		check(int(sfx.played.get("zombie_attack", 0)) >= 1, "a zombie attack is heard, and hurts (%s)" % str(sfx.played.get("player_hurt", 0)))
	if not car.parts.has("engine"):
		var eid := "eng_fiat650"
		car.mount("engine", eid)
	car.engine_on = false
	var msg := car.toggle_engine()
	check(int(sfx.played.get("engine_start", 0)) + int(sfx.played.get("engine_crank_fail", 0)) + int(sfx.played.get("battery_click", 0)) == 1, "turning the key is heard (%s)" % msg)
	car.set_physics_process(false)     # the test car has no fuel or gearbox and would stall at once
	car.engine_on = true
	car._engine_quiet = 0.0
	car.rpm = 800.0
	car._update_engine_sound(0.016)
	check(car.engine_snd != null and car.engine_snd.playing, "running engine hums")
	var p_idle: float = car.engine_snd.pitch_scale if car.engine_snd != null else 0.0
	car.rpm = 4000.0
	car._update_engine_sound(0.016)
	check(car.engine_snd != null and car.engine_snd.pitch_scale > p_idle + 1.0, "engine pitch follows rpm (%.2f -> %.2f)" % [p_idle, car.engine_snd.pitch_scale if car.engine_snd else 0.0])
	check(car.engine_snd != null and (car.engine_snd.stream as AudioStreamWAV).loop_mode == AudioStreamWAV.LOOP_FORWARD, "engine sound loops")
	car.engine_on = false
	car._update_engine_sound(0.016)
	car.set_physics_process(true)
	check(car.engine_snd != null and not car.engine_snd.playing, "engine sound stops with the engine")
	var dl2 := car.door_for_slot("door_L")
	dl2.add_open(0.3)
	dl2.add_open(-0.5)
	check(int(sfx.played.get("car_door_shut", 0)) >= 1, "shutting a car door is heard")
	var crate := gas
	crate.global_position = Vector3(3, 3, 9)
	crate.linear_velocity = Vector3(0, -6, 0)
	var th := 0
	for i in 60:
		await physics_frame
	for k in sfx.played:
		if String(k).begins_with("thud_"):
			th += int(sfx.played[k])
	check(th >= 1, "a dropped jerry can thuds on landing")

	print("DONE fails=%d" % fails)
	quit(1 if fails > 0 else 0)
