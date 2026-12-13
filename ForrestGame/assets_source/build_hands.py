"""First-person hands for the weapon view model: a gloved right fist, its mirror for the left hand, and a sleeve.

Run:   blender -b -P build_hands.py
Exports assets/parts/fp_hand_r.glb, fp_hand_l.glb, fp_sleeve.glb, fp_joint.glb (and saves forrest_hands.blend).

Each fist is authored in GODOT axes around the grip it holds, then converted (Godot x,y,z -> Blender x,-z,y):
  origin = centre of the grip; the grip runs along +Y (index finger at the top, little finger at the bottom);
  the fingers wrap the front of the grip (-Z) from the right (+X, back of the hand) to the left side, the thumb lies along
  the left side above the index finger, and the wrist leaves backwards (+Z). WRIST below is where the sleeve starts.
The sleeve runs along +Z from 0 to 1 m (Arsenal scales its length to reach the shoulder).
Materials: Leather037 glove (dark tint), Fabric087 sleeve (olive tint); both CC0 ambientCG, already in tex/.
"""
import os, sys, json
from math import pi, sin, cos, radians
import bpy, bmesh
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import build_weapons as bw
from build_weapons import V, Model, lathe, loft, ellipse, join

bw.SRC = HERE
bw.GAME = os.path.dirname(HERE)
bw.TEX = HERE + "/tex"
bw.MATS.update({"leather": ("Leather037", 512), "fabric": ("Fabric087", 512)})

GLOVE = (0.20, 0.17, 0.15)
SEAM = (0.12, 0.10, 0.09)
SLEEVE = (0.34, 0.36, 0.25)
A, B = 0.015, 0.022           # grip half-width (x) and half-depth (z) the fist closes around
WRIST = (0.014, -0.010, 0.078)  # Godot, right hand


def G(p, s=1):
    """Godot point -> Blender point; s=-1 mirrors x (left hand)."""
    return V((s * p[0], -p[2], p[1]))


def tube(pts, r, n=10, rad=None):
    """Round tube along a polyline (parallel-transport frames). rad: per-point radius list."""
    P = [V(p) for p in pts]
    N = len(P)
    prev = (P[1] - P[0]).normalized()
    u = prev.orthogonal().normalized()
    rings = []
    for i in range(N):
        t = (P[min(i + 1, N - 1)] - P[max(i - 1, 0)]).normalized()
        u = prev.rotation_difference(t) @ u
        u = (u - t * u.dot(t)).normalized()
        prev = t
        w = t.cross(u)
        rr = rad[i] if rad else r
        rings.append([P[i] + u * (rr * cos(2 * pi * j / n)) + w * (rr * sin(2 * pi * j / n)) for j in range(n)])
    return loft(rings, True, True)


def sphere(c, r, segs=10, rings=6):
    prof = [(-r * cos(pi * k / rings), r * sin(pi * k / rings)) for k in range(rings + 1)]
    bm = lathe(prof, "y", (0, 0, 0), segs)
    bmesh.ops.translate(bm, vec=V(c), verts=bm.verts)
    return bm


def hull(points, subsurf=2):
    """Convex hull of points, smoothed with a Catmull-Clark pass so the palm reads as flesh, not a gem."""
    bm = bmesh.new()
    for p in points:
        bm.verts.new(V(p))
    res = bmesh.ops.convex_hull(bm, input=bm.verts[:])
    dead = list({id(v): v for v in res["geom_interior"] + res["geom_unused"] if isinstance(v, bmesh.types.BMVert)}.values())
    bmesh.ops.delete(bm, geom=dead, context="VERTS")
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    if subsurf:
        ob = bw._obj_from(bm, "hull_tmp")
        bm.free()
        m = ob.modifiers.new("ss", "SUBSURF")
        m.levels = subsurf
        dg = bpy.context.evaluated_depsgraph_get()
        me = bpy.data.meshes.new_from_object(ob.evaluated_get(dg))
        bw._del(ob)
        bm = bmesh.new()
        bm.from_mesh(me)
        bpy.data.meshes.remove(me)
    return bm


def ell(phi_deg, y, grow):
    f = radians(phi_deg)
    return ((A + grow) * cos(f), y, -(B + grow) * sin(f))


