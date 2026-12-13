class_name Data
extends RefCounted
## Static game data + formulas. Everything tunable lives here (see SPEC_NOTES.md).
## Speeds are km/h unless a name ends in _ms.

const VERSION := "0.2"

# collision layers (bit values)
const L_WORLD := 1      # terrain / ground
const L_VEHICLE := 2
const L_PROPS := 4      # loose, grabbable bodies
const L_STRUCT := 8     # buildings, rocks, static geometry
const L_PLAYER := 16
const L_ZOMBIE := 32

# ---------------------------------------------------------------- fluids
const FUELS := ["gasoline", "diesel", "electricity"]
# kg per litre (live mass includes fluids)
const FLUID_DENSITY := {"gasoline": 0.74, "diesel": 0.83, "oil": 0.88, "water": 1.0, "coolant": 1.05}
const CONTAINERS := {
	"gascan": {"name": "Jerry can", "cap": 8.0, "mass": 1.6, "shape": "box", "size": Vector3(0.36, 0.46, 0.16), "color": Color(0.75, 0.12, 0.1)},
	"oilcan": {"name": "Oil container", "cap": 5.0, "mass": 0.5, "shape": "box", "size": Vector3(0.22, 0.28, 0.14), "color": Color(0.9, 0.75, 0.1)},
	"coolcan": {"name": "Coolant container", "cap": 5.0, "mass": 0.5, "shape": "box", "size": Vector3(0.22, 0.28, 0.14), "color": Color(0.1, 0.7, 0.35)},
	"bigcan": {"name": "Barrel", "cap": 30.0, "mass": 9.0, "shape": "cyl", "size": Vector3(0.5, 0.8, 0.5), "color": Color(0.15, 0.3, 0.6)},
}

