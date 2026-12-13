# Code map
Updated end of Phase 4. See [[Forrest]], [[Next steps]], [[Decisions]].
Root `/home/raul/Downloads/fiat126p/ForrestGame/` (Godot 4.7 flatpak, Compatibility renderer)

## Autoload
- `autoload/Game.gd` — registers InputMap actions in code; `world_seed`.

## Scripts (`scripts/`)
| file | role |
|---|---|
| `Data.gd` | static tables (PARTS, CONTAINERS, PROPS, WEAPONS, AMMO), layers `L_*`, formulas (`rev_limit_kmh`, `aero_limit_kmh`, `top_speed_kmh`, `steer_factor`, `power_curve`), `item_def(id)`, `FUEL_RATE` |
| `Vehicle.gd` | RigidBody3D raycast car, slots/mount/weld/ghosts/mass+COM, fluids (`slot_fluid`, `set_slot_fluid`), battery, `start_issue/run_issue`, `_simulate_engine` (fuel/oil/heat/EV), paint, doors |
| `Part.gd` | loose carryable RigidBody3D; `use()` (food, paint can) |
| `PartVisual.gd` | primitive or authored GLB (`assets/parts/<id>.glb`) visual+collision; `build(id, hinged)` |
| `FluidPort.gd` | `of_part/of_vehicle`, `transfer()` — all fluid rules |
| `Player.gd` | FPS controller, interaction (F/E/Z/T/Y/Q/R, LMB drag/RMB push), tool belt, held door, seat |
| `ChaseCam.gd` | vehicle camera; `activate/deactivate` |
| `Hud.gd` | crosshair, prompts, toast, drive panel, coords (bottom-right), F1 help |
| `HingedDoor.gd` | pivot door + `DoorBody` (house) |
| `Interactable.gd` | generic aimed object (switch, mailbox, blueprint) |
| `Sink.gd` | tap that fills containers beneath it |
| `StarterHouse.gd` | the whole starter site (ground w/ pit, shell, basement, rooms, garage, yard, items, Fiat) |
| `Build.gd`, `Tex.gd` | box/wall/cyl helpers; procedural brick/planks/concrete/grass/cat textures |
| `WorldGen.gd` | **pure/thread-safe** world generator: noises, `height`, `road_x/y`, `feature(k)` (rock/arch/lake per 500 m), lakes, `generate_chunk` (mesh arrays + props), `road_samples`, `poles_in`, `chunk_hash` |
| `World.gd` | streamer: worker-thread chunk generation, terrain/props/colliders pooling, road slabs (decks, poles, wires), landmarks (tunnel rocks, arches), distance score, `preload_near`, `sync_mode` for tests |
| `MeshBuilder.gd`, `MeshKit.gd` | flat-shaded vertex-colour mesh builder; procedural pine/tree/deda/rocks/flora/arch meshes + collision shapes |
| `Main.gd` | boots the house (default) or `--arena`; debug CLI |
Tests: `tests/run_tests.gd` (320 checks; `smoke_world*.gd` = scratch debug scripts), `tests/inspect_glb.gd`, `tests/inspect_part.gd`.
Assets: `assets/fiat126p_game.glb`, `assets/parts/*.glb` (Blender), `assets_source/forrest_parts.blend` (+ `.gdignore`, `export/`).

## Run
- Game: `flatpak run --filesystem=home org.godotengine.Godot --path ForrestGame`
- Tests: `... --headless --path ForrestGame --fixed-fps 60 -s tests/run_tests.gd` (after `--import`)
- Screenshots: Xvfb :99 + `--rendering-driver opengl3 -- --demo=house --pos=x,y,z --yaw=deg --pitch=deg --shot=/home/raul/Downloads/fiat126p/shots/x.png --shot-at=3` (`--demo=drive|turn|parts|weld` = arena)
## Collision layers
1 world, 2 vehicle, 4 props, 8 structures, 16 player, 32 zombie.

## Phase 5 additions
| file | role |
|---|---|
| `BuildingData.gd` | `TYPES` (17), `LOOT_TABLES`, `SHOP`, `footprint`, `pick_type`, `roll_item` |
| `BuildingGen.gd` | `build(plan) -> {root, slots, zombie_spawns, specials, pumps, terminals}`; `_house` (walls with openings, stairs, floors, roofs), `_radio`, `_prison`, `_ship`, `_gas_station`, `_bus_stop`, `_mast` |
| `Loot.gd` | `make_part`, `roll_slot(plan,i)`, `coin_value` |
| `Pump.gd` | nozzle fills a container underneath from a finite reservoir |
| `Terminal.gd` | coin shop (Interactable) |
| `WorldGen.gd` | + `building_at_cell`, `plans_in_rect`, `roadside_at`, `site_array`, `in_sites` |
| `World.gd` | + `_build_building/_free_building/_spawn_special`, `loot_live/loot_taken/specials_done/pump_state/zombie_spawns` |
Debug: `--demo=gallery` (every building type 70 m apart along +X). Tests now 366 checks.

