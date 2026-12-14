class_name World
extends Node3D
## Infinite world streamer. Terrain/prop data is generated on worker threads from WorldGen (pure functions of
## seed + chunk coords) and instantiated here on the main thread.
##  - terrain mesh per 64 m chunk is PERMANENT (until a very large cache cap); its collider + props are pooled
##  - the road is built in 64 m slabs well AHEAD of the terrain and freed far behind
##  - massive landmarks (tunnel rocks, log arches) are spawned 800 m around the focus, beyond terrain range

const R_TERRAIN := 5
const R_DETAIL := 4
const R_COLLIDE := 2
const R_BUILD := 3
const R_ROAD := 10
const ROAD_KEEP := 13
const TERRAIN_CAP := 2200
const MAX_PENDING := 3
const LANDMARK_RANGE := 800.0
const BUILD_BUDGET_US := 7000

var world_seed := 126126               # Main copies Game.world_seed here (autoloads are not visible to -s test scripts)
var focus_fn: Callable                 # () -> Vector3, world position the streaming follows
var sync_mode := false                 # tests: generate + build everything inline
var chunks := {}                       # Vector2i -> record Dictionary
var pending := {}
var ready_data: Array = []
var task_ids: Array = []
var mutex := Mutex.new()
var roads := {}
var landmarks := {}
var loot_taken := {}                   # building id -> Array[int] slots already taken (persisted in saves)
var loot_live := {}                    # building id -> {slot: Part} items currently spawned from the table
var specials_done := {}                # building id -> true once its vehicle was spawned
var pump_state := {}                   # pump key -> {"left": litres}
var bld_nodes := {}                    # building id -> built root Node3D
var zombies_killed := {}              # building id -> Array[int] spawn indices that were killed (stay dead)
var zombie_live := {}                 # building id -> Array[Zombie]
var zombie_spawns := {}                # building id -> Array[Vector3] world positions (Phase 6 consumes)
var distance := 0.0                    # path length travelled by the focus (the score)
var last_focus := Vector3.INF
var terrain_mat: ShaderMaterial
var water_mat: Material
var water_mesh: PlaneMesh
var focus_chunk := Vector2i(1 << 30, 1 << 30)
var _tick := 0.0
var stats := {"built": 0, "freed": 0}
static var _warm: Array[Resource] = [] # loaded models, held so they stay in the resource cache

func _ready() -> void:
	_ensure_setup()
	_warm_models()

## Part, weapon and zombie models load once while the game boots. Without this the first building that rolls loot
## loads them on the main thread mid-drive (a 0.4 s stall at the gas station, 1.1 s at the first radio station).
## (A background load on the worker pool starved terrain generation and could deadlock with a main-thread load().)
func _warm_models() -> void:
	if not _warm.is_empty():
		return
	for f in ResourceLoader.list_directory("res://assets/parts"):
		if f.ends_with(".glb"):
			var r := load("res://assets/parts/" + f)
			if r != null:
				_warm.append(r)

func _ensure_setup() -> void:
	if terrain_mat != null:
		return
	WorldGen.setup(world_seed)
	terrain_mat = WorldMats.terrain()
	water_mat = WorldMats.water()
	water_mesh = PlaneMesh.new()
	water_mesh.size = Vector2(WorldGen.CHUNK, WorldGen.CHUNK)

func _exit_tree() -> void:
	for id in task_ids:
		WorkerThreadPool.wait_for_task_completion(id)
	task_ids.clear()

func focus_pos() -> Vector3:
	return focus_fn.call() if focus_fn.is_valid() else Vector3.ZERO

# ------------------------------------------------------------------ per-frame
func _physics_process(_dt: float) -> void:
	var f := focus_pos()
	if last_focus != Vector3.INF:
		var step := f.distance_to(last_focus)
		if step < 30.0:                  # ignore teleports (respawn, load)
			distance += step
	last_focus = f

func _process(dt: float) -> void:
	pump(focus_pos(), dt)

## Synchronously build the chunks around `f` (radius r chunks) so the player never spawns above nothing.
func preload_near(f: Vector3, r := 1) -> void:
	_ensure_setup()
	var fc := Vector2i(floori(f.x / WorldGen.CHUNK), floori(f.z / WorldGen.CHUNK))
	for dz in range(-r, r + 1):
		for dx in range(-r, r + 1):
			_make_chunk(WorldGen.generate_chunk(fc.x + dx, fc.y + dz))

## One streaming step. In sync_mode everything inside the radii is generated and built before returning.
func pump(f: Vector3, dt := 0.0) -> void:
	_ensure_setup()
	var fc := Vector2i(floori(f.x / WorldGen.CHUNK), floori(f.z / WorldGen.CHUNK))
	var t0 := Time.get_ticks_usec()
	_collect_ready(t0)
	if fc != focus_chunk or sync_mode:
		focus_chunk = fc
		_request_terrain(fc)
	if sync_mode:
		_collect_ready(0)
	_tick += dt
	if _tick > 0.2 or sync_mode:
		_tick = 0.0
		_maintain(fc, f, t0)
	_roads(f, t0)
	_landmarks(f, t0)

