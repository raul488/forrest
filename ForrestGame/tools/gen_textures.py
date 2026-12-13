#!/usr/bin/env python3
"""Generates the procedural sprite / noise textures used by the outdoor world into assets/textures/*.png.
Needs numpy + Pillow.  Deterministic (fixed seeds).  Usage: python3 tools/gen_textures.py [out_dir]
Derived textures (terr_forest_*) are composites of ambientCG CC0 maps (Ground037 + ScatteredLeaves009)."""
import math, random, sys, pathlib
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "assets" / "textures"

# ------------------------------------------------------------------ tileable noise helpers
def lowpass_noise(n, cutoff, rng):
    white = rng.standard_normal((n, n))
    F = np.fft.fft2(white)
    f = np.fft.fftfreq(n) * n
    r2 = f[None, :] ** 2 + f[:, None] ** 2
    F *= np.exp(-r2 / (cutoff * cutoff))
    out = np.real(np.fft.ifft2(F))
    return (out - out.mean()) / (out.std() + 1e-9)

def fbm(n, cycles, octaves, seed, gain=0.5):
    rng = np.random.default_rng(seed)
    out = np.zeros((n, n))
    amp = 1.0
    tot = 0.0
    for o in range(octaves):
        out += amp * lowpass_noise(n, cycles * (2 ** o), rng)
        tot += amp
        amp *= gain
    out /= tot
    return (out - out.mean()) / (out.std() + 1e-9)

def to01(a, k=2.2):
    return np.clip(0.5 + a / k, 0.0, 1.0)

def save_rgb(path, arr):
    Image.fromarray((np.clip(arr, 0, 1) * 255 + 0.5).astype(np.uint8), "RGB").save(path)

def height_to_normal(h, strength, wrap=True):
    dx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * 0.5
    dy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * 0.5
    nx = -dx * strength
    ny = dy * strength          # image rows grow downwards; OpenGL +Y is up
    nz = np.ones_like(h)
    l = np.sqrt(nx * nx + ny * ny + nz * nz)
    return np.stack([nx / l, ny / l, nz / l], -1) * 0.5 + 0.5

def load(name):
    return np.asarray(Image.open(OUT / name).convert("RGB"), dtype=np.float32) / 255.0

# ------------------------------------------------------------------ noise / water / terrain composites
def gen_macro():
    n = 512
    r = fbm(n, 3, 4, 11)
    g = fbm(n, 9, 4, 12)
    b = fbm(n, 28, 3, 13)
    save_rgb(OUT / "noise_macro.png", np.stack([to01(r), to01(g), to01(b)], -1))

def gen_water():
    n = 512
    h = fbm(n, 6, 5, 21, 0.55)
    save_rgb(OUT / "water_normal.png", height_to_normal(h, 1.1))

def gen_forest_floor():
    """Ground037 (mossy duff) mixed with ScatteredLeaves009 through a tileable mask -> one forest-floor map."""
    a = load("Ground037_color.jpg")
    b = load("ScatteredLeaves009_color.jpg")
    an = load("Ground037_normal.jpg")
    bn = load("ScatteredLeaves009_normal.jpg")
    n = a.shape[0]
    m = to01(fbm(n, 2.4, 3, 31), 1.8)
    m = np.clip((m - 0.42) * 3.2, 0, 1)[..., None]
    ma = a.reshape(-1, 3).mean(0)
    mb = b.reshape(-1, 3).mean(0)
    mean = np.array([0.55, 0.48, 0.28], dtype=np.float32)
    ca = a / ma * mean
    cb = b / mb * mean * np.array([1.0, 0.92, 0.80], dtype=np.float32) * 0.96   # litter a little browner
    col = ca * (1 - m) + cb * m
    nxy = (an[..., :2] - 0.5) * (1 - m) + (bn[..., :2] - 0.5) * m
    nz = np.sqrt(np.maximum(0, 1 - (nxy ** 2).sum(-1, keepdims=True)))
    nrm = np.concatenate([nxy + 0.5, nz * 0.5 + 0.5], -1)
    save_rgb(OUT / "terr_forest_color.png", col)
    save_rgb(OUT / "terr_forest_normal.png", nrm)

