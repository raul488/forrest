class_name BuildingData
extends RefCounted
## Building / loot tables (Forrest/Buildings, Weapons, Ammunition). Pure data + pure picking helpers (thread-safe).
## Footprint w x d is the LOCAL size (front = +Z). `weight` = share of grid cells, 0 before `min_dist`.
## `blend` = metres the terrain is eased from the foundation level. Loot ranges follow the spec where it gives one
## (School 30-100, Prison 30-100, Concrete House 10-60, Apartment > 100); the rest are my tuning (Decisions.md).

const TYPES := {
	"shack": {"name": "Shack", "w": 3.8, "d": 3.6, "floors": 1, "weight": 24.0, "min_dist": 0.0, "loot": [2, 5], "table": "domestic", "zombies": [0, 1],
		"wall": Color(0.45, 0.32, 0.2), "roof": Color(0.25, 0.18, 0.14), "roof_style": "gable"},
	"cabin": {"name": "Cabin", "w": 6.8, "d": 5.2, "floors": 1, "weight": 14.0, "min_dist": 0.0, "loot": [5, 14], "table": "domestic", "zombies": [0, 2],
		"wall": Color(0.5, 0.33, 0.18), "roof": Color(0.3, 0.2, 0.15), "roof_style": "gable"},
	"stone_house": {"name": "Stone House", "w": 8.4, "d": 7.0, "floors": 1, "weight": 10.0, "min_dist": 0.0, "loot": [8, 22], "table": "domestic", "zombies": [0, 2],
		"wall": Color(0.5, 0.49, 0.46), "roof": Color(0.35, 0.2, 0.16), "roof_style": "gable", "rooms": 2},
	"concrete_house": {"name": "Concrete House", "w": 14.0, "d": 9.0, "floors": 1, "attic": true, "weight": 8.0, "min_dist": 250.0, "loot": [10, 60], "table": "domestic", "zombies": [1, 4],
		"wall": Color(0.62, 0.62, 0.6), "roof": Color(0.3, 0.3, 0.32), "roof_style": "gable", "rooms": 3, "sections": 2},
	"ruined_brick_house": {"name": "Ruined Brick House", "w": 8.0, "d": 7.0, "floors": 1, "weight": 8.0, "min_dist": 0.0, "loot": [3, 10], "table": "domestic", "zombies": [0, 2],
		"wall": Color(0.55, 0.28, 0.2), "roof": Color(0.2, 0.2, 0.2), "roof_style": "none", "ruin": true, "rooms": 2},
	"ruined_stone_house": {"name": "Ruined Stone House", "w": 7.5, "d": 6.5, "floors": 1, "weight": 7.0, "min_dist": 0.0, "loot": [3, 10], "table": "domestic", "zombies": [0, 2],
		"wall": Color(0.45, 0.44, 0.42), "roof": Color(0.2, 0.2, 0.2), "roof_style": "none", "ruin": true},
	"ruined_barn": {"name": "Ruined Barn", "w": 13.0, "d": 8.0, "floors": 1, "weight": 6.0, "min_dist": 150.0, "loot": [4, 12], "table": "industrial", "zombies": [0, 3],
		"wall": Color(0.5, 0.18, 0.12), "roof": Color(0.25, 0.14, 0.1), "roof_style": "none", "ruin": true, "special": "fiat"},
	"ruined_ship": {"name": "Ruined Ship", "w": 24.0, "d": 7.0, "floors": 1, "weight": 3.0, "min_dist": 500.0, "loot": [6, 16], "table": "industrial", "zombies": [1, 3],
		"wall": Color(0.3, 0.25, 0.2), "roof": Color(0.2, 0.2, 0.2), "roof_style": "none", "kind": "ship"},
	"tower": {"name": "Tower", "w": 6.0, "d": 6.0, "floors": 4, "fh": 3.4, "weight": 4.0, "min_dist": 200.0, "loot": [6, 16], "table": "industrial", "zombies": [1, 3],
		"wall": Color(0.55, 0.55, 0.53), "roof": Color(0.3, 0.3, 0.3), "roof_style": "flat"},
	"radio_mast": {"name": "Radio Mast", "w": 11.0, "d": 5.0, "floors": 1, "weight": 5.0, "min_dist": 150.0, "loot": [2, 6], "table": "industrial", "zombies": [0, 1],
		"wall": Color(0.5, 0.5, 0.5), "roof": Color(0.25, 0.25, 0.25), "roof_style": "flat", "kind": "mast"},
	"radio_station": {"name": "Radio Station", "w": 30.0, "d": 9.0, "floors": 4, "fh": 3.2, "weight": 2.0, "min_dist": 1200.0, "loot": [20, 50], "table": "industrial", "zombies": [3, 6],
		"wall": Color(0.6, 0.6, 0.58), "roof": Color(0.3, 0.3, 0.33), "roof_style": "flat", "kind": "radio"},
	"school": {"name": "School", "w": 34.0, "d": 12.0, "floors": 2, "weight": 1.5, "min_dist": 1500.0, "loot": [30, 100], "table": "domestic", "zombies": [3, 7],
		"wall": Color(0.72, 0.62, 0.42), "roof": Color(0.3, 0.25, 0.22), "roof_style": "flat", "rooms": 5, "corridor": true},
	"prison": {"name": "Prison", "w": 40.0, "d": 30.0, "floors": 2, "weight": 1.0, "min_dist": 2500.0, "loot": [30, 100], "table": "armory", "zombies": [5, 10],
		"wall": Color(0.45, 0.45, 0.47), "roof": Color(0.25, 0.25, 0.27), "roof_style": "flat", "kind": "prison", "hi": true},
	"apartment_complex": {"name": "Apartment Complex", "w": 30.0, "d": 16.0, "floors": 5, "weight": 0.8, "min_dist": 3000.0, "loot": [100, 170], "table": "domestic", "zombies": [6, 12],
		"wall": Color(0.62, 0.55, 0.48), "roof": Color(0.28, 0.28, 0.3), "roof_style": "flat", "rooms": 5, "corridor": true},
	"haunted_house": {"name": "Haunted House", "w": 16.0, "d": 12.0, "floors": 3, "weight": 1.0, "min_dist": 2000.0, "loot": [15, 40], "table": "armory", "zombies": [6, 12],
		"wall": Color(0.22, 0.2, 0.26), "roof": Color(0.1, 0.1, 0.13), "roof_style": "gable", "rooms": 3, "haunted": true},
	# roadside types (placed next to the road, front facing it)
	"gas_station": {"name": "Gas Station", "w": 24.0, "d": 18.0, "floors": 1, "weight": 0.0, "min_dist": 0.0, "loot": [8, 16], "table": "gas", "zombies": [0, 2],
		"wall": Color(0.82, 0.8, 0.72), "roof": Color(0.7, 0.12, 0.1), "roof_style": "flat", "kind": "gas", "roadside": true, "special": "ev_fiat"},
	"bus_stop": {"name": "Bus Stop", "w": 4.6, "d": 2.6, "floors": 1, "weight": 0.0, "min_dist": 0.0, "loot": [1, 3], "table": "domestic", "zombies": [0, 0],
		"wall": Color(0.3, 0.45, 0.5), "roof": Color(0.2, 0.3, 0.35), "roof_style": "flat", "kind": "bus", "roadside": true, "blend": 2.0},
}