func _request_terrain(fc: Vector2i) -> void:
	var need: Array = []
	for dz in range(-R_TERRAIN, R_TERRAIN + 1):
		for dx in range(-R_TERRAIN, R_TERRAIN + 1):
			var d2 := dx * dx + dz * dz
			if d2 > R_TERRAIN * R_TERRAIN + 2:
				continue
			var key := Vector2i(fc.x + dx, fc.y + dz)
			if not chunks.has(key) and not pending.has(key):
				need.append([d2, key])
	need.sort_custom(func(a, b): return a[0] < b[0])
	for e in need:
		if not sync_mode and pending.size() >= MAX_PENDING:
			break
		var key: Vector2i = e[1]
		pending[key] = true
		if sync_mode:
			mutex.lock()
			ready_data.append(WorldGen.generate_chunk(key.x, key.y))
			mutex.unlock()
		else:
			task_ids.append(WorkerThreadPool.add_task(_gen_task.bind(key.x, key.y)))

func _gen_task(cx: int, cz: int) -> void:
	var d := WorldGen.generate_chunk(cx, cz)
	mutex.lock()
	ready_data.append(d)
	mutex.unlock()

func _collect_ready(t0: int) -> void:
	while true:
		mutex.lock()
		var d = ready_data.pop_front() if ready_data.size() > 0 else null
		mutex.unlock()
		if d == null:
			break
		_make_chunk(d)
		if not sync_mode and Time.get_ticks_usec() - t0 > BUILD_BUDGET_US:
			break
	# forget finished worker tasks
	var keep: Array = []
	for id in task_ids:
		if WorkerThreadPool.is_task_completed(id):
			WorkerThreadPool.wait_for_task_completion(id)
		else:
			keep.append(id)
	task_ids = keep

# ------------------------------------------------------------------ terrain chunks
func _make_chunk(d: Dictionary) -> void:
	var key := Vector2i(d["cx"], d["cz"])
	pending.erase(key)
	if chunks.has(key):
		return
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = d["verts"]
	arr[Mesh.ARRAY_NORMAL] = d["norms"]
	arr[Mesh.ARRAY_COLOR] = d["cols"]
	arr[Mesh.ARRAY_TEX_UV] = d["uvs"]
	arr[Mesh.ARRAY_TEX_UV2] = d["uv2s"]
	arr[Mesh.ARRAY_INDEX] = d["idx"]
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var node := Node3D.new()
	node.name = "Chunk_%d_%d" % [key.x, key.y]
	var mi := MeshInstance3D.new()
	mi.name = "Terrain"
	mi.mesh = am
	mi.material_override = terrain_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = (R_TERRAIN + 2.5) * WorldGen.CHUNK
	node.add_child(mi)
	var rec := {"key": key, "tier": -1, "node": node, "mi": mi, "mesh": am, "body": null, "detail": null, "colliders": null,
		"props": d["props"], "plans": d["buildings"], "water": null, "hash": WorldGen.chunk_hash(d) if sync_mode else 0}
	if d["has_water"]:
		var w := MeshInstance3D.new()
		w.name = "Water"
		w.mesh = water_mesh
		w.material_override = water_mat
		w.position = Vector3((key.x + 0.5) * WorldGen.CHUNK, WorldGen.WATER, (key.y + 0.5) * WorldGen.CHUNK)
		w.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.add_child(w)
		rec["water"] = w
	add_child(node)
	chunks[key] = rec
	stats["built"] += 1
	_set_terrain_body(rec, true)

func _set_terrain_body(rec: Dictionary, on: bool) -> void:
	if on and rec["body"] == null:
		var b := StaticBody3D.new()
		b.name = "TerrainBody"
		b.collision_layer = Data.L_WORLD
		b.collision_mask = 0
		var cs := CollisionShape3D.new()
		cs.shape = (rec["mesh"] as ArrayMesh).create_trimesh_shape()
		b.add_child(cs)
		(rec["node"] as Node3D).add_child(b)
		rec["body"] = b
	elif not on and rec["body"] != null:
		(rec["body"] as Node).queue_free()
		rec["body"] = null

