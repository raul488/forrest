class_name BuildingGen
extends RefCounted
## Builds one building from a WorldGen plan. Local frame: origin = centre of the site at foundation level
## (world y = plan.sy), local +Z = front. One MeshInstance3D with one surface per material (wall, roof, floor, trim,
## door, brick, found, glass: ambientCG PBR through Mats, vertex colour tints them) + one StaticBody3D with box shapes.
## Doorways and window holes stay open (walk-through); frames, sills, mullions, glass panes and swung-open door leaves
## are visual only. Everything is deterministic from plan.seed (detail code never draws from rng).
##
## Result keys: root (Node3D), slots (Array[Vector3] local loot positions, index = loot slot id),
## zombie_spawns (Array[Vector3] local), specials (Array of {kind, pos(local), yaw}), terminals/pumps (nodes).

const FY := 0.12          # floor top above the foundation level
const WALL_T := 0.25
const TRIM := Color(0.93, 0.92, 0.88)
const DOORCOL := Color(0.8, 0.62, 0.45)
## type -> [wall texture, tile m, roof texture, tile m, floor texture, tile m]
const MATS := {
	"shack": ["Planks037A", 1.4, "Metal064", 1.5, "Planks037A", 1.4],
	"cabin": ["Planks040", 1.3, "RoofingTiles013A", 1.6, "WoodFloor051", 1.4],
	"stone_house": ["Bricks089", 2.0, "RoofingTiles013A", 1.6, "Tiles139", 1.2],
	"concrete_house": ["Concrete034", 2.5, "RoofingTiles013A", 1.6, "Tiles141", 1.2],
	"ruined_brick_house": ["Bricks097", 1.2, "Metal064", 1.5, "Concrete049", 2.0],
	"ruined_stone_house": ["Bricks089", 2.0, "Metal064", 1.5, "Concrete049", 2.0],
	"ruined_barn": ["Planks037A", 1.6, "Metal064", 1.5, "Concrete049", 2.0],
	"ruined_ship": ["Metal064", 2.0, "Metal064", 2.0, "Planks037A", 1.4],
	"tower": ["Concrete034", 2.5, "Concrete047A", 2.0, "Concrete049", 2.0],
	"radio_mast": ["Concrete047A", 2.0, "Concrete034", 2.0, "Concrete049", 2.0],
	"radio_station": ["Concrete034", 2.5, "Concrete047A", 2.0, "Tiles141", 1.2],
	"school": ["Bricks060", 1.2, "Concrete047A", 2.0, "Tiles141", 1.2],
	"prison": ["Concrete049", 2.5, "Concrete047A", 2.0, "Concrete034", 2.0],
	"apartment_complex": ["PaintedPlaster017", 2.0, "Concrete047A", 2.0, "Tiles139", 1.2],
	"haunted_house": ["Planks037A", 1.4, "RoofingTiles013A", 1.6, "Planks037A", 1.4],
	"gas_station": ["PaintedPlaster017", 2.0, "PaintedMetal004", 1.6, "Concrete034", 2.0],
	"bus_stop": ["CorrugatedSteel007A", 1.4, "Metal064", 1.5, "Concrete034", 2.0],
}

var plan: Dictionary
var t: Dictionary
var mb: MeshBuilder
var surfs := {}                         # material key -> MeshBuilder (insertion order = surface order)
var _key := "wall"
var _tk := 0.4                          # how far vertex colours are lightened toward white (the texture carries the detail)
var _centre := Vector2.ZERO             # centre of the _house being built (which side of a wall is "inside")
var _ruin := false
var body := StaticBody3D.new()
var root := Node3D.new()
var rng: RandomNumberGenerator
var solids: Array = []                  # [floor_y, Rect2] things loot must not land inside
var floor_rects: Array = []             # {y, rect (x,z,w,d), attic}
var specials: Array = []
var zombie_spawns: Array = []
var pumps: Array = []
var terminals: Array = []
var wall_col: Color
var roof_col: Color

static func build(p: Dictionary) -> Dictionary:
	var g := BuildingGen.new()
	return g._run(p)

func _b(key: String) -> MeshBuilder:
	if not surfs.has(key):
		surfs[key] = MeshBuilder.new()
	return surfs[key]

## Switches the active material surface (walls are "wall"; roofs, slabs, trim... go to their own surface).
func _in(key: String) -> void:
	_key = key
	mb = _b(key)
	_tk = {"roof": 0.55, "trim": 0.9, "glass": 0.0, "door": 0.5, "found": 0.5, "floor": 0.5}.get(key, 0.4)

func _surface_mat(key: String) -> Material:
	var m: Array = MATS.get(plan["type"], MATS["cabin"])
	match key:
		"wall": return _pbr(m[0], m[1])
		"roof": return _pbr(m[2], m[3])
		"floor": return _pbr(m[4], m[5])
		"trim": return _pbr("PaintedPlaster017", 1.0)
		"door": return _pbr("Wood095", 0.8)
		"brick": return _pbr("Bricks097", 1.0)
		"found": return _pbr("Concrete034", 2.0)
		"glass": return Tex.glass()
	return MeshKit.material()