# ------------------------------------------------------------------ sprite canvas
class Canvas:
    def __init__(self, size=512, ss=3):
        self.size, self.ss = size, ss
        self.img = Image.new("RGBA", (size * ss, size * ss), (0, 0, 0, 0))
        self.d = ImageDraw.Draw(self.img)

    def P(self, x, y):
        return (x * self.ss, y * self.ss)

    def poly(self, pts, col):
        self.d.polygon([self.P(*p) for p in pts], fill=tuple(int(c) for c in col) + (255,))

    def line(self, a, b, w, col):
        ax, ay = a; bx, by = b
        dx, dy = bx - ax, by - ay
        l = math.hypot(dx, dy) + 1e-6
        nx, ny = -dy / l * w * 0.5, dx / l * w * 0.5
        self.poly([(ax + nx, ay + ny), (bx + nx, by + ny), (bx - nx, by - ny), (ax - nx, ay - ny)], col)

    def tapered(self, a, b, w0, w1, col):
        ax, ay = a; bx, by = b
        dx, dy = bx - ax, by - ay
        l = math.hypot(dx, dy) + 1e-6
        nx, ny = -dy / l, dx / l
        self.poly([(ax + nx * w0 * .5, ay + ny * w0 * .5), (bx + nx * w1 * .5, by + ny * w1 * .5),
                   (bx - nx * w1 * .5, by - ny * w1 * .5), (ax - nx * w0 * .5, ay - ny * w0 * .5)], col)

    def blade(self, p0, p1, p2, w0, c0, c1, steps=14):
        """Quadratic-bezier blade tapering to a point, colour gradient c0 -> c1."""
        pts = []
        for i in range(steps + 1):
            t = i / steps
            x = (1 - t) ** 2 * p0[0] + 2 * (1 - t) * t * p1[0] + t * t * p2[0]
            y = (1 - t) ** 2 * p0[1] + 2 * (1 - t) * t * p1[1] + t * t * p2[1]
            pts.append((x, y))
        for i in range(steps):
            t0, t1 = i / steps, (i + 1) / steps
            w_a = w0 * (1 - t0 ** 1.4)
            w_b = w0 * (1 - t1 ** 1.4)
            col = [c0[k] + (c1[k] - c0[k]) * (t0 + t1) * 0.5 for k in range(3)]
            self.tapered(pts[i], pts[i + 1], w_a, max(w_b, 0.4), col)

    def leaf(self, cx, cy, ang, length, width, col, rib=None):
        n = 12
        left, right = [], []
        ca, sa = math.cos(ang), math.sin(ang)
        for i in range(n + 1):
            t = i / n
            w = width * 0.5 * math.sin(math.pi * t ** 0.75) * (1 - 0.15 * t)
            x = t * length
            left.append((cx + ca * x - sa * w, cy + sa * x + ca * w))
            right.append((cx + ca * x + sa * w, cy + sa * x - ca * w))
        self.poly(left + right[::-1], col)
        if rib is not None:
            self.line((cx, cy), (cx + ca * length * 0.92, cy + sa * length * 0.92), max(1.2, width * 0.06), rib)

    def ellipse(self, cx, cy, rx, ry, col):
        s = self.ss
        self.d.ellipse([(cx - rx) * s, (cy - ry) * s, (cx + rx) * s, (cy + ry) * s], fill=tuple(int(c) for c in col) + (255,))

    def finish(self, name):
        a = np.asarray(self.img, dtype=np.float32) / 255.0
        s, ss = self.size, self.ss
        pm = a[..., :3] * a[..., 3:4]
        pm = pm.reshape(s, ss, s, ss, 3).mean((1, 3))
        al = a[..., 3].reshape(s, ss, s, ss).mean((1, 3))
        rgb = pm / np.maximum(al[..., None], 1e-4)
        # bleed colour outwards so mip levels / bilinear never pick up black fringes
        known = Image.fromarray((np.clip(pm, 0, 1) * 255).astype(np.uint8), "RGB")
        alpha_img = Image.fromarray((np.clip(al, 0, 1) * 255).astype(np.uint8), "L")
        for r in (3, 10, 28):
            kb = np.asarray(known.filter(ImageFilter.GaussianBlur(r)), dtype=np.float32) / 255.0
            ab = np.asarray(alpha_img.filter(ImageFilter.GaussianBlur(r)), dtype=np.float32) / 255.0
            fill = kb / np.maximum(ab[..., None], 1e-4)
            need = (al < 0.05)[..., None] & (ab[..., None] > 1e-3)
            rgb = np.where(need, fill, rgb)
        rgb = np.where((al < 0.05)[..., None] & ~np.isfinite(rgb), 0.2, rgb)
        out = np.concatenate([np.clip(rgb, 0, 1), al[..., None]], -1)
        Image.fromarray((out * 255 + 0.5).astype(np.uint8), "RGBA").save(OUT / name)

