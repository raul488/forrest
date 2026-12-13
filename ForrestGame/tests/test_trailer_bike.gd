extends SceneTree
## Trailer hitch + bicycle assembly/riding:
##   godot --headless --path ForrestGame --fixed-fps 60 -s tests/test_trailer_bike.gd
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
	Input.action_release("steer_right")
	print("== %d passed, %d failed" % [passes, fails])
	quit(1 if fails > 0 else 0)

func _ground(at: Vector3) -> float:
	var g := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(600, 1, 600)
	cs.shape = bs
	g.add_child(cs)
	g.position = at + Vector3(0, -0.5, 0)
	root.add_child(g)
	return at.y

func _car(pos: Vector3, nm: String) -> Vehicle:
	var car := Vehicle.new()
	car.name = nm
	car.start_assembled = true
	car.engine_on = true
	car.position = pos
	root.add_child(car)
	return car

func _settle(n: int) -> void:
	for i in n:
		await physics_frame

func _run() -> void:
	var gy := _ground(Vector3(5000, 0, 5000))
	# ------------------------------------------------------------ trailer
	var car := _car(Vector3(5000, 0.8, 5000), "TowCar")
	var solo := _car(Vector3(5040, 0.8, 5000), "SoloCar")
	var tr := Part.create("trailer")
	check(tr is Trailer, "Part.create('trailer') builds a Trailer")
	tr.position = Vector3(5000, 2.0, 5030)
	root.add_child(tr)
	await _settle(60)
	check(tr.global_position.y > gy + 0.22 and tr.global_position.y < gy + 0.5, "trailer rests on its wheels (deck %.2f m above ground)" % (tr.global_position.y - gy))
	check((tr as Trailer).nearest_hitch() == null, "far from every car nothing can be hitched")
	# bring the drawbar tip to the towing car's bumper
	tr.global_transform = car.global_transform * Transform3D(Basis(), Vehicle.HITCH_LOCAL - Trailer.BALL + Vector3(0, 0.1, 0.5))
	check((tr as Trailer).nearest_hitch() == car, "drawbar tip near the bumper finds the car")
	(tr as Trailer).hitch(car)
	check(car.trailer == tr and (tr as Trailer).hitched_to == car, "hitched: car.trailer and trailer.hitched_to set")
	await _settle(90)
	var gap0 := car.global_position.distance_to(tr.global_position)
	check(gap0 > 2.8 and gap0 < 3.8, "trailer sits ~3.2 m behind the car (%.2f m)" % gap0)
	# drive both cars the same way; only one tows
	car.throttle = 1.0
	solo.throttle = 1.0
	await _settle(300)
	var gap1 := car.global_position.distance_to(tr.global_position)
	var moved := absf(car.global_position.z - 5000.0)
	check(moved > 8.0, "towing car drove %.1f m" % moved)
	check(absf(gap1 - gap0) < 1.0, "trailer followed the car (gap %.2f -> %.2f)" % [gap0, gap1])
	check(absf(tr.global_position.x - car.global_position.x) < 1.5, "trailer tracks behind, not sideways (dx %.2f)" % (tr.global_position.x - car.global_position.x))
	check(tr.global_transform.basis.y.y > 0.9, "trailer stays upright")
	check(solo.linear_velocity.length() > car.linear_velocity.length(), "the towing car is slower than the same car solo (%.2f vs %.2f m/s)" % [car.linear_velocity.length(), solo.linear_velocity.length()])
	car.throttle = 0.0
	solo.throttle = 0.0
	(tr as Trailer).on_grab()
	check(car.trailer == null and (tr as Trailer).joint == null, "grabbing the trailer unhitches it")

	# ------------------------------------------------------------ bicycle
	var by := _ground(Vector3(7000, 0, 7000))
	var bike := Part.create("bike_frame") as Bike
	check(bike != null, "Part.create('bike_frame') builds a Bike")
	bike.position = Vector3(7000, 1.5, 7000)
	root.add_child(bike)
	await _settle(40)
	var m0 := bike.mass
	var rim := Part.create("bike_rim")
	rim.position = Vector3(7000, 5.0, 7010)        # far away
	root.add_child(rim)
	check(bike.fit_slot(rim) == "", "a rim far from the frame fits nowhere")
	rim.global_position = bike.to_global(Bike.SLOTS["front"])
	check(bike.fit_slot(rim) == "front", "a rim at the front axle fits the front slot")
	var tyre := Part.create("bike_tyre")
	tyre.position = Vector3(7000, 5.0, 7010)
	root.add_child(tyre)
	tyre.global_position = bike.to_global(Bike.SLOTS["front"])
	check(bike.fit_slot(tyre) == "", "a tyre will not go on a bare slot (rim first)")
	var msg := bike.fit("front", rim)
	check(int(bike.extra["front"]) == 1 and msg.find("front") >= 0, "rim fitted on the front wheel ('%s')" % msg)
	check(bike.fit_slot(tyre) == "front", "now the tyre fits the front slot")
	bike.fit("front", tyre)
	bike.fit("rear", rim)
	check(not bike.complete(), "front done, rear has only a rim: not complete")
	msg = bike.fit("rear", tyre)
	check(bike.complete() and bike.is_in_group("bikes_ready"), "all four wheel parts fitted: complete ('%s')" % msg.substr(0, 40))
	check(bike.mass > m0 + 3.0, "fitted wheels add mass (%.1f -> %.1f kg)" % [m0, bike.mass])
	var st := bike.get_state()
	var b2 := Part.create("bike_frame") as Bike
	b2.position = Vector3(7030, 1.5, 7000)
	root.add_child(b2)
	b2.set_state(st)
	check(b2.complete(), "wheel fitting survives get_state/set_state (save/load)")
	b2.queue_free()
	# stands on its own
	bike.global_position = Vector3(7000, by + 1.0, 7000)
	bike.rotation = Vector3(0.3, 0.0, 0.25)
	bike.linear_velocity = Vector3.ZERO
	bike.angular_velocity = Vector3.ZERO
	await _settle(150)
	check(bike.global_transform.basis.y.y > 0.97, "riderless bike rights itself and stands (up.y %.3f)" % bike.global_transform.basis.y.y)
	check(bike.global_position.y > by + 0.15 and bike.global_position.y < by + 0.45, "frame hangs at bottom-bracket height (%.2f m)" % (bike.global_position.y - by))
	# ride it
	var pl := Player.new()
	pl.position = Vector3(7000, by + 0.1, 7001.5)
	root.add_child(pl)
	await _settle(5)
	pl.mount_bike(bike)
	check(pl.riding == bike and bike.rider == pl and not pl.visible, "Q-mounting hides the player and seats them on the bike")
	check(bike.mass > m0 + 70.0, "rider weight adds to the bike's mass (%.1f kg)" % bike.mass)
	var start := bike.global_position
	Input.action_press("accelerate")
	await _settle(210)
	var fwd := -bike.global_transform.basis.z
	var v := bike.linear_velocity.dot(fwd)
	check(v > 3.0, "pedalling accelerates the bike (%.1f m/s)" % v)
	check(bike.global_transform.basis.y.y > 0.95, "bike stays upright while pedalling (%.3f)" % bike.global_transform.basis.y.y)
	check(start.distance_to(bike.global_position) > 8.0, "it covered %.1f m" % start.distance_to(bike.global_position))
	var h0 := atan2(fwd.x, fwd.z)
	Input.action_press("steer_right")
	await _settle(120)
	Input.action_release("steer_right")
	var f2 := -bike.global_transform.basis.z
	var turned := absf(wrapf(atan2(f2.x, f2.z) - h0, -PI, PI))
	check(turned > deg_to_rad(15.0), "steering turns the bike (%.0f deg)" % rad_to_deg(turned))
	check(bike.global_transform.basis.y.y > 0.9, "still upright after the turn")
	Input.action_release("accelerate")
	pl.dismount_bike()
	check(pl.riding == null and bike.rider == null and pl.visible, "dismounting returns the player to foot")
	check(bike.mass < m0 + 20.0, "rider weight is gone again (%.1f kg)" % bike.mass)