func _pbr(id: String, tile: float) -> Material:
	return Mats.pbr(id, tile, Color.WHITE, true, true) if Mats.has(id) else MeshKit.material()

func _run(p: Dictionary) -> Dictionary:
	plan = p
	_in("wall")
	t = BuildingData.TYPES[p["type"]]
	rng = WorldGen.rng(int(p["seed"]), 17)
	wall_col = (t["wall"] as Color) * (0.9 + rng.randf() * 0.2)
	wall_col.a = 1.0
	roof_col = t["roof"]
	root.name = "B_%s_%s" % [p["type"], p["id"]]
	body.collision_layer = Data.L_STRUCT
	body.collision_mask = 0
	root.add_child(body)
	var w: float = t["w"]
	var d: float = t["d"]
	var found := Color(0.22, 0.4, 0.14)
	if p["foundation"] == "concrete":
		found = Color(0.5, 0.5, 0.5)
	elif p["foundation"] == "asphalt":
		found = Color(0.12, 0.12, 0.13)
	if t.get("kind", "") == "gas":
		found = Color(0.16, 0.16, 0.17)
	_in("found")
	_box(Vector3(0, -0.03, 0), Vector3(w + 1.6, 0.3, d + 1.6), found)
	_in("wall")
	match t.get("kind", ""):
		"ship": _ship(w, d)
		"mast": _mast()
		"radio": _radio()
		"prison": _prison(w, d)
		"gas": _gas_station()
		"bus": _bus_stop()
		_:
			var opts := {"ruin": t.get("ruin", false), "rooms": t.get("rooms", 1), "corridor": t.get("corridor", false),
				"roof": t["roof_style"], "attic": t.get("attic", false), "sections": t.get("sections", 1), "haunted": t.get("haunted", false),
				"car_gap": t.get("special", "") == "fiat"}
			_house(Vector2.ZERO, w, d, t["floors"], t.get("fh", 3.0), wall_col, opts)
			if t.get("special", "") == "fiat":
				specials.append({"kind": "fiat", "pos": Vector3(0.0, FY + 0.8, 0.5), "yaw": 0.0})
				solids.append([FY, Rect2(-1.2, -1.8, 2.4, 4.2)])
	var mi := MeshInstance3D.new()
	var mesh := ArrayMesh.new()
	var keys: Array = []
	for k in surfs:
		var sb: MeshBuilder = surfs[k]
		if sb.v.size() > 0:
			sb.build(mesh)
			keys.append(k)
	mi.mesh = mesh
	for i in keys.size():
		mi.set_surface_override_material(i, _surface_mat(keys[i]))
	mi.visibility_range_end = 330.0
	root.add_child(mi)
	_zombie_spawns(w, d)
	return {"root": root, "slots": _loot_slots(int(p["loot_n"])), "zombie_spawns": zombie_spawns, "specials": specials, "pumps": pumps, "terminals": terminals}

# ------------------------------------------------------------------ primitives
func _box(c: Vector3, size: Vector3, col: Color, solid := true, basis := Basis.IDENTITY) -> void:
	mb.box(c, size, col.lerp(Color.WHITE, _tk), basis)
	if solid:
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = size
		cs.shape = bs
		cs.transform = Transform3D(basis, c)
		body.add_child(cs)

func _shade(c: Color, k: float) -> Color:
	return Color(c.r * k, c.g * k, c.b * k, 1.0)

## Wall from a to b (axis aligned, in the XZ plane). openings: [u0, u1, v0, v1] along/up the wall.
func _wall(a: Vector2, b: Vector2, y0: float, h: float, col: Color, openings: Array = [], th := WALL_T) -> void:
	var dir := (b - a)
	var length := dir.length()
	if length < 0.05:
		return
	dir = dir / length
	var cuts := openings.duplicate()
	cuts.sort_custom(func(p, q): return p[0] < q[0])
	var u := 0.0
	for o in cuts:
		if o[0] > u:
			_seg(a, dir, u, o[0], y0, 0.0, h, col, th)
		if o[2] > 0.0:
			_seg(a, dir, o[0], o[1], y0, 0.0, o[2], col, th)
		if o[3] < h:
			_seg(a, dir, o[0], o[1], y0, o[3], h, col, th)
		_detail(a, dir, y0, o, h, th)
		u = o[1]
	if u < length:
		_seg(a, dir, u, length, y0, 0.0, h, col, th)

## A visual-only box placed in wall coordinates: u along the wall, perp across it (+ = left of the wall direction), y centre.
func _wbox(a: Vector2, dir: Vector2, u: float, perp: float, y: float, sa: float, sh: float, sp: float, col: Color, key := "trim") -> void:
	var n := Vector2(-dir.y, dir.x)
	var p := a + dir * u + n * perp
	var prev := _key
	_in(key)
	_box(Vector3(p.x, y, p.y), Vector3(sa, sh, sp) if absf(dir.x) > 0.5 else Vector3(sp, sh, sa), col, false)
	_in(prev)

