extends SceneTree
## Day/night clock, sun, headlights and flashlight:
##   godot --headless --path ForrestGame --fixed-fps 60 -s tests/test_daynight.gd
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

func _run() -> void:
	var dn := DayNight.new()
	dn.running = false
	root.add_child(dn)
	await process_frame
	check(DayNight.current == dn, "DayNight.current points at the live instance")
	check(dn.is_in_group("daynight"), "clock is findable through group 'daynight'")

	dn.set_time(12.0)
	check(not dn.is_night(), "noon is not night")
	check(dn.sun_height() > 0.6, "sun is high at noon (%.2f)" % dn.sun_height())
	check(dn.sun.light_energy > 0.5, "sun light energy at noon > 0.5 (%.2f)" % dn.sun.light_energy)
	check(dn.night_factor() < 0.05, "night factor ~0 at noon")
	check(dn.clock_text().begins_with("12:00"), "clock text shows noon: '%s'" % dn.clock_text())

	dn.set_time(0.0)
	check(dn.is_night(), "midnight is night")
	check(dn.sun_height() < -0.3, "sun is below the horizon at midnight (%.2f)" % dn.sun_height())
	check(dn.sun.light_energy < 0.05 or not dn.sun.visible, "no sunlight at midnight (%.2f)" % dn.sun.light_energy)
	check(dn.night_factor() > 0.9, "night factor ~1 at midnight")
	check(dn.lamps_on, "street lamps are on at night")
	check(dn.moon.light_energy > 0.05 and dn.moon.visible, "moon lights the night")

	dn.set_time(99.0)
	check(dn.time_of_day < 24.0, "set_time clamps to under 24 h")
	dn.set_time(-5.0)
	check(dn.time_of_day == 0.0, "set_time clamps negatives to 0")

	dn.set_time(23.5)
	var d0 := dn.day
	dn.time_scale = 1.0
	dn.advance(dn.day_length_s * 0.05)       # +1.2 h -> wraps past midnight
	check(dn.day == d0 + 1, "day counter increments after midnight (%d -> %d)" % [d0, dn.day])
	check(absf(dn.time_of_day - 0.7) < 0.05, "time wraps to ~0.7 h (%.3f)" % dn.time_of_day)
	dn.advance(dn.day_length_s / 24.0)
	check(absf(dn.time_of_day - 1.7) < 0.05, "one game hour takes day_length/24 seconds")

	# progressive dusk: night factor grows monotonically between 17:00 and 23:00
	var prev := -1.0
	var mono := true
	for h in [17.0, 18.0, 19.0, 20.0, 21.0, 22.0, 23.0]:
		dn.set_time(h)
		if dn.night_factor() < prev - 0.001:
			mono = false
		prev = dn.night_factor()
	check(mono, "night factor rises monotonically through the evening")

	# lamp registration follows the clock
	var lamp := OmniLight3D.new()
	root.add_child(lamp)
	dn.set_time(12.0)
	dn.register_lamp(lamp)
	check(not lamp.visible, "registered lamp is off by day")
	dn.set_time(1.0)
	check(lamp.visible, "registered lamp switches on at night")

	# ------------------------------------------------------------ headlights
	var car := Vehicle.new()
	car.name = "LightTestFiat"
	car.start_assembled = true
	car.position = Vector3(3000, 2, 3000)
	var ground := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(200, 1, 200)
	cs.shape = bs
	ground.add_child(cs)
	ground.position = Vector3(3000, 0.5, 3000)
	root.add_child(ground)
	root.add_child(car)
	for i in 30:
		await physics_frame
	check(not car.headlights_on, "headlights start off")
	check(car.battery_frac() > 0.0, "assembled Fiat has a charged battery (%.2f)" % car.battery_frac())
	var msg := car.toggle_headlights()
	check(car.headlights_on and msg == "Headlights on", "H turns the headlights on ('%s')" % msg)
	var spots := 0
	var spots_lit := 0
	for ch in car.get_children():
		if ch is SpotLight3D:
			spots += 1
			if ch.visible:
				spots_lit += 1
	check(spots == 2 and spots_lit == 2, "two lit spot lights on the car (%d/%d)" % [spots_lit, spots])
	var hm := car._light_material("head", "Headlight")
	check(hm != null and hm.emission_enabled, "headlight glass material glows")
	var other := Vehicle.new()
	other.start_assembled = true
	other.position = Vector3(3010, 2, 3000)
	root.add_child(other)
	for i in 10:
		await physics_frame
	var om := other._light_material("head", "Headlight")
	check(om != null and om != hm and not om.emission_enabled, "a second car's headlight glass stays dark (own material copy)")
	other.queue_free()

	car.brake_input = 1.0
	await process_frame
	await process_frame
	var bm := car._light_material("brake", "Brake_Lights")
	check(bm != null and bm.emission_energy_multiplier > 1.5, "brake lights glow brighter while braking")
	car.brake_input = 0.0
	await process_frame
	await process_frame
	check(bm.emission_energy_multiplier < 1.5, "brake lights dim again when released")

	msg = car.toggle_headlights()
	check(not car.headlights_on and msg == "Headlights off", "H again turns them off")
	spots_lit = 0
	for ch in car.get_children():
		if ch is SpotLight3D and ch.visible:
			spots_lit += 1
	check(spots_lit == 0, "spot lights hidden when off")

	car.set_battery_charge(0.0)
	msg = car.toggle_headlights()
	check(not car.headlights_on and msg.find("battery") >= 0, "a flat battery refuses the headlights ('%s')" % msg)

	# ------------------------------------------------------------ flashlight
	var pl := Player.new()
	pl.position = Vector3(3040, 2, 3040)
	root.add_child(pl)
	await physics_frame
	check(pl.flashlight != null and not pl.flashlight.visible, "player has a flashlight, off by default")
	check(pl.flashlight.get_parent() == pl.cam, "flashlight is attached to the camera (follows where you look)")
	var ev := InputEventAction.new()
	ev.action = "flashlight"
	ev.pressed = true
	pl._unhandled_input(ev)
	check(pl.flashlight.visible, "L turns the flashlight on")
	pl._unhandled_input(ev)
	check(not pl.flashlight.visible, "L again turns it off")
	check(InputMap.has_action("headlights") and InputMap.has_action("flashlight"), "H and L are in the input map")
