# World generation
Source: Forrest/Environment. See [[Forrest]], [[Code map]], [[Decisions]]. Built in Phase 4 (done, 320 checks green).

## Rules from the spec → how they are met
| spec | implementation |
|---|---|
| endless, deterministic | `WorldGen` = pure static functions of (seed, x, z); chunk RNG = `rng(cx,cz,tag)` from an integer hash. Test: chunk (3,-7) twice → same hash; neighbours share edge heights |
| terrain renders near the player, **permanent** once rendered | `World` keeps each 64 m terrain mesh (R=5 chunks around focus; visibility range ≈480 m) in `chunks`; only a 2200-chunk LRU-ish cap frees the farthest (≈100 MB). Terrain *colliders*, prop MultiMeshes and tree/rock colliders are pooled (R_TERRAIN / R_DETAIL=4 / R_COLLIDE=2, +hysteresis) |
| unrendered terrain blank | nothing is drawn beyond the radius; depth fog 120–400 m hides the edge, huge landmarks poke out of the fog |
| roads generate before terrain | road slabs (64 m) are built for ±10 slabs (640 m) vs terrain radius 5; freed beyond ±13 |
| road → bridge over water | a road row is a **bridge** when the road surface is >0.3 m above the terrain underneath (lakes carve the terrain, road height is clamped above the water). Deck + rails + pillars + collision per 8 m |
| poles on the right, stop if a bridge is ahead, resume after | every 40 m at `road_x - 5.8` (right of +Z travel). Skipped if a bridge is within ±14 m |
| huge rocks / log arches far ahead | `WorldGen.feature(k)` per 500 m cell on the road; `World._landmarks` spawns those within ±800 m of the focus (terrain only 320 m) |
| tunnel through a huge rock, not far out | rock with |z| < 2500 m (`TUNNEL_LIMIT`) gets a 9.2×6.4 m tunnel and the road is straightened through it; farther rocks are solid and the road **detours** 10 m clear of them (cosine bump, ±8R long) |
| biomes | forest (pine) default; **meadow** (grass colour, lavender/yellow+red flowers/wheat/herbs + deciduous trees) via noise whose threshold falls with distance; **highland** (rocky, more rocks/deda) appears ≥800 m, common ≥4 km |
| uncommon / rare | deda tree, tall rock, big rock (uncommon, ~1–2 % of cells); ramp rock + rock pack only ≥500 m out (0 in the 25×25 chunks around start, found in the far 25×25) ; log arches (plain + mossy) only |z|>1500 |
| XYZ HUD bottom-right | `Hud.coords` (Phase 2), plus top-right **DISTANCE** (path length of the focus = score) |

## Numbers
- chunk 64 m, grid 2 m (33×33 verts), flat shaded via vertex colours; one shared vertex-colour material for every prop.
- Terrain height = fBm(0.0045)·16 + detail·1.1 (+ highland), ×`spawn_mask` (0 inside 45 m, 1 beyond 130 m) → **house site is exactly y=0**. Road corridor: terrain lerps to road height within 5–24 m. Lakes: ellipse carve to −4.5 (water plane at −1).
- Road centre x = −26 + (fbm·58 + fbm·7)·ramp(70–240 m). Heading ≤ 21° (test), grade ≤ 12 % (test). Road height = noise ±8 m, smooth-max'd above water.
- Chunk generation ≈ 17 ms/chunk on a worker thread (`WorkerThreadPool`, max 3 pending); main-thread build ≈ 4 ms/chunk (budget 7 ms/frame); road slab ≈ 4 ms.
- Props per chunk ≈ 40–60 trees/rocks + flora, MultiMesh per kind; tree/rock colliders = 1 StaticBody per chunk with shared shapes.

## Traps solved
- chunk (0,0) has a **2×3-cell hole** (`WorldGen.HOLE`, x[0,4] z[0,6]) for the basement; the house adds a 0.2 m grass ring (`StarterHouse._ground_ring`) between the hole and the pit walls. Terrain collider is a trimesh (so holes work) – cost fine.
- Parked cars/loose parts keep a 3×3 ring of terrain colliders (group `vehicles` / `parts`) so they never fall into the void when the player is far.
- Packed arrays are values: `(d[k] as PackedFloat32Array).append_array()` appends to a copy (props vanished). Write back.
- Tunnels needed a straight road: rocks/arches are placed at the least-curved of 7 candidate z in their cell, road amplitude was cut (80→58 m) – otherwise the S-bend to the tunnel was 45°.
- Travel direction is **+Z** (the garage faces +Z), so "right" = −X.

## Known limits
- Water is cosmetic (no swimming/drowning; you can walk on the lake bed). Only one road (no crossings – see [[Decisions]] "trails" note).
- Terrain mesh cap (2200 chunks) breaks "permanent" after ~100 km of exploration. Walking trees only get cylinder colliders.
- Rock tunnels use box colliders (outer displacement ≤ 2 m can look like an invisible wall edge).
