# Forrest — Godot 4 survival/vehicle-building game: build plan

## Context
The user wants a complete, playable Godot 4 game ("Forrest") built from their spec notes in `Forrest/*`, using the rigged Fiat 126p GLB in `game_ready/`. The project goes in a new folder, `/home/raul/Downloads/fiat126p/ForrestGame/`, and source files are never touched. The work runs in 7 verified phases. Obsidian notes in `/home/raul/Desktop/Dumbass Vault/Forrest/` act as long-term memory and get updated at the end of every phase. **After this plan is approved: stop and wait for the instruction to start Phase 0/1.**

## Environment facts (verified, read-only)
- **Godot:** `~/Downloads/Godot/Godot_v4.8-stable_linux.x86_64` does **not run** (it needs GLIBC 2.34). Use the flatpak instead: `flatpak run org.godotengine.Godot` (4.7.2 stable). Headless checks use `flatpak run --filesystem=home org.godotengine.Godot --headless --path ForrestGame --import` and `--quit-after N`. Target **4.7 APIs**, so no 4.8-only features. Log this in Gotchas.
- **Blender:** 5.2 LTS flatpak. The MifBlender add-on 1.5.4 answers `bl_status`. The current file is unsaved, so the first Blender step is to save it to `assets_source/`. Mode is **non-generative** (the user chose it): record it with `mif_project_mode`.
- **Vault:** reachable, with existing sibling projects (e.g. `General Lee Game/`, which has the same note pattern: Code map, Decisions, Gotchas…).
- **All 9 spec files + README are present and readable**, so there's no STOP condition.

## GLB facts (from the parsed JSON header; these override the prompt's summary)
- 3,843,140 bytes. 16 materials, 28 JPEG images, extension `KHR_materials_clearcoat`. 5 meshes: `Body` has 14 primitives (~34.5k tris). `Wheel_FL/FR/RL/RR` are **separate skinned meshes** of ~1.44k tris each, which matters for the next point.
- Nodes: `Fiat126P_Rig` → `root` → `body` (t=0,0.5,0) → `steer_FL` (±0.4349, −0.2504, +0.980) → `wheel_FL`; `wheel_RL/RR` (±0.4650, −0.2504, −0.8633). The wheel centres sit at y≈0.25 above the ground. Front is +Z and left is +X.
- **Wheels can be hidden per mesh** (they are separate MeshInstance3Ds), so the disassembled state hides `Wheel_*` instances and spawns loose wheel props built from the same mesh resources. No splitting of the body.
- Rig quirk: the wheel bones are **children of `body`**, so suspension that moves `body` would also lift the wheels. Fix: suspension offsets are applied to `body`, and the inverse offset is applied to the wheel/steer bones so the wheels stay planted. Log this in Gotchas and Decisions.

## Conflicts to log (SPEC_NOTES.md + Decisions.md)
1. Separate door/panel parts in the notes vs a GLB that is one body shell. Resolution: build hinge-pivot door meshes (FL/FR/RL/RR) and a hood in Blender, as separate GLBs mounted on body-bone attachments. Doors stay as loose props until they're mounted.
2. Remington: 5-shell internal magazine vs 15-shell packs. A pack is ammo *reserve* (+15) and reloading fills 5 from the reserve.
3. Building timing is "TBC". Use a config-driven per-chunk spawn chance plus a minimum spacing, deterministic from the chunk seed. The "timed increment" becomes distance-based so revisits stay deterministic.
4. Prompt says "rear-door props in the basement" while the notes say "rear left and rear right doors" (the 126p is a 2-door car). Follow the file: two doors, which mount to the FL/FR hinge slots. Note the oddity.
5. Notes mention coolant, but the README/Fuel files have no coolant container. Coolant becomes a fluid type in the radiator and is found at the Gas Station.
6. Notes mention "Trails stop water formation when they cross" while there's only one road. Implement it as "no water carved within the road corridor except at bridges".
7. Glock price "230 coins (37 coins)". Store 230 and keep 37 as `alt_price` data.
8. Sandbox mode is mentioned (tachometer exclusivity) but isn't specified. Not built; the tachometer simply isn't added to any loot table.
9. Multiplayer weld desync note: out of scope (single-player).

