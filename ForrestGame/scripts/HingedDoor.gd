class_name HingedDoor
extends Node3D
## Pivot node at the hinge edge. `open` 0..1 swings it about Y (or X for the car hood). Used by house doors and car doors/hood.
## F on a door HOLDS it (it is not removed); mouse wheel opens/closes; F again lets go (Forrest/Other).

var open := 0.0
var max_angle := deg_to_rad(95.0)
var side := 1.0           # +1 / -1 swing direction
var base_yaw := 0.0
var label := "door"
var slot := ""            # for car doors: the vehicle slot id
var axis := "y"           # "y" = side-hinged door, "x" = lid hinged along its edge (car hood)

func set_open(f: float) -> void:
	open = clampf(f, 0.0, 1.0)
	if axis == "x":
		rotation.x = side * max_angle * open
	else:
		rotation.y = base_yaw + side * max_angle * open

func add_open(d: float) -> void:
	var was := open
	set_open(open + d)
	if not is_inside_tree():
		return
	var car := slot != ""
	if was <= 0.001 and open > 0.001:
		Snd.play_at("click" if car else "door_creak", global_position, -4.0)
	elif was > 0.001 and open <= 0.001:
		Snd.play_at("car_door_shut" if car else "door_shut", global_position, -2.0)
	elif not car and absf(open - was) > 0.0 and randf() < 0.3:
		Snd.play_at("door_creak", global_position, -10.0, 1.0, 0.15)

## House door: leaf of `width` x `height`, hinge at this node's origin, leaf extending along local +X.
static func make_house_door(parent: Node, hinge: Vector3, yaw: float, width: float, height: float, mat: Material, open_frac: float, nm: String) -> HingedDoor:
	var d := HingedDoor.new()
	d.name = nm
	d.label = nm
	d.base_yaw = yaw
	d.position = hinge
	var body := DoorBody.new()
	body.door = d
	body.collision_layer = Data.L_STRUCT
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(width, height, 0.06)
	cs.shape = sh
	cs.position = Vector3(width * 0.5, height * 0.5, 0)
	body.add_child(cs)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sh.size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = cs.position
	body.add_child(mi)
	var knob := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.04
	sm.height = 0.08
	knob.mesh = sm
	knob.material_override = Tex.color_mat(Color(0.85, 0.7, 0.2), 0.3)
	knob.position = Vector3(width - 0.12, height * 0.45, 0.06)
	body.add_child(knob)
	d.add_child(body)
	parent.add_child(d)
	d.set_open(open_frac)
	return d

class DoorBody extends StaticBody3D:
	var door: HingedDoor
	func get_prompt(_p: Node) -> String:
		return "[F] hold the %s, then [Wheel] to open / close   (%d%% open)" % [door.label, int(door.open * 100.0)]
	func interact(player: Node) -> void:
		player.hold_door(door)
	func scroll(_player: Node, d: float) -> void:
		door.add_open(d * 1.5)