func _maintain(fc: Vector2i, f: Vector3, t0: int) -> void:
	# loose parts and vehicles keep the ground under them even when the player is far away
	var keep := {}
	if is_inside_tree():
		for grp in ["vehicles", "parts"]:
			for n in get_tree().get_nodes_in_group(grp):
				var p := (n as Node3D).global_position
				var c := Vector2i(floori(p.x / WorldGen.CHUNK), floori(p.z / WorldGen.CHUNK))
				for dz in range(-1, 2):
					for dx in range(-1, 2):
						keep[Vector2i(c.x + dx, c.y + dz)] = true
	var built_now := 0
	var rebuilt := 0
	for key: Vector2i in chunks.keys():
		var rec: Dictionary = chunks[key]
		var cd := maxi(absi(key.x - fc.x), absi(key.y - fc.y))
		# terrain collider lives only near the focus; the visual mesh is permanent
		if cd <= R_TERRAIN:
			_set_terrain_body(rec, true)
		elif cd > R_TERRAIN + 2 and not keep.has(key):
			_set_terrain_body(rec, false)
		var want_tier := _detail_tier(cd)
		if cd <= R_DETAIL and rec["detail"] == null:
			_build_detail(rec, want_tier)
		elif cd > R_DETAIL + 1 and rec["detail"] != null:
			(rec["detail"] as Node).queue_free()
			rec["detail"] = null
		elif rec["detail"] != null and want_tier > int(rec["tier"]) and (rebuilt < 3 or sync_mode):
			(rec["detail"] as Node).queue_free()         # the chunk came closer: rebuild with the richer LOD set
			rec["detail"] = null
			_build_detail(rec, want_tier)
			rebuilt += 1
		if cd <= R_COLLIDE and rec["colliders"] == null:
			_build_colliders(rec)
		elif cd > R_COLLIDE + 1 and rec["colliders"] != null:
			(rec["colliders"] as Node).queue_free()
			rec["colliders"] = null
		for pl: Dictionary in rec["plans"]:
			if cd <= R_BUILD and not bld_nodes.has(pl["id"]) and (built_now < 1 or sync_mode):
				_build_building(pl)
				built_now += 1
			elif cd > R_BUILD + 1 and bld_nodes.has(pl["id"]):
				_free_building(pl["id"])
		if not sync_mode and Time.get_ticks_usec() - t0 > BUILD_BUDGET_US * 2:
			break
	if chunks.size() > TERRAIN_CAP:
		var keys: Array = chunks.keys()
		keys.sort_custom(func(a: Vector2i, b: Vector2i): return maxi(absi(a.x - fc.x), absi(a.y - fc.y)) > maxi(absi(b.x - fc.x), absi(b.y - fc.y)))
		for i in 200:
			var k: Vector2i = keys[i]
			for pl: Dictionary in chunks[k]["plans"]:
				if bld_nodes.has(pl["id"]):
					_free_building(pl["id"])
			(chunks[k]["node"] as Node).queue_free()
			chunks.erase(k)
			stats["freed"] += 1

## 2 = within 1 chunk of the focus, 1 = 2 chunks away, 0 = farther (see MeshKit.LODS).
func _detail_tier(cd: int) -> int:
	return 2 if cd <= 1 else (1 if cd == 2 else 0)

func _build_detail(rec: Dictionary, tier := 0) -> void:
	var root := Node3D.new()
	root.name = "Props"
	var key: Vector2i = rec["key"]
	var xm := (key.x + 0.5) * WorldGen.CHUNK
	var zm := (key.y + 0.5) * WorldGen.CHUNK
	var cells := 4 if tier >= 1 else 1           # 32 m cells so the visibility ranges act near per-tree distances
	var props: Dictionary = rec["props"]
	if tier >= 1:
		if not rec.has("cover"):
			rec["cover"] = GroundCover.scatter(rec)       # grass tufts / ferns: visual only, not in props or colliders
		props = props.duplicate()
		props.merge(rec["cover"])
	for kind: String in props:
		var a: PackedFloat32Array = props[kind]
		var n := a.size() / 5
		var buckets: Array = []
		for c in cells:
			buckets.append([])
		for i in n:
			var c := 0 if cells == 1 else (1 if a[i * 5] >= xm else 0) + (2 if a[i * 5 + 2] >= zm else 0)
			(buckets[c] as Array).append(i)
		for c in cells:
			var ids: Array = buckets[c]
			if ids.is_empty():
				continue
			for L: Array in MeshKit.lods_for(kind):
				if tier < int(L[3]):
					continue
				var mm := MultiMesh.new()
				mm.transform_format = MultiMesh.TRANSFORM_3D
				mm.mesh = MeshKit.lod_mesh(kind, int(L[0]))
				mm.instance_count = ids.size()
				for j in ids.size():
					var o: int = int(ids[j]) * 5
					var s := a[o + 4]
					mm.set_instance_transform(j, Transform3D(Basis(Vector3.UP, a[o + 3]).scaled(Vector3(s, s, s)), Vector3(a[o], a[o + 1], a[o + 2])))
				var mmi := MultiMeshInstance3D.new()
				mmi.multimesh = mm
				if not MeshKit.own_material(kind):
					mmi.material_override = MeshKit.material()
				mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if MeshKit.KINDS[kind]["shadow"] else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				var far_end := (R_DETAIL + 1.5) * WorldGen.CHUNK
				var vb: float = float(L[1]) if cells > 1 else 0.0
				var ve: float = float(L[2]) if float(L[2]) > 0.0 else far_end
				mmi.visibility_range_begin = vb
				mmi.visibility_range_end = ve
				if cells > 1 and MeshKit.lods_for(kind).size() > 1:
					mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
					mmi.visibility_range_begin_margin = MeshKit.FADE if vb > 0.0 else 0.0
					mmi.visibility_range_end_margin = MeshKit.FADE if float(L[2]) > 0.0 else 0.0
				root.add_child(mmi)
	(rec["node"] as Node3D).add_child(root)
	rec["detail"] = root
	rec["tier"] = tier

