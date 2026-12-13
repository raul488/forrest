class_name StarterHouse
extends Node3D
## The Starter House (Forrest/Starter House): Bedroom, Lounge, Garage, Basement, Yard. Built from primitives.
## Origin = house centre on the ground. +Z = front (yard). Footprint x[-7,7] z[-6,6], height 4.4.
##
##   z=-6  +---------+----------------+
##         | GARAGE  |   BEDROOM      |   x<0 garage, x>0 rooms
##   z=0   |         +-------+--------+
##         | (car)   |   LOUNGE       |   basement under x[0.2,3.8] z[0.2,5.8], stair hole x[0.4,1.6] z[1,5]
##   z=6   +--open----+---door---------+   garage opening x[-6,-1.5]; front door x[4.5,5.5]

const H := 4.4          # exterior height
const T := 0.2          # wall thickness
const CEIL := 2.2       # lounge/bedroom ceiling slab bottom (slab 0.2 thick; crawl space above, floor at 2.4)
const PIT := Rect2(0.2, 0.2, 3.6, 5.6)       # basement outline (x, z, w, d)
const HOLE := Rect2(0.4, 1.0, 1.2, 4.0)      # stairwell in the lounge floor

var vehicle: Vehicle
var bedroom_light: OmniLight3D
var bulb_mat: StandardMaterial3D
var lamp_mat: StandardMaterial3D   # bulbs of the always-on lamps
var sink: Sink
var spawn_point := Vector3(3.5, 0.1, -2.6)
var spawn_yaw := PI           # looking toward +Z (the lounge door)
var item_count := 0
var wall_mat: StandardMaterial3D
var roof_mat: StandardMaterial3D
var wood_mat: StandardMaterial3D

func build(with_ground := true) -> void:
	wall_mat = Mats.pbr("PaintedPlaster017", 2.0, Color(0.92, 0.88, 0.78)) if Mats.has("PaintedPlaster017") else Tex.color_mat(Color(0.82, 0.77, 0.66))
	roof_mat = Mats.pbr("RoofingTiles013A", 1.5, Color(0.7, 0.6, 0.55)) if Mats.has("RoofingTiles013A") else Tex.color_mat(Color(0.25, 0.2, 0.18))
	wood_mat = Mats.pbr("Planks037A", 1.0, Color(0.8, 0.65, 0.5)) if Mats.has("Planks037A") else Tex.color_mat(Color(0.5, 0.33, 0.18))
	if with_ground:
		_ground()
	else:
		_ground_ring()
	_shell()
	_basement()
	_bedroom()
	_lounge()
	_garage()
	_yard()
	_lights()

# ------------------------------------------------------------------ ground (flat site with the basement pit)
func _ground() -> void:
	var g := Tex.grass(0.25)
	var d := 0.5
	var big := 1500.0
	Build.box(self, Vector3((-big + PIT.position.x) * 0.5, -d * 0.5, 0), Vector3(big + PIT.position.x, d, big * 2.0), g, true, Data.L_WORLD, "GroundW")
	Build.box(self, Vector3((PIT.end.x + big) * 0.5, -d * 0.5, 0), Vector3(big - PIT.end.x, d, big * 2.0), g, true, Data.L_WORLD, "GroundE")
	Build.box(self, Vector3(PIT.position.x + PIT.size.x * 0.5, -d * 0.5, (PIT.end.y + big) * 0.5), Vector3(PIT.size.x, d, big - PIT.end.y), g, true, Data.L_WORLD, "GroundS")
	Build.box(self, Vector3(PIT.position.x + PIT.size.x * 0.5, -d * 0.5, (-big + PIT.position.y) * 0.5), Vector3(PIT.size.x, d, big + PIT.position.y), g, true, Data.L_WORLD, "GroundN")

