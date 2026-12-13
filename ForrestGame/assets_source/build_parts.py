"""Forrest car parts that used to be primitive boxes, modelled in Blender with the build_weapons helpers.

Run:   blender -b -P build_parts.py                 (all parts)
       blender -b -P build_parts.py -- eng_v8 tacho (only these)
Conventions: metres, Blender +Y = Godot -Z (forward), +Z up, +X right. Every model is one mesh, origin at the box centre,
and is fitted exactly to PartVisual.extents(id) (Godot x width, y height, z length = Blender x, z, y) so it swaps in for
the primitive without moving collision or slot ghosts. Two materials at most; tint is vertex colour x texture.
"""
import os, sys, json
from math import pi, sin, cos, radians
import bpy, bmesh
from mathutils import Vector, Matrix

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import build_weapons as bw
from build_weapons import (V, Model, box, cyl, lathe, loft, rrect, ellipse, sweep, join, move, rotx, roty, rotz,
                           mirror_x, prism, fillet2d)

bw.SRC = HERE
bw.GAME = os.path.dirname(HERE)
bw.TEX = HERE + "/tex"
bw.MATS.update({"leather": ("Leather037", 512), "fabric": ("Fabric087", 512), "corr": ("CorrugatedSteel007A", 512)})

# Blender-axis target sizes (x width, y length, z height) = Godot extents (x, z, y)
SIZES = {
    "eng_diesel": (0.5, 0.5, 0.42), "eng_v8": (0.5, 0.5, 0.42), "eng_electric": (0.5, 0.5, 0.42),
    "gb_fiat4": (0.3, 0.5, 0.28), "gb_5": (0.3, 0.5, 0.28), "gb_ev": (0.3, 0.5, 0.28),
    "rad_low": (0.5, 0.08, 0.45), "rad_med": (0.5, 0.08, 0.45), "rad_high": (0.5, 0.08, 0.45),
    "bat_small": (0.26, 0.17, 0.2), "bat_large": (0.26, 0.17, 0.2),
    "tyre_fiat": (0.19, 0.5, 0.5), "tyre_off": (0.24, 0.6, 0.6), "tyre_small": (0.16, 0.42, 0.42),
    "seat_back": (0.5, 0.5, 0.55), "tank_fiat": (0.6, 0.35, 0.2), "tacho": (0.1, 0.05, 0.1),
    "coolcan": (0.22, 0.14, 0.28),
    # detail pass on the first (low-poly) props, rebuilt here in the same style
    "eng_fiat650": (0.5, 0.5, 0.42), "seat_front": (0.5, 0.5, 0.55), "gascan": (0.36, 0.16, 0.46),
    "oilcan": (0.22, 0.14, 0.28), "bigcan": (0.5, 0.5, 0.8), "spout": (0.05, 0.3, 0.05),
}

DARK = (0.10, 0.10, 0.11)
RUST = (0.46, 0.30, 0.22)
ALU = (0.6, 0.6, 0.57)
BLACKP = (0.13, 0.13, 0.14)
ORANGE = (0.95, 0.42, 0.06)


# ---------------------------------------------------------------------------------------------- helpers
def tube(pts, r, n=8, closed=False):
    """Round tube along a polyline, parallel-transport frames (no twisting)."""
    P = [V(p) for p in pts]
    if closed:
        P = P + [P[0]]
    N = len(P)
    sec = [(r * cos(2 * pi * j / n), r * sin(2 * pi * j / n)) for j in range(n)]
    prev = (P[1] - P[0]).normalized()
    u = prev.orthogonal().normalized()
    rings = []
    for i in range(N):
        if closed and (i == 0 or i == N - 1):
            t = (P[1] - P[N - 2]).normalized()
        else:
            t = (P[min(i + 1, N - 1)] - P[max(i - 1, 0)]).normalized()
        u = prev.rotation_difference(t) @ u
        u = (u - t * u.dot(t)).normalized()
        prev = t
        w = t.cross(u)
        rings.append([P[i] + u * a + w * b for (a, b) in sec])
    if closed:
        rings[-1] = rings[0]
    return loft(rings, True, not closed)


def bez(p0, p1, p2, p3, n=8):
    p0, p1, p2, p3 = V(p0), V(p1), V(p2), V(p3)
    out = []
    for i in range(n + 1):
        t = i / n
        out.append(p0 * (1 - t) ** 3 + p1 * 3 * t * (1 - t) ** 2 + p2 * 3 * t * t * (1 - t) + p3 * t ** 3)
    return out


def hull2d(pts):
    pts = sorted(set((round(a, 6), round(b, 6)) for a, b in pts))
    def cross(o, a, b):
        return (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])
    lo, hi = [], []
    for p in pts:
        while len(lo) >= 2 and cross(lo[-2], lo[-1], p) <= 0:
            lo.pop()
        lo.append(p)
    for p in reversed(pts):
        while len(hi) >= 2 and cross(hi[-2], hi[-1], p) <= 0:
            hi.pop()
        hi.append(p)
    return lo[:-1] + hi[:-1]


def belt(pulleys, x, w=0.022, th=0.006):
    """Flat belt wrapped round pulleys [(y, z, r)] in the plane x = const."""
    pts = []
    for (y, z, r) in pulleys:
        for k in range(28):
            a = 2 * pi * k / 28
            pts.append((y + (r + th / 2) * cos(a), z + (r + th / 2) * sin(a)))
    h = hull2d(pts)
    path = [V((x, a, b)) for a, b in h]
    return sweep(path, [(-w / 2, -th / 2), (w / 2, -th / 2), (w / 2, th / 2), (-w / 2, th / 2)], closed=True, up=V((1, 0, 0)))


def bolts(centres, r=0.007, h=0.008, axis="z", n=6):
    return join([cyl(c, r, h, axis, n) for c in centres])


def ring_pts(c, r, n, axis="y", a0=0.0):
    out = []
    for i in range(n):
        a = a0 + 2 * pi * i / n
        if axis == "y":
            out.append((c[0] + r * cos(a), c[1], c[2] + r * sin(a)))
        elif axis == "x":
            out.append((c[0], c[1] + r * cos(a), c[2] + r * sin(a)))
        else:
            out.append((c[0] + r * cos(a), c[1] + r * sin(a), c[2]))
    return out


def fit(ob, size):
    """Centre the mesh on the origin and scale it to exactly `size` (Blender axes)."""
    me = ob.data
    xs = [v.co for v in me.vertices]
    mn = V((min(c.x for c in xs), min(c.y for c in xs), min(c.z for c in xs)))
    mx = V((max(c.x for c in xs), max(c.y for c in xs), max(c.z for c in xs)))
    cen = (mn + mx) / 2
    ext = mx - mn
    s = V((size[0] / ext.x, size[1] / ext.y, size[2] / ext.z))
    for v in me.vertices:
        d = v.co - cen
        v.co = V((d.x * s.x, d.y * s.y, d.z * s.z))
    me.update()
    info = bw.INFO[ob.name]
    info["fit_scale"] = tuple(round(k, 3) for k in s)
    info["size"] = tuple(size)
    return ob


# ================================================================================================ ENGINES
def _front_drive(m, y0, mat, pulleys, belt_x=0.0):
    """Pulleys (disc + groove) on the +Y face and the belt round them."""
    for (x, z, r) in pulleys:
        p = lathe([(y0, 0.0), (y0, r * 0.35), (y0, r), (y0 + 0.008, r), (y0 + 0.011, r * 0.88), (y0 + 0.014, r * 0.88), (y0 + 0.017, r),
                   (y0 + 0.026, r), (y0 + 0.026, r * 0.35), (y0 + 0.030, r * 0.25), (y0 + 0.030, 0.0)], "y", (x, 0, z), 20)
        m.add(p, mat, col=(0.35, 0.35, 0.37), tile=0.2, nobevel=True, name="pulley")
    m.add(belt([(z, x, r) for (x, z, r) in pulleys], y0 + 0.0125, 0.012, 0.006) if False else
          _belt_y(pulleys, y0 + 0.0125), 1, col=(0.08, 0.08, 0.08), tile=0.2, nobevel=True, name="belt")


def _belt_y(pulleys, y, w=0.011, th=0.006):
    """Belt in the plane y = const round pulleys [(x, z, r)]."""
    pts = []
    for (x, z, r) in pulleys:
        for k in range(28):
            a = 2 * pi * k / 28
            pts.append((x + (r + th / 2) * cos(a), z + (r + th / 2) * sin(a)))
    h = hull2d(pts)
    path = [V((a, y, b)) for a, b in h]
    return sweep(path, [(-w / 2, -th / 2), (w / 2, -th / 2), (w / 2, th / 2), (-w / 2, th / 2)], closed=True, up=V((0, 1, 0)))


