#!/usr/bin/env python3
# Run: python3 strip_fiat_panels.py ../assets/fiat126p_game.glb ../assets/fiat126p_game.glb   (idempotent)
"""Take the doors and the front lid off the Fiat's Body mesh, so the car shows its door openings and front trunk until
the real door and hood parts (assets/parts/door_fiat.glb, hood_fiat.glb, built by build_fiat_panels.py from the same
islands) are mounted. Their triangles are collapsed to a point in the index buffer; nothing else in the file changes."""
import sys
from collections import Counter
from fiat_panels import Glb, label_body

src, dst = sys.argv[1], sys.argv[2]
g = Glb(src)
n = Counter()
for p, tris, labels, _pos in label_body(g):
    t2 = tris.copy()
    for i, k in enumerate(labels):
        if k:
            t2[i] = t2[i][0]
            n[k] += 1
    g.write_indices(p['indices'], t2.reshape(-1))
g.save(dst)
print("removed triangles:", dict(n))