## Project layout (`ForrestGame/`)
```
project.godot            Compatibility renderer, autoloads below, input map
autoload/  Game.gd (seed, state, signals) · Data.gd (parts/engines/weapons/loot/buildings tables as Dictionaries) · Save.gd
scenes/    Main.tscn · player/Player.tscn · vehicle/Fiat126p.tscn · world/Chunk.tscn · house/StarterHouse.tscn
           buildings/*.tscn (built by code from a layout dict: walls/floors as CSG-free MeshInstance+StaticBody boxes)
           props/Part.tscn (RigidBody3D + PartData) · weapons/* · zombie/Zombie.tscn · ui/HUD.tscn, Help, Credits
scripts/   vehicle/Vehicle.gd (custom raycast car), MountSlot.gd, Weld.gd, Fluids.gd · player/Interact.gd
           world/ChunkManager.gd, TerrainGen.gd, RoadGen.gd, BuildingGen.gd · zombie/Zombie.gd · weapons/Weapon.gd
assets/    fiat126p_game.glb (copied) + Blender GLBs · assets_source/*.blend
tests/     run_tests.gd (headless SceneTree script: asserts on formulas, determinism, mass, fluids)
SPEC_NOTES.md · README.md (controls, assembly guide, limitations, CC-BY credit)
```

## Key technical decisions
- **Vehicle:** a custom `RigidBody3D` with 4 raycast wheels (spring/damper, lateral grip, drive force), not `VehicleBody3D`, so wheel slots can be empty or mounted dynamically and hybrids work. Each frame it drives the GLB `Skeleton3D` via `set_bone_pose_rotation`: steer = yaw about Y on `steer_F*`, spin = rotation about X on `wheel_*`, and the body bone gets pitch/roll from acceleration and suspension. A model-root node rotated 180° on Y makes +Z become Godot −Z. **Verify this in Phase 1** by driving forward and checking spin direction, steer direction, and that left is left.
- **Collision:** a BoxShape3D of 1.53×1.14×3.02 at y=0.57 (plus 0.25 ground clearance handled by the rays).
- **Formulas (in Data/Vehicle, unit-tested):**
  `v_rev = 0.0225 * maxRPM / gearRatio * tyreRatio`, `v_aero = 61 * pow(hp/15, 0.35)`, `v_top = min(v_rev, v_aero)` (km/h). The engine force is capped so speed asymptotes to v_top. Acceleration = force / live_mass. Steering lock = `full_lock * max(0.1, 1 - speed/v_top)`.
- **Live mass** = chassis + Σ mounted parts + Σ welded bodies (+ fluid mass at 0.75–1.0 kg/L). It updates `RigidBody3D.mass` and the centre of mass on every change.
- **Weld (Z):** reparent the RigidBody's mesh/collision into the vehicle body, keeping the global transform (so the offset is preserved), and add its mass. Unwelding re-spawns the rigid body at the same transform with the vehicle's velocity.
- **Mount (E):** `MountSlot` Area3D nodes have a `type` (engine/radiator/battery/gearbox/wheel_FL…/seat/door_L…/tank/tacho). A ghost mesh shows at the slot, green if compatible and red if not. On mount, the rigid body is freed and its PartData is attached. Wheel slots toggle the rig's `Wheel_*` visibility.
- **Engines are data:** `{fuel, hp, maxRPM, oil_cap, heat, mass}` for Fiat 650 (gas), EngineD (diesel), V8 (diesel), Electric (battery). Gearboxes have ratio lists and tyres have a ratio, so swaps change both top-speed limits. Start checks: correct fuel > 0, oil > 0 (except electric), battery charge, radiator + water for heat. Any failure shows its reason on the HUD.
- **Fluids:** a `FluidContainer` component `{type, amount, cap}`. The Jerry can is 8, oil 5, barrel 30; tanks, engines and radiators are containers too. The Spout transfers from the held container into the target container under the crosshair (or a mounted slot) at a rate. The sink fills a container whose AABB is under the tap within a tolerance, at 0.1 L/s.
- **Input conflict:** a short LMB click (<0.2 s, no drag movement) attacks if a weapon is equipped. Holding LMB on a physics object starts a drag. An empty hand always grabs. This goes on the Help screen (F1).
- **World:** 64 m chunks. FastNoiseLite seeded by `hash(seed, cx, cz)`. Terrain is an ArrayMesh with a HeightMap collision. The road is a deterministic 1D noise polyline along +Z (x offset = noise(z)), generated ahead of terrain. Water happens where height < sea level, and road segments over water become bridges with no poles. Poles go every 40 m on the right-hand side. Huge rocks spawn 2–3 chunks beyond render distance. Within 3 km of origin a rock on the road gets a tunnel (two half-rock meshes + gap); beyond that the road is diverted around it. Terrain meshes **persist** after rendering, but colliders/props/road/buildings are freed beyond 2–3 chunks and regenerate identically. Biome weight increases with distance from origin. MultiMesh is used for trees and flora.
- **Buildings:** the table in `Data.gd` holds `{footprint, loot_min, loot_max, rarity, zombie_count, special}`. Each is generated as a box-room layout (procedural walls/floors/stairs). The foundation is chosen by the underlying material (grass→leafy grass, rock→concrete, water→asphalt) and the terrain heights under the footprint are flattened (applied to the chunk heightmap before meshing). Loot rolls come from the chunk seed. The Gas Station is a fuel/oil/coolant hub with a coin terminal shop.
- **Zombies:** CharacterBody3D with steering wander/seek/melee. They're active only near the player and spawned with buildings.
- **Weapons:** hitscan with damage by range band (close/mid/far from the tables). Magazines and packs come from the Ammunition table. Drop chance uses the given rarities. The sledgehammer is melee and breaks car window material (swaps the window material to transparent-cracked and flags a broken state).
- **Lights:** duplicate the Headlight/Brake/Turnsignal materials at runtime and set their emission from vehicle state.
- **Save/load (Phase 7):** seed + player/vehicle transforms + part states + container levels + welded list + visited buildings looted flags, written to JSON in `user://`.

