class_name Pump
extends Node3D
## Gas-station dispenser: fills any container/tank/radiator part resting under its nozzle with `fluid`.
## Finite reservoir (state.left, persisted by World so rebuilding a station does not refill it).

const RATE := 0.6            # L/s
const AXIS_TOL := 0.16
var fluid := "gasoline"
var pump_key := ""
var tap_local := Vector3(0, 0.55, 0)
var state := {"left": 600.0}
var active_part: Part

func tap_world() -> Vector3:
	return global_transform * tap_local

func _physics_process(dt: float) -> void:
	active_part = null
	if state["left"] <= 0.0:
		return
	var tap := tap_world()
	for n in get_tree().get_nodes_in_group("parts"):
		var p := n as Part
		if p == null or p.carried:
			continue
		var d := p.global_position - tap
		if Vector2(d.x, d.z).length() > AXIS_TOL or d.y > 0.05 or d.y < -0.8:
			continue
		var port := FluidPort.of_part(p)
		if port == null or not port.accepts.has(fluid):
			continue
		if port.amount() > 0.0001 and port.type() != fluid:
			continue
		var add := minf(minf(RATE * dt, port.room()), state["left"])
		if add <= 0.0:
			continue
		port._set.call(fluid, port.amount() + add)
		state["left"] -= add
		active_part = p
		return
