"""Pack the CC0 ambientCG PBR sets (assets/textures/<Id>_*.jpg) into glTF-ready maps for build_weapons.py.
Output assets_source/tex/<Id>_<size>_{c,n,mr}.jpg : colour (sRGB), normal (OpenGL), mr = R 255 / G roughness / B metallic.
Run:  python3 prep_textures.py
"""
import os
from PIL import Image
HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, "..", "assets", "textures")
OUT = os.path.join(HERE, "tex")
# (set id, sizes, default metallic when no _metal map)
SETS = [("Metal038", (1024, 512)), ("Metal054A", (1024, 512)), ("Plastic010", (1024, 512)), ("Rubber004", (1024, 512)),
        ("Wood099", (1024,)), ("Wood095", (1024,)), ("Wood092", (1024,))]
os.makedirs(OUT, exist_ok=True)


def olive(c):
    """Hue-shift the red paint of PaintedMetal004 to olive drab (scratches stay grey / metallic)."""
    h, sat, v = c.convert("HSV").split()
    h = h.point(lambda x: 52 if x < 30 or x > 225 else x)
    sat = sat.point(lambda x: int(x * 0.55))
    v = v.point(lambda x: int(x * 0.62))
    return Image.merge("HSV", (h, sat, v)).convert("RGB")
SETS.append(("PaintedMetal004", (1024, 512)))
SETS += [("Leather037", (512,)), ("Fabric087", (512,)), ("CorrugatedSteel007A", (512,))]   # car parts (build_parts.py)
import sys
if len(sys.argv) > 1:                       # python3 prep_textures.py Leather037 ... -> only those sets
    SETS = [s for s in SETS if s[0] in sys.argv[1:]]
for sid, sizes in SETS:
    c = Image.open(os.path.join(SRC, sid + "_color.jpg")).convert("RGB")
    out_id = sid
    if sid == "PaintedMetal004":
        c = olive(c); out_id = "PaintOlive"
    n = Image.open(os.path.join(SRC, sid + "_normal.jpg")).convert("RGB")
    r = Image.open(os.path.join(SRC, sid + "_rough.jpg")).convert("L")
    mp = os.path.join(SRC, sid + "_metal.jpg")
    m = Image.open(mp).convert("L") if os.path.exists(mp) else Image.new("L", r.size, 0)
    for s in sizes:
        def rs(im):
            return im if im.size == (s, s) or im.size[0] != im.size[1] and s == im.size[0] else im.resize((s, s * im.size[1] // im.size[0]), Image.LANCZOS)
        mr = Image.merge("RGB", (Image.new("L", r.size, 255), r, m))
        for tag, im in (("c", c), ("n", n), ("mr", mr)):
            rs(im).save(os.path.join(OUT, "%s_%d_%s.jpg" % (out_id, s, tag)), quality=90)
    print(sid, c.size, "metal map" if os.path.exists(mp) else "no metal map")
