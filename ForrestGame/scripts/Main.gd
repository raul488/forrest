extends Node3D
## Test arena (Phases 1-2): flat ground + bumps, Fiat, loose parts, player.
## Debug args (after `--`): --shot=/path.png --shot-at=S --demo=drive|turn|still|parts|weld (still = assembled car parked, engine idling) --mass=KG
##   --cam-yaw=DEG --cam-pitch=DEG --cam-dist=M (chase cam) --assembled
##   --time=HH.H (start hour, default 9; demos default to a frozen noon) --day-speed=N (clock multiplier, 0 = frozen)
##   --pos=x,y,z --yaw=DEG --pitch=DEG (start view) --no-fog --hover (aerial shots) --no-hud

var vehicle: Vehicle
var player: Player
var cam: ChaseCam
var hud_label: Label
var t := 0.0
var shot_path := ""
var shot_at := 3.0
var demo := ""
var assembled := false
var arena_mode := false
var house: StarterHouse
var start_pos := Vector3.INF
var start_yaw := 0.0
var start_pitch := 0.0
var has_view := false
var flat_mode := false          # --flat: old infinite flat ground, no streamed world (debug)
var world: World
var combat_fire := false
var bike_demo := false     # --bike: the yard bicycle comes fully assembled (screenshots)
var lights_demo := false   # --lights: flashlight + headlights on (night screenshots)
var _fired := false
var daynight: DayNight
var start_time := -1.0
var day_speed := -1.0
var no_fog := false                    # debug: aerial screenshots of the streamed world
var hover := false                     # debug: the player hangs at --pos (no physics), for aerial shots
var no_hud := false                    # debug: screenshots without the HUD

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="): shot_path = a.substr(7)
		elif a.begins_with("--shot-at="): shot_at = float(a.substr(10))
		elif a.begins_with("--demo="): demo = a.substr(7)
		elif a == "--assembled": assembled = true
		elif a.begins_with("--time="): start_time = float(a.substr(7))
		elif a.begins_with("--day-speed="): day_speed = float(a.substr(12))
		elif a == "--arena": arena_mode = true
		elif a == "--lights": lights_demo = true
		elif a == "--bike": bike_demo = true
		elif a == "--flat": flat_mode = true
		elif a == "--no-fog": no_fog = true
		elif a == "--hover": hover = true
		elif a == "--no-hud": no_hud = true
		elif a.begins_with("--pos="):
			var c := a.substr(6).split(",")
			start_pos = Vector3(float(c[0]), float(c[1]), float(c[2]))
		elif a.begins_with("--yaw="): start_yaw = deg_to_rad(float(a.substr(6))); has_view = true
		elif a.begins_with("--pitch="): start_pitch = deg_to_rad(float(a.substr(8))); has_view = true
	_build_env()
	if demo == "gallery":
		_gallery()
		return
	if demo == "combat":
		_combat()
		return
	if demo in ["drive", "turn", "still", "parts", "weld"]:
		arena_mode = true
	if not arena_mode:
		_start_house()
		return
	_build_arena()
	vehicle = Vehicle.new()
	vehicle.name = "Fiat126p"
	vehicle.start_assembled = assembled or demo in ["drive", "turn", "still"]
	vehicle.engine_on = vehicle.start_assembled and demo in ["drive", "turn", "still"]
	add_child(vehicle)
	vehicle.position = Vector3(0, 0.75, 0)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--mass="):
			vehicle.cargo_mass = float(a.substr(7))
			vehicle.recompute_mass()
		elif a.begins_with("--panels="):   # debug: mount both doors and the hood, opened by this fraction
			for slot in ["door_L", "door_R", "hood"]:
				vehicle.mount(slot, "hood_fiat" if slot == "hood" else "door_fiat", {"extra": {"open": float(a.substr(9))}})
		elif a.begins_with("--car-y="):    # debug: hold the car up in the air (underside screenshots)
			vehicle.position.y = float(a.substr(8))
			vehicle.freeze = true
	if demo in ["drive", "turn", "still"]:
		vehicle.control_from_input = false
		cam = ChaseCam.new()
		add_child(cam)
		cam.activate(vehicle)
		for a in OS.get_cmdline_user_args():
			if a.begins_with("--cam-yaw="): cam.yaw_off = deg_to_rad(float(a.substr(10))); cam.locked = true
			elif a.begins_with("--cam-pitch="): cam.pitch = deg_to_rad(float(a.substr(12)))
			elif a.begins_with("--cam-dist="): cam.dist = float(a.substr(11))
		var layer := CanvasLayer.new()
		add_child(layer)
		hud_label = Label.new()
		hud_label.position = Vector2(12, 8)
		layer.add_child(hud_label)
	else:
		_spawn_loose_parts()
		player = Player.new()
		player.name = "Player"
		add_child(player)
		player.position = Vector3(0, 0.1, 6)
		if demo == "":
			player.hud.show_toast("F1 for controls. Assemble the Fiat: carry parts to it and press E on a green ghost.", 8.0)

