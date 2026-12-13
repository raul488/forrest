class_name Arsenal
extends Node
## The player's weapon side: owned guns (rounds in the magazine), reserve ammo, firing / reloading / melee, and the
## first-person view model. Child of Player. Damage bands come from Data.WEAPONS (close / mid / far by distance).

const RANGE := 160.0
const MELEE_RANGE := 2.4
const MASK := Data.L_WORLD | Data.L_VEHICLE | Data.L_PROPS | Data.L_STRUCT | Data.L_ZOMBIE
# first-person arms (assets_source/build_hands.py): a gloved fist closed round a grip along its +Y, fingers round the
# front (-Z), back of the hand to the outside. Each arm is two sleeve segments, forearm and upper arm, with a ball at
# the elbow; a two-bone solve bends the elbow so the hand stays on the grip while the shoulder stays put (off screen)
const VIEW_REST := Vector3(0.2, -0.2, -0.58)            # view-model origin in camera space
const HAND_GLB := {"r": "res://assets/parts/fp_hand_r.glb", "l": "res://assets/parts/fp_hand_l.glb"}
const SLEEVE_GLB := "res://assets/parts/fp_sleeve.glb"
const JOINT_GLB := "res://assets/parts/fp_joint.glb"
const SHOULDER := {"r": Vector3(0.15, -0.3, 0.0), "l": Vector3(-0.15, -0.3, 0.0)}   # camera space
const POLE := {"r": Vector3(1.0, -0.3, 0.0), "l": Vector3(-1.0, -0.3, 0.0)}         # elbows bend out and down
const FOREARM := 0.36
const UPPER_ARM := 0.40
const UPPER_FAT := 1.22                                  # upper arm = sleeve mesh scaled up across
const WRIST := Vector3(0.014, -0.010, 0.078)            # right hand space; the left hand mirrors x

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
const SWING_RATE := 2.0              # 1 / swing length in s
var swing_hold := -1.0             # debug (--swing=P): freeze the melee swing at phase P (0 = start, 1 = end)
var hands: Array[Dictionary] = []    # first-person arms of the current weapon: {hand, fore, upper, joint, side, elbow, ...}
var shots_fired := 0

func _ready() -> void:
	player = get_parent() as Player
	view = Node3D.new()
	view.position = VIEW_REST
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
	return "Equipped the %s%s" % [d["name"], " ([G] drop, wheel / 1-9 switch)" if d.get("melee", false) else " (%d loaded, [R] reload, [G] drop, wheel / 1-9 switch)" % mag]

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
	var b := Basis(Vector3.UP, player.yaw)
	p.global_transform = Transform3D(b, player.clear_spot(p, b, player.cam.global_position + (-player.cam.global_transform.basis.z) * 0.9))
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
		return "%s   [G] drop" % d["name"]
	return "%s   %d / %d%s   [G] drop" % [d["name"], guns[cur]["mag"], int(reserve.get(d["ammo"], 0)), "   reloading..." if reload_t > 0.0 else ""]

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
		Snd.play("whoosh_heavy" if float(d.get("mass", 1.0)) > 3.0 else "whoosh", -4.0)
		_melee(d)
		return true
	if int(g["mag"]) <= 0:
		Snd.play("dry_click", -6.0)
		if not reload():
			player.hud.show_toast("Click - %s is empty and you have no %s" % [d["name"], Data.AMMO[d["ammo"]]["name"].to_lower()], 1.6)
		return false
	g["mag"] = int(g["mag"]) - 1
	shots_fired += 1
	kick = 1.0
	flash.light_energy = 3.0
	Snd.play(SHOT_SOUND.get(g["id"], "shot_pistol"), -2.0, 1.0, 0.04)
	if g["id"] == "remington870":
		get_tree().create_timer(0.35).timeout.connect(func(): Snd.play("shotgun_pump", -6.0))
	if g["id"] == "rpg":
		_launch_rocket()
	else:
		_hitscan(d, g["id"])
	return true