# misc carryable props (starter house, yard, loot). shape: box | cyl (size = diameter,height,diameter)
const PROPS := {
	"trailer": {"name": "Trailer", "kind": "prop", "mass": 85.0, "shape": "box", "size": Vector3(1.4, 0.3, 2.2), "color": Color(0.3, 0.35, 0.3)},
	"box": {"name": "Cardboard box", "kind": "prop", "mass": 6.0, "shape": "box", "size": Vector3(0.5, 0.4, 0.4), "color": Color(0.6, 0.45, 0.25)},
	"cargo_crate": {"name": "Heavy crate", "kind": "prop", "mass": 40.0, "shape": "box", "size": Vector3(0.6, 0.5, 0.6), "color": Color(0.45, 0.35, 0.2)},
	"pallet": {"name": "Wooden pallet", "kind": "prop", "mass": 18.0, "shape": "box", "size": Vector3(1.0, 0.14, 0.8), "color": Color(0.55, 0.4, 0.22)},
	"spout": {"name": "Spout", "kind": "tool", "mass": 0.3, "shape": "box", "size": Vector3(0.05, 0.05, 0.3), "color": Color(0.8, 0.8, 0.8)},
	"sledgehammer": {"name": "Sledgehammer", "kind": "weapon", "mass": 4.5, "shape": "box", "size": Vector3(0.216, 0.059, 0.912), "color": Color(0.35, 0.25, 0.15), "melee": true, "dmg": [60, 80], "cd": 0.75, "view": {"pos": Vector3(0.06, 0.03, 0.05), "rot": Vector3(35, 4, 60), "scale": 1, "hands": [{"side": "r", "pos": Vector3(0, 0, 0.15), "axis": Vector3(0, 0, -1)}, {"side": "l", "pos": Vector3(0, 0, -0.22), "axis": Vector3(0, 0, -1)}]}},
	"paint_can": {"name": "Paint spray can", "kind": "tool", "mass": 0.4, "shape": "cyl", "size": Vector3(0.07, 0.22, 0.07), "color": Color(0.1, 0.5, 0.9)},
	"apple": {"name": "Apple", "kind": "food", "mass": 0.2, "shape": "cyl", "size": Vector3(0.08, 0.08, 0.08), "color": Color(0.8, 0.1, 0.1), "heal": 10},
	"banana": {"name": "Banana", "kind": "food", "mass": 0.15, "shape": "box", "size": Vector3(0.04, 0.04, 0.18), "color": Color(0.95, 0.85, 0.2), "heal": 12},
	"coin": {"name": "Coin", "kind": "coin", "mass": 0.01, "shape": "cyl", "size": Vector3(0.06, 0.012, 0.06), "color": Color(0.95, 0.8, 0.2), "value": 10},
	"cd": {"name": "CD", "kind": "prop", "mass": 0.02, "shape": "cyl", "size": Vector3(0.12, 0.01, 0.12), "color": Color(0.7, 0.7, 0.8)},
	"newspaper": {"name": "Newspaper", "kind": "prop", "mass": 0.1, "shape": "box", "size": Vector3(0.3, 0.02, 0.4), "color": Color(0.8, 0.8, 0.75)},
	"toy_fiat": {"name": "Toy Fiat 126p", "kind": "prop", "mass": 0.2, "shape": "box", "size": Vector3(0.07, 0.06, 0.12), "color": Color(0.8, 0.15, 0.15)},
	"speedometer": {"name": "Digital speedometer", "kind": "prop", "mass": 0.2, "shape": "box", "size": Vector3(0.12, 0.08, 0.04), "color": Color(0.1, 0.1, 0.1)},
	"protractor": {"name": "Digital protractor/level", "kind": "prop", "mass": 0.3, "shape": "box", "size": Vector3(0.22, 0.04, 0.06), "color": Color(0.9, 0.6, 0.1)},
	"trash_bag": {"name": "Trash bag", "kind": "prop", "mass": 3.0, "shape": "box", "size": Vector3(0.4, 0.5, 0.4), "color": Color(0.05, 0.05, 0.05)},
	"fish_food": {"name": "Fish food", "kind": "food", "mass": 0.1, "shape": "cyl", "size": Vector3(0.08, 0.1, 0.08), "color": Color(0.9, 0.4, 0.1), "heal": 3},
	"bike_frame": {"name": "Bicycle frame", "kind": "prop", "mass": 7.0, "shape": "box", "size": Vector3(0.05, 0.5, 1.0), "color": Color(0.2, 0.4, 0.7)},
	"bike_rim": {"name": "Bicycle rim", "kind": "prop", "mass": 1.0, "shape": "cyl", "size": Vector3(0.6, 0.03, 0.6), "color": Color(0.8, 0.8, 0.85), "axis": "x"},
	"bike_tyre": {"name": "Bicycle tyre", "kind": "prop", "mass": 0.8, "shape": "cyl", "size": Vector3(0.66, 0.05, 0.66), "color": Color(0.05, 0.05, 0.05), "axis": "x"},
}

