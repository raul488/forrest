class_name WorldGen
extends RefCounted
## Deterministic, thread-safe world generator (pure functions of seed + coordinates, no scene access).
## Chunk = 64 m, terrain grid step 2 m. Travel direction of the road is +Z (the garage faces +Z);
## "right-hand side" = -X when travelling +Z.  Everything random comes from rng(seed, a, b, c).

const CHUNK := 64.0
const STEP := 2.0
const N := 32                        # cells per chunk side
const WATER := -1.0
const SPAWN_FLAT := 45.0             # terrain is exactly y=0 inside this radius (starter-house site)
const SPAWN_BLEND := 130.0
const ROAD_X0 := -26.0
const ROAD_FLAT := 5.0               # terrain == road height within this distance of the centre line
const ROAD_BLEND := 24.0
const ROAD_HALF := 3.2               # dirt ribbon half-width
const FEAT := 500.0                  # one road feature (rock / arch / lake) per 500 m cell
const TUNNEL_LIMIT := 2500.0         # |z| beyond which massive rocks are bypassed instead of tunnelled
const HOLE := Rect2(0.0, 0.0, 4.0, 6.0)   # terrain hole above the starter-house basement pit
const POLE_GAP := 40.0

static var seed_ := 126126
static var n_base: FastNoiseLite
static var n_detail: FastNoiseLite
static var n_biome: FastNoiseLite
static var n_high: FastNoiseLite
static var n_color: FastNoiseLite
static var n_rx: FastNoiseLite
static var n_rx2: FastNoiseLite
static var n_ry: FastNoiseLite
static var n_ry2: FastNoiseLite

static func _mk(freq: float, octaves: int, off: int) -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.seed = seed_ + off
	n.frequency = freq
	if octaves > 1:
		n.fractal_type = FastNoiseLite.FRACTAL_FBM
		n.fractal_octaves = octaves
	else:
		n.fractal_type = FastNoiseLite.FRACTAL_NONE
	return n

static func setup(s: int) -> void:
	seed_ = s
	n_base = _mk(0.0045, 4, 1)
	n_detail = _mk(0.045, 2, 2)
	n_biome = _mk(0.0016, 3, 3)
	n_high = _mk(0.0011, 2, 4)
	n_color = _mk(0.05, 2, 5)
	n_rx = _mk(0.0009, 2, 6)
	n_rx2 = _mk(0.003, 1, 7)
	n_ry = _mk(0.0025, 2, 8)
	n_ry2 = _mk(0.011, 1, 9)

static func mix(a: int, b: int, c: int = 0, d: int = 0) -> int:
	var h := (seed_ * 2654435761 + a * 374761393 + b * 668265263 + c * 2147483629 + d * 1274126177) & 0xFFFFFFFF
	h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF
	h = ((h ^ (h >> 16)) * 2246822519) & 0xFFFFFFFF
	return h ^ (h >> 15)

static func rng(a: int, b: int, c: int = 0, d: int = 0) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = mix(a, b, c, d)
	return r

static func smax(a: float, b: float, k: float) -> float:
	return 0.5 * (a + b + sqrt((a - b) * (a - b) + k * k))

# ------------------------------------------------------------------ road centre line
static func road_x_base(z: float) -> float:
	var m := smoothstep(70.0, 240.0, absf(z))
	return ROAD_X0 + (n_rx.get_noise_2d(z, 0.0) * 58.0 + n_rx2.get_noise_2d(z, 0.0) * 7.0) * m

static func road_y_base(z: float) -> float:
	var m := smoothstep(90.0, 260.0, absf(z))
	var raw := (n_ry.get_noise_2d(z, 0.0) * 8.0 + n_ry2.get_noise_2d(z, 0.0) * 1.2) * m
	return smax(raw, 0.8 * m, 0.9 * m)           # keeps the road above the lake surface

