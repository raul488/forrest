# Decisions
See [[Forrest]]. Each entry: decision — why.

## Environment
- Godot via flatpak `org.godotengine.Godot` 4.7.2 (`flatpak run --filesystem=home org.godotengine.Godot ...`) — the ~/Downloads/Godot 4.8 binary needs GLIBC 2.34 and does not run. Target 4.7 APIs.
- Blender 5.2 flatpak + MifBlender add-on 1.5.4; **non-generative** mode (user choice) — no bl_gen_* AI assets, no model-licence issues.
- Screens: DISPLAY=:0.0 real, Xvfb available for screenshots.

## Spec conflicts (Step 0) and resolutions
1. **Doors/panels vs single-shell GLB** — notes describe separate door/panel parts; GLB `Body` is one skinned mesh with doors baked in. README wins: do not split it. Doors/hood = Blender-built hinge-pivot props (separate GLB) that mount on body-bone attachments; until built they are loose carryable props. Limitation logged, not faked.
2. **Remington 870 5 shells internal vs 15-shell packs** — pack = reserve (+15 shells); gun holds 5 and reload tops it up from reserve.
3. **Building spawn timing "TBC"** — config-driven (`Data.BUILDING_CFG`) deterministic per-chunk probability + minimum spacing; "timed increment" mapped to distance-based so revisits regenerate identically.
4. **Basement "rear left + rear right doors" vs prompt "rear-door props"** — file wins. The 126p is a 2-door car, so the two basement doors map to the left/right door slots.
5. **Coolant** — in Mechanics fluid list but no container in Fuel → coolant is a radiator fluid, stocked at the Gas Station.
6. **"Trails stop water formation when they cross"** — only one road exists → water is never carved inside the road corridor except where a bridge is intended.
7. **Glock "230 coins (37 coins)"** — price 230, `alt_price` 37 stored as data.
8. **Sandbox mode** — unspecified; not built. Starter tachometer is only placed in the garage.
9. **Multiplayer weld desync** — single player, ignored.
10. **Mechanics formula units** — unspecified; treated as km/h. gearRatio = per-gear game ratio, tyreRatio = tyre diameter / 0.5 m. Gear table in `Data` is calibrated so the stock Fiat is aero-limited (≈70.9 km/h) in top gear and rev-limited in lower gears.
11. **Weapons table** has a shifted Remington row → read as "kills almost anything in one shot".

## Phase 1–2 technical decisions
- **Custom raycast vehicle**, not VehicleBody3D: wheel slots can be empty, hybrids work. Sync to GLB rig verified by driving (tests + screenshots).
- **Model orientation**: `Model` node rot 180° Y, offset −0.74 m so ground = origin−0.74. Verified: FL hub at −X/−Z, car drives toward −Z, wheel spins +X rotation when rolling forward, steer +yaw = left.
- **Spring** rate fixed at DESIGN_MASS (600 kg) → exactly rest height at 600 kg; extra welded mass visibly sags (5 crates = −5 cm).
- **Wheel droop** done by moving steer/wheel bones relative to body (rigid body already pitches/rolls), so no inverse-offset trick needed yet.
- **Drag** coefficient derived so full power balances at the aero-limit formula speed → top speed emerges from physics AND is hard-capped by `min(rev, aero)`. Auto gearbox upshifts at 88 % rpm.
- **Arcade anti-roll**: lateral tyre force applied at COM height (contact-height lever rolled the car at μ=1.1).
- **Damping**: `linear_damp_mode = REPLACE` (project default 0.1 was COMBINEd and capped speed at 44 km/h).
- **Mass**: chassis 400 + parts; stock Fiat = 598 kg. Welded cargo shifts COM (mass-weighted).
- **Weld** = reparent Part's visual+collision nodes under a holder Node3D on the vehicle (offset kept); `unweld` re-spawns a Part with car velocity.
- **Input conflict (LMB)**: empty hand → LMB always drags loose object; weapon equipped → tap (<0.2 s) attacks, hold drags if a loose object is under the crosshair; with no object under it attacks immediately. Shown on F1 help.
- Extra keys not in spec: **Q** enter/exit vehicle, **Shift** sprint, **F1** help, **F3** debug.
- Chassis items (doors, hood) exist as slot kinds but have no mesh yet → Phase 3 Blender work.