## Weighted item tables. "armory" is built so the spec's rarities hold as shares of 100:
## Remington 8 %, RPG 5 %, shell pack 10 %, RPG warhead 12 %.
const LOOT_TABLES := {
	"domestic": [["apple", 14], ["banana", 10], ["fish_food", 3], ["box", 8], ["trash_bag", 6], ["cd", 3], ["newspaper", 4], ["toy_fiat", 1], ["coin", 22],
		["oilcan", 3], ["gascan", 4], ["paint_can", 2], ["tyre_small", 2], ["seat_back", 2], ["bat_small", 2], ["tyre_fiat", 2], ["remington870", 1],
		["glock17", 1], ["ammo_shells", 2], ["ammo_glock", 1], ["sledgehammer", 1], ["pallet", 3], ["cargo_crate", 3]],
	"industrial": [["tyre_fiat", 8], ["tyre_small", 3], ["tyre_off", 2], ["seat_front", 4], ["seat_back", 3], ["rad_low", 6], ["rad_med", 3], ["rad_high", 1],
		["bat_small", 6], ["bat_large", 1], ["tank_fiat", 3], ["gb_fiat4", 3], ["gb_5", 1], ["eng_fiat650", 2], ["eng_diesel", 1], ["eng_v8", 0.5],
		["eng_electric", 0.5], ["door_fiat", 5], ["hood_fiat", 3], ["gascan", 8], ["oilcan", 7], ["bigcan", 3], ["coolcan", 5], ["paint_can", 3],
		["coin", 12], ["apple", 3], ["box", 3], ["pallet", 3], ["cargo_crate", 2], ["sledgehammer", 2]],
	"gas": [["gascan", 22], ["oilcan", 18], ["coolcan", 14], ["bigcan", 6], ["tyre_fiat", 8], ["bat_small", 6], ["rad_low", 4], ["rad_med", 3],
		["coin", 12], ["apple", 4], ["banana", 3]],
	"armory": [["remington870", 8], ["rpg", 5], ["ammo_shells", 10], ["ammo_rpg", 12], ["glock17", 4], ["revolver", 3], ["scorpion", 2],
		["ammo_glock", 6], ["ammo_revolver", 5], ["ammo_scorpion", 4], ["apple", 8], ["banana", 6], ["coin", 20], ["box", 3], ["trash_bag", 4]],
}