def jitter(c, rnd, amt):
    k = 1 + rnd.uniform(-amt, amt)
    return [max(0, min(255, v * k)) for v in c]

def mix(a, b, t):
    return [a[i] + (b[i] - a[i]) * t for i in range(3)]

# ------------------------------------------------------------------ foliage sprites
def gen_pine_spray():
    """Pine bough along +x (base left): twigs carry fascicles (fans) of thin needles; drawn at 1024 so single needles are ~5 mm."""
    rnd = random.Random(5)
    S = 1024
    cv = Canvas(S, 2)
    twig_col = [74, 50, 34]
    def twig(t):
        return (30 + 850 * t, 512 + 30 * math.sin(t * 2.6 + 0.4) * (0.4 + t))
    def fascicle(base, direction, length, n, t_new, dark):
        for _ in range(n):
            ang = direction + rnd.uniform(-0.62, 0.62)
            L = length * rnd.uniform(0.6, 1.0)
            tip = (base[0] + math.cos(ang) * L, base[1] + math.sin(ang) * L)
            col = jitter([24, 62, 32], rnd, 0.3)
            col = mix(col, [88, 128, 52], t_new * 0.7)
            if dark:
                col = [c * 0.55 for c in col]
            cv.tapered((base[0] + rnd.uniform(-1.5, 1.5), base[1] + rnd.uniform(-1.5, 1.5)), tip, 3.0, 0.7, col)
    sides = []
    for i in range(30):
        t = 0.03 + i * 0.032
        for s in (-1, 1):
            b = twig(t)
            ang = s * math.radians(rnd.uniform(50, 66))
            Ls = (330 - 240 * t) * rnd.uniform(0.8, 1.1)
            sides.append((b, ang, Ls, t))
    for dark in (True, False):
        for b, ang, Ls, t in sides:
            nt = int(Ls / 15)
            for k in range(nt):
                u = (k + 1.0) / (nt + 1)
                p = (b[0] + math.cos(ang) * Ls * u, b[1] + math.sin(ang) * Ls * u)
                fl = 62 * (1 - 0.45 * u) + 14
                for side in (-1, 1):
                    fascicle(p, ang + side * math.radians(rnd.uniform(40, 70)) * (1 - 0.3 * u), fl, 5, t, dark)
                if k == nt - 1:
                    fascicle(p, ang, fl * 1.1, 8, t, dark)
            if not dark:
                cv.tapered(b, (b[0] + math.cos(ang) * Ls, b[1] + math.sin(ang) * Ls), 4.5, 1.2, twig_col)
        for i in range(70):
            t = 0.02 + 0.98 * i / 70
            b = twig(t)
            for side in (-1, 1):
                fascicle(b, side * math.radians(rnd.uniform(35, 75)), 78 - 38 * t, 6, t, dark)
    for i in range(60):
        a = twig(i / 60.0); b = twig((i + 1) / 60.0)
        cv.tapered(a, b, 8 * (1 - i / 80.0), 7.5 * (1 - (i + 1) / 80.0), twig_col)
    fascicle(twig(1.0), 0.0, 80, 22, 1.0, False)
    cv.finish("fol_pine_spray.png")

