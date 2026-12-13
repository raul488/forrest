class_name Arsenal
extends Node
## The player's weapon side: owned guns (rounds in the magazine), reserve ammo, firing / reloading / melee, and the
## first-person view model. Child of Player. Damage bands come from Data.WEAPONS (close / mid / far by distance).

const RANGE := 160.0
const MELEE_RANGE := 2.4
const MASK := Data.L_WORLD | Data.L_VEHICLE | Data.L_PROPS | Data.L_STRUCT | Data.L_ZOMBIE

var player: Player
var guns: Array[Dictionary] = []     # {id, mag}
var cur := -1
var reserve := {}                    # ammo id -> rounds in the backpack
var cd := 0.0
var reload_t := 0.0
var view: Node3D
var model: Node3D
var flash: OmniLight3D
var kick := 0.0
var swing := 0.0
var shots_fired := 0

func _ready() -> void:
	player = get_parent() as Player
	view = Node3D.new()
	view.position = Vector3(0.2, -0.2, -0.45)
	player.cam.add_child(view)
	flash = OmniLight3D.new()
	flash.light_color = Color(1.0, 0.8, 0.4)
	flash.omni_range = 6.0
	flash.light_energy = 0.0
	flash.position = Vector3(0, 0.05, -0.6)
	view.add_child(flash)

func equipped() -> bool:
	return cur >= 0

func gun() -> Dictionary:
	return guns[cur] if cur >= 0 else {}

func gun_def() -> Dictionary:
	return Data.item_def(guns[cur]["id"]) if cur >= 0 else {}

# ------------------------------------------------------------------ inventory
## Takes a loose weapon into the backpack (its magazine travels in part.extra["mag"]). A second copy gives up its rounds.
func add_weapon(p: Part) -> String:
	var id := p.part_id
	var d := Data.item_def(id)
	var mag := int(p.extra.get("mag", d.get("mag", 0)))
	for g in guns:
		if g["id"] == id:
			if mag > 0:
				reserve[d["ammo"]] = int(reserve.get(d["ammo"], 0)) + mag
			p.queue_free()
			return "Already have the %s - took its %d rounds" % [d["name"], mag] if mag > 0 else "Already have the %s" % d["name"]
	guns.append({"id": id, "mag": mag})
	p.queue_free()
	select(guns.size() - 1)
	return "Equipped the %s%s" % [d["name"], "" if d.get("melee", false) else " (%d loaded, [R] reload, [G] drop, wheel / 1-9 switch)" % mag]

func add_ammo(id: String) -> String:
	var a: Dictionary = Data.AMMO[id]
	reserve[id] = int(reserve.get(id, 0)) + int(a["amount"])
	return "+%d %s (%d in reserve)" % [a["amount"], a["name"], reserve[id]]

func select(i: int) -> void:
	if i < 0 or i >= guns.size() or i == cur:
		return
	cur = i
	reload_t = 0.0
	_refresh_view()

func cycle(d: int) -> void:
	if guns.size() > 1:
		select(posmod(cur + d, guns.size()))

## Puts the current weapon back into the world in front of the player.
func drop_current() -> Part:
	if cur < 0:
		return null
	var g: Dictionary = guns[cur]
	var p := Part.create(g["id"])
	p.extra["mag"] = g["mag"]
	player.get_parent().add_child(p)
	p.global_position = player.cam.global_position + (-player.cam.global_transform.basis.z) * 0.9
	guns.remove_at(cur)
	cur = mini(cur, guns.size() - 1)
	reload_t = 0.0
	_refresh_view()
	return p

func drop_all() -> void:
	while cur >= 0:
		var p := drop_current()
		if p != null:
			p.global_position += Vector3(randf_range(-0.6, 0.6), 0.3, randf_range(-0.6, 0.6))

func status() -> String:
	if cur < 0:
		return ""
	var d := gun_def()
	if d.get("melee", false):
		return str(d["name"])
	return "%s   %d / %d%s" % [d["name"], guns[cur]["mag"], int(reserve.get(d["ammo"], 0)), "   reloading..." if reload_t > 0.0 else ""]

# ------------------------------------------------------------------ shooting
## [lo, hi] damage of weapon `id` against a target `dist` metres away.
static func damage_range(id: String, dist: float) -> Array:
	var d := Data.item_def(id)
	if d.get("melee", false):
		return d["dmg"]
	var b: Array = d["bands"]
	return d["dmg"][0 if dist < float(b[0]) else 1 if dist < float(b[1]) else 2]

func fire() -> bool:
	if cur < 0 or cd > 0.0 or reload_t > 0.0:
		return false
	var g: Dictionary = guns[cur]
	var d := Data.item_def(g["id"])
	cd = float(d.get("cd", 0.3))
	if d.get("melee", false):
		_melee(d)
		return true
	if int(g["mag"]) <= 0:
		if not reload():
			player.hud.show_toast("Click - %s is empty and you have no %s" % [d["name"], Data.AMMO[d["ammo"]]["name"].to_lower()], 1.6)
		return false
	g["mag"] = int(g["mag"]) - 1
	shots_fired += 1
	kick = 1.0
	flash.light_energy = 3.0
	if g["id"] == "rpg":
		_launch_rocket()
	else:
		_hitscan(d, g["id"])
	return true

func _aim() -> Array:
	var cam := player.cam
	return [cam.global_position, -cam.global_transform.basis.z]