# ---------------------------------------------------------------- parts
# kind decides which slot accepts it. Stats are inline so swaps change performance.
const PARTS := {
	# engines: hp, max_rpm, idle_rpm, oil_cap (L), heat (0..1 vs radiator rating), fuel
	"eng_fiat650": {"name": "Fiat 650 engine", "kind": "engine", "mass": 55.0, "fuel": "gasoline", "hp": 24.0, "max_rpm": 5500.0, "idle_rpm": 900.0, "oil_cap": 5.0, "heat": 0.35},
	"eng_diesel": {"name": "EngineD (diesel)", "kind": "engine", "mass": 140.0, "fuel": "diesel", "hp": 55.0, "max_rpm": 4200.0, "idle_rpm": 800.0, "oil_cap": 5.0, "heat": 0.6},
	"eng_v8": {"name": "V8 (diesel)", "kind": "engine", "mass": 220.0, "fuel": "diesel", "hp": 180.0, "max_rpm": 5500.0, "idle_rpm": 700.0, "oil_cap": 5.0, "heat": 1.0},
	"eng_electric": {"name": "Electric Engine", "kind": "engine", "mass": 90.0, "fuel": "electricity", "hp": 60.0, "max_rpm": 8000.0, "idle_rpm": 0.0, "oil_cap": 0.0, "heat": 0.0},
	# gearboxes: forward ratios (game ratios, see Decisions #10), reverse ratio
	"gb_fiat4": {"name": "Fiat 4-speed gearbox", "kind": "gearbox", "mass": 30.0, "ratios": [6.0, 3.6, 2.4, 1.63], "reverse": 6.0},
	"gb_5": {"name": "5-speed gearbox", "kind": "gearbox", "mass": 48.0, "ratios": [7.0, 4.2, 2.8, 1.9, 1.25], "reverse": 7.0},
	"gb_ev": {"name": "Single-speed EV gearbox", "kind": "gearbox", "mass": 22.0, "ratios": [2.0], "reverse": 2.0},
	# radiators: rating = max heat they can shed (compare with engine heat), water capacity in L
	"rad_low": {"name": "Radiator (Low)", "kind": "radiator", "mass": 6.0, "rating": 0.4, "cap": 3.0},
	"rad_med": {"name": "Radiator (Medium)", "kind": "radiator", "mass": 11.0, "rating": 0.7, "cap": 5.0},
	"rad_high": {"name": "Radiator (High)", "kind": "radiator", "mass": 18.0, "rating": 1.1, "cap": 8.0},
	# batteries: charge in Ah-ish units (arbitrary), electric engines drain it
	"bat_small": {"name": "Car battery", "kind": "battery", "mass": 14.0, "cap": 100.0},
	"bat_large": {"name": "Heavy battery pack", "kind": "battery", "mass": 60.0, "cap": 600.0},
	# wheels/tyres: ratio = tyre diameter / 0.5 m (rev-limiter formula), radius in m, grip multiplier
	"tyre_fiat": {"name": "Fiat wheel + tyre", "kind": "wheel", "mass": 14.5, "ratio": 1.0, "radius": 0.25, "grip": 1.0},
	"tyre_off": {"name": "Off-road wheel + tyre", "kind": "wheel", "mass": 22.0, "ratio": 1.2, "radius": 0.30, "grip": 1.15, "size": Vector3(0.6, 0.24, 0.6)},
	"tyre_small": {"name": "Small wheel + tyre", "kind": "wheel", "mass": 10.0, "ratio": 0.85, "radius": 0.21, "grip": 0.9, "size": Vector3(0.42, 0.16, 0.42)},
	# misc
	"seat_front": {"name": "Front seat", "kind": "seat", "mass": 12.0},
	"seat_back": {"name": "Back seat", "kind": "seat", "mass": 16.0},
	"tank_fiat": {"name": "Fuel tank (25 L)", "kind": "tank", "mass": 7.0, "cap": 25.0},
	"tacho": {"name": "RPM tachometer (starter exclusive)", "kind": "tacho", "mass": 0.4},
	# the real door and front lid, cut from the car model (assets_source/build_fiat_panels.py prints these numbers);
	# hinge = hinge point relative to the part's box centre, for the left door (the right door is its mirror image)
	"door_fiat": {"name": "Fiat door", "kind": "door", "mass": 14.0, "hinge": Vector3(-0.036, -0.012, -0.515), "size": Vector3(0.31, 0.99, 1.03)},
	"hood_fiat": {"name": "Fiat hood", "kind": "hood", "mass": 9.0, "hinge": Vector3(0.0, 0.088, 0.353), "size": Vector3(1.27, 0.19, 0.71)},
}

# slot id -> accepted kind (Fiat 126p). Hybrids reuse the same kinds on other chassis.
const FIAT_SLOTS := {
	"engine": "engine", "gearbox": "gearbox", "radiator": "radiator", "battery": "battery",
	"tank": "tank", "seat_driver": "seat", "seat_back": "seat", "tacho": "tacho",
	"wheel_FL": "wheel", "wheel_FR": "wheel", "wheel_RL": "wheel", "wheel_RR": "wheel",
	"door_L": "door", "door_R": "door", "hood": "hood",
}

const FIAT_CHASSIS_MASS := 400.0   # bare shell + interior trim, kg
const DESIGN_MASS := 600.0         # fully assembled Fiat (suspension is tuned for this)
const FULL_LOCK_DEG := 30.0
const STEER_FLOOR := 0.10          # steering lock never below 10 % of full lock
const DRIVETRAIN_EFF := 0.85
const FUEL_RATE := 0.00012        # litres per second per hp at full load