## Frame + leaf for a doorway, frame + sill + mullions + glass for a window (visual only: the opening stays walk-through).
func _detail(a: Vector2, dir: Vector2, y0: float, o: Array, h: float, th: float) -> void:
	if _ruin:
		return
	var u0: float = o[0]
	var u1: float = o[1]
	var v0: float = o[2]
	var v1: float = o[3]
	var wd := u1 - u0
	var hv := v1 - v0
	if wd < 0.5 or hv < 0.5 or v1 > h - 0.05 or v1 > 2.7:
		return
	var um := (u0 + u1) * 0.5
	var ym := y0 + (v0 + v1) * 0.5
	var dp := th + 0.06
	if v0 < 0.05:
		_wbox(a, dir, u0 + 0.04, 0.0, ym, 0.08, hv, dp, TRIM)
		_wbox(a, dir, u1 - 0.04, 0.0, ym, 0.08, hv, dp, TRIM)
		_wbox(a, dir, um, 0.0, y0 + v1 - 0.04, wd, 0.08, dp, TRIM)
		if hv <= 2.5 and wd < 2.0:
			var n := Vector2(-dir.y, dir.x)
			var side := 1.0 if (_centre - a).dot(n) >= 0.0 else -1.0
			_wbox(a, dir, u0 + 0.1, side * (th * 0.5 + (wd - 0.2) * 0.5 + 0.03), ym - 0.02, 0.05, hv - 0.06, wd - 0.2, DOORCOL, "door")
		return
	_wbox(a, dir, u0 + 0.035, 0.0, ym, 0.07, hv, dp, TRIM)
	_wbox(a, dir, u1 - 0.035, 0.0, ym, 0.07, hv, dp, TRIM)
	_wbox(a, dir, um, 0.0, y0 + v1 - 0.035, wd, 0.07, dp, TRIM)
	_wbox(a, dir, um, 0.0, y0 + v0 + 0.035, wd, 0.07, dp, TRIM)
	for sgn in [-1.0, 1.0]:
		_wbox(a, dir, um, sgn * (th * 0.5 + 0.07), y0 + v0 - 0.02, wd + 0.2, 0.05, 0.14, TRIM)
	_wbox(a, dir, um, 0.0, ym, 0.04, hv - 0.1, 0.06, TRIM)
	if hv > 0.8:
		_wbox(a, dir, um, 0.0, ym, wd - 0.1, 0.04, 0.06, TRIM)
	_wbox(a, dir, um, 0.0, ym, wd - 0.08, hv - 0.08, 0.02, Color.WHITE, "glass")

func _seg(a: Vector2, dir: Vector2, u0: float, u1: float, y0: float, v0: float, v1: float, col: Color, th: float) -> void:
	if u1 - u0 < 0.02 or v1 - v0 < 0.02:
		return
	var mid := a + dir * ((u0 + u1) * 0.5)
	var along := u1 - u0
	var size := Vector3(along if absf(dir.x) > 0.5 else th, v1 - v0, th if absf(dir.x) > 0.5 else along)
	_box(Vector3(mid.x, y0 + (v0 + v1) * 0.5, mid.y), size, col)

## Window holes + one door along a wall of `length`.
func _openings(length: float, door_u: float, door_w: float, windows: bool, extra: Array = []) -> Array:
	var out: Array = []
	if door_u >= 0.0:
		out.append([door_u - door_w * 0.5, door_u + door_w * 0.5, 0.0, 2.2])
	if windows:
		var n := maxi(1, int(length / 3.0))
		for i in n:
			var uc := length * (i + 0.5) / n
			if door_u >= 0.0 and absf(uc - door_u) < door_w * 0.5 + 0.9:
				continue
			out.append([uc - 0.6, uc + 0.6, 1.0, 2.1])
	for e in extra:
		out.append(e)
	return out