## Gas Station terminal (coins). Entries whose item does not exist are skipped by the terminal.
const SHOP := [
	{"id": "gascan", "price": 25, "fluid": "gasoline", "amount": 8.0},
	{"id": "oilcan", "price": 15, "fluid": "oil", "amount": 5.0},
	{"id": "coolcan", "price": 18, "fluid": "coolant", "amount": 5.0},
	{"id": "bigcan", "price": 70, "fluid": "diesel", "amount": 30.0},
	{"id": "tyre_fiat", "price": 40},
	{"id": "bat_small", "price": 60},
	{"id": "rad_med", "price": 90},
	{"id": "seat_front", "price": 35},
	{"id": "glock17", "price": 230},
	{"id": "ammo_glock", "price": 40},
	{"id": "revolver", "price": 310},
	{"id": "ammo_revolver", "price": 35},
	{"id": "scorpion", "price": 550},
	{"id": "ammo_scorpion", "price": 60},
]

static func footprint(type: String, quarter: int) -> Vector2:
	var t: Dictionary = TYPES[type]
	return Vector2(t["d"], t["w"]) if quarter % 2 == 1 else Vector2(t["w"], t["d"])

static func pick_type(roll: float, dist: float, highland: float) -> String:
	var total := 0.0
	var ws := {}
	for id: String in TYPES:
		var t: Dictionary = TYPES[id]
		var w: float = t["weight"]
		if w <= 0.0 or dist < float(t["min_dist"]):
			continue
		if t.get("hi", false):
			w *= 4.0 if highland > 0.3 else 0.25
		if t["floors"] > 1 or id == "radio_station":
			w *= 0.6 + 0.8 * smoothstep(0.0, 5000.0, dist)       # big landmarks grow commoner with distance
		ws[id] = w
		total += w
	var r := roll * total
	for id: String in ws:
		r -= ws[id]
		if r <= 0.0:
			return id
	return "shack"

static func roll_item(table: String, rng: RandomNumberGenerator) -> String:
	var list: Array = LOOT_TABLES[table]
	var total := 0.0
	for e in list:
		total += float(e[1])
	var r := rng.randf() * total
	for e in list:
		r -= float(e[1])
		if r <= 0.0:
			return e[0]
	return list[0][0]
