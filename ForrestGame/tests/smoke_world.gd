extends SceneTree
func _initialize() -> void:
	WorldGen.setup(126126)
	var counts := {}
	var found := {}
	var t0 := Time.get_ticks_usec()
	for i in range(-20, 21):
		for j in range(-20, 21):
			var p := WorldGen.building_at_cell(i, j)
			if p.is_empty(): continue
			counts[p["type"]] = counts.get(p["type"], 0) + 1
			found[p["foundation"]] = found.get(p["foundation"], 0) + 1
	print("cells ms ", (Time.get_ticks_usec() - t0) / 1000.0)
	print("grid types ", counts)
	print("foundations ", found)
	for k in range(-2, 8):
		var r := WorldGen.roadside_at(k)
		if not r.is_empty():
			print("roadside ", k, " ", r["type"], " at ", snappedf(r["x"], 0.1), ",", snappedf(r["z"], 0.1), " q=", r["q"], " sy=", snappedf(r["sy"], 0.1), " ", r["foundation"])
	var near := WorldGen.plans_in_rect(-300, 0, 100, 900, 0.0)
	for p in near:
		print("near ", p["id"], " ", p["type"], " ", snappedf(p["x"], 1.0), ",", snappedf(p["z"], 1.0), " loot ", p["loot_n"], " zomb ", p["zombies_n"], " ", p["foundation"])
	quit()
