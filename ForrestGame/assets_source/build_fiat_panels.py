# Run: blender -b -P build_fiat_panels.py -- ../../game_ready-fiatmodel/fiat126p_game.glb ../assets
"""Builds the Fiat's separate panels from the real model, plus a floor pan for the hollow shell:
  assets/parts/door_fiat.glb   the real left door (shell, glass, seals, handle, mirror); origin = hinge on the front edge
  assets/parts/hood_fiat.glb   the real front lid; origin = hinge on its rear edge (by the windscreen)
  assets/fiat_underbody.glb    floor pan, transmission tunnel, front trunk floor, bulkhead and four wheel wells
The door and hood are written in Godot vehicle space (front = -Z, left = -X, up = +Y), relative to their hinge, so a
HingedDoor at the hinge shows them exactly where they sit on the body. The right door is the left one mirrored.
The underbody is written in the car GLB's own space (front = +Z, left = +X, ground at y = 0) and goes under the
Vehicle's "Model" node next to the GLB. strip_fiat_panels.py removes the same door and lid islands from the body.
Prints the hinge / size / slot numbers that Data.gd and Vehicle.gd use."""
import bpy, bmesh, sys, os, math
import numpy as np
from mathutils import Vector
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from fiat_panels import classify

argv = sys.argv[sys.argv.index("--") + 1:]
SRC, OUT = os.path.abspath(argv[0]), os.path.abspath(argv[1])
BOX_Y = 0.74   # Vehicle origin height in the GLB (Vehicle.BOX_CENTER_MODEL_Y)

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=SRC)
body = next(o for o in bpy.data.objects if o.type == 'MESH' and o.name.startswith('Body'))

# ---------------------------------------------------------------- label islands (same rule as strip_fiat_panels.py)
bm = bmesh.new()
bm.from_mesh(body.data)
bm.faces.ensure_lookup_table()
label = {}
seen = set()
mats = body.data.materials
for f in bm.faces:
    if f.index in seen:
        continue
    comp, stack = [], [f]
    seen.add(f.index)
    while stack:
        g = stack.pop()
        comp.append(g.index)
        for e in g.edges:
            for h in e.link_faces:
                if h.index not in seen:
                    seen.add(h.index)
                    stack.append(h)
    vs = np.array([v.co[:] for i in comp for v in bm.faces[i].verts])
    gl = np.stack([vs[:, 0], vs[:, 2], -vs[:, 1]], 1)        # Blender (x, y, z) -> glTF (x, z, -y)
    k = classify(gl.min(0), gl.max(0), len(comp), mats[bm.faces[comp[0]].material_index].name)
    if k:
        for i in comp:
            label[i] = k
bm.free()


def extract(name, keep):
    """Copy of the body with only the faces labelled `keep`, unskinned."""
    ob = body.copy()
    ob.data = body.data.copy()
    ob.name = ob.data.name = name
    bpy.context.collection.objects.link(ob)
    ob.parent = None
    ob.matrix_world = body.matrix_world.copy()
    for m in list(ob.modifiers):
        ob.modifiers.remove(m)
    ob.vertex_groups.clear()
    b = bmesh.new()
    b.from_mesh(ob.data)
    b.faces.ensure_lookup_table()
    bmesh.ops.delete(b, geom=[f for f in b.faces if label.get(f.index) != keep], context='FACES')
    b.to_mesh(ob.data)
    b.free()
    # drop materials no face uses
    used = {p.material_index for p in ob.data.polygons}
    for i in reversed(range(len(ob.data.materials))):
        if i not in used:
            ob.data.materials.pop(index=i)
    return ob


def to_vehicle(co):
    return np.array([-co[0], co[2] - BOX_Y, co[1]])     # GLB faces +Z; the Vehicle's Model node is turned 180 deg


def place(ob, hinge):
    """Move the mesh into vehicle space relative to `hinge` (Blender (x, y, z) = glTF (x, -z, y) on export). That is a
    half turn about Z plus a shift; applied as an object transform so the imported custom normals turn with it."""
    from mathutils import Matrix
    ob.matrix_world = Matrix.Translation((-hinge[0], hinge[2], -BOX_Y - hinge[1])) @ Matrix.Rotation(math.pi, 4, 'Z')
    bpy.ops.object.select_all(action='DESELECT')
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    P = np.array([[v.co.x, v.co.z, -v.co.y] for v in ob.data.vertices])   # local glTF coords
    return P.min(0), P.max(0)