# ------------------------------------------------------------------ the generic building
## Multi-floor box building centred at `c` (local XZ). Records floor rects for loot.
func _house(c: Vector2, w: float, d: float, floors: int, fh: float, col: Color, o: Dictionary, bridge_floor := -1) -> void:
	var ruin: bool = o.get("ruin", false)
	_ruin = ruin
	_centre = c
	var x0 := c.x - w * 0.5
	var x1 := c.x + w * 0.5
	var z0 := c.y - d * 0.5
	var z1 := c.y + d * 0.5
	var attic: bool = o.get("attic", false)
	var levels := floors + (1 if attic else 0)
	if not ruin:
		_in("floor")
		_box(Vector3(c.x, FY + 0.012, c.y), Vector3(w - 0.3, 0.02, d - 0.3), Color(0.88, 0.84, 0.78), false)
		_in("wall")
	for f in floors:
		var y0 := FY + f * fh
		var door_u := w * (0.3 + rng.randf() * 0.4)
		var front := _openings(w, door_u if f == 0 and not o.get("garage", false) else -1.0, 1.4, true)
		if o.get("garage", false) and f == 0:
			front = [[w * 0.5 - 1.8, w * 0.5 + 1.8, 0.0, 2.8]]
		var back := _openings(w, w * 0.5 if (f == 0 and (w > 12.0 or o.get("corridor", false))) else -1.0, 1.4, true)
		var to_bridge: Array = [[d * 0.5 - 1.0, d * 0.5 + 1.0, 0.0, 2.2]] if f == bridge_floor else []
		var left := _openings(d, -1.0, 1.4, true, to_bridge if c.x > 0.0 else [])
		var right := _openings(d, -1.0, 1.4, true, to_bridge if c.x < 0.0 else [])
		var hs := [1.0, 1.0, 1.0, 1.0]
		if ruin:
			for i in 4:
				hs[i] = 0.3 + rng.randf() * 0.65
			var gap_w := 2.8 + rng.randf() * 1.4
			var gu := rng.randf() * (w - gap_w - 0.4)
			if o.get("car_gap", false):
				gu = (w - gap_w) * 0.5
			front = [[gu, gu + gap_w, 0.0, fh]]
			back = []
			left = []
			right = []
		var cf := _shade(col, 0.96 + 0.06 * f)
		if f == 0 and not ruin and not o.get("garage", false) and door_u >= 0.0:
			_in("found")           # porch slab in front of the main door
			_box(Vector3(x0 + door_u, FY + 0.05, z1 + WALL_T * 0.5 + 0.45), Vector3(2.3, 0.1, 0.9), Color(0.75, 0.75, 0.72))
			_in("wall")
		# order: front (+Z), back (-Z), left (-X), right (+X); u runs left->right / back->front
		_wall(Vector2(x0, z1), Vector2(x1, z1), y0, fh * hs[0], cf, front)
		_wall(Vector2(x0, z0), Vector2(x1, z0), y0, fh * hs[1], cf, back)
		_wall(Vector2(x0, z0), Vector2(x0, z1), y0, fh * hs[2], cf, left)
		_wall(Vector2(x1, z0), Vector2(x1, z1), y0, fh * hs[3], cf, right)
		# partitions
		var rooms: int = o.get("rooms", 1)
		var corridor: bool = o.get("corridor", false)
		if rooms > 1:
			for i in range(1, rooms):
				var px := x0 + w * i / rooms
				var du := clampf(d * 0.5 - 0.7 + (rng.randf() - 0.5) * d * 0.4, 0.2, d - 1.6)
				var dd: Array = [[du, du + 1.4, 0.0, 2.2]]
				if corridor:
					dd = [[d * 0.5 - 1.6, d * 0.5 + 1.6, 0.0, 2.4]]
				_wall(Vector2(px, z0), Vector2(px, z1), y0, fh * (hs[0] if ruin else 1.0), _shade(col, 0.88), dd, 0.2)
				solids.append([y0, Rect2(px - 0.15, z0, 0.3, d)])
			if corridor:
				for sgn in [-1.0, 1.0]:
					var cz: float = c.y + sgn * 1.5
					var doors: Array = []
					for i in rooms:
						var uc := w * (i + 0.5) / rooms
						doors.append([uc - 0.7, uc + 0.7, 0.0, 2.2])
					_wall(Vector2(x0, cz), Vector2(x1, cz), y0, fh, _shade(col, 0.9), doors, 0.2)
					solids.append([y0, Rect2(x0, cz - 0.15, w, 0.3)])
		elif o.get("sections", 1) > 1:
			var sx := x0 + w * 0.62
			_wall(Vector2(sx, z0), Vector2(sx, z1), y0, fh, _shade(col, 0.9), [[d * 0.5 - 0.7, d * 0.5 + 0.7, 0.0, 2.2]], 0.2)
			solids.append([y0, Rect2(sx - 0.15, z0, 0.3, d)])
		# stairs to the next level
		var stair_hole: Rect2 = Rect2()
		var has_stairs := (f < levels - 1) and not ruin
		var rise := fh
		if has_stairs:
			var run := minf(fh / tan(deg_to_rad(33.0)), d - 1.0)
			var xs := x0 + 0.5 if (f % 2 == 0) else x1 - 1.9
			if o.get("sections", 1) > 1:
				xs = x0 + 0.5
			var zb := z0 + 0.3
			var ang := atan2(rise, run)
			var len := sqrt(run * run + rise * rise) + 0.3
			var mid := Vector3(xs + 0.7, y0 + rise * 0.5, zb + run * 0.5)
			var nrm := Vector3(0, cos(ang), -sin(ang))
			_in("door")
			_box(mid - nrm * 0.15, Vector3(1.4, 0.3, len), _shade(col, 0.6), true, Basis(Vector3.RIGHT, -ang))
			_in("wall")
			stair_hole = Rect2(xs, zb - 0.05, 1.4, run + 0.05)
			solids.append([y0, Rect2(xs - 0.1, zb - 0.1, 1.6, run + 0.3)])
			solids.append([y0 + fh, stair_hole.grow(0.2)])
		# ceiling / floor slab above (with the stairwell hole)
		if f < levels - 1 or (f == floors - 1 and o.get("roof", "flat") == "flat"):
			var ys := y0 + fh - 0.125
			var sc := _shade(col, 0.75)
			_in("floor")
			if has_stairs:
				var h := stair_hole
				_box(Vector3((x0 + h.position.x) * 0.5, ys, c.y), Vector3(h.position.x - x0, 0.25, d + WALL_T), sc)
				_box(Vector3((h.end.x + x1) * 0.5, ys, c.y), Vector3(x1 - h.end.x, 0.25, d + WALL_T), sc)
				_box(Vector3((h.position.x + h.end.x) * 0.5, ys, (z0 + h.position.y) * 0.5), Vector3(h.size.x, 0.25, h.position.y - z0 + 0.01), sc)
				_box(Vector3((h.position.x + h.end.x) * 0.5, ys, (h.end.y + z1) * 0.5), Vector3(h.size.x, 0.25, z1 - h.end.y), sc)
			elif f < levels - 1:
				_box(Vector3(c.x, ys, c.y), Vector3(w + WALL_T, 0.25, d + WALL_T), sc)
			_in("wall")
		floor_rects.append({"y": y0, "rect": Rect2(x0 + 0.5, z0 + 0.5, w - 1.0, d - 1.0), "attic": false, "hole": stair_hole})
	# roof
	var top := FY + floors * fh
	var rs: String = o.get("roof", "flat")
	if attic:
		var y0a := top
		floor_rects.append({"y": y0a, "rect": Rect2(x0 + 1.0, z0 + 1.2, w - 2.0, d - 2.4), "attic": true, "hole": Rect2()})
	if rs == "flat" and not ruin:
		_in("roof")
		_box(Vector3(c.x, top + 0.1, c.y), Vector3(w + 0.5, 0.3, d + 0.5), roof_col)
		for sgn in [-1.0, 1.0]:
			_box(Vector3(c.x, top + 0.55, c.y + sgn * (d * 0.5 + 0.1)), Vector3(w + 0.5, 0.6, 0.2), _shade(roof_col, 1.2))
			_box(Vector3(c.x + sgn * (w * 0.5 + 0.1), top + 0.55, c.y), Vector3(0.2, 0.6, d + 0.5), _shade(roof_col, 1.2))
		_in("wall")
	elif rs == "gable":
		_gable(c, w, d, top, roof_col)
		_in("wall")
	if o.get("haunted", false):
		var tw := Vector2(x1 - 2.0, z1 - 2.0)
		var th := floors * fh + 6.0
		_box(Vector3(tw.x, FY + th * 0.5, tw.y), Vector3(4.0, th, 4.0), _shade(col, 0.9))
		_in("roof")
		mb.cyl(Vector3(tw.x, FY + th, tw.y), 3.2, 0.0, 4.5, 8, roof_col.lerp(Color.WHITE, _tk))
		_in("wall")
	if ruin:
		for i in 8 + rng.randi() % 6:
			var rp := Vector3(c.x + (rng.randf() - 0.5) * (w + 2.0), 0.25, c.y + (rng.randf() - 0.5) * (d + 2.0))
			var sz := Vector3(0.3 + rng.randf() * 0.8, 0.2 + rng.randf() * 0.5, 0.3 + rng.randf() * 0.8)
			_box(rp, sz, _shade(col, 0.6 + rng.randf() * 0.3), true, Basis.from_euler(Vector3(rng.randf() * 0.5, rng.randf() * TAU, rng.randf() * 0.5)))

