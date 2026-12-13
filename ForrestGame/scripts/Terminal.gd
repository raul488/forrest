class_name Terminal
extends Interactable
## Gas-station coin terminal: mouse wheel changes the item, F buys it (coins are carried by the Player).

var items: Array = []
var idx := 0
var pad := Vector3.ZERO            # local position (in the parent's space) where purchases appear
var world: Node
var screen: Label3D

static func make_terminal(parent: Node3D, centre: Vector3) -> Terminal:
	var tm := Terminal.new()
	tm.collision_layer = Data.L_STRUCT
	tm.collision_mask = 0
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(0.7, 0.55, 0.12)
	cs.shape = sh
	tm.add_child(cs)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sh.size
	mi.mesh = bm
	mi.material_override = Tex.color_mat(Color(0.1, 0.12, 0.15))
	tm.add_child(mi)
	tm.screen = Label3D.new()
	tm.screen.pixel_size = 0.004
	tm.screen.position = Vector3(0, 0.02, 0.07)
	tm.screen.modulate = Color(0.3, 1.0, 0.4)
	tm.screen.outline_size = 2
	tm.add_child(tm.screen)
	tm.position = centre
	for e in BuildingData.SHOP:
		if not Data.item_def(e["id"]).is_empty():
			tm.items.append(e)
	parent.add_child(tm)
	tm.name = "Terminal"
	tm.refresh()
	return tm

func refresh() -> void:
	var e: Dictionary = items[idx]
	screen.text = "SHOP %d/%d\n%s\n%d coins" % [idx + 1, items.size(), Data.item_def(e["id"]).get("name", e["id"]), e["price"]]

func get_prompt(player: Node) -> String:
	var e: Dictionary = items[idx]
	return "TERMINAL  %s - %d coins   [wheel] change item   [F] buy   (you have %d coins)" % [Data.item_def(e["id"]).get("name", e["id"]), e["price"], player.coins]

func scroll(_player: Node, d: float) -> void:
	idx = posmod(idx + (1 if d > 0.0 else -1), items.size())
	refresh()

func interact(player: Node) -> void:
	var e: Dictionary = items[idx]
	if player.coins < int(e["price"]):
		player.hud.show_toast("Not enough coins: %s costs %d, you have %d" % [Data.item_def(e["id"]).get("name", e["id"]), e["price"], player.coins])
		return
	player.coins -= int(e["price"])
	var p := Loot.make_part(e["id"], e.get("fluid", ""), float(e.get("amount", 0.0)))
	(world if world != null else get_tree().current_scene).add_child(p)
	p.global_position = get_parent().global_transform * pad
	player.hud.show_toast("Bought %s for %d coins (%d left)" % [p.display_name(), e["price"], player.coins])
