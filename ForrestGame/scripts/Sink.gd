class_name Sink
extends Node3D
## Brick sink tap: slowly fills any container (or tank/radiator part) placed accurately beneath it with water. Infinite supply.
## A container that holds coolant is topped up with water and stays coolant (a coolant/water mix).

const RATE := 0.2        # L/s, slow on purpose
const AXIS_TOL := 0.18   # container centre must be within this of the tap axis (xz)
var tap_pos := Vector3.ZERO   # world position of the tap nozzle (set by owner)
var active_part: Part

func _physics_process(dt: float) -> void:
	active_part = null
	for n in get_tree().get_nodes_in_group("parts"):
		var p := n as Part
		if p == null or p.carried:
			continue
		var d := p.global_position - tap_pos
		if Vector2(d.x, d.z).length() > AXIS_TOL or d.y > 0.0 or d.y < -0.8:
			continue
		var port := FluidPort.of_part(p)
		if port == null or not port.accepts.has("water"):
			continue
		var kind := "water"
		if port.amount() > 0.0001 and port.type() != "water":
			if port.type() != "coolant" or not port.accepts.has("coolant"):
				continue
			kind = "coolant"
		if port.room() <= 0.0:
			continue
		var add := minf(RATE * dt, port.room())
		port._set.call(kind, port.amount() + add)
		active_part = p
