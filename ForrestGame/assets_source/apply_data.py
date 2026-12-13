"""Patch scripts/Data.gd from the freshly built models: per-id `size` (Godot axes: x width, y height, z length, from
export/sizes.json) and the first-person `view` placement table below. Idempotent.  Run:  python3 apply_data.py"""
import json, os, re
HERE = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.join(HERE, "..", "scripts", "Data.gd")
sizes = json.load(open(os.path.join(HERE, "export", "sizes.json")))
# first-person placement relative to the view anchor (model origin = grip): pos (m), rot (deg), scale
VIEWS = {
    "glock17": ((-0.02, -0.01, 0.06), (0, 3, 0), 1.15),
    "revolver": ((-0.03, 0.0, 0.05), (0, 3, 0), 1.1),
    "remington870": ((0.06, 0.02, -0.18), (0, 2, 0), 1.0),
    "scorpion": ((0.0, 0.02, 0.0), (0, 3, 0), 1.0),
    "rpg": ((0.08, -0.08, -0.05), (2, 6, 0), 1.0),
    "sledgehammer": ((0.0, 0.0, 0.0), (50, -6, 0), 1.0),
}
s = open(DATA).read()


def v3(t):
    return "Vector3(%s)" % ", ".join(("%g" % x) for x in t)


def view_str(v):
    return '"view": {"pos": %s, "rot": %s, "scale": %g}' % (v3(v[0]), v3(v[1]), v[2])


def patch_entry(s, ident, fn):
    m = re.search(r'\t"%s": \{.*?\},?\n(?=\t"|\})' % re.escape(ident), s, re.S)
    assert m, ident
    return s[:m.start()] + fn(m.group(0)) + s[m.end():]


def set_key(entry, key, text):
    if '"%s":' % key in entry:
        return re.sub(r'"%s": (Vector3\([^)]*\)|\{[^}]*\})' % key, lambda _m: text, entry, count=1)
    return re.sub(r'\}(,?\n)$', lambda mm: ", " + text + "}" + mm.group(1), entry.rstrip("\n") + "\n", count=1)


for wid in ("glock17", "remington870", "revolver", "scorpion", "rpg"):
    sz = sizes[wid]
    s = patch_entry(s, wid, lambda e: set_key(set_key(e, "size", '"size": ' + v3(sz)), "view", view_str(VIEWS[wid])))
s = patch_entry(s, "sledgehammer", lambda e: set_key(e, "view", view_str(VIEWS["sledgehammer"])))
for aid in ("ammo_shells", "ammo_rpg", "ammo_glock", "ammo_revolver", "ammo_scorpion"):
    s = patch_entry(s, aid, lambda e: set_key(e, "size", '"size": ' + v3(sizes[aid])))
# sledgehammer (PROPS): keep the rest of the entry, replace the size
s = re.sub(r'("sledgehammer": \{[^\n]*?"size": )Vector3\([^)]*\)', lambda m: m.group(1) + v3(sizes["sledgehammer"]), s, count=1)
# item_def: ammo keeps its own size when it has one
if 'if not a.has("size")' not in s:
    s = s.replace('a["size"] = Vector3(0.1, 0.06, 0.14)', 'if not a.has("size"):\n\t\t\ta["size"] = Vector3(0.1, 0.06, 0.14)')
open(DATA, "w").write(s)
print("patched Data.gd")