def eng_diesel():
    """Inline-4 diesel: painted iron block with ribs, alloy head, black rocker cover with filler cap, intake plenum and
    runners (+X), rusty exhaust manifold (-X), injectors with fuel lines, oil pan, pulleys and belt, alternator, oil filter,
    flywheel housing."""
    m = Model("eng_diesel", mats=("steel", "poly"))
    BLK = (0.22, 0.30, 0.42)
    m.add(box((0, 0, -0.165), (0.20, 0.38, 0.09), 0.025), "poly", col=(0.18, 0.18, 0.2), tile=0.3, bevel=0.003, name="oilpan")
    m.add(box((0, 0, -0.118), (0.235, 0.41, 0.012)), "poly", col=(0.2, 0.25, 0.33), tile=0.3, bevel=0.002, name="pan_flange")
    m.add(box((0, 0, -0.04), (0.23, 0.40, 0.15), 0.01), "poly", col=BLK, tile=0.3, bevel=0.003, name="block")
    ribs = [box((sx * 0.117, -0.15 + i * 0.075, -0.045), (0.012, 0.014, 0.13), 0.004) for i in range(5) for sx in (-1, 1)]
    m.add(join(ribs), "poly", col=BLK, tile=0.3, bevel=0.002, name="ribs")
    m.add(box((0, 0, 0.06), (0.215, 0.39, 0.05), 0.006), "poly", col=ALU, tile=0.3, bevel=0.003, name="head")
    m.add(box((0, 0, 0.105), (0.17, 0.35, 0.045), 0.018), "poly", col=BLACKP, tile=0.3, bevel=0.003, name="rocker_cover")
    m.add(join([box((0, -0.12 + i * 0.06, 0.13), (0.12, 0.008, 0.006), 0.002) for i in range(5)]), "poly", col=BLACKP, tile=0.2, nobevel=True, name="cover_ribs")
    m.add(cyl((0.045, -0.12, 0.135), 0.022, 0.014, "z", 16), "poly", col=(0.85, 0.7, 0.1), tile=0.1, bevel=0.002, name="filler_cap")
    m.add(bolts([(sx * 0.07, y, 0.128) for sx in (-1, 1) for y in (-0.15, 0.0, 0.15)], 0.006, 0.008), "steel", col=(0.6, 0.6, 0.62), tile=0.1, nobevel=True, name="cover_bolts")
    # intake: plenum + runners (+X)
    m.add(cyl((0.2, 0, 0.065), 0.032, 0.34, "y", 16), "poly", col=ALU, tile=0.3, bevel=0.002, name="plenum")
    m.add(join([box((0.15, -0.135 + i * 0.09, 0.065), (0.09, 0.036, 0.03), 0.008) for i in range(4)]), "poly", col=ALU, tile=0.2, bevel=0.002, name="runners")
    m.add(tube(bez((0.2, 0.17, 0.065), (0.2, 0.24, 0.065), (0.12, 0.24, 0.17), (0.06, 0.20, 0.18), 8), 0.026, 12), "poly", col=(0.12, 0.12, 0.12), tile=0.2, nobevel=True, name="intake_hose")
    # exhaust (-X): four bent pipes into a collector, down pipe
    for i in range(4):
        y = -0.135 + i * 0.09
        m.add(tube(bez((-0.105, y, 0.06), (-0.19, y, 0.06), (-0.2, y * 0.5, 0.0), (-0.2, y * 0.25, -0.04), 6), 0.016, 8), "steel", col=RUST, tile=0.2, nobevel=True, name="exhaust_runner")
    m.add(tube([(-0.2, 0.0, -0.03), (-0.2, -0.06, -0.09), (-0.2, -0.20, -0.12)], 0.022, 10), "steel", col=RUST, tile=0.2, nobevel=True, name="downpipe")
    m.add(box((-0.112, 0, 0.06), (0.012, 0.37, 0.04), 0.004), "steel", col=RUST, tile=0.2, bevel=0.002, name="ex_flange")
    # injectors + fuel lines
    for i in range(4):
        y = -0.135 + i * 0.09
        m.add(cyl((0.06, y, 0.11), 0.009, 0.05, "z", 10), "steel", col=(0.7, 0.7, 0.72), tile=0.1, nobevel=True, name="injector")
        m.add(tube(bez((0.06, y, 0.135), (0.06, y, 0.16), (0.095, -0.05, 0.16), (0.11, -0.12, 0.14), 6), 0.003, 6), "steel", col=(0.75, 0.75, 0.7), tile=0.1, nobevel=True, name="fuel_line")
    m.add(box((0.115, -0.13, 0.12), (0.05, 0.05, 0.05), 0.01), "steel", col=(0.3, 0.32, 0.3), tile=0.1, bevel=0.002, name="injection_pump")
    # front: timing cover, pulleys + belt, alternator
    m.add(box((0, 0.21, -0.01), (0.19, 0.03, 0.22), 0.03), "poly", col=BLK, tile=0.3, bevel=0.003, name="timing_cover")
    _front_drive(m, 0.225, "steel", [(0.0, -0.09, 0.055), (0.0, 0.06, 0.042), (0.17, 0.0, 0.03)])
    alt = lathe([(0.15, 0.0), (0.15, 0.04), (0.16, 0.05), (0.21, 0.05), (0.22, 0.04), (0.22, 0.0)], "y", (0.17, 0, 0.0), 16, rmod=lambda a: 1.0 + 0.06 * (cos(12 * a) > 0))
    m.add(alt, "poly", col=ALU, tile=0.15, nobevel=True, name="alternator")
    # back: flywheel housing; side: oil filter, dipstick
    m.add(lathe([(-0.25, 0.0), (-0.25, 0.11), (-0.21, 0.12), (-0.21, 0.0)], "y", (0, 0, -0.06), 28), "poly", col=BLK, tile=0.3, nobevel=True, name="bellhousing")
    m.add(cyl((-0.15, -0.05, -0.09), 0.038, 0.08, "x", 18), "poly", col=(0.1, 0.25, 0.65), tile=0.15, bevel=0.003, name="oil_filter")
    m.add(tube([(-0.12, 0.08, -0.06), (-0.14, 0.08, 0.04), (-0.145, 0.08, 0.12)], 0.004, 6), "steel", col=(0.8, 0.75, 0.2), tile=0.1, nobevel=True, name="dipstick")
    return m.finish()


def eng_v8():
    """V8: block and oil pan, two angled banks with red ribbed valve covers, intake manifold with carburettor and round air
    cleaner, chrome headers both sides, distributor with eight plug leads, water pump, pulleys and belt, alternator."""
    m = Model("eng_v8", mats=("steel", "poly"))
    BLK = (0.12, 0.13, 0.15)
    RED = (0.75, 0.08, 0.06)
    m.add(box((0, 0, -0.17), (0.22, 0.36, 0.07), 0.025), "poly", col=BLK, tile=0.3, bevel=0.003, name="oilpan")
    m.add(box((0, 0, -0.075), (0.27, 0.40, 0.13), 0.01), "poly", col=BLK, tile=0.3, bevel=0.003, name="block")
    for sx in (-1, 1):
        bank = box((sx * 0.095, 0, 0.035), (0.12, 0.38, 0.13), 0.008)
        roty(bank, -sx * 38, (sx * 0.095, 0, 0.035))
        m.add(bank, "poly", col=BLK, tile=0.3, bevel=0.003, name="bank")
        cov = box((sx * 0.165, 0, 0.095), (0.10, 0.37, 0.045), 0.016)
        roty(cov, -sx * 38, (sx * 0.165, 0, 0.095))
        m.add(cov, "poly", col=RED, tile=0.3, bevel=0.003, name="valve_cover")
        fins = join([box((sx * 0.175, -0.13 + i * 0.065, 0.12), (0.07, 0.008, 0.006)) for i in range(5)])
        roty(fins, -sx * 38, (sx * 0.165, 0, 0.095))
        m.add(fins, "steel", col=(0.8, 0.8, 0.82), tile=0.2, nobevel=True, name="cover_fins")
        # headers: four pipes per side into a collector
        for i in range(4):
            y = -0.14 + i * 0.093
            m.add(tube(bez((sx * 0.17, y, 0.01), (sx * 0.23, y, 0.0), (sx * 0.23, y * 0.4, -0.08), (sx * 0.21, -0.08, -0.13), 6), 0.014, 8), "steel", col=(0.82, 0.82, 0.84), tile=0.2, nobevel=True, name="header")
        m.add(tube([(sx * 0.21, -0.08, -0.13), (sx * 0.21, -0.25, -0.17)], 0.024, 10), "steel", col=(0.8, 0.8, 0.82), tile=0.2, nobevel=True, name="collector")
        # spark plugs + leads to the distributor
        for i in range(4):
            y = -0.14 + i * 0.093
            pl = (sx * 0.15, y, 0.025)
            m.add(cyl(pl, 0.006, 0.03, "x", 8), "poly", col=(0.9, 0.9, 0.88), tile=0.1, nobevel=True, name="plug")
            m.add(tube(bez((sx * 0.165, y, 0.03), (sx * 0.2, y, 0.08), (sx * 0.06, -0.12 + y * 0.2, 0.17), (sx * 0.015, -0.19, 0.15), 7), 0.004, 6), "poly", col=(0.08, 0.08, 0.08), tile=0.1, nobevel=True, name="lead")
    m.add(box((0, 0, 0.085), (0.11, 0.33, 0.06), 0.012), "poly", col=ALU, tile=0.3, bevel=0.003, name="intake")
    m.add(box((0, 0.02, 0.13), (0.075, 0.075, 0.04), 0.01), "steel", col=(0.7, 0.65, 0.5), tile=0.2, bevel=0.002, name="carb")
    ac = lathe([(0.14, 0.0), (0.14, 0.04), (0.145, 0.105), (0.19, 0.11), (0.205, 0.10), (0.21, 0.0)], "z", (0, 0.02, 0.0), 32)
    m.add(ac, "steel", col=(0.12, 0.12, 0.13), tile=0.3, nobevel=True, name="air_cleaner")
    m.add(join(lathe([(0.211, 0.0), (0.211, 0.02), (0.22, 0.012), (0.22, 0.0)], "z", (0, 0.02, 0), 10),
               box((0, 0.02, 0.216), (0.05, 0.008, 0.012))), "steel", col=(0.85, 0.85, 0.87), tile=0.1, nobevel=True, name="wing_nut")
    m.add(cyl((0, -0.19, 0.13), 0.028, 0.06, "z", 14), "poly", col=(0.1, 0.1, 0.1), tile=0.1, bevel=0.003, name="distributor")
    m.add(box((0, 0.215, -0.02), (0.17, 0.03, 0.18), 0.03), "poly", col=BLK, tile=0.3, bevel=0.003, name="timing_cover")
    m.add(cyl((0, 0.22, 0.01), 0.045, 0.03, "y", 16), "steel", col=ALU, tile=0.2, bevel=0.002, name="water_pump")
    _front_drive(m, 0.235, "steel", [(0.0, -0.09, 0.06), (0.0, 0.03, 0.045), (0.14, -0.02, 0.03), (-0.13, 0.02, 0.028)])
    alt = lathe([(0.17, 0.0), (0.17, 0.04), (0.18, 0.048), (0.225, 0.048), (0.235, 0.04), (0.235, 0.0)], "y", (0.14, 0, -0.02), 16, rmod=lambda a: 1.0 + 0.06 * (cos(12 * a) > 0))
    m.add(alt, "poly", col=ALU, tile=0.15, nobevel=True, name="alternator")
    m.add(lathe([(-0.25, 0.0), (-0.25, 0.12), (-0.21, 0.13), (-0.21, 0.0)], "y", (0, 0, -0.07), 28), "poly", col=BLK, tile=0.3, nobevel=True, name="bellhousing")
    return m.finish()


