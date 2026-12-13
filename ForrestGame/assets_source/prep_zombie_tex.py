"""Texture maps for the zombie (build_zombie.py). Writes assets_source/tex/<Id>_512_{c,n,mr}.jpg like prep_textures.py:
colour (sRGB), normal (OpenGL), mr = R 255 / G roughness / B metallic.

- ZombieSkin: procedural, tileable rotting skin (grey-green base, bruises, veins, scabs, pores). Own work.
- ZombieCloth: ambientCG Fabric087 (CC0) desaturated, with grime, tears and dried blood, so the vertex colour tints it.
Run:  python3 prep_zombie_tex.py
"""
import os
import numpy as np
from PIL import Image, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, "..", "assets", "textures")
OUT = os.path.join(HERE, "tex")
S = 512
rng = np.random.default_rng(126)


def tile_noise(size, cells, octaves=5, persist=0.55):
    """Tileable value noise in [0, 1]: sum of bicubically upsampled periodic random grids."""
    out = np.zeros((size, size))
    amp, tot = 1.0, 0.0
    for o in range(octaves):
        n = cells * (2 ** o)
        g = rng.random((n, n))
        # wrap-pad so the upscale tiles, then crop the padding off again
        pad = np.pad(g, 2, mode="wrap")
        k = size / n
        im = Image.fromarray((pad * 255).astype(np.uint8)).resize((int((n + 4) * k), int((n + 4) * k)), Image.BICUBIC)
        a = np.asarray(im, dtype=float)[int(2 * k):int(2 * k) + size, int(2 * k):int(2 * k) + size] / 255.0
        out += a * amp
        tot += amp
        amp *= persist
    out /= tot
    return (out - out.min()) / max(out.max() - out.min(), 1e-6)


def blobs(size, count, rmin, rmax, soft=0.6):
    """Tileable soft round spots in [0, 1]."""
    m = np.zeros((size, size))
    yy, xx = np.mgrid[0:size, 0:size]
    for _ in range(count):
        cx, cy = rng.random(2) * size
        r = rng.uniform(rmin, rmax)
        dx = np.minimum(np.abs(xx - cx), size - np.abs(xx - cx))
        dy = np.minimum(np.abs(yy - cy), size - np.abs(yy - cy))
        d = np.sqrt(dx * dx + dy * dy) / r
        m = np.maximum(m, np.clip((1.0 - d) / soft, 0, 1))
    return m


def normal_from_height(h, strength):
    gx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * strength
    gy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * strength
    n = np.dstack([-gx, gy, np.ones_like(h)])          # OpenGL convention (+Y up)
    n /= np.linalg.norm(n, axis=2, keepdims=True)
    return ((n * 0.5 + 0.5) * 255).astype(np.uint8)


def save(sid, col, nrm, rough, metal=None):
    os.makedirs(OUT, exist_ok=True)
    c = Image.fromarray(np.clip(col * 255, 0, 255).astype(np.uint8))
    n = Image.fromarray(nrm)
    r = np.clip(rough * 255, 0, 255).astype(np.uint8)
    m = np.zeros_like(r) if metal is None else np.clip(metal * 255, 0, 255).astype(np.uint8)
    mr = Image.fromarray(np.dstack([np.full_like(r, 255), r, m]))
    for tag, im in (("c", c), ("n", n), ("mr", mr)):
        im.save(os.path.join(OUT, "%s_%d_%s.jpg" % (sid, S, tag)), quality=90)
    print(sid, "written")


def skin():
    base = tile_noise(S, 4)
    fine = tile_noise(S, 32, octaves=3)
    bruise = blobs(S, 14, 30, 80) * tile_noise(S, 8)
    scab = np.clip(blobs(S, 22, 4, 14, soft=0.5) * tile_noise(S, 24, octaves=2) * 2.2 - 0.55, 0, 1)
    # veins: thin ridges of a mid-frequency noise
    vn = tile_noise(S, 6, octaves=4)
    veins = np.clip(1.0 - np.abs(vn - 0.5) * 28.0, 0, 1) * tile_noise(S, 3)
    pale = np.array([0.56, 0.60, 0.50])
    green = np.array([0.40, 0.47, 0.36])
    purple = np.array([0.33, 0.24, 0.30])
    blood = np.array([0.30, 0.06, 0.05])
    vein_c = np.array([0.24, 0.30, 0.34])
    t = base[..., None]
    col = pale * (1 - t) + green * t
    col *= (0.86 + 0.18 * fine)[..., None]
    col = col * (1 - 0.65 * bruise[..., None]) + purple * 0.65 * bruise[..., None]
    col = col * (1 - 0.55 * veins[..., None]) + vein_c * 0.55 * veins[..., None]
    col = col * (1 - scab[..., None]) + blood * scab[..., None]
    h = 0.5 * fine + 0.35 * scab - 0.25 * veins + 0.2 * base
    rough = 0.62 + 0.2 * fine - 0.25 * scab              # scabs are wet and shiny
    save("ZombieSkin", col, normal_from_height(h, 6.0), rough)


def cloth():
    c = np.asarray(Image.open(os.path.join(SRC, "Fabric087_color.jpg")).convert("RGB").resize((S, S), Image.LANCZOS), dtype=float) / 255
    n = np.asarray(Image.open(os.path.join(SRC, "Fabric087_normal.jpg")).convert("RGB").resize((S, S), Image.LANCZOS), dtype=float)
    r = np.asarray(Image.open(os.path.join(SRC, "Fabric087_rough.jpg")).convert("L").resize((S, S), Image.LANCZOS), dtype=float) / 255
    lum = c @ np.array([0.3, 0.59, 0.11])
    c = c * 0.35 + lum[..., None] * 0.65                 # mostly grey so the vertex colour decides the hue
    c = c / max(c.max(), 1e-6) * 0.95
    grime = tile_noise(S, 5) * tile_noise(S, 12, octaves=3)
    grime = np.clip((grime - 0.25) * 1.6, 0, 1)
    dirt = np.array([0.33, 0.28, 0.21])
    c = c * (1 - 0.55 * grime[..., None]) + dirt * 0.55 * grime[..., None]
    stain = np.clip(blobs(S, 9, 18, 55) * tile_noise(S, 10) * 1.8 - 0.4, 0, 1)
    blood = np.array([0.24, 0.04, 0.03])
    c = c * (1 - 0.85 * stain[..., None]) + blood * 0.85 * stain[..., None]
    holes = np.clip(blobs(S, 6, 8, 20, soft=0.5) * tile_noise(S, 28, octaves=2) * 3.0 - 1.1, 0, 1)
    c *= (1 - 0.7 * holes)[..., None]                    # dark tears
    rough = np.clip(r * 0.9 + 0.1 - 0.3 * stain, 0, 1)
    save("ZombieCloth", c, n.astype(np.uint8), rough)


if __name__ == "__main__":
    skin()
    cloth()