# ---------------------------------------------------------------- formulas (Forrest/Mechanics)
static func rev_limit_kmh(max_rpm: float, gear_ratio: float, tyre_ratio: float) -> float:
	## Speed = 0.0225 x max RPM / gear ratio x tyre ratio
	return 0.0225 * max_rpm / gear_ratio * tyre_ratio

static func aero_limit_kmh(hp: float) -> float:
	## Top speed ~ 61 x (hp / 15)^0.35
	return 61.0 * pow(hp / 15.0, 0.35)

static func top_speed_kmh(hp: float, max_rpm: float, gear_ratio: float, tyre_ratio: float) -> float:
	return minf(rev_limit_kmh(max_rpm, gear_ratio, tyre_ratio), aero_limit_kmh(hp))

static func steer_factor(speed_kmh: float, top_kmh: float) -> float:
	## 1.0 at standstill falling linearly with speed, floor 10 %.
	if top_kmh <= 0.0:
		return 1.0
	return maxf(STEER_FLOOR, 1.0 - absf(speed_kmh) / top_kmh)

static func rpm_for_speed(speed_kmh: float, gear_ratio: float, tyre_ratio: float) -> float:
	## Inverse of rev_limit_kmh.
	return absf(speed_kmh) * gear_ratio / (0.0225 * tyre_ratio)

## Engine power curve, 1.0 at 85 % of max rpm, ~0.5 near idle, 0 above the limiter.
static func power_curve(rpm: float, max_rpm: float) -> float:
	if rpm >= max_rpm:
		return 0.0
	var x := rpm / max_rpm
	return clampf(1.0 - 1.1 * (x - 0.85) * (x - 0.85), 0.25, 1.0)

