class_name Save
extends RefCounted
## Quick save / load (F5 / F9) as one JSON file in user://. Plain data only. Terrain, buildings and untouched loot are
## regenerated from the seed + the persistent dictionaries World keeps (loot_taken, specials_done, pump_state, zombies_killed).

const PATH := "user://forrest_save.json"
const VERSION := 1

static func exists(path := PATH) -> bool:
	return FileAccess.file_exists(path)

static func _xf(t: Transform3D) -> Array:
	return [t.origin.x, t.origin.y, t.origin.z, t.basis.x.x, t.basis.x.y, t.basis.x.z, t.basis.y.x, t.basis.y.y, t.basis.y.z, t.basis.z.x, t.basis.z.y, t.basis.z.z]

static func _xf_from(a: Array) -> Transform3D:
	var f: Array = a.map(func(v): return float(v))
	return Transform3D(Basis(Vector3(f[3], f[4], f[5]), Vector3(f[6], f[7], f[8]), Vector3(f[9], f[10], f[11])), Vector3(f[0], f[1], f[2]))

static func _daynight(tree: SceneTree) -> Node:
	for n in tree.get_nodes_in_group("daynight"):
		return n
	return null

# ------------------------------------------------------------------ snapshot
static func snapshot(player: Player, world: World) -> Dictionary:
	var tree := player.get_tree()
	var d := {"version": VERSION, "seed": world.world_seed if world != null else 0}
	var ars := player.arsenal
	d["player"] = {"xf": _xf(player.global_transform), "yaw": player.yaw, "pitch": player.pitch, "health": player.health, "coins": player.coins,
		"belt": player.belt.duplicate(), "guns": ars.guns.duplicate(true), "cur": ars.cur, "reserve": ars.reserve.duplicate(),
		"seated": player.seated.name if player.seated != null else ""}
	if world != null:
		d["world"] = world.save_state()
	var vs := []
	for n in tree.get_nodes_in_group("vehicles"):
		var v := n as Vehicle
		var cargo := []
		for h in v.welded:
			cargo.append({"id": h.get_meta("part_id"), "state": h.get_meta("state"), "xf": _xf(v.global_transform.affine_inverse() * h.global_transform)})
		vs.append({"name": v.name, "xf": _xf(v.global_transform), "parts": v.parts.duplicate(), "slot_state": v.slot_state.duplicate(true), "welded": cargo,
			"paint_idx": v.paint_idx, "windows_broken": v.windows_broken, "engine_on": v.engine_on, "temp_c": v.temp_c})
	d["vehicles"] = vs
	var ps := []
	for n in tree.get_nodes_in_group("parts"):
		var p := n as Part
		if p.is_queued_for_deletion():
			continue
		if not p.carried and p.has_meta("home") and p.global_position.distance_to(p.get_meta("home")) <= 1.5:
			continue                                   # untouched loot: its building regenerates it
		ps.append({"id": p.part_id, "xf": _xf(p.global_transform), "state": p.get_state()})
	d["parts"] = ps
	var dn := _daynight(tree)
	if dn != null:
		d["time"] = {"hours": float(dn.get("time_of_day")), "day": int(dn.get("day"))}
	return d

static func write(d: Dictionary, path := PATH) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(d))
	return true

static func read(path := PATH) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	return parsed if parsed is Dictionary else {}

static func save_game(player: Player, world: World, path := PATH) -> bool:
	return write(snapshot(player, world), path)

# ------------------------------------------------------------------ restore
## Returns "" on success or a message for the HUD.
static func apply(d: Dictionary, player: Player, world: World) -> String:
	if d.is_empty() or int(d.get("version", 0)) != VERSION:
		return "No compatible save found"
	if world != null and int(d.get("seed", 0)) != world.world_seed:
		return "That save belongs to another world seed"
	var tree := player.get_tree()
	var holder: Node = player.get_parent()
	if player.dead:
		player.respawn()
	if player.seated != null:
		player.exit_vehicle()
	player.drop()
	player.stop_drag()
	if world != null and d.has("world"):
		world.load_state(d["world"])
	# parts: everything loose goes, the saved set comes back
	for n in tree.get_nodes_in_group("parts"):
		n.queue_free()
	for z in tree.get_nodes_in_group("zombies"):
		z.queue_free()
	# vehicles: reuse by name, create the missing ones, drop the unknown ones
	var seen := {}
	for vd: Dictionary in d.get("vehicles", []):
		var v: Vehicle = null
		for n in tree.get_nodes_in_group("vehicles"):
			if n.name == vd["name"] and not seen.has(n):
				v = n as Vehicle
		if v == null:
			v = Vehicle.new()
			v.name = vd["name"]
			v.start_assembled = false
			v.engine_on = false
			holder.add_child(v)
		seen[v] = true
		for h in v.welded.duplicate():
			v.unweld(h)
		for slot: String in v.parts.keys():
			v.unmount(slot)
		v.global_transform = _xf_from(vd["xf"])
		v.linear_velocity = Vector3.ZERO
		v.angular_velocity = Vector3.ZERO
		for slot: String in vd["parts"]:
			v.mount(slot, vd["parts"][slot], vd["slot_state"].get(slot, {}))
		v.engine_on = bool(vd.get("engine_on", false))
		v.temp_c = float(vd.get("temp_c", 30.0))
		v.paint_idx = int(vd.get("paint_idx", 0))
		if v.paint_idx != 0:
			v.set_paint(Vehicle.PAINTS[v.paint_idx])
		if bool(vd.get("windows_broken", false)) and not v.windows_broken:
			v.break_windows()
		for cd: Dictionary in vd.get("welded", []):
			var p := Part.create(cd["id"])
			holder.add_child(p)
			p.set_state(cd["state"])
			p.global_transform = v.global_transform * _xf_from(cd["xf"])
			v.weld(p)
	for n in tree.get_nodes_in_group("vehicles"):
		if not seen.has(n):
			n.queue_free()
	for pd: Dictionary in d.get("parts", []):
		var p2 := Part.create(pd["id"])
		holder.add_child(p2)
		p2.set_state(pd["state"])
		p2.global_transform = _xf_from(pd["xf"])
	# player
	var pl: Dictionary = d["player"]
	player.global_transform = _xf_from(pl["xf"])
	player.yaw = float(pl["yaw"])
	player.pitch = float(pl["pitch"])
	player.rotation.y = player.yaw
	player.head.rotation.x = player.pitch
	player.velocity = Vector3.ZERO
	player.health = float(pl["health"])
	player.coins = int(pl["coins"])
	player.belt.clear()
	for b in pl.get("belt", []):
		player.belt.append(str(b))
	var ars := player.arsenal
	ars.guns.clear()
	ars.cur = -1
	for g: Dictionary in pl.get("guns", []):
		ars.guns.append({"id": g["id"], "mag": int(g["mag"])})
	ars.reserve.clear()
	for k: String in pl.get("reserve", {}):
		ars.reserve[k] = int(pl["reserve"][k])
	ars.select(int(pl.get("cur", -1)))
	ars._refresh_view()
	if world != null:
		world.preload_near(player.global_position)
	var dn := _daynight(tree)
	if dn != null and d.has("time"):
		dn.call("set_time", float(d["time"]["hours"]))
		dn.set("day", int(d["time"]["day"]))
	return ""