def gen_leaf_cluster():
    rnd = random.Random(9)
    cv = Canvas(512, 3)
    cx = cy = 256
    # twig skeleton
    leaves = []
    for k in range(110):
        r = 160 * math.sqrt(rnd.random())
        a = rnd.uniform(0, math.tau)
        x, y = cx + math.cos(a) * r, cy + math.sin(a) * r * 0.92
        ang = a + rnd.uniform(-0.9, 0.9)
        L = rnd.uniform(70, 100) * (1.0 - 0.15 * r / 160)
        leaves.append((x, y, ang, L, r))
    leaves.sort(key=lambda l: -l[4])
    for _ in range(9):
        a = rnd.uniform(0, math.tau)
        cv.tapered((cx, cy), (cx + math.cos(a) * 150, cy + math.sin(a) * 140), 7, 2, [72, 52, 36])
    for x, y, ang, L, r in leaves:
        shade = 0.62 + 0.55 * (r / 160) ** 0.8
        base = jitter([66, 112, 34], rnd, 0.22)
        base = mix(base, [120, 140, 40], rnd.random() * 0.25)
        col = [c * shade for c in base]
        cv.line((cx + (x - cx) * 0.7, cy + (y - cy) * 0.7), (x, y), 3.0, [72, 52, 36])
        cv.leaf(x, y, ang, L, L * rnd.uniform(0.42, 0.55), col, rib=[min(255, c * 1.35) for c in col])
    cv.finish("fol_leaf_cluster.png")

def gen_frond():
    """Radial rosette of pinnate fronds on a disc (umbrella canopy layer for the 'deda' tree)."""
    rnd = random.Random(14)
    cv = Canvas(512, 3)
    cx = cy = 256
    nf = 15
    frs = []
    for i in range(nf):
        a = math.tau * i / nf + rnd.uniform(-0.12, 0.12)
        frs.append((a, rnd.uniform(205, 245)))
    for dark in (True, False):
        for a, Lf in frs:
            ca, sa = math.cos(a), math.sin(a)
            pairs = 15
            for k in range(pairs):
                u = (k + 1) / (pairs + 1)
                px, py = cx + ca * Lf * u, cy + sa * Lf * u
                ll = (Lf * 0.20) * (1 - 0.55 * u) * (0.6 + 0.4 * math.sin(math.pi * min(1, u * 1.15)))
                for s in (-1, 1):
                    ang = a + s * math.radians(rnd.uniform(52, 68))
                    col = jitter([24, 86, 68], rnd, 0.22)
                    col = mix(col, [58, 128, 82], u * 0.5)
                    if dark:
                        col = [c * 0.6 for c in col]
                    cv.leaf(px, py, ang, ll, ll * 0.36, col, rib=None if dark else [min(255, c * 1.3) for c in col])
            if not dark:
                cv.tapered((cx, cy), (cx + ca * Lf, cy + sa * Lf), 4.5, 1.2, [66, 82, 50])
    cv.ellipse(cx, cy, 14, 14, [48, 70, 40])
    cv.finish("fol_frond.png")

def gen_frond1():
    """One pinnate frond lying along +x (base left, tip right) for the hanging fronds of the deda umbrella."""
    rnd = random.Random(15)
    cv = Canvas(512, 3)
    y0 = 256
    def rach(t):
        return (10 + 480 * t, y0 + 26 * math.sin(t * 2.2) * t)
    for dark in (True, False):
        pairs = 24
        for k in range(pairs):
            u = (k + 1.5) / (pairs + 1)
            px, py = rach(u)
            ll = 120 * (0.45 + 0.55 * math.sin(math.pi * min(1, u * 1.1))) * (1 - 0.35 * u)
            for s in (-1, 1):
                ang = s * math.radians(rnd.uniform(62, 76)) + 0.12
                col = jitter([24, 86, 68], rnd, 0.22)
                col = mix(col, [58, 128, 82], u * 0.5)
                if dark:
                    col = [c * 0.62 for c in col]
                cv.leaf(px, py, ang, ll, ll * 0.30, col, rib=None if dark else [min(255, c * 1.3) for c in col])
    for k in range(30):
        a = rach(k / 30.0); b = rach((k + 1) / 30.0)
        cv.tapered(a, b, 6 * (1 - k / 40.0), 6 * (1 - (k + 1) / 40.0), [66, 82, 50])
    cv.finish("fol_frond1.png")