func _gable(c: Vector2, w: float, d: float, top: float, col: Color) -> void:
	var ang := deg_to_rad(28.0)
	var half := d * 0.5
	var slab_len := half / cos(ang) + 0.5
	var rise := half * tan(ang)
	_in("roof")
	for sgn in [-1.0, 1.0]:
		var mid := Vector3(c.x, top + rise * 0.5 + 0.1, c.y + sgn * half * 0.5)
		_box(mid, Vector3(w + 0.8, 0.18, slab_len), col, true, Basis(Vector3.RIGHT, sgn * ang))
	_box(Vector3(c.x, top + rise + 0.2, c.y), Vector3(w + 0.9, 0.14, 0.34), _shade(col, 0.8), false)   # ridge cap
	_in("wall")
	if not _ruin and w >= 6.0 and t.get("kind", "") == "":
		_in("brick")       # chimney through the ridge
		var chx := c.x - w * 0.3
		_box(Vector3(chx, top + rise * 0.5 + 0.9, c.y), Vector3(0.75, rise + 1.6, 0.75), Color(0.8, 0.8, 0.8), false)
		_box(Vector3(chx, top + rise + 1.75, c.y), Vector3(0.95, 0.12, 0.95), Color(0.6, 0.6, 0.6), false)
		_in("wall")
	# gable end triangles (visual only)
	for sx in [-1.0, 1.0]:
		var x: float = c.x + sx * (w * 0.5 + 0.05)
		var a := Vector3(x, top, c.y - half)
		var b := Vector3(x, top, c.y + half)
		var r := Vector3(x, top + rise, c.y)
		mb.tri(a, b, r, _shade(wall_col, 0.95), Vector3(sx, 0, 0))