## One feature per 500 m cell of the road: massive rock / log arch / lake the road bridges. {} = nothing.
static func feature(k: int) -> Dictionary:
	var r := rng(k, 11)
	var z := k * FEAT + r.randf_range(130.0, 370.0)
	var roll := r.randf()
	var side := 1.0 if r.randf() < 0.5 else -1.0
	var size_a := r.randf()
	var size_b := r.randf()
	var az := absf(z)
	if az < 260.0:
		return {}
	var f := {"k": k, "z": z, "x": road_x_base(z), "y": road_y_base(z), "side": side, "seed": r.randi()}
	if roll < 0.42 and (roll < 0.30 or az > 1500.0):
		# rocks and arches sit where the base road is straightest so tunnels / detours stay gentle
		var best := 1e9
		for i in 7:
			var zc := k * FEAT + 130.0 + i * 40.0
			var sl := absf(road_x_base(zc + 8.0) - road_x_base(zc - 8.0))
			if sl < best:
				best = sl
				z = zc
		f["z"] = z
		f["x"] = road_x_base(z)
		f["y"] = road_y_base(z)
	if roll < 0.30:
		f["kind"] = "rock"
		f["R"] = 14.0 + size_a * 5.0
		f["tunnel"] = az < TUNNEL_LIMIT
	elif roll < 0.42 and az > 1500.0:
		f["kind"] = "arch"
		f["mossy"] = size_a < 0.5
		f["R"] = 13.0 + size_b * 4.0
	elif roll < 0.78:
		f["kind"] = "lake"
		f["x"] += (size_b - 0.5) * 30.0
		f["rx"] = 34.0 + size_a * 36.0
		f["rz"] = 26.0 + size_b * 24.0
	else:
		return {}
	return f

static func _near_features(z: float) -> Array:
	var k := floori(z / FEAT)
	var out := []
	for kk in [k - 1, k, k + 1]:
		var f := feature(kk)
		if not f.is_empty() and f["kind"] == "rock":
			out.append(f)
	return out

## Final road centre x at z: base curve, straightened through tunnels, swerving around bypassed rocks.
static func road_x(z: float) -> float:
	var x := road_x_base(z)
	for f in _near_features(z):
		var dz := z - float(f["z"])
		var R: float = f["R"]
		if f["tunnel"]:
			x = lerpf(x, f["x"], 1.0 - smoothstep(R + 6.0, R * 8.0, absf(dz)))
		else:
			var u := dz / (R * 8.0)
			if absf(u) < 1.0:
				x += float(f["side"]) * (R + 10.0) * 0.5 * (1.0 + cos(PI * u))
	return x

static func road_y(z: float) -> float:
	var y := road_y_base(z)
	for f in _near_features(z):
		if f["tunnel"]:
			var R: float = f["R"]
			y = lerpf(y, f["y"], 1.0 - smoothstep(R + 6.0, R * 8.0, absf(z - float(f["z"]))))
	return y