## One of every building type on flat ground, 70 m apart along +X (debug: --demo=gallery --pos=x,y,z --yaw= --pitch=).
func _gallery() -> void:
	WorldGen.setup(Game.world_seed)
	_build_arena()
	var ids: Array = BuildingData.TYPES.keys()
	for i in ids.size():
		var t: Dictionary = BuildingData.TYPES[ids[i]]
		var pl := {"id": "g%d" % i, "type": ids[i], "x": i * 70.0, "z": 0.0, "q": 0, "yaw": 0.0, "hx": float(t["w"]) * 0.5, "hz": float(t["d"]) * 0.5,
			"sy": 0.0, "foundation": "leafy_grass", "seed": 5000 + i, "blend": 6.0, "roadside": false, "loot_n": int(t["loot"][0]), "zombies_n": 2}
		var res := BuildingGen.build(pl)
		var root: Node3D = res["root"]
		root.position = Vector3(pl["x"], 0, 0)
		add_child(root)
		var slots: Array = res["slots"]
		for j in slots.size():
			var part := Loot.roll_slot(pl, j)
			add_child(part)
			part.global_position = root.global_transform * (slots[j] as Vector3)
		for tm: Terminal in res["terminals"]:
			tm.world = self
		for sp: Dictionary in res["specials"]:
			var v := Vehicle.new()
			v.start_assembled = true
			add_child(v)
			v.global_position = root.global_transform * (sp["pos"] as Vector3)
			v.rotation.y = PI + float(sp["yaw"])
		print("gallery ", i, " ", ids[i], " x=", i * 70, " slots=", slots.size(), " shapes=", (res["root"] as Node).get_child(0).get_child_count())
	player = Player.new()
	player.name = "Player"
	add_child(player)
	player.position = start_pos if start_pos != Vector3.INF else Vector3(0, 0.1, 20)
	player.yaw = start_yaw
	player.rotation.y = start_yaw
	player.pitch = start_pitch
	player.head.rotation.x = start_pitch
	vehicle = Vehicle.new()
	vehicle.start_assembled = false
	add_child(vehicle)
	vehicle.position = Vector3(0, 0.75, 400)

## Debug: every weapon + ammo and a few zombies in the arena (--demo=combat --equip=N --fire).
func _combat() -> void:
	_build_arena()
	player = Player.new()
	player.name = "Player"
	add_child(player)
	player.position = Vector3(0, 0.1, 0)
	player.yaw = start_yaw
	player.rotation.y = start_yaw
	player.pitch = start_pitch
	player.head.rotation.x = start_pitch
	for id in ["glock17", "remington870", "revolver", "scorpion", "rpg", "sledgehammer"]:
		player.arsenal.add_weapon(Part.create(id))
	for a: String in Data.AMMO:
		player.arsenal.reserve[a] = 40
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--equip="): player.arsenal.select(int(a.substr(8)))
		elif a == "--fire": combat_fire = true
		elif a.begins_with("--swing="): player.arsenal.swing_hold = float(a.substr(8))
	var spots := [Vector3(-2, 0.1, -6), Vector3(1.5, 0.1, -11), Vector3(-4, 0.1, -20), Vector3(3, 0.1, -32), Vector3(0, 0.1, -50)]
	for i in spots.size():
		var z := Zombie.new()
		z.variant = i + 1
		z.position = spots[i]
		z.home = spots[i]
		add_child(z)

