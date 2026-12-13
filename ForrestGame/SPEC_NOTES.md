# Forrest — SPEC NOTES

Distilled from `Forrest/{Core,Environment,Buildings,Starter House,Fuel,Mechanics,Weapons,Ammunition,Other}` and
`game_ready/README.md` + the parsed GLB JSON header. Where the prompt and a file disagree the **file wins**;
where files disagree with the README about the *model*, the **README wins**.

## 1. Controls / physics (Core, Other)
| Input | Action |
|---|---|
| W A S D | move / drive |
| Mouse | look (FPS on foot, chase cam in vehicle) |
| F | pick up / drop. On a door/car door: hold it *without removing*, mouse wheel opens/closes it |
| LMB drag | drag/manipulate a physical object in 3D |
| RMB drag | push objects |
| LMB press | attack with equipped weapon/item |
| R (seated, driver) | start / turn over engine |
| E | place carried part on a snap slot |
| Z | weld / unweld |

* Live mass = chassis + mounted + welded. Every attached/welded thing lowers acceleration.
* Parts are modular + cross-compatible between chassis (hybrids).
* Steering lock falls with speed, never below 10 % of full lock.
* Place: near a compatible slot, a snap indicator shows where the part belongs; E seats it.
* Weld: Z. Keeps loose cargo from sliding; welded items keep their offset; adds to live mass.

## 2. World generation (Environment)
* Endless terrain; dense forest default, grassy patches / rare biomes further out.
* Common: small rocks, blocky rocks, pines, grassy-biome flora (lavender, colourful flowers, wheat, herbs, trees).
* Uncommon: Deda trees, tall rocks, big rocks.
* Rare (far): exaggerated fallen log arches, mossy log arches, ramp rocks, rock packs.
* Terrain renders near player only; **rendered terrain is permanent**. Road + structures despawn far back.
* Unrendered terrain = blank/missing. Roads generate before terrain, continuously → endless.
* Road → bridge over water. Utility poles on the right of the road; stop if a bridge is ahead; resume after.
* "Trails stop water formation when they cross each other."
* Extremely large structures (massive rocks, log arches) spawn far ahead of rendered terrain.
* Road toward an extremely large rock → tunnel inside the rock; beyond a distance limit tunnels stop (detour).
* Buildings: timed spawn increment (**TBC**), nearly anywhere (roads, remote terrain, lakes).
* XYZ coordinate HUD bottom-right.

## 3. Buildings + loot (Buildings)
Buildings give items needed to progress (food, car parts, weapons, vehicles, fuel). Zombies spawn in/around.
Each building flattens terrain under it and lays a foundation: grass→leafy grass, rock→concrete, water→asphalt.

| Building | Tier / loot |
|---|---|
| Apartment Complex | highest density in game (>100) |
| School | 30–100 |
| Prison | 30–100, rare |
| Haunted House | special large landmark |
| Radio Station | two towers + elevated skybridge |
| Gas Station | primary fuel / oil / automotive hub |
| Concrete House | medium, two sections, 10–60, accessible attic hides loot |
| Stone House, Cabin | medium or smaller |
| Ruined Brick House, Ruined Stone House, Ruined Barn, Ruined Ship | ruined |
| Tower, Radio Mast | tall |
| Shacks, bus stops | a handful of items |

Some buildings hold vehicles that exist only at certain locations. Starter house is separate (§4).

## 4. Starter House (Starter House) — once per run, 673.1 m³
* **Bedroom**: bed, table, closet, cat painting, light switch, lightbulb, newspaper, banana, apple, CD, toy Fiat 126p, hidden digital speedometer under the bed.
* **Lounge/Connection**: brick chimney, 2 cardboard boxes, lightbulb, trash bag, **Spout**, brick sink (uncapped oil container; infinite slow water into containers placed accurately beneath). Hidden digital protractor/level above the lounge ceiling, reached by climbing the garage shelves.
* **Garage**: disassembled Fiat 126p, two double shelves, fence windows, thermometer fixed 30 °C, assembly blueprint on wall, scattered starter parts, sledgehammer (melee + breaks car windows). Exclusive **detachable RPM tachometer** (nowhere else, not in sandbox).
* **Basement** (stairwell): Fiat rear-left + rear-right doors, paint spray can (tints body).
* **Yard**: open awning, trash pile, outhouse, mailbox, ramp, covered well, bathtub, fish food on roof, back seat, attachable trailer (door + wheels), disassembled bicycle (chassis, rims, 2 tyres).