func _build_colliders(rec: Dictionary) -> void:
	var body := StaticBody3D.new()
	body.name = "PropColliders"
	body.collision_layer = Data.L_WORLD
	body.collision_mask = 0
	var props: Dictionary = rec["props"]
	for kind: String in props:
		if MeshKit.KINDS[kind]["col"] == "":
			continue
		var a: PackedFloat32Array = props[kind]
		for i in a.size() / 5:
			var o := i * 5
			var sh := MeshKit.shape_for(kind, a[o + 4])
			var cs := CollisionShape3D.new()
			cs.shape = sh["shape"]
			cs.position = Vector3(a[o], a[o + 1] + float(sh["off"]), a[o + 2])
			cs.rotation.y = a[o + 3]
			body.add_child(cs)
	(rec["node"] as Node3D).add_child(body)
	rec["colliders"] = body

# ------------------------------------------------------------------ buildings
func _build_building(pl: Dictionary) -> void:
	var res := BuildingGen.build(pl)
	var root: Node3D = res["root"]
	root.position = Vector3(pl["x"], pl["sy"], pl["z"])
	root.rotation.y = pl["yaw"]
	add_child(root)
	bld_nodes[pl["id"]] = root
	var xf := root.global_transform
	# loot (slots the player already took stay empty)
	var taken: Array = loot_taken.get(pl["id"], [])
	var live := {}
	var slots: Array = res["slots"]
	for i in slots.size():
		if taken.has(i):
			continue
		var part := Loot.roll_slot(pl, i)
		add_child(part)
		part.global_position = xf * (slots[i] as Vector3)
		part.rotation.y = float(i) * 1.7
		part.set_meta("home", part.global_position)
		live[i] = part
	loot_live[pl["id"]] = live
	for pump: Pump in res["pumps"]:
		if not pump_state.has(pump.pump_key):
			pump_state[pump.pump_key] = {"left": 600.0 if pump.fluid == "gasoline" else 350.0 if pump.fluid == "diesel" else 120.0}
		pump.state = pump_state[pump.pump_key]
	for tm: Terminal in res["terminals"]:
		tm.world = self
	var zs := []
	for z: Vector3 in res["zombie_spawns"]:
		zs.append(xf * z)
	zombie_spawns[pl["id"]] = zs
	var dead_idx: Array = zombies_killed.get(pl["id"], [])
	var zl := []
	for i in zs.size():
		if dead_idx.has(i):
			continue
		var z := Zombie.new()
		z.building_id = pl["id"]
		z.spawn_idx = i
		z.variant = int(pl["seed"]) % 100003 + i * 31
		z.position = (zs[i] as Vector3) + Vector3(0, 0.2, 0)   # set BEFORE add_child: a body that teleports in its first step gets a huge derived velocity
		z.home = z.position
		add_child(z)
		zl.append(z)
	zombie_live[pl["id"]] = zl
	if not specials_done.has(pl["id"]):
		for sp: Dictionary in res["specials"]:
			specials_done[pl["id"]] = true
			_spawn_special(sp, xf, pl)

## Slots of a live building whose item is gone, moved or in someone's hands (they must not respawn).
func _taken_slots(id: String) -> Array:
	var taken: Array = (loot_taken.get(id, []) as Array).duplicate()
	var live: Dictionary = loot_live.get(id, {})
	for slot: int in live:
		var o: Variant = live[slot]
		var part: Part = (o as Part) if is_instance_valid(o) else null
		if part == null or part.carried or part.global_position.distance_to(part.get_meta("home", part.global_position)) > 1.5:
			if not taken.has(slot):
				taken.append(slot)             # picked up, used, mounted or moved: it is no longer the building's loot
	return taken

func _free_building(id: String) -> void:
	loot_taken[id] = _taken_slots(id)
	for slot: int in loot_live.get(id, {}):
		var o: Variant = (loot_live[id] as Dictionary)[slot]
		if is_instance_valid(o) and not (loot_taken[id] as Array).has(slot):
			(o as Part).queue_free()           # untouched: it respawns identically when the building comes back
	loot_live.erase(id)
	for z in zombie_live.get(id, []):   # untyped: dead zombies free themselves, a typed var would crash on them
		if is_instance_valid(z) and not z.dead:
			z.queue_free()                     # alive ones return with the building; dead ones are remembered
	zombie_live.erase(id)
	if bld_nodes.has(id):
		(bld_nodes[id] as Node).queue_free()
		bld_nodes.erase(id)

## Everything the save file needs from the world (plain JSON-able data).
func save_state() -> Dictionary:
	var taken := {}
	for id: String in loot_taken:
		taken[id] = loot_taken[id]
	for id: String in loot_live:
		taken[id] = _taken_slots(id)
	return {"distance": distance, "loot_taken": taken, "specials_done": specials_done.duplicate(), "pump_state": pump_state.duplicate(true),
		"zombies_killed": zombies_killed.duplicate(true)}