## World mode: the terrain mesh has a 4x6 m hole (WorldGen.HOLE) over the pit; this fills the 0.2 m ring between
## the hole and the basement walls so nothing falls through the crack.
func _ground_ring() -> void:
	var g := Tex.grass(0.25)
	var hx := WorldGen.HOLE.position.x
	var hz := WorldGen.HOLE.position.y
	var he := WorldGen.HOLE.end
	var d := 0.5
	Build.box(self, Vector3((hx + PIT.position.x) * 0.5, -d * 0.5, (hz + he.y) * 0.5), Vector3(PIT.position.x - hx, d, he.y - hz), g, true, Data.L_WORLD, "RingW")
	Build.box(self, Vector3((PIT.end.x + he.x) * 0.5, -d * 0.5, (hz + he.y) * 0.5), Vector3(he.x - PIT.end.x, d, he.y - hz), g, true, Data.L_WORLD, "RingE")
	Build.box(self, Vector3((PIT.position.x + PIT.end.x) * 0.5, -d * 0.5, (hz + PIT.position.y) * 0.5), Vector3(PIT.size.x, d, PIT.position.y - hz), g, true, Data.L_WORLD, "RingN")
	Build.box(self, Vector3((PIT.position.x + PIT.end.x) * 0.5, -d * 0.5, (PIT.end.y + he.y) * 0.5), Vector3(PIT.size.x, d, he.y - PIT.end.y), g, true, Data.L_WORLD, "RingS")

# ------------------------------------------------------------------ outer shell, partitions, ceiling, roof
func _shell() -> void:
	var m := wall_mat
	# outer walls (u runs along the wall from `start`)
	# north wall z=-6, x -7..7: fence window (garage) none here; bedroom stays solid
	Build.wall(self, Vector2(-7, -6), Vector2(1, 0), 14.0, 0.0, H, T, m)
	# south wall z=6: garage opening u 1..5.5 (x -6..-1.5), h 3.0; front door x 4.5..5.5 (u 11.5..12.5), lounge window x 1.5..3.0
	Build.wall(self, Vector2(-7, 6), Vector2(1, 0), 14.0, 0.0, H, T, m, [[1.0, 5.5, 0.0, 3.0], [8.5, 10.0, 1.0, 1.9], [11.5, 12.5, 0.0, 2.1]])
	# west wall x=-7: two fence windows
	Build.wall(self, Vector2(-7, -6), Vector2(0, 1), 12.0, 0.0, H, T, m, [[1.5, 4.5, 1.2, 2.6], [7.5, 10.5, 1.2, 2.6]])
	# east wall x=7: bedroom window z -4..-2 (u 2..4), lounge solid (chimney inside)
	Build.wall(self, Vector2(7, -6), Vector2(0, 1), 12.0, 0.0, H, T, m, [[2.0, 4.0, 1.0, 2.0]])
	# garage / rooms partition x=0: door garage<->lounge z 2.5..3.5 (u 8.5..9.5); crawl-space access z -3.6..-1.8 (u 2.4..4.2)
	# from the crawl-space floor (2.4) up to the roof (4.4), so the 1.75 m player fits through standing up
	Build.wall(self, Vector2(0, -6), Vector2(0, 1), 12.0, 0.0, H, T, m, [[8.5, 9.5, 0.0, 2.1], [2.4, 4.2, 2.4, H]])
	# bedroom / lounge partition z=0, x 0..7: door x 5..6
	Build.wall(self, Vector2(0, 0), Vector2(1, 0), 7.0, 0.0, CEIL + 0.2, T, m, [[5.0, 6.0, 0.0, 2.1]])
	# ceiling slab over bedroom + lounge (crawl-space floor at y=2.4)
	Build.box(self, Vector3(3.5, CEIL + 0.1, 0), Vector3(7.0, 0.2, 12.0), wood_mat, true, Data.L_STRUCT, "CeilingSlab")
	# roof
	Build.box(self, Vector3(0, H + 0.1, 0), Vector3(14.4, 0.2, 12.4), roof_mat, true, Data.L_STRUCT, "Roof")
	# glass panes (collide so you can't walk through) + fence bars
	Build.box(self, Vector3(7.0, 1.5, -3.0), Vector3(0.04, 1.0, 2.0), Tex.glass(), true)
	Build.box(self, Vector3(2.25, 1.45, 6.0), Vector3(1.5, 0.9, 0.04), Tex.glass(), true)
	for zc in [-4.5, 3.0]:
		for i in 7:
			Build.box(self, Vector3(-7.0, 1.9, zc - 1.5 + i * 0.5), Vector3(0.06, 1.4, 0.05), Tex.color_mat(Color(0.2, 0.2, 0.22)), true)
		Build.box(self, Vector3(-7.0, 1.9, zc), Vector3(0.05, 0.05, 3.0), Tex.color_mat(Color(0.2, 0.2, 0.22)), true)
	# floors (visual only; the ground collides)
	Build.box(self, Vector3(3.5, 0.012, -3.0), Vector3(7.0, 0.02, 6.0), Tex.planks(), false)
	Build.box(self, Vector3(5.4, 0.012, 3.0), Vector3(3.2, 0.02, 6.0), Tex.planks(), false)
	Build.box(self, Vector3(-3.5, 0.012, 0.0), Vector3(7.0, 0.02, 12.0), Tex.concrete(), false)
	# chimney (lounge east wall, goes through the roof)
	var br := Tex.brick()
	Build.box(self, Vector3(6.35, 2.9, 3.0), Vector3(1.3, 5.8, 1.8), br, true, Data.L_STRUCT, "Chimney")
	Build.box(self, Vector3(5.69, 0.5, 3.0), Vector3(0.02, 0.8, 0.9), Tex.color_mat(Color(0.03, 0.03, 0.03)), false)