## 5. Fuel / fluids (Fuel, Mechanics)
* Gasoline (common; small/light engines; burns faster), Diesel (rarer; EngineD, V8, large engines), Electricity (Electric Engine only; Battery).
* Oil: not a fuel but essential for most engines; up to 5 L on standard engines. Water: radiator cooling. Coolant: prevents overheating. Radiators rated Low→High vs engine heat.
* Fluids live in containers/tanks, vehicles, car parts (radiators, engines).
* Containers: Jerry can `gascan` 8 L, Oil container `oilcan` 5 L, Barrel `bigcan` 30 L.
* Spout transfers liquids between containers without spilling.

## 6. Engine formulae (Mechanics)
Top speed on ground = **min** of
* Rev limiter: `speed = 0.0225 × maxRPM ÷ gearRatio × tyreRatio`
* Aero power limit: `speed ≈ 61 × (hp ÷ 15)^0.35`

(units: km/h assumed — Fiat 126p 23 hp → aero 61·(1.533)^0.35 ≈ 70.9 km/h; rev limit for 5500 rpm, gear 3.88, tyre 1 ≈ 31.9 → see Decisions for how gearRatio/tyreRatio are normalised.)

## 7. Weapons / ammo (Weapons, Ammunition)
| Weapon | Dmg bands (close/mid/far) | Capacity | Price | Rarity |
|---|---|---|---|---|
| Glock 17 (G17) | 90–100 / 40–55 / ~40 | 17 | 230 coins (alt 37) | unknown |
| Remington 870 | avg; kills almost anything in 1 shot | 5 shells internal | – | rare 8 % |
| Revolver | 100–160 / 70–80 / 50–60 | 6 | 310 | unknown |
| Rocket Launcher | single, kills instantly | 1 warhead | – | rare 5 % |
| Scorpion SMG | 60–80 / 30–40 / 26–28 | 30 | 550 | unknown |

| Ammo | Amount | Rarity |
|---|---|---|
| Remington 870 shells | 15 | uncommon 10 % |
| RPG warhead | 1 | uncommon 12 % |
| Glock 17 magazine | 17 | unknown |
| Revolver clip | 6 | unknown |
| Scorpion magazine | 30 | unknown |

## 8. Car rig facts (README + GLB JSON — verified)
* glTF 2.0, 3,843,140 B, 16 materials, 28 JPEG textures, ext `KHR_materials_clearcoat`. 3.02 × 1.53 × 1.14 m, ground origin, centred.
* Faces **+Z**, +Y up, car's **left is +X**. One skin `Fiat126P_Rig`: `root` → `body` (y=+0.5) → `steer_FL/FR` → `wheel_FL/FR`; `wheel_RL/RR` children of `body`.
* Wheel centre y = 0.2496 (global rest), radius 0.25, wheelbase 1.843, front track 0.87, rear track 0.93.
* Meshes: `Body` (14 primitives) + `Wheel_FL/FR/RL/RR` (separate skinned meshes).
* Light materials `Fiat_126P_Headlight_Glass`, `Fiat_126P_Turnsignal_Glass`, `Fiat_126P_Brake_Lights` have no emission; `Fiat_126P_Windows` blended.
* NOT included: collision, doors/hood as separate parts, LODs.

## 9. Conflicts between files and resolutions
See `Decisions.md` in the vault (`Forrest/Decisions.md`) for the authoritative list; summary:

1. Notes describe doors/panels as parts vs GLB single body shell → Blender-built hinge-pivot doors/hood as separate GLBs; until then doors are loose props (logged limitation).
2. Remington 5 shells internal vs 15-shell packs → pack = reserve (+15), reload tops up to 5.
3. Building spawn timing "TBC" → config-driven deterministic per-chunk chance + min spacing.
4. Prompt says "rear-door props" / notes say "rear left and rear right doors" → follow file; 2-door car, doors map to the left/right door slots.
5. Coolant mentioned in Mechanics but no container in Fuel → coolant is a radiator fluid, sold/found at Gas Station.
6. "Trails stop water formation when they cross" with a single road → no water carved in road corridor except at bridges.
7. Glock price "230 coins (37 coins)" → 230 stored, 37 as `alt_price`.
8. Sandbox mode mentioned, never specified → not built; tachometer only appears in the starter garage.
9. Multiplayer weld desync note → single-player, ignored.
10. Mechanics formula units unspecified → treated as km/h; gear/tyre ratio normalisation in Decisions.
11. Weapons table: the Remington row is shifted one column (`Weapon1` in Damage col) → read as notes "kills almost anything in one shot".