## Replaces the persistent state and drops every building (they rebuild from the restored state on the next pump).
func load_state(d: Dictionary) -> void:
	for id: String in bld_nodes.keys():
		for z in zombie_live.get(id, []):   # untyped: dead zombies free themselves, a typed var would crash on them
			if is_instance_valid(z):
				z.queue_free()
		(bld_nodes[id] as Node).queue_free()
	bld_nodes.clear()
	loot_live.clear()
	zombie_live.clear()
	zombie_spawns.clear()
	loot_taken = _int_arrays(d.get("loot_taken", {}))
	zombies_killed = _int_arrays(d.get("zombies_killed", {}))
	specials_done = (d.get("specials_done", {}) as Dictionary).duplicate()
	pump_state = (d.get("pump_state", {}) as Dictionary).duplicate(true)
	distance = float(d.get("distance", 0.0))
	last_focus = Vector3.INF

static func _int_arrays(src: Dictionary) -> Dictionary:     # JSON turns ints into floats
	var out := {}
	for k: String in src:
		var a := []
		for v in src[k]:
			a.append(int(v))
		out[k] = a
	return out

func zombie_killed(id: String, idx: int) -> void:
	if id == "":
		return
	var k: Array = zombies_killed.get(id, [])
	if not k.has(idx):
		k.append(idx)
	zombies_killed[id] = k

## Vehicles that exist only at certain places: a derelict Fiat in the Ruined Barn, an electric Fiat at the Gas Station.
func _spawn_special(sp: Dictionary, xf: Transform3D, pl: Dictionary) -> void:
	var v := Vehicle.new()
	v.name = "Fiat_%s_%s" % [sp["kind"], pl["id"]]
	v.start_assembled = sp["kind"] == "fiat"
	v.engine_on = false
	add_child(v)
	v.global_position = xf * (sp["pos"] as Vector3)
	v.rotation.y = float(pl["yaw"]) + PI + float(sp["yaw"])
	if sp["kind"] == "fiat":
		v.set_slot_fluid("tank", "gasoline", 0.5)          # derelict: nearly dry, low oil, little water
		v.set_slot_fluid("engine", "oil", 1.0)
		v.set_slot_fluid("radiator", "water", 0.5)
	else:
		for e in [["engine", "eng_electric"], ["gearbox", "gb_ev"], ["battery", "bat_large"], ["seat_driver", "seat_front"],
				["wheel_FL", "tyre_fiat"], ["wheel_FR", "tyre_fiat"], ["wheel_RL", "tyre_fiat"], ["wheel_RR", "tyre_fiat"]]:
			v.mount(e[0], e[1], {"extra": {"charge": 380.0}} if e[0] == "battery" else {})
		v.recompute_mass()

# ------------------------------------------------------------------ road slabs (built ahead of terrain)
func _roads(f: Vector3, t0: int) -> void:
	var fs := floori(f.z / WorldGen.CHUNK)
	var order: Array = []
	for d in range(0, R_ROAD + 1):
		order.append(fs + d)
		if d > 0:
			order.append(fs - d)
	for sz: int in order:
		if not roads.has(sz):
			roads[sz] = _build_road(sz)
			if not sync_mode and Time.get_ticks_usec() - t0 > BUILD_BUDGET_US:
				break
	for sz: int in roads.keys():
		if absi(sz - fs) > ROAD_KEEP:
			(roads[sz] as Node).queue_free()
			roads.erase(sz)

func _build_road(sz: int) -> Node3D:
	var s := WorldGen.road_samples(sz)
	var xs: PackedFloat32Array = s["xs"]
	var ys: PackedFloat32Array = s["ys"]
	var gap: PackedByteArray = s["gap"]
	var z0: float = s["z0"]
	var rows := xs.size()
	var root := Node3D.new()
	root.name = "Road_%d" % sz
	var body := StaticBody3D.new()
	body.collision_layer = Data.L_WORLD
	body.collision_mask = 0
	root.add_child(body)
	var kit := _new_kit()                # decks, poles, wires (one Acc per material)
	var xprev := WorldGen.road_x(z0 - WorldGen.STEP)
	var xnext := WorldGen.road_x(z0 + (rows) * WorldGen.STEP)
	var cols_off := [-WorldGen.ROAD_HALF, -1.6, 0.0, 1.6, WorldGen.ROAD_HALF]
	var rowpts: Array = []
	for i in rows:
		var z := z0 + i * WorldGen.STEP
		var xa: float = xs[i - 1] if i > 0 else xprev
		var xb: float = xs[i + 1] if i < rows - 1 else xnext
		var dxdz := (xb - xa) / (2.0 * WorldGen.STEP)
		var perp := Vector3(1.0, 0.0, -dxdz).normalized()
		var pts: Array = []
		for off: float in cols_off:
			pts.append(Vector3(xs[i], ys[i] + 0.05, z) + perp * off)
		rowpts.append(pts)
	_build_decks(kit, body, xs, ys, gap, z0, rowpts)
	_build_poles(kit, body, sz)
	var ri := MeshInstance3D.new()
	ri.mesh = _road_ribbon(rowpts, gap, z0)
	ri.material_override = WorldMats.road()
	ri.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(ri)
	var si := MeshInstance3D.new()
	si.mesh = _kit_mesh(kit)
	root.add_child(si)
	add_child(root)
	return root