# ------------------------------------------------------------------ basement
func _basement() -> void:
	var cm := Tex.concrete()
	var y0 := -3.0
	var x0 := PIT.position.x
	var z0 := PIT.position.y
	var x1 := PIT.end.x
	var z1 := PIT.end.y
	Build.box(self, Vector3((x0 + x1) * 0.5, y0 - 0.15, (z0 + z1) * 0.5), Vector3(PIT.size.x, 0.3, PIT.size.y), cm, true, Data.L_WORLD, "BasementFloor")
	var hh := -y0
	Build.box(self, Vector3(x0 + 0.1, y0 + hh * 0.5, (z0 + z1) * 0.5), Vector3(0.2, hh, PIT.size.y), cm, true)
	Build.box(self, Vector3(x1 - 0.1, y0 + hh * 0.5, (z0 + z1) * 0.5), Vector3(0.2, hh, PIT.size.y), cm, true)
	Build.box(self, Vector3((x0 + x1) * 0.5, y0 + hh * 0.5, z0 + 0.1), Vector3(PIT.size.x, hh, 0.2), cm, true)
	Build.box(self, Vector3((x0 + x1) * 0.5, y0 + hh * 0.5, z1 - 0.1), Vector3(PIT.size.x, hh, 0.2), cm, true)
	# lounge floor over the pit, except the stairwell
	var fm := Tex.planks()
	Build.box(self, Vector3(2.6, -0.1, 3.0), Vector3(2.0, 0.2, 5.2), fm, true, Data.L_WORLD, "LoungeFloorA")
	Build.box(self, Vector3(1.0, -0.1, 0.7), Vector3(1.2, 0.2, 0.6), fm, true, Data.L_WORLD, "LoungeFloorB")
	Build.box(self, Vector3(1.0, -0.1, 5.3), Vector3(1.2, 0.2, 0.6), fm, true, Data.L_WORLD, "LoungeFloorC")
	# stair ramp (collision) from (z=1,y=0) down to (z=5,y=-3), visual treads on top
	var th := atan2(3.0, 4.0)
	var ramp := StaticBody3D.new()
	ramp.collision_layer = Data.L_WORLD
	ramp.collision_mask = 0
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(1.2, 0.2, 5.0)
	cs.shape = bs
	ramp.add_child(cs)
	ramp.position = Vector3(1.0, -1.5, 3.0) - Vector3(0, cos(th), sin(th)) * 0.1
	ramp.rotation.x = th
	ramp.name = "StairRamp"
	add_child(ramp)
	for n in 10:
		Build.box(self, Vector3(1.0, -0.3 * n - 0.18, 1.2 + 0.4 * n), Vector3(1.2, 0.3, 0.4), wood_mat, false)
	Build.label3d(self, "BASEMENT >", Vector3(0.12, 1.7, 1.5), 0.01, Vector3(0, 90, 0), Color(1, 1, 0.6))
	# basement contents
	_part("door_fiat", Vector3(2.8, -2.7, 1.5), Vector3(0, 0.4, 0))
	_part("door_fiat", Vector3(2.8, -2.7, 3.2), Vector3(0, -0.3, 0))
	_part("paint_can", Vector3(3.3, -2.8, 5.0))
	Build.box(self, Vector3(3.3, -2.6, 4.2), Vector3(0.6, 0.8, 1.6), wood_mat, true)   # crate/bench in the basement
	var l := OmniLight3D.new()
	l.position = Vector3(2.0, -0.9, 3.0)
	l.omni_range = 7.0
	l.light_energy = 1.4
	add_child(l)