# ------------------------------------------------------------------ loot / zombie slots
func _loot_slots(n: int) -> Array:
	var out: Array = []
	if floor_rects.is_empty():
		return out
	var r := WorldGen.rng(int(plan["seed"]), 23)
	var attic_idx := -1
	for i in floor_rects.size():
		if floor_rects[i]["attic"]:
			attic_idx = i
	for i in n:
		var fi := r.randi() % floor_rects.size()
		if attic_idx >= 0 and r.randf() < 0.3:
			fi = attic_idx                       # the concrete-house attic hides a share of the loot
		var fr: Dictionary = floor_rects[fi]
		var rect: Rect2 = fr["rect"]
		var pos := Vector3(rect.position.x + r.randf() * rect.size.x, fr["y"] + 0.4, rect.position.y + r.randf() * rect.size.y)
		for tries in 8:
			if _blocked(fr, pos):
				pos = Vector3(rect.position.x + r.randf() * rect.size.x, fr["y"] + 0.4, rect.position.y + r.randf() * rect.size.y)
			else:
				break
		out.append(pos)
	return out

func _blocked(fr: Dictionary, p: Vector3) -> bool:
	var q := Vector2(p.x, p.z)
	if (fr["hole"] as Rect2).size != Vector2.ZERO and (fr["hole"] as Rect2).grow(0.6).has_point(q):
		return true
	for s in solids:
		if absf(float(s[0]) - float(fr["y"])) < 0.5 and (s[1] as Rect2).grow(0.35).has_point(q):
			return true
	return false

func _zombie_spawns(w: float, d: float) -> void:
	var n: int = plan["zombies_n"]
	var r := WorldGen.rng(int(plan["seed"]), 29)
	for i in n:
		if i % 2 == 0 and not floor_rects.is_empty():
			var fr: Dictionary = floor_rects[r.randi() % floor_rects.size()]
			var rect: Rect2 = fr["rect"]
			var p := Vector3(rect.position.x + r.randf() * rect.size.x, fr["y"] + 0.2, rect.position.y + r.randf() * rect.size.y)
			if not _blocked(fr, p):
				zombie_spawns.append(p)
				continue
		var ang := r.randf() * TAU
		zombie_spawns.append(Vector3(cos(ang) * (w * 0.5 + 4.0), 0.3, sin(ang) * (d * 0.5 + 4.0)))

# ------------------------------------------------------------------ special structures
func _bus_stop() -> void:
	var c := wall_col
	_box(Vector3(0, 1.1, -0.95), Vector3(4.6, 2.2, 0.15), c)
	_box(Vector3(-2.2, 1.1, 0.0), Vector3(0.15, 2.2, 2.0), c)
	_box(Vector3(2.2, 1.1, 0.0), Vector3(0.15, 2.2, 2.0), c)
	_box(Vector3(0, 2.3, 0.0), Vector3(4.9, 0.18, 2.9), roof_col)
	_box(Vector3(0, 0.55, -0.55), Vector3(2.4, 0.1, 0.5), Color(0.4, 0.28, 0.16))
	_box(Vector3(-1.0, 0.3, -0.55), Vector3(0.12, 0.35, 0.4), Color(0.2, 0.2, 0.2))
	_box(Vector3(1.0, 0.3, -0.55), Vector3(0.12, 0.35, 0.4), Color(0.2, 0.2, 0.2))
	floor_rects.append({"y": FY, "rect": Rect2(-1.8, -0.8, 3.6, 1.6), "attic": false, "hole": Rect2()})

func _mast() -> void:
	_house(Vector2(-3.6, 0), 3.4, 3.4, 1, 3.0, wall_col, {"roof": "flat"})
	var steel := Color(0.55, 0.55, 0.58)
	var h := 38.0
	var mx := 3.0
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_box(Vector3(mx + sx * 0.9, FY + h * 0.5, sz * 0.9), Vector3(0.16, h, 0.16), steel)
	var y := 2.0
	while y < h:
		_box(Vector3(mx, FY + y, 0.9), Vector3(1.8, 0.07, 0.07), steel, false)
		_box(Vector3(mx, FY + y, -0.9), Vector3(1.8, 0.07, 0.07), steel, false)
		_box(Vector3(mx - 0.9, FY + y, 0.0), Vector3(0.07, 0.07, 1.8), steel, false)
		_box(Vector3(mx + 0.9, FY + y, 0.0), Vector3(0.07, 0.07, 1.8), steel, false)
		y += 3.0
	var beacon := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.35
	sm.height = 0.7
	beacon.mesh = sm
	var em := StandardMaterial3D.new()
	em.albedo_color = Color(1, 0.1, 0.1)
	em.emission_enabled = true
	em.emission = Color(1, 0.1, 0.1)
	em.emission_energy_multiplier = 3.0
	beacon.material_override = em
	beacon.position = Vector3(mx, FY + h + 0.4, 0)
	root.add_child(beacon)