## Blender assets (MifBlender, non-generative; Phase 3 + 6)
Workflow: save the `.blend` before and after, model with typed tools, and read back every result. Each asset gets its pivot at its functional point, applied transforms, metres, under 2k tris, and at most 2 materials. Export glTF from `assets_source/forrest_parts.blend` and `forrest_weapons.blend` to `assets/*.glb`, then verify orientation in Godot (and fix it in the export settings). Assets: doors L/R + hood (hinge pivots measured against the GLB body extents), Fiat 650 engine, radiator, battery, front seat, back seat, jerry can, oil can, barrel, spout, sledgehammer, then Glock/revolver/Remington/Scorpion/RPG. Each asset is logged in Decisions with tris, materials and licence (own work). Fallback: Godot primitives, noted in Gotchas.

## Phases (each ends with: headless import with zero errors, `tests/run_tests.gd` passing, a short manual drive/play check, and a vault notes update)
0. Copy the GLB, create the project skeleton, write SPEC_NOTES.md, create the vault `Forrest/` notes (index + 6 core + 6 topic notes).
1. Import the GLB and verify axes and bones in a headless script (print bone names and rest transforms). Raycast car on a flat plane drives with synced steer/spin/suspension. Chase camera. Test the formulas.
2. First-person player: pick up (F), LMB drag, RMB push, mount ghost + E, Z weld/unweld, live mass shown on a debug HUD. Assert in tests that acceleration drops with mass.
3. Starter house (all rooms and items per the file, including the hidden speedometer, protractor above the ceiling, sink water, thermometer 30 °C, blueprint, basement doors, paint can that tints the body), disassembled Fiat, fluids, Spout, engine start (R), driving HUD (tachometer only if fitted), Blender parts.
4. Infinite chunks, road, bridges, poles, tunnels/detours, biomes, coordinates HUD bottom-right, pooling. Determinism test: generate chunk (3,−7) twice and compare hashes.
5. Buildings (the full list incl. shacks/bus stops), foundations + flattening, loot, Gas Station + terminal shop.
6. Weapons, ammo, zombies, sledgehammer + window breaking, player health/death/respawn at the starter house.
7. Engine swaps (EngineD/V8/Electric), hybrid cross-chassis parts, trailer (hitch joint) + bicycle assembly, save/load, credits screen, README final pass, performance pass.

## Verification
- Headless: `flatpak run --filesystem=home org.godotengine.Godot --headless --path ForrestGame --import`, then `... -s tests/run_tests.gd`. This covers formulas (min of the two limits, 10% steer floor), mass→accel, fluid transfer/caps, wrong-fuel refusal, chunk determinism, and loot counts within building ranges.
- Runtime: launch windowed via flatpak. Drive to confirm the rig syncs (I can't see the screen, so I'll add a debug overlay printing bone angles plus a screenshot capture via `get_viewport().get_texture().get_image().save_png()` to read back). An FPS/body count overlay feeds Performance.md.
- Acceptance walk-through (from the prompt) at the end of Phase 7. Any unmet item gets reported explicitly.
