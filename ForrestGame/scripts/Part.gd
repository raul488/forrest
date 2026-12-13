class_name Part
extends RigidBody3D
## A loose, physical, carryable thing: vehicle part, fluid container, tool, prop, weapon, ammo.
## Mounted parts and welded cargo are NOT Parts (they are freed and live as vehicle data).

var part_id := ""
var fluid_type := ""        # containers
var fluid_amount := 0.0     # litres
var extra: Dictionary = {}  # misc state (ammo in mag, paint colour, ...)
var carried := false

static func create(id: String) -> Part:
	# load() (not a class reference): Trailer/Bike extend Part, a direct reference would be cyclic
	var p: Part = load("res://scripts/Trailer.gd").new() if id == "trailer" \
		else load("res://scripts/Bike.gd").new() if id == "bike_frame" else Part.new()
	p.part_id = id
	p.name = id
	return p

func def() -> Dictionary:
	return Data.item_def(part_id)

func kind() -> String:
	return def().get("kind", "prop")

func display_name() -> String:
	return def().get("name", part_id)

func base_mass() -> float:
	return float(def().get("mass", 1.0))

func fluid_mass() -> float:
	return fluid_amount * float(Data.FLUID_DENSITY.get(fluid_type, 0.0))

func total_mass() -> float:
	return base_mass() + fluid_mass()

func refresh_mass() -> void:
	mass = maxf(total_mass(), 0.01)

func get_state() -> Dictionary:
	return {"fluid_type": fluid_type, "fluid_amount": fluid_amount, "extra": extra.duplicate(true)}

func set_state(st: Dictionary) -> void:
	fluid_type = st.get("fluid_type", "")
	fluid_amount = st.get("fluid_amount", 0.0)
	extra = st.get("extra", {}).duplicate(true)
	refresh_mass()

func _ready() -> void:
	add_to_group("parts")
	collision_layer = Data.L_PROPS
	collision_mask = Data.L_WORLD | Data.L_VEHICLE | Data.L_PROPS | Data.L_STRUCT
	if kind() == "battery" and not extra.has("charge"):
		extra["charge"] = float(def().get("cap", 100.0)) * 0.7
	_build_body()
	refresh_mass()
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.15
	angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	angular_damp = 1.2
	continuous_cd = true

## Visual + collision. Overridden by subclasses with their own body (Trailer, Bike).
func _build_body() -> void:
	add_child(PartVisual.build(part_id))
	add_child(PartVisual.collision_shape(part_id))

## Called when the player picks the part up or starts dragging it.
func on_grab() -> void:
	pass

func set_carried(on: bool) -> void:
	carried = on
	freeze = on
	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	collision_layer = 0 if on else Data.L_PROPS
	collision_mask = 0 if on else (Data.L_WORLD | Data.L_VEHICLE | Data.L_PROPS | Data.L_STRUCT)

func get_prompt(_player: Node) -> String:
	if kind() == "weapon":
		return "[F] equip %s   [LMB hold] drag" % display_name()
	if kind() == "ammo":
		return "[F] take %s (+%d)" % [display_name(), int(def().get("amount", 1))]
	return "[F] pick up %s (%.1f kg)   [LMB hold] drag   [RMB hold] push" % [display_name(), total_mass()]

## LMB while carrying: food is eaten, the paint can sprays the nearest vehicle.
func use(player: Node) -> void:
	var d := def()
	if kind() == "food":
		player.health = minf(100.0, player.health + float(d.get("heal", 5)))
		player.hud.show_toast("Ate %s (+%d health, now %d)" % [display_name(), int(d.get("heal", 5)), int(player.health)])
		player.carried = null
		queue_free()
	elif part_id == "paint_can":
		for v in get_tree().get_nodes_in_group("vehicles"):
			if (v as Vehicle).near_surface(player.global_position, 3.5):
				(v as Vehicle).cycle_paint()
				player.hud.show_toast("Sprayed the car")
				return
		player.hud.show_toast("Aim the spray can at a vehicle")