def eng_electric():
    """Electric motor: finned aluminium can along Y with end bells and bolts, splined output shaft, mounting feet, black
    inverter on top with orange HV cables and connectors, coolant ports, data plate."""
    m = Model("eng_electric", mats=("bright", "poly"))
    can = lathe([(-0.17, 0.0), (-0.17, 0.12), (-0.165, 0.14), (0.165, 0.14), (0.17, 0.12), (0.17, 0.0)], "y", (0, 0, -0.04), 72,
                rmod=lambda a: 1.0 + 0.05 * (cos(24 * a) > 0.2))
    m.add(can, "poly", col=ALU, tile=0.3, nobevel=True, name="can")
    for y0, sg in ((0.17, 1), (-0.17, -1)):
        bell = lathe([(y0, 0.15), (y0 + sg * 0.03, 0.145), (y0 + sg * 0.045, 0.11), (y0 + sg * 0.05, 0.05), (y0 + sg * 0.05, 0.0), (y0, 0.0)], "y", (0, 0, -0.04), 40, closed=True)
        m.add(bell, "poly", col=(0.62, 0.62, 0.6), tile=0.3, nobevel=True, name="end_bell")
        m.add(bolts(ring_pts((0, y0 + sg * 0.03, -0.04), 0.13, 8, "y", 0.2), 0.007, 0.01, "y"), "bright", col=(0.4, 0.4, 0.42), tile=0.1, nobevel=True, name="bell_bolts")
    m.add(lathe([(0.22, 0.03), (0.25, 0.03), (0.25, 0.0)], "y", (0, 0, -0.04), 16, rmod=lambda a: 1.0 + 0.12 * (cos(10 * a) > 0)), "bright", col=(0.55, 0.55, 0.57), tile=0.1, nobevel=True, name="shaft")
    for sx in (-1, 1):
        m.add(box((sx * 0.19, 0, -0.19), (0.12, 0.30, 0.04), 0.008), "poly", col=(0.5, 0.5, 0.52), tile=0.2, bevel=0.002, name="foot")
        m.add(box((sx * 0.12, 0, -0.16), (0.08, 0.26, 0.05), 0.01), "poly", col=(0.5, 0.5, 0.52), tile=0.2, bevel=0.002, name="foot_web")
        m.add(bolts([(sx * 0.22, y, -0.168) for y in (-0.12, 0.12)], 0.009, 0.01), "bright", col=(0.3, 0.3, 0.32), tile=0.1, nobevel=True, name="foot_bolt")
    m.add(box((0, -0.02, 0.15), (0.22, 0.26, 0.07), 0.012), "poly", col=(0.09, 0.09, 0.1), tile=0.3, bevel=0.003, name="inverter")
    m.add(join([box((-0.05 + i * 0.025, -0.02, 0.188), (0.01, 0.22, 0.008), 0.003) for i in range(5)]), "poly", col=(0.12, 0.12, 0.13), tile=0.2, nobevel=True, name="inverter_fins")
    m.add(box((0.09, -0.02, 0.187), (0.05, 0.08, 0.002)), "poly", col=(0.9, 0.85, 0.2), tile=0.1, nobevel=True, name="hv_label")
    for i, x in enumerate((-0.07, 0.0, 0.07)):
        m.add(cyl((x, -0.15, 0.15), 0.018, 0.03, "y", 12), "poly", col=ORANGE, tile=0.1, nobevel=True, name="hv_plug")
        m.add(tube(bez((x, -0.165, 0.15), (x, -0.23, 0.15), (x * 0.6 + 0.05, -0.23, 0.06), (x * 0.4 + 0.07, -0.21, 0.0), 8), 0.011, 10), "poly", col=ORANGE, tile=0.1, nobevel=True, name="hv_cable")
    for sx in (-1, 1):
        m.add(cyl((sx * 0.15, 0.05, 0.03), 0.012, 0.05, "x", 10), "bright", col=(0.7, 0.7, 0.7), tile=0.1, nobevel=True, name="coolant_port")
    m.add(box((0.0, 0.08, -0.04 - 0.149), (0.08, 0.05, 0.002)) if False else box((0.143, -0.06, -0.06), (0.002, 0.07, 0.04)), "bright", col=(0.9, 0.9, 0.85), tile=0.05, nobevel=True, name="data_plate")
    return m.finish()


# ================================================================================================ GEARBOXES
def _gearbox(name, five=False):
    """Fiat-style transaxle: ribbed bell housing (+Y, mates the engine), main case with side drive flanges, rear cover,
    shifter rod, fill/drain plugs and case bolts. five=True: longer rear housing with a fifth-gear cap and darker paint."""
    m = Model(name, mats=("bright", "poly"))
    C = (0.36, 0.37, 0.4) if five else (0.6, 0.58, 0.52)
    bell = lathe([(0.25, 0.0), (0.25, 0.135), (0.235, 0.14), (0.16, 0.115), (0.10, 0.095), (0.10, 0.0)], "y", (0, 0, 0.0), 32, sz=0.95)
    m.add(bell, "poly", col=C, tile=0.3, nobevel=True, name="bell")
    m.add(lathe([(0.235, 0.0), (0.235, 0.15), (0.25, 0.15), (0.25, 0.0)], "y", (0, 0, 0), 32, sz=0.95), "poly", col=C, tile=0.2, nobevel=True, name="bell_flange")
    m.add(bolts(ring_pts((0, 0.252, 0), 0.142, 10, "y"), 0.006, 0.008, "y"), "bright", col=(0.35, 0.35, 0.37), tile=0.1, nobevel=True, name="bell_bolts")
    m.add(box((0, -0.02, -0.01), (0.20, 0.26, 0.21), 0.035), "poly", col=C, tile=0.3, bevel=0.003, name="case")
    m.add(join([box((sx * 0.1, -0.02, -0.01), (0.012, 0.2, 0.16), 0.004) for sx in (-1, 1)]), "poly", col=C, tile=0.2, bevel=0.002, name="case_ribs")
    for sx in (-1, 1):   # drive flanges with bolts
        m.add(lathe([(sx * 0.10, 0.06), (sx * 0.125, 0.055), (sx * 0.125, 0.045), (sx * 0.15, 0.045), (sx * 0.15, 0.0)], "x", (0, -0.02, -0.03), 18), "bright", col=(0.5, 0.5, 0.52), tile=0.1, nobevel=True, name="flange")
        m.add(bolts(ring_pts((sx * 0.152, -0.02, -0.03), 0.03, 6, "x"), 0.005, 0.006, "x"), "bright", col=(0.3, 0.3, 0.32), tile=0.1, nobevel=True, name="flange_bolts")
    L = 0.25 if five else 0.2
    rear = lathe([(-0.14, 0.085), (-0.18, 0.075), (-L + 0.02, 0.06), (-L, 0.04), (-L, 0.0)], "y", (0, 0, 0.0), 24)
    m.add(rear, "poly", col=C, tile=0.3, nobevel=True, name="rear_housing")
    if five:
        m.add(join([lathe([(-0.2 + k * 0.02, 0.078), (-0.2 + k * 0.02 - 0.008, 0.078), (-0.2 + k * 0.02 - 0.008, 0.0)], "y", (0, 0, 0), 24) for k in range(2)]), "poly", col=C, tile=0.2, nobevel=True, name="fifth_ribs")
        m.add(box((0, -0.06, 0.107), (0.09, 0.07, 0.012), 0.01), "poly", col=(0.3, 0.3, 0.32), tile=0.1, bevel=0.002, name="fifth_cap")
    m.add(cyl((0, -0.06, 0.12), 0.012, 0.05, "z", 10), "bright", col=(0.55, 0.55, 0.57), tile=0.1, nobevel=True, name="shift_rod")
    m.add(lathe([(0.0, 0.022), (0.02, 0.018), (0.035, 0.012), (0.035, 0.0)], "z", (0, -0.06, 0.1), 12), "poly", col=(0.07, 0.07, 0.07), tile=0.1, nobevel=True, name="shift_boot")
    m.add(bolts([(sx * 0.098, y, 0.095) for sx in (-1, 1) for y in (-0.12, -0.02, 0.08)], 0.006, 0.008), "bright", col=(0.35, 0.35, 0.37), tile=0.1, nobevel=True, name="case_bolts")
    m.add(cyl((0.08, -0.02, -0.117), 0.012, 0.012, "z", 6), "bright", col=(0.3, 0.3, 0.3), tile=0.1, nobevel=True, name="drain_plug")
    m.add(cyl((0.101, 0.05, 0.0), 0.012, 0.012, "x", 6), "bright", col=(0.3, 0.3, 0.3), tile=0.1, nobevel=True, name="fill_plug")
    if five:
        m.add(box((-0.1, -0.1, 0.02), (0.004, 0.05, 0.03)), "poly", col=(0.85, 0.85, 0.8), tile=0.05, nobevel=True, name="tag")
    return m.finish()


