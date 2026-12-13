# Weapons and zombies
See [[Buildings and loot]] (loot tables, shop), [[Vehicles and parts]]. Code: `Arsenal.gd`, `Rocket.gd`, `Zombie.gd`, `Data.WEAPONS/AMMO`, `World.zombie_*`.

## Weapons (Data.WEAPONS; spec: Forrest/Weapons, Ammunition)
| Weapon | dmg close/mid/far | mag | bands (close<m, mid<m) | cd s | reload s |
|---|---|---|---|---|---|
| Glock 17 | 90–100 / 40–55 / 40 | 17 | 14 / 35 | 0.16 | 1.4 |
| Remington 870 | 300 / 200–300 / 100–150 | 5 | 10 / 24 | 0.9 | 2.2 |
| Revolver | 100–160 / 70–80 / 50–60 | 6 | 14 / 38 | 0.5 | 2.0 |
| Scorpion SMG (auto) | 60–80 / 30–40 / 26–28 | 30 | 12 / 30 | 0.085 | 1.8 |
| Rocket Launcher | kills instantly (blast 7 m) | 1 | – | 1.2 | 2.5 |
| Sledgehammer (melee) | 60–80 | – | reach 2.4 m | 0.75 | – |
Ammo packs: shells 15, RPG warhead 1, Glock mag 17, Revolver clip 6, Scorpion mag 30. A pack is a *reserve* (+N); reloading tops the weapon up from the reserve.
## Player side (Arsenal, child of Player)
- F on a weapon equips it (mag travels in `Part.extra["mag"]`), F on ammo adds to the reserve, a second copy of a gun gives its rounds to the reserve. R reloads (on foot; R in the driver seat still starts the engine), G drops the current weapon, wheel / 1–9 switch. LMB tap fires; auto weapons keep firing while held (unless a loose object is under the crosshair: hold = drag, tap = attack).
- Hitscan from the camera (160 m), damage by distance band; hit marker on the crosshair; tracer line; muzzle light. Hits above the beltline of a vehicle break its windows (`Vehicle.hit_at`, cracked-glass texture).
- Health 100, food heals. `Player.take_damage`, death drops every weapon/carried item where you fell, 4 s later you wake at the starter house (`spawn_point`).
## Zombies
- `Zombie` (CharacterBody3D, layer 32): idle wander near home, notices the player by distance (9 m) or sight (32 m raycast), chases (2.6–4.0 m/s, the player walks 4.2 and sprints 7.2), claws for 8–14 every 1.1 s; half damage if you sit in a car, no damage if the car moves >5 m/s. Run over by a car (≥3.5 m/s) = damage speed·2.5. Dies to bullets/rocket/melee; 35 % drop a coin (3–15).
- Frozen when >95 m from the player (the terrain collider only exists near them). Spawned by `World._build_building` from `zombie_spawns`, remembered in `zombies_killed[id]` so a rebuilt building only respawns the survivors.
## Gotchas found
- A body added at the origin and then moved gets a huge derived velocity in its first physics step and flings whoever touches it: set `position` BEFORE `add_child`.
- New bodies are invisible to ray queries until one physics step has run.
## Models
Weapon/ammo GLBs are Blender-authored (see Decisions). The zombie is `assets/parts/zombie.glb` from `assets_source/build_zombie.py` (rigged, textured, idle/walk/attack/die); `Zombie._build_model()` loads it once, crossfades idle/walk by speed, plays attack on a claw and the fall on death, and pauses the AnimationPlayer while the zombie is hidden (>110 m). Tests: "phase 6: zombie model" (11 checks).