# ------------------------------------------------------------------ lakes
## Flat list [x, z, rx, rz, ...] of lakes that may touch the rectangle.
static func lakes_in(x0: float, z0: float, x1: float, z1: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for k in range(floori((z0 - 60.0) / FEAT) - 1, floori((z1 + 60.0) / FEAT) + 2):
		var f := feature(k)
		if f.is_empty() or f["kind"] != "lake":
			continue
		if f["x"] + f["rx"] < x0 or f["x"] - f["rx"] > x1:
			continue
		out.append_array(PackedFloat32Array([f["x"], f["z"], f["rx"], f["rz"]]))
	var C := 450.0
	for i in range(floori((x0 - 90.0) / C), floori((x1 + 90.0) / C) + 1):
		for j in range(floori((z0 - 90.0) / C), floori((z1 + 90.0) / C) + 1):
			var r := rng(i, j, 29)
			var roll := r.randf()
			var cx := (i + r.randf_range(0.2, 0.8)) * C
			var cz := (j + r.randf_range(0.2, 0.8)) * C
			var rx := r.randf_range(25.0, 80.0)
			var rz := r.randf_range(25.0, 80.0)
			if roll > 0.14 or Vector2(cx, cz).length() < 220.0 or absf(cx - road_x_base(cz)) < rx + 110.0:
				continue
			out.append_array(PackedFloat32Array([cx, cz, rx, rz]))
	return out

static func lake_s(lakes: PackedFloat32Array, x: float, z: float) -> float:
	var s := 0.0
	var i := 0
	while i < lakes.size():
		var dx := (x - lakes[i]) / lakes[i + 2]
		var dz := (z - lakes[i + 1]) / lakes[i + 3]
		var d2 := dx * dx + dz * dz
		if d2 < 1.0:
			s = maxf(s, 1.0 - smoothstep(0.3, 1.0, d2))
		i += 4
	return s

# ------------------------------------------------------------------ terrain height
static func spawn_mask(x: float, z: float) -> float:
	return smoothstep(SPAWN_FLAT, SPAWN_BLEND, sqrt(x * x + z * z))

static func highland(x: float, z: float) -> float:
	var d := sqrt(x * x + z * z)
	var thr := lerpf(0.75, 0.15, smoothstep(800.0, 4500.0, d))
	return smoothstep(thr, thr + 0.2, n_high.get_noise_2d(x, z))

static func grass_amount(x: float, z: float) -> float:
	var d := sqrt(x * x + z * z)
	var thr := lerpf(0.4, 0.02, smoothstep(0.0, 5000.0, d))
	return smoothstep(thr, thr + 0.16, n_biome.get_noise_2d(x, z))

static func base_height(x: float, z: float) -> float:
	var h := n_base.get_noise_2d(x, z) * 16.0 + 6.0 + n_detail.get_noise_2d(x, z) * 1.1
	return h + highland(x, z) * (6.0 + 5.0 * n_detail.get_noise_2d(x * 0.3, z * 0.3))

## Foundation flattening: sites = [x, z, hx, hz, sy, blend, ...]. Applied last so buildings can stand on lakes.
static func site_blend(h: float, x: float, z: float, sites: PackedFloat32Array) -> float:
	var i := 0
	while i < sites.size():
		var dx := maxf(absf(x - sites[i]) - sites[i + 2], 0.0)
		var dz := maxf(absf(z - sites[i + 1]) - sites[i + 3], 0.0)
		var dd := sqrt(dx * dx + dz * dz)
		if dd < sites[i + 5]:
			h = lerpf(h, sites[i + 4], 1.0 - smoothstep(0.0, sites[i + 5], dd))
		i += 6
	return h

static func in_sites(x: float, z: float, sites: PackedFloat32Array, pad: float) -> bool:
	var i := 0
	while i < sites.size():
		if absf(x - sites[i]) < sites[i + 2] + pad and absf(z - sites[i + 1]) < sites[i + 3] + pad:
			return true
		i += 6
	return false

static func height_core(x: float, z: float, rx: float, ry: float, lakes: PackedFloat32Array, sites := PackedFloat32Array()) -> float:
	var m := spawn_mask(x, z)
	var h := 0.0
	if m > 0.0:
		h = base_height(x, z) * m
	var dx := absf(x - rx)
	if dx < ROAD_BLEND:
		h = lerpf(h, ry, 1.0 - smoothstep(ROAD_FLAT, ROAD_BLEND, dx))
	if lakes.size() > 0:
		var s := lake_s(lakes, x, z)
		if s > 0.0:
			h = lerpf(h, WATER - 3.5, s)
	if sites.size() > 0:
		h = site_blend(h, x, z, sites)
	return h

static func height(x: float, z: float) -> float:
	var sites := site_array(plans_in_rect(x - 1.0, z - 1.0, x + 1.0, z + 1.0, 12.0))
	return height_core(x, z, road_x(z), road_y(z), lakes_in(x - 1.0, z - 1.0, x + 1.0, z + 1.0), sites)

# ------------------------------------------------------------------ chunk data (thread-safe)
static func is_hole_cell(wx: float, wz: float) -> bool:
	return wx >= HOLE.position.x and wx + STEP <= HOLE.end.x and wz >= HOLE.position.y and wz + STEP <= HOLE.end.y

static func generate_chunk(cx: int, cz: int) -> Dictionary:
	var x0 := cx * CHUNK
	var z0 := cz * CHUNK
	var lakes := lakes_in(x0 - 4.0, z0 - 4.0, x0 + CHUNK + 4.0, z0 + CHUNK + 4.0)
	var plans := plans_in_rect(x0 - 4.0, z0 - 4.0, x0 + CHUNK + 4.0, z0 + CHUNK + 4.0, 10.0)
	var sites := site_array(plans)
	var P := N + 3                        # padded grid: border row/col feeds the normals
	var hs := PackedFloat32Array()
	hs.resize(P * P)
	var rxs := PackedFloat32Array()
	rxs.resize(P)
	var minh := 1e9
	for j in P:
		var z := z0 + (j - 1) * STEP
		var rx := road_x(z)
		var ry := road_y(z)
		rxs[j] = rx
		for i in P:
			var h := height_core(x0 + (i - 1) * STEP, z, rx, ry, lakes, sites)
			hs[j * P + i] = h
			if i > 0 and i < P - 1 and j > 0 and j < P - 1:
				minh = minf(minh, h)
	var V := N + 1
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	# wrap base of the planar ground textures: one value per chunk (from its centre), so no triangle ever spans the
	# 1024 m wrap (a per-vertex floor() made the cells on every x = 1024k / z = 1024k line stretch the texture)
	var wrap := Vector2(floorf((x0 + CHUNK * 0.5) / 1024.0), floorf((z0 + CHUNK * 0.5) / 1024.0)) * 1024.0
	verts.resize(V * V)
	norms.resize(V * V)
	cols.resize(V * V)
	uvs.resize(V * V)
	uv2s.resize(V * V)
	for j in V:
		for i in V:
			var pi := (j + 1) * P + (i + 1)
			var h := hs[pi]
			var wx := x0 + i * STEP
			var wz := z0 + j * STEP
			var nrm := Vector3(hs[pi - 1] - hs[pi + 1], 2.0 * STEP, hs[pi - P] - hs[pi + P]).normalized()
			verts[j * V + i] = Vector3(wx, h, wz)
			norms[j * V + i] = nrm
			cols[j * V + i] = _terrain_splat(wx, wz, h)
			uvs[j * V + i] = Vector2(wx - rxs[j + 1], 0.0)
			uv2s[j * V + i] = wrap
	var idx := PackedInt32Array()
	for j in N:
		for i in N:
			if is_hole_cell(x0 + i * STEP, z0 + j * STEP):
				continue
			var a := j * V + i
			var b := a + 1
			var c := a + V
			var d := c + 1
			# clockwise seen from above (Godot front faces)
			idx.append_array(PackedInt32Array([a, b, c, b, d, c]))
	var data := {"cx": cx, "cz": cz, "verts": verts, "norms": norms, "cols": cols, "uvs": uvs, "uv2s": uv2s, "idx": idx,
		"has_water": minh < WATER, "min_h": minh}
	data["props"] = _props(cx, cz, lakes, sites)
	var owned := []
	for pl in plans:
		if pl["x"] >= x0 and pl["x"] < x0 + CHUNK and pl["z"] >= z0 and pl["z"] < z0 + CHUNK:
			owned.append(pl)
	data["buildings"] = owned
	return data

## Splat data for shaders/terrain.gdshader (not part of chunk_hash): r meadow, g highland, b shore, a macro brightness noise.
static func _terrain_splat(x: float, z: float, h: float) -> Color:
	return Color(grass_amount(x, z), highland(x, z), 1.0 - smoothstep(WATER - 0.5, WATER + 0.9, h), n_color.get_noise_2d(x, z) * 0.5 + 0.5)

static func _terrain_color(x: float, z: float, h: float, ny: float, road_dx: float) -> Color:
	var g := grass_amount(x, z)
	var hi := highland(x, z)
	var forest := Color(0.14, 0.23, 0.10)
	var meadow := Color(0.30, 0.48, 0.16)
	var rocky := Color(0.36, 0.34, 0.30)
	var c := forest.lerp(meadow, g).lerp(rocky, hi * 0.7)
	c = c * (0.82 + 0.36 * (n_color.get_noise_2d(x, z) * 0.5 + 0.5))
	var slope := 1.0 - ny
	c = c.lerp(Color(0.40, 0.39, 0.36), smoothstep(0.18, 0.4, slope))
	c = c.lerp(Color(0.42, 0.37, 0.25), 1.0 - smoothstep(WATER - 0.5, WATER + 0.9, h))
	c = c.lerp(Color(0.36, 0.28, 0.18), (1.0 - smoothstep(2.5, 8.0, road_dx)) * 0.85)
	c.a = 1.0
	return c

# ------------------------------------------------------------------ building plans (pure, deterministic)
const BCELL := 200.0

static func _finish_plan(type: String, id: String, px: float, pz: float, q: int, seed: int, roadside: bool) -> Dictionary:
	var t: Dictionary = BuildingData.TYPES[type]
	var fp := BuildingData.footprint(type, q)
	var lakes := lakes_in(px - 40.0, pz - 40.0, px + 40.0, pz + 40.0)
	var h := height_core(px, pz, road_x(pz), road_y(pz), lakes)
	var foundation := "leafy_grass"
	var sy := h
	if h < WATER + 0.2:
		foundation = "asphalt"
		sy = WATER + 0.35
	elif highland(px, pz) > 0.45:
		foundation = "concrete"
	if roadside:
		sy = maxf(road_y(pz), WATER + 0.35)      # roadside buildings sit level with the road so cars can reach them
	var r := rng(seed, 5)
	var loot: Array = t["loot"]
	var zom: Array = t["zombies"]
	return {"id": id, "type": type, "x": px, "z": pz, "q": q, "yaw": q * PI * 0.5, "hx": fp.x * 0.5, "hz": fp.y * 0.5,
		"sy": sy, "foundation": foundation, "seed": seed, "blend": float(t.get("blend", 6.0)), "roadside": roadside,
		"loot_n": r.randi_range(loot[0], loot[1]), "zombies_n": r.randi_range(zom[0], zom[1])}

static func roadside_at(k: int) -> Dictionary:
	var r := rng(k, 402)
	var roll := r.randf()
	var z := k * FEAT + r.randf_range(70.0, 430.0)
	var side := 1.0 if r.randf() < 0.5 else -1.0
	var seed := r.randi()
	var type := ""
	if k == 0:
		type = "gas_station"                 # a guaranteed first station, 190 m from the house
		z = 190.0
		side = -1.0
	elif roll < 0.40:
		type = "bus_stop"
	elif roll < 0.48 and absf(z) > 700.0:
		type = "gas_station"
	if type == "":
		return {}
	var f := feature(k)
	if not f.is_empty() and absf(z - float(f["z"])) < 120.0:
		return {}
	var q := 3 if side > 0.0 else 1          # local +Z (front) faces the road
	var fp := BuildingData.footprint(type, q)
	var off := (14.0 if type == "gas_station" else 8.0) + fp.x * 0.5
	return _finish_plan(type, "r%d" % k, road_x(z) + side * off, z, q, seed, true)

static func _clear_of_road(px: float, pz: float, hx: float, hz: float) -> bool:
	for t in [-1.0, -0.5, 0.0, 0.5, 1.0]:
		if absf(px - road_x(pz + t * hz)) < hx + 18.0:
			return false
	return true

static func building_at_cell(i: int, j: int) -> Dictionary:
	var r := rng(i, j, 401)
	var roll := r.randf()
	var px := (i + r.randf_range(0.25, 0.75)) * BCELL
	var pz := (j + r.randf_range(0.25, 0.75)) * BCELL
	var q := r.randi() % 4
	var tr := r.randf()
	var seed := r.randi()
	var d := sqrt(px * px + pz * pz)
	if d < 110.0 or roll > lerpf(0.34, 0.62, smoothstep(0.0, 4000.0, d)):
		return {}
	var type := BuildingData.pick_type(tr, d, highland(px, pz))
	var fp := BuildingData.footprint(type, q)
	if not _clear_of_road(px, pz, fp.x * 0.5, fp.y * 0.5):
		return {}
	for k in range(floori((pz - 60.0) / FEAT), floori((pz + 60.0) / FEAT) + 1):
		var rs := roadside_at(k)
		if not rs.is_empty() and absf(px - rs["x"]) < fp.x * 0.5 + float(rs["hx"]) + 10.0 and absf(pz - rs["z"]) < fp.y * 0.5 + float(rs["hz"]) + 10.0:
			return {}
	return _finish_plan(type, "b%d_%d" % [i, j], px, pz, q, seed, false)

static func plans_in_rect(x0: float, z0: float, x1: float, z1: float, margin: float) -> Array:
	var out := []
	var m := margin + 8.0
	for i in range(floori((x0 - m - 30.0) / BCELL), floori((x1 + m + 30.0) / BCELL) + 1):
		for j in range(floori((z0 - m - 30.0) / BCELL), floori((z1 + m + 30.0) / BCELL) + 1):
			var p := building_at_cell(i, j)
			if not p.is_empty() and _plan_hits(p, x0, z0, x1, z1, margin):
				out.append(p)
	for k in range(floori((z0 - m - 40.0) / FEAT) - 1, floori((z1 + m + 40.0) / FEAT) + 2):
		var p := roadside_at(k)
		if not p.is_empty() and _plan_hits(p, x0, z0, x1, z1, margin):
			out.append(p)
	return out

static func _plan_hits(p: Dictionary, x0: float, z0: float, x1: float, z1: float, margin: float) -> bool:
	var m: float = margin + float(p["blend"])
	return p["x"] + p["hx"] + m >= x0 and p["x"] - p["hx"] - m <= x1 and p["z"] + p["hz"] + m >= z0 and p["z"] - p["hz"] - m <= z1

static func site_array(plans: Array) -> PackedFloat32Array:
	var a := PackedFloat32Array()
	for p in plans:
		a.append_array(PackedFloat32Array([p["x"], p["z"], p["hx"], p["hz"], p["sy"], p["blend"]]))
	return a

# ------------------------------------------------------------------ props
## Returns {kind: PackedFloat32Array[x,y,z,yaw,scale, ...]}.
static func _props(cx: int, cz: int, lakes: PackedFloat32Array, sites: PackedFloat32Array) -> Dictionary:
	var out := {}
	var r := rng(cx, cz, 5)
	var x0 := cx * CHUNK
	var z0 := cz * CHUNK
	var cell := 8.0
	for j in 8:
		for i in 8:
			var x := x0 + (i + r.randf()) * cell
			var z := z0 + (j + r.randf()) * cell
			var roll := r.randf()
			var yaw := r.randf() * TAU
			var sc := 0.8 + r.randf() * 0.7
			var d_spawn := sqrt(x * x + z * z)
			if d_spawn < SPAWN_FLAT - 4.0:
				continue
			var rdx := absf(x - road_x(z))
			if rdx < 9.0:
				continue
			if in_sites(x, z, sites, 4.0):
				continue
			var h := height_core(x, z, road_x(z), road_y(z), lakes, sites)
			if h < WATER + 0.5:
				continue
			var g := grass_amount(x, z)
			var hi := highland(x, z)
			var kind := ""
			if hi > 0.5:
				if roll < 0.10: kind = "pine"
				elif roll < 0.30: kind = "small_rock"
				elif roll < 0.42: kind = "blocky_rock"
				elif roll < 0.50: kind = "tall_rock"
				elif roll < 0.55: kind = "big_rock"
				elif roll < 0.63: kind = "deda"
			elif g > 0.5:
				if roll < 0.07: kind = "tree"
				elif roll < 0.16: kind = "small_rock"
				elif roll < 0.19: kind = "blocky_rock"
				elif roll < 0.205: kind = "deda"
				elif roll < 0.215: kind = "tall_rock"
			else:
				if roll < 0.46: kind = "pine"
				elif roll < 0.54: kind = "small_rock"
				elif roll < 0.58: kind = "blocky_rock"
				elif roll < 0.60: kind = "deda"
				elif roll < 0.61: kind = "tall_rock"
				elif roll < 0.62: kind = "big_rock"
			if kind == "":
				continue
			if kind == "big_rock" or kind == "tall_rock":
				sc = 0.9 + r.randf() * 0.8
			_add(out, kind, x, h, z, yaw, sc)
	# flora (no collision): 4 m cells in meadows, a few herbs in forest clearings
	for j in 16:
		for i in 16:
			var x := x0 + (i + r.randf()) * 4.0
			var z := z0 + (j + r.randf()) * 4.0
			var roll := r.randf()
			var pick := r.randi() % 5
			if sqrt(x * x + z * z) < SPAWN_FLAT - 4.0:
				continue
			var g := grass_amount(x, z)
			if roll > g * 0.55 + 0.02:
				continue
			if in_sites(x, z, sites, 2.0):
				continue
			var h := height_core(x, z, road_x(z), road_y(z), lakes, sites)
			if h < WATER + 0.4 or absf(x - road_x(z)) < 4.5:
				continue
			var kinds := ["lavender", "flower_y", "flower_r", "wheat", "herb"]
			_add(out, kinds[pick], x, h, z, r.randf() * TAU, 0.7 + r.randf() * 0.7)
	# rare far structures
	var d := sqrt((x0 + 32.0) * (x0 + 32.0) + (z0 + 32.0) * (z0 + 32.0))
	var rr := rng(cx, cz, 77)
	if rr.randf() < 0.06 * smoothstep(500.0, 3000.0, d):
		var px := x0 + 12.0 + rr.randf() * 40.0
		var pz := z0 + 12.0 + rr.randf() * 40.0
		var ph := height_core(px, pz, road_x(pz), road_y(pz), lakes, sites)
		if absf(px - road_x(pz)) > 20.0 and ph > WATER + 0.5 and not in_sites(px, pz, sites, 12.0):
			if rr.randf() < 0.5:
				_add(out, "ramp_rock", px, ph, pz, rr.randf() * TAU, 1.0 + rr.randf() * 0.6)
			else:
				for q in 3 + rr.randi() % 5:       # rock pack
					var qx := px + rr.randf_range(-7.0, 7.0)
					var qz := pz + rr.randf_range(-7.0, 7.0)
					var qh := height_core(qx, qz, road_x(qz), road_y(qz), lakes, sites)
					_add(out, "blocky_rock" if rr.randf() < 0.7 else "tall_rock", qx, qh, qz, rr.randf() * TAU, 1.2 + rr.randf() * 1.0)
	return out

static func _add(out: Dictionary, kind: String, x: float, y: float, z: float, yaw: float, sc: float) -> void:
	var a: PackedFloat32Array = out.get(kind, PackedFloat32Array())
	a.append_array(PackedFloat32Array([x, y, z, yaw, sc]))
	out[kind] = a                     # packed arrays are values: write the appended copy back

# ------------------------------------------------------------------ road slab data (64 m of road)
## Samples every STEP m: x, y of the centre line, bridge flag (road deck well above the terrain).
static func road_samples(sz: int) -> Dictionary:
	var z0 := sz * CHUNK
	var rows := N + 1
	var xs := PackedFloat32Array()
	var ys := PackedFloat32Array()
	var gap := PackedByteArray()
	xs.resize(rows)
	ys.resize(rows)
	gap.resize(rows)
	var any_x := 0.0
	var lakes_all := PackedFloat32Array()
	var lo := 1e9
	var hi := -1e9
	for i in rows:
		var z := z0 + i * STEP
		xs[i] = road_x(z)
		ys[i] = road_y(z)
		lo = minf(lo, xs[i])
		hi = maxf(hi, xs[i])
	lakes_all = lakes_in(lo - ROAD_BLEND, z0 - 4.0, hi + ROAD_BLEND, z0 + CHUNK + 4.0)
	for i in rows:
		var z := z0 + i * STEP
		var th := height_core(xs[i], z, xs[i], ys[i], lakes_all)
		gap[i] = 1 if ys[i] - th > 0.3 else 0
	return {"sz": sz, "z0": z0, "xs": xs, "ys": ys, "gap": gap}

## True if the road at z is a bridge deck (used to suppress utility poles near water).
static func is_bridge_at(z: float) -> bool:
	var x := road_x(z)
	var y := road_y(z)
	var lakes := lakes_in(x - 30.0, z - 4.0, x + 30.0, z + 4.0)
	return y - height_core(x, z, x, y, lakes) > 0.3

## Pole z-positions inside slab sz (every 40 m, skipped within 14 m of a bridge deck).
static func poles_in(sz: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var z0 := sz * CHUNK
	for m in range(ceili(z0 / POLE_GAP), ceili((z0 + CHUNK) / POLE_GAP)):
		var z := m * POLE_GAP
		if not (is_bridge_at(z - 14.0) or is_bridge_at(z) or is_bridge_at(z + 14.0)):
			out.append(z)
	return out

static func chunk_hash(d: Dictionary) -> int:
	var h := hash(d["verts"]) ^ (hash(d["idx"]) * 31)
	var ks: Array = d["props"].keys()
	ks.sort()
	for k in ks:
		h = (h * 131 + hash(d["props"][k])) & 0x7FFFFFFFFFFF
	return h