const SHOT_SOUND := {"glock17": "shot_pistol", "revolver": "shot_revolver", "remington870": "shot_shotgun",
	"scorpion": "shot_smg", "rpg": "rocket_launch"}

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
	var col: Object = hit["collider"]
	if not (col.has_method("take_damage") or col is RigidBody3D):
		Snd.play_at("hit_wood", hit["position"], -2.0)
	_apply_hit(col, hit["position"], dir, dmg, true)

func _apply_hit(c: Object, pos: Vector3, dir: Vector3, dmg: float, melee: bool) -> void:
	if c.has_method("take_damage"):
		Snd.play_at("hit_flesh", pos, 0.0 if melee else -6.0)
		c.take_damage(dmg, pos, dir)
		player.hud.hit_marker()
	elif c is Vehicle:
		Snd.play_at("hit_metal", pos, 0.0 if melee else -8.0)
		var broke: bool = (c as Vehicle).hit_at(pos)
		if broke:
			player.hud.show_toast("The windows shatter", 2.0)
	elif c is RigidBody3D:
		Snd.play_at("thud_medium", pos, -4.0)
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
	Snd.play("reload", -6.0)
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
	swing = maxf(swing - dt * SWING_RATE, 0.0)
	if swing_hold >= 0.0:
		swing = 1.0 - swing_hold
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
	view.position = VIEW_REST + Vector3(0, -0.04 * reload_t, 0.06 * kick)
	view.rotation = Vector3(0.12 * kick, 0.0, 0.0)
	if swing > 0.0 and gun_def().get("melee", false):
		var pose := swing_pose(1.0 - swing)
		view.position += pose[0]
		view.rotation += pose[1]
	_update_sleeves()

func _process(_dt: float) -> void:
	_update_sleeves()

## Melee swing as keyed view poses (offset, rotation in rad) over the swing's phase p (0 = click, 1 = back at rest):
## lift the head up and back over the shoulder, bring it down head first in front of you, follow through low, recover.
const SWING_KEYS := [
	[0.0, Vector3.ZERO, Vector3.ZERO],
	[0.22, Vector3(0.08, 0.08, 0.10), Vector3(0.50, -0.25, 0.0)],
	[0.42, Vector3(-0.12, -0.12, -0.10), Vector3(-0.30, 0.15, 0.0)],
	[0.60, Vector3(-0.10, -0.26, -0.04), Vector3(-0.70, 0.20, 0.0)],
	[1.0, Vector3.ZERO, Vector3.ZERO]]

static func swing_pose(p: float) -> Array:
	for i in range(1, SWING_KEYS.size()):
		var b: Array = SWING_KEYS[i]
		if p <= float(b[0]):
			var a: Array = SWING_KEYS[i - 1]
			var t := smoothstep(float(a[0]), float(b[0]), p)
			return [(a[1] as Vector3).lerp(b[1], t), (a[2] as Vector3).lerp(b[2], t)]
	return [Vector3.ZERO, Vector3.ZERO]

## Hand orientation from the grip it holds: `axis` = where the thumb end of the fist points (up a pistol grip, forward
## along a forend or a handle); the wrist (+Z of the fist) turns towards the elbow, which puts the back of the hand on
## the outside for either hand; `roll` (deg) turns the fist further about the grip. All in the weapon's space.
static func hand_basis(axis: Vector3, to_elbow: Vector3, roll := 0.0) -> Basis:
	var y := axis.normalized()
	var z := to_elbow - y * to_elbow.dot(y)
	z = z.normalized() if z.length() > 1e-4 else Vector3.BACK
	var b := Basis(y.cross(z), y, z)
	return Basis(y, deg_to_rad(roll)) * b if roll != 0.0 else b

## Elbow of a two-bone arm from shoulder `s` to wrist `w` (upper arm `a`, forearm `b`), bent towards `pole`.
static func solve_elbow(s: Vector3, w: Vector3, a: float, b: float, pole: Vector3) -> Vector3:
	var d := w - s
	var l := clampf(d.length(), absf(a - b) + 0.001, a + b - 0.001)
	var dir := d.normalized()
	var along := (a * a - b * b + l * l) / (2.0 * l)
	var up := sqrt(maxf(a * a - along * along, 0.0))
	var side := pole - dir * pole.dot(dir)
	side = side.normalized() if side.length() > 1e-4 else Vector3.DOWN
	return s + dir * along + side * up

