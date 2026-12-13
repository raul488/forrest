# Buildings and loot
See [[World generation]], [[Weapons and zombies]] (zombie spawns), [[Fluids and engines]] (pumps). Code: `BuildingData.gd` (tables), `BuildingGen.gd` (geometry), `Loot.gd`, `Pump.gd`, `Terminal.gd`; planning in `WorldGen` (pure).

## Types (17, `BuildingData.TYPES`)
shack, cabin, stone_house, concrete_house (attic, 10–60), ruined_brick_house, ruined_stone_house, ruined_barn (derelict Fiat inside), ruined_ship, tower (4 floors), radio_mast, radio_station (two towers + skybridge at floor 2), school (30–100), prison (30–100), apartment_complex (5 floors, >100), haunted_house (turret), gas_station (roadside), bus_stop (roadside).
## Planning
- 200 m grid, spawn probability rises with distance (0.34→0.62) = the “timed spawn increment”; rare types gated by `min_dist`. Footprints never overlap and never sit on the road corridor.
- Roadside plans (bus stop, gas station) per 500 m cell sit beside the road at road height; a gas station is guaranteed at `roadside_at(0)` (z=190, west side).
- Foundation by terrain: grass → leafy_grass, highland → concrete, water → asphalt island (`sy = WATER+0.35`). Terrain is flattened to `sy` with a blend skirt (`sites` array applied last in `height_core`); props skip `in_sites`.
## Loot
- Slots are deterministic per plan (`rng(seed,i,31)`); `Loot.roll_slot` builds the Part (fluid levels, charge, coin value).
- Tables: domestic, industrial, gas, armory. Armory = Remington 8 %, RPG 5 %, shells 10 %, RPG ammo 12 % (tested over 40 000 rolls).
- `World.loot_live` / `loot_taken`: untouched loot despawns with the building and respawns identically; moved/taken loot stays gone.
## Gas station
- 5 pump islands × 2 dispensers (gasoline ×4, diesel ×2, coolant ×2, oil ×2), finite reservoirs (`pump_state`), a coin Terminal (wheel picks item, F buys), electric Fiat parked in the garage bay (spawned once, `specials_done`).
- Coins are a loot item (`coin`, value 10+); the shop sells parts, ammo, weapons (`BuildingData.SHOP`). Coolant is a fluid sold/found in `coolcan`.
## Tests (phase 5, 46 checks)
plans, spacing, road clearance, distance gating, foundations, flatten, loot ranges/shares, slot counts, attic, skybridge, pump fill/no-mix, shop, world build/free/respawn, car passes through barn/bay openings.
