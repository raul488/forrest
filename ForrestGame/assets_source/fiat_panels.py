#!/usr/bin/env python3
"""Shared by strip_fiat_panels.py and build_fiat_panels.py: reads the Fiat GLB and labels the loose pieces (islands) of
its single `Body` mesh that belong to the left door, the right door and the front lid ("hood").

The source model was merged into one mesh, but every panel is still its own island (no shared vertices), so a door is
the door shell plus the glass, seals, handle and mirror that sit inside the door's box. Coordinates are glTF:
metres, +Y up, the car faces +Z and its left side is +X."""
import json, struct
import numpy as np

# island bounding boxes that must lie inside these (min, max) boxes, glTF coordinates
DOOR_L = ((0.40, 0.24, -0.385), (0.78, 1.26, 0.68))
DOOR_R = ((-0.78, 0.24, -0.385), (-0.40, 1.26, 0.68))
HOOD = ((-0.66, 0.62, 0.70), (0.66, 0.85, 1.47))
HOOD_MIN_TRIS = 100      # the lid is one big painted island; the small headlight rims under its edge stay on the body


class Glb:
    def __init__(self, path):
        self.d = bytearray(open(path, 'rb').read())
        jl = struct.unpack('<I', self.d[12:16])[0]
        self.j = json.loads(self.d[20:20 + jl])
        self.bin_off = 20 + jl + 8
        assert self.d[20 + jl + 4:20 + jl + 8] == b'BIN\x00'

    def _view(self, i):
        a = self.j['accessors'][i]
        bv = self.j['bufferViews'][a['bufferView']]
        return a, bv, self.bin_off + bv.get('byteOffset', 0) + a.get('byteOffset', 0)

    def read(self, i):
        a, bv, off = self._view(i)
        if a['type'] == 'SCALAR':
            dt = {5121: np.uint8, 5123: np.uint16, 5125: np.uint32}[a['componentType']]
            return np.frombuffer(bytes(self.d[off:off + a['count'] * np.dtype(dt).itemsize]), dtype=dt).astype(np.int64)
        n = {'VEC2': 2, 'VEC3': 3, 'VEC4': 4}[a['type']]
        assert a['componentType'] == 5126
        stride = bv.get('byteStride', 4 * n)
        return np.array([struct.unpack_from('<%df' % n, self.d, off + k * stride) for k in range(a['count'])])

    def write_indices(self, i, idx):
        a, bv, off = self._view(i)
        dt = {5121: np.uint8, 5123: np.uint16, 5125: np.uint32}[a['componentType']]
        raw = np.asarray(idx, dtype=dt).tobytes()
        self.d[off:off + len(raw)] = raw

    def save(self, path):
        js = json.dumps(self.j, separators=(',', ':')).encode()
        js += b' ' * ((4 - len(js) % 4) % 4)
        jl = struct.unpack('<I', self.d[12:16])[0]
        rest = self.d[20 + jl:]
        out = bytearray(b'glTF') + struct.pack('<II', 2, 12 + 8 + len(js) + len(rest)) + struct.pack('<I', len(js)) + b'JSON' + js + rest
        open(path, 'wb').write(out)

    def body_prims(self):
        mesh = next(m for m in self.j['meshes'] if m.get('name', '').startswith('Body'))
        return mesh['primitives']


def islands(tris):
    """Label triangles (n,3 vertex indices) by connected component over shared vertices."""
    parent = np.arange(tris.max() + 1 if len(tris) else 1)

    def find(x):
        while parent[x] != x:
            parent[x] = parent[parent[x]]
            x = parent[x]
        return x
    for a, b, c in tris:
        ra, rb, rc = find(a), find(b), find(c)
        parent[rb] = ra
        parent[find(rc)] = ra
    return np.array([find(t[0]) for t in tris])


def _inside(lo, hi, box):
    return bool(np.all(lo >= np.array(box[0])) and np.all(hi <= np.array(box[1])))


def classify(lo, hi, ntris, material):
    """'door_L', 'door_R', 'hood' or None for one island with bounds lo..hi."""
    if _inside(lo, hi, DOOR_L):
        return 'door_L'
    if _inside(lo, hi, DOOR_R):
        return 'door_R'
    if _inside(lo, hi, HOOD) and ntris >= HOOD_MIN_TRIS and 'paint' in material.lower():
        return 'hood'
    return None


def label_body(glb):
    """For each Body primitive: (primitive, triangles, per-triangle label or None)."""
    out = []
    for p in glb.body_prims():
        pos = glb.read(p['attributes']['POSITION'])
        tris = glb.read(p['indices']).reshape(-1, 3)
        mat = glb.j['materials'][p['material']].get('name', '') if 'material' in p else ''
        lab = islands(tris)
        labels = [None] * len(tris)
        for isl in np.unique(lab):
            m = lab == isl
            v = pos[np.unique(tris[m])]
            if len(v) == 0 or np.all(tris[m][:, 0] == tris[m][:, 1]):
                continue
            k = classify(v.min(0), v.max(0), int(m.sum()), mat)
            if k:
                for t in np.nonzero(m)[0]:
                    labels[t] = k
        out.append((p, tris, labels, pos))
    return out
