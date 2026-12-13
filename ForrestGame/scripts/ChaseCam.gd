class_name ChaseCam
extends Node3D
## Third-person chase camera for vehicles. Mouse orbits; offset eases back behind the car.

var target: Node3D
var cam: Camera3D
var yaw_off := 0.0
var pitch := 0.28
var dist := 6.5
var heading := 0.0
var idle_t := 0.0
var locked := false   # debug: keep yaw_off fixed

func _ready() -> void:
	cam = Camera3D.new()
	cam.fov = 70.0
	cam.far = 1200.0
	add_child(cam)

func activate(t: Node3D) -> void:
	target = t
	heading = atan2(-(-t.global_transform.basis.z).x, -(-t.global_transform.basis.z).z)
	yaw_off = 0.0
	set_process(true)
	cam.make_current()

func deactivate() -> void:
	target = null

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		yaw_off -= e.relative.x * 0.003
		pitch = clampf(pitch + e.relative.y * 0.003, -0.05, 1.2)
		idle_t = 0.0

func _process(dt: float) -> void:
	if target == null:
		return
	idle_t += dt
	var f := -target.global_transform.basis.z
	heading = lerp_angle(heading, atan2(-f.x, -f.z), clampf(4.0 * dt, 0.0, 1.0))
	if idle_t > 1.5 and not locked:
		yaw_off = lerpf(yaw_off, 0.0, clampf(2.0 * dt, 0.0, 1.0))
	var yaw := heading + yaw_off
	var tp := target.global_position + Vector3(0, 1.0, 0)
	var dir := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
	cam.global_position = tp + dir * dist
	cam.look_at(tp, Vector3.UP)