## Lay each arm from its glove's wrist to its shoulder: forearm wrist -> elbow, ball at the elbow, upper arm elbow ->
## shoulder (and a little past it, off screen).
func _update_sleeves() -> void:
	if hands.is_empty() or not view.visible:
		return
	var cam_xf := player.cam.global_transform
	for h in hands:
		var hand: Node3D = h["hand"]
		if not is_instance_valid(hand) or not hand.is_inside_tree():
			continue
		var sg := 1.0 if h["side"] == "r" else -1.0
		var w := hand.global_transform * Vector3(WRIST.x * sg, WRIST.y, WRIST.z)
		var sh: Vector3 = cam_xf * (h["shoulder"] as Vector3)
		var e := solve_elbow(sh, w, UPPER_ARM, FOREARM, cam_xf.basis * (h["pole"] as Vector3))
		var f := e - w
		if f.length() > 0.01:
			(h["fore"] as Node3D).global_transform = Transform3D(Basis.looking_at(-f, cam_xf.basis.y).scaled_local(Vector3(1, 1, f.length())), w)
		var u := sh - e
		if u.length() > 0.01:
			var ul := u.length() + 0.12
			(h["upper"] as Node3D).global_transform = Transform3D(Basis.looking_at(-u, cam_xf.basis.y).scaled_local(Vector3(UPPER_FAT, UPPER_FAT, ul)), e)
		(h["joint"] as Node3D).global_position = e

func _refresh_view() -> void:
	if model != null:
		model.queue_free()
		model = null
	for h in hands:
		for k in ["fore", "upper", "joint"]:
			(h[k] as Node3D).queue_free()
	hands.clear()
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
	for hd in vw.get("hands", []):          # {side "r"/"l", pos, axis, back, scale} in the weapon's space; elbow in camera space
		var side: String = hd.get("side", "r")
		if not ResourceLoader.exists(HAND_GLB[side]) or not ResourceLoader.exists(SLEEVE_GLB) or not ResourceLoader.exists(JOINT_GLB):
			continue
		var hand := (load(HAND_GLB[side]) as PackedScene).instantiate() as Node3D
		PartVisual.fix_vertex_colors(hand)
		var hs := float(hd.get("scale", 1.0)) / model.scale.x
		var hpos: Vector3 = hd.get("pos", Vector3.ZERO)
		# the wrist turns towards the elbow (solved with the view at rest), in the weapon's space; `elbow` overrides it
		var to_w := Transform3D(Basis(), VIEW_REST) * model.transform
		var elbow: Vector3 = hd.get("elbow", solve_elbow(hd.get("shoulder", SHOULDER[side]), to_w * hpos, UPPER_ARM, FOREARM, hd.get("pole", POLE[side])))
		var elbow_w := to_w.affine_inverse() * elbow
		hand.transform = Transform3D(hand_basis(hd.get("axis", Vector3.UP), elbow_w - hpos, float(hd.get("roll", 0.0))).scaled(Vector3.ONE * hs), hpos)
		model.add_child(hand)
		var arm := {"hand": hand, "side": side, "shoulder": hd.get("shoulder", SHOULDER[side]), "pole": hd.get("pole", POLE[side])}
		for k in ["fore", "upper", "joint"]:
			var n := (load(JOINT_GLB if k == "joint" else SLEEVE_GLB) as PackedScene).instantiate() as Node3D
			PartVisual.fix_vertex_colors(n)
			view.add_child(n)
			arm[k] = n
		for k in ["hand", "fore", "upper", "joint"]:
			for mi in (arm[k] as Node).find_children("*", "MeshInstance3D", true, false):
				(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		hands.append(arm)
	_update_sleeves()