## Indexed asphalt ribbon (same positions as the old dirt ribbon). UV.x = lateral offset (m), UV.y = z mod 1024.
func _road_ribbon(rowpts: Array, gap: PackedByteArray, z0: float) -> ArrayMesh:
	var rows := rowpts.size()
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var norms := PackedVector3Array()
	var offs := [-WorldGen.ROAD_HALF, -1.6, 0.0, 1.6, WorldGen.ROAD_HALF]
	for i in rows:
		var vz := fposmod(z0 + i * WorldGen.STEP, 1024.0)
		for k in 5:
			verts.append(rowpts[i][k])
			uvs.append(Vector2(offs[k], vz))
			norms.append(Vector3.UP)
	var idx := PackedInt32Array()
	for i in rows - 1:
		if gap[i] == 1 or gap[i + 1] == 1:
			continue
		for k in 4:
			var a := i * 5 + k
			idx.append_array(PackedInt32Array([a, a + 1, a + 5, a + 1, a + 6, a + 5]))
	var am := ArrayMesh.new()
	if idx.size() == 0:
		return am
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_INDEX] = idx
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return am

func _new_kit() -> Dictionary:
	var kit := {}
	for k in ["concrete", "steel", "pillar", "pole", "ins", "wire"]:
		kit[k] = TreeGen.Acc.new()
	return kit

## Road furniture (bridge decks, rails, pillars, poles, insulators, wires) as one multi-surface mesh, one PBR material per surface.
func _kit_mesh(kit: Dictionary) -> ArrayMesh:
	var am := ArrayMesh.new()
	(kit["concrete"] as TreeGen.Acc).surface(am, WorldMats.pbr_uv("Concrete034", Color(0.74, 0.72, 0.68)), true)
	(kit["pillar"] as TreeGen.Acc).surface(am, WorldMats.pbr_uv("Concrete034", Color(0.58, 0.57, 0.54)), true)
	(kit["steel"] as TreeGen.Acc).surface(am, WorldMats.steel(), true)
	(kit["pole"] as TreeGen.Acc).surface(am, WorldMats.pbr_uv("Bark014", Color(0.5, 0.42, 0.36), 1.2), true)
	(kit["ins"] as TreeGen.Acc).surface(am, WorldMats.ceramic(), false)
	(kit["wire"] as TreeGen.Acc).surface(am, WorldMats.wire(), false)
	return am

func _build_decks(kit: Dictionary, body: StaticBody3D, xs: PackedFloat32Array, ys: PackedFloat32Array, gap: PackedByteArray, z0: float, rowpts: Array) -> void:
	var rows := xs.size()
	var deck_rows := PackedByteArray()
	deck_rows.resize(rows)
	for i in rows:
		if gap[i] == 1:
			for q in range(maxi(i - 1, 0), mini(i + 2, rows)):
				deck_rows[q] = 1
	var run_start := -1
	for i in rows + 1:
		var on := i < rows and deck_rows[i] == 1
		if on and run_start < 0:
			run_start = i
		elif not on and run_start >= 0:
			_deck_run(kit, body, xs, ys, z0, rowpts, run_start, i - 1)
			run_start = -1

