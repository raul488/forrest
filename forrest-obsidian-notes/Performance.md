# Performance
Screenshots run under Xvfb/llvmpipe (software GL) — fps there is meaningless (~8). Real-GPU numbers to be taken on :0.0.
| Phase | tris (scene) | physics bodies | notes |
|---|---|---|---|
| 1 | Fiat ≈ 40k | 1 car (4 rays/frame) + ground | tests: 45 s sim in ~2 s headless |
| 2 | Fiat 40k + ~20 primitive parts (<1k) | car + ~19 loose RigidBody3D + player | headless physics fine |
| 3 | house ≈ 250 boxes + Fiat 40k + ~60 parts (<12k) | ~65 RigidBody3D parts + car; ~250 static boxes | tests: house settles in 120 frames headless; fps unknown (llvmpipe) |
| 4 | 11×11 terrain chunks × 2 048 tris ≈ 250k + ~3k MultiMesh trees (≈60 tris) + road/poles | 1 trimesh terrain body per chunk (≤121), 1 StaticBody of ≈50 shapes per chunk within 2 chunks, bridges | gen 17 ms/chunk on a worker thread; main thread ≈4 ms/chunk + 4 ms/road slab; `_maintain` every 0.2 s; fog 120–400 m; shadows 150 m only; MultiMesh visibility_range culls props at 5.5 chunks; llvmpipe fps meaningless |
| 5 | + up to ~3×3 buildings within R_BUILD=3: shack ≈18 boxes … apartment 661 boxes, 1 mesh each | 1 StaticBody per building (≤661 box shapes), loot Parts (≤100 per apartment) as RigidBody3D only while built | one building built per maintain tick (budget 7 ms); loot Parts are freed with the building; llvmpipe fps meaningless |
| 5b (textured buildings) | per type (`tests/perf_buildings.gd`): bus stop 96 tris, shack 626, cabin 938, stone house 1.3k, concrete house 2.4k, gas station 3.1k, tower 5k, prison 9k, haunted 8.5k, radio station 10.3k, school 10.8k, apartment 27k | 7-8 surfaces per building (wall, roof, floor, trim, door, brick, found, glass), up to 662 box shapes (apartment) | build cost on the main thread: shack 39 ms, concrete house 34, school 148, apartment **349 ms** (rare: 3 km+ from the start, one hitch when it streams in). Upgrade path: pre-generate `MeshBuilder` arrays on the WorkerThreadPool and only create nodes on the main thread |
| 6b (zombie model) | zombie 1.87 k tris skinned, 17 bones, 2 surfaces (materials shared per look, 24 looks) | 1 CharacterBody3D + 1 AnimationPlayer each, paused beyond 110 m | headless: 416 run_tests checks in ~33 s, unchanged |
