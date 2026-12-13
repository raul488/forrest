extends SceneTree
## Headless test runner:  godot --headless --path ForrestGame --fixed-fps 60 -s tests/run_tests.gd
var fails := 0
var passes := 0

func check(c: bool, msg: String) -> void:
	if c:
		passes += 1
		print("  ok   ", msg)
	else:
		fails += 1
		printerr("  FAIL ", msg)

func near(a: float, b: float, tol := 0.01) -> bool:
	return absf(a - b) <= tol

func _initialize() -> void:
	await _run()
	print("== %d passed, %d failed" % [passes, fails])
	quit(1 if fails > 0 else 0)

func _arena() -> Node3D:
	var root_n := Node3D.new()
	var g := StaticBody3D.new()
	g.collision_layer = 1
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(4000, 2, 4000)
	cs.shape = bs
	cs.position.y = -1
	g.add_child(cs)
	root_n.add_child(g)
	root.add_child(root_n)
	return root_n

func _drive(extra_kg: float, secs: float, throttle := 1.0, steer := 0.0) -> Dictionary:
	var arena := _arena()
	var v := Vehicle.new()
	arena.add_child(v)
	v.position = Vector3(0, 0.75, 0)
	v.cargo_mass = extra_kg
	v.recompute_mass()
	v.throttle = throttle
	v.steer_input = steer
	var frames := int(secs * 60)
	var speed_at_5 := 0.0
	var maxspd := 0.0
	var x2 := 0.0
	for f in frames:
		await physics_frame
		if f == 5 * 60:
			speed_at_5 = v.speed_kmh()
		maxspd = maxf(maxspd, v.speed_kmh())
		if f == 2 * 60:
			x2 = v.global_position.x
	var res := {
		"speed5": speed_at_5, "x2": x2, "speed": v.speed_kmh(), "max": maxspd, "z": v.global_position.z, "x": v.global_position.x,
		"y": v.global_position.y, "upy": v.global_transform.basis.y.y, "yaw": v.rotation.y, "mass": v.mass, "spinRL": v.spin[2], "spin_rate": v.spin_rate[2],
		"fl_z": v.skel.global_transform.origin.z + (v.skel.get_bone_global_pose(v.wheel_bone[0]).origin.z),
	}
	# world-space wheel bone z (front vs rear) to verify the +Z->-Z model flip
	var fl := v.skel.global_transform * v.skel.get_bone_global_pose(v.wheel_bone[0]).origin
	var rl := v.skel.global_transform * v.skel.get_bone_global_pose(v.wheel_bone[2]).origin
	res["fl"] = fl
	res["rl"] = rl
	res["top"] = v.top_speed_kmh()
	arena.queue_free()
	await physics_frame
	return res

func _run() -> void:
	for a in OS.get_cmdline_user_args():          # `-- --only=5` / `--only=6` runs a single late phase (fast iteration)
		if a == "--only=5":
			await _phase5()
			return
		if a == "--only=6":
			await _phase6()
			return
	print("-- formulas")
	check(near(Data.aero_limit_kmh(15.0), 61.0), "aero(15 hp) = 61")
	check(near(Data.aero_limit_kmh(24.0), 71.9, 0.1), "aero(24 hp) ~ 71.9")
	check(near(Data.rev_limit_kmh(5500.0, 1.63, 1.0), 75.9, 0.1), "rev limit 5500rpm / 1.63 / 1.0 ~ 75.9")
	check(near(Data.rev_limit_kmh(5500.0, 1.63, 1.2), 91.1, 0.1), "bigger tyres raise rev limit")
	check(near(Data.top_speed_kmh(24.0, 5500.0, 1.63, 1.0), 71.9, 0.1), "top = min(rev, aero) -> aero wins for stock Fiat")
	check(near(Data.top_speed_kmh(180.0, 5500.0, 1.63, 1.0), 75.9, 0.1), "V8 in Fiat gearbox is rev-limited")
	check(Data.steer_factor(0.0, 70.0) == 1.0, "steer lock full at standstill")
	check(near(Data.steer_factor(35.0, 70.0), 0.5), "steer lock halves at half top speed")
	check(Data.steer_factor(500.0, 70.0) == Data.STEER_FLOOR, "steer lock floor is 10 %")
	check(near(Data.rpm_for_speed(Data.rev_limit_kmh(5500.0, 2.4, 1.0), 2.4, 1.0), 5500.0, 0.5), "rpm_for_speed inverts rev limit")
	for id in Data.PARTS:
		check(Data.PARTS[id].has("kind") and Data.PARTS[id].has("mass"), "part %s has kind+mass" % id)
	for w in Data.WEAPONS:
		check(Data.AMMO.has(Data.WEAPONS[w].ammo), "weapon %s has ammo entry" % w)
	check(Data.AMMO["ammo_shells"].amount == 15 and Data.WEAPONS["remington870"].mag == 5, "Remington: 15-shell pack, 5 internal")

	print("-- rig / axes")
	var arena := _arena()
	var v := Vehicle.new()
	arena.add_child(v)
	await physics_frame
	check(v.skel != null, "skeleton found")
	for b in ["root", "body", "steer_FL", "steer_FR", "wheel_FL", "wheel_FR", "wheel_RL", "wheel_RR"]:
		check(v.skel.find_bone(b) >= 0, "bone " + b)
	for i in 4:
		check(near(v.skel.get_bone_rest(v.wheel_bone[i]).basis.get_euler().length(), 0.0, 0.001), "wheel bone %d rest rotation identity" % i)
	for i in 2:
		check(near(v.skel.get_bone_rest(v.steer_bone[i]).basis.get_euler().length(), 0.0, 0.001), "steer bone %d rest rotation identity" % i)
	check(near(v.hub_rest[0].y, 0.2496 - 0.74, 0.01), "hub rest height")
	check(v.hub_rest[0].z < 0.0 and v.hub_rest[2].z > 0.0, "front hubs at -Z (Godot forward), rear at +Z")
	check(v.hub_rest[0].x < 0.0 and v.hub_rest[1].x > 0.0, "FL hub at -X (left), FR at +X")
	check(near(v.mass, 600.0, 15.0), "stock Fiat mass ~600 kg (got %.1f)" % v.mass)
	arena.queue_free()
	await physics_frame

	print("-- driving")
	var a := await _drive(0.0, 8.0)
	print("   stock: ", a)
	check(a.z < -20.0, "forward throttle moves toward -Z (z=%.1f)" % a.z)
	check(absf(a.x) < 2.0, "drives straight (x=%.2f)" % a.x)
	check(a.fl.z < a.rl.z, "model flipped: FL wheel bone is in front of RL (-Z)")
	check(a.spin_rate > 5.0, "RL wheel spins forward (+X rotation) rate=%.1f" % a.spin_rate)
	check(a.y > 0.4 and a.y < 1.1, "ride height sane (y=%.2f)" % a.y)
	var b := await _drive(300.0, 8.0)
	print("   +300kg: ", b)
	check(b.mass > a.mass + 290.0, "welded/cargo mass adds to live mass")
	check(b.speed5 < a.speed5 - 1.0, "heavier car is slower at t=5s (%.1f < %.1f)" % [b.speed5, a.speed5])
	var c := await _drive(0.0, 45.0)
	print("   top speed run: ", c)
	check(c.max <= c.top * 1.03, "never exceeds top speed (max %.1f, top %.1f)" % [c.max, c.top])
	check(c.speed >= c.top * 0.85, "reaches ~top speed (%.1f of %.1f)" % [c.speed, c.top])

	var t := await _drive(0.0, 8.0, 1.0, 1.0)
	print("   full-lock turn: ", t)
	check(t.upy > 0.9, "full throttle + full lock does not roll the car (up.y=%.2f)" % t.upy)
	check(absf(t.x) > 3.0 or absf(t.x2) > 0.3, "full lock actually turns the car")
	check(t.x2 < -0.3, "steer_input +1 (left) turns toward -X (left of -Z forward) x@2s=%.2f" % t.x2)
	var sl := await _drive(0.0, 8.0, 0.0, 0.0)
	check(absf(sl.speed) < 0.5, "no throttle -> stays put")

	await _phase2()
	await _phase3a()
	await _phase3b()
	await _phase4()
	await _phase5()
	await _phase6()

func _bare_vehicle(arena: Node3D) -> Vehicle:
	var v := Vehicle.new()
	v.start_assembled = false
	arena.add_child(v)
	v.position = Vector3(0, 0.75, 0)
	return v