func _start_house() -> void:
	house = StarterHouse.new()
	house.name = "StarterHouse"
	add_child(house)
	house.build(flat_mode)
	vehicle = house.vehicle
	player = Player.new()
	player.name = "Player"
	add_child(player)
	player.spawn_point = house.spawn_point
	player.spawn_yaw = house.spawn_yaw
	player.position = start_pos if start_pos != Vector3.INF else house.spawn_point
	player.yaw = start_yaw if has_view else house.spawn_yaw
	player.pitch = start_pitch
	player.rotation.y = player.yaw
	player.head.rotation.x = player.pitch
	if not flat_mode:
		world = World.new()
		world.name = "World"
		world.world_seed = Game.world_seed
		add_child(world)
		world.focus_fn = func() -> Vector3: return player.seated.global_position if player.seated != null else player.global_position
		world.preload_near(player.position)
		_enable_fog()
	if hover:
		player.set_physics_process(false)
	if no_hud:
		player.hud.visible = false
	if demo == "":
		player.hud.show_toast("You wake up in the Starter House. F1 = controls, F5 save, F9 load, F2 credits. Build the Fiat in the garage (west).", 9.0)

## Safety net: a loose part that has slipped under the ground (through a floor or the terrain) is put back on top,
## so it can't vanish. Only the starter-house basement lies below the ground on purpose.
func _rescue_fallen() -> void:
	for n in get_tree().get_nodes_in_group("parts"):
		var p := n as Part
		if p == null or p.carried or p.freeze or p.global_position.y > 2.0:
			continue
		var pos := p.global_position
		if house != null:
			var hl := house.to_local(pos)
			if StarterHouse.PIT.has_point(Vector2(hl.x, hl.z)) and hl.y > -3.5:
				continue
		var ground := WorldGen.height(pos.x, pos.z) if world != null else 0.0
		if pos.y < ground - 0.5:
			p.linear_velocity = Vector3.ZERO
			p.angular_velocity = Vector3.ZERO
			p.global_position = Vector3(pos.x, maxf(ground, 0.0) + 1.0, pos.z)

func _enable_fog() -> void:
	daynight.fog_enabled = not no_fog   # depth fog 120-400 m by day, colour/thickness follow the time of day

func _physics_process(dt: float) -> void:
	t += dt
	if Engine.get_physics_frames() % 30 == 0:
		_rescue_fallen()
	if world != null and player != null:
		player.hud.set_distance(world.distance)
	if daynight != null and player != null:
		player.hud.set_clock(daynight.clock_text())
	if bike_demo and t > 0.2 and t < 0.3:
		for b in get_tree().get_nodes_in_group("bikes"):
			b.extra["front"] = 2
			b.extra["rear"] = 2
			b._refresh()
	if lights_demo and t > 0.6 and t < 0.7:
		if player != null and player.flashlight != null:
			player.flashlight.visible = true
		if vehicle != null and not vehicle.headlights_on:
			vehicle.toggle_headlights()
	if combat_fire and not _fired and t > 1.0:
		_fired = true
		player.arsenal.fire()
	if demo == "drive":
		vehicle.throttle = 1.0
	elif demo == "turn":
		vehicle.throttle = 1.0
		vehicle.steer_input = 1.0 if t > 2.0 else 0.0
	elif demo == "weld" and player != null and t > 0.5 and not _welded_once:
		_welded_once = true
		var p := Part.create("cargo_crate")
		add_child(p)
		p.global_position = vehicle.global_position + Vector3(0.2, 1.0, 0.3)
		await get_tree().physics_frame
		vehicle.weld(p)

var _welded_once := false