func _radio() -> void:
	var o := {"roof": "flat", "rooms": 1}
	_house(Vector2(-11.0, 0), 8.0, 8.0, 4, 3.2, wall_col, o, 2)
	_house(Vector2(11.0, 0), 8.0, 8.0, 4, 3.2, wall_col, o, 2)
	var y := FY + 2 * 3.2
	_box(Vector3(0, y - 0.125, 0.0), Vector3(14.2, 0.25, 3.0), _shade(wall_col, 0.7))
	for sz in [-1.0, 1.0]:
		_box(Vector3(0, y + 0.55, sz * 1.4), Vector3(14.2, 1.1, 0.15), _shade(wall_col, 0.8))
	_box(Vector3(0, y + 2.6, 0.0), Vector3(14.2, 0.2, 3.0), roof_col)
	for sz in [-1.0, 1.0]:
		_box(Vector3(0, y + 1.9, sz * 1.45), Vector3(14.2, 1.4, 0.1), Color(0.4, 0.6, 0.65), false)
	floor_rects.append({"y": y, "rect": Rect2(-6.5, -1.2, 13.0, 2.4), "attic": false, "hole": Rect2()})
	# antenna on the west tower
	_box(Vector3(-11.0, FY + 4 * 3.2 + 6.0, 0), Vector3(0.25, 12.0, 0.25), Color(0.6, 0.6, 0.62))

func _prison(w: float, d: float) -> void:
	var wc := wall_col
	var h := 4.5
	var gate := [[w * 0.5 - 1.8, w * 0.5 + 1.8, 0.0, 3.6]]
	_wall(Vector2(-w * 0.5, d * 0.5), Vector2(w * 0.5, d * 0.5), FY, h, wc, gate, 0.5)
	_wall(Vector2(-w * 0.5, -d * 0.5), Vector2(w * 0.5, -d * 0.5), FY, h, wc, [], 0.5)
	_wall(Vector2(-w * 0.5, -d * 0.5), Vector2(-w * 0.5, d * 0.5), FY, h, wc, [], 0.5)
	_wall(Vector2(w * 0.5, -d * 0.5), Vector2(w * 0.5, d * 0.5), FY, h, wc, [], 0.5)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_box(Vector3(sx * (w * 0.5 - 1.2), FY + 3.5, sz * (d * 0.5 - 1.2)), Vector3(2.6, 7.0, 2.6), _shade(wc, 0.85))
			_box(Vector3(sx * (w * 0.5 - 1.2), FY + 7.3, sz * (d * 0.5 - 1.2)), Vector3(3.2, 0.3, 3.2), roof_col)
	var o := {"roof": "flat", "rooms": 9, "corridor": false}
	_house(Vector2(0, -d * 0.5 + 6.5), w - 10.0, 10.0, 2, 3.0, _shade(wc, 1.05), o)

func _ship(w: float, d: float) -> void:
	var wood := wall_col
	var lean := 0.0
	var hull := Basis.from_euler(Vector3(0, 0, lean))
	_box(Vector3(0, 0.45, 0), Vector3(w, 0.5, d - 2.0), _shade(wood, 0.8), true, hull)
	for sz in [-1.0, 1.0]:
		var b := Basis.from_euler(Vector3(sz * 0.3, 0, lean))
		_box(Vector3(0, 1.9, sz * (d * 0.5 - 0.7)), Vector3(w - 3.0, 3.2, 0.35), wood, true, b)
	# bow: two angled planks meeting at a point
	for sz in [-1.0, 1.0]:
		_box(Vector3(w * 0.5 - 1.2, 1.7, sz * (d * 0.5 - 1.7)), Vector3(4.2, 3.0, 0.35), wood, true, Basis.from_euler(Vector3(sz * 0.3, -sz * 0.45, lean)))
	_box(Vector3(-w * 0.5 + 0.2, 1.7, 0), Vector3(0.4, 3.0, d - 1.0), _shade(wood, 0.9))
	# stern cabin + broken mast
	_house(Vector2(-w * 0.5 + 3.8, 0), 6.0, 4.4, 1, 2.6, _shade(wood, 1.1), {"roof": "flat"})
	mb.cyl(Vector3(2.0, 0.6, 0), 0.35, 0.22, 7.0, 7, _shade(wood, 0.7))
	_box(Vector3(2.0, 3.6, 0), Vector3(0.8, 0.2, 0.3), _shade(wood, 0.7), false)
	floor_rects.append({"y": 0.6, "rect": Rect2(-w * 0.5 + 7.5, -d * 0.5 + 1.8, w - 12.0, d - 3.6), "attic": false, "hole": Rect2()})
	root.rotation.z = 0.0