# ---------------------------------------------------------------- weapons / ammo (Forrest/Weapons, Ammunition)
# dmg = [close, mid, far] (min,max) bands; range split distances in m
## dmg = [close, mid, far] ranges; bands = [close < m, mid < m] (beyond = far); cd = seconds between shots; reload = seconds
const WEAPONS := {
	"glock17": {"name": "Glock 17 (G17)", "dmg": [[90, 100], [40, 55], [40, 40]], "mag": 17, "ammo": "ammo_glock", "price": 230, "alt_price": 37, "rarity": -1.0, "auto": false,
		"bands": [14.0, 35.0], "cd": 0.16, "reload": 1.4, "size": Vector3(0.034, 0.148, 0.213), "view": {"pos": Vector3(-0.02, -0.01, 0.06), "rot": Vector3(0, 3, 0), "scale": 1.15, "hands": [{"side": "r", "pos": Vector3(0.002, -0.008, 0.006), "axis": Vector3(0, 1, -0.3)}]}},
	"remington870": {"name": "Remington 870", "dmg": [[300, 300], [200, 300], [100, 150]], "mag": 5, "ammo": "ammo_shells", "price": 0, "rarity": 0.08, "auto": false,
		"bands": [10.0, 24.0], "cd": 0.9, "reload": 2.2, "size": Vector3(0.048, 0.177, 1.005), "view": {"pos": Vector3(-0.03, -0.03, 0.18), "rot": Vector3(5, 4, 0), "scale": 1, "hands": [{"side": "r", "pos": Vector3(0, 0, 0), "axis": Vector3(0, 0.8, -0.6)}, {"side": "l", "pos": Vector3(0, 0.018, -0.373), "axis": Vector3(0, 0.05, -1)}]}},
	"revolver": {"name": "Revolver", "dmg": [[100, 160], [70, 80], [50, 60]], "mag": 6, "ammo": "ammo_revolver", "price": 310, "rarity": -1.0, "auto": false,
		"bands": [14.0, 38.0], "cd": 0.5, "reload": 2.0, "size": Vector3(0.039, 0.16, 0.322), "view": {"pos": Vector3(-0.03, 0, 0.05), "rot": Vector3(0, 3, 0), "scale": 1.1, "hands": [{"side": "r", "pos": Vector3(0, -0.01, 0.008), "axis": Vector3(0, 1, -0.45)}]}},
	"scorpion": {"name": "Scorpion SMG", "dmg": [[60, 80], [30, 40], [26, 28]], "mag": 30, "ammo": "ammo_scorpion", "price": 550, "rarity": -1.0, "auto": true,
		"bands": [12.0, 30.0], "cd": 0.085, "reload": 1.8, "size": Vector3(0.058, 0.249, 0.476), "view": {"pos": Vector3(-0.01, 0.0, 0.08), "rot": Vector3(2, 4, 0), "scale": 1, "hands": [{"side": "r", "pos": Vector3(0, -0.01, 0.005), "axis": Vector3(0, 1, -0.35)}, {"side": "l", "pos": Vector3(0, 0.06, -0.17), "axis": Vector3(0, 0.15, -1)}]}},
	"rpg": {"name": "Rocket Launcher", "dmg": [[9999, 9999], [9999, 9999], [9999, 9999]], "mag": 1, "ammo": "ammo_rpg", "price": 0, "rarity": 0.05, "auto": false,
		"bands": [40.0, 80.0], "cd": 1.2, "reload": 2.5, "size": Vector3(0.116, 0.228, 1.203), "view": {"pos": Vector3(0.0, 0.06, 0.17), "rot": Vector3(1, 3, 0), "scale": 1, "hands": [{"side": "r", "pos": Vector3(0, -0.045, 0.01), "axis": Vector3(0, 1, -0.4)}, {"side": "l", "pos": Vector3(0, 0.025, -0.17), "axis": Vector3(0, 0, -1)}]}},
}
const AMMO := {
	"ammo_shells": {"name": "Shotgun shells", "amount": 15, "rarity": 0.10, "size": Vector3(0.068, 0.068, 0.074)},
	"ammo_rpg": {"name": "RPG warhead", "amount": 1, "rarity": 0.12, "size": Vector3(0.087, 0.1, 0.443)},
	"ammo_glock": {"name": "Glock 17 magazine", "amount": 17, "rarity": -1.0, "size": Vector3(0.029, 0.134, 0.04)},
	"ammo_revolver": {"name": "Revolver clip", "amount": 6, "rarity": -1.0, "size": Vector3(0.052, 0.052, 0.081)},
	"ammo_scorpion": {"name": "Scorpion magazine", "amount": 30, "rarity": -1.0, "size": Vector3(0.028, 0.178, 0.07)},
}

static func part(id: String) -> Dictionary:
	return PARTS.get(id, {})

## Any carryable thing: vehicle part, fluid container, tool/prop, weapon, ammo.
static func item_def(id: String) -> Dictionary:
	if PARTS.has(id):
		return PARTS[id]
	if CONTAINERS.has(id):
		var d: Dictionary = CONTAINERS[id].duplicate()
		d["kind"] = "container"
		return d
	if PROPS.has(id):
		return PROPS[id]
	if WEAPONS.has(id):
		var w: Dictionary = WEAPONS[id].duplicate()
		w["kind"] = "weapon"
		w["mass"] = 3.0
		w["shape"] = "box"
		w["color"] = Color(0.12, 0.12, 0.14)
		return w
	if AMMO.has(id):
		var a: Dictionary = AMMO[id].duplicate()
		a["kind"] = "ammo"
		a["mass"] = 0.3
		a["shape"] = "box"
		if not a.has("size"):
			a["size"] = Vector3(0.1, 0.06, 0.14)
		a["color"] = Color(0.7, 0.55, 0.1)
		return a
	return {}

static func default_fiat_parts() -> Dictionary:
	## Fully assembled stock Fiat 126p.
	return {
		"engine": "eng_fiat650", "gearbox": "gb_fiat4", "radiator": "rad_low", "battery": "bat_small",
		"tank": "tank_fiat", "seat_driver": "seat_front", "seat_back": "seat_back",
		"wheel_FL": "tyre_fiat", "wheel_FR": "tyre_fiat", "wheel_RL": "tyre_fiat", "wheel_RR": "tyre_fiat",
	}