def gb_fiat4():
    return _gearbox("gb_fiat4")


def gb_5():
    return _gearbox("gb_5", five=True)


def gb_ev():
    """Single-speed reduction box: big motor flange (+Y), round gear housing, offset differential with CV joints and
    ribbed rubber boots both sides, breather, oil plugs."""
    m = Model("gb_ev", mats=("bright", "poly"))
    C = (0.58, 0.58, 0.6)
    m.add(lathe([(0.25, 0.0), (0.25, 0.13), (0.23, 0.135), (0.21, 0.125), (0.21, 0.0)], "y", (0, 0, 0.0), 36, sz=0.98), "poly", col=C, tile=0.3, nobevel=True, name="motor_flange")
    m.add(bolts(ring_pts((0, 0.252, 0), 0.115, 10, "y"), 0.006, 0.008, "y"), "bright", col=(0.35, 0.35, 0.37), tile=0.1, nobevel=True, name="flange_bolts")
    m.add(lathe([(0.21, 0.0), (0.21, 0.11), (0.05, 0.12), (0.0, 0.11), (0.0, 0.0)], "y", (0, 0, 0.02), 32), "poly", col=C, tile=0.3, nobevel=True, name="gear_case")
    m.add(lathe([(-0.09, 0.0), (-0.09, 0.09), (-0.07, 0.11), (0.07, 0.11), (0.09, 0.09), (0.09, 0.0)], "x", (0, -0.08, -0.03), 28), "poly", col=C, tile=0.3, nobevel=True, name="diff_case")
    m.add(box((0, -0.03, -0.01), (0.15, 0.12, 0.16), 0.04), "poly", col=C, tile=0.3, bevel=0.003, name="web")
    for sx in (-1, 1):
        boot = lathe([(sx * (0.09 + k * 0.0075), (0.032 if k % 2 == 0 else 0.042) - k * 0.0012) for k in range(9)], "x", (0, -0.08, -0.03), 16)
        m.add(boot, "poly", col=(0.06, 0.06, 0.06), tile=0.1, nobevel=True, name="cv_boot")
        m.add(cyl((sx * 0.157, -0.08, -0.03), 0.022, 0.03, "x", 12), "bright", col=(0.45, 0.45, 0.47), tile=0.1, nobevel=True, name="axle_stub")
    m.add(cyl((0.05, 0.05, 0.13), 0.008, 0.03, "z", 8), "poly", col=(0.1, 0.1, 0.1), tile=0.1, nobevel=True, name="breather")
    m.add(cyl((-0.06, -0.02, -0.125), 0.012, 0.012, "z", 6), "bright", col=(0.3, 0.3, 0.3), tile=0.1, nobevel=True, name="drain_plug")
    m.add(box((0.075, 0.05, 0.03), (0.004, 0.06, 0.03)), "poly", col=(0.85, 0.85, 0.8), tile=0.05, nobevel=True, name="tag")
    return m.finish()


# ================================================================================================ RADIATORS
def _radiator(name, level):
    """level 0: old brass top/bottom tanks, narrow core. 1: plastic side tanks, pressure cap. 2: thick core, side tanks and an
    electric fan in a shroud on the back (-Y)."""
    m = Model(name, mats=("corr", "poly"))
    core_col = (0.55, 0.42, 0.28) if level == 0 else (0.42, 0.42, 0.44)
    cw = 0.36 if level == 0 else 0.40
    ch = 0.32 if level == 0 else 0.40
    cd = 0.03 if level < 2 else 0.04
    core = box((0, 0, 0), (cw, cd, ch))
    m.add(core, "corr", col=core_col, tile=0.05, tv=0.4, uaxis="z", nobevel=True, name="core")
    m.add(join([box((0, sy * (cd / 2 + 0.001), -ch / 2 + 0.02 + i * (ch - 0.04) / 9), (cw, 0.002, 0.004)) for i in range(10) for sy in (-1, 1)]),
          "corr", col=(0.3, 0.3, 0.3) if level else (0.4, 0.3, 0.2), tile=0.2, nobevel=True, name="tubes")
    if level == 0:
        T = (0.55, 0.42, 0.2)
        for sz in (-1, 1):
            m.add(box((0, 0, sz * (ch / 2 + 0.03)), (cw + 0.02, 0.05, 0.06), 0.012), "corr", col=T, tile=0.3, tv=0.3, bevel=0.002, name="tank")
        m.add(cyl((0.12, 0, 0.215), 0.016, 0.02, "z", 12), "corr", col=T, tile=0.1, nobevel=True, name="neck")
        m.add(cyl((0.12, 0, 0.226), 0.022, 0.006, "z", 16), "poly", col=(0.2, 0.2, 0.2), tile=0.1, nobevel=True, name="cap")
        for sx in (-1, 1):
            m.add(box((sx * (cw / 2 + 0.035), 0, 0), (0.05, 0.03, 0.44)), "corr", col=(0.2, 0.2, 0.2), tile=0.2, bevel=0.002, name="side_strap")
        m.add(cyl((-0.12, -0.025, 0.2), 0.016, 0.03, "y", 12), "corr", col=T, tile=0.1, nobevel=True, name="inlet")
        m.add(cyl((0.12, -0.025, -0.2), 0.016, 0.03, "y", 12), "corr", col=T, tile=0.1, nobevel=True, name="outlet")
    else:
        for sx in (-1, 1):
            m.add(box((sx * (cw / 2 + 0.025), 0, 0), (0.05, 0.055, 0.44), 0.01), "poly", col=(0.07, 0.07, 0.08), tile=0.3, bevel=0.002, name="tank")
            m.add(join([box((sx * (cw / 2 + 0.025), 0, -0.18 + i * 0.06), (0.052, 0.057, 0.006)) for i in range(7)]), "poly", col=(0.09, 0.09, 0.1), tile=0.1, nobevel=True, name="tank_ribs")
        m.add(cyl((0.225, 0, 0.215), 0.014, 0.018, "z", 12), "poly", col=(0.07, 0.07, 0.08), tile=0.1, nobevel=True, name="neck")
        m.add(cyl((0.225, 0, 0.22), 0.021, 0.01, "z", 18), "corr", col=(0.75, 0.75, 0.77), tile=0.1, nobevel=True, name="cap")
        m.add(cyl((-0.225, -0.02, 0.15), 0.017, 0.03, "y", 12), "poly", col=(0.07, 0.07, 0.08), tile=0.1, nobevel=True, name="inlet")
        m.add(cyl((0.225, -0.02, -0.15), 0.017, 0.03, "y", 12), "poly", col=(0.07, 0.07, 0.08), tile=0.1, nobevel=True, name="outlet")
        m.add(join([box((0, 0, sz * 0.205), (cw, cd + 0.004, 0.01)) for sz in (-1, 1)]), "poly", col=(0.1, 0.1, 0.1), tile=0.2, nobevel=True, name="frame")
    if level == 2:
        y0 = -cd / 2
        shroud = join(box((0, y0 - 0.003, 0), (0.38, 0.006, 0.38), 0.03),
                      lathe([(y0, 0.17), (y0 - 0.02, 0.17), (y0 - 0.02, 0.163), (y0, 0.163)], "y", (0, 0, 0), 40, closed=True))
        m.add(shroud, "poly", col=(0.08, 0.08, 0.09), tile=0.3, nobevel=True, name="shroud")
        for k in range(7):
            bl = box((0, y0 - 0.012, 0.09), (0.05, 0.004, 0.13), 0.01)
            roty(bl, 12, (0, y0 - 0.012, 0.09))
            rotz(bl, 0, (0, 0, 0))
            roty(bl, 0, (0, 0, 0))
            bl = rotate_y_about_axis(bl, k * 360 / 7, (0, y0 - 0.012, 0))
            m.add(bl, "poly", col=(0.12, 0.12, 0.13), tile=0.1, nobevel=True, name="blade")
        m.add(cyl((0, y0 - 0.022, 0), 0.04, 0.025, "y", 18), "poly", col=(0.15, 0.15, 0.16), tile=0.1, bevel=0.002, name="fan_motor")
        m.add(join([box((sx * 0.1, y0 - 0.02, 0), (0.2, 0.006, 0.012)) for sx in (-1, 1)]), "poly", col=(0.08, 0.08, 0.09), tile=0.1, nobevel=True, name="motor_arms")
    return m.finish()


def rotate_y_about_axis(bm, deg, about):
    return roty(bm, deg, about)


def rad_low():
    return _radiator("rad_low", 0)


def rad_med():
    return _radiator("rad_med", 1)


def rad_high():
    return _radiator("rad_high", 2)