func _gas_station() -> void:
	var w: float = t["w"]
	var d: float = t["d"]
	var white := Color(0.85, 0.85, 0.82)
	var red := roof_col
	# shop (back left) + garage bay (back right)
	var shop_w := 12.0
	var shop_d := 7.0
	var sc := Vector2(-w * 0.5 + shop_w * 0.5 + 0.5, -d * 0.5 + shop_d * 0.5 + 0.4)
	_house(sc, shop_w, shop_d, 1, 3.4, wall_col, {"roof": "flat"})
	var gc := Vector2(w * 0.5 - 3.9, sc.y)
	_house(gc, 7.0, shop_d, 1, 3.6, _shade(wall_col, 0.9), {"roof": "flat", "garage": true})
	solids.append([FY, Rect2(gc.x - 1.2, gc.y - 1.8, 2.4, 3.6)])
	# counter + terminal inside the shop
	_box(Vector3(sc.x + 1.5, FY + 0.5, sc.y - 1.2), Vector3(4.0, 1.0, 0.8), Color(0.35, 0.25, 0.18))
	solids.append([FY, Rect2(sc.x - 0.6, sc.y - 1.6, 4.2, 1.0)])
	for i in 3:
		_box(Vector3(sc.x - 3.0 + i * 1.8, FY + 0.9, sc.y - shop_d * 0.5 + 0.6), Vector3(1.4, 1.8, 0.5), Color(0.5, 0.5, 0.55))
		solids.append([FY, Rect2(sc.x - 3.7 + i * 1.8, sc.y - shop_d * 0.5 + 0.3, 1.4, 0.6)])
	var term := Terminal.make_terminal(root, Vector3(sc.x + 2.4, FY + 1.15, sc.y - 1.2))
	term.pad = Vector3(sc.x + 0.4, FY + 1.15, sc.y - 1.0)
	terminals.append(term)
	# canopy
	var cx := -1.5
	var cz := d * 0.5 - 6.0
	_in("roof")
	_box(Vector3(cx, FY + 5.0, cz), Vector3(16.0, 0.4, 9.0), red)
	_in("wall")
	_box(Vector3(cx, FY + 4.6, cz), Vector3(16.2, 0.3, 9.2), white, false)
	for px in [-7.0, 7.0]:
		for pz in [-3.5, 3.5]:
			_box(Vector3(cx + px, FY + 2.5, cz + pz), Vector3(0.45, 5.0, 0.45), white)
	# canopy floodlights: on only while DayNight says it is dark
	for lx in [-5.0, 4.0]:
		var fl := OmniLight3D.new()
		fl.position = Vector3(cx + lx, FY + 4.4, cz)
		fl.omni_range = 14.0
		fl.light_energy = 2.2
		fl.light_color = Color(1.0, 0.92, 0.75)
		root.add_child(fl)
		if DayNight.current != null:
			DayNight.current.register_lamp(fl)
		else:
			fl.visible = false
	# pump islands (+ pumps with finite reservoirs)
	var kinds := [["gasoline", Color(0.15, 0.55, 0.25)], ["gasoline", Color(0.15, 0.55, 0.25)], ["diesel", Color(0.15, 0.15, 0.15)], ["coolant", Color(0.1, 0.65, 0.35)], ["oil", Color(0.85, 0.7, 0.1)]]
	var xs := [-6.0, -3.0, 0.0, 3.0, 5.5]
	for i in kinds.size():
		var x: float = cx + xs[i]
		_box(Vector3(x, FY + 0.125, cz), Vector3(1.4, 0.25, 3.6), Color(0.55, 0.55, 0.55))
		var pk: String = kinds[i][0]
		_box(Vector3(x, FY + 0.25 + 0.65, cz - 1.0), Vector3(0.6, 1.3, 0.5), kinds[i][1])
		_box(Vector3(x, FY + 0.25 + 0.65, cz + 1.0), Vector3(0.6, 1.3, 0.5), kinds[i][1])
		for side in [-1.0, 1.0]:
			var pump := Pump.new()
			pump.name = "Pump_%s_%d_%d" % [pk, i, int(side)]
			pump.fluid = pk
			pump.pump_key = "%s:%d:%d" % [plan["id"], i, int(side)]
			pump.position = Vector3(x, FY + 0.25, cz + side * 1.0)
			pump.tap_local = Vector3(0.0, 0.55, -side * 0.65)
			root.add_child(pump)
			pumps.append(pump)
			var lab := Label3D.new()
			lab.text = pk.to_upper()
			lab.pixel_size = 0.006
			lab.position = Vector3(x, FY + 1.75, cz + side * 1.0 + 0.0)
			lab.rotation.y = 0.0 if side < 0 else PI
			lab.modulate = Color.WHITE
			lab.outline_size = 4
			lab.billboard = BaseMaterial3D.BILLBOARD_DISABLED
			root.add_child(lab)
	# sign pole
	_box(Vector3(w * 0.5 - 0.6, FY + 3.5, d * 0.5 + 0.2), Vector3(0.3, 7.0, 0.3), Color(0.3, 0.3, 0.32))
	_in("roof")
	_box(Vector3(w * 0.5 - 0.6, FY + 7.3, d * 0.5 + 0.2), Vector3(3.4, 1.6, 0.25), red, false)
	_in("wall")
	var sign_lab := Label3D.new()
	sign_lab.text = "GAS\nFUEL  OIL  COOLANT"
	sign_lab.pixel_size = 0.012
	sign_lab.position = Vector3(w * 0.5 - 0.6, FY + 7.3, d * 0.5 + 0.36)
	sign_lab.outline_size = 6
	root.add_child(sign_lab)
	specials.append({"kind": "ev_fiat", "pos": Vector3(gc.x, FY + 0.8, gc.y), "yaw": 0.0})
