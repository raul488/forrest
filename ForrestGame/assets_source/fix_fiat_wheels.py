#!/usr/bin/env python3
# Run: python3 fix_fiat_wheels.py ../assets/fiat126p_game.glb ../assets/fiat126p_game.glb   (idempotent)
"""Straighten the Fiat GLB's wheel meshes in place: each wheel's axle (smallest PCA axis) is rotated onto +-X about its
hub bone, by rewriting the POSITION / NORMAL / TANGENT accessors in the binary chunk. Nothing else in the file changes."""
import json, struct, sys, numpy as np
src, dst = sys.argv[1], sys.argv[2]
d = bytearray(open(src, 'rb').read())
jl = struct.unpack('<I', d[12:16])[0]
j = json.loads(d[20:20 + jl])
bin_off = 20 + jl + 8
assert d[20 + jl + 4:20 + jl + 8] == b'BIN\x00'
PIV = {"Wheel_FL": (0.434891, 0.249628, 0.979972), "Wheel_FR": (-0.434891, 0.249628, 0.979972),
       "Wheel_RL": (0.464973, 0.249628, -0.863338), "Wheel_RR": (-0.464973, 0.249628, -0.863338)}

def acc(i):
    a = j['accessors'][i]; bv = j['bufferViews'][a['bufferView']]
    n = {'VEC3': 3, 'VEC4': 4}[a['type']]; assert a['componentType'] == 5126
    stride = bv.get('byteStride', 4 * n); off = bin_off + bv.get('byteOffset', 0) + a.get('byteOffset', 0)
    return a, n, stride, off

def read(i):
    a, n, s, off = acc(i)
    return np.array([struct.unpack_from('<%df' % n, d, off + k * s) for k in range(a['count'])], dtype=np.float64)

def write(i, arr):
    a, n, s, off = acc(i)
    for k in range(a['count']):
        struct.pack_into('<%df' % n, d, off + k * s, *[float(x) for x in arr[k]])

def rot_onto(u, v):
    u = u / np.linalg.norm(u); v = v / np.linalg.norm(v); c = np.cross(u, v); s = np.linalg.norm(c); cs = u.dot(v)
    if s < 1e-12: return np.eye(3)
    k = c / s; K = np.array([[0, -k[2], k[1]], [k[2], 0, -k[0]], [-k[1], k[0], 0]])
    return np.eye(3) + s * K + (1 - cs) * K @ K

for node in j['nodes']:
    nm = node.get('name')
    if nm not in PIV: continue
    prims = j['meshes'][node['mesh']]['primitives']
    P = np.vstack([read(p['attributes']['POSITION']) for p in prims])
    c = P.mean(0); w, v = np.linalg.eigh(np.cov((P - c).T)); ax = v[:, 0]
    if ax[0] < 0: ax = -ax
    R = rot_onto(ax, np.array([1.0, 0, 0])); piv = np.array(PIV[nm])
    print(nm, "axle", ax.round(4), "yaw %.2f deg" % np.degrees(np.arctan2(ax[2], ax[0])), "camber %.2f deg" % np.degrees(np.arcsin(ax[1])))
    seen = set()
    for p in prims:
        at = p['attributes']
        for key in ('POSITION', 'NORMAL', 'TANGENT'):
            if key not in at or at[key] in seen: continue
            seen.add(at[key]); arr = read(at[key])
            if key == 'POSITION':
                arr = (arr - piv) @ R.T + piv
                a = j['accessors'][at[key]]; a['min'] = [float(x) for x in arr.min(0)]; a['max'] = [float(x) for x in arr.max(0)]
            else:
                arr[:, :3] = arr[:, :3] @ R.T
            write(at[key], arr)
    P2 = np.vstack([read(p['attributes']['POSITION']) for p in prims]); c2 = P2.mean(0)
    print("   centre", c.round(4), "->", c2.round(4), "hub offset from pivot", (c2 - piv).round(4))
js = json.dumps(j, separators=(',', ':')).encode()
js += b' ' * ((4 - len(js) % 4) % 4)
out = d[:12] + struct.pack('<I', len(js)) + b'JSON' + js + d[20 + jl:]
out[8:12] = struct.pack('<I', len(out))
open(dst, 'wb').write(out)