def fist(name, s):
    """s = 1 right hand, -1 left hand (mirrored)."""
    m = Model(name, mats=("leather",))
    # fingers: (height on the grip, radius, how far round the grip the tip reaches in degrees)
    fingers = [(0.026, 0.0096, 200), (0.008, 0.0100, 206), (-0.010, 0.0096, 202), (-0.027, 0.0084, 194)]
    knuckles = []
    for (y, r, end) in fingers:
        mcp = (A + 0.020, y + 0.002, -0.006)
        knuckles.append((mcp, r))
        arc = [ell(a, y, r + 0.0015) for a in range(70, end + 1, 12)]
        path = [mcp, ell(42, y + 0.001, r + 0.009)] + arc
        rad = [r * 1.08, r * 1.05] + [r * (1.0 - 0.12 * k / max(len(arc) - 1, 1)) for k in range(len(arc))]
        m.add(tube([G(p, s) for p in path], r, 12, rad), 0, col=GLOVE, tile=0.12, nobevel=True, name="finger")
        m.add(sphere(G(path[-1], s), rad[-1], 10, 6), 0, col=GLOVE, tile=0.12, nobevel=True, name="tip")
        m.add(sphere(G(mcp, s), r * 1.12, 10, 6), 0, col=GLOVE, tile=0.12, nobevel=True, name="knuckle")
        # middle joint bump on the back of the finger
        m.add(sphere(G(ell(112, y, r + 0.0015), s), r * 1.04, 10, 6), 0, col=GLOVE, tile=0.12, nobevel=True, name="joint")
    # palm + back of the hand + heel + wrist: one smoothed hull
    pts = []
    for (mcp, r) in knuckles:
        for dx, dz in ((0.006, 0.0), (0.0, -0.005), (-0.004, 0.004)):
            pts.append((mcp[0] + dx, mcp[1], mcp[2] + dz))
    for y in (0.030, 0.000, -0.030):
        pts += [(A + 0.028, y, 0.020), (A + 0.020, y, 0.044), (A * 0.2, y, B + 0.008), (A + 0.008, y, B + 0.004)]
    wx, wy, wz = WRIST
    for k in range(10):
        a = 2 * pi * k / 10
        pts.append((wx + 0.020 * cos(a), wy + 0.025 * sin(a), wz - 0.004))
    pts += [(-0.004, 0.022, 0.050), (-0.002, 0.004, 0.060), (0.004, 0.030, 0.034)]   # thenar pad, joins the thumb
    m.add(hull([G(p, s) for p in pts]), 0, col=GLOVE, tile=0.12, nobevel=True, name="palm")
    # thumb along the left side of the grip, above the index finger
    th = [(-0.000, 0.024, 0.050), (-A - 0.002, 0.036, 0.028), (-A - 0.008, 0.043, 0.004), (-A - 0.008, 0.045, -0.016), (-A - 0.004, 0.044, -0.030)]
    m.add(tube([G(p, s) for p in th], 0.011, 12, [0.0128, 0.0118, 0.0110, 0.0104, 0.0096]), 0, col=GLOVE, tile=0.12, nobevel=True, name="thumb")
    m.add(sphere(G(th[-1], s), 0.0096, 10, 6), 0, col=GLOVE, tile=0.12, nobevel=True, name="thumb_tip")
    m.add(sphere(G(th[2], s), 0.0114, 10, 6), 0, col=GLOVE, tile=0.12, nobevel=True, name="thumb_joint")
    # glove cuff with a seam band, leading back into the sleeve
    rings = []
    for (dz, rx, ry) in ((-0.008, 0.0215, 0.0265), (0.008, 0.0230, 0.0280), (0.018, 0.0236, 0.0286)):
        rings.append([G((wx + rx * cos(2 * pi * k / 16), wy + ry * sin(2 * pi * k / 16), wz + dz), s) for k in range(16)])
    if s < 0:
        rings = [r[::-1] for r in rings]
    m.add(loft(rings, True, False), 0, col=GLOVE, tile=0.12, nobevel=True, name="cuff")     # open end: inside the sleeve
    band = []
    for dz in (0.004, 0.010):
        band.append([G((wx + 0.0240 * cos(2 * pi * k / 16), wy + 0.0290 * sin(2 * pi * k / 16), wz + dz), s) for k in range(16)])
    if s < 0:
        band = [r[::-1] for r in band]
    m.add(loft(band, True, True), 0, col=SEAM, tile=0.12, nobevel=True, name="cuff_band")
    return m.finish(sharp=70)


def sleeve():
    """Jacket sleeve along +Z, 0..1 m, hem at z=0 round the glove cuff, filling out towards the elbow. Arsenal uses it
    for the forearm (wrist to elbow) and, scaled up, for the upper arm (elbow to shoulder)."""
    m = Model("fp_sleeve", mats=("fabric",))
    zs = [0.0, 0.004, 0.03, 0.2, 0.5, 0.8, 1.0]
    rs = [0.033, 0.037, 0.038, 0.043, 0.049, 0.050, 0.048]
    rings = []
    for z, r in zip(zs, rs):
        rings.append([G((r * cos(2 * pi * k / 16) * 0.92, r * sin(2 * pi * k / 16), z)) for k in range(16)])
    m.add(loft(rings, True, True), 0, col=SLEEVE, tile=0.25, nobevel=True, name="sleeve")
    hem = [[G((r * cos(2 * pi * k / 16) * 0.92, r * sin(2 * pi * k / 16), z)) for k in range(16)] for (z, r) in ((0.008, 0.0388), (0.018, 0.0388))]
    m.add(loft(hem, True, True), 0, col=(SLEEVE[0] * 0.7, SLEEVE[1] * 0.7, SLEEVE[2] * 0.7), tile=0.25, nobevel=True, name="hem")
    return m.finish(sharp=80)


def joint():
    """Ball of sleeve fabric for the elbow, so the forearm and upper arm meet in a rounded bend at any angle."""
    m = Model("fp_joint", mats=("fabric",))
    m.add(sphere((0, 0, 0), 0.05, 16, 10), 0, col=SLEEVE, tile=0.25, nobevel=True, name="elbow")
    return m.finish(sharp=80)


def build_all():
    info = {}
    for name, make in (("fp_hand_r", lambda: fist("fp_hand_r", 1)), ("fp_hand_l", lambda: fist("fp_hand_l", -1)), ("fp_sleeve", sleeve), ("fp_joint", joint)):
        make()
        bw.export(name)
        info[name] = {"tris": bw.INFO[name]["tris"], "size": bw.INFO[name]["size"]}
        print("built %-10s %5d tris  size %s" % (name, bw.INFO[name]["tris"], bw.INFO[name]["size"]))
    info["wrist_r"] = list(WRIST)
    with open(HERE + "/export/hands_info.json", "w") as f:
        json.dump(info, f, indent=1)


if __name__ == "__main__":
    build_all()
    bpy.ops.wm.save_as_mainfile(filepath=HERE + "/forrest_hands.blend")
