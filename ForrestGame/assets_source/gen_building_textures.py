#!/usr/bin/env python3
"""Generates the building detail textures into assets/textures (run from the ForrestGame dir):
   WindowAtlas.png   1024x512 RGBA  glass panes (cells 256: clean, dirty, cracked, shattered | shop 512x256, boarded 256)
   DecoAtlas.png     1024x1024 RGB  doors, blackboard, lockers, books, curtain, pump panel, beds, posters, sofa, rug, painting, shop shelf
   ChainLink.png     256x256 RGBA   alpha-scissor chain-link tile
   RazorWire.png     512x128 RGBA   razor wire coil strip
   GasSign.png       1024x512 RGB   gas station pylon sign
   RoofTerracotta_{color,normal,rough}.jpg   recoloured RoofingTiles013A
   Wallpaper01_color.jpg (cream striped) Wallpaper02_color.jpg (dark damask)
Cell rects are mirrored in scripts/BStyle.gd (CELLS)."""
import math, shutil
import numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageFilter

R = np.random.default_rng(126)
OUT = "assets/textures/"
FB = "/usr/share/fonts/TTF/DejaVuSans-Bold.ttf"


def font(sz):
    return ImageFont.truetype(FB, sz)


def vnoise(w, h, cell, amp=1.0):
    gw, gh = w // cell + 2, h // cell + 2
    g = R.random((gh, gw))
    im = Image.fromarray((g * 255).astype(np.uint8)).resize((w + cell * 2, h + cell * 2), Image.BICUBIC)
    return np.asarray(im, dtype=np.float32)[:h, :w] / 255.0 * amp


def shade(col, k):
    return tuple(int(max(0, min(255, c * k))) for c in col)


