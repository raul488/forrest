class_name Interactable
extends StaticBody3D
## Generic world object the player can aim at: shows `prompt`, runs `on_use` when F is pressed.

var prompt := "[F] use"
var on_use: Callable
var on_scroll: Callable

static func make(parent: Node, centre: Vector3, size: Vector3, mat: Material, prompt_text: String, cb: Callable, nm := "") -> Interactable:
	var it := Interactable.new()
	it.collision_layer = Data.L_STRUCT
	it.collision_mask = 0
	it.prompt = prompt_text
	it.on_use = cb
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	cs.shape = sh
	it.add_child(cs)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	it.add_child(mi)
	it.position = centre
	if nm != "":
		it.name = nm
	parent.add_child(it)
	return it

func get_prompt(_player: Node) -> String:
	return prompt

func interact(player: Node) -> void:
	if on_use.is_valid():
		on_use.call(player)

func scroll(player: Node, d: float) -> void:
	if on_scroll.is_valid():
		on_scroll.call(player, d)