def gen_grass():
    rnd = random.Random(3)
    cv = Canvas(512, 3)
    for i in range(46):
        x0 = 256 + rnd.gauss(0, 58)
        h = rnd.uniform(240, 470) * (1 - abs(x0 - 256) / 420)
        lean = rnd.gauss(0, 80)
        tip = (x0 + lean, 508 - h)
        mid = (x0 + lean * 0.25 + rnd.gauss(0, 14), 508 - h * 0.55)
        c0 = jitter([34, 66, 22], rnd, 0.25)
        c1 = jitter([128, 158, 52] if rnd.random() > 0.15 else [160, 150, 70], rnd, 0.2)
        cv.blade((x0, 512), mid, tip, rnd.uniform(11, 20), c0, c1)
    cv.finish("fl_grass.png")

def gen_fern():
    rnd = random.Random(27)
    cv = Canvas(512, 3)
    for i in range(9):
        a = math.radians(-90 + (i - 4) * 19 + rnd.uniform(-6, 6))
        Lf = rnd.uniform(300, 430) * (1 - abs(i - 4) * 0.07)
        bend = rnd.uniform(-0.5, 0.5) + (i - 4) * 0.09
        p0 = (256 + (i - 4) * 4, 508)
        pts = []
        for s in range(41):
            t = s / 40
            ang = a + bend * t * t * 1.4
            if s == 0:
                pts.append(p0)
            else:
                prev = pts[-1]
                pts.append((prev[0] + math.cos(ang) * Lf / 40, prev[1] + math.sin(ang) * Lf / 40))
        for k in range(len(pts) - 1):
            cv.tapered(pts[k], pts[k + 1], 5 * (1 - k / 45), 5 * (1 - (k + 1) / 45), [60, 96, 40])
        for k in range(5, 41):
            t = k / 40
            p = pts[k]; q = pts[k - 1]
            ang = math.atan2(p[1] - q[1], p[0] - q[0])
            ll = Lf * 0.17 * math.sin(math.pi * min(1, t ** 0.6 * 1.05)) + 8
            for s in (-1, 1):
                col = jitter(mix([34, 96, 38], [88, 150, 58], t * 0.6), rnd, 0.2)
                cv.leaf(p[0], p[1], ang + s * math.radians(rnd.uniform(62, 78)), ll, ll * 0.30, col)
    cv.finish("fl_fern.png")

def gen_lavender():
    rnd = random.Random(33)
    cv = Canvas(512, 3)
    for i in range(7):
        x0 = 256 + (i - 3) * 38 + rnd.uniform(-10, 10)
        h = rnd.uniform(330, 470)
        lean = (i - 3) * 14 + rnd.uniform(-20, 20)
        tip = (x0 + lean, 508 - h)
        mid = (x0 + lean * 0.2, 508 - h * 0.5)
        cv.blade((x0, 512), mid, tip, 6, [74, 100, 56], [90, 112, 66], 10)
        for j in range(26):
            t = 0.62 + 0.38 * j / 26
            bx = (1 - t) ** 2 * x0 + 2 * (1 - t) * t * mid[0] + t * t * tip[0]
            by = (1 - t) ** 2 * 512 + 2 * (1 - t) * t * mid[1] + t * t * tip[1]
            for s in (-1, 1):
                col = jitter(mix([104, 70, 176], [150, 112, 212], t), rnd, 0.18)
                cv.ellipse(bx + s * rnd.uniform(5, 11), by + rnd.uniform(-4, 4), rnd.uniform(7, 11), rnd.uniform(9, 14), col)
    for i in range(14):
        x0 = 256 + rnd.gauss(0, 60)
        tip = (x0 + rnd.gauss(0, 60), 508 - rnd.uniform(110, 210))
        cv.blade((x0, 512), ((x0 + tip[0]) / 2, 400), tip, 8, [66, 94, 52], [128, 150, 100])
    cv.finish("fl_lavender.png")