# ------------------------------------------------------------------ bedroom
func _bedroom() -> void:
	# bed: frame on legs (hidden speedometer underneath)
	var bed := Node3D.new()
	bed.name = "Bed"
	bed.position = Vector3(5.6, 0, -4.7)
	add_child(bed)
	Build.box(bed, Vector3(0, 0.45, 0), Vector3(2.0, 0.12, 1.1), wood_mat, true)
	Build.box(bed, Vector3(0, 0.6, 0), Vector3(1.9, 0.18, 1.0), Mats.pbr("Fabric087", 0.6, Color(0.45, 0.55, 0.9)) if Mats.has("Fabric087") else Tex.color_mat(Color(0.35, 0.45, 0.7)), true)
	Build.box(bed, Vector3(-0.85, 0.7, 0.0), Vector3(0.28, 0.1, 0.6), Tex.color_mat(Color(0.95, 0.95, 0.9)), false)
	for sx in [-0.95, 0.95]:
		for sz in [-0.5, 0.5]:
			Build.box(bed, Vector3(sx, 0.2, sz), Vector3(0.08, 0.4, 0.08), wood_mat, true)
	Build.box(bed, Vector3(1.0, 0.9, 0), Vector3(0.08, 0.9, 1.1), wood_mat, true)
	_part("speedometer", Vector3(5.6, 0.07, -4.7), Vector3(0, 0.6, 0))
	# table with items
	var table := Node3D.new()
	table.position = Vector3(2.0, 0, -5.1)
	add_child(table)
	Build.box(table, Vector3(0, 0.74, 0), Vector3(1.2, 0.06, 0.7), wood_mat, true)
	for sx in [-0.55, 0.55]:
		for sz in [-0.3, 0.3]:
			Build.box(table, Vector3(sx, 0.36, sz), Vector3(0.07, 0.72, 0.07), wood_mat, true)
	_part("newspaper", Vector3(1.6, 0.8, -5.1), Vector3(0, 0.3, 0))
	_part("banana", Vector3(2.0, 0.82, -5.05))
	_part("apple", Vector3(2.25, 0.81, -5.2))
	_part("cd", Vector3(2.45, 0.78, -4.9))
	_part("toy_fiat", Vector3(1.9, 0.82, -5.3))
	# closet
	var cl := Build.box(self, Vector3(0.65, 1.1, -3.0), Vector3(0.9, 2.2, 1.6), wood_mat, true, Data.L_STRUCT, "Closet")
	Build.box(cl, Vector3(0.46, 0, -0.4), Vector3(0.02, 2.0, 0.7), Tex.color_mat(Color(0.4, 0.26, 0.14)), false)
	Build.box(cl, Vector3(0.46, 0, 0.4), Vector3(0.02, 2.0, 0.7), Tex.color_mat(Color(0.4, 0.26, 0.14)), false)
	# cat painting on the north wall
	Build.box(self, Vector3(3.6, 1.7, -5.88), Vector3(0.9, 0.7, 0.04), Tex.color_mat(Color(0.3, 0.2, 0.1)), false)
	var pic := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(0.8, 0.6)
	pic.mesh = qm
	pic.material_override = Tex.cat_painting()
	pic.position = Vector3(3.6, 1.7, -5.855)
	add_child(pic)
	# light bulb + switch
	var bulb := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.07
	sm.height = 0.14
	bulb.mesh = sm
	bulb_mat = StandardMaterial3D.new()
	bulb_mat.albedo_color = Color(1, 0.95, 0.7)
	bulb_mat.emission_enabled = true
	bulb_mat.emission = Color(1, 0.9, 0.6)
	bulb_mat.emission_energy_multiplier = 3.0
	bulb.material_override = bulb_mat
	bulb.position = Vector3(3.5, 2.0, -3.0)
	bulb.name = "BedroomBulb"
	add_child(bulb)
	Build.box(self, Vector3(3.5, 2.12, -3.0), Vector3(0.02, 0.1, 0.02), Tex.color_mat(Color(0.1, 0.1, 0.1)), false)
	bedroom_light = OmniLight3D.new()
	bedroom_light.position = Vector3(3.5, 1.9, -3.0)
	bedroom_light.omni_range = 7.0
	bedroom_light.light_energy = 1.6
	bedroom_light.light_color = Color(1.0, 0.86, 0.66)
	add_child(bedroom_light)
	Interactable.make(self, Vector3(4.6, 1.3, -0.12), Vector3(0.08, 0.12, 0.03), Tex.color_mat(Color(0.9, 0.9, 0.85)),
		"[F] light switch", func(p):
			bedroom_light.visible = not bedroom_light.visible
			bulb_mat.emission_enabled = bedroom_light.visible
			p.hud.show_toast("Light " + ("on" if bedroom_light.visible else "off")), "LightSwitch")