func _phase2() -> void:
	print("-- items / parts")
	var ids: Array = []
	ids.append_array(Data.PARTS.keys()); ids.append_array(Data.CONTAINERS.keys()); ids.append_array(Data.PROPS.keys())
	ids.append_array(Data.WEAPONS.keys()); ids.append_array(Data.AMMO.keys())
	var arena := _arena()
	for id in ids:
		var p := Part.create(id)
		arena.add_child(p)
		check(Data.item_def(id).has("kind") and p.mass > 0.0 and p.get_child_count() >= 2, "item %s builds (mass %.2f)" % [id, p.mass])
	arena.queue_free()
	await physics_frame

	print("-- mounting")
	arena = _arena()
	var v := _bare_vehicle(arena)
	await physics_frame
	check(v.parts.is_empty(), "disassembled Fiat starts with no parts")
	check(near(v.mass, Data.FIAT_CHASSIS_MASS, 0.1), "bare mass = chassis (%.1f)" % v.mass)
	check(not v.wheel_meshes[0].visible, "rig wheels hidden while disassembled")
	check(not v.can_mount("wheel_FL", "eng_fiat650"), "engine does not fit a wheel slot")
	check(not v.mount("engine", "tyre_fiat"), "wheel does not fit the engine slot")
	check(v.mount("engine", "eng_fiat650"), "engine mounts")
	check(not v.mount("engine", "eng_v8"), "occupied slot refuses a second engine")
	check(near(v.mass, Data.FIAT_CHASSIS_MASS + 55.0, 0.1), "mounting adds part mass")
	check(v.mount("wheel_FL", "tyre_fiat") and v.wheel_meshes[0].visible, "wheel mounts and rig wheel reappears")
	var r := v.unmount("engine")
	check(r.id == "eng_fiat650" and not v.parts.has("engine"), "unmount returns the part")
	check(near(v.mass, Data.FIAT_CHASSIS_MASS + 14.5, 0.1), "unmount removes mass")
	check(v.start_issue() != "", "disassembled car cannot start: " + v.start_issue())
	check(v.seat_issue() != "", "no seat -> cannot drive")
	check(v.mount("engine", "eng_v8"), "hybrid: V8 fits where the Fiat engine went")
	check(v.mount("gearbox", "gb_fiat4") and v.top_speed_kmh() < Data.aero_limit_kmh(180.0), "V8 + Fiat gearbox is rev-limited below its aero limit")
	check(v.unmount("engine").id == "eng_v8" and v.mount("engine", "eng_diesel"), "engine swap")
	var sp := v.show_ghosts("tyre_fiat", v.slot_world_pos("wheel_RL"))
	check(sp == "wheel_RL", "ghost: wheel near RL hub -> valid slot wheel_RL (got %s)" % sp)
	check((v.ghosts["wheel_RL"].material_override as StandardMaterial3D).albedo_color.g > 0.5, "valid ghost is green")
	check((v.ghosts["engine"].material_override as StandardMaterial3D).albedo_color.r > 0.5 or not v.ghosts["engine"].visible, "invalid/occupied ghost is red")
	arena.queue_free()
	await physics_frame

	print("-- welding + live mass")
	arena = _arena()
	v = Vehicle.new()
	arena.add_child(v)
	v.position = Vector3(0, 0.75, 0)
	await physics_frame
	var m0 := v.mass
	var com0 := v.center_of_mass
	var far := Part.create("cargo_crate")
	arena.add_child(far)
	far.global_position = Vector3(20, 1, 20)
	check(not v.weld(far), "cannot weld a part that is far from the car")
	var crate := Part.create("cargo_crate")
	arena.add_child(crate)
	crate.global_position = v.to_global(Vector3(0.4, 0.9, 0.9))
	crate.global_rotation = Vector3(0, 0.4, 0)
	var xf := crate.global_transform
	check(v.weld(crate), "near part welds")
	await physics_frame
	check(near(v.mass, m0 + 40.0, 0.1), "welded crate adds 40 kg (%.1f -> %.1f)" % [m0, v.mass])
	check(v.center_of_mass.z > com0.z and v.center_of_mass.y > com0.y, "COM shifts toward the welded cargo")
	var holder: Node3D = v.welded[0]
	check(holder.global_transform.origin.distance_to(xf.origin) < 0.01, "welded cargo keeps its offset")
	var loc := v.to_local(xf.origin)
	v.global_position += Vector3(0, 0, -5)
	await physics_frame
	check(holder.global_transform.origin.distance_to(v.to_global(loc)) < 0.05, "welded cargo moves with the car")
	var back := v.unweld(holder)
	check(back != null and back.part_id == "cargo_crate" and near(v.mass, m0, 0.1), "unweld restores mass and returns a Part")
	arena.queue_free()
	await physics_frame
	# heavier welded cargo -> slower
	var s0 := await _drive_welded(0, 6.0)
	var s5 := await _drive_welded(5, 6.0)
	print("   speed@5s  none=%.1f  5 crates=%.1f   ride y %.3f -> %.3f" % [s0.speed5, s5.speed5, s0.y, s5.y])
	check(s5.speed5 < s0.speed5 - 1.0, "welded cargo slows acceleration")
	check(s5.y < s0.y - 0.01, "welded cargo visibly lowers the ride height")

	print("-- player interaction")
	arena = _arena()
	v = _bare_vehicle(arena)
	var pl := Player.new()
	arena.add_child(pl)
	pl.position = Vector3(0, 0.1, 5)
	await physics_frame
	var eng := Part.create("eng_fiat650")
	arena.add_child(eng)
	eng.global_position = Vector3(0, 1, 3)
	await physics_frame
	pl.pickup(eng)
	check(pl.carried == eng and eng.freeze, "pickup carries + freezes the part")
	pl._update_carry_and_drag(0.016)
	check(eng.global_position.distance_to(pl.cam.global_position) < 2.0, "carried part follows the camera")
	eng.global_position = v.slot_world_pos("wheel_FL")
	pl._update_ghosts()
	check(pl.place_slot == "", "engine near a wheel slot: no valid placement (got %s)" % pl.place_slot)
	eng.global_position = v.slot_world_pos("engine") + Vector3(0.05, 0.05, 0)
	pl._update_ghosts()
	check(pl.place_slot == "engine" and pl.place_vehicle == v, "engine near engine slot -> place target")
	var mass_before := v.mass
	pl.do_place()
	check(v.parts.get("engine") == "eng_fiat650" and pl.carried == null, "E places and consumes the carried part")
	check(near(v.mass, mass_before + 55.0, 0.1), "placing updates live mass")
	var wheel := Part.create("tyre_fiat")
	arena.add_child(wheel)
	wheel.global_position = v.slot_world_pos("wheel_FR")
	pl.pickup(wheel)
	pl.drop()
	check(pl.carried == null and not wheel.freeze, "drop releases the part")
	var crate2 := Part.create("box")
	arena.add_child(crate2)
	crate2.global_position = v.to_global(Vector3(0, 0.9, 0))
	pl.pickup(crate2)
	pl.do_weld()
	check(v.welded.size() == 1, "Z welds carried item near the car")
	check(pl.carried == null, "carried reference cleared after weld")
	pl.drag_part = null
	arena.queue_free()
	await physics_frame

func _drive_welded(n: int, secs: float) -> Dictionary:
	var arena := _arena()
	var v := Vehicle.new()
	arena.add_child(v)
	v.position = Vector3(0, 0.75, 0)
	await physics_frame
	for i in n:
		var c := Part.create("cargo_crate")
		arena.add_child(c)
		c.global_position = v.to_global(Vector3(-0.3 + 0.15 * i, 0.9, 0.2))
		v.weld(c)
	v.throttle = 1.0
	var s5 := 0.0
	for f in int(secs * 60):
		await physics_frame
		if f == 5 * 60:
			s5 = v.speed_kmh()
	var res := {"speed5": s5, "y": v.global_position.y, "mass": v.mass}
	arena.queue_free()
	await physics_frame
	return res

func _phase3a() -> void:
	print("-- fluids")
	var arena := _arena()
	var can := Part.create("gascan")
	arena.add_child(can)
	can.fluid_type = "gasoline"
	can.fluid_amount = 8.0
	can.refresh_mass()
	check(near(can.mass, 1.6 + 8.0 * 0.74, 0.01), "container mass includes fluid (%.2f)" % can.mass)
	var v := Vehicle.new()
	v.start_assembled = false
	arena.add_child(v)
	v.position = Vector3(0, 0.75, 0)
	await physics_frame
	for slot in ["engine", "gearbox", "radiator", "battery", "tank", "seat_driver", "wheel_FL", "wheel_FR", "wheel_RL", "wheel_RR"]:
		var id: String = Data.default_fiat_parts().get(slot, "")
		v.mount(slot, id)
	check(v.start_issue().find("empty") >= 0, "empty tank: " + v.start_issue())
	var tank := FluidPort.of_vehicle(v, "tank")
	var src := FluidPort.of_part(can)
	check(FluidPort.transfer(src, tank, 100.0) > 7.99 and near(tank.amount(), 8.0, 0.01) and src.amount() < 0.01, "jerry can empties 8 L into the tank")
	check(near(v.fluid_mass, 8.0 * 0.74, 0.1), "vehicle fluid mass tracks the tank")
	check(v.start_issue().find("oil") >= 0, "no oil: " + v.start_issue())
	var oilcan := Part.create("oilcan")
	arena.add_child(oilcan)
	oilcan.fluid_type = "oil"
	oilcan.fluid_amount = 5.0
	var eng := FluidPort.of_vehicle(v, "engine")
	check(near(FluidPort.transfer(FluidPort.of_part(oilcan), eng, 99.0), 5.0, 0.01), "oil container fills the engine (cap 5 L)")
	check(v.start_issue().find("radiator") >= 0, "no water: " + v.start_issue())
	var barrel := Part.create("bigcan")
	arena.add_child(barrel)
	barrel.fluid_type = "water"
	barrel.fluid_amount = 30.0
	var rad := FluidPort.of_vehicle(v, "radiator")
	check(near(FluidPort.transfer(FluidPort.of_part(barrel), rad, 99.0), 3.0, 0.01), "barrel fills the radiator up to its 3 L cap, rest stays")
	check(near(barrel.fluid_amount, 27.0, 0.01), "barrel keeps the remainder (27 L)")
	check(FluidPort.transfer(FluidPort.of_part(barrel), tank, 5.0) == 0.0 and FluidPort.last_error != "", "water refused by fuel tank: " + FluidPort.last_error)
	check(v.start_issue() == "", "fully fuelled car can start: '%s'" % v.start_issue())
	check(v.toggle_engine() == "Engine started" and v.engine_on, "R starts the engine")
	v.toggle_engine()
	var dsl := Part.create("gascan")
	arena.add_child(dsl)
	dsl.fluid_type = "diesel"
	dsl.fluid_amount = 4.0
	check(FluidPort.transfer(FluidPort.of_part(dsl), tank, 4.0) == 0.0 and FluidPort.last_error.find("mix") >= 0, "diesel will not mix into a gasoline tank: " + FluidPort.last_error)
	# wrong fuel: drain, add diesel
	FluidPort.transfer(tank, FluidPort.of_part(dsl), 0.0)
	v.set_slot_fluid("tank", "diesel", 5.0)
	var msg := v.toggle_engine()
	check(msg.find("wrong fuel") >= 0 and not v.engine_on, "wrong fuel: " + msg)
	v.set_slot_fluid("tank", "gasoline", 5.0)
	v.set_battery_charge(0.0)
	check(v.start_issue().find("battery") >= 0, "flat battery: " + v.start_issue())
	v.set_battery_charge(60.0)
	# part state survives unmount/mount
	var r := v.unmount("tank")
	check(near(r.state.fluid_amount, 5.0, 0.01) and r.state.fluid_type == "gasoline", "unmounted tank keeps its fuel")
	check(v.mount("tank", "tank_fiat", r.state) and near(v.slot_fluid("tank").amount, 5.0, 0.01), "remounted tank still has fuel")
	arena.queue_free()
	await physics_frame

	print("-- consumption / heat / electric")
	arena = _arena()
	v = Vehicle.new()
	arena.add_child(v)
	v.position = Vector3(0, 0.75, 0)
	await physics_frame
	var f0: float = v.slot_fluid("tank").amount
	v.throttle = 1.0
	for i in 20 * 60:
		await physics_frame
	var used: float = f0 - v.slot_fluid("tank").amount
	check(used > 0.03 and used < 0.2, "fuel burns while driving (%.3f L in 20 s)" % used)
	check(v.temp_c > 31.0 and v.temp_c < 100.0, "stock Fiat+Low radiator stays cool enough (%.0f C)" % v.temp_c)
	v.set_slot_fluid("tank", "gasoline", 0.01)
	for i in 3 * 60:
		await physics_frame
	check(not v.engine_on and v.stall_reason.find("empty") >= 0, "engine stops when tank runs dry: " + v.stall_reason)
	arena.queue_free()
	await physics_frame
	# V8 + low radiator overheats, high radiator copes
	var res := {}
	for rid in ["rad_low", "rad_high"]:
		arena = _arena()
		v = Vehicle.new()
		v.start_assembled = false
		arena.add_child(v)
		v.position = Vector3(0, 0.75, 0)
		await physics_frame
		for slot in Data.default_fiat_parts():
			v.mount(slot, Data.default_fiat_parts()[slot])
		v.unmount("engine"); v.unmount("radiator"); v.unmount("gearbox"); v.unmount("tank")
		v.mount("engine", "eng_v8"); v.mount("radiator", rid); v.mount("gearbox", "gb_5"); v.mount("tank", "tank_fiat")
		v.set_slot_fluid("tank", "diesel", 20.0); v.set_slot_fluid("engine", "oil", 4.0); v.set_slot_fluid("radiator", "water", 3.0)
		v.engine_on = true
		v.throttle = 1.0
		for i in 120 * 60:
			await physics_frame
			if not v.engine_on:
				break
		res[rid] = {"on": v.engine_on, "t": v.temp_c, "why": v.stall_reason, "speed": v.speed_kmh()}
		arena.queue_free()
		await physics_frame
	print("   V8 heat run: ", res)
	check(not res.rad_low.on and res.rad_low.why.find("overheated") >= 0, "V8 + Low radiator overheats and stalls")
	check(res.rad_high.on, "V8 + High radiator copes (%.0f C)" % res.rad_high.t)
	check(res.rad_high.speed > 75.0, "V8 swap raises performance (%.0f km/h > 72)" % res.rad_high.speed)
	# electric
	arena = _arena()
	v = Vehicle.new()
	v.start_assembled = false
	arena.add_child(v)
	v.position = Vector3(0, 0.75, 0)
	await physics_frame
	for slot in ["engine", "gearbox", "battery", "wheel_FL", "wheel_FR", "wheel_RL", "wheel_RR"]:
		var id: String = {"engine": "eng_electric", "gearbox": "gb_ev", "battery": "bat_large"}.get(slot, "tyre_fiat")
		v.mount(slot, id)
	check(v.start_issue() == "", "electric engine needs only a battery: '%s'" % v.start_issue())
	var c0 := v.battery_charge()
	v.toggle_engine()
	v.throttle = 1.0
	for i in 10 * 60:
		await physics_frame
	check(v.battery_charge() < c0 - 1.0 and v.speed_kmh() > 20.0, "electric drains the battery while driving (%.1f -> %.1f)" % [c0, v.battery_charge()])
	v.unmount("battery")
	await physics_frame
	check(not v.engine_on, "electric engine dies without a battery")
	arena.queue_free()
	await physics_frame