def _flower(name, petal, centre, seed):
    rnd = random.Random(seed)
    cv = Canvas(512, 3)
    heads = [(150, 150, 70), (268, 190, 56), (380, 290, 50)]
    for (hx, hy, r) in heads:
        base = (256 + (hx - 256) * 0.2, 510)
        mid = (base[0] + (hx - base[0]) * 0.3 + rnd.uniform(-14, 14), (510 + hy) * 0.55)
        cv.blade(base, mid, (hx, hy + r * 0.3), 8, [46, 92, 34], [66, 118, 44], 14)
        ly = 510 - (510 - hy) * 0.32
        for s in (-1, 1):
            cv.leaf(base[0] + (hx - base[0]) * 0.2, ly, math.radians(-90 + s * 55), 90, 34, [54, 112, 40], rib=[86, 140, 60])
    for (hx, hy, r) in heads:
        n = 9
        for k in range(n):
            a = math.tau * k / n + rnd.uniform(-0.1, 0.1)
            cv.leaf(hx, hy, a, r, r * 0.5, jitter(petal, rnd, 0.1), rib=None)
        cv.ellipse(hx, hy, r * 0.28, r * 0.28, centre)
    cv.finish(name)

def gen_flower_y():
    _flower("fl_flower_y.png", [246, 208, 40], [214, 120, 20], 41)

def gen_flower_r():
    _flower("fl_flower_r.png", [214, 40, 56], [60, 20, 20], 43)

def gen_wheat():
    rnd = random.Random(51)
    cv = Canvas(512, 3)
    for i in range(9):
        x0 = 256 + (i - 4) * 26 + rnd.uniform(-8, 8)
        h = rnd.uniform(340, 410)
        lean = (i - 4) * 11 + rnd.uniform(-16, 16)
        tip = (x0 + lean, 508 - h)
        mid = (x0 + lean * 0.15, 508 - h * 0.5)
        cv.blade((x0, 512), mid, tip, 7, [150, 130, 60], [206, 178, 84], 12)
        cv.blade((x0 + 2, 512), (x0 - 40, 440), (x0 - 80 + lean * 0.3, 470 - h * 0.25), 12, [96, 120, 44], [150, 150, 62], 8)
        ex, ey = tip
        for j in range(15):
            t = j / 15
            px = ex - lean * 0.0 + math.sin(t * 2) * 1.5
            py = ey + 8 + t * 100
            for s in (-1, 1):
                col = jitter([214, 178, 78], rnd, 0.12)
                cv.leaf(px, py, math.radians(-90 + s * 28), 34, 11, col)
                cv.line((px, py), (px + s * 16, py - 60), 1.6, [222, 196, 112])
    cv.finish("fl_wheat.png")

def gen_far_pine():
    n = 256
    base = fbm(n, 6, 4, 61)
    streak = fbm(n, 3, 2, 62)
    # needles read as short vertical-ish streaks: stretch noise by offsetting rows
    rng = np.random.default_rng(63)
    g = to01(base * 0.8 + streak * 0.2, 2.6)
    col = np.stack([0.10 + 0.14 * g, 0.24 + 0.22 * g, 0.12 + 0.12 * g], -1)
    save_rgb(OUT / "fol_far_pine.png", col)

def gen_far_leaf():
    n = 256
    g = to01(fbm(n, 8, 4, 71) * 0.8 + fbm(n, 3, 2, 72) * 0.2, 2.6)
    col = np.stack([0.17 + 0.18 * g, 0.34 + 0.24 * g, 0.10 + 0.10 * g], -1)
    save_rgb(OUT / "fol_far_leaf.png", col)

if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    for fn in (gen_macro, gen_water, gen_forest_floor, gen_pine_spray, gen_leaf_cluster, gen_frond, gen_frond1, gen_grass, gen_fern,
               gen_lavender, gen_flower_y, gen_flower_r, gen_wheat, gen_far_pine, gen_far_leaf):
        print(fn.__name__)
        fn()
