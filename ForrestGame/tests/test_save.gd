extends SceneTree
## Save / load round trip:  godot --headless --path ForrestGame --fixed-fps 60 -s tests/test_save.gd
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
	print("== %d passed, %d failed" % [passes, fails])
	quit(1 if fails > 0 else 0)

func _on_road(z: float, dx: float, dy: float) -> Vector3:
	return Vector3(WorldGen.road_x(z) + dx, WorldGen.road_y(z) + dy, z)

func _run() -> void:
	var w := World.new()
	root.add_child(w)
	await process_frame
	w.sync_mode = true
	var focus := {"p": Vector3(-27, 2, 175)}
	w.focus_fn = func() -> Vector3: return focus["p"]
	w.preload_near(focus["p"], 2)
	for i in 4:
		w.pump(focus["p"], 0.3)
		await process_frame
	var pl := Player.new()
	root.add_child(pl)
	pl.position = _on_road(170.0, 1.5, 0.4)
	await physics_frame
	var ev: Vehicle = null
	for v in get_nodes_in_group("vehicles"):
		if String(v.name).begins_with("Fiat_ev_fiat"):
			ev = v
	check(ev != null, "the gas-station electric Fiat exists (to be restored by name)")
	# a hand-built Fiat with fluids, cargo, paint and broken windows
	var car := Vehicle.new()
	car.name = "SaveTestFiat"
	car.start_assembled = true
	root.add_child(car)
	car.global_position = _on_road(185.0, 0.0, 0.9)
	for i in 90:
		await physics_frame
	car.set_slot_fluid("tank", "gasoline", 7.5)
	car.set_slot_fluid("engine", "oil", 2.5)
	car.cycle_paint()
	car.break_windows()
	var crate := Part.create("cargo_crate")
	root.add_child(crate)
	crate.global_position = car.global_position + Vector3(0, 0.9, 0.2)
	await physics_frame
	var welded_ok := car.weld(crate)
	await physics_frame
	var mass_before := car.mass
	var can := Part.create("gascan")
	root.add_child(can)
	can.set_state({"fluid_type": "gasoline", "fluid_amount": 3.5, "extra": {}})
	can.global_position = _on_road(180.0, 1.2, 0.5)
	# player + world state
	pl.coins = 42
	pl.health = 55.0
	var gp := Part.create("glock17")
	gp.extra["mag"] = 9
	pl.arsenal.add_weapon(gp)
	pl.arsenal.reserve["ammo_glock"] = 20
	var live: Dictionary = w.loot_live["r0"]
	var slot: int = live.keys()[0]
	(live[slot] as Part).queue_free()
	await process_frame
	var zl: Array = w.zombie_live["r0"]
	if zl.size() > 0:
		(zl[0] as Zombie).take_damage(9999.0)
	var pumps_before: Dictionary = w.pump_state.duplicate(true)
	var snap := Save.snapshot(pl, w)
	var path := "user://test_save.json"
	check(Save.write(snap, path) and Save.exists(path), "the save is written")
	var back := Save.read(path)
	check(int(back["version"]) == Save.VERSION and back["vehicles"].size() >= 2, "it reads back as JSON with the vehicles")
	check((back["world"]["loot_taken"]["r0"] as Array).map(func(v): return int(v)).has(slot), "taken loot is recorded even while the building is still built")
	# wreck everything
	pl.coins = 0
	pl.health = 5.0
	pl.arsenal.drop_all()
	pl.arsenal.reserve.clear()
	for s in car.parts.keys():
		car.unmount(s)
	car.unweld(car.welded[0])
	can.queue_free()
	car.global_position += Vector3(0, 0, 20)
	focus["p"] = Vector3(-27, 2, 175 + 64.0 * 9)
	w.pump(focus["p"])
	await process_frame
	focus["p"] = pl.global_position            # in the game the focus follows the player, who teleports with the load
	var msg := Save.apply(back, pl, w)
	await physics_frame
	await physics_frame
	check(msg == "", "load reports success (%s)" % msg)
	check(pl.coins == 42 and absf(pl.health - 55.0) < 0.01, "coins and health are restored")
	check(pl.arsenal.guns.size() == 1 and pl.arsenal.gun()["id"] == "glock17" and pl.arsenal.gun()["mag"] == 9 and pl.arsenal.reserve["ammo_glock"] == 20, "weapons, magazine and reserve ammo are restored")
	var car2: Vehicle = null
	for v in get_nodes_in_group("vehicles"):
		if v.name == "SaveTestFiat":
			car2 = v
	check(car2 != null and car2.parts.size() >= 8, "the Fiat is back with its parts (%d)" % (car2.parts.size() if car2 else -1))
	check(absf(car2.slot_fluid("tank").amount - 7.5) < 0.05 and car2.slot_fluid("tank").type == "gasoline" and absf(car2.slot_fluid("engine").amount - 2.5) < 0.05, "its fluids are restored")
	check(welded_ok and car2.welded.size() == 1 and absf(car2.mass - mass_before) < 0.5, "welded cargo is back and the live mass matches (%.1f vs %.1f kg)" % [car2.mass, mass_before])
	check(car2.windows_broken and car2.paint_idx == 1, "windows stay broken and the paint colour is kept")
	check(car2.global_position.distance_to(_on_road(185.0, 0.0, 0.9)) < 3.0, "the Fiat is where it was saved")
	var cans := 0
	for n in get_nodes_in_group("parts"):
		var p := n as Part
		if p.part_id == "gascan" and absf(p.fluid_amount - 3.5) < 0.01 and not p.is_queued_for_deletion():
			cans += 1
	check(cans == 1, "the loose jerry can with 3.5 L is back exactly once")
	var evs := 0
	for v in get_nodes_in_group("vehicles"):
		if String(v.name).begins_with("Fiat_ev_fiat"):
			evs += 1
	check(evs == 1, "the electric Fiat was restored in place, not duplicated")
	check(pl.global_position.distance_to(_on_road(170.0, 1.5, 0.4)) < 2.0, "the player stands where they saved")
	check((w.loot_taken["r0"] as Array).has(slot) and w.specials_done.has("r0") and w.pump_state.size() == pumps_before.size(), "world persistence dictionaries are restored")
	focus["p"] = Vector3(-27, 2, 175)
	for i in 6:
		w.pump(focus["p"])
		await process_frame
	check(w.bld_nodes.has("r0") and not (w.loot_live["r0"] as Dictionary).has(slot), "the building rebuilds without the item that was taken")
	if zl.size() > 0:
		check((w.zombies_killed["r0"] as Array).size() == 1 and (w.zombie_live["r0"] as Array).size() == zl.size() - 1, "the killed zombie stays dead")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