## Phase 6 additions
| file | role |
|---|---|
| `Arsenal.gd` | player's guns/reserve ammo, fire/reload/melee, view model, tracer (child of Player) |
| `Rocket.gd` | RPG warhead projectile + blast |
| `Zombie.gd` | zombie AI, run-over, death, coin drop |
| `Mats.gd` | shared PBR material library over `assets/textures` (ambientCG CC0) |
| `Player.gd` | + `arsenal`, `take_damage/die/respawn`, `spawn_point` |
| `Vehicle.gd` | + `hit_at`, `break_windows`, `windows_broken` |
| `Hud.gd` | + health, weapon/ammo line, damage flash, death text, hit marker |
Debug: `--demo=combat --equip=N --fire`. Tests: `run_tests.gd -- --only=6` runs just phase 6 (39 checks), `--only=5` phase 5.

## Visual overhaul + Phase 7 additions
| file | role |
|---|---|
| `DayNight.gd` + `shaders/sky.gdshader` | sun/moon DirectionalLight3D, procedural sky (stars, clouds), gradients for sky/fog/ambient, 24 min day (`day_length_s`), `--time=` `--day-speed=`, group `daynight`, `register_lamp()` |
| `Vehicle.gd` | + `toggle_headlights()` (H, battery-gated, 2 SpotLight3D + emission on a per-car copy of the Headlight/Brake materials), `trailer`, `hitch_point()` |
| `Player.gd` | + flashlight (L, SpotLight3D on the camera), `riding` (Bike), `mount_bike/dismount_bike`, trailer hitch / bike wheel fitting in `do_place` |
| `Trailer.gd` (extends Part) | tray on 2 raycast wheels, `hitch(vehicle)` PinJoint3D to the car's rear ball, `unhitch()` (F grabs it) |
| `Bike.gd` (extends Part) | frame + 4 wheel parts (`extra.front/rear` 0..2), 2 raycast wheels + upright spring + bicycle-model steering, rideable (Q) |
| `Part.gd` | `create()` returns Trailer/Bike for those ids, `_build_body()` + `on_grab()` hooks |
| `Save.gd`, `Credits.gd` | JSON save (F5/F9, `user://forrest_save.json`), credits overlay (F2) |
| `BuildingGen.gd` | one surface per material (wall/roof/floor/trim/door/brick/found/glass) over ambientCG PBR via `Mats`; window frames+glass, door frames+open leaves, porch slab, ridge cap, chimney (visual only) |
| `MeshBuilder.gd` | `build(mesh)` appends a surface |
| `Tex.gd` | brick/planks/concrete/grass now return ambientCG PBR (procedural fallback if missing) |
Tests: `test_daynight.gd` (37), `test_trailer_bike.gd` (33), `test_save.gd` (18). Debug args: `--lights`, `--bike`, `--time=`, `--day-speed=`.

## Zombie model (Dec 13, 2026)
| file | role |
|---|---|
| `assets_source/prep_zombie_tex.py` | writes `tex/ZombieSkin_512_*` (procedural) and `tex/ZombieCloth_512_*` (Fabric087 + grime/blood) |
| `assets_source/build_zombie.py` | Blender script: mesh, rig, weights, actions, saves `forrest_zombie.blend`, exports `assets/parts/zombie.glb` |
| `Zombie.gd` | + `_build_model()`, `anim` (AnimationPlayer), static model/material cache; box rig only as fallback |
Tests: run_tests "phase 6: zombie model" (11 checks) → 416 total.

## Car part models (Dec 13, 2026)
| file | role |
|---|---|
| `assets_source/build_parts.py` | Blender script: 18 part models, `fit()` to `PartVisual.extents`, exports `assets/parts/<id>.glb`, saves `forrest_car_parts.blend`; `blender -b -P build_parts.py [-- id id]` |
| `assets_source/prep_textures.py` | + Leather037, Fabric087, CorrugatedSteel007A at 512; `python3 prep_textures.py <Set>` packs only the named sets |
| `tests/test_part_models.gd` | 24 parts, 173 checks; per part: one mesh, ≤2 textured tinted materials, ≤7k tris, AABB == extents and centred, seat back and tacho face +Z; loose wheel sizes match their radius |
| `tests/test_car_stance.gd` | 13 checks: each Fiat wheel mesh axle lies on X (no baked steer or camber); assembled car settles level with front and rear springs at the same height; a full-throttle start lifts the nose under 3° and the front wheels droop under 5 cm |
| `assets_source/fix_fiat_wheels.py` | one-off GLB patch: straightens the Fiat wheel meshes about their hub bones (POSITION/NORMAL/TANGENT accessors only) |
| `assets_source/build_hands.py` | first-person gloved hands, sleeve and elbow ball (`assets/parts/fp_hand_r/l.glb`, `fp_sleeve.glb`, `fp_joint.glb`); placed per weapon by `Data` `view.hands`, arms solved by `Arsenal.solve_elbow` |
| `tests/perf_drive.gd` | measurement: times `World.pump` per frame on a fast drive and names the step behind each slow frame |
| `tests/shot_parts.gd` | screenshot helper for part GLBs (not a test) |
| `Data.gd` | `tyre_off` / `tyre_small` got a `size` |