## Always-on ceiling lamp (the bedroom one has a switch): a warm omni light and a glowing bulb.
func _lamp(pos: Vector3, energy: float, rng: float, nm: String) -> void:
	var l := OmniLight3D.new()
	l.name = nm
	l.position = pos
	l.omni_range = rng
	l.light_energy = energy
	l.light_color = Color(1.0, 0.86, 0.66)
	add_child(l)
	var bulb := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.07
	sm.height = 0.14
	bulb.mesh = sm
	if lamp_mat == null:
		lamp_mat = bulb_mat.duplicate() as StandardMaterial3D
	bulb.material_override = lamp_mat
	bulb.position = pos + Vector3(0, 0.1, 0)
	add_child(bulb)

# ------------------------------------------------------------------ lounge
func _lounge() -> void:
	_lamp(Vector3(3.5, 2.0, 3.0), 1.3, 8.0, "LoungeLamp")
	_lamp(Vector3(-3.5, 4.0, -2.5), 2.2, 11.0, "GarageLampA")
	_lamp(Vector3(-3.5, 4.0, 3.0), 2.2, 11.0, "GarageLampB")
	_lamp(Vector3(2.0, -0.6, 3.0), 1.2, 6.5, "BasementLamp")
	# brick sink with tap + uncapped oil container
	var br := Tex.brick()
	var sk := Node3D.new()
	sk.name = "Sink"
	sk.position = Vector3(2.9, 0, 0.45)
	add_child(sk)
	Build.box(sk, Vector3(0, 0.4, 0), Vector3(1.6, 0.8, 0.7), br, true)
	Build.box(sk, Vector3(0, 0.82, -0.31), Vector3(1.6, 0.06, 0.08), br, true)
	Build.box(sk, Vector3(-0.77, 0.86, 0), Vector3(0.06, 0.1, 0.7), br, true)
	Build.box(sk, Vector3(0.77, 0.86, 0), Vector3(0.06, 0.1, 0.7), br, true)
	Build.box(sk, Vector3(0, 0.86, 0.32), Vector3(1.6, 0.1, 0.06), br, true)
	Build.cyl(sk, Vector3(-0.25, 1.15, -0.2), 0.03, 0.5, Tex.color_mat(Color(0.7, 0.7, 0.75), 0.3), false)
	Build.box(sk, Vector3(-0.25, 1.38, -0.1), Vector3(0.05, 0.05, 0.25), Tex.color_mat(Color(0.7, 0.7, 0.75), 0.3), false)
	sink = Sink.new()
	sink.tap_pos = sk.position + Vector3(-0.25, 1.32, 0.0)
	add_child(sink)
	var oc := _part("oilcan", Vector3(3.35, 0.97, 0.45), Vector3.ZERO)
	oc.fluid_type = "oil"
	oc.fluid_amount = 5.0
	oc.refresh_mass()
	# coolant jug for the radiator: 2 L coolant, topped up with water under the tap
	var cj := _part("coolcan", Vector3(2.15, 0.97, 0.45), Vector3.ZERO)
	cj.fluid_type = "coolant"
	cj.fluid_amount = 2.0
	cj.refresh_mass()
	Interactable.make(sk, Vector3(-0.25, 1.32, -0.12), Vector3(0.14, 0.14, 0.34), null,
		"[F] water tap", func(p): p.hud.show_toast("Water tap: stand a container (or a radiator) in the basin right under the tap and it fills with water. The coolant jug can be topped up with water here too.", 7.0), "Tap").get_child(1).visible = false
	# boxes, trash bag, spout
	_part("box", Vector3(6.2, 0.25, 5.2), Vector3(0, 0.3, 0))
	_part("box", Vector3(6.2, 0.7, 5.2), Vector3(0, -0.2, 0))
	_part("trash_bag", Vector3(4.2, 0.3, 5.3))
	Build.box(self, Vector3(1.9, 0.35, 0.5), Vector3(0.5, 0.7, 0.4), wood_mat, true)
	_part("spout", Vector3(1.9, 0.73, 0.5), Vector3(0, 1.2, 0))
	# lounge bulb
	var bulb := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.07
	sm.height = 0.14
	bulb.mesh = sm
	bulb.material_override = bulb_mat
	bulb.position = Vector3(3.5, 2.0, 3.0)
	add_child(bulb)
	var l := OmniLight3D.new()
	l.position = Vector3(3.5, 1.9, 3.0)
	l.omni_range = 7.5
	l.light_energy = 1.5
	add_child(l)
	# hidden digital protractor/level above the lounge ceiling (crawl space)
	_part("protractor", Vector3(4.2, 2.5, 3.0), Vector3(0, 0.5, 0))
	var cl := OmniLight3D.new()
	cl.position = Vector3(3.5, 3.6, 3.0)
	cl.omni_range = 8.0
	cl.light_energy = 0.6
	add_child(cl)