# ================================================================================================ BATTERIES
def bat_small():
    """12 V lead-acid battery: black case with base ledges, grey lid with six cell caps, lead posts with red and black
    covers, carry strap, label."""
    m = Model("bat_small", mats=("poly", "bright"))
    m.add(box((0, 0, -0.012), (0.26, 0.17, 0.175), 0.006), "poly", col=(0.07, 0.07, 0.08), tile=0.2, bevel=0.002, name="case")
    m.add(join([box((0, sy * 0.086, -0.095), (0.24, 0.006, 0.01)) for sy in (-1, 1)]), "poly", col=(0.07, 0.07, 0.08), tile=0.1, nobevel=True, name="ledge")
    m.add(box((0, 0, 0.083), (0.262, 0.172, 0.018), 0.006), "poly", col=(0.32, 0.33, 0.35), tile=0.2, bevel=0.002, name="lid")
    m.add(join([cyl((-0.075 + i * 0.03, 0.0, 0.094), 0.009, 0.006, "z", 10) for i in range(6)]), "poly", col=(0.2, 0.2, 0.21), tile=0.05, nobevel=True, name="cell_caps")
    for sx, c in ((-1, (0.08, 0.08, 0.08)), (1, (0.8, 0.08, 0.06))):
        m.add(lathe([(0.0, 0.01), (0.012, 0.009), (0.012, 0.0)], "z", (sx * 0.1, 0.05, 0.092), 12), "bright", col=(0.48, 0.5, 0.52), tile=0.05, nobevel=True, name="post")
        m.add(lathe([(0.0, 0.018), (0.008, 0.017), (0.014, 0.01), (0.016, 0.0)], "z", (sx * 0.1, 0.05, 0.092), 12), "poly", col=c, tile=0.05, nobevel=True, name="post_cover")
    m.add(tube(bez((-0.09, -0.02, 0.092), (-0.07, -0.02, 0.135), (0.07, -0.02, 0.135), (0.09, -0.02, 0.092), 10), 0.004, 6), "poly", col=(0.1, 0.1, 0.1), tile=0.05, nobevel=True, name="strap")
    m.add(box((0, -0.0855, -0.01), (0.2, 0.002, 0.1)), "poly", col=(0.85, 0.75, 0.15), tile=0.1, nobevel=True, name="label")
    m.add(box((0, -0.0865, 0.02), (0.18, 0.002, 0.02)), "poly", col=(0.1, 0.1, 0.1), tile=0.05, nobevel=True, name="label_band")
    return m.finish()


def bat_large():
    """Heavy battery pack: ribbed steel enclosure with a cooling plate, bolted lid, orange HV connector and cable stub,
    folding handles, vent and warning label."""
    m = Model("bat_large", mats=("steel", "poly"))
    C = (0.35, 0.38, 0.42)
    m.add(box((0, 0, -0.01), (0.25, 0.165, 0.17), 0.012), "poly", col=C, tile=0.25, bevel=0.002, name="enclosure")
    m.add(join([box((-0.1 + i * 0.025, sy * 0.083, -0.015), (0.008, 0.006, 0.14), 0.002) for i in range(9) for sy in (-1, 1)]), "poly", col=C, tile=0.1, bevel=0.001, name="ribs")
    m.add(box((0, 0, -0.098), (0.26, 0.17, 0.006)), "steel", col=(0.6, 0.6, 0.62), tile=0.2, nobevel=True, name="cooling_plate")
    m.add(box((0, 0, 0.08), (0.255, 0.168, 0.012), 0.012), "poly", col=(0.28, 0.3, 0.33), tile=0.2, bevel=0.002, name="lid")
    m.add(bolts([(sx * 0.115, sy * 0.07, 0.088) for sx in (-1, 0, 1) for sy in (-1, 1)], 0.005, 0.004), "steel", col=(0.6, 0.6, 0.62), tile=0.05, nobevel=True, name="lid_bolts")
    m.add(box((0.06, 0.0, 0.094), (0.06, 0.05, 0.018), 0.008), "poly", col=ORANGE, tile=0.1, bevel=0.002, name="hv_connector")
    m.add(tube(bez((0.06, 0.02, 0.103), (0.06, 0.05, 0.1), (0.09, 0.07, 0.1), (0.11, 0.08, 0.095), 6), 0.008, 8), "poly", col=ORANGE, tile=0.1, nobevel=True, name="hv_cable")
    m.add(cyl((-0.07, 0.03, 0.09), 0.012, 0.012, "z", 12), "poly", col=(0.1, 0.1, 0.1), tile=0.05, nobevel=True, name="vent")
    for sx in (-1, 1):
        m.add(tube([(sx * 0.126, -0.04, 0.02), (sx * 0.133, -0.035, 0.035), (sx * 0.133, 0.035, 0.035), (sx * 0.126, 0.04, 0.02)], 0.005, 6), "steel", col=(0.2, 0.2, 0.22), tile=0.05, nobevel=True, name="handle")
    m.add(box((-0.04, -0.0835, 0.02), (0.08, 0.002, 0.05)), "poly", col=(0.95, 0.8, 0.1), tile=0.05, nobevel=True, name="warning")
    return m.finish()


# ================================================================================================ WHEELS
def _wheel(name, dia, width, rim_dia, style):
    """Tyre (axis X) with a blocked tread and a pressed steel rim. style: fiat (chrome hubcap), off (black rim, holes, deep
    blocks), small (plain grey rim)."""
    m = Model(name, mats=("rubber", "poly"))
    R = dia / 2
    rr = rim_dia / 2
    hw = width / 2
    deep = 0.022 if style == "off" else 0.006
    Rc = R - deep                       # carcass radius under the tread
    side = [(-hw * 0.86, rr), (-hw * 0.97, rr + (Rc - rr) * 0.3), (-hw, rr + (Rc - rr) * 0.6), (-hw * 0.95, Rc - 0.012),
            (-hw * 0.8, Rc), (hw * 0.8, Rc), (hw * 0.95, Rc - 0.012), (hw, rr + (Rc - rr) * 0.6), (hw * 0.97, rr + (Rc - rr) * 0.3),
            (hw * 0.86, rr)]
    m.add(lathe(side, "x", (0, 0, 0), 64), "rubber", col=(0.13, 0.13, 0.13), tile=0.15, nobevel=True, name="carcass")
    # tread: three bands of blocks, the outer two offset half a pitch
    nb = 20 if style == "off" else 44
    bands = ((-hw * 0.78, -hw * 0.30, 0.0), (-hw * 0.24, hw * 0.24, 0.5), (hw * 0.30, hw * 0.78, 0.0)) if style != "small" else \
        ((-hw * 0.78, -hw * 0.05, 0.0), (hw * 0.05, hw * 0.78, 0.5))
    duty = 0.55 if style == "off" else 0.78
    for (a, b, ph) in bands:
        def rm(t, ph=ph):
            f = (t * nb / (2 * pi) + ph) % 1.0
            return 1.0 if f < duty else Rc / R
        prof = [(a, Rc - 0.001), (a, R), (b, R), (b, Rc - 0.001)]
        m.add(lathe(prof, "x", (0, 0, 0), nb * (4 if style == "off" else 3), rmod=rm), "rubber", col=(0.12, 0.12, 0.12), tile=0.12, nobevel=True, name="tread")
    # rim: barrel + flanges + offset disc
    RC = (0.08, 0.08, 0.09) if style == "off" else ((0.62, 0.62, 0.64) if style == "small" else (0.85, 0.85, 0.86))
    rim = lathe([(-hw * 0.9, rr + 0.012), (-hw * 0.86, rr + 0.004), (-hw * 0.8, rr - 0.004), (-hw * 0.4, rr - 0.012), (hw * 0.4, rr - 0.012),
                 (hw * 0.8, rr - 0.004), (hw * 0.86, rr + 0.004), (hw * 0.9, rr + 0.012), (hw * 0.9, rr + 0.004), (hw * 0.8, rr - 0.01),
                 (-hw * 0.8, rr - 0.01), (-hw * 0.9, rr + 0.004)], "x", (0, 0, 0), 48, closed=True)
    m.add(rim, "poly", col=RC, tile=0.2, nobevel=True, name="rim")
    xo = hw * 0.25
    disc = lathe([(xo, rr - 0.012), (xo + 0.004, rr * 0.75), (xo + 0.016, rr * 0.55), (xo + 0.016, rr * 0.2), (xo + 0.02, rr * 0.2),
                  (xo + 0.02, rr * 0.55), (xo + 0.008, rr * 0.75), (xo + 0.004, rr - 0.012)], "x", (0, 0, 0), 48, closed=True)
    m.add(disc, "poly", col=RC, tile=0.2, nobevel=True, name="disc")
    if style == "off":
        holes = join([cyl((xo + 0.018, p[1], p[2]), rr * 0.13, 0.004, "x", 12) for p in ring_pts((0, 0, 0), rr * 0.62, 6, "x")])
        m.add(holes, "poly", col=(0.01, 0.01, 0.01), tile=0.05, nobevel=True, name="holes")
    else:
        m.add(join([cyl((xo + 0.018, p[1], p[2]), rr * 0.07, 0.004, "x", 8) for p in ring_pts((0, 0, 0), rr * 0.66, 4, "x", 0.4)]),
              "poly", col=(0.01, 0.02, 0.02), tile=0.05, nobevel=True, name="vent_slots")
    nuts = bolts([(xo + 0.024, p[1], p[2]) for p in ring_pts((0, 0, 0), rr * 0.32, 4, "x")], 0.009, 0.014, "x")
    m.add(nuts, "poly", col=(0.55, 0.55, 0.57), tile=0.05, nobevel=True, name="nuts")
    if style == "fiat":
        cap = lathe([(xo + 0.02, rr * 0.45), (xo + 0.03, rr * 0.44), (xo + 0.045, rr * 0.35), (xo + 0.052, rr * 0.18), (xo + 0.054, 0.0)], "x", (0, 0, 0), 32)
        m.add(cap, "poly", col=(0.95, 0.95, 0.96), tile=0.1, nobevel=True, name="hubcap")
    else:
        m.add(cyl((xo + 0.03, 0, 0), rr * 0.18, 0.02, "x", 16), "poly", col=(0.5, 0.5, 0.52), tile=0.05, nobevel=True, name="hub")
    # valve stem
    m.add(cyl((hw * 0.6, 0, rr - 0.004), 0.004, 0.02, "x", 6), "rubber", col=(0.05, 0.05, 0.05), tile=0.05, nobevel=True, name="valve")
    return m.finish()