func _cast(from: Vector3, to: Vector3) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(from, to, MASK)
	q.exclude = [player.get_rid()]
	return player.get_world_3d().direct_space_state.intersect_ray(q)

func _hitscan(_d: Dictionary, id: String) -> void:
	var a := _aim()
	var from: Vector3 = a[0]
	var dir: Vector3 = a[1]
	var hit := _cast(from, from + dir * RANGE)
	var end: Vector3 = from + dir * RANGE if hit.is_empty() else hit["position"]
	_tracer(from + dir * 0.6 + player.cam.global_transform.basis.x * 0.2 - player.cam.global_transform.basis.y * 0.15, end)
	if hit.is_empty():
		return
	var c: Object = hit["collider"]
	var dist := from.distance_to(end)
	var r := damage_range(id, dist)
	var dmg := randf_range(float(r[0]), float(r[1]))
	_apply_hit(c, hit["position"], dir, dmg, false)

func _melee(d: Dictionary) -> void:
	swing = 1.0
	var a := _aim()
	var from: Vector3 = a[0]
	var dir: Vector3 = a[1]
	var hit := _cast(from, from + dir * MELEE_RANGE)
	if hit.is_empty():
		return
	var dmg := randf_range(float(d["dmg"][0]), float(d["dmg"][1]))
	_apply_hit(hit["collider"], hit["position"], dir, dmg, true)

func _apply_hit(c: Object, pos: Vector3, dir: Vector3, dmg: float, melee: bool) -> void:
	if c.has_method("take_damage"):
		c.take_damage(dmg, pos, dir)
		player.hud.hit_marker()
	elif c is Vehicle:
		var broke: bool = (c as Vehicle).hit_at(pos)
		if broke:
			player.hud.show_toast("The windows shatter", 2.0)
	elif c is RigidBody3D:
		(c as RigidBody3D).apply_impulse(dir * (6.0 if melee else 2.0) * minf((c as RigidBody3D).mass, 20.0) * 0.5, pos - (c as RigidBody3D).global_position)

func _tracer(a: Vector3, b: Vector3) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.015, 0.015, a.distance_to(b))
	mi.mesh = bm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(1.0, 0.9, 0.5)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	player.get_parent().add_child(mi)
	mi.global_position = (a + b) * 0.5
	if a.distance_to(b) > 0.05:
		mi.look_at(b, Vector3.UP if absf((b - a).normalized().y) < 0.99 else Vector3.RIGHT)
	get_tree().create_timer(0.05).timeout.connect(mi.queue_free)

func _launch_rocket() -> void:
	var a := _aim()
	var r := Rocket.new()
	r.shooter = player
	player.get_parent().add_child(r)
	r.global_position = (a[0] as Vector3) + (a[1] as Vector3) * 1.0
	r.dir = a[1]

# ------------------------------------------------------------------ reload
func reload() -> bool:
	if cur < 0 or reload_t > 0.0:
		return false
	var d := gun_def()
	if d.get("melee", false):
		return false
	var g: Dictionary = guns[cur]
	if int(g["mag"]) >= int(d["mag"]):
		player.hud.show_toast("%s is full" % d["name"], 1.2)
		return false
	if int(reserve.get(d["ammo"], 0)) <= 0:
		return false
	reload_t = float(d.get("reload", 1.6))
	return true

func _finish_reload() -> void:
	var d := gun_def()
	var g: Dictionary = guns[cur]
	var moved := mini(int(d["mag"]) - int(g["mag"]), int(reserve.get(d["ammo"], 0)))
	g["mag"] = int(g["mag"]) + moved
	reserve[d["ammo"]] = int(reserve.get(d["ammo"], 0)) - moved

# ------------------------------------------------------------------ per-frame + view model
func _physics_process(dt: float) -> void:
	cd = maxf(cd - dt, 0.0)
	kick = maxf(kick - dt * 8.0, 0.0)
	swing = maxf(swing - dt * 3.2, 0.0)
	flash.light_energy = maxf(flash.light_energy - dt * 60.0, 0.0)
	if cur >= 0 and reload_t > 0.0:
		reload_t -= dt
		if reload_t <= 0.0:
			reload_t = 0.0
			_finish_reload()
	if cur >= 0 and player.lmb_down and player.seated == null and player.riding == null and player.carried == null and player.lmb_pending == null \
			and player.drag_part == null and gun_def().get("auto", false):
		fire()
	view.visible = cur >= 0 and player.seated == null and player.riding == null and player.carried == null and not player.dead
	view.position = Vector3(0.2, -0.2 - 0.04 * reload_t, -0.45 + 0.06 * kick)
	view.rotation = Vector3(0.12 * kick - 1.2 * sin(swing * PI) if gun_def().get("melee", false) else 0.12 * kick, 0.0, 0.0)

func _refresh_view() -> void:
	if model != null:
		model.queue_free()
		model = null
	if cur < 0:
		return
	var id: String = guns[cur]["id"]
	model = PartVisual.build(id)
	var d := Data.item_def(id)
	var vw: Dictionary = d.get("view", {})      # per-weapon first-person placement (model origin = grip): pos / rot (deg) / scale
	model.position = vw.get("pos", Vector3.ZERO)
	model.rotation_degrees = vw.get("rot", Vector3(-60, 0, 0) if d.get("melee", false) else Vector3.ZERO)
	model.scale = Vector3.ONE * float(vw.get("scale", 1.0))
	view.add_child(model)