# ------------------------------------------------------------------ garage
func _garage() -> void:
	var dark := Mats.pbr("Planks040", 0.8, Color(0.7, 0.6, 0.5)) if Mats.has("Planks040") else Tex.color_mat(Color(0.35, 0.25, 0.14))
	# climbable double shelf along the partition (x -0.9..0): staggered boards reach the crawl-space hatch
	var ys := [0.6, 1.2, 1.8, 2.4]
	var z0s := [-5.8, -4.9, -4.0, -3.1]
	for i in 4:
		Build.box(self, Vector3(-0.45, ys[i] - 0.03, z0s[i] + 0.5), Vector3(0.9, 0.06, 1.0), dark, true, Data.L_STRUCT, "ClimbShelf%d" % i)
		Build.box(self, Vector3(-0.88, ys[i] * 0.5, z0s[i] + 0.05), Vector3(0.05, ys[i], 0.05), dark, true)
		Build.box(self, Vector3(-0.88, ys[i] * 0.5, z0s[i] + 0.95), Vector3(0.05, ys[i], 0.05), dark, true)
	# storage double shelf on the north wall
	for i in 4:
		Build.box(self, Vector3(-5.0, 0.5 + 0.5 * i, -5.65), Vector3(2.8, 0.05, 0.6), dark, true, Data.L_STRUCT, "StoreShelf%d" % i)
	for sx in [-6.4, -5.0, -3.6]:
		Build.box(self, Vector3(sx, 1.1, -5.9), Vector3(0.06, 2.2, 0.06), dark, true)
		Build.box(self, Vector3(sx, 1.1, -5.4), Vector3(0.06, 2.2, 0.06), dark, true)
	_part("gb_fiat4", Vector3(-6.0, 0.8, -5.65), Vector3(0, 0.2, 0))
	_part("rad_low", Vector3(-5.2, 1.0, -5.65), Vector3(90, 0, 0))
	_part("bat_small", Vector3(-4.3, 1.34, -5.65))
	_part("tacho", Vector3(-3.9, 1.57, -5.55))
	_part("tank_fiat", Vector3(-5.2, 0.3, -5.65))
	# floor parts
	_part("eng_fiat650", Vector3(-6.0, 0.3, -2.0), Vector3(0, 0.5, 0))
	_part("seat_front", Vector3(-6.2, 0.3, 1.5), Vector3(0, 0.3, 0))
	for i in 4:
		_part("tyre_fiat", Vector3(-6.2 + (i % 2) * 0.1, 0.12 + 0.2 * i, 3.8), Vector3.ZERO)
	var gc := _part("gascan", Vector3(-1.6, 0.25, -2.0), Vector3(0, 0.4, 0))
	gc.fluid_type = "gasoline"
	gc.fluid_amount = 5.0
	gc.refresh_mass()
	_part("sledgehammer", Vector3(-5.5, 0.1, 5.0), Vector3(0, 0.7, 90))
	# thermometer (fixed 30 C) and assembly blueprint
	Build.box(self, Vector3(-6.92, 1.5, 0.0), Vector3(0.04, 0.5, 0.08), Tex.color_mat(Color(0.9, 0.9, 0.85)), false)
	Build.box(self, Vector3(-6.89, 1.4, 0.0), Vector3(0.02, 0.3, 0.02), Tex.color_mat(Color(0.9, 0.1, 0.1), 0.5, true), false)
	Build.label3d(self, "30 C", Vector3(-6.88, 1.82, 0.0), 0.006, Vector3(0, 90, 0), Color(1, 0.3, 0.3))
	var bp := Build.box(self, Vector3(-0.12, 1.7, 0.2), Vector3(0.03, 1.5, 2.2), Tex.color_mat(Color(0.12, 0.25, 0.55)), false)
	Build.label3d(bp, "FIAT 126p ASSEMBLY\n1 Wheels x4 (hubs)\n2 Gearbox  3 Engine (rear)\n4 Radiator  5 Battery\n6 Fuel tank (front)\n7 Driver seat + tacho\nFluids (Spout: T pour, Y draw):\n petrol -> tank   oil -> engine\n water -> radiator (sink)\nQ sit, R start", Vector3(-0.03, 0, 0), 0.0032, Vector3(0, -90, 0))
	Interactable.make(self, Vector3(-0.15, 1.7, 0.2), Vector3(0.02, 1.5, 2.2), Tex.color_mat(Color(0.12, 0.25, 0.55)),
		"[F] read the assembly blueprint", func(p): p.hud.show_toast("Blueprint: wheels, gearbox, engine, radiator, battery, tank, seat. Fill: petrol, oil 5 L, water. Q = sit, R = start.", 7.0), "Blueprint").get_child(1).visible = false
	# bulbs
	for z in [-3.0, 3.0]:
		var l := OmniLight3D.new()
		l.position = Vector3(-3.5, 3.6, z)
		l.omni_range = 10.0
		l.light_energy = 1.6
		add_child(l)
	# the disassembled Fiat, nose toward the garage opening (+Z)
	vehicle = Vehicle.new()
	vehicle.name = "Fiat126p"
	vehicle.start_assembled = false
	vehicle.engine_on = false
	add_child(vehicle)
	vehicle.position = Vector3(-3.7, 0.75, -0.6)
	vehicle.rotation.y = PI