def tyre_fiat():
    return _wheel("tyre_fiat", 0.5, 0.19, 0.305, "fiat")


def tyre_off():
    return _wheel("tyre_off", 0.6, 0.24, 0.33, "off")


def tyre_small():
    return _wheel("tyre_small", 0.42, 0.16, 0.254, "small")


# ================================================================================================ INTERIOR / SMALL
def seat_back():
    """Rear bench: pleated fabric cushion and backrest (backrest at -Y = Godot +Z, like the front seat), leatherette bolsters
    and piping, steel frame legs."""
    m = Model("seat_back", mats=("fabric", "leather"))
    F = (0.48, 0.20, 0.16)
    L = (0.20, 0.10, 0.08)
    m.add(box((0, 0.03, -0.155), (0.40, 0.42, 0.11), 0.035), "fabric", col=F, tile=0.25, bevel=0.003, segs=2, name="cushion")
    m.add(join([box((sx * 0.225, 0.03, -0.15), (0.05, 0.44, 0.125), 0.02) for sx in (-1, 1)]), "leather", col=L, tile=0.25, bevel=0.003, segs=2, name="cushion_bolster")
    m.add(join([box((-0.12 + i * 0.08, 0.03, -0.098), (0.006, 0.40, 0.006)) for i in range(4)]), "leather", col=(0.12, 0.06, 0.05), tile=0.1, nobevel=True, name="cushion_pleats")
    back = join(box((0, -0.19, 0.075), (0.40, 0.11, 0.42), 0.035),
                join([box((sx * 0.225, -0.19, 0.075), (0.05, 0.125, 0.43), 0.02) for sx in (-1, 1)]))
    rotx(back, -12, (0, -0.19, -0.13))
    m.add(back, "fabric", col=F, tile=0.25, bevel=0.003, segs=2, name="backrest")
    trim = join([box((sx * 0.225, -0.19, 0.075), (0.052, 0.127, 0.432), 0.02) for sx in (-1, 1)] + [box((0, -0.19, 0.29), (0.5, 0.12, 0.02), 0.01)])
    rotx(trim, -12, (0, -0.19, -0.13))
    m.add(trim, "leather", col=L, tile=0.25, bevel=0.002, name="back_bolster")
    pleats = join([box((-0.12 + i * 0.08, -0.133, 0.075), (0.006, 0.006, 0.38)) for i in range(4)])
    rotx(pleats, -12, (0, -0.19, -0.13))
    m.add(pleats, "leather", col=(0.12, 0.06, 0.05), tile=0.1, nobevel=True, name="back_pleats")
    for sx in (-1, 1):
        m.add(tube([(sx * 0.2, 0.2, -0.21), (sx * 0.2, 0.2, -0.25), (sx * 0.2, -0.15, -0.25), (sx * 0.2, -0.15, -0.21)], 0.01, 8), "leather", col=(0.08, 0.08, 0.08), tile=0.1, nobevel=True, name="frame")
    return m.finish()


def tank_fiat():
    """25 L pressed-steel fuel tank: rounded body with stiffening ribs and a seam flange, filler neck with cap, sender plate
    with wire, outlet pipe and two hold-down straps."""
    m = Model("tank_fiat", mats=("steel", "poly"))
    C = (0.24, 0.27, 0.24)
    body = box((0, 0, 0), (0.56, 0.32, 0.16), 0.05)
    m.add(body, "poly", col=C, tile=0.3, bevel=0.003, segs=2, name="body")
    m.add(box((0, 0, 0.0), (0.58, 0.34, 0.01), 0.055), "steel", col=(0.2, 0.22, 0.2), tile=0.3, bevel=0.001, name="seam")
    m.add(join([box((-0.18 + i * 0.12, 0, 0.08), (0.02, 0.26, 0.004), 0.008) for i in range(4)]), "poly", col=C, tile=0.2, nobevel=True, name="ribs")
    for sx in (-1, 1):
        m.add(box((sx * 0.13, 0, 0), (0.03, 0.325, 0.165), 0.052), "steel", col=(0.12, 0.12, 0.12), tile=0.2, bevel=0.001, name="strap")
    m.add(cyl((0.21, 0.08, 0.09), 0.03, 0.02, "z", 18), "steel", col=C, tile=0.1, nobevel=True, name="neck")
    m.add(lathe([(0.0, 0.034), (0.008, 0.034), (0.012, 0.025), (0.012, 0.0)], "z", (0.21, 0.08, 0.1), 18, rmod=lambda a: 1.0 + 0.05 * (cos(12 * a) > 0)), "poly", col=(0.1, 0.1, 0.1), tile=0.05, nobevel=True, name="cap")
    m.add(cyl((-0.1, -0.05, 0.081), 0.04, 0.006, "z", 20), "steel", col=(0.55, 0.55, 0.57), tile=0.1, nobevel=True, name="sender")
    m.add(bolts(ring_pts((-0.1, -0.05, 0.085), 0.032, 5, "z"), 0.004, 0.004), "steel", col=(0.3, 0.3, 0.3), tile=0.05, nobevel=True, name="sender_bolts")
    m.add(tube(bez((-0.1, -0.05, 0.088), (-0.1, -0.05, 0.1), (-0.18, -0.1, 0.098), (-0.24, -0.13, 0.09), 6), 0.003, 6), "poly", col=(0.7, 0.1, 0.1), tile=0.05, nobevel=True, name="wire")
    m.add(tube([(-0.02, -0.165, -0.04), (-0.02, -0.175, -0.04), (-0.02, -0.175, -0.07)], 0.005, 6), "steel", col=(0.6, 0.6, 0.6), tile=0.05, nobevel=True, name="outlet")
    return m.finish()


def tacho():
    """Round tachometer (dial facing -Y = Godot +Z, towards the driver): black cup, chrome bezel, black face with white
    ticks, red zone, red needle and hub, mounting stud."""
    m = Model("tacho", mats=("poly", "bright"))
    cup = lathe([(0.02, 0.0), (0.02, 0.03), (0.016, 0.04), (0.0, 0.046), (-0.016, 0.047), (-0.016, 0.0)], "y", (0, 0, 0), 32)
    m.add(cup, "poly", col=(0.06, 0.06, 0.06), tile=0.05, nobevel=True, name="cup")
    m.add(lathe([(-0.016, 0.043), (-0.024, 0.044), (-0.025, 0.048), (-0.022, 0.05), (-0.014, 0.05), (-0.016, 0.047)], "y", (0, 0, 0), 40, closed=True), "bright", col=(0.92, 0.92, 0.94), tile=0.05, nobevel=True, name="bezel")
    m.add(cyl((0, -0.0165, 0), 0.0435, 0.001, "y", 40), "poly", col=(0.03, 0.03, 0.03), tile=0.05, nobevel=True, name="face")
    ticks = []
    red = []
    for k in range(41):
        a = radians(-135 + 270 * k / 40)
        major = k % 5 == 0
        L = 0.007 if major else 0.0035
        w = 0.0016 if major else 0.0008
        r0 = 0.038 - L / 2
        t = box((0, -0.0178, r0), (w, 0.0015, L))
        roty(t, -(-135 + 270 * k / 40), (0, 0, 0))
        (red if k >= 33 else ticks).append(t)
    m.add(join(ticks), "poly", col=(0.95, 0.95, 0.95), tile=0.02, nobevel=True, name="ticks")
    m.add(join(red), "poly", col=(0.9, 0.08, 0.05), tile=0.02, nobevel=True, name="red_ticks")
    needle = prism([(-0.0015, -0.006), (0.0015, -0.006), (0.0004, 0.032), (-0.0004, 0.032)], -0.0195, -0.0185, "xz")
    roty(needle, 40, (0, 0, 0))
    m.add(needle, "poly", col=(0.95, 0.15, 0.05), tile=0.02, nobevel=True, name="needle")
    m.add(cyl((0, -0.0195, 0), 0.0045, 0.003, "y", 12), "poly", col=(0.15, 0.15, 0.15), tile=0.02, nobevel=True, name="hub")
    m.add(cyl((0, 0.023, 0), 0.006, 0.006, "y", 8), "bright", col=(0.6, 0.6, 0.6), tile=0.02, nobevel=True, name="stud")
    return m.finish()


def coolcan():
    """5 L coolant jug: green HDPE body with a moulded handle (through-hole), shoulder, neck and ribbed cap, level window
    and label."""
    m = Model("coolcan", mats=("poly", "poly_s"))
    G = (0.12, 0.62, 0.3)
    rings = []
    for (z, w, d, r) in ((-0.14, 0.2, 0.12, 0.02), (-0.135, 0.215, 0.135, 0.025), (0.06, 0.215, 0.135, 0.025), (0.09, 0.205, 0.13, 0.03),
                         (0.11, 0.18, 0.12, 0.035)):
        rings.append(rrect(V((0, 0, z)), V((1, 0, 0)), V((0, 1, 0)), w, d, r, 3))
    body = loft(rings)
    hole = box((-0.045, 0, 0.065), (0.07, 0.2, 0.06), 0.012)
    m.add(body, "poly", col=G, tile=0.15, cut=[hole], bevel=0.002, name="body")
    m.add(box((-0.045, 0, 0.125), (0.13, 0.03, 0.03), 0.01), "poly", col=G, tile=0.1, bevel=0.002, name="handle")
    m.add(cyl((0.06, 0, 0.12), 0.02, 0.03, "z", 16), "poly", col=G, tile=0.05, nobevel=True, name="neck")
    m.add(lathe([(0.0, 0.025), (0.018, 0.025), (0.022, 0.02), (0.022, 0.0)], "z", (0.06, 0, 0.118), 18, rmod=lambda a: 1.0 + 0.05 * (cos(16 * a) > 0)), "poly_s", col=(0.9, 0.85, 0.1), tile=0.05, nobevel=True, name="cap")
    m.add(box((0.0, -0.0685, -0.04), (0.15, 0.002, 0.1)), "poly_s", col=(0.95, 0.95, 0.92), tile=0.1, nobevel=True, name="label")
    m.add(box((0.0, -0.0695, -0.04), (0.12, 0.002, 0.02)), "poly_s", col=(0.1, 0.4, 0.75), tile=0.05, nobevel=True, name="label_band")
    m.add(box((0.095, -0.0685, -0.03), (0.012, 0.002, 0.16)), "poly_s", col=(0.25, 0.7, 0.4), tile=0.05, nobevel=True, name="level_window")
    return m.finish()


