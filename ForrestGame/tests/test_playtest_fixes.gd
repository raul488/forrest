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

	print("DONE fails=%d" % fails)
	quit(1 if fails > 0 else 0)