func _deck_run(kit: Dictionary, body: StaticBody3D, xs: PackedFloat32Array, ys: PackedFloat32Array, z0: float, rowpts: Array, a: int, b: int) -> void:
	var half := 3.6
	var cc: TreeGen.Acc = kit["concrete"]
	var st: TreeGen.Acc = kit["steel"]
	var pl: TreeGen.Acc = kit["pillar"]
	for i in range(a, b):
		var p0 := Vector3(xs[i], ys[i], z0 + i * WorldGen.STEP)
		var p1 := Vector3(xs[i + 1], ys[i + 1], z0 + (i + 1) * WorldGen.STEP)
		var t := p1 - p0
		var bas := Basis.looking_at(t.normalized(), Vector3.UP)
		var mid := (p0 + p1) * 0.5
		var tl := t.length()
		TreeGen.box(cc, mid + Vector3(0, -0.2, 0), Vector3(half * 2.0, 0.5, tl), bas, 2.0)
		for sgn in [-1.0, 1.0]:
			TreeGen.box(cc, mid + bas * Vector3(sgn * 2.4, -0.95, 0), Vector3(0.5, 0.9, tl), bas, 2.0)            # girders under the slab
			TreeGen.box(cc, mid + bas * Vector3(sgn * (half - 0.15), 0.3, 0), Vector3(0.4, 0.6, tl), bas, 2.0)     # kerb / parapet
			for ry in [0.72, 1.02]:
				TreeGen.box(st, mid + bas * Vector3(sgn * (half - 0.15), ry, 0), Vector3(0.07, 0.07, tl), bas, 1.0)
			if (i - a) % 2 == 0:
				TreeGen.box(st, p0 + bas * Vector3(sgn * (half - 0.15), 0.62, 0), Vector3(0.12, 0.85, 0.12), bas, 1.0)
		if (i - a) % 4 == 0:
			TreeGen.box(cc, p0 + Vector3(0, -0.9, 0), Vector3(5.6, 0.5, 0.9), bas, 1.5)                   # pier cap
			for sgn in [-1.0, 1.0]:
				var pts := PackedVector3Array()
				var rad := PackedFloat32Array()
				for k in 4:
					pts.append(p0 + Vector3(sgn * 2.4, -1.1 - 6.4 * k / 3.0 - (0.3 if k == 3 else 0.0), 0))
					rad.append(0.38 if k < 3 else 0.5)
				TreeGen.tube(pl, pts, rad, 12, 1.5, Color(1, 1, 1, 0), Callable(), true)
	# colliders: 8 m blocks of deck + rails
	var q := a
	while q < b:
		var j := mini(q + 4, b)
		var p0 := Vector3(xs[q], ys[q], z0 + q * WorldGen.STEP)
		var p1 := Vector3(xs[j], ys[j], z0 + j * WorldGen.STEP)
		var t := p1 - p0
		var bas := Basis.looking_at(t.normalized(), Vector3.UP)
		var mid := (p0 + p1) * 0.5
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(half * 2.0, 0.6, t.length() + 0.2)
		cs.shape = bs
		cs.transform = Transform3D(bas, mid + Vector3(0, -0.2, 0))
		body.add_child(cs)
		for sgn in [-1.0, 1.0]:
			var rc := CollisionShape3D.new()
			var rs := BoxShape3D.new()
			rs.size = Vector3(0.25, 1.1, t.length() + 0.2)
			rc.shape = rs
			rc.transform = Transform3D(bas, mid + bas * Vector3(sgn * (half - 0.1), 0.55, 0))
			body.add_child(rc)
		q = j

func _build_poles(kit: Dictionary, body: StaticBody3D, sz: int) -> void:
	var pole: TreeGen.Acc = kit["pole"]
	var ins: TreeGen.Acc = kit["ins"]
	var wire: TreeGen.Acc = kit["wire"]
	for z: float in WorldGen.poles_in(sz):
		var x := WorldGen.road_x(z) - 5.8          # right-hand side when travelling +Z
		var y := WorldGen.road_y(z)
		var pts := PackedVector3Array()
		var rad := PackedFloat32Array()
		for k in 7:
			var f := float(k) / 6.0
			pts.append(Vector3(x + 0.04 * sin(f * 3.0 + z), y - 0.3 + 8.8 * f, z + 0.03 * sin(f * 2.0 + z * 0.3)))
			rad.append(lerpf(0.17, 0.115, f) * (1.0 + 0.5 * exp(-f * 14.0)))
		TreeGen.tube(pole, pts, rad, 12, 1.2, Color(1, 1, 1, 0), Callable(), true)
		TreeGen.box(pole, Vector3(x, y + 8.0, z), Vector3(2.6, 0.14, 0.12), Basis.IDENTITY, 1.0)      # cross-arm
		for sgn in [-1.0, 1.0]:                                                                           # diagonal braces
			var a0 := Vector3(x, y + 7.2, z)
			var a1 := Vector3(x + sgn * 0.85, y + 7.95, z)
			TreeGen.box(pole, (a0 + a1) * 0.5, Vector3(0.07, 0.07, a0.distance_to(a1)), Basis.looking_at((a1 - a0).normalized(), Vector3.UP), 1.0)
		for off in [-1.1, 0.0, 1.1]:                                                                      # ceramic insulators
			var ip := PackedVector3Array()
			var ir := PackedFloat32Array()
			for k in 5:
				ip.append(Vector3(x + off, y + 8.07 + 0.065 * k, z))
				ir.append(0.05 if k % 2 == 0 else 0.078)
			TreeGen.tube(ins, ip, ir, 8, 1.0, Color(1, 1, 1, 0), Callable(), true)
		var cs := CollisionShape3D.new()
		var sh := CylinderShape3D.new()
		sh.radius = 0.2
		sh.height = 8.6
		cs.shape = sh
		cs.position = Vector3(x, y + 4.0, z)
		body.add_child(cs)
		var zn := z + WorldGen.POLE_GAP
		if not (WorldGen.is_bridge_at(zn - 14.0) or WorldGen.is_bridge_at(zn) or WorldGen.is_bridge_at(zn + 14.0)):
			var xn := WorldGen.road_x(zn) - 5.8
			var yn := WorldGen.road_y(zn)
			for off in [-1.1, 0.0, 1.1]:
				var pa := Vector3(x + off, y + 8.34, z)
				var pb := Vector3(xn + off, yn + 8.34, zn)
				var wp := PackedVector3Array()
				var wr := PackedFloat32Array()
				for k in 9:                                                      # sagging catenary (parabola)
					var f := float(k) / 8.0
					wp.append(pa.lerp(pb, f) + Vector3(0, -0.75 * 4.0 * f * (1.0 - f), 0))
					wr.append(0.017)
				TreeGen.tube(wire, wp, wr, 4, 1.0, Color(1, 1, 1, 0), Callable(), false)