# ================================================================================================ DETAIL PASS (older props)
def eng_fiat650():
    """Fiat 126p 650 cc air-cooled twin: alloy crankcase and sump, two finned iron cylinders and finned heads, black cooling
    shroud with the round fan housing and alternator on -X, round air filter and carburettor on top, distributor, oil filler,
    rear silencer and the exhaust pipes."""
    m = Model("eng_fiat650", mats=("steel", "poly"))
    BL = (0.1, 0.1, 0.11)
    m.add(box((0.03, 0, -0.1), (0.3, 0.3, 0.16), 0.03), "poly", col=ALU, tile=0.3, bevel=0.003, name="crankcase")
    m.add(box((0.03, 0, -0.19), (0.24, 0.26, 0.04), 0.02), "poly", col=(0.62, 0.62, 0.6), tile=0.3, bevel=0.002, name="sump")
    m.add(join([box((0.03 + i * 0.05 - 0.1, 0, -0.213), (0.012, 0.22, 0.01)) for i in range(5)]), "poly", col=(0.62, 0.62, 0.6), tile=0.1, nobevel=True, name="sump_fins")
    for y in (-0.06, 0.06):
        prof = []
        for k in range(10):
            z = -0.02 + k * 0.012
            prof += [(z, 0.052), (z + 0.003, 0.068), (z + 0.007, 0.068), (z + 0.01, 0.052)]
        m.add(lathe(prof, "z", (0.03, y, 0), 18), "steel", col=(0.3, 0.3, 0.32), tile=0.15, nobevel=True, name="cylinder")
        m.add(box((0.03, y, 0.12), (0.12, 0.11, 0.04), 0.012), "poly", col=ALU, tile=0.2, bevel=0.002, name="head")
        m.add(join([box((0.03, y, 0.1 + k * 0.012), (0.13, 0.115, 0.004)) for k in range(3)]), "poly", col=ALU, tile=0.1, nobevel=True, name="head_fins")
        m.add(cyl((0.1, y, 0.12), 0.007, 0.03, "x", 8), "poly", col=(0.92, 0.92, 0.9), tile=0.05, nobevel=True, name="plug")
        m.add(tube(bez((0.115, y, 0.12), (0.15, y, 0.12), (0.15, 0.0, 0.17), (0.1, 0.0, 0.18), 6), 0.004, 6), "poly", col=(0.08, 0.08, 0.08), tile=0.05, nobevel=True, name="lead")
        m.add(tube(bez((0.03, y, 0.1), (0.03, y * 1.6, 0.05), (0.06, y * 2.6, -0.02), (0.12, y * 2.9, -0.1), 6), 0.016, 8), "steel", col=RUST, tile=0.1, nobevel=True, name="ex_pipe")
    shroud = join(box((-0.13, 0, 0.02), (0.06, 0.32, 0.26), 0.03), box((-0.05, 0, 0.15), (0.16, 0.3, 0.03), 0.01))
    m.add(shroud, "poly", col=BL, tile=0.3, bevel=0.003, name="shroud")
    m.add(lathe([(-0.16, 0.0), (-0.16, 0.12), (-0.2, 0.125), (-0.21, 0.12), (-0.21, 0.0)], "x", (0, 0, 0.0), 32), "poly", col=BL, tile=0.3, nobevel=True, name="fan_housing")
    m.add(join([box((-0.212, 0, 0), (0.004, 0.2, 0.008)) for _ in range(1)] + [rotx(box((-0.212, 0, 0), (0.004, 0.2, 0.008)), a, (0, 0, 0)) for a in (30, 60, 90, 120, 150)]), "poly", col=(0.05, 0.05, 0.05), tile=0.05, nobevel=True, name="grille")
    m.add(cyl((-0.23, 0, 0), 0.055, 0.04, "x", 18), "steel", col=(0.6, 0.6, 0.6), tile=0.1, nobevel=True, name="alternator")
    m.add(lathe([(-0.25, 0.0), (-0.25, 0.04), (-0.245, 0.045), (-0.235, 0.045), (-0.235, 0.0)], "x", (0, 0, 0), 16), "steel", col=(0.4, 0.4, 0.42), tile=0.05, nobevel=True, name="pulley")
    m.add(cyl((0.0, 0, 0.185), 0.03, 0.04, "z", 14), "steel", col=(0.65, 0.62, 0.5), tile=0.1, bevel=0.002, name="carb")
    m.add(lathe([(0.205, 0.0), (0.205, 0.1), (0.21, 0.105), (0.235, 0.105), (0.24, 0.1), (0.24, 0.0)], "z", (0.0, 0, 0), 28), "poly", col=BL, tile=0.3, nobevel=True, name="air_filter")
    m.add(lathe([(0.241, 0.02), (0.247, 0.015), (0.247, 0.0)], "z", (0.0, 0, 0), 8), "steel", col=(0.8, 0.8, 0.82), tile=0.05, nobevel=True, name="wing_nut")
    m.add(cyl((0.12, 0.0, 0.19), 0.022, 0.05, "z", 12), "poly", col=(0.12, 0.12, 0.12), tile=0.05, bevel=0.002, name="distributor")
    m.add(cyl((0.17, -0.1, -0.02), 0.02, 0.05, "z", 12), "poly", col=(0.85, 0.7, 0.1), tile=0.05, bevel=0.002, name="oil_filler")
    m.add(lathe([(-0.19, 0.0), (-0.19, 0.045), (-0.17, 0.055), (0.17, 0.055), (0.19, 0.045), (0.19, 0.0)], "y", (0.16, 0, -0.14), 18), "steel", col=RUST, tile=0.2, nobevel=True, name="silencer")
    m.add(tube([(0.16, -0.19, -0.14), (0.16, -0.24, -0.15)], 0.014, 8), "steel", col=RUST, tile=0.05, nobevel=True, name="tailpipe")
    return m.finish()


def seat_front():
    """Front bucket seat (backrest at -Y = Godot +Z): pleated fabric insert, leatherette bolsters and trim, reclined back
    with a headrest, steel runners and the recline lever."""
    m = Model("seat_front", mats=("fabric", "leather"))
    F = (0.48, 0.20, 0.16)
    L = (0.20, 0.10, 0.08)
    m.add(box((0, 0.04, -0.16), (0.36, 0.40, 0.09), 0.035), "fabric", col=F, tile=0.25, bevel=0.003, segs=2, name="cushion")
    m.add(join([box((sx * 0.2, 0.04, -0.15), (0.06, 0.42, 0.12), 0.025) for sx in (-1, 1)]), "leather", col=L, tile=0.25, bevel=0.003, segs=2, name="cushion_bolster")
    m.add(join([box((-0.09 + i * 0.06, 0.04, -0.113), (0.005, 0.38, 0.005)) for i in range(4)]), "leather", col=(0.12, 0.06, 0.05), tile=0.1, nobevel=True, name="pleats")
    back = box((0, -0.18, 0.06), (0.34, 0.09, 0.38), 0.035)
    bol = join([box((sx * 0.2, -0.18, 0.06), (0.06, 0.11, 0.39), 0.025) for sx in (-1, 1)])
    hr = box((0, -0.19, 0.31), (0.24, 0.07, 0.11), 0.03)
    rotx(back, -10, (0, -0.18, -0.14)); rotx(bol, -10, (0, -0.18, -0.14)); rotx(hr, -10, (0, -0.18, -0.14))
    m.add(back, "fabric", col=F, tile=0.25, bevel=0.003, segs=2, name="backrest")
    m.add(join(bol, hr), "leather", col=L, tile=0.25, bevel=0.003, segs=2, name="back_bolster")
    pl = join([box((-0.09 + i * 0.06, -0.133, 0.06), (0.005, 0.005, 0.34)) for i in range(4)])
    rotx(pl, -10, (0, -0.18, -0.14))
    m.add(pl, "leather", col=(0.12, 0.06, 0.05), tile=0.1, nobevel=True, name="back_pleats")
    for sx in (-1, 1):
        m.add(box((sx * 0.17, 0.0, -0.255), (0.03, 0.48, 0.02), 0.005), "leather", col=(0.08, 0.08, 0.08), tile=0.1, bevel=0.001, name="runner")
        m.add(join([box((sx * 0.17, y, -0.225), (0.02, 0.02, 0.05)) for y in (-0.15, 0.18)]), "leather", col=(0.08, 0.08, 0.08), tile=0.05, nobevel=True, name="leg")
    m.add(tube([(0.235, -0.12, -0.13), (0.245, -0.05, -0.14), (0.245, 0.0, -0.15)], 0.007, 6), "leather", col=(0.05, 0.05, 0.05), tile=0.05, nobevel=True, name="lever")
    return m.finish()