## Phase 3 decisions (starter house, fluids, engine, Blender parts)
- **Starter house** built from primitives in `scripts/StarterHouse.gd` (14×12 m, 4.4 m tall; spec's 673.1 m³ not matched exactly). Basement under the lounge (stairwell hole + ramp collision with visual treads). Crawl space above the lounge/bedroom ceiling (floor y 2.4) holds the protractor; reached by a **staggered climb shelf** (boards 0.6 m apart, top board level with the hatch) — jump height 1.08 m. Second "double shelf" stores parts.
- Bathtub + fish food sit on the **awning roof** (reachable via the yard ramp) — spec says "on the roof"; interpreted as the awning roof since the house roof is 4.4 m up.
- **Garage door swings into the garage**; opening it into the lounge swept across the stairwell and blocked the stairs (found by the walk-down-stairs test).
- **Fluids**: `FluidPort` abstracts loose containers/parts and mounted vehicle components; one `transfer()` enforces cap, one-fluid-per-container, accepted types. Tank accepts gasoline/diesel only; no mixing; engine oil only; radiator water/coolant. Spout lives on the player's **tool belt** (F on it); **T pour / Y draw** (keys added, not in spec).
- **Engine start rules** (HUD explains the first failing one): parts (engine, gearbox, 4 wheels, battery) → battery ≥1 → fuel type match (wrong fuel text) → fuel >0 → oil ≥20 % of cap → radiator ≥30 % full (not for Electric) → temp ≤115 °C. Electric needs only battery charge.
- **Consumption**: 0.00012 L/s per hp at full load (+10 % idle); battery drain for EV 0.004 units/s/hp. Oil 0.0004 L/s. Heat: `T_eq = 30 + 70·heat·load / (rating·(1+v/60))`, rating scaled by fill and ×1.3 with coolant → V8 + Low radiator overheats, + High copes (tested).
- **Sink**: 0.2 L/s into any container/tank/radiator part whose centre is within 13 cm of the tap axis and below it; oil can sits off-axis in the basin.
- **Doors**: `HingedDoor` pivot node; F holds (not removes), wheel swings, F lets go; mounted car doors: F holds, **Shift+F removes** (my addition). Car door hinge at front edge, leaf extends rearwards, left door swings −X.
- **Paint can**: LMB while carrying sprays the nearest vehicle: replaces the baked red albedo with a flat colour (keeps normal/roughness/clearcoat), 7-colour cycle.
- **Blender assets** (non-generative, own work, no third-party licence): `assets_source/forrest_parts.blend` → `assets/parts/*.glb` via `bl_export_scene profile=godot` (MifBlender may only write under the .blend folder, so exports go to `assets_source/export/` then copied). 
  | asset | tris | materials |
  |---|---|---|
  | gascan | 48 | Red, Dark |
  | oilcan | 68 | Yellow, Dark |
  | bigcan (barrel) | 380 | Blue, Steel |
  | spout | 108 | Steel, Dark |
  | sledgehammer | 52 | Wood, Steel |
  | door_fiat (origin = hinge edge, leaf toward Godot +Z) | 60 | CarRed, Glass |
  | hood_fiat | 24 | CarRed |
  | eng_fiat650 | 232 | Steel, Dark |
  | seat_front | 48 | Fabric, Dark |
  Axes verified in Godot with lopsided shapes: Blender (x,y,z) → Godot (x, z, −y). Door AABB z∈[0,1] confirms hinge at origin, leaf to +Z.
- **Door limitation (logged, not faked)**: the GLB body has its doors baked in, so a mounted door is an *extra* red panel proud of the shell by ~6 cm; the baked door stays underneath.

## Phase 4 decisions (infinite world)
- **Generator is pure** (`WorldGen`, static, no scene access) so it can run on worker threads and in headless tests. Terrain height is one global function (not per-chunk noise) → no seams; "seeded by hash(seed,cx,cz)" is used for the *random* parts (props, rare structures, features).
- **Travel direction +Z**: the garage opens to +Z, so the road/forward is +Z and "right-hand side" (poles) = −X.
- **One road feature per 500 m cell** (rock / log arch / bridge-lake / nothing) – they can never overlap; arches only |z|>1500; tunnels only |z|<2500 (`TUNNEL_LIMIT`, my choice – the spec says "a distance limit").
- **Bridges are generated, not planned**: lakes (road-hosted ellipses + free ones ≥110 m from the road) carve the terrain; road height is clamped ≥ water+1.6; wherever the ribbon floats >0.3 m above terrain it becomes deck. "Trails stop water formation when they cross" – there is only one road, so nothing to do; logged as non-applicable.
- **Terrain collider = trimesh** (needed for the basement hole); visual mesh is permanent, collider/props/tree-colliders pooled with +1 chunk hysteresis. Cap 2200 chunks.
- **Deda trees**: spec only names them; built as a tall pale trunk with a flat teal umbrella canopy (assumption).
- **Rare biomes**: "rocky highland" (≥800 m, common ≥4 km); meadows grow more common with distance.
- **Flat-ground debug**: `Main --flat` builds the house on the old infinite flat plane (used by older screenshots/tests).
- **Autoload visibility**: scripts that must work under `-s` test runs can't reference the `Game` autoload (compile error) → `World.world_seed` is injected by Main.
- All world geometry is procedural (MeshBuilder/MeshKit), no Blender assets in this phase (props are <200 tris each; Blender art for trees would add little). Recorded because the vault rules say assets go through MifBlender: nothing here is an "asset file".

## Phase 5 decisions (buildings, loot, gas station)
- **“Buildings on roads”** = roadside (beside the single road at road height) for bus stops and gas stations; everything else is off-road. No building ever blocks the only road (deviation from a literal reading, logged).
- **Timed spawn increment** (“TBC” in the spec) = distance-scaled probability 0.34→0.62 per 200 m cell, so revisits are deterministic.
- **Terrain baseline +6 m** so only ~5 % of plans land in water (they get an asphalt island instead of 37 %).
- **Loot** per building is deterministic, ranges from the spec; armory shares exactly 8/5/10/12 %. Remington/RPG “ammo” clarifications: shell pack = reserve (+15), RPG warhead = single round.
- **Coins and shop**: coins are loot items worth 10+; the gas station Terminal sells parts/ammo/weapons (Glock 230, alt 37 stored as data).
- **Coolant**: sold at the gas station and found as `coolcan` (5 L); radiator accepts water or coolant.
- **Pumps are finite**; a pump never mixes fluids (a container with another fluid is untouched).
- **Special vehicles spawn once** (`specials_done`): derelict Fiat in the ruined barn, electric Fiat in the gas-station bay. Openings sized for a Fiat (barn gap 2.8–4.2 m, bay 3.6 m) – shape-cast tested.
- Open doorways/windows everywhere (no door props on buildings); stairs are 33° ramps with floor holes.
- Buildings are one vertex-colour mesh + one StaticBody with box shapes each (heaviest: apartment, 661 shapes) – no Blender assets in this phase.

## Phase 6 decisions (weapons, zombies)
- Weapons are *equipped* (backpack list), not carried, so the empty-hand drag still works; `F` on a weapon equips it, `G` drops.
- Bands (m) are my choice (the spec gives three damage numbers per weapon but no distances), see [[Weapons and zombies]].
- Remington shells: pack = reserve +15, magazine 5; found guns come with 30–100 % of a magazine (RPG with its warhead).
- Zombies: single type, 100 hp; kills are remembered per building; frozen beyond 95 m; no regeneration for the player, only food heals.
- Death: carried items and weapons drop, respawn at the starter house after 4 s (distance score keeps the maximum path length).
- No audio existed until the Dec 13 playtest (no sound design in the spec); see the playtest section below.
- User asked (mid-phase 6) for: Blender-authored weapon models, real textures everywhere (ambientCG CC0 1K PBR sets in `assets/textures`, credited in README), a better lighting setup with a day/night cycle and no low-poly/simple assets. This overrides the earlier "<2k tris" prop guideline for weapons (several thousand tris) and drives a visual-overhaul pass before Phase 7.

## Visual overhaul + Phase 7 decisions
- **Day/night**: 24 real minutes per day, starts 09:00. Sun/moon are directional lights; ambient sky contribution kept low (0.3) because indoors and in shade the zenith blue otherwise tints every upward-facing surface; the interiors get warm omni lamps instead (lounge/garage/basement always on, bedroom switch).
- **Headlights** need a charged battery; brake lights glow dim with the headlights and bright when braking; each car duplicates the shared GLB light materials so only it glows. Flashlight is a camera-mounted SpotLight3D.
- **Trailer** = Part subclass on raycast wheels with a PinJoint3D at the car's rear ball (hitch height 0.34 m, 1.62 m behind the car origin); collisions between car and trailer are excepted so a jack-knife cannot jam. Hitch state is not saved (a saved trailer comes back unhitched).
- **Bicycle** = Part subclass; wheels are assembled rim then tyre per slot, a complete bike stands on its own (upright spring toward the ground normal) and is ridden with W/S/A/D, Shift sprint. Rider counts 75 kg of mass.
- **Buildings**: windows/doors stay open holes (collision unchanged, still walk-through); frames, glass panes and open door leaves are visual only, and detail code never draws from `rng` so layouts stay identical.
- **Textures**: ambientCG CC0 1K PBR sets (`assets/textures/<Id>_{color,normal,rough,metal}.jpg`), triplanar through `Mats.pbr`; dielectrics get `metallic_specular = 0.2` (no probes → sky reflections made floors glossy blue).
- Tris deviation: the earlier "<2k tris per prop" rule was replaced by the user's request for detailed, non-low-poly, textured assets (weapons several thousand tris, trees thousands per LOD0).
- **Zombie model** (Dec 13, 2026): `assets_source/build_zombie.py` builds it in Blender by script (plain `bpy`, run `blender -b -P build_zombie.py`, no MifBlender needed), 1.87 k tris, 17 bones (hips/spine/chest/neck/head, upperarm/forearm/hand, thigh/shin/foot ×2), 2 materials: cloth = ambientCG Fabric087 (CC0) grimed + blood, skin = procedural (`prep_zombie_tex.py`, own work); a vertex colour paints shirt/trousers/eyes/mouth. No ears and no hair patch on the scalp (user request, Dec 13); 1.8 k tris. Weights are computed in the script (distance to the bones of each body piece's own chain, best two) instead of bone heat, so arms never pull the torso. Actions: idle 2 s loop, walk 1.2 s loop (left leg drags; `speed_scale = speed / 1.1`), attack 0.8 s, die 1.33 s (knees buckle, falls on its back, holds). Per zombie: one of 8 clothing tints × 3 skin tones, materials shared per look. The box body stays as a fallback when the GLB is missing.
- **Car part models** (Dec 13, 2026): `assets_source/build_parts.py` also rebuilds the six oldest low-poly props (Fiat 650 engine, front seat, jerry can, oil bottle, barrel, spout) in the same style, and replaces the last 18 primitive boxes (diesel, V8 and electric engines; Fiat 4-speed, 5-speed and EV gearboxes; low/med/high radiators; car battery and heavy pack; Fiat, off-road and small wheels; back seat; 25 L tank; tachometer; coolant jug). It imports the `build_weapons` helpers and overrides their paths, then `fit()` scales every model to exactly `PartVisual.extents(id)` and centres it, so collision shapes, slot ghosts and mounting positions did not move. Cast and painted surfaces use the non-metal Plastic010 set (metal sets looked black without reflection probes); only exhaust, chrome, bolts and pulleys are metal. New CC0 sets: Leather037, Fabric087, CorrugatedSteel007A (radiator cores). Loose `tyre_off` and `tyre_small` got a Data `size` matching their radius (0.6 m and 0.42 m) instead of the generic 0.5 m wheel box.
- **Fiat wheels and stance** (Dec 13, 2026, user report that the wheels sat at an angle): the source GLB had both front wheel meshes baked about 20° steered around their kingpins (and every wheel ~0.5° cambered), so they looked toed in while driving straight and wobbled as they spun about X. `assets_source/fix_fiat_wheels.py` rotates each wheel's vertices, normals and tangents about its hub bone until the axle lies on X, editing only those accessors in the GLB. The car also rode 2.4° nose-high because one spring rate served a rear-heavy car (COM 0.15 m behind centre); `Vehicle` now gives each axle a rate from its static share of `DESIGN_MASS` (front 39 %, rear 61 %), so the stock car sits level. On a standing start at full throttle the nose still lifted 7° and the front wheels hung about 14 cm out of their arches, because the drive force pushed at the tyre contact patch, far below the centre of mass, on soft springs. The longitudinal tyre force now acts 70 % of the way up to centre-of-mass height (`ANTI_PITCH`, the usual anti-squat / anti-dive suspension geometry), so the nose lifts about 2° and settles under 1°. `tests/test_car_stance.gd` checks all three (13 checks). `--demo=still` parks the assembled car for screenshots.
- **First-person hands** (Dec 13, 2026, user report that the sledgehammer was held wrong and the guns floated): the view model had no hands, and the hammer stood upright off to the right. `assets_source/build_hands.py` builds a gloved right fist, its mirror and a jacket sleeve (`assets/parts/fp_hand_r.glb`, `fp_hand_l.glb`, `fp_sleeve.glb`). Each `Data` weapon `view` entry lists its `hands`: grip position in the weapon's space, the grip `axis` (thumb end), an optional `roll` and an `elbow` in camera space. `Arsenal.hand_basis` turns the wrist towards the elbow so the back of each hand faces out, and `_update_sleeves` stretches a sleeve from each wrist to its elbow below the screen every frame, so the arms follow recoil, reloads and the melee swing. Pistols are one-handed; the shotgun, SMG and RPG get a support hand on the forend; the sledgehammer is held two-handed and carried diagonally with the head up, and its handle runs back to the right hand at the bottom right.
- **First-person arms** (Dec 13, 2026, user: arms too slim, no bendable joints, hammer pointed the wrong way): each arm is now a forearm and an upper arm (the sleeve mesh, the upper one scaled 1.22 across) with a fabric ball at the elbow (`fp_joint.glb`). `Arsenal.solve_elbow` is a two-bone solve from a fixed shoulder (camera space, `SHOULDER`) to the glove's wrist, bending towards `POLE` (out and a little down); segment lengths 0.40 and 0.36 m are longer than life, as view models usually are, so the support hand reaches a long gun's forend. The view model moved out to 0.58 m so the elbows come up to the screen edge. The sledgehammer now points forward and up from the right with its striking face forward (rot 35, 4, 60), and the swing also drives the hands down and forward.

## Playtest fixes (Dec 13, 2026)
- **Jerry can vanished**: dragging (LMB) while looking down pushed it through the garage slab. `Player.clear_spot` now casts a ray from the eyes, stops the part short by its own half size and backs off while its shape still overlaps; carrying, dragging and dropping weapons all use it. A shape sweep alone was not enough because it ignores whatever it already touches. `Main._rescue_fallen` puts any loose part that ends up under the ground back on top (the basement is left alone).
- **Real Fiat panels**: `assets_source/strip_fiat_panels.py` collapses the door and front-lid triangles of `fiat126p_game.glb` (classified by `fiat_panels.py`: whole mesh islands inside each panel's box), so the bare car shows its openings. `build_fiat_panels.py` (Blender) exports those same panels as `parts/door_fiat.glb` and `hood_fiat.glb`, posed relative to their hinge, so a mounted panel fits flush. The hood is a `HingedDoor` with `axis = "x"` (60°); the right door is the left one mirrored. Painting tints mounted panels.
- **Floor**: the model had no floor at all. `build_fiat_panels.py` also writes `fiat_underbody.glb` (296 tris): cabin floor with tunnel, front-trunk floor, firewall, nose and tail pans, engine-bay floor, four wheel wells. Radiator, battery and tank slots moved up a little to sit on it.
- **Crawl space**: the partition opening was 1.4 m high for a 1.75 m player; it now runs from the crawl-space floor to the roof, 1.8 m wide.
- **Sound**: `make_sounds.py` synthesises 46 WAVs (22 kHz mono). `Sfx` autoload with fixed pools (14 positional, 6 flat) so cost never grows with zombie count; game code calls the static `Snd` helper because `-s` test scripts cannot see autoload names. Engine: one 1 s loop at 1500 rpm (25 firing pulses, the twin fires once per turn), `pitch_scale = rpm / 1500`. Loose parts thud from the change in their velocity while touching something.