# ------------------------------------------------------------------ yard
func _yard() -> void:
	var met := Mats.pbr("CorrugatedSteel007A", 0.8, Color(0.7, 0.72, 0.75)) if Mats.has("CorrugatedSteel007A") else Tex.color_mat(Color(0.45, 0.45, 0.5), 0.5)
	# awning (open carport) with bathtub + fish food on its roof, reached by the ramp
	for px in [8.2, 11.8]:
		for pz in [7.7, 11.8]:
			Build.box(self, Vector3(px, 1.3, pz), Vector3(0.15, 2.6, 0.15), wood_mat, true)
	Build.box(self, Vector3(10.0, 2.65, 9.75), Vector3(4.2, 0.12, 4.6), met, true, Data.L_STRUCT, "AwningRoof")
	var th := atan2(2.6, 6.0)
	var ramp := StaticBody3D.new()
	ramp.collision_layer = Data.L_WORLD
	ramp.collision_mask = 0
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(2.0, 0.2, Vector2(2.6, 6.0).length())
	cs.shape = bs
	ramp.add_child(cs)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = bs.size
	mi.mesh = bm
	mi.material_override = wood_mat
	ramp.add_child(mi)
	ramp.position = Vector3(10.0, 1.3, 15.3) - Vector3(0, cos(th), -sin(th)) * 0.1
	ramp.rotation.x = -th
	ramp.name = "Ramp"
	add_child(ramp)
	# bathtub (open box) + fish food on the roof
	var bt := Node3D.new()
	bt.position = Vector3(10.0, 2.72, 9.2)
	bt.name = "Bathtub"
	add_child(bt)
	var wm := Tex.color_mat(Color(0.92, 0.92, 0.95), 0.3)
	Build.box(bt, Vector3(0, 0.1, 0), Vector3(1.6, 0.1, 0.75), wm, true)
	Build.box(bt, Vector3(0, 0.35, -0.35), Vector3(1.6, 0.5, 0.08), wm, true)
	Build.box(bt, Vector3(0, 0.35, 0.35), Vector3(1.6, 0.5, 0.08), wm, true)
	Build.box(bt, Vector3(-0.76, 0.35, 0), Vector3(0.08, 0.5, 0.75), wm, true)
	Build.box(bt, Vector3(0.76, 0.35, 0), Vector3(0.08, 0.5, 0.75), wm, true)
	_part("fish_food", Vector3(11.0, 2.82, 10.5))
	# trash pile
	for i in 6:
		Build.box(self, Vector3(-9.0 + 0.5 * (i % 3), 0.15 + 0.1 * (i / 3), 9.0 + 0.4 * (i % 2)), Vector3(0.4, 0.3, 0.4), Tex.color_mat(Color(0.1, 0.1 + 0.03 * i, 0.1)), true).rotation.y = i * 0.7
	_part("trash_bag", Vector3(-8.4, 0.5, 9.6))
	_part("trash_bag", Vector3(-9.6, 0.5, 8.7))
	# outhouse
	var ou := Node3D.new()
	ou.name = "Outhouse"
	ou.position = Vector3(-11.5, 0, 12.5)
	add_child(ou)
	var om := Mats.pbr("Planks040", 0.7, Color(0.65, 0.55, 0.45)) if Mats.has("Planks040") else Tex.color_mat(Color(0.45, 0.3, 0.15))
	Build.wall(ou, Vector2(-0.6, -0.6), Vector2(1, 0), 1.2, 0.0, 2.2, 0.08, om)
	Build.wall(ou, Vector2(-0.6, -0.6), Vector2(0, 1), 1.2, 0.0, 2.2, 0.08, om)
	Build.wall(ou, Vector2(0.6, -0.6), Vector2(0, 1), 1.2, 0.0, 2.2, 0.08, om)
	Build.wall(ou, Vector2(-0.6, 0.6), Vector2(1, 0), 1.2, 0.0, 2.2, 0.08, om, [[0.2, 1.0, 0.0, 1.9]])
	Build.box(ou, Vector3(0, 2.25, 0), Vector3(1.4, 0.08, 1.4), roof_mat, true)
	Build.box(ou, Vector3(0, 0.25, -0.3), Vector3(0.5, 0.5, 0.4), Tex.color_mat(Color(0.8, 0.8, 0.8)), true)
	# mailbox
	Build.box(self, Vector3(-2.5, 0.6, 16.0), Vector3(0.1, 1.2, 0.1), wood_mat, true)
	Interactable.make(self, Vector3(-2.5, 1.3, 16.0), Vector3(0.45, 0.3, 0.3), Tex.color_mat(Color(0.2, 0.3, 0.6)),
		"[F] open the mailbox", func(p): p.hud.show_toast("Mailbox: empty. Just a faded note - 'The forest is endless. Keep driving.'", 5.0), "Mailbox")
	# covered well
	Build.cyl(self, Vector3(-6.0, 0.45, 15.0), 0.7, 0.9, Tex.brick(), true, "Well")
	Build.cyl(self, Vector3(-6.0, 0.95, 15.0), 0.75, 0.1, wood_mat, true)
	# spare hardware: back seat, trailer (with door + wheels), disassembled bicycle
	_part("seat_back", Vector3(5.0, 0.3, 9.5), Vector3(0, 0.4, 0))
	var tr := _part("trailer", Vector3(4.0, 0.35, 13.5), Vector3.ZERO)
	tr.mass = 85.0
	_part("door_fiat", Vector3(3.2, 0.6, 11.8), Vector3(0, 1.3, 0))
	_part("tyre_small", Vector3(5.2, 0.25, 12.0), Vector3.ZERO)
	_part("tyre_small", Vector3(5.2, 0.25, 12.8), Vector3.ZERO)
	_part("bike_frame", Vector3(-8.5, 0.4, 17.0), Vector3(0, 0.5, 0))
	_part("bike_rim", Vector3(-9.6, 0.3, 17.2), Vector3(0, 0, 90))
	_part("bike_rim", Vector3(-9.6, 0.3, 17.9), Vector3(0, 0, 90))
	_part("bike_tyre", Vector3(-10.4, 0.35, 17.2), Vector3(0, 0, 90))
	_part("bike_tyre", Vector3(-10.4, 0.35, 17.9), Vector3(0, 0, 90))

func _lights() -> void:
	var dm := Mats.pbr("Wood095", 0.8, Color(0.85, 0.7, 0.55)) if Mats.has("Wood095") else Tex.color_mat(Color(0.42, 0.28, 0.14))
	# hinged doors: F holds, wheel swings (start open so you can walk through; close them if you like)
	HingedDoor.make_house_door(self, Vector3(4.5, 0, 5.97), 0.0, 1.0, 2.1, dm, 1.0, "front door")
	# garage door swings into the garage (opening it into the lounge would sweep across the stairwell)
	var gd := HingedDoor.make_house_door(self, Vector3(0.0, 0, 2.5), -PI * 0.5, 1.0, 2.1, dm, 1.0, "garage door")
	gd.side = -1.0
	gd.set_open(1.0)
	HingedDoor.make_house_door(self, Vector3(5.0, 0, 0.0), 0.0, 1.0, 2.1, dm, 1.0, "bedroom door")

func _part(id: String, pos: Vector3, rot_deg := Vector3.ZERO) -> Part:
	var p := Part.create(id)
	add_child(p)
	p.position = pos
	p.rotation_degrees = rot_deg
	item_count += 1
	return p