def gascan():
    """20 L-style jerry can, red paint: body with the X pressings and centre seam, three top handles, spout with a hinged
    cap and lever, breather."""
    m = Model("gascan", mats=("poly", "steel"))
    R = (0.72, 0.08, 0.06)
    m.add(box((0, 0, -0.035), (0.34, 0.15, 0.37), 0.03), "poly", col=R, tile=0.3, bevel=0.004, segs=2, name="body")
    m.add(box((0, 0, -0.035), (0.35, 0.012, 0.38), 0.03), "poly", col=(0.6, 0.06, 0.05), tile=0.3, bevel=0.001, name="seam")
    for sy in (-1, 1):
        for a in (40, -40):
            x = box((0, sy * 0.076, -0.035), (0.03, 0.006, 0.4))
            roty(x, a, (0, sy * 0.076, -0.035))
            m.add(x, "poly", col=(0.62, 0.06, 0.05), tile=0.1, nobevel=True, name="x_press")
        m.add(box((0, sy * 0.076, -0.035), (0.29, 0.004, 0.32), 0.02), "poly", col=(0.66, 0.07, 0.05), tile=0.2, nobevel=True, name="panel")
    for x in (-0.1, 0.0, 0.1):
        m.add(join(box((x, 0, 0.185), (0.026, 0.024, 0.06), 0.008), box((x, 0, 0.21), (0.03, 0.03, 0.012), 0.005)), "poly", col=R, tile=0.1, bevel=0.002, name="handle")
    m.add(box((0, 0, 0.21), (0.24, 0.03, 0.012), 0.005), "poly", col=R, tile=0.1, bevel=0.002, name="handle_bar")
    m.add(cyl((0.135, 0, 0.17), 0.022, 0.04, "z", 16), "steel", col=(0.55, 0.55, 0.57), tile=0.05, nobevel=True, name="neck")
    m.add(lathe([(0.19, 0.0), (0.19, 0.027), (0.2, 0.027), (0.205, 0.02), (0.205, 0.0)], "z", (0.135, 0, 0), 16), "poly", col=R, tile=0.05, nobevel=True, name="cap")
    m.add(tube([(0.11, 0, 0.2), (0.09, 0, 0.215), (0.06, 0, 0.215)], 0.004, 6), "steel", col=(0.55, 0.55, 0.57), tile=0.05, nobevel=True, name="lever")
    m.add(cyl((-0.14, 0, 0.16), 0.008, 0.01, "z", 8), "steel", col=(0.4, 0.4, 0.42), tile=0.05, nobevel=True, name="breather")
    return m.finish()


def oilcan():
    """5 L engine oil bottle, yellow HDPE: shouldered body with a moulded grip and through-hole, offset neck and black cap,
    graduated level window and a two-tone label."""
    m = Model("oilcan", mats=("poly", "poly_s"))
    Y = (0.9, 0.72, 0.08)
    rings = []
    for (z, w, d, r) in ((-0.14, 0.2, 0.12, 0.02), (-0.135, 0.215, 0.135, 0.025), (0.05, 0.215, 0.135, 0.03), (0.09, 0.2, 0.125, 0.035),
                         (0.105, 0.17, 0.11, 0.04)):
        rings.append(rrect(V((0, 0, z)), V((1, 0, 0)), V((0, 1, 0)), w, d, r, 3))
    body = loft(rings)
    m.add(body, "poly", col=Y, tile=0.15, cut=[box((0.05, 0, 0.06), (0.06, 0.2, 0.05), 0.012)], bevel=0.002, name="body")
    m.add(box((0.05, 0, 0.115), (0.12, 0.028, 0.03), 0.01), "poly", col=Y, tile=0.1, bevel=0.002, name="grip")
    m.add(cyl((-0.065, 0, 0.115), 0.019, 0.025, "z", 16), "poly", col=Y, tile=0.05, nobevel=True, name="neck")
    m.add(lathe([(0.0, 0.024), (0.022, 0.024), (0.026, 0.019), (0.026, 0.0)], "z", (-0.065, 0, 0.114), 18, rmod=lambda a: 1.0 + 0.05 * (cos(16 * a) > 0)), "poly_s", col=(0.06, 0.06, 0.06), tile=0.05, nobevel=True, name="cap")
    m.add(box((0.0, -0.0685, -0.04), (0.16, 0.002, 0.11)), "poly_s", col=(0.1, 0.1, 0.12), tile=0.1, nobevel=True, name="label")
    m.add(box((0.0, -0.0695, -0.01), (0.14, 0.002, 0.025)), "poly_s", col=(0.85, 0.1, 0.08), tile=0.05, nobevel=True, name="label_band")
    m.add(box((-0.095, -0.0685, -0.03), (0.012, 0.002, 0.17)), "poly_s", col=(0.95, 0.85, 0.4), tile=0.05, nobevel=True, name="level_window")
    m.add(join([box((-0.095, -0.0695, -0.1 + k * 0.035), (0.016, 0.002, 0.002)) for k in range(5)]), "poly_s", col=(0.1, 0.1, 0.1), tile=0.02, nobevel=True, name="level_marks")
    return m.finish()


def bigcan():
    """200 L-style steel drum (blue paint, axis Z): rolled chimes top and bottom, two rolling hoops, lid with a 2" and a
    3/4" bung, worn paint at the hoops and a stencil band."""
    m = Model("bigcan", mats=("poly", "steel"))
    B = (0.12, 0.25, 0.55)
    prof = [(-0.4, 0.0), (-0.39, 0.235), (-0.385, 0.24), (-0.395, 0.25), (-0.38, 0.25), (-0.37, 0.24)]
    for zc in (-0.13, 0.13):
        prof += [(zc - 0.02, 0.24), (zc - 0.01, 0.252), (zc + 0.01, 0.252), (zc + 0.02, 0.24)]
    prof += [(0.37, 0.24), (0.38, 0.25), (0.395, 0.25), (0.385, 0.24), (0.39, 0.235), (0.39, 0.0)]
    m.add(lathe(prof, "z", (0, 0, 0), 40), "poly", col=B, tile=0.4, nobevel=True, name="drum")
    for zc in (-0.13, 0.13, -0.39, 0.39):
        m.add(lathe([(zc - 0.006, 0.247), (zc - 0.006, 0.2525), (zc + 0.006, 0.2525), (zc + 0.006, 0.247)], "z", (0, 0, 0), 40, closed=True), "steel", col=(0.5, 0.5, 0.52), tile=0.2, nobevel=True, name="wear")
    m.add(lathe([(0.0, 0.2405), (0.0, 0.2415), (0.08, 0.2415), (0.08, 0.2405)], "z", (0, 0, -0.05), 40, closed=True, rmod=lambda a: 1.0 if a < 2.0 else 0.0) if False else
          lathe([(-0.06, 0.2405), (-0.06, 0.2415), (0.04, 0.2415), (0.04, 0.2405)], "z", (0, 0, 0), 40, closed=True), "poly", col=(0.9, 0.9, 0.88), tile=0.2, nobevel=True, name="stencil_band")
    for (x, y, r) in ((0.15, 0.04, 0.03), (-0.14, -0.06, 0.016)):
        m.add(lathe([(0.39, r * 1.3), (0.398, r * 1.3), (0.4, r), (0.4, 0.0)], "z", (x, y, 0), 8 if r > 0.02 else 6), "steel", col=(0.55, 0.55, 0.57), tile=0.05, nobevel=True, name="bung")
    return m.finish()


def spout():
    """Flexible fuel spout (along Y): bayonet fitting with two lugs and a seal, corrugated flexible hose, rigid metal tube
    and a nozzle with a breather tube."""
    m = Model("spout", mats=("steel", "poly"))
    m.add(lathe([(-0.15, 0.0), (-0.15, 0.024), (-0.135, 0.025), (-0.12, 0.02), (-0.12, 0.0)], "y", (0, 0, 0), 18), "steel", col=(0.6, 0.6, 0.62), tile=0.05, nobevel=True, name="fitting")
    m.add(join([box((sx * 0.025, -0.14, 0), (0.008, 0.012, 0.01)) for sx in (-1, 1)]), "steel", col=(0.5, 0.5, 0.52), tile=0.02, nobevel=True, name="lugs")
    prof = [(-0.12, 0.0), (-0.12, 0.013)]
    for k in range(18):
        y = -0.12 + k * 0.007
        prof += [(y + 0.0035, 0.016), (y + 0.007, 0.013)]
    prof += [(prof[-1][0], 0.0)]
    m.add(lathe(prof, "y", (0, 0, 0), 12), "poly", col=(0.12, 0.12, 0.12), tile=0.05, nobevel=True, name="flex")
    m.add(cyl((0, 0.06, 0), 0.011, 0.12, "y", 12), "steel", col=(0.7, 0.7, 0.72), tile=0.05, nobevel=True, name="tube")
    m.add(lathe([(0.12, 0.011), (0.135, 0.009), (0.15, 0.007), (0.15, 0.0)], "y", (0, 0, 0), 12), "steel", col=(0.7, 0.7, 0.72), tile=0.05, nobevel=True, name="nozzle")
    m.add(cyl((0, 0.02, 0.013), 0.003, 0.18, "y", 6), "poly", col=(0.2, 0.2, 0.2), tile=0.05, nobevel=True, name="breather")
    return m.finish()


ALL = list(SIZES.keys())


def build_all(only=None):
    out = {}
    for n in (only or ALL):
        ob = globals()[n]()
        fit(ob, SIZES[n])
        bw.export(n)
        out[n] = bw.INFO[n]
        print("built %-13s %5d tris  fit %s" % (n, bw.INFO[n]["tris"], bw.INFO[n]["fit_scale"]))
    with open(HERE + "/export/parts_info.json", "w") as f:
        json.dump({k: {"tris": v["tris"], "fit_scale": v["fit_scale"], "size": v["size"]} for k, v in out.items()}, f, indent=1)
    return out


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    build_all(argv or None)
    bpy.ops.wm.save_as_mainfile(filepath=HERE + "/forrest_car_parts.blend")