def export(ob, path):
    bpy.ops.object.select_all(action='DESELECT')
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    bpy.ops.export_scene.gltf(filepath=path, export_format='GLB', use_selection=True, export_yup=True,
                              export_skins=False, export_animations=False, export_morph=False,
                              export_image_format='JPEG', export_jpeg_quality=85, export_apply=True)
    print("wrote", path, os.path.getsize(path) // 1024, "KB")


def report(name, hinge, lo, hi):
    c = (lo + hi) * 0.5
    print("%s: hinge(vehicle) %s  local aabb %s..%s  size %s  centre->hinge %s  slot(centre) %s" % (
        name, np.round(hinge, 3), np.round(lo, 3), np.round(hi, 3), np.round(hi - lo, 3), np.round(-c, 3), np.round(hinge + c, 3)))


# ---------------------------------------------------------------- left door
door = extract("door_fiat", "door_L")
V = np.array([to_vehicle(v.co) for v in door.data.vertices])
front = V[V[:, 2] < V[:, 2].min() + 0.05]
hinge = np.array([front[:, 0].min(), 0.0, V[:, 2].min()])        # outer skin, front edge
lo, hi = place(door, hinge)
report("door_fiat", hinge, lo, hi)
export(door, os.path.join(OUT, "parts", "door_fiat.glb"))

# ---------------------------------------------------------------- front lid
hood = extract("hood_fiat", "hood")
V = np.array([to_vehicle(v.co) for v in hood.data.vertices])
rear = V[V[:, 2] > V[:, 2].max() - 0.04]
hinge = np.array([0.0, rear[:, 1].max(), V[:, 2].max()])           # top of the rear edge
lo, hi = place(hood, hinge)
report("hood_fiat", hinge, lo, hi)
export(hood, os.path.join(OUT, "parts", "hood_fiat.glb"))

# ---------------------------------------------------------------- underbody (Blender coords of the GLB: front = -Y, left = +X)
def mat(name, rgb, rough):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    p = m.node_tree.nodes["Principled BSDF"]
    p.inputs["Base Color"].default_value = (*rgb, 1.0)
    p.inputs["Roughness"].default_value = rough
    p.inputs["Metallic"].default_value = 0.0
    return m

M_UNDER = mat("Fiat_Underbody", (0.035, 0.035, 0.037), 0.85)
M_FLOOR = mat("Fiat_Floor_Mat", (0.07, 0.065, 0.06), 0.95)
ub = bmesh.new()
T = 0.012


def box(x0, x1, y0, y1, z0, z1, mi):
    r = bmesh.ops.create_cube(ub, size=1.0)
    for v in r["verts"]:
        v.co = Vector((x0 if v.co.x < 0 else x1, y0 if v.co.y < 0 else y1, z0 if v.co.z < 0 else z1))
    for f in {f for v in r["verts"] for f in v.link_faces}:
        f.material_index = mi


FLOOR_Z = 0.19
SILL_X = 0.62
FRONT_C, REAR_C = -0.98, 0.86      # wheel centres (Blender y)
ARCH_R, ARCH_Z = 0.40, 0.28        # wheel-well arch radius / centre height
FRONT_W, REAR_W = 0.30, 0.355      # inner wall of the front / rear wheel wells (|x|)
FIREWALL_Y = -0.64

# cabin floor with a transmission tunnel
box(-SILL_X, SILL_X, FRONT_C + ARCH_R, REAR_C - ARCH_R, FLOOR_Z, FLOOR_Z + T, 1)
box(-FRONT_W, FRONT_W, FIREWALL_Y, FRONT_C + ARCH_R, FLOOR_Z, FLOOR_Z + T, 1)
box(-0.09, 0.09, FIREWALL_Y, REAR_C - ARCH_R, FLOOR_Z + T, 0.30, 0)
# front trunk: floor between the wells, bulkhead to the cabin, belly pan under the nose
box(-FRONT_W, FRONT_W, -1.40, FIREWALL_Y, 0.265, 0.265 + T, 0)
box(-0.56, 0.56, FIREWALL_Y - T, FIREWALL_Y, FLOOR_Z, 0.80, 0)
box(-FRONT_W, FRONT_W, -1.42, -1.40, 0.20, 0.30, 0)
box(-0.58, 0.58, -1.43, FRONT_C - ARCH_R, 0.20, 0.20 + T, 0)
# engine bay floor between the rear wells, and the tail behind them
box(-REAR_W, REAR_W, REAR_C - ARCH_R, 1.40, 0.22, 0.22 + T, 0)
box(-0.58, 0.58, REAR_C + ARCH_R, 1.40, 0.22, 0.22 + T, 0)


def well(cy, w, side):
    """Wheel well: a D-shaped inner wall at |x| = w and a half-tube roof out to the sill."""
    n = 14
    xs = (w, SILL_X) if side > 0 else (-SILL_X, -w)
    wall_x = w * side
    pts = [Vector((wall_x, cy + ARCH_R, FLOOR_Z))]
    for i in range(n + 1):
        a = math.pi * i / n
        pts.append(Vector((wall_x, cy + ARCH_R * math.cos(a), ARCH_Z + ARCH_R * math.sin(a))))
    pts.append(Vector((wall_x, cy - ARCH_R, FLOOR_Z)))
    vs = [ub.verts.new(p) for p in pts]
    f = ub.faces.new(vs)
    f.material_index = 0
    ring0, ring1 = [], []
    for i in range(n + 1):
        a = math.pi * i / n
        y, z = cy + ARCH_R * math.cos(a), ARCH_Z + ARCH_R * math.sin(a)
        ring0.append(ub.verts.new((xs[0], y, z)))
        ring1.append(ub.verts.new((xs[1], y, z)))
    for i in range(n):
        f = ub.faces.new((ring0[i], ring1[i], ring1[i + 1], ring0[i + 1]))
        f.material_index = 0
    # straight drop from the arch ends to the floor line, closing the well front and back
    for y in (cy - ARCH_R, cy + ARCH_R):
        a = ub.verts.new((xs[0], y, FLOOR_Z)); b = ub.verts.new((xs[1], y, FLOOR_Z))
        c = ub.verts.new((xs[1], y, ARCH_Z)); d = ub.verts.new((xs[0], y, ARCH_Z))
        ub.faces.new((a, b, c, d)).material_index = 0


for cy, w in ((FRONT_C, FRONT_W), (REAR_C, REAR_W)):
    for side in (1, -1):
        well(cy, w, side)

me = bpy.data.meshes.new("fiat_underbody")
ub.to_mesh(me)
ub.free()
under = bpy.data.objects.new("fiat_underbody", me)
bpy.context.collection.objects.link(under)
me.materials.append(M_UNDER)
me.materials.append(M_FLOOR)
for p in me.polygons:
    p.use_smooth = False
export(under, os.path.join(OUT, "fiat_underbody.glb"))
print("underbody tris", sum(len(p.vertices) - 2 for p in me.polygons))