func _process(_dt: float) -> void:
	if hud_label != null:
		var v := vehicle
		hud_label.text = "%d km/h  rpm %d  gear %d\nmass %.0f kg   steer %.1f deg (lock %.1f)\ntop: rev %.1f  aero %.1f  -> %.1f km/h" % [
			absf(v.speed_kmh()), v.rpm, v.gear + 1, v.mass, rad_to_deg(v.steer_angle), rad_to_deg(v.steer_lock()),
			v.rev_limit(v.ratios().size() - 1), v.aero_limit(), v.top_speed_kmh()]
	if shot_path != "" and t >= shot_at:
		get_viewport().get_texture().get_image().save_png(shot_path)
		print("shot saved ", shot_path)
		shot_path = ""
		get_tree().quit()

func _spawn_loose_parts() -> void:
	var ids := ["eng_fiat650", "gb_fiat4", "rad_low", "bat_small", "tank_fiat", "seat_front", "seat_back",
		"tyre_fiat", "tyre_fiat", "tyre_fiat", "tyre_fiat", "gascan", "oilcan", "bigcan", "cargo_crate", "box", "pallet",
		"eng_diesel", "tyre_off"]
	for i in ids.size():
		var p := Part.create(ids[i])
		add_child(p)
		p.position = Vector3(-7 + (i % 10) * 1.4, 0.6 + (i / 10) * 0.8, 3.5 + (i / 10) * 1.5)

## Sun, moon, sky, ambient and fog all come from DayNight. World mode runs the clock (default 09:00);
## the demos (gallery / combat / arena) default to a frozen noon unless --time / --day-speed say otherwise.
func _build_env() -> void:
	var world_mode := demo == "" and not arena_mode
	daynight = DayNight.new()
	daynight.name = "DayNight"
	daynight.time_of_day = start_time if start_time >= 0.0 else (9.0 if world_mode else 12.0)
	daynight.time_scale = day_speed if day_speed >= 0.0 else 1.0
	daynight.running = day_speed != 0.0 and (world_mode or day_speed > 0.0)
	add_child(daynight)

func _checker() -> ImageTexture:
	var img := Image.create(64, 64, false, Image.FORMAT_RGB8)
	for y in 64:
		for x in 64:
			var c := 0.36 if ((x / 32) + (y / 32)) % 2 == 0 else 0.30
			img.set_pixel(x, y, Color(c * 0.8, c, c * 0.7))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

func _box(pos: Vector3, size: Vector3, rot := Vector3.ZERO, col := Color(0.6, 0.5, 0.35)) -> void:
	var b := StaticBody3D.new()
	b.collision_layer = Data.L_WORLD
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	b.add_child(cs)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mi.material_override = mat
	b.add_child(mi)
	b.position = pos
	b.rotation_degrees = rot
	add_child(b)

func _build_arena() -> void:
	var g := StaticBody3D.new()
	g.collision_layer = Data.L_WORLD
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(4000, 2, 4000)
	cs.shape = bs
	cs.position.y = -1
	g.add_child(cs)
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(4000, 4000)
	mi.mesh = pm
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = _checker()
	mat.uv1_scale = Vector3(1000, 1000, 1)
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mi.material_override = mat
	g.add_child(mi)
	add_child(g)
	for i in 5:
		_box(Vector3(0, 0.03, -40 - i * 12), Vector3(8, 0.12, 0.6))
	_box(Vector3(6, 0.5, -130), Vector3(5, 0.2, 12), Vector3(-12, 0, 0), Color(0.5, 0.5, 0.6))

# ------------------------------------------------------------------ save / load / credits (F5 / F9 / F2)
var credits: Credits

func _unhandled_input(e: InputEvent) -> void:
	if not (e is InputEventKey and e.pressed and not e.echo) or player == null:
		return
	match (e as InputEventKey).physical_keycode:
		KEY_F2:
			if credits == null:
				credits = Credits.new()
				add_child(credits)
			credits.toggle()
		KEY_F5:
			if world != null:
				player.hud.show_toast("Game saved" if Save.save_game(player, world) else "Could not write the save file", 2.0)
		KEY_F9:
			if world != null:
				var msg := Save.apply(Save.read(), player, world)
				player.hud.show_toast("Game loaded" if msg == "" else msg, 3.0)

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and world != null and player != null and demo == "":
		Save.save_game(player, world)               # the next F9 continues from where you left the game
