extends SceneTree
## End-to-end acceptance walk-through on the real Main scene (starter house + streamed world):
## assemble the Fiat from the garage parts, fuel it, start it, weld cargo on, drive the road for a few hundred
## metres, check buildings stream in and the score counts, then save, wreck the state and load it back.
##   godot --headless --path ForrestGame --fixed-fps 60 -s tests/test_acceptance.gd
var passes := 0
var fails := 0

func check(c: bool, msg: String) -> void:
	if c:
		passes += 1
		print("  ok   ", msg)
	else:
		fails += 1
		printerr("  FAIL ", msg)

func _initialize() -> void:
	await _run()
	Input.action_release("accelerate")
	print("== %d passed, %d failed" % [passes, fails])
	quit(1 if fails > 0 else 0)

func _parts(id: String) -> Array:
	return get_nodes_in_group("parts").filter(func(p): return p.part_id == id and not p.is_queued_for_deletion())

func _run() -> void:
	var main: Node = (load("res://scenes/Main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	for i in 150:
		await physics_frame
	var car: Vehicle = main.vehicle
	var pl: Player = main.player
	var world: World = main.world
	check(car != null and pl != null and world != null, "game boots: starter house, player and streamed world exist")
	check(pl.global_position.distance_to(main.house.spawn_point) < 3.0, "player wakes up in the starter house")
	check(car.parts.is_empty(), "the Fiat starts disassembled")

	# -- assemble from the real garage parts
	var plan := {"engine": "eng_fiat650", "gearbox": "gb_fiat4", "radiator": "rad_low", "battery": "bat_small", "tank": "tank_fiat",
		"seat_driver": "seat_front", "wheel_FL": "tyre_fiat", "wheel_FR": "tyre_fiat", "wheel_RL": "tyre_fiat", "wheel_RR": "tyre_fiat"}
	var used := {}
	var mounted := 0
	for slot in plan:
		var cand := _parts(plan[slot]).filter(func(p): return not used.has(p))
		if cand.is_empty():
			continue
		var part: Part = cand[0]
		used[part] = true
		if car.mount(slot, part.part_id, part.get_state()):
			mounted += 1
			part.queue_free()
	check(mounted == plan.size(), "all %d required parts found in the house and mounted (%d)" % [plan.size(), mounted])
	check(car.start_issue() != "", "an empty Fiat refuses to start: '%s'" % car.start_issue())
	var gas: Part = _parts("gascan")[0]
	var oil: Part = _parts("oilcan")[0]
	FluidPort.transfer(FluidPort.of_part(gas), FluidPort.of_vehicle(car, "tank"), 99.0)
	FluidPort.transfer(FluidPort.of_part(oil), FluidPort.of_vehicle(car, "engine"), 99.0)
	car.set_slot_fluid("radiator", "water", 3.0)       # the sink -> container -> radiator chain is covered by run_tests
	check(car.start_issue() == "", "fuelled, oiled and watered: ready to start ('%s')" % car.start_issue())
	check(car.toggle_engine() == "Engine started" and car.engine_on, "R starts the engine")

	# -- cargo: weld a crate and see the mass change
	var m0 := car.mass
	var crate := Part.create("cargo_crate")
	main.add_child(crate)
	crate.global_position = car.to_global(Vector3(0.4, 0.9, 0.9))
	await physics_frame
	var welded_ok := car.weld(crate)
	await physics_frame
	check(welded_ok and car.mass > m0 + 20.0, "welded cargo adds to the live mass (%.0f -> %.0f kg)" % [m0, car.mass])

	# -- get in and drive out of the garage, then follow the road
	pl.enter_vehicle(car)
	check(pl.seated == car, "player sits in the car")
	car.handbrake = false
	car.control_from_input = false       # scripted driver: throttle/steer_input are set directly below
	var start_z := car.global_position.z
	var best_z := start_z
	var t := 0.0
	var steps := 0
	var stuck_t := 0.0
	var reverse_t := 0.0
	var reverses := 0
	var max_b := 0
	while t < 150.0 and car.global_position.z - start_z < 450.0:
		steps += 1
		t += 1.0 / 60.0
		var cz := car.global_position.z
		if cz < 30.0:
			car.steer_input = clampf(0.0, -1.0, 1.0)        # straight out of the garage across the yard
		else:
			var target := Vector3(WorldGen.road_x(cz + 14.0), 0.0, cz + 14.0)
			var lp := car.to_local(target)
			car.steer_input = clampf(-lp.x / maxf(-lp.z, 1.0) * 2.5, -1.0, 1.0)   # steer_input: left positive
		car.throttle = 1.0
		if steps % 60 == 0:
			max_b = maxi(max_b, world.find_children("B_*", "Node3D", true, false).size())
		# trees and rocks are in the way sometimes: a stuck driver backs up with the wheel the other way
		if t > 3.0 and car.linear_velocity.length() < 0.4 and reverse_t <= 0.0:
			stuck_t += 1.0 / 60.0
			if stuck_t > 1.2:
				reverse_t = 1.6
				stuck_t = 0.0
				reverses += 1
		else:
			stuck_t = 0.0
		if reverse_t > 0.0:
			reverse_t -= 1.0 / 60.0
			car.throttle = -1.0
			car.steer_input = -car.steer_input
		if steps % 300 == 0:
			print("  trace t=%.0f pos=%s v=%.1f m/s steer=%.2f rpm=%.0f" % [t, car.global_position.snapped(Vector3(0.1, 0.1, 0.1)), car.linear_velocity.length(), car.steer_input, car.rpm if "rpm" in car else 0.0])
		await physics_frame
		best_z = maxf(best_z, car.global_position.z)
	print("  info backed out of obstacles %d times" % reverses)
	var drove := car.global_position.z - start_z
	check(drove > 300.0, "drove %.0f m along the road in %.0f s of simulation" % [drove, t])
	check(car.global_position.y > -5.0, "the car is still on the world (y %.1f)" % car.global_position.y)
	check(world.distance > 200.0, "the distance score counts the trip (%.0f m)" % world.distance)
	var buildings := max_b
	check(buildings >= 1, "buildings streamed in beside the road during the drive (max %d at once; the gas station is 190 m out)" % buildings)
	var live := get_nodes_in_group("zombies").size()
	check(world.chunks.size() > 8, "terrain chunks are streaming (%d live)" % world.chunks.size())
	print("  info buildings alive: %d, zombies alive: %d" % [buildings, live])
	car.throttle = 0.0
	car.steer_input = 0.0

	# -- save, move on, load
	var path := "user://acceptance_save.json"
	var here := car.global_position
	var dist := world.distance
	check(Save.save_game(pl, world, path), "F5 writes the save file")
	car.global_position = here + Vector3(0, 0, 200.0)
	await physics_frame
	var msg := Save.apply(Save.read(path), pl, world)
	await physics_frame
	await physics_frame
	check(msg == "", "F9 loads it back ('%s')" % msg)
	var back: Vehicle = null
	for v in get_nodes_in_group("vehicles"):
		if v.name == car.name:
			back = v
	check(back != null and back.global_position.distance_to(here) < 3.0, "the car is back where it was saved")
	check(back != null and back.parts.size() == plan.size() and back.welded_mass() > 20.0, "its parts and welded cargo came back")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
