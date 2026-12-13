# Fiat 126p – game-ready glb

`fiat126p_game.glb` – glTF 2.0, ~3.8 MB, ~40k tris, 16 materials, JPEG textures (max 2048).

## Credit (required, CC-BY-4.0)
"Polski Fiat (Fiat 126p)" by Martin Trafas (Bexxie) – https://sketchfab.com/3d-models/polski-fiat-fiat-126p-edc1b9d866484e048b4c54d917cca900
Modified: decimated, materials merged, rigged, textures recompressed; front wheels straightened (they were modelled steered ~20°).

## Axes / units (glTF as loaded by Three.js, Babylon, Godot, Unity glTF importers)
- Meters. Car faces **+Z**, **+Y** is up, car's left side is **+X**. Origin = ground, centred on the car.
- Length 3.02, width 1.53, height 1.14.

## Skeleton (one skin, `Fiat126P_Rig`, rigid 100% weights)
```
root                      ground origin; move/rotate this to drive the whole car
└─ body                   Body mesh (shell, glass, lights, interior)
   ├─ steer_FL ─ wheel_FL   steer = rotate about Y (yaw);  wheel = spin about X
   ├─ steer_FR ─ wheel_FR
   ├─ wheel_RL              spin about X
   └─ wheel_RR
```
Joint rest positions are the wheel centres. Wheel radius 0.25, wheelbase 1.843, front track 0.87, rear track 0.93
(also stored as extras on the `Fiat126P_Rig` node).
Body suspension: translate/rotate the `body` bone.

## Meshes
`Body`, `Wheel_FL`, `Wheel_FR`, `Wheel_RL`, `Wheel_RR` (all skinned).

## Lights (swap emissive at runtime – materials are separate)
- `Fiat_126P_Headlight_Glass`, `Fiat_126P_Turnsignal_Glass`, `Fiat_126P_Brake_Lights` (all alpha-blended; no emission set yet)
- Windows: `Fiat_126P_Windows` (blended)

## Not included
Collision shape (use a box ≈ 1.53 × 1.14 × 3.02 or a convex hull), doors/hood as separate parts, LODs, interior beyond what's in the body mesh.