# ------------------------------------------------------------------ windows
def window_cell(kind, w=256, h=256):
    a = np.zeros((h, w, 4), dtype=np.float32)
    a[..., 0], a[..., 1], a[..., 2], a[..., 3] = 150, 188, 205, 70
    yy, xx = np.mgrid[0:h, 0:w]
    band = ((xx + yy * 0.6) % 120) < 22
    a[..., 3] += band * 28
    a[..., :3] += band[..., None] * 25
    if kind == "dirty":
        n = vnoise(w, h, 20) * 0.6 + vnoise(w, h, 5) * 0.4
        streak = vnoise(w, h, 3)[:, : w] * 0
        col = np.array([95, 85, 62], dtype=np.float32)
        k = np.clip(n * 1.4 + (yy / h) * 0.5 - 0.15, 0, 1)
        a[..., :3] = a[..., :3] * (1 - k[..., None]) + col * k[..., None]
        a[..., 3] = np.clip(a[..., 3] + k * 150, 0, 235)
    im = Image.fromarray(np.clip(a, 0, 255).astype(np.uint8), "RGBA")
    d = ImageDraw.Draw(im)
    frame = (222, 218, 205, 255)
    bw = 10
    if kind == "cracked":
        for _ in range(2):
            cx, cy = R.integers(60, w - 60), R.integers(60, h - 60)
            for k in range(9):
                ang = k * math.pi * 2 / 9 + R.random() * 0.4
                x, y = cx, cy
                for s in range(R.integers(3, 6)):
                    nx, ny = x + math.cos(ang) * R.integers(18, 46), y + math.sin(ang) * R.integers(18, 46)
                    d.line([(x, y), (nx, ny)], fill=(245, 245, 245, 235), width=int(R.integers(1, 3)))
                    x, y = nx, ny
                    ang += (R.random() - 0.5) * 0.7
        d.polygon([(w - 70, h), (w, h), (w, h - 90)], fill=(0, 0, 0, 0))
        d.polygon([(0, 0), (60, 0), (0, 70)], fill=(0, 0, 0, 0))
    if kind == "shattered":
        arr = np.asarray(im).copy()
        arr[..., 3] = 0
        im = Image.fromarray(arr, "RGBA")
        d = ImageDraw.Draw(im)
        for edge in range(4):
            for _ in range(5):
                bx = R.integers(0, w) if edge < 2 else (0 if edge == 2 else w)
                by = (0 if edge == 0 else h) if edge < 2 else R.integers(0, h)
                L = R.integers(20, 60)
                ang = R.random() * math.pi * 2
                pts = [(bx, by), (bx + math.cos(ang) * L, by + math.sin(ang) * L), (bx + math.cos(ang + 1.3) * L * 0.6, by + math.sin(ang + 1.3) * L * 0.6)]
                d.polygon(pts, fill=(160, 190, 205, 90), outline=(240, 240, 240, 200))
    d.rectangle([0, 0, w - 1, bw - 1], fill=frame)
    d.rectangle([0, h - bw, w - 1, h - 1], fill=frame)
    d.rectangle([0, 0, bw - 1, h - 1], fill=frame)
    d.rectangle([w - bw, 0, w - 1, h - 1], fill=frame)
    mw = 6
    if kind == "shattered":
        d.rectangle([w // 2 - mw, 0, w // 2 + mw, h * 0.35], fill=frame)
        d.rectangle([0, h // 2 - mw, w * 0.3, h // 2 + mw], fill=frame)
    else:
        d.rectangle([w // 2 - mw, 0, w // 2 + mw, h], fill=frame)
        d.rectangle([0, h // 2 - mw, w, h // 2 + mw], fill=frame)
    return im


def shop_window():
    w, h = 512, 256
    im = window_cell("clean", w, h)
    d = ImageDraw.Draw(im)
    f = font(46)
    d.rectangle([w // 2 - 6, 0, w // 2 + 6, h], fill=(222, 218, 205, 255))
    d.rectangle([40, 150, 200, 215], fill=(190, 40, 35, 235))
    d.text((52, 160), "OPEN", font=f, fill=(250, 250, 250, 255))
    d.rectangle([300, 40, 470, 100], fill=(235, 235, 225, 235))
    d.text((318, 48), "24 H", font=font(40), fill=(40, 40, 40, 255))
    return im


def boarded():
    w, h = 256, 256
    im = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    for y0, ang in [(30, -0.12), (105, 0.08), (180, -0.05)]:
        base = int(R.integers(80, 110))
        col = (base + 30, base + 5, base - 25, 255)
        pts = [(0, y0), (w, y0 + ang * w), (w, y0 + ang * w + 52), (0, y0 + 52)]
        d.polygon(pts, fill=col, outline=(40, 28, 18, 255))
        for gx in range(10, w, 7):
            gy = y0 + ang * gx + R.integers(6, 46)
            d.line([(gx, gy), (gx + 4, gy)], fill=(base - 25, base - 40, base - 55, 255), width=1)
        for nx in (22, w - 22):
            ny = y0 + ang * nx + 26
            d.ellipse([nx - 3, ny - 3, nx + 3, ny + 3], fill=(35, 30, 28, 255))
    return im


def make_windows():
    atlas = Image.new("RGBA", (1024, 512), (0, 0, 0, 0))
    for i, k in enumerate(["clean", "dirty", "cracked", "shattered"]):
        atlas.paste(window_cell(k), (i * 256, 0))
    atlas.paste(shop_window(), (0, 256))
    atlas.paste(boarded(), (768, 256))
    atlas.save(OUT + "WindowAtlas.png")


# ------------------------------------------------------------------ deco atlas
def wood_noise(w, h, base, vertical=True, amp=0.18):
    n = vnoise(w, h, 4) if not vertical else vnoise(w, h, 4).T[:w, :h].T
    g = np.zeros((h, w), dtype=np.float32)
    ax = np.arange(w)[None, :] if vertical else np.arange(h)[:, None]
    g = np.sin(ax * 0.9 + vnoise(w, h, 12) * 6) * 0.5 + 0.5
    k = 1 + (g - 0.5) * amp + (vnoise(w, h, 16) - 0.5) * amp
    arr = np.array(base, dtype=np.float32)[None, None, :] * k[..., None]
    return np.clip(arr, 0, 255).astype(np.uint8)


def bevel_rect(d, box, col, depth=3):
    x0, y0, x1, y1 = box
    d.rectangle(box, fill=col)
    d.line([(x0, y0), (x1, y0)], fill=shade(col, 0.6), width=depth)
    d.line([(x0, y0), (x0, y1)], fill=shade(col, 0.6), width=depth)
    d.line([(x0, y1), (x1, y1)], fill=shade(col, 1.25), width=depth)
    d.line([(x1, y0), (x1, y1)], fill=shade(col, 1.25), width=depth)


def door_panel(base, panels=True):
    w, h = 128, 256
    im = Image.fromarray(wood_noise(w, h, base, vertical=True), "RGB")
    d = ImageDraw.Draw(im)
    d.rectangle([0, 0, w - 1, h - 1], outline=shade(base, 0.55), width=4)
    if panels:
        for box in [(20, 20, 108, 100), (20, 112, 108, 232)]:
            d.rectangle(box, outline=shade(base, 0.62), width=3)
            d.rectangle([box[0] + 3, box[1] + 3, box[2] - 3, box[3] - 3], outline=shade(base, 1.2), width=1)
    d.ellipse([100, 124, 114, 138], fill=(176, 150, 70))
    d.ellipse([103, 127, 108, 132], fill=(225, 205, 130))
    return im


def door_steel(base, rust=0.0, slit=False, stripes=False):
    w, h = 128, 256
    n = vnoise(w, h, 8) * 0.25 + vnoise(w, h, 2) * 0.1
    arr = np.array(base, dtype=np.float32)[None, None, :] * (0.85 + n[..., None])
    if rust > 0:
        r = np.clip((vnoise(w, h, 18) - 0.45) * 3.0, 0, 1) * rust
        arr = arr * (1 - r[..., None]) + np.array([120, 64, 34], dtype=np.float32) * r[..., None]
    im = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGB")
    d = ImageDraw.Draw(im)
    d.rectangle([0, 0, w - 1, h - 1], outline=shade(base, 0.5), width=5)
    d.rectangle([12, 12, w - 13, h - 13], outline=shade(base, 0.7), width=2)
    for y in (70, 150):
        d.line([(12, y), (w - 13, y)], fill=shade(base, 0.6), width=2)
    if slit:
        d.rectangle([40, 40, 88, 52], fill=(10, 10, 12))
        d.rectangle([54, 118, 74, 132], fill=(30, 30, 32), outline=(90, 90, 95))
    d.rectangle([98, 128, 118, 136], fill=(140, 140, 145))
    if stripes:
        im = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGB")
        d = ImageDraw.Draw(im)
        for y in range(0, h, 12):
            d.line([(0, y), (w, y)], fill=shade(base, 0.55), width=2)
            d.line([(0, y + 3), (w, y + 3)], fill=shade(base, 1.2), width=1)
    return im


def blackboard():
    im = Image.new("RGB", (256, 256), (36, 52, 44))
    arr = np.asarray(im).astype(np.float32) * (0.8 + vnoise(256, 256, 6)[..., None] * 0.5)
    im = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGB")
    d = ImageDraw.Draw(im)
    d.rectangle([0, 0, 255, 255], outline=(104, 76, 48), width=9)
    f = font(22)
    d.text((26, 40), "2 + 2 = 4", font=f, fill=(225, 225, 215))
    d.text((26, 80), "E = m c^2", font=f, fill=(210, 210, 200))
    d.line([(26, 130), (200, 124)], fill=(205, 205, 195), width=3)
    d.text((26, 150), "LEKCJA 3", font=f, fill=(200, 200, 190))
    for _ in range(40):
        x, y = R.integers(12, 244), R.integers(12, 244)
        d.line([(x, y), (x + R.integers(-12, 12), y + R.integers(-6, 6))], fill=(120, 130, 120), width=1)
    return im


def lockers():
    im = Image.new("RGB", (256, 256), (70, 98, 120))
    d = ImageDraw.Draw(im)
    for i in range(6):
        x0 = i * 42
        col = shade((70, 98, 120), 0.92 + 0.1 * (i % 2))
        d.rectangle([x0 + 1, 2, x0 + 40, 253], fill=col, outline=shade(col, 0.55), width=2)
        for j in range(5):
            d.line([(x0 + 8, 20 + j * 5), (x0 + 32, 20 + j * 5)], fill=shade(col, 0.5), width=2)
        d.rectangle([x0 + 28, 120, x0 + 33, 140], fill=(150, 150, 155))
    arr = np.asarray(im).astype(np.float32) * (0.85 + vnoise(256, 256, 5)[..., None] * 0.3)
    return Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGB")


def books():
    im = Image.new("RGB", (256, 256), (86, 58, 36))
    d = ImageDraw.Draw(im)
    pal = [(120, 34, 30), (40, 66, 100), (70, 90, 50), (150, 120, 60), (90, 50, 80), (180, 170, 150), (50, 50, 55)]
    for row in range(4):
        y1 = 64 * (row + 1) - 4
        x = 6
        while x < 246:
            bw = int(R.integers(8, 17))
            bh = int(R.integers(34, 54))
            c = pal[R.integers(0, len(pal))]
            d.rectangle([x, y1 - bh, x + bw, y1], fill=c, outline=shade(c, 0.6))
            d.line([(x + 3, y1 - bh + 8), (x + bw - 3, y1 - bh + 8)], fill=shade(c, 1.4))
            x += bw + 1
        d.rectangle([0, y1, 255, y1 + 4], fill=(120, 88, 56))
    return im


def curtain():
    w, h = 128, 256
    arr = np.zeros((h, w, 3), dtype=np.float32)
    xx = np.arange(w)[None, :]
    fold = (np.sin(xx * 0.55) * 0.5 + 0.5)
    base = np.array([140, 70, 62], dtype=np.float32)
    arr[:] = base[None, None, :] * (0.65 + 0.4 * fold[..., None]) * (0.95 + 0.1 * np.linspace(0, 1, h)[:, None, None])
    return Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGB")


def pump_panel():
    w, h = 128, 256
    im = Image.new("RGB", (w, h), (205, 205, 200))
    d = ImageDraw.Draw(im)
    d.rectangle([0, 0, w - 1, h - 1], outline=(70, 70, 74), width=5)
    d.rectangle([14, 22, w - 15, 80], fill=(20, 30, 24), outline=(60, 60, 64), width=3)
    d.text((22, 30), "0.00", font=font(26), fill=(80, 230, 110))
    d.text((22, 56), "L  PLN", font=font(14), fill=(60, 160, 80))
    d.rectangle([14, 104, w - 15, 150], fill=(185, 36, 30))
    d.text((24, 112), "FUEL", font=font(26), fill=(250, 250, 250))
    for i in range(3):
        d.rectangle([14 + i * 36, 170, 42 + i * 36, 190], fill=(120, 120, 125), outline=(50, 50, 52))
    d.rectangle([14, 206, w - 15, 240], fill=(60, 60, 64))
    return im


def bedspread(base, stripe):
    im = Image.new("RGB", (256, 256), base)
    d = ImageDraw.Draw(im)
    for i in range(0, 256, 32):
        d.rectangle([i, 0, i + 8, 255], fill=stripe)
        d.rectangle([0, i, 255, i + 8], fill=stripe)
    arr = np.asarray(im).astype(np.float32) * (0.9 + vnoise(256, 256, 2)[..., None] * 0.2)
    return Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGB")


def poster(kind):
    w, h = 128, 256
    im = Image.new("RGB", (w, h), (214, 198, 160) if kind == "wanted" else (186, 196, 205))
    d = ImageDraw.Draw(im)
    arr = np.asarray(im).astype(np.float32) * (0.82 + vnoise(w, h, 6)[..., None] * 0.3)
    im = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGB")
    d = ImageDraw.Draw(im)
    if kind == "wanted":
        d.text((10, 14), "WANTED", font=font(19), fill=(60, 30, 20))
        d.rectangle([22, 56, 106, 150], fill=(120, 106, 84), outline=(60, 40, 30), width=3)
        d.ellipse([44, 70, 84, 120], fill=(90, 80, 66))
        d.rectangle([32, 118, 96, 150], fill=(70, 62, 55))
        d.text((16, 172), "REWARD", font=font(20), fill=(60, 30, 20))
    else:
        d.rectangle([10, 10, 118, 40], fill=(60, 80, 130))
        d.text((16, 14), "NOTICE", font=font(20), fill=(240, 240, 240))
        for y in range(56, 230, 14):
            d.line([(14, y), (14 + R.integers(60, 100), y)], fill=(70, 70, 76), width=3)
    return im


def sofa_plaid():
    im = Image.new("RGB", (256, 256), (96, 84, 60))
    d = ImageDraw.Draw(im)
    for i in range(0, 256, 48):
        d.rectangle([i, 0, i + 14, 255], fill=(120, 60, 50))
        d.rectangle([0, i, 255, i + 14], fill=(120, 60, 50))
        d.rectangle([i + 22, 0, i + 26, 255], fill=(60, 66, 50))
        d.rectangle([0, i + 22, 255, i + 26], fill=(60, 66, 50))
    arr = np.asarray(im).astype(np.float32) * (0.88 + vnoise(256, 256, 2)[..., None] * 0.24)
    return Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGB")


def rug():
    im = Image.new("RGB", (256, 256), (118, 52, 44))
    d = ImageDraw.Draw(im)
    d.rectangle([14, 14, 241, 241], outline=(196, 170, 110), width=6)
    d.rectangle([34, 34, 221, 221], outline=(70, 60, 90), width=10)
    d.polygon([(128, 60), (196, 128), (128, 196), (60, 128)], fill=(196, 170, 110), outline=(60, 40, 40))
    d.polygon([(128, 92), (164, 128), (128, 164), (92, 128)], fill=(70, 60, 90))
    for x in range(0, 256, 8):
        d.line([(x, 0), (x, 10)], fill=(220, 200, 160), width=2)
        d.line([(x, 246), (x, 255)], fill=(220, 200, 160), width=2)
    arr = np.asarray(im).astype(np.float32) * (0.88 + vnoise(256, 256, 2)[..., None] * 0.24)
    return Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGB")


def painting():
    im = Image.new("RGB", (256, 256), (130, 160, 180))
    d = ImageDraw.Draw(im)
    d.rectangle([0, 140, 255, 255], fill=(70, 100, 52))
    d.polygon([(0, 140), (70, 70), (140, 140)], fill=(96, 98, 110))
    d.polygon([(90, 140), (170, 50), (255, 140)], fill=(80, 84, 96))
    d.ellipse([190, 24, 224, 58], fill=(236, 220, 150))
    for tx in (30, 60, 190, 225):
        d.polygon([(tx, 200), (tx - 14, 240), (tx + 14, 240)], fill=(36, 70, 40))
    d.rectangle([0, 0, 255, 255], outline=(96, 66, 36), width=12)
    return im


def sofa_leather():
    im = Image.new("RGB", (256, 256), (96, 54, 34))
    arr = np.asarray(im).astype(np.float32) * (0.8 + vnoise(256, 256, 3)[..., None] * 0.45)
    return Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGB")


def shelf_goods():
    im = Image.new("RGB", (256, 256), (76, 70, 64))
    d = ImageDraw.Draw(im)
    pal = [(180, 40, 36), (230, 200, 60), (40, 110, 170), (60, 150, 80), (236, 236, 230), (210, 120, 40)]
    for row in range(4):
        y1 = 64 * (row + 1) - 6
        x = 6
        while x < 248:
            bw = int(R.integers(14, 30))
            bh = int(R.integers(24, 48))
            c = pal[R.integers(0, len(pal))]
            d.rectangle([x, y1 - bh, x + bw, y1], fill=c, outline=shade(c, 0.55))
            d.rectangle([x + 2, y1 - bh // 2 - 4, x + bw - 2, y1 - bh // 2 + 6], fill=(240, 240, 235))
            x += bw + 3
        d.rectangle([0, y1, 255, y1 + 6], fill=(130, 130, 134))
    return im


def make_deco():
    A = Image.new("RGB", (1024, 1024), (128, 128, 128))
    doors = [door_panel((98, 62, 36)), door_panel((150, 112, 66)), door_panel((220, 218, 208)), door_steel((120, 124, 128)),
             door_steel((126, 100, 84), rust=0.8), door_steel((62, 96, 76)), door_steel((104, 108, 112), slit=True), door_steel((140, 142, 146), stripes=True)]
    for i, im in enumerate(doors):
        A.paste(im, (i * 128, 0))
    A.paste(blackboard(), (0, 256))
    A.paste(lockers(), (256, 256))
    A.paste(books(), (512, 256))
    A.paste(shelf_goods(), (768, 256))
    A.paste(curtain(), (0, 512))
    A.paste(pump_panel(), (128, 512))
    A.paste(bedspread((70, 96, 140), (200, 200, 205)), (256, 512))
    A.paste(bedspread((130, 60, 54), (210, 190, 150)), (512, 512))
    A.paste(poster("wanted"), (768, 512))
    A.paste(poster("notice"), (896, 512))
    A.paste(sofa_plaid(), (0, 768))
    A.paste(rug(), (256, 768))
    A.paste(painting(), (512, 768))
    A.paste(sofa_leather(), (768, 768))
    A.save(OUT + "DecoAtlas.png")


# ------------------------------------------------------------------ fences
def make_fences():
    s = 256
    im = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    step = 32
    col = (150, 152, 156, 255)
    for k in range(-s, s * 2, step):
        d.line([(k, 0), (k + s, s)], fill=col, width=4)
        d.line([(k, s), (k + s, 0)], fill=col, width=4)
    im.save(OUT + "ChainLink.png")
    w, h = 512, 128
    im = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    for i in range(6):
        x0 = i * 90 - 20
        d.ellipse([x0, 6, x0 + 110, h - 6], outline=(150, 150, 156, 255), width=3)
    for i in range(0, w, 14):
        d.line([(i, h // 2 - 6), (i + 7, h // 2 + 6)], fill=(190, 190, 196, 255), width=2)
    d.line([(0, 8), (w, 8)], fill=(120, 120, 126, 255), width=3)
    d.line([(0, h - 8), (w, h - 8)], fill=(120, 120, 126, 255), width=3)
    im.save(OUT + "RazorWire.png")


# ------------------------------------------------------------------ sign
def make_sign():
    w, h = 1024, 512
    im = Image.new("RGB", (w, h), (186, 30, 28))
    d = ImageDraw.Draw(im)
    d.rounded_rectangle([14, 14, w - 15, h - 15], radius=40, outline=(245, 242, 232), width=14)
    d.rectangle([40, 250, w - 41, 262], fill=(245, 242, 232))
    f = font(210)
    tw = d.textlength("GAS", font=f)
    d.text(((w - tw) / 2, 18), "GAS", font=f, fill=(250, 248, 240))
    f2 = font(58)
    t2 = "FUEL  *  OIL  *  COOLANT"
    tw = d.textlength(t2, font=f2)
    d.text(((w - tw) / 2, 300), t2, font=f2, fill=(250, 248, 240))
    f3 = font(46)
    t3 = "24 H  -  COINS ONLY"
    tw = d.textlength(t3, font=f3)
    d.text(((w - tw) / 2, 410), t3, font=f3, fill=(240, 208, 90))
    arr = np.asarray(im).astype(np.float32) * (0.92 + vnoise(w, h, 40)[..., None] * 0.14)
    Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8)).save(OUT + "GasSign.png")


# ------------------------------------------------------------------ recoloured roof + wallpapers
def make_roof():
    src = np.asarray(Image.open(OUT + "RoofingTiles013A_color.jpg").convert("RGB")).astype(np.float32) / 255.0
    lum = src.mean(2)
    lum = (lum - lum.min()) / (lum.max() - lum.min() + 1e-6)
    tile_noise = vnoise(1024, 1024, 128)
    k = 0.55 + lum * 0.6 + (tile_noise - 0.5) * 0.45
    base = np.array([0.50, 0.20, 0.13], dtype=np.float32)
    out = np.clip(base[None, None, :] * k[..., None] * 1.15, 0, 1)
    Image.fromarray((out * 255).astype(np.uint8)).save(OUT + "RoofTerracotta_color.jpg", quality=92)
    for kind in ("normal", "rough"):
        shutil.copyfile(OUT + "RoofingTiles013A_%s.jpg" % kind, OUT + "RoofTerracotta_%s.jpg" % kind)


def make_wallpaper():
    s = 512
    im = Image.new("RGB", (s, s), (206, 190, 150))
    d = ImageDraw.Draw(im)
    for x in range(0, s, 64):
        d.rectangle([x, 0, x + 28, s], fill=(196, 176, 132))
        d.line([(x + 32, 0), (x + 32, s)], fill=(150, 90, 80), width=2)
    for y in range(32, s, 128):
        for x in range(32, s, 64):
            d.ellipse([x - 5, y - 5, x + 5, y + 5], fill=(150, 100, 80))
    arr = np.asarray(im).astype(np.float32) * (0.9 + vnoise(s, s, 4)[..., None] * 0.2)
    Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8)).save(OUT + "Wallpaper01_color.jpg", quality=92)
    im = Image.new("RGB", (s, s), (52, 40, 52))
    d = ImageDraw.Draw(im)
    for y in range(0, s, 128):
        for x in range(0, s, 128):
            ox = 64 if (y // 128) % 2 else 0
            cx, cy = x + ox + 32, y + 64
            d.line([(cx, cy - 46), (cx + 26, cy), (cx, cy + 46), (cx - 26, cy), (cx, cy - 46)], fill=(86, 66, 78), width=4)
            d.ellipse([cx - 8, cy - 8, cx + 8, cy + 8], fill=(86, 66, 78))
    stain = np.clip((vnoise(s, s, 64) - 0.45) * 2.5, 0, 1)
    arr = np.asarray(im).astype(np.float32) * (1 - stain[..., None] * 0.55) * (0.85 + vnoise(s, s, 3)[..., None] * 0.3)
    arr[..., 1] += stain * 8
    Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8)).save(OUT + "Wallpaper02_color.jpg", quality=92)


if __name__ == "__main__":
    make_windows()
    make_deco()
    make_fences()
    make_sign()
    make_roof()
    make_wallpaper()
    print("ok")