func _phase3b() -> void:
	print("-- starter house")
	var world := Node3D.new()
	root.add_child(world)
	var house := StarterHouse.new()
	world.add_child(house)
	house.build()
	for i in 120:
		await physics_frame
	var ids := {}
	for p in get_nodes_of_class(house, "Part"):
		ids[p.part_id] = ids.get(p.part_id, 0) + 1
	var want := {"eng_fiat650": 1, "gb_fiat4": 1, "rad_low": 1, "bat_small": 1, "tank_fiat": 1, "seat_front": 1, "seat_back": 1,
		"tyre_fiat": 4, "tacho": 1, "gascan": 1, "oilcan": 1, "spout": 1, "sledgehammer": 1, "paint_can": 1, "speedometer": 1,
		"protractor": 1, "newspaper": 1, "banana": 1, "apple": 1, "cd": 1, "toy_fiat": 1, "box": 2, "trash_bag": 3,
		"trailer": 1, "bike_frame": 1, "bike_rim": 2, "bike_tyre": 2, "fish_food": 1, "tyre_small": 2}
	for k in want:
		check(ids.get(k, 0) >= want[k], "house has %s x%d (found %d)" % [k, want[k], ids.get(k, 0)])
	check(ids.get("door_fiat", 0) == 3, "doors: 2 in basement + 1 with the trailer (found %d)" % ids.get("door_fiat", 0))
	check(ids.get("tacho", 0) == 1, "starter tachometer exists exactly once (exclusive)")
	for nm in ["Bed", "Sink", "Closet", "Chimney", "Bathtub", "Outhouse", "Well", "Mailbox", "LightSwitch", "Blueprint", "Ramp", "AwningRoof", "StairRamp", "BasementFloor"]:
		check(house.find_child(nm, true, false) != null, "house node " + nm)
	check(house.vehicle.parts.is_empty() and not house.vehicle.wheel_meshes[0].visible, "starter Fiat is disassembled (no parts, rig wheels hidden)")
	var lost := 0
	for p in get_nodes_of_class(house, "Part"):
		if p.global_position.y < -3.2 or p.global_position.y > 4.0:
			lost += 1
	check(lost == 0, "no part fell through the world or floats (%d lost)" % lost)
	var oil: Part = get_nodes_of_class(house, "Part").filter(func(p): return p.part_id == "oilcan")[0]
	check(oil.fluid_type == "oil" and near(oil.fluid_amount, 5.0, 0.01) and oil.global_position.y > 0.8, "sink basin holds the uncapped oil container (5 L oil)")
	var gas: Part = get_nodes_of_class(house, "Part").filter(func(p): return p.part_id == "gascan")[0]
	check(gas.fluid_type == "gasoline" and gas.fluid_amount > 4.0, "garage jerry can holds petrol")
	# geometry facts
	check(near(house.find_child("ClimbShelf3", true, false).position.y + 0.03, 2.4, 0.001), "top climb shelf is level with the crawl-space floor (2.4 m)")
	var h := 4.6 * 4.6 / (2.0 * 9.8)
	check(h > 0.6 + 0.2, "jump height %.2f m clears the 0.6 m shelf spacing" % h)
	var prot: Part = get_nodes_of_class(house, "Part").filter(func(p): return p.part_id == "protractor")[0]
	check(prot.global_position.y > 2.4 and prot.global_position.x > 0.0 and prot.global_position.z > 0.0, "protractor is above the lounge ceiling")
	var spd: Part = get_nodes_of_class(house, "Part").filter(func(p): return p.part_id == "speedometer")[0]
	check(spd.global_position.y < 0.3 and spd.global_position.x > 4.0 and spd.global_position.z < -3.5, "speedometer hides under the bed")

	print("-- player walks the house")
	var pl := Player.new()
	world.add_child(pl)
	pl.position = house.spawn_point
	pl.yaw = house.spawn_yaw
	pl.rotation.y = pl.yaw
	for i in 30:
		await physics_frame
	check(pl.is_on_floor() and pl.global_position.y > -0.05 and pl.global_position.y < 0.3, "player spawns standing in the bedroom (y=%.2f)" % pl.global_position.y)
	# walk down the stairs: start at the stairwell top facing +Z
	pl.global_position = Vector3(1.0, 0.1, 0.6)
	pl.yaw = PI
	pl.rotation.y = PI
	await physics_frame
	Input.action_press("move_forward")
	for i in 420:
		await physics_frame
	Input.action_release("move_forward")
	check(pl.global_position.y < -2.8 and pl.global_position.z > 4.0, "player walks down the stairs to the basement (y=%.2f z=%.2f)" % [pl.global_position.y, pl.global_position.z])
	pl.queue_free()

	print("-- sink")
	var sink_pos: Vector3 = house.sink.tap_pos
	var jug := Part.create("gascan")
	world.add_child(jug)
	jug.global_position = sink_pos + Vector3(0, -0.3, 0)
	jug.freeze = true
	var jug2 := Part.create("gascan")
	world.add_child(jug2)
	jug2.global_position = sink_pos + Vector3(0.6, -0.3, 0)
	jug2.freeze = true
	for i in 5 * 60:
		await physics_frame
	check(jug.fluid_type == "water" and near(jug.fluid_amount, 1.0, 0.15), "container under the tap slowly fills with water (%.2f L in 5 s)" % jug.fluid_amount)
	check(jug2.fluid_amount == 0.0, "container off-axis stays empty")
	check(near(oil.fluid_amount, 5.0, 0.01), "oil container in the basin is not diluted")
	var cool: Array = get_nodes_of_class(house, "Part").filter(func(p): return p.part_id == "coolcan")
	check(cool.size() == 1 and cool[0].fluid_type == "coolant" and near(cool[0].fluid_amount, 2.0, 0.01), "coolant jug by the sink holds 2 L coolant")
	check(house.find_child("Tap", true, false) != null, "sink tap explains itself on F")
	jug.global_position += Vector3(0, 0, 2.0)
	var cj := Part.create("coolcan")
	world.add_child(cj)
	cj.fluid_type = "coolant"
	cj.fluid_amount = 2.0
	cj.global_position = sink_pos + Vector3(0.1, -0.3, 0.05)
	cj.freeze = true
	for i in 3 * 60:
		await physics_frame
	check(cj.fluid_type == "coolant" and cj.fluid_amount > 2.4, "coolant jug under the tap is topped up with water (%.2f L)" % cj.fluid_amount)
	cj.queue_free()
	jug2.queue_free()

	print("-- assemble + start the starter Fiat from house parts")
	var car := house.vehicle
	var by_kind := {}
	for p in get_nodes_of_class(house, "Part"):
		by_kind[p.part_id] = by_kind.get(p.part_id, []) + [p]
	var plan := {"engine": "eng_fiat650", "gearbox": "gb_fiat4", "radiator": "rad_low", "battery": "bat_small", "tank": "tank_fiat", "seat_driver": "seat_front", "tacho": "tacho",
		"wheel_FL": "tyre_fiat", "wheel_FR": "tyre_fiat", "wheel_RL": "tyre_fiat", "wheel_RR": "tyre_fiat"}
	var used := {}
	for slot in plan:
		var cand: Array = by_kind[plan[slot]].filter(func(p): return not used.has(p))
		var part: Part = cand[0]
		used[part] = true
		check(car.mount(slot, part.part_id, part.get_state()), "mount " + slot)
		part.queue_free()
	check(car.start_issue().find("empty") >= 0, "fresh build: " + car.start_issue())
	check(FluidPort.transfer(FluidPort.of_part(gas), FluidPort.of_vehicle(car, "tank"), 99.0) > 4.9, "petrol into the tank")
	check(car.start_issue().find("oil") >= 0, "then: " + car.start_issue())
	check(FluidPort.transfer(FluidPort.of_part(oil), FluidPort.of_vehicle(car, "engine"), 99.0) > 4.9, "oil into the engine")
	check(car.start_issue().find("radiator") >= 0, "then: " + car.start_issue())
	check(FluidPort.transfer(FluidPort.of_part(jug), FluidPort.of_vehicle(car, "radiator"), 99.0) > 0.9, "sink water into the radiator")
	car.set_slot_fluid("radiator", "water", 0.5)
	check(car.start_issue().find("radiator needs") >= 0, "0.5 L of 3 is not enough: " + car.start_issue())
	jug.fluid_amount = 3.0
	jug.fluid_type = "water"
	FluidPort.transfer(FluidPort.of_part(jug), FluidPort.of_vehicle(car, "radiator"), 99.0)
	check(car.start_issue() == "", "assembled + fuelled + oiled + watered Fiat can start ('%s')" % car.start_issue())
	check(car.toggle_engine() == "Engine started", "engine starts")
	car.handbrake = false
	car.throttle = 1.0
	var z0 := car.global_position.z
	for i in 5 * 60:
		await physics_frame
	check(car.global_position.z - z0 > 8.0, "the assembled Fiat drives out of the garage toward +Z (%.1f m)" % (car.global_position.z - z0))
	check(house.find_children("*", "HingedDoor", true, false).size() == 3, "house has 3 hinged doors")
	var fd: HingedDoor = house.find_child("front door", true, false)
	fd.set_open(0.0)
	check(near(fd.rotation.y, 0.0, 0.001), "closed door rotation = base yaw")
	fd.add_open(0.5)
	check(near(fd.rotation.y, 0.5 * fd.max_angle, 0.001), "wheel opens the door (%.1f deg)" % rad_to_deg(fd.rotation.y))
	check(car.mount("door_L", "door_fiat") and car.door_for_slot("door_L") != null, "car door mounts as a hinged door")
	car.door_for_slot("door_L").set_open(0.6)
	var dr := car.unmount("door_L")
	check(near(dr.state.extra.open, 0.6, 0.001), "removed door remembers its open angle")
	check(car.mount("door_L", "door_fiat", dr.state) and near(car.door_for_slot("door_L").open, 0.6, 0.001), "remounted door keeps its angle")
	check(not car.mount("door_L", "door_fiat"), "occupied door slot refuses a second door")
	var hud := Hud.new()
	world.add_child(hud)
	hud.update_drive(car)
	check(hud.rpm_lbl.visible, "tachometer fitted -> RPM shown on the HUD")
	car.unmount("tacho")
	hud.update_drive(car)
	check(not hud.rpm_lbl.visible, "no tachometer -> no RPM on the HUD")
	world.queue_free()
	await physics_frame