# ------------------------------------------------------------------ landmarks (massive rocks / log arches)
func _landmarks(f: Vector3, t0: int) -> void:
	var k0 := floori((f.z - LANDMARK_RANGE) / WorldGen.FEAT)
	var k1 := floori((f.z + LANDMARK_RANGE) / WorldGen.FEAT)
	for k in range(k0, k1 + 1):
		if landmarks.has(k):
			continue
		var ft := WorldGen.feature(k)
		if ft.is_empty() or (ft["kind"] != "rock" and ft["kind"] != "arch"):
			landmarks[k] = null
			continue
		landmarks[k] = _build_landmark(ft)
		if not sync_mode and Time.get_ticks_usec() - t0 > BUILD_BUDGET_US:
			break
	for k: int in landmarks.keys():
		if k < k0 - 2 or k > k1 + 2:
			if landmarks[k] != null:
				(landmarks[k] as Node).queue_free()
			landmarks.erase(k)

func _static_box(parent: Node3D, centre: Vector3, size: Vector3) -> void:
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	cs.position = centre
	parent.add_child(cs)

func _build_landmark(f: Dictionary) -> Node3D:
	var root := StaticBody3D.new()
	root.name = "Landmark_%d_%s" % [f["k"], f["kind"]]
	root.collision_layer = Data.L_WORLD
	root.collision_mask = 0
	var R: float = f["R"]
	var x: float = f["x"]
	var z: float = f["z"]
	if f["kind"] == "rock":
		var ry: float = f["y"]
		var H := R * 1.35
		var L := R * 2.2
		var tw := 4.6            # tunnel half-width
		var th := 6.4            # tunnel height
		var col := Color(0.40, 0.38, 0.35)
		if f["tunnel"]:
			root.position = Vector3(x, ry, z)
			var seed_: int = f["seed"] % 997
			var left := MeshKit.rock(Vector3(R - tw, H + 2.0, L), seed_, 6, 0.17, col, [Vector3.RIGHT], false, false, "tunnel")
			var right := MeshKit.rock(Vector3(R - tw, H + 2.0, L), seed_ + 1, 6, 0.17, col, [Vector3.LEFT], false, false, "tunnel")
			var top := MeshKit.rock(Vector3(R * 2.0, H - th + 1.0, L), seed_ + 2, 6, 0.15, col, [Vector3.DOWN], false, false, "tunnel")
			_add_mesh(root, left, Vector3(-(R + tw) * 0.5, 0, 0))
			_add_mesh(root, right, Vector3((R + tw) * 0.5, 0, 0))
			_add_mesh(root, top, Vector3(0, th + 0.12 * (H - th + 1.0), 0))
			_static_box(root, Vector3(-(R * 0.92 + tw) * 0.5, (H * 0.93 - 1.0) * 0.5, 0), Vector3(R * 0.92 - tw, H * 0.93 + 1.0, L * 0.92))
			_static_box(root, Vector3((R * 0.92 + tw) * 0.5, (H * 0.93 - 1.0) * 0.5, 0), Vector3(R * 0.92 - tw, H * 0.93 + 1.0, L * 0.92))
			_static_box(root, Vector3(0, (th + H * 0.95) * 0.5, 0), Vector3(R * 1.85, H * 0.95 - th, L * 0.92))
		else:
			var gy := WorldGen.height(x, z)
			root.position = Vector3(x, gy, z)
			_add_mesh(root, MeshKit.rock(Vector3(R * 2.0, H, R * 2.0), f["seed"] % 997, 7, 0.2, col, [], false, false, "tunnel"), Vector3.ZERO)
			_static_box(root, Vector3(0, H * 0.4, 0), Vector3(R * 1.6, H * 0.8, R * 1.6))
	else:
		root.position = Vector3(x, f["y"], z)
		var tube := 2.3
		_add_mesh(root, MeshKit.arch(R, tube, f["mossy"]), Vector3.ZERO)
		for e in MeshKit.arch_shapes(R, tube):
			var cs := CollisionShape3D.new()
			cs.shape = e["shape"]
			cs.transform = e["xf"]
			root.add_child(cs)
	add_child(root)
	return root

func _add_mesh(parent: Node3D, m: Mesh, pos: Vector3) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = m                       # rock / bark surfaces carry their own shader materials
	mi.position = pos
	parent.add_child(mi)

# ------------------------------------------------------------------ introspection
## True when road slabs reach farther from the focus than the terrain does (roads are generated first).
func road_slab_ahead_of_terrain() -> bool:
	var far_slab := 0
	for sz: int in roads:
		far_slab = maxi(far_slab, absi(sz - focus_chunk.y))
	return far_slab > R_TERRAIN

func chunk_record(cx: int, cz: int) -> Dictionary:
	return chunks.get(Vector2i(cx, cz), {})
