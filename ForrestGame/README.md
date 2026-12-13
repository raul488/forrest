# Forrest

An endless procedural Polish forest, pure survival, with a disassembled **Fiat 126p** in the garage of your starter house.
Distance travelled is the score. Built with **Godot 4.7+** (tested with 4.8; Compatibility renderer, GDScript only), metres everywhere.

## Run
```
godot --path ForrestGame                 # or open the folder in the Godot editor and press F5
```
### Run with Flatpak (Godot from Flathub)
Godot 4.7 or newer is needed (older versions load the game, but you can't move). Tested with 4.7.2 from Flathub.
```
flatpak install flathub org.godotengine.Godot                          # once
flatpak run org.godotengine.Godot --version                            # must say 4.7 or newer
flatpak run org.godotengine.Godot --path ~/forrest/ForrestGame         # play
flatpak run org.godotengine.Godot -e --path ~/forrest/ForrestGame      # open the editor instead
```
Use the path of the `ForrestGame` folder inside your clone (the one holding `project.godot`).
- **Repo outside your home folder:** let the sandbox see it, then run again:
  `flatpak override --user --filesystem=/path/to/forrest org.godotengine.Godot`
- **Slow, and the log says `llvmpipe`:** Godot is rendering in software. Run `flatpak update` so the GL runtimes match your system. On NVIDIA, also install the GL runtime matching your driver version (`cat /proc/driver/nvidia/version`), for example `flatpak install flathub org.freedesktop.Platform.GL.nvidia-550-54-14` for driver 550.54.14.
- **Updating the game:** `git pull` in the clone, then start it again as above.

Headless tests (run `godot --headless --path ForrestGame --import` once first):
```
godot --headless --path ForrestGame --fixed-fps 60 -s tests/run_tests.gd        # core checks (-- --only=5|6 for one phase)
godot --headless --path ForrestGame --fixed-fps 60 -s tests/test_acceptance.gd  # full walk-through: build the Fiat, drive, save, load
```
Also `tests/test_playtest_fixes.gd` (Dec 13 playtest: jerry can, weapon drop, crawl space, Fiat panels and floor, sound), `tests/test_save.gd`, `test_trailer_bike.gd`, `test_car_stance.gd`, `test_part_models.gd` and `test_weapon_models.gd`. `tests/perf_drive.gd` times world streaming on a fast drive.

## Controls
| Key | Action |
|---|---|
| W A S D, Mouse, Shift, Space | move, look, sprint, jump (in a car: drive, steer, handbrake) |
| F | pick up / drop. On a door or the car's hood: hold it, **mouse wheel opens/closes** it (Shift+F removes a mounted car door or hood). On a weapon: equip. On ammo/coin: take. On the lounge sink: water tap hint |
| LMB (hold) | drag a loose object in 3D (wheel = nearer / farther) |
| RMB (hold) | push the object or car under the crosshair |
| LMB (tap) | attack with the equipped weapon (hold = automatic fire on the Scorpion) |
| R | reload (on foot) / start the engine (driver seat) |
| G, wheel, 1-9 | drop the current weapon, switch weapons |
| E | place the carried part on the highlighted slot (green ghost = fits, red = does not) |
| Z | weld the carried / aimed loose item onto the vehicle; Z on welded cargo = unweld |
| Q | get in / out of a vehicle |
| T / Y | with the Spout and a container in hand: pour into / draw from what you aim at |
| F1 help, F2 credits, F3 debug, F5 save, F9 load, Esc release the mouse |

## How to assemble the Fiat (garage is west of the lounge)
1. Pick up the **Spout** (lounge) so you can move liquids; fetch the jerry can, oil container and the other loose parts from the shelves and yard.
2. Walk parts up to the car; green ghost boxes show where each fits. **E** places it. Needed: four **wheels/tyres**, **engine**, **gearbox**, **radiator**, **battery**, **fuel tank**, a **driver seat**. Doors, hood and the back seat are optional.
3. Fluids: **oil** into the engine, **water or coolant** into the radiator, **petrol** into the tank (carry a container, aim at the car, **T**). The coolant jug on the lounge counter holds 2 L; to top it up (or fill any empty container) hold it under the lounge sink tap, which slowly gives water. Wrong fuel is refused, an empty engine seizes, a hot engine without coolant overheats.
4. Sit down (**Q**), press **R** to start. The HUD shows speed, fuel, oil, water, temperature and battery; why it will not start is written under *ENGINE OFF*.
5. Heavy cargo: carry it onto the car and **Z** to weld it. Every part and welded item adds to the live mass, which lowers acceleration. Steering lock shrinks with speed (never below 10 %).
6. Top speed is the smaller of two limits: `0.0225 × maxRPM / gearRatio × tyreRatio` and `61 × (hp/15)^0.35` (km/h). Swapping engines, gearboxes and tyres changes both; parts fit across chassis, so hybrids are possible (V8 + Fiat gearbox, electric engine + large battery, ...).

## The world
Endless terrain with a single road along +Z, bridges over lakes, utility poles on the right of the road, huge rocks with tunnels (near the start) or detours (far), log arches and rare biomes further out. Buildings appear by the road and in the wilds, flatten the ground under them and bring loot and zombies; the **gas station** (190 m from the start) sells and dispenses fuel, oil and coolant and has a coin shop. Coins drop from zombies and loot.

## Weapons
Glock 17, Remington 870, Revolver, Scorpion SMG, Rocket Launcher (found in buildings or bought at the gas station) and the starter-garage sledgehammer (smashes car windows). Damage depends on range band (close / mid / far). Ammo packs: shotgun shells 15, RPG warhead 1, Glock magazine 17, revolver clip 6, Scorpion magazine 30.

## Known limitations
- Sounds are synthesised (`assets_source/make_sounds.py`), not recorded. No pause/menu screen (Esc only frees the mouse).
- Water is cosmetic: no swimming. One road only, no crossroads. Terrain meshes are kept (up to 2200 chunks) for the "permanent terrain" rule.
- Zombies use simple steering (no path-finding): they can get stuck behind walls.
- Save/load (F5/F9) stores player, vehicles, loose items, loot taken, zombies killed, pump levels; door angles inside buildings are not saved.
- Sandbox mode from the notes is not built (the spec never defines it); the RPM tachometer exists only in the starter garage.
- See `SPEC_NOTES.md` for every interpretation made where the notes were silent or contradictory.

## Credits
- Vehicle model: **"Polski Fiat (Fiat 126p)" by Martin Trafas (Bexxie)**, Sketchfab, https://sketchfab.com/3d-models/polski-fiat-fiat-126p-edc1b9d866484e048b4c54d917cca900 — licence **CC BY 4.0** — *modified: decimated, materials merged, rigged, textures recompressed, front wheels straightened.*
- Textures: PBR sets from [ambientCG.com](https://ambientcg.com), **CC0 1.0** (see `assets/textures/`).
- Weapons, parts, the zombie and buildings: authored for this game with Blender (MifBlender, `assets_source/build_zombie.py`, `assets_source/build_parts.py`) and procedural GDScript. Zombie skin texture: procedural, own work; zombie clothes and back seat: ambientCG Fabric087; seat trim and first-person gloves (`assets_source/build_hands.py`): Leather037; first-person sleeves: Fabric087; radiator cores: CorrugatedSteel007A (all CC0).
- Sound effects: synthesised for this game from noise and tones by `assets_source/make_sounds.py` (own work).
- Built with [Godot Engine](https://godotengine.org) (MIT) and Blender.
