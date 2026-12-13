class_name Loot
extends RefCounted
## Loot roll + spawn. Slot i of a building is deterministic (plan.seed, i), so a rebuilt building offers the same
## items minus the ones the player already took (World.loot_taken).

static func make_part(id: String, fluid := "", amount := 0.0) -> Part:
	var p := Part.create(id)
	if fluid != "" and amount > 0.0:
		p.set_state({"fluid_type": fluid, "fluid_amount": amount, "extra": {}})
	return p

## The item stack for slot i (id + state), as a Part ready to be added to the tree.
static func roll_slot(plan: Dictionary, i: int) -> Part:
	var r := WorldGen.rng(int(plan["seed"]), i, 31)
	var table: String = BuildingData.TYPES[plan["type"]]["table"]
	var id := BuildingData.roll_item(table, r)
	var p := Part.create(id)
	match id:
		"gascan":
			p.set_state({"fluid_type": "gasoline", "fluid_amount": snappedf(r.randf_range(0.0, 8.0) if r.randf() < 0.7 else 0.0, 0.1), "extra": {}})
		"oilcan":
			p.set_state({"fluid_type": "oil", "fluid_amount": snappedf(r.randf_range(1.0, 5.0), 0.1), "extra": {}})
		"coolcan":
			p.set_state({"fluid_type": "coolant", "fluid_amount": snappedf(r.randf_range(2.0, 5.0), 0.1), "extra": {}})
		"bigcan":
			p.set_state({"fluid_type": "diesel" if r.randf() < 0.6 else "gasoline", "fluid_amount": snappedf(r.randf_range(5.0, 30.0), 0.5), "extra": {}})
		"bat_small", "bat_large":
			p.extra["charge"] = float(Data.item_def(id).get("cap", 100.0)) * r.randf_range(0.2, 1.0)
		"coin":
			p.extra["value"] = r.randi_range(5, 30)
	if Data.WEAPONS.has(id):
		var mag: int = Data.WEAPONS[id]["mag"]
		p.extra["mag"] = r.randi_range(ceili(mag * 0.3), mag)
	return p

static func coin_value(p: Part) -> int:
	return int(p.extra.get("value", p.def().get("value", 10)))