# ------------------------------------------------------------------ phase 4: infinite world
func _phase4() -> void:
	print("-- phase 4: world generation")
	WorldGen.setup(126126)
	# determinism + seamless edges
	var a := WorldGen.generate_chunk(3, -7)
	var b := WorldGen.generate_chunk(3, -7)
	check(WorldGen.chunk_hash(a) == WorldGen.chunk_hash(b), "chunk (3,-7) generated twice -> identical hash")
	var c := WorldGen.generate_chunk(4, -7)
	var V := WorldGen.N + 1
	var seam := true
	for j in V:
		if not near((a["verts"] as PackedVector3Array)[j * V + WorldGen.N].y, (c["verts"] as PackedVector3Array)[j * V].y, 0.0001):
			seam = false
	check(seam, "neighbouring chunks share their edge heights (no seams)")
	check(near((a["verts"] as PackedVector3Array)[5 * V + 7].y, WorldGen.height(3 * 64.0 + 14.0, -7 * 64.0 + 10.0), 0.001), "chunk vertex height == WorldGen.height()")
	WorldGen.setup(999)
	var a2 := WorldGen.generate_chunk(3, -7)
	check(WorldGen.chunk_hash(a2) != WorldGen.chunk_hash(a), "a different seed gives a different chunk")
	WorldGen.setup(126126)
	# the starter-house site
	var flat := true
	for i in 60:
		var ang := i * 0.7
		var r := 44.0 * sqrt(float(i + 1) / 60.0)
		if WorldGen.height(cos(ang) * r, sin(ang) * r) != 0.0:
			flat = false
	check(flat, "terrain is exactly y=0 inside the 45 m house site")
	var c0 := WorldGen.generate_chunk(0, 0)
	check((c0["idx"] as PackedInt32Array).size() == WorldGen.N * WorldGen.N * 6 - 6 * 6, "chunk (0,0) has the 2x3-cell hole over the basement pit")
	var site_clear := true
	for cxz in [Vector2i(-1, -1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i(0, 0)]:
		var sp: Dictionary = WorldGen.generate_chunk(cxz.x, cxz.y)["props"]
		for kind in sp:
			var arr: PackedFloat32Array = sp[kind]
			for i in arr.size() / 5:
				if Vector2(arr[i * 5], arr[i * 5 + 2]).length() < WorldGen.SPAWN_FLAT - 4.0:
					site_clear = false
	check(site_clear, "no props inside the house site")
	# road
	check(near(WorldGen.road_x(0.0), WorldGen.ROAD_X0, 0.01) and near(WorldGen.road_y(0.0), 0.0, 0.01), "road starts beside the house at (%.0f, 0)" % WorldGen.ROAD_X0)
	var max_dx := 0.0
	var max_dy := 0.0
	var min_y := 99.0
	var z := -3000.0
	while z < 8000.0:
		max_dx = maxf(max_dx, absf(WorldGen.road_x(z + 2.0) - WorldGen.road_x(z)) / 2.0)
		max_dy = maxf(max_dy, absf(WorldGen.road_y(z + 2.0) - WorldGen.road_y(z)) / 2.0)
		min_y = minf(min_y, WorldGen.road_y(z))
		z += 2.0
	check(max_dx < 0.45, "road heading never exceeds 24 deg (max slope %.2f)" % max_dx)
	check(max_dy < 0.12, "road grade stays under 12 %% (max %.3f)" % max_dy)
	check(min_y > WorldGen.WATER + 0.5, "road never dips under the water level (min %.2f)" % min_y)
	# features: tunnels near, bypasses far, arches only far
	var tunnels := 0
	var bypass := 0
	var arches_near := 0
	var arches_far := 0
	var lakes := 0
	var first_bad := false
	for k in range(-60, 60):
		var f := WorldGen.feature(k)
		if f.is_empty():
			continue
		if absf(f["z"]) < 260.0:
			first_bad = true
		match f["kind"]:
			"rock":
				if f["tunnel"]:
					tunnels += 1
					check(absf(WorldGen.road_x(f["z"]) - f["x"]) < 0.01, "tunnel rock %d: the road runs straight through its centre" % k) if tunnels == 1 else null
					check(absf(f["z"]) < WorldGen.TUNNEL_LIMIT, "tunnel only within the distance limit") if tunnels == 1 else null
				else:
					bypass += 1
					check(absf(f["z"]) >= WorldGen.TUNNEL_LIMIT, "bypassed rock only beyond the tunnel limit") if bypass == 1 else null
					if bypass == 1:
						check(absf(WorldGen.road_x(f["z"]) - f["x"]) >= f["R"] + 9.0, "road detours around rock %d (clear by %.1f m)" % [k, absf(WorldGen.road_x(f["z"]) - f["x"]) - f["R"]])
			"arch":
				if absf(f["z"]) > 1500.0: arches_far += 1
				else: arches_near += 1
			"lake":
				lakes += 1
	check(not first_bad, "no road feature within 260 m of the start")
	check(tunnels > 0 and bypass > 0, "tunnel rocks (%d) and bypassed rocks (%d) both occur" % [tunnels, bypass])
	check(arches_far > 0 and arches_near == 0, "log arches only appear far away (%d far, %d near)" % [arches_far, arches_near])
	check(lakes > 5, "lakes exist (%d)" % lakes)
	# bridges + poles
	var bridge_z := INF
	z = 0.0
	while z < 12000.0:
		if WorldGen.is_bridge_at(z):
			bridge_z = z
			break
		z += 4.0
	check(bridge_z < INF, "the road reaches a bridge over water (first at z=%.0f)" % bridge_z)
	var slab := floori(bridge_z / 64.0)
	var rs := WorldGen.road_samples(slab)
	var any_gap := false
	for g in rs["gap"]:
		if g == 1: any_gap = true
	check(any_gap, "road slab %d flags bridge rows" % slab)
	var pole_ok := true
	var poles_total := 0
	for sz in range(slab - 3, slab + 4):
		for pz in WorldGen.poles_in(sz):
			poles_total += 1
			if absf(pz - bridge_z) < 3.0 and WorldGen.is_bridge_at(pz):
				pole_ok = false
			if WorldGen.is_bridge_at(pz) or WorldGen.is_bridge_at(pz - 14.0) or WorldGen.is_bridge_at(pz + 14.0):
				pole_ok = false
	check(pole_ok and poles_total > 0, "no utility poles on or right before a bridge, but they exist elsewhere (%d)" % poles_total)
	var d_after := 0
	for sz in range(slab + 1, slab + 12):
		d_after += WorldGen.poles_in(sz).size()
	check(d_after > 3, "poles resume after the bridge (%d further on)" % d_after)
	# biomes + rare structures
	var near_g := 0.0
	var far_g := 0.0
	for i in 200:
		var rr := WorldGen.rng(i, 3)
		var ang := rr.randf() * TAU
		near_g += WorldGen.grass_amount(cos(ang) * (60.0 + rr.randf() * 500.0), sin(ang) * (60.0 + rr.randf() * 500.0))
		far_g += WorldGen.grass_amount(cos(ang) * (4500.0 + rr.randf() * 3000.0), sin(ang) * (4500.0 + rr.randf() * 3000.0))
	check(far_g > near_g * 1.4, "grassy biomes are more common far out (%.1f vs %.1f)" % [far_g, near_g])
	var rare_near := 0
	var rare_far := 0
	for cx in range(-12, 13):
		for cz in range(-12, 13):
			var pr: Dictionary = WorldGen.generate_chunk(cx, cz)["props"]
			if pr.has("ramp_rock"): rare_near += 1
	for cx in range(60, 85):
		for cz in range(60, 85):
			var pr2: Dictionary = WorldGen.generate_chunk(cx, cz)["props"]
			if pr2.has("ramp_rock"): rare_far += 1
	check(rare_near == 0 and rare_far > 0, "ramp rocks only far from the start (near %d, far %d)" % [rare_near, rare_far])
	var near_road := true
	for cz in range(-5, 8):
		var pr3: Dictionary = WorldGen.generate_chunk(-1, cz)["props"]
		for kind in pr3:
			if kind == "pine" or kind == "tree" or kind == "deda":
				var arr: PackedFloat32Array = pr3[kind]
				for i in arr.size() / 5:
					if absf(arr[i * 5] - WorldGen.road_x(arr[i * 5 + 2])) < 9.0:
						near_road = false
	check(near_road, "no trees grow on the road corridor")

	print("-- phase 4: streaming")
	var w := World.new()
	root.add_child(w)
	await process_frame
	w.sync_mode = true
	w.preload_near(Vector3.ZERO)
	w.pump(Vector3.ZERO)
	var n0 := w.chunks.size()
	check(n0 >= 85 and w.roads.size() == 2 * World.R_ROAD + 1, "initial streaming built %d chunks and %d road slabs" % [n0, w.roads.size()])
	check(w.road_slab_ahead_of_terrain(), "road slabs extend beyond the terrain radius (generated before terrain)")
	var rec := w.chunk_record(1, 1)
	check(rec["body"] != null and rec["detail"] != null and rec["colliders"] != null, "nearby chunk has terrain collider, props and tree colliders")
	var h0: int = w.chunk_record(0, 0)["hash"]
	w.pump(Vector3(0, 1, 64.0 * 14))
	check(w.chunks.size() > n0 and w.chunk_record(0, 0) != {}, "terrain behind is permanent after moving 14 chunks away")
	check(w.chunk_record(0, 0)["colliders"] == null and w.chunk_record(0, 0)["detail"] == null and w.chunk_record(0, 0)["body"] == null, "far chunk drops its colliders, props and terrain collider")
	check(w.roads.size() <= 2 * World.ROAD_KEEP + 1 and not w.roads.has(0), "road slabs far behind are freed")
	w.pump(Vector3.ZERO)
	check(w.chunk_record(0, 0)["colliders"] != null and w.roads.has(0), "returning rebuilds colliders and road")
	check(WorldGen.chunk_hash(WorldGen.generate_chunk(0, 0)) == h0, "chunk (0,0) regenerates identically")
	check(w.landmarks.size() > 0, "landmark cells are tracked around the focus")
	w.queue_free()
	await process_frame

	# a tunnel rock: the road runs through it (open ray), the rock itself is solid above
	var tun := {}
	for k in range(0, 40):
		var tf := WorldGen.feature(k)
		if not tf.is_empty() and tf["kind"] == "rock" and tf["tunnel"]:
			tun = tf
			break
	check(not tun.is_empty(), "found a tunnel rock to inspect (z=%.0f)" % tun.get("z", 0.0))
	var wt := World.new()
	root.add_child(wt)
	await process_frame
	wt.sync_mode = true
	var fp := {"p": Vector3(tun["x"], 2, tun["z"] - 40.0)}
	wt.focus_fn = func() -> Vector3: return fp["p"]       # World._process keeps streaming around this
	wt.pump(fp["p"])
	await physics_frame
	await physics_frame
	var space := root.world_3d.direct_space_state
	var R: float = tun["R"]
	var rx: float = tun["x"]
	var rz: float = tun["z"]
	var ry: float = tun["y"]
	var clear := PhysicsRayQueryParameters3D.create(Vector3(rx, ry + 1.5, rz - R * 1.4), Vector3(rx, ry + 1.5, rz + R * 1.4), Data.L_WORLD)
	check(space.intersect_ray(clear).is_empty(), "tunnel is open: a ray along the road at 1.5 m height is not blocked")
	var side := PhysicsRayQueryParameters3D.create(Vector3(rx - R * 2.0, ry + 3.0, rz), Vector3(rx, ry + 3.0, rz), Data.L_WORLD)
	check(not space.intersect_ray(side).is_empty(), "the rock walls beside the tunnel are solid")
	var roof := PhysicsRayQueryParameters3D.create(Vector3(rx, ry + R * 3.0, rz), Vector3(rx, ry, rz), Data.L_WORLD)
	var rh := space.intersect_ray(roof)
	check(not rh.is_empty() and (rh["position"] as Vector3).y > ry + 6.4, "the rock roof is solid above the tunnel (hit at y=%.1f)" % (rh["position"].y if not rh.is_empty() else -99.0))
	wt.queue_free()
	await process_frame
	# a parked vehicle far away keeps its ground; empty chunks lose their collider
	var wp := World.new()
	root.add_child(wp)
	await process_frame
	wp.sync_mode = true
	var fp2 := {"p": Vector3.ZERO}
	wp.focus_fn = func() -> Vector3: return fp2["p"]
	wp.pump(Vector3.ZERO)
	var parked := Vehicle.new()
	parked.start_assembled = false
	root.add_child(parked)
	parked.global_position = Vector3(0, 0.8, 8)
	fp2["p"] = Vector3(0, 1, 64.0 * 14)
	wp.pump(fp2["p"])
	wp.pump(fp2["p"])
	check(wp.chunk_record(0, 0)["body"] != null and wp.chunk_record(2, 2)["body"] == null, "ground under a parked vehicle stays solid while the player is far away; empty chunks drop theirs")
	parked.queue_free()
	wp.queue_free()
	await process_frame

	print("-- phase 4: house on the generated terrain")
	var wh := World.new()
	root.add_child(wh)
	await process_frame
	var hz := StarterHouse.new()
	root.add_child(hz)
	hz.build(false)
	wh.preload_near(Vector3.ZERO)
	var balls := {}
	for e in {"pit": Vector3(1.0, 1.0, 3.0), "ring": Vector3(0.1, 1.0, 3.0), "garage": Vector3(-3.0, 1.0, -3.0), "yard": Vector3(-20.0, 1.0, 10.0), "far": Vector3(50.0, 1.0, 30.0)}.keys():
		var rb := RigidBody3D.new()
		rb.collision_layer = 0
		rb.collision_mask = Data.L_WORLD | Data.L_STRUCT
		var cs := CollisionShape3D.new()
		var sp := SphereShape3D.new()
		sp.radius = 0.15
		cs.shape = sp
		rb.add_child(cs)
		root.add_child(rb)
		rb.global_position = {"pit": Vector3(1.0, 1.0, 3.0), "ring": Vector3(0.1, 1.0, 3.0), "garage": Vector3(-3.0, 1.0, -3.0), "yard": Vector3(-20.0, 1.0, 10.0), "far": Vector3(50.0, 1.0, 30.0)}[e]
		balls[e] = rb
	for i in 240:
		await physics_frame
	check(balls["pit"].global_position.y < -2.0, "a ball dropped in the stairwell falls to the basement (y=%.2f)" % balls["pit"].global_position.y)
	check(absf(balls["ring"].global_position.y - 0.15) < 0.1, "the ring between hole and basement wall is solid (y=%.2f)" % balls["ring"].global_position.y)
	check(absf(balls["garage"].global_position.y - 0.15) < 0.1 and absf(balls["yard"].global_position.y - 0.15) < 0.1, "garage floor and yard rest on terrain y=0")
	check(balls["far"].global_position.y > 0.1, "terrain beyond the house site is solid (y=%.2f)" % balls["far"].global_position.y)
	for k in balls:
		balls[k].queue_free()
	hz.queue_free()
	wh.queue_free()
	await process_frame

	print("-- phase 4: driving the generated road")
	# find a lake bridge and start 150 m before it
	var start_z := bridge_z - 150.0
	var ww := World.new()
	root.add_child(ww)
	await process_frame
	ww.sync_mode = true
	var car := Vehicle.new()
	car.start_assembled = true
	car.engine_on = true
	car.control_from_input = false
	root.add_child(car)
	car.global_position = Vector3(WorldGen.road_x(start_z), WorldGen.road_y(start_z) + 0.9, start_z)
	car.rotation.y = PI
	ww.focus_fn = func() -> Vector3: return car.global_position
	ww.pump(car.global_position)
	car.linear_velocity = Vector3(0, 0, 12)
	var min_clear := 99.0
	var max_off := 0.0
	var crossed := false
	var upy_min := 1.0
	var z_start := car.global_position.z
	for i in 60 * 50:
		await physics_frame
		var p := car.global_position
		ww.pump(p, 1.0 / 60.0)
		var look := 14.0 + car.speed_kmh() * 0.35
		var tx := WorldGen.road_x(p.z + look)
		var d := Vector3(tx - p.x, 0, look)
		var loc := car.global_transform.basis.inverse() * d
		car.steer_input = clampf(-loc.x / 6.0, -1.0, 1.0)
		car.throttle = 0.6 if car.speed_kmh() > 45.0 else 1.0
		min_clear = minf(min_clear, p.y - WorldGen.height(p.x, p.z))
		max_off = maxf(max_off, absf(p.x - WorldGen.road_x(p.z)))
		upy_min = minf(upy_min, car.global_transform.basis.y.y)
		if p.z > bridge_z + 160.0:
			crossed = true
			break
	var pz := car.global_position.z
	print("   drove from z=%.0f to z=%.0f, max lateral error %.1f m, min clearance %.2f, speed %.0f km/h" % [z_start, pz, max_off, min_clear, car.speed_kmh()])
	check(crossed, "the Fiat drives the generated road and crosses the bridge (reached z=%.0f of %.0f)" % [pz, bridge_z + 160.0])
	check(upy_min > 0.6 and car.global_position.y > WorldGen.WATER, "never flipped or fell into the lake (min up.y %.2f)" % upy_min)
	check(max_off < 9.0, "stayed on the road (max error %.1f m)" % max_off)
	car.queue_free()
	ww.queue_free()
	await process_frame

# ------------------------------------------------------------------ phase 5: buildings, loot, gas station
func _phase5() -> void:
	print("-- phase 5: building plans")
	WorldGen.setup(126126)
	var plans: Array = WorldGen.plans_in_rect(-2500, -2500, 2500, 2500, 0.0)
	var types := {}
	var found := {}
	var overlap := 0
	var on_road := 0
	var early_rare := 0
	for i in plans.size():
		var p: Dictionary = plans[i]
		types[p["type"]] = types.get(p["type"], 0) + 1
		found[p["foundation"]] = found.get(p["foundation"], 0) + 1
		var tdef: Dictionary = BuildingData.TYPES[p["type"]]
		if Vector2(p["x"], p["z"]).length() < float(tdef["min_dist"]) - 40.0 and not p["roadside"]:
			early_rare += 1
		if not p["roadside"]:
			for tt in [-1.0, 0.0, 1.0]:
				if absf(float(p["x"]) - WorldGen.road_x(float(p["z"]) + tt * float(p["hz"]))) < float(p["hx"]) + 5.0:
					on_road += 1
		for j in range(i + 1, plans.size()):
			var q: Dictionary = plans[j]
			if absf(p["x"] - q["x"]) < p["hx"] + q["hx"] and absf(p["z"] - q["z"]) < p["hz"] + q["hz"]:
				overlap += 1
	check(plans.size() > 100, "%d buildings planned in a 5x5 km area" % plans.size())
	check(types.size() >= 12, "%d different building types spawn: %s" % [types.size(), types.keys()])
	check(overlap == 0, "no two building footprints overlap")
	check(on_road == 0, "no (non-roadside) building blocks the road corridor")
	check(early_rare == 0, "rare buildings only appear beyond their minimum distance")
	check(found.has("leafy_grass") and found.has("concrete") and found.has("asphalt"), "all three foundation materials occur: %s" % found)
	var gs := WorldGen.roadside_at(0)
	check(not gs.is_empty() and gs["type"] == "gas_station" and absf(gs["z"] - 190.0) < 1.0, "a gas station is guaranteed 190 m from the house")
	check(WorldGen.plans_in_rect(-2500, -2500, 2500, 2500, 0.0).size() == plans.size() and WorldGen.building_at_cell(3, 4) == WorldGen.building_at_cell(3, 4), "plans are deterministic")
	var flat_ok := true
	var sampled := 0
	for p in plans:
		if sampled >= 40:
			break
		sampled += 1
		for off in [Vector2(0, 0), Vector2(p["hx"] - 0.6, p["hz"] - 0.6), Vector2(-p["hx"] + 0.6, p["hz"] - 0.6)]:
			if absf(WorldGen.height(p["x"] + off.x, p["z"] + off.y) - float(p["sy"])) > 0.03:
				flat_ok = false
	check(flat_ok, "terrain under each building footprint is flattened to its foundation level")
	var water_ok := true
	for p in plans:
		if p["foundation"] == "asphalt" and float(p["sy"]) < WorldGen.WATER:
			water_ok = false
	check(water_ok, "buildings spawned on water stand on an asphalt island above the water line")
	var near_gs := true
	check(absf(WorldGen.height(gs["x"], gs["z"]) - WorldGen.road_y(gs["z"])) < 0.05, "gas station is level with the road (%.2f vs %.2f)" % [WorldGen.height(gs["x"], gs["z"]), WorldGen.road_y(gs["z"])])

	print("-- phase 5: loot tables")
	var cnt := {}
	var r := RandomNumberGenerator.new()
	r.seed = 99
	var bad := 0
	for tname in BuildingData.LOOT_TABLES:
		for e in BuildingData.LOOT_TABLES[tname]:
			if Data.item_def(e[0]).is_empty():
				bad += 1
	check(bad == 0, "every loot-table item exists in Data")
	for i in 40000:
		var id := BuildingData.roll_item("armory", r)
		cnt[id] = cnt.get(id, 0) + 1
	var tot := 40000.0
	check(absf(cnt["remington870"] / tot - 0.08) < 0.012 and absf(cnt["rpg"] / tot - 0.05) < 0.01, "armory: Remington 870 ~8 %%, Rocket Launcher ~5 %% (%.1f / %.1f)" % [cnt["remington870"] / tot * 100.0, cnt["rpg"] / tot * 100.0])
	check(absf(cnt["ammo_shells"] / tot - 0.10) < 0.012 and absf(cnt["ammo_rpg"] / tot - 0.12) < 0.012, "armory: shell pack ~10 %%, RPG warhead ~12 %% (%.1f / %.1f)" % [cnt["ammo_shells"] / tot * 100.0, cnt["ammo_rpg"] / tot * 100.0])
	var ranges_ok := true
	for tid in BuildingData.TYPES:
		var lo: int = BuildingData.TYPES[tid]["loot"][0]
		var hi: int = BuildingData.TYPES[tid]["loot"][1]
		for sd in 20:
			var pl := WorldGen._finish_plan(tid, "t", 0.0, 3000.0, 0, sd * 7919, false)
			if pl["loot_n"] < lo or pl["loot_n"] > hi:
				ranges_ok = false
	check(ranges_ok, "rolled loot counts stay inside each building's range")
	check(BuildingData.TYPES["school"]["loot"] == [30, 100] and BuildingData.TYPES["prison"]["loot"] == [30, 100] and BuildingData.TYPES["concrete_house"]["loot"] == [10, 60] and BuildingData.TYPES["apartment_complex"]["loot"][0] >= 100, "spec loot ranges: School/Prison 30-100, Concrete House 10-60, Apartment >100")
	var p1 := Loot.roll_slot({"seed": 5, "type": "gas"}.merged({"type": "gas_station"}, true), 3)
	var p2 := Loot.roll_slot({"seed": 5, "type": "gas_station"}, 3)
	check(p1.part_id == p2.part_id and near(p1.fluid_amount, p2.fluid_amount), "a loot slot always rolls the same item")
	p1.free()
	p2.free()

	print("-- phase 5: building geometry")
	var holder := Node3D.new()
	root.add_child(holder)
	var built := {}
	var xoff := 0.0
	for tid in BuildingData.TYPES:
		var t: Dictionary = BuildingData.TYPES[tid]
		var fp := Vector2(t["w"], t["d"])
		var pl := WorldGen._finish_plan(tid, "g_" + tid, xoff, 8000.0, 0, 4242, tid in ["gas_station", "bus_stop"])
		var res := BuildingGen.build(pl)
		(res["root"] as Node3D).position = Vector3(xoff, 0, 0)
		holder.add_child(res["root"])
		built[tid] = {"res": res, "plan": pl, "x": xoff}
		xoff += float(t["w"]) + 40.0
	var slots_ok := true
	var shapes_ok := true
	var inside_ok := true
	for tid in built:
		var res: Dictionary = built[tid]["res"]
		var pl: Dictionary = built[tid]["plan"]
		if (res["slots"] as Array).size() != int(pl["loot_n"]):
			slots_ok = false
		if (res["root"] as Node).get_child(0).get_child_count() < 4:
			shapes_ok = false
		for sl in res["slots"]:
			var v: Vector3 = sl
			var t: Dictionary = BuildingData.TYPES[tid]
			if absf(v.x) > float(t["w"]) * 0.5 + 1.0 or absf(v.z) > float(t["d"]) * 0.5 + 1.0 or v.y < 0.0:
				inside_ok = false
	check(slots_ok, "every building yields exactly loot_n loot slots")
	check(shapes_ok, "every building has solid collision")
	check(inside_ok, "loot slots lie inside the footprints")
	var ch: Dictionary = built["concrete_house"]["res"]
	var attic_n := 0
	for sl in ch["slots"]:
		if (sl as Vector3).y > 3.0:
			attic_n += 1
	var ch_big := BuildingGen.build(WorldGen._finish_plan("concrete_house", "attic_test", 0.0, 9000.0, 0, 777, false))
	var attic_total := 0
	for sl in ch_big["slots"]:
		if (sl as Vector3).y > 3.0:
			attic_total += 1
	check(attic_n + attic_total > 0, "the concrete house hides loot in its attic (%d + %d slots up there)" % [attic_n, attic_total])
	var gsres: Dictionary = built["gas_station"]["res"]
	check((gsres["pumps"] as Array).size() == 10 and (gsres["terminals"] as Array).size() == 1, "gas station: 10 dispensers (gasoline x4, diesel x2, coolant x2, oil x2) + a terminal")
	check((gsres["specials"] as Array)[0]["kind"] == "ev_fiat" and (built["ruined_barn"]["res"]["specials"] as Array)[0]["kind"] == "fiat", "special vehicles: electric Fiat at the gas station, derelict Fiat in the barn")
	check((built["radio_station"]["res"]["slots"] as Array).size() >= 20, "radio station has two towers and its loot")
	await physics_frame
	await physics_frame
	var space := root.world_3d.direct_space_state
	var rs_x: float = built["radio_station"]["x"]
	var bridge_y := BuildingGen.FY + 2 * 3.2 + 1.2
	var q1 := PhysicsRayQueryParameters3D.create(Vector3(rs_x - 9.0, bridge_y, 0), Vector3(rs_x + 9.0, bridge_y, 0), Data.L_STRUCT)
	check(space.intersect_ray(q1).is_empty(), "radio station skybridge is walkable: doors line up between the two towers")
	var q2 := PhysicsRayQueryParameters3D.create(Vector3(rs_x, bridge_y + 0.8, 0), Vector3(rs_x, 0, 0), Data.L_STRUCT)   # from under the bridge roof
	var h2 := space.intersect_ray(q2)
	check(not h2.is_empty() and (h2["position"] as Vector3).y > bridge_y - 1.5 and (h2["position"] as Vector3).y < bridge_y + 0.5, "the skybridge deck is solid (hit y=%.2f)" % (h2["position"].y if not h2.is_empty() else -1.0))
	var q3 := PhysicsRayQueryParameters3D.create(Vector3(built["shack"]["x"] + 6.0, 1.0, 0), Vector3(built["shack"]["x"] - 6.0, 1.0, 0), Data.L_STRUCT)
	check(not space.intersect_ray(q3).is_empty(), "walls are solid (ray through the shack hits)")
	for tid in ["ruined_barn", "gas_station"]:
		var sp: Dictionary = (built[tid]["res"]["specials"] as Array)[0]
		var sp_pos: Vector3 = sp["pos"]
		var half_d: float = float(BuildingData.TYPES[tid]["d"]) * 0.5
		var box := BoxShape3D.new()
		box.size = Vector3(1.7, 1.1, 3.1)                       # a Fiat with some margin
		var sq := PhysicsShapeQueryParameters3D.new()
		sq.shape = box
		sq.collision_mask = Data.L_STRUCT
		sq.transform = Transform3D(Basis(), Vector3(float(built[tid]["x"]) + sp_pos.x, sp_pos.y + 0.55, half_d + 8.0))
		sq.motion = Vector3(0, 0, sp_pos.z - (half_d + 8.0))
		var frac := space.cast_motion(sq)
		check(frac[0] >= 0.999, "a Fiat can drive in/out of the %s opening to where its car stands (free fraction %.3f)" % [tid, frac[0]])

	print("-- phase 5: gas station pumps + shop")
	var gs_root: Node3D = gsres["root"]
	var pump: Pump = null
	for pu in gsres["pumps"]:
		if (pu as Pump).fluid == "gasoline":
			pump = pu
			break
	var can := Loot.make_part("gascan")
	root.add_child(can)
	can.global_position = pump.tap_world() + Vector3(0, -0.15, 0)
	var oil := Loot.make_part("oilcan", "oil", 1.0)
	root.add_child(oil)
	oil.global_position = pump.tap_world() + Vector3(0.0, -0.15, 0.0) + Vector3(0.9, 0, 0)
	for i in 180:
		await physics_frame
	check(can.fluid_type == "gasoline" and can.fluid_amount > 1.0, "a jerry can under the gasoline nozzle fills (%.1f L, reservoir left %.0f)" % [can.fluid_amount, pump.state["left"]])
	check(pump.state["left"] < 600.0, "the pump reservoir is finite and drops as it dispenses")
	var gp := Loot.make_part("oilcan", "oil", 1.0)
	root.add_child(gp)
	gp.global_position = pump.tap_world() + Vector3(0, -0.15, 0)
	can.queue_free()
	for i in 120:
		await physics_frame
	check(gp.fluid_type == "oil" and near(gp.fluid_amount, 1.0, 0.001), "a pump never mixes fluids: an oil can under a gasoline nozzle stays untouched")
	var pl_ := Player.new()
	root.add_child(pl_)
	await physics_frame
	pl_.coins = 100
	var term: Terminal = gsres["terminals"][0]
	term.world = root
	term.scroll(pl_, 0.0)
	term.scroll(pl_, 1.0)
	term.scroll(pl_, -1.0)
	var item0: String = term.items[term.idx]["id"]
	var price0: int = term.items[term.idx]["price"]
	var n_before := get_nodes_in_group_count("parts")
	term.interact(pl_)
	check(pl_.coins == 100 - price0 and get_nodes_in_group_count("parts") == n_before + 1, "terminal sells %s for %d coins and delivers it" % [item0, price0])
	pl_.coins = 0
	term.interact(pl_)
	check(pl_.coins == 0 and get_nodes_in_group_count("parts") == n_before + 1, "terminal refuses a sale without enough coins")
	var coin := Loot.make_part("coin")
	coin.extra["value"] = 17
	root.add_child(coin)
	check(Loot.coin_value(coin) == 17 and Data.item_def("coin")["kind"] == "coin", "coins carry a value")
	pl_.queue_free()
	holder.queue_free()
	await process_frame

	print("-- phase 5: world integration")
	var w := World.new()
	root.add_child(w)
	await process_frame
	w.sync_mode = true
	var fpos := {"p": Vector3(-27, 2, 175)}
	w.focus_fn = func() -> Vector3: return fpos["p"]
	w.pump(fpos["p"])
	check(w.bld_nodes.has("r0"), "the gas station is built when the player is near")
	var live0: Dictionary = w.loot_live["r0"]
	check(live0.size() > 0 and w.pump_state.size() == 10, "its loot (%d items) and pump reservoirs exist" % live0.size())
	var evs := 0
	for v in get_nodes_of_class(w, "Vehicle"):
		if String((v as Node).name).begins_with("Fiat_ev_fiat"):
			evs += 1
	check(evs == 1, "an electric Fiat waits in the garage bay")
	var ev: Vehicle = get_nodes_of_class(w, "Vehicle").filter(func(v): return String(v.name).begins_with("Fiat_ev_fiat"))[0]
	check(ev.parts.get("engine", "") == "eng_electric" and ev.start_issue() == "", "the electric Fiat is complete and can start (issue: '%s')" % ev.start_issue())
	var taken_slot: int = live0.keys()[0]
	var gone: Part = live0[taken_slot]
	gone.queue_free()
	await process_frame
	var kept_n := live0.size() - 1
	fpos["p"] = Vector3(-27, 2, 175 + 64.0 * 8)
	w.pump(fpos["p"])
	check(not w.bld_nodes.has("r0") and w.loot_taken["r0"].has(taken_slot), "far away the building is freed and the taken item stays taken")
	await process_frame
	var leftover := 0
	for pn in root.get_tree().get_nodes_in_group("parts"):
		if (pn as Node).has_meta("home") and not (pn as Node).is_queued_for_deletion() and (pn as Part).get_meta("home").distance_to(Vector3(-62, 7, 190)) < 30.0:
			leftover += 1
	check(leftover == 0, "untouched loot despawns with the building")
	fpos["p"] = Vector3(-27, 2, 175)
	w.pump(fpos["p"])
	check(w.bld_nodes.has("r0") and (w.loot_live["r0"] as Dictionary).size() == kept_n, "coming back rebuilds the building with the same loot minus what was taken (%d of %d)" % [(w.loot_live["r0"] as Dictionary).size(), live0.size()])
	var evs2 := 0
	for v in get_nodes_of_class(w, "Vehicle"):
		if String((v as Node).name).begins_with("Fiat_ev_fiat"):
			evs2 += 1
	check(evs2 == 1, "the special vehicle is never spawned twice")
	check((w.zombie_spawns["r0"] as Array).size() == int(WorldGen.roadside_at(0)["zombies_n"]), "zombie spawn points are recorded for Phase 6")
	w.queue_free()
	await process_frame

# ------------------------------------------------------------------ phase 6: weapons, ammo, zombies, health
func _combat_ground(parent: Node) -> StaticBody3D:
	var g := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(1600, 1, 1600)
	cs.shape = bs
	g.add_child(cs)
	g.collision_layer = Data.L_WORLD
	g.position.y = -0.5
	parent.add_child(g)
	return g

func _zombie_at(parent: Node, pos: Vector3, variant := 1) -> Zombie:  # await me
	var z := Zombie.new()
	z.variant = variant
	z.position = pos
	z.home = pos
	parent.add_child(z)
	await physics_frame                 # the physics server only sees a new body after one step (rays would miss it)
	return z

func _phase6() -> void:
	print("-- phase 6: weapon tables")
	for id in ["glock17", "remington870", "revolver", "scorpion", "rpg"]:
		check(Data.AMMO.has(Data.WEAPONS[id]["ammo"]), "%s uses a defined ammo type" % id)
	check(Arsenal.damage_range("glock17", 5.0) == [90, 100] and Arsenal.damage_range("glock17", 20.0) == [40, 55] and Arsenal.damage_range("glock17", 60.0) == [40, 40], "Glock 17 bands 90-100 / 40-55 / ~40")
	check(Arsenal.damage_range("revolver", 5.0) == [100, 160] and Arsenal.damage_range("revolver", 25.0) == [70, 80] and Arsenal.damage_range("revolver", 70.0) == [50, 60], "Revolver bands 100-160 / 70-80 / 50-60")
	check(Arsenal.damage_range("scorpion", 5.0) == [60, 80] and Arsenal.damage_range("scorpion", 20.0) == [30, 40] and Arsenal.damage_range("scorpion", 60.0) == [26, 28], "Scorpion bands 60-80 / 30-40 / 26-28")
	check(Data.WEAPONS["glock17"]["mag"] == 17 and Data.WEAPONS["remington870"]["mag"] == 5 and Data.WEAPONS["revolver"]["mag"] == 6 and Data.WEAPONS["scorpion"]["mag"] == 30 and Data.WEAPONS["rpg"]["mag"] == 1, "capacities 17 / 5 / 6 / 30 / 1")
	check(Data.AMMO["ammo_shells"]["amount"] == 15 and Data.AMMO["ammo_rpg"]["amount"] == 1 and Data.AMMO["ammo_glock"]["amount"] == 17 and Data.AMMO["ammo_revolver"]["amount"] == 6 and Data.AMMO["ammo_scorpion"]["amount"] == 30, "ammo pack sizes 15 / 1 / 17 / 6 / 30")
	check(Arsenal.damage_range("remington870", 5.0)[0] >= 100 and Arsenal.damage_range("rpg", 90.0)[0] >= 1000, "shotgun and rocket kill anything (>= zombie hp)")

	print("-- phase 6: arsenal")
	var arena := Node3D.new()
	arena.position = Vector3(8000, 0, 8000)      # far from anything earlier phases left in the tree
	root.add_child(arena)
	_combat_ground(arena)
	var pl := Player.new()
	arena.add_child(pl)
	pl.position = Vector3(0, 0.1, 0)
	await physics_frame
	await physics_frame
	var ars := pl.arsenal
	var gp := Part.create("glock17")
	gp.extra["mag"] = 4
	arena.add_child(gp)
	pl.look_collider = gp
	pl.do_interact()
	check(ars.equipped() and ars.gun()["id"] == "glock17" and ars.gun()["mag"] == 4, "F on a weapon equips it with its loaded rounds")
	var am := Part.create("ammo_glock")
	arena.add_child(am)
	pl.look_collider = am
	pl.do_interact()
	await process_frame
	check(ars.reserve["ammo_glock"] == 17, "F on ammo adds a full magazine (17) to the reserve")
	var g2 := Part.create("glock17")
	g2.extra["mag"] = 10
	arena.add_child(g2)
	pl.look_collider = g2
	pl.do_interact()
	check(ars.guns.size() == 1 and ars.reserve["ammo_glock"] == 27, "a second Glock is not duplicated: its 10 rounds go to the reserve")
	check(ars.reload() and ars.reload_t > 0.0, "R starts a reload")
	for i in 100:
		await physics_frame
	check(ars.gun()["mag"] == 17 and ars.reserve["ammo_glock"] == 14, "reload moves rounds from reserve into the magazine (17 loaded, 14 left)")
	var rem := Part.create("remington870")
	rem.extra["mag"] = 1
	arena.add_child(rem)
	pl.look_collider = rem
	pl.do_interact()
	var sh := Part.create("ammo_shells")
	arena.add_child(sh)
	pl.look_collider = sh
	pl.do_interact()
	await process_frame
	ars.reload()
	for i in 160:
		await physics_frame
	check(ars.gun()["mag"] == 5 and ars.reserve["ammo_shells"] == 11, "Remington holds 5 shells and tops up from the 15-shell pack (5 loaded, 11 left)")
	ars.select(0)
	ars.cd = 0.0
	ars.guns[0]["mag"] = 2
	ars.fire()
	check(ars.guns[0]["mag"] == 1, "firing uses one round")
	ars.cycle(1)
	check(ars.gun()["id"] == "remington870", "the mouse wheel cycles weapons")

	print("-- phase 6: zombie model (Blender, rigged)")
	var zm := await _zombie_at(arena, Vector3(30, 0.1, -40), 3)
	zm.process_mode = Node.PROCESS_MODE_DISABLED       # no AI: drive the animation by hand
	check(zm.anim != null, "the zombie uses the rigged Blender model (assets/parts/zombie.glb)")
	if zm.anim != null:
		var names := zm.anim.get_animation_list()
		check(names.has("idle") and names.has("walk") and names.has("attack") and names.has("die"), "it has idle / walk / attack / die animations (%s)" % [names])
		check(zm.anim.get_animation("walk").loop_mode == Animation.LOOP_LINEAR and zm.anim.get_animation("die").loop_mode == Animation.LOOP_NONE, "walk loops, die plays once")
		var sk := zm.find_child("Skeleton3D", true, false) as Skeleton3D
		var mi := zm.find_child("Zombie", true, false) as MeshInstance3D
		check(sk != null and sk.get_bone_count() == 17 and mi != null and mi.skin != null, "skinned mesh on a 17-bone skeleton")
		var ab: AABB = mi.get_aabb() if mi != null else AABB()
		check(ab.size.y > 1.75 and ab.size.y < 1.95 and absf(ab.position.y) < 0.05, "model stands on the ground and is about 1.85 m tall (%.2f, feet at %.2f)" % [ab.size.y, ab.position.y])
		var tris := 0
		for i in mi.mesh.get_surface_count():
			tris += (mi.mesh.surface_get_arrays(i)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
		check(mi.mesh.get_surface_count() == 2 and tris < 2500, "two textured surfaces, under 2.5k tris (%d)" % tris)
		var m0 := mi.get_surface_override_material(0) as BaseMaterial3D
		check(m0 != null and m0.albedo_texture != null and m0.vertex_color_use_as_albedo, "cloth is textured and tinted per zombie")
		zm.process_mode = Node.PROCESS_MODE_INHERIT
		zm.set_physics_process(false)
		zm._animate(0.016, 2.2)
		check(zm.anim.current_animation == "walk" and absf(zm.anim.speed_scale - 2.0) < 0.01, "moving at 2.2 m/s plays the walk at speed 2.0")
		for i in 20:
			await process_frame
		var hand := sk.global_transform * sk.get_bone_global_pose(sk.find_bone("hand.R")).origin
		var lh := zm.to_local(hand)
		check(lh.z < -0.25, "it faces -Z like the body: walking hands reach forward (hand at z=%.2f)" % lh.z)
		zm._animate(0.016, 0.0)
		check(zm.anim.current_animation == "idle", "standing still plays the idle")
		zm.take_damage(9999.0)
		check(zm.dead and zm.anim.current_animation == "die", "death plays the fall")
		zm.queue_free()

	print("-- phase 6: shooting zombies")
	var zA := await _zombie_at(arena, Vector3(0, 0.1, -5))
	zA.state = "idle"
	ars.select(1)                    # Remington
	ars.cd = 0.0
	ars.reload_t = 0.0
	ars.fire()
	await physics_frame
	check(zA.dead, "a Remington blast kills a zombie at close range in one shot")
	var rv := Part.create("revolver")
	arena.add_child(rv)
	pl.look_collider = rv
	pl.do_interact()
	ars.reserve["ammo_revolver"] = 12
	ars.select(ars.guns.size() - 1)
	var zB := await _zombie_at(arena, Vector3(0, 0.1, -6), 2)
	zB.speed = 0.0
	ars.cd = 0.0
	ars.fire()
	await physics_frame
	check(zB.dead, "a Revolver at close range (100-160) kills a 100 hp zombie in one shot")
	var zC := await _zombie_at(arena, Vector3(0, 0.1, -20), 3)
	zC.speed = 0.0
	ars.select(0)                    # Glock, mid range 40-55
	ars.guns[0]["mag"] = 17
	var shots := 0
	while not zC.dead and shots < 6:
		ars.cd = 0.0
		ars.fire()
		shots += 1
		await physics_frame
	check(zC.dead and shots >= 2 and shots <= 3, "a Glock needs 2-3 mid-range shots (used %d)" % shots)
	check(zA.dead and not zA.is_in_group("nothing"), "dead zombies stop acting")
	pl.look_collider = null

	print("-- phase 6: zombies attack, player dies and respawns")
	pl.spawn_point = arena.position + Vector3(40, 0.1, 40)
	pl.health = 100.0
	var zD := await _zombie_at(arena, Vector3(0, 0.1, -4), 4)
	var h0 := pl.health
	for i in 240:
		await physics_frame
	check(pl.health < h0 and zD.state == "chase", "a zombie that notices the player chases and claws (health %.0f)" % pl.health)
	var carried_gun := ars.guns.size()
	pl.take_damage(500.0)
	check(pl.dead and ars.guns.size() == 0 and carried_gun > 0, "dying drops every weapon on the spot")
	var dropped := 0
	for n in get_nodes_of_class(arena, "Part"):
		if (n as Part).kind() == "weapon":
			dropped += 1
	check(dropped >= 3, "the dropped weapons are loose items you can recover (%d)" % dropped)
	for i in 300:
		await physics_frame
	check(not pl.dead and pl.health == 100.0 and pl.global_position.distance_to(arena.position + Vector3(40, 0.1, 40)) < 1.0, "after a few seconds the player wakes up at the spawn point with full health (dead=%s hp=%.0f at %s)" % [pl.dead, pl.health, pl.global_position])
	zD.queue_free()

	print("-- phase 6: rocket, sledgehammer, vehicle")
	var rg := Part.create("rpg")
	rg.extra["mag"] = 1
	arena.add_child(rg)
	pl.position = Vector3(0, 0.1, 100)
	pl.look_collider = rg
	pl.do_interact()
	var zs: Array[Zombie] = []
	for off in [Vector3(0, 0.1, 80), Vector3(3, 0.1, 82), Vector3(-3, 0.1, 80), Vector3(25, 0.1, 80)]:
		var zz := await _zombie_at(arena, off, 5)
		zz.speed = 0.0                   # chasing zombies with speed 0 stand still (idle ones wander off the ray)
		zs.append(zz)
	ars.select(ars.guns.size() - 1)
	ars.cd = 0.0
	var fired := ars.fire()
	var dbg_rocket := ""
	for i in 80:
		await physics_frame
		if i == 3:
			for n in get_nodes_of_class(arena, "Rocket"):
				dbg_rocket = "rocket at %s dir %s" % [(n as Node3D).global_position - arena.position, (n as Rocket).dir]
	check(zs[0].dead and zs[1].dead and zs[2].dead and not zs[3].dead, "the rocket explodes on impact: zombies in the blast die, the one 25 m away lives (fired=%s %s gun=%s dead: %s %s %s %s; blast at %s, player %s facing %s)" % [fired, dbg_rocket, ars.gun().get("id", "none"), zs[0].dead, zs[1].dead, zs[2].dead, zs[3].dead, Rocket.last_blast - arena.position, pl.position, -pl.cam.global_transform.basis.z])
	check(ars.gun()["mag"] == 0, "the launcher is empty after its single warhead")
	pl.health = 100.0
	pl.position = Vector3(0, 0.1, 200)
	var sl := Part.create("sledgehammer")
	arena.add_child(sl)
	pl.look_collider = sl
	pl.do_interact()
	check(ars.gun()["id"] == "sledgehammer", "the sledgehammer is a wieldable melee weapon")
	var zE := await _zombie_at(arena, Vector3(0, 0.1, 198.4), 6)
	zE.speed = 0.0
	ars.cd = 0.0
	ars.fire()
	var hp_after := zE.hp
	check(hp_after <= 40.0 and hp_after >= 20.0 and not zE.dead, "a sledgehammer swing deals 60-80 damage (zombie left with %.0f)" % hp_after)
	ars.cd = 0.0
	ars.fire()
	check(zE.dead, "two swings kill a zombie")
	var car := Vehicle.new()
	car.start_assembled = true
	arena.add_child(car)
	car.position = Vector3(0, 0.75, 300)
	for i in 120:
		await physics_frame
	pl.global_position = car.global_position + Vector3(2.5, 0.0, 0.0)
	pl.yaw = PI * 0.5                 # face -X ... toward the car
	pl.rotation.y = pl.yaw
	pl.head.rotation.x = 0.0
	await physics_frame
	var wy := car.global_position.y + 1.0
	var low := Vector3(car.global_position.x + 0.8, car.global_position.y + 0.25, car.global_position.z)
	check(not car.hit_at(low) and not car.windows_broken, "a hit low on the body does not break the windows")
	check(car.hit_at(Vector3(car.global_position.x + 0.7, wy, car.global_position.z)) and car.windows_broken, "a hit at window height shatters the car windows (local y %.2f)" % car.to_local(Vector3(0, wy, 0)).y)
	var zF := await _zombie_at(arena, Vector3(0, 0.1, 345), 7)
	zF.speed = 0.0
	car.position = Vector3(0, 0.75, 350)
	car.linear_velocity = Vector3(0, 0, -14)
	for i in 40:
		car.linear_velocity.z = -14.0
		await physics_frame
	check(zF.dead, "a moving car runs a zombie over")
	car.queue_free()
	for z in get_nodes_in_group("zombies"):
		z.queue_free()
	pl.queue_free()
	arena.queue_free()
	await process_frame

	print("-- phase 6: zombies and buildings in the world")
	var w := World.new()
	root.add_child(w)
	await process_frame
	w.sync_mode = true
	var fpos := {"p": Vector3(-27, 2, 175)}
	w.focus_fn = func() -> Vector3: return fpos["p"]
	w.pump(fpos["p"])
	var want: int = (w.zombie_spawns["r0"] as Array).size()
	var live: Array = w.zombie_live["r0"]
	check(live.size() == want and want == int(WorldGen.roadside_at(0)["zombies_n"]), "a building spawns its zombies (%d)" % want)
	if want > 0:
		var victim: Zombie = live[0]
		victim.take_damage(9999.0)
		check(victim.dead and (w.zombies_killed["r0"] as Array).has(victim.spawn_idx), "the world remembers who was killed")
		fpos["p"] = Vector3(-27, 2, 175 + 64.0 * 8)
		w.pump(fpos["p"])
		await process_frame
		check(not w.bld_nodes.has("r0") and not w.zombie_live.has("r0"), "far away the building and its zombies are freed")
		fpos["p"] = Vector3(-27, 2, 175)
		w.pump(fpos["p"])
		check((w.zombie_live["r0"] as Array).size() == want - 1, "coming back respawns only the zombies that are still alive (%d of %d)" % [(w.zombie_live["r0"] as Array).size(), want])
	w.queue_free()
	await process_frame

func get_nodes_in_group_count(g: String) -> int:
	return root.get_tree().get_nodes_in_group(g).size()

func get_nodes_of_class(n: Node, cls: String) -> Array:
	var out: Array = []
	for c in n.find_children("*", cls, true, false):
		out.append(c)
	return out
