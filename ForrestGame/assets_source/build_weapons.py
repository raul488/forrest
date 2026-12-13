"""Forrest weapons + ammo, modelled by hand in Blender (bmesh helpers + one function per model).

Run inside Blender (MifBlender run_python):
    import sys; sys.path.insert(0, ".../assets_source"); import build_weapons as bw; bw.build("glock17"); bw.export("glock17")
    bw.build_all()
Conventions: metres, +Y = muzzle / forward, +Z up, +X right. Each model is ONE mesh object named after its id, transforms applied,
origin at the functional pivot (grip centre). glTF export turns Blender (x,y,z) into Godot (x,z,-y), so Godot forward = -Z.
Textures: ambientCG CC0 sets, packed by prep_textures.py into assets_source/tex (colour / normal / G=rough B=metal).
Per-part tint = vertex colour (multiplied with the base colour map), so two materials (metal + poly|wood) cover a whole gun.
"""
import bpy, bmesh, math, os, shutil
from math import pi, sin, cos, radians, atan2, sqrt
from mathutils import Vector, Matrix

SRC = "/home/raul/Downloads/fiat126p/ForrestGame/assets_source"
GAME = "/home/raul/Downloads/fiat126p/ForrestGame"
TEX = SRC + "/tex"
V = Vector

# ---------------------------------------------------------------------------------------------- materials
MATS = {   # key -> (texture set, size, (tile_u, tile_v) default metres per repeat, metallic scale)
    "steel": ("Metal038", 1024), "steel_s": ("Metal038", 512),
    "bright": ("Metal054A", 1024), "bright_s": ("Metal054A", 512),
    "olive": ("PaintOlive", 1024), "olive_s": ("PaintOlive", 512),
    "poly": ("Plastic010", 1024), "poly_s": ("Plastic010", 512),
    "rubber": ("Rubber004", 1024), "rubber_s": ("Rubber004", 512),
    "walnut": ("Wood099", 1024), "ash": ("Wood095", 1024), "pine": ("Wood092", 1024),
}
_mat_cache = {}
INFO = {}


def material(key):
    """Principled BSDF: colour (sRGB) x vertex colour, normal map, G roughness / B metallic from the packed map."""
    old = bpy.data.materials.get("mat_" + key)
    if old is not None:
        return old
    sid, size = MATS[key]
    m = bpy.data.materials.new("mat_" + key)
    m.use_nodes = True
    m.use_backface_culling = True
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial"); out.location = (900, 0)
    bs = nt.nodes.new("ShaderNodeBsdfPrincipled"); bs.location = (600, 0)
    nt.links.new(bs.outputs["BSDF"], out.inputs["Surface"])

    def img(tag, cs, x, y):
        n = nt.nodes.new("ShaderNodeTexImage"); n.location = (x, y)
        im = bpy.data.images.load("%s/%s_%d_%s.jpg" % (TEX, sid, size, tag), check_existing=True)
        im.colorspace_settings.name = cs
        im.pack()
        n.image = im
        n.name = n.label = "%s_%s" % (sid, tag)
        return n
    c = img("c", "sRGB", -700, 300)
    n = img("n", "Non-Color", -700, -50)
    mr = img("mr", "Non-Color", -700, -400)
    vc = nt.nodes.new("ShaderNodeVertexColor"); vc.layer_name = "COLOR_0"; vc.location = (-700, 600)
    mix = nt.nodes.new("ShaderNodeMix"); mix.data_type = "RGBA"; mix.blend_type = "MULTIPLY"; mix.location = (-300, 400)
    mix.inputs[0].default_value = 1.0
    nt.links.new(c.outputs["Color"], mix.inputs[6])
    nt.links.new(vc.outputs["Color"], mix.inputs[7])
    nt.links.new(mix.outputs[2], bs.inputs["Base Color"])
    nm = nt.nodes.new("ShaderNodeNormalMap"); nm.location = (-300, -50)
    nt.links.new(n.outputs["Color"], nm.inputs["Color"])
    nt.links.new(nm.outputs["Normal"], bs.inputs["Normal"])
    sep = nt.nodes.new("ShaderNodeSeparateColor"); sep.location = (-300, -400)
    nt.links.new(mr.outputs["Color"], sep.inputs["Color"])
    nt.links.new(sep.outputs["Green"], bs.inputs["Roughness"])
    nt.links.new(sep.outputs["Blue"], bs.inputs["Metallic"])
    _mat_cache[key] = m
    return m


# ---------------------------------------------------------------------------------------------- bmesh primitives
def _face(bm, vs):
    out = []
    for v in vs:
        if not out or out[-1] is not v:
            out.append(v)
    if len(out) > 1 and out[0] is out[-1]:
        out.pop()
    if len(out) < 3 or len(set(out)) < 3:
        return None
    try:
        return bm.faces.new(out)
    except ValueError:
        return None


def _fix(bm):
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return bm


def join(*bms):
    """Merge bmeshes (or lists of them) into the first one."""
    flat = []
    for b in bms:
        flat.extend(b if isinstance(b, (list, tuple)) else [b])
    dst = flat[0]
    for s in flat[1:]:
        me = bpy.data.meshes.new("_j")
        s.to_mesh(me)
        dst.from_mesh(me)
        bpy.data.meshes.remove(me)
        s.free()
    return dst


def loft(rings, close=True, caps=True):
    """rings: list of lists of Vector (same length). Quads between neighbouring rings, ngon caps."""
    bm = bmesh.new()
    vr = [[bm.verts.new(p) for p in r] for r in rings]
    n = len(rings[0])
    for a in range(len(vr) - 1):
        for i in range(n if close else n - 1):
            _face(bm, [vr[a][i], vr[a][(i + 1) % n], vr[a + 1][(i + 1) % n], vr[a + 1][i]])
    if caps and close:
        _face(bm, vr[0])
        _face(bm, vr[-1][::-1])
    return _fix(bm)


def lathe(prof, axis="y", c=(0, 0, 0), segs=24, sx=1.0, sz=1.0, closed=False, rmod=None, rot=0.0):
    """Revolve [(t, r), ...] about `axis` through c. r<=0 = pole. closed=True joins last point to first (hollow ring).
    sx/sz squash the section, rmod(angle) scales radius (polygonal rifling etc)."""
    bm = bmesh.new()
    rings = []
    for (t, r) in prof:
        if r <= 1e-9:
            v = bm.verts.new(_perm((0, t, 0), axis, c))
            rings.append([v] * segs)
            continue
        ring = []
        for i in range(segs):
            a = rot + 2 * pi * i / segs
            k = r * (rmod(a) if rmod else 1.0)
            ring.append(bm.verts.new(_perm((k * cos(a) * sx, t, k * sin(a) * sz), axis, c)))
        rings.append(ring)
    last = len(rings) if closed else len(rings) - 1
    for j in range(last):
        A, B = rings[j], rings[(j + 1) % len(rings)]
        for i in range(segs):
            _face(bm, [A[i], A[(i + 1) % segs], B[(i + 1) % segs], B[i]])
    if not closed:
        for ring, flip in ((rings[0], True), (rings[-1], False)):
            if ring[0] is not ring[1]:
                _face(bm, ring[::-1] if flip else ring)
    return _fix(bm)


def _perm(p, axis, c):
    a, t, b = p
    if axis == "y":
        q = (a, t, b)
    elif axis == "x":
        q = (t, a, b)
    else:
        q = (a, b, t)
    return V((q[0] + c[0], q[1] + c[1], q[2] + c[2]))


def cyl(c, r, L, axis="y", segs=20, r2=None, sx=1.0, sz=1.0):
    return lathe([(-L / 2, r), (L / 2, r if r2 is None else r2)], axis, c, segs, sx, sz)


def box(c, s, r=0.0):
    """Axis aligned box centred at c with size s=(x,y,z); r>0 rounds the 4 edges along Y (rrect loft)."""
    if r > 0:
        return loft([rrect(V((c[0], c[1] - s[1] / 2, c[2])), V((1, 0, 0)), V((0, 0, 1)), s[0], s[2], r),
                     rrect(V((c[0], c[1] + s[1] / 2, c[2])), V((1, 0, 0)), V((0, 0, 1)), s[0], s[2], r)])
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=V(s), verts=bm.verts)
    bmesh.ops.translate(bm, vec=V(c), verts=bm.verts)
    return bm


def rrect(c, ex, ey, w, h, r, nc=3):
    """Rounded rectangle ring around c in the plane (ex, ey), counter-clockwise seen from ex x ey."""
    r = min(r, w / 2 - 1e-6, h / 2 - 1e-6)
    pts = []
    if r <= 0 or nc <= 0:
        for sx_, sy_ in ((1, 1), (-1, 1), (-1, -1), (1, -1)):
            pts.append(c + ex * (sx_ * w / 2) + ey * (sy_ * h / 2))
        return pts
    for (cx_, cy_, a0) in ((1, 1, 0), (-1, 1, 90), (-1, -1, 180), (1, -1, 270)):
        for k in range(nc + 1):
            a = radians(a0 + 90.0 * k / nc)
            pts.append(c + ex * (cx_ * (w / 2 - r) + r * cos(a)) + ey * (cy_ * (h / 2 - r) + r * sin(a)))
    return pts


def ellipse(c, ex, ey, rx, ry, n=16):
    return [c + ex * (rx * cos(2 * pi * i / n)) + ey * (ry * sin(2 * pi * i / n)) for i in range(n)]


def fillet2d(pts, rad, n=4):
    """Round the corners of a closed 2D polygon [(a,b)...]; rad scalar or per-vertex list (0 = keep sharp)."""
    N = len(pts)
    rl = rad if isinstance(rad, (list, tuple)) else [rad] * N
    out = []
    for i in range(N):
        p0, p1, p2 = V(pts[i - 1]), V(pts[i]), V(pts[(i + 1) % N])
        r = rl[i]
        if r <= 0:
            out.append(tuple(p1))
            continue
        d1 = (p0 - p1).normalized(); d2 = (p2 - p1).normalized()
        ang = d1.angle(d2)
        if ang < 1e-3 or abs(ang - pi) < 1e-3:
            out.append(tuple(p1))
            continue
        t = r / math.tan(ang / 2)
        t = min(t, (p0 - p1).length * 0.49, (p2 - p1).length * 0.49)
        r = t * math.tan(ang / 2)
        a = p1 + d1 * t; b = p1 + d2 * t
        bis = (d1 + d2).normalized()
        cen = p1 + bis * (r / math.sin(ang / 2))
        va, vb = (a - cen), (b - cen)
        a0 = atan2(va.y, va.x); a1 = atan2(vb.y, vb.x)
        da = (a1 - a0 + pi) % (2 * pi) - pi
        for k in range(n + 1):
            q = a0 + da * k / n
            out.append((cen.x + r * cos(q), cen.y + r * sin(q)))
    return out


def prism(pts, lo, hi, plane="yz"):
    """Extrude closed 2D polygon [(a,b)...] between lo..hi along the plane normal.
    plane yz -> (x, a, b)   xz -> (a, y, b)   xy -> (a, b, z)."""
    bm = bmesh.new()

    def P(p, d):
        return {"yz": V((d, p[0], p[1])), "xz": V((p[0], d, p[1])), "xy": V((p[0], p[1], d))}[plane]
    A = [bm.verts.new(P(p, lo)) for p in pts]
    B = [bm.verts.new(P(p, hi)) for p in pts]
    n = len(pts)
    for i in range(n):
        _face(bm, [A[i], A[(i + 1) % n], B[(i + 1) % n], B[i]])
    _face(bm, A[::-1])
    _face(bm, B)
    return _fix(bm)


def sweep(path, section, closed=False, up=V((1, 0, 0)), caps=True):
    """Sweep a 2D section [(u,v)...] (u along `up`-ish, v along the normal) along the 3D polyline `path`."""
    n = len(path)
    rings = []
    for i in range(n):
        if closed:
            t = (path[(i + 1) % n] - path[i - 1]).normalized()
        else:
            t = (path[min(i + 1, n - 1)] - path[max(i - 1, 0)]).normalized()
        u = (up - t * up.dot(t)).normalized()
        w = t.cross(u)
        rings.append([path[i] + u * a + w * b for (a, b) in section])
    bm = loft(rings, True, caps and not closed)
    if closed:   # stitch last -> first
        bm.free()
        bm = bmesh.new()
        vr = [[bm.verts.new(p) for p in r] for r in rings]
        m = len(section)
        for a in range(n):
            for i in range(m):
                _face(bm, [vr[a][i], vr[a][(i + 1) % m], vr[(a + 1) % n][(i + 1) % m], vr[(a + 1) % n][i]])
        _fix(bm)
    return bm


def xf(bm, M):
    bmesh.ops.transform(bm, matrix=M, verts=bm.verts)
    return bm


def move(bm, v):
    bmesh.ops.translate(bm, vec=V(v), verts=bm.verts)
    return bm


def rotx(bm, deg, about=(0, 0, 0)):
    M = Matrix.Translation(V(about)) @ Matrix.Rotation(radians(deg), 4, "X") @ Matrix.Translation(-V(about))
    return xf(bm, M)


def roty(bm, deg, about=(0, 0, 0)):
    M = Matrix.Translation(V(about)) @ Matrix.Rotation(radians(deg), 4, "Y") @ Matrix.Translation(-V(about))
    return xf(bm, M)


def rotz(bm, deg, about=(0, 0, 0)):
    M = Matrix.Translation(V(about)) @ Matrix.Rotation(radians(deg), 4, "Z") @ Matrix.Translation(-V(about))
    return xf(bm, M)


def mirror_x(bm):
    """Copy mirrored across x=0 (returns a new bmesh)."""
    c = bm.copy()
    bmesh.ops.scale(c, vec=V((-1, 1, 1)), verts=c.verts)
    bmesh.ops.reverse_faces(c, faces=c.faces)
    return c


def repeat(make, n, step, axis=1):
    """n copies of make(i) offset by step along axis (0/1/2) -> one bmesh"""
    out = []
    for i in range(n):
        b = make(i)
        d = [0, 0, 0]; d[axis] = step * i
        move(b, d)
        out.append(b)
    return join(out)


def flip(bm):
    bmesh.ops.reverse_faces(bm, faces=bm.faces)
    return bm


def pyramid_bumps(pts, size, h, plane_x, side, n=3):
    """Stipple: little n-sided pyramids (open base) standing on the x=plane_x wall at the (y,z) positions pts."""
    bm = bmesh.new()
    s = size / 2
    for (y, z) in pts:
        b = [bm.verts.new(V((plane_x, y + s * cos(2 * pi * i / n + 0.5), z + s * sin(2 * pi * i / n + 0.5)))) for i in range(n)]
        t = bm.verts.new(V((plane_x + side * h, y, z)))
        for i in range(n):
            _face(bm, [b[i], b[(i + 1) % n], t])
    return _fix(bm)


# ---------------------------------------------------------------------------------------------- model assembly
_WORK = None


def _coll():
    global _WORK
    if _WORK is None or _WORK.name not in bpy.data.collections:
        _WORK = bpy.data.collections.get("work") or bpy.data.collections.new("work")
        if _WORK.name not in bpy.context.scene.collection.children:
            bpy.context.scene.collection.children.link(_WORK)
    return _WORK


def _obj_from(bm, name):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    ob = bpy.data.objects.new(name, me)
    _coll().objects.link(ob)
    return ob


def _del(ob):
    me = ob.data
    bpy.data.objects.remove(ob, do_unlink=True)
    if me.users == 0:
        bpy.data.meshes.remove(me)


class Model:
    def __init__(self, name, pivot=(0, 0, 0), mats=("steel", "poly")):
        self.name = name
        self.pivot = V(pivot)
        self.mats = list(mats)
        self.meshes = []
        self.log = []

    def add(self, bm, mat=0, col=(1, 1, 1), tile=0.3, bevel=0.0004, segs=1, cut=None, angle=32, uaxis=None,
            off=(0, 0), tv=None, swap=False, name="part", nobevel=False):
        """Finish one part: boolean-cut `cut` bmeshes, bevel the sharp edges, UV (metric box projection), tint, material."""
        mat_i = self.mats.index(mat) if isinstance(mat, str) else mat
        if bm is None:
            return
        ob = _obj_from(bm, name)
        bm.free()
        tmp = []
        if cut:
            cb = join(cut) if isinstance(cut, (list, tuple)) else cut
            co = _obj_from(cb, "cutter"); cb.free()
            m = ob.modifiers.new("cut", "BOOLEAN")
            m.operation = "DIFFERENCE"; m.solver = "EXACT"; m.object = co; m.use_self = True
            tmp.append(co)
        if bevel > 0 and not nobevel:
            m = ob.modifiers.new("bev", "BEVEL")
            m.width = bevel; m.segments = segs; m.limit_method = "ANGLE"; m.angle_limit = radians(angle)
        dg = bpy.context.evaluated_depsgraph_get()
        ev = ob.evaluated_get(dg)
        me = bpy.data.meshes.new_from_object(ev)
        for t in tmp:
            _del(t)
        _del(ob)
        b2 = bmesh.new()
        b2.from_mesh(me)
        bpy.data.meshes.remove(me)
        bmesh.ops.remove_doubles(b2, verts=b2.verts, dist=1e-7)
        bmesh.ops.dissolve_degenerate(b2, dist=1e-8, edges=b2.edges)
        _fix(b2)
        uv = b2.loops.layers.uv.verify()
        cl = b2.loops.layers.float_color.get("COLOR_0") or b2.loops.layers.float_color.new("COLOR_0")
        tu = tile
        tvv = tv if tv else tile
        for f in b2.faces:
            n = f.normal
            ax = max(range(3), key=lambda i: abs(n[i]))
            f.material_index = mat_i
            for lp in f.loops:
                p = lp.vert.co
                if uaxis == "y":
                    a, b = ((p.y, p.z), (p.y, p.x), (p.x, p.z))[ax]
                elif uaxis == "x":
                    a, b = ((p.y, p.z), (p.x, p.y), (p.x, p.z))[ax] if False else ((p.y, p.z), (p.x, p.z), (p.x, p.y))[ax]
                elif uaxis == "z":
                    a, b = ((p.z, p.y), (p.z, p.x), (p.x, p.y))[ax]
                else:
                    a, b = ((p.y, p.z), (p.x, p.z), (p.x, p.y))[ax]
                if swap:
                    a, b = b, a
                lp[uv].uv = ((a + off[0]) / tu, (b + off[1]) / tvv)
                lp[cl] = (col[0], col[1], col[2], 1.0)
        self.meshes.append(b2)
        self.log.append((name, sum(len(f.verts) - 2 for f in b2.faces)))
        return b2

    def finish(self, sharp=50, report=True):
        """Merge parts, shift by -pivot, smooth + split-normals by angle, create the object. Returns the object."""
        for old in [o for o in bpy.data.objects if o.name == self.name]:
            _del(old)
        for me in [m for m in bpy.data.meshes if m.name == self.name]:
            bpy.data.meshes.remove(me)
        master = bmesh.new()
        for b in self.meshes:
            me = bpy.data.meshes.new("_t")
            b.to_mesh(me)
            master.from_mesh(me)
            bpy.data.meshes.remove(me)
            b.free()
        self.meshes = []
        bmesh.ops.translate(master, vec=-self.pivot, verts=master.verts)
        thr = radians(sharp)
        for f in master.faces:
            f.smooth = True
        for e in master.edges:
            lf = e.link_faces
            e.smooth = not (len(lf) == 2 and lf[0].normal.angle(lf[1].normal, 0) > thr)
        me = bpy.data.meshes.new(self.name)
        master.to_mesh(me)
        tris = sum(len(f.verts) - 2 for f in master.faces)
        master.free()
        for k in self.mats:
            me.materials.append(material(k))
        ob = bpy.data.objects.new(self.name, me)
        _coll().objects.link(ob)
        bb = [ob.matrix_world @ V(c) for c in ob.bound_box]
        mn = V((min(v.x for v in bb), min(v.y for v in bb), min(v.z for v in bb)))
        mx = V((max(v.x for v in bb), max(v.y for v in bb), max(v.z for v in bb)))
        self.info = {"name": self.name, "tris": tris, "verts": len(me.vertices), "min": tuple(round(x, 4) for x in mn),
                     "max": tuple(round(x, 4) for x in mx), "size": tuple(round(x, 4) for x in (mx - mn)), "mats": self.mats, "parts": sorted(self.log, key=lambda t: -t[1])[:12]}
        INFO[self.name] = self.info
        return ob


# ---------------------------------------------------------------------------------------------- export
def export(name, copy=True):
    ob = bpy.data.objects[name]
    for o in bpy.data.objects:
        o.select_set(False)
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    path = "%s/export/%s.glb" % (SRC, name)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_yup=True, export_apply=False,
                              export_materials="EXPORT", export_image_format="AUTO", export_vertex_color="MATERIAL",
                              export_normals=True, export_tangents=False, export_cameras=False, export_lights=False)
    if copy:
        os.makedirs(GAME + "/assets/parts", exist_ok=True)
        shutil.copyfile(path, "%s/assets/parts/%s.glb" % (GAME, name))
    return path, os.path.getsize(path)


# ================================================================================================ MODELS
# Design space per model: authored around the bore axis, shifted to the grip centre by Model(pivot=...).
DARK = (0.16, 0.16, 0.17)       # black polymer tint (x Plastic010 grey)


def _rot_about(bm, deg, about):
    return rotx(bm, deg, about)


def glock17():
    """Glock 17 Gen3-style: black slide (serrations, ejection port, sights, barrel with crown + bore), polymer frame with
    rail slots, trigger guard, finger grooves, stippling, pins, slide stop, takedown, mag catch."""
    m = Model("glock17", pivot=(0, 0.030, -0.062), mats=("steel", "poly"))
    hx = 0.01275
    SL = (0.62, 0.64, 0.68)
    # ---------------- slide
    sec = fillet2d([(-hx, -0.0135), (hx, -0.0135), (hx, 0.0185), (-hx, 0.0185)], [0.0006, 0.0006, 0.0035, 0.0035], 4)
    slide = prism(sec, 0.0, 0.186, "xz")
    cuts = []
    cuts.append(prism([(0.1745, 0.021), (0.188, 0.021), (0.188, 0.0085)], -0.02, 0.02, "yz"))            # front top slope
    cuts.append(prism([(-0.002, 0.021), (0.0065, 0.021), (-0.002, 0.0125)], -0.02, 0.02, "yz"))          # rear top chamfer
    cuts.append(box((0.0075, 0.0715, 0.011), (0.0135, 0.047, 0.018)))                                   # ejection port (right)
    for i in range(5):                                                                                  # rear serrations
        y = 0.012 + i * 0.0050
        for sgn in (1, -1):
            cuts.append(box((sgn * (hx - 0.0006 + 0.0006), y, 0.0013), (0.0024, 0.0017, 0.0236)))
    for i in range(3):                                                                                  # front serrations
        y = 0.1530 + i * 0.0050
        for sgn in (1, -1):
            cuts.append(box((sgn * hx, y, 0.0), (0.0024, 0.0017, 0.0170)))
    cuts.append(cyl((0, 0.0005, 0.0035), 0.0022, 0.007, "y", 10))                                        # firing pin hole
    cuts.append(cyl((0, 0.182, 0.0), 0.0098, 0.012, "y", 20))                                            # muzzle opening
    m.add(slide, "steel", col=SL, tile=0.25, cut=cuts, bevel=0.0004, segs=1, name="slide")
    # rear plate details + extractor
    m.add(box((0, -0.0007, 0.0020), (0.0215, 0.0016, 0.0215), 0.0008), "steel", col=(0.5, 0.52, 0.55), tile=0.2, name="rearplate")
    m.add(box((hx + 0.0004, 0.0565, 0.0075), (0.0010, 0.0100, 0.0042)), "steel", col=(0.9, 0.9, 0.95), tile=0.1, name="extractor")
    # sights
    rs = box((0, 0.0090, 0.0210), (0.0132, 0.0085, 0.0052))
    rn = box((0, 0.0075, 0.0229), (0.0036, 0.0120, 0.0040))
    m.add(rs, "steel", col=(0.5, 0.52, 0.55), tile=0.1, cut=[rn], bevel=0.0003, name="rear_sight")
    fs = prism([(0.1595, 0.0183), (0.1640, 0.0230), (0.1685, 0.0230), (0.1685, 0.0183)], -0.0022, 0.0022, "yz")
    m.add(fs, "steel", col=(0.5, 0.52, 0.55), tile=0.1, bevel=0.0003, name="front_sight")
    m.add(cyl((0, 0.1642, 0.0213), 0.0014, 0.0012, "y", 12), "poly", col=(1.0, 1.0, 1.0), nobevel=True, name="sight_dot")
    # ---------------- barrel (chamber block visible in the port, round muzzle with crown + inset bore)
    blk = box((0, 0.0760, 0.0030), (0.0150, 0.0520, 0.0128))
    m.add(blk, "steel", col=(0.85, 0.85, 0.9), tile=0.2, bevel=0.0004, name="chamber")
    bar = lathe([(0.090, 0.0), (0.090, 0.0085), (0.1845, 0.0085), (0.1872, 0.0068), (0.1872, 0.0046), (0.1700, 0.0046), (0.1700, 0.0)], "y", (0, 0, 0), 20)
    m.add(bar, "steel", col=(0.85, 0.85, 0.9), tile=0.1, bevel=0.0002, segs=1, name="barrel")
    hexr = lambda a: 1.0 / math.cos(((a % (pi / 3)) - pi / 6))   # hexagonal (polygonal) rifling
    bore = flip(lathe([(0.1702, 0.0045), (0.1869, 0.0045)], "y", (0, 0, 0), 12, closed=False, rmod=hexr, rot=0.0))
    m.add(bore, "steel", col=(0.04, 0.04, 0.045), nobevel=True, name="bore")
    # ---------------- frame
    ra = fillet2d([(0.004, -0.0125), (0.180, -0.0125), (0.180, -0.0228), (0.1745, -0.0285), (0.100, -0.0300), (0.004, -0.0300)],
                  [0.0, 0.0, 0.002, 0.0015, 0.0, 0.0], 3)
    upper = prism(ra, -0.0120, 0.0120, "yz")
    rail_cuts = [box((0, 0.1145, -0.0292), (0.030, 0.0030, 0.0040)), box((0, 0.1330, -0.0290), (0.030, 0.0030, 0.0040)),
                 box((0, 0.1515, -0.0288), (0.030, 0.0030, 0.0040)),
                 box((0, 0.0305, -0.0124), (0.0070, 0.0200, 0.0006))]
    m.add(upper, "poly", col=DARK, tile=0.2, cut=rail_cuts, bevel=0.0007, name="dust_cover")
    # grip (built upright, then raked back 18 deg about its top)
    piv = (0.034, -0.020)
    RK = -18.0

    def rg(y, z):
        a = radians(RK); dy, dz = y - piv[0], z - piv[1]
        return (piv[0] + dy * cos(a) - dz * sin(a), piv[1] + dy * sin(a) + dz * cos(a))
    gp = fillet2d([(0.008, -0.016), (0.058, -0.016), (0.058, -0.114), (0.006, -0.114), (0.004, -0.058)],
                  [0.004, 0.003, 0.003, 0.003, 0.0], 3)
    grip = prism(gp, -0.0148, 0.0148, "yz")
    gcut = [cyl((0.0632, -0.0510 - 0.0166 * k, 0.0), 0.0066, 0.034, "x", 18) for k in range(3)]
    gcut = join(gcut)
    rotx(grip, RK, (0, piv[0], piv[1])); rotx(gcut, RK, (0, piv[0], piv[1]))
    m.add(grip, "poly", col=DARK, tile=0.2, cut=[gcut], bevel=0.0025, segs=3, angle=35, name="grip")
    # base plate + mag well shadow
    bp = box((0, 0.0330, -0.1175), (0.0300, 0.0580, 0.0070), 0.0012)
    rotx(bp, RK, (0, piv[0], piv[1]))
    m.add(bp, "poly", col=(0.07, 0.07, 0.075), tile=0.1, bevel=0.0008, name="baseplate")
    # stipple on the grip panels and ridges on the front/back straps
    pts = []
    rows = 0
    z = -0.040
    while z > -0.104:
        yy = 0.014 + (0.00225 if rows % 2 else 0.0)
        while yy < 0.054:
            pts.append((yy, z))
            yy += 0.0045
        z -= 0.0030
        rows += 1
    st = join(pyramid_bumps(pts, 0.0026, 0.00045, 0.0148, 1), pyramid_bumps(pts, 0.0026, 0.00045, -0.0148, -1))
    rotx(st, RK, (0, piv[0], piv[1]))
    m.add(st, "poly", col=DARK, tile=0.1, nobevel=True, name="stipple")
    # trigger guard (swept rounded loop) + trigger
    path = [V((0, y, z)) for (y, z) in fillet2d([(0.100, -0.0285), (0.100, -0.0510), (0.0475, -0.0510), (0.0560, -0.0285)], [0, 0.006, 0.004, 0], 3)]
    sect = [(-0.0075, -0.0019), (0.0075, -0.0019), (0.0075, 0.0019), (-0.0075, 0.0019)]
    tg = sweep(path, sect, closed=True)
    m.add(tg, "poly", col=DARK, tile=0.2, bevel=0.0005, name="trigger_guard")
    trg = prism(fillet2d([(0.0735, -0.0230), (0.0790, -0.0230), (0.0790, -0.0295), (0.0745, -0.0420), (0.0690, -0.0420), (0.0715, -0.0300)], 0.0008, 2), -0.0032, 0.0032, "yz")
    m.add(trg, "steel", col=(0.5, 0.52, 0.55), tile=0.1, bevel=0.0003, name="trigger")
    m.add(box((0, 0.0765, -0.0255), (0.0016, 0.0040, 0.0160)), "steel", col=(0.9, 0.9, 0.95), tile=0.1, nobevel=True, name="trigger_safety")
    # pins, slide stop, takedown, mag catch
    pins = []
    for (y, z) in ((0.0560, -0.0200), (0.0925, -0.0195), (0.0320, -0.0235)):
        pins.append(cyl((0, y, z), 0.0024, 0.0262, "x", 12))
    m.add(join(pins), "steel", col=(0.5, 0.52, 0.55), tile=0.1, bevel=0.0002, segs=1, name="pins")
    ss = fillet2d([(0.050, -0.0112), (0.090, -0.0112), (0.0945, -0.0068), (0.087, -0.0052), (0.050, -0.0052)], 0.0008, 2)
    m.add(prism(ss, -0.0152, -0.0126, "yz"), "steel", col=(0.5, 0.52, 0.55), tile=0.1, bevel=0.0003, name="slide_stop")
    td = fillet2d([(0.0615, -0.0260), (0.0780, -0.0260), (0.0780, -0.0222), (0.0700, -0.0182), (0.0615, -0.0182)], 0.0010, 2)
    m.add(prism(td, -0.0150, -0.0126, "yz"), "steel", col=(0.5, 0.52, 0.55), tile=0.1, bevel=0.0003, name="takedown")
    y1, z1 = rg(0.0520, -0.0420)
    mc = join(cyl((-0.0150, y1, z1), 0.0046, 0.0040, "x", 14), cyl((0.0150, y1, z1), 0.0046, 0.0040, "x", 14))
    m.add(mc, "steel", col=(0.5, 0.52, 0.55), tile=0.1, bevel=0.0003, name="mag_catch")
    return m.finish()


def revolver():
    """Colt-Python-style 6-shot revolver, 6 inch barrel: ventilated rib, full underlug + ejector rod, fluted cylinder with 6
    chambers, frame with window + screws, hammer with checkered spur, adjustable rear sight, walnut grips with medallions."""
    m = Model("revolver", pivot=(0, 0.034, -0.062), mats=("steel", "walnut"))
    BL = (0.50, 0.56, 0.68)       # blued steel tint
    HI = (0.80, 0.82, 0.88)       # polished / case-hardened parts
    # ---------------- frame
    fp = fillet2d([(0.0, 0.0150), (0.004, 0.0250), (0.100, 0.0250), (0.110, 0.0150), (0.110, -0.0100), (0.0960, -0.0215),
                   (0.0700, -0.0300), (0.0300, -0.0300), (0.0, -0.0170)], 0.003, 3)
    frame = prism(fp, -0.0145, 0.0145, "yz")
    cutf = [box((0, 0.0715, 0), (0.034, 0.0450, 0.0400)),                                   # cylinder window
            cyl((0, 0.0985, 0.0), 0.0155, 0.013, "y", 24)]                                      # barrel socket recess (front)
    m.add(frame, "steel", col=BL, tile=0.3, cut=cutf, bevel=0.0007, name="frame")
    # barrel shank + barrel
    shank = lathe([(0.0955, 0.0), (0.0955, 0.0140), (0.1180, 0.0140), (0.1180, 0.0122), (0.2880, 0.0108), (0.2880, 0.0)], "y", (0, 0, 0), 28)
    m.add(shank, "steel", col=BL, tile=0.3, nobevel=True, name="barrel")
    crown = lathe([(0.2860, 0.0), (0.2860, 0.0106), (0.2900, 0.0094), (0.2900, 0.0052), (0.2840, 0.0052), (0.2840, 0.0)], "y", (0, 0, 0), 28)
    m.add(crown, "steel", col=HI, tile=0.1, nobevel=True, name="crown")
    hexr = lambda a: 1.0 / math.cos(((a % (pi / 3)) - pi / 6))
    m.add(flip(lathe([(0.2845, 0.0050), (0.2897, 0.0050)], "y", (0, 0, 0), 12, rmod=hexr)), "steel", col=(0.03, 0.03, 0.035), nobevel=True, name="bore")
    # ventilated rib
    rib = box((0, 0.2000, 0.0145), (0.0100, 0.1800, 0.0070))
    vents = [box((0, 0.1250 + i * 0.0120, 0.0150), (0.0140, 0.0055, 0.0042)) for i in range(13)]
    m.add(rib, "steel", col=BL, tile=0.2, cut=vents, bevel=0.0004, name="rib")
    # underlug with ejector rod
    lp = fillet2d([(-0.0125, -0.0020), (0.0125, -0.0020), (0.0125, -0.0105), (0.0065, -0.0190), (-0.0065, -0.0190), (-0.0125, -0.0105)], [0, 0, 0.003, 0.004, 0.004, 0.003], 3)
    lug = prism(lp, 0.100, 0.2400, "xz")
    lugc = [prism([(0.2250, -0.0210), (0.2420, -0.0210), (0.2420, -0.0090)], -0.02, 0.02, "yz")]
    m.add(lug, "steel", col=BL, tile=0.3, cut=lugc, bevel=0.0005, name="underlug")
    rod = lathe([(0.1050, 0.0036), (0.2330, 0.0036), (0.2350, 0.0050), (0.2440, 0.0050), (0.2450, 0.0038), (0.2450, 0.0)], "y", (0, 0, -0.0125), 14)
    m.add(rod, "steel", col=HI, tile=0.1, nobevel=True, name="ejector_rod")
    # sights
    fsr = prism([(0.2640, 0.0175), (0.2760, 0.0245), (0.2820, 0.0245), (0.2830, 0.0175)], -0.0020, 0.0020, "yz")
    m.add(fsr, "steel", col=(0.35, 0.37, 0.42), tile=0.1, bevel=0.0003, name="front_sight")
    rsb = box((0, 0.0360, 0.0300), (0.0150, 0.0150, 0.0080))
    notch = box((0, 0.0340, 0.0335), (0.0042, 0.0300, 0.0050))
    m.add(rsb, "steel", col=BL, tile=0.1, cut=[notch], bevel=0.0004, name="rear_sight")
    m.add(cyl((0.0072, 0.0360, 0.0308), 0.0028, 0.0030, "x", 10), "steel", col=HI, tile=0.05, nobevel=True, name="sight_screw")
    # ---------------- cylinder (36 segs, 6 chambers, 6 flutes, ratchet-less rear collar)
    cy = lathe([(0.0500, 0.0), (0.0500, 0.0170), (0.0512, 0.0188), (0.0525, 0.0195), (0.0905, 0.0195), (0.0925, 0.0188), (0.0925, 0.0)], "y", (0, 0, 0), 24)
    ccut = []
    for k in range(6):
        a = radians(k * 60)
        ccut.append(cyl((0.0125 * sin(a), 0.0870, 0.0125 * cos(a)), 0.0050, 0.0190, "y", 10))
        a2 = radians(30 + k * 60)
        ccut.append(cyl((0.0200 * sin(a2), 0.0710, 0.0200 * cos(a2)), 0.0062, 0.0300, "y", 10))
    m.add(cy, "steel", col=BL, tile=0.25, cut=ccut, bevel=0.0003, segs=1, name="cylinder")
    pin = lathe([(0.0495, 0.0), (0.0495, 0.0036), (0.0935, 0.0036), (0.0935, 0.0)], "y", (0, 0, 0), 12)
    m.add(pin, "steel", col=HI, tile=0.05, nobevel=True, name="cyl_pin")
    # ---------------- hammer + trigger + guard
    hp = fillet2d([(0.0165, 0.0100), (0.0250, 0.0100), (0.0235, 0.0250), (0.0180, 0.0320), (0.0090, 0.0355), (0.0020, 0.0350),
                   (0.0030, 0.0310), (0.0100, 0.0270), (0.0140, 0.0200)], 0.0012, 2)
    ham = prism(hp, -0.0048, 0.0048, "yz")
    hgroove = [box((0, 0.0040 + i * 0.0022, 0.0336 - i * 0.0050 * 0.0), (0.0110, 0.0009, 0.0100)) for i in range(0)]
    chk = []
    for i in range(6):
        chk.append(prism([(0.0000 + i * 0.0021 - 0.0004, 0.0375), (0.0000 + i * 0.0021 + 0.0004, 0.0375), (0.0035 + i * 0.0021, 0.0300), (0.0027 + i * 0.0021, 0.0300)], -0.0030, 0.0030, "yz"))
    m.add(ham, "steel", col=HI, tile=0.1, cut=chk, bevel=0.0004, name="hammer")
    gpth = [V((0, y, z)) for (y, z) in fillet2d([(0.092, -0.0260), (0.092, -0.0490), (0.0390, -0.0490), (0.0340, -0.0262)], [0, 0.007, 0.005, 0], 3)]
    gsec = [(-0.0052, -0.0021), (0.0052, -0.0021), (0.0052, 0.0021), (-0.0052, 0.0021)]
    m.add(sweep(gpth, gsec, closed=True), "steel", col=BL, tile=0.2, bevel=0.0004, name="trigger_guard")
    tp = fillet2d([(0.0500, -0.0130), (0.0600, -0.0130), (0.0585, -0.0270), (0.0560, -0.0400), (0.0470, -0.0400), (0.0500, -0.0270)], 0.0010, 2)
    m.add(prism(tp, -0.0040, 0.0040, "yz"), "steel", col=HI, tile=0.1, bevel=0.0003, name="trigger")
    # latch, screws, grip pin
    m.add(box((-0.0152, 0.0480, 0.0050), (0.0040, 0.0200, 0.0075), 0.0012), "steel", col=HI, tile=0.1, bevel=0.0004, name="cyl_latch")
    scr = []
    for (y, z) in ((0.0180, 0.0010), (0.0470, -0.0235), (0.0140, -0.0120), (0.0740, -0.0250)):
        scr.append(cyl((-0.0150, y, z), 0.0026, 0.0016, "x", 10))
        scr.append(cyl((0.0150, y, z), 0.0026, 0.0016, "x", 10))
    m.add(join(scr), "steel", col=HI, tile=0.05, nobevel=True, name="screws")
    # ---------------- walnut grips (raked back) + medallions + butt
    piv = (0.030, -0.024)
    RK = -20.0
    gp = fillet2d([(0.008, -0.020), (0.0480, -0.020), (0.0500, -0.070), (0.0450, -0.116), (0.0040, -0.118), (0.0020, -0.072)], [0.002, 0.002, 0.012, 0.007, 0.007, 0.012], 4)
    grips = prism(gp, -0.0158, 0.0158, "yz")
    rotx(grips, RK, (0, piv[0], piv[1]))
    m.add(grips, "walnut", col=(0.62, 0.45, 0.36), tile=0.30, tv=0.15, bevel=0.0035, segs=3, angle=30, uaxis="z", name="grips")
    md = join(cyl((-0.0162, 0.0310, -0.0550), 0.0072, 0.0016, "x", 20), cyl((0.0162, 0.0310, -0.0550), 0.0072, 0.0016, "x", 20))
    rotx(md, RK, (0, piv[0], piv[1]))
    m.add(md, "steel", col=HI, tile=0.05, nobevel=True, name="medallions")
    gs = prism(fillet2d([(0.0075, -0.0150), (0.0120, -0.0120), (0.0480, -0.0120), (0.0480, -0.0200), (0.0075, -0.0200)], 0.001, 2), -0.0140, 0.0140, "yz")
    rotx(gs, RK, (0, piv[0], piv[1]))
    m.add(gs, "steel", col=BL, tile=0.2, bevel=0.0005, name="grip_strap")
    bt = box((0, 0.0270, -0.1190), (0.0310, 0.0560, 0.0050), 0.0012)
    rotx(bt, RK, (0, piv[0], piv[1]))
    m.add(bt, "steel", col=BL, tile=0.2, bevel=0.0005, name="butt_cap")
    return m.finish()


def _stations(ys, tops, bots, ws, rad, nc=3, x0=0.0):
    """Loft of rounded-rect sections: one per station y with top z, bottom z, width."""
    rings = []
    for y, t, b, w in zip(ys, tops, bots, ws):
        rings.append(rrect(V((x0, y, (t + b) / 2)), V((1, 0, 0)), V((0, 0, 1)), w, t - b, rad, nc))
    return loft(rings)


def remington870():
    """Remington 870 pump shotgun (18.5in barrel): walnut stock with recoil pad, steel receiver with ejection + loading ports,
    bolt, trigger guard/trigger/safety, barrel with bead sight, magazine tube + cap, barrel bands, grooved walnut pump forend."""
    m = Model("remington870", pivot=(0, 0.292, -0.045), mats=("steel", "walnut"))
    BL = (0.62, 0.64, 0.70)
    WD = (0.60, 0.46, 0.38)
    # ---------------- stock (butt at y=0) : loft of rounded sections
    ys = [0.000, 0.020, 0.060, 0.120, 0.180, 0.240, 0.290, 0.335, 0.362]
    top = [-0.026, -0.0235, -0.0185, -0.0120, -0.0055, 0.0005, 0.0070, 0.0125, 0.0140]
    bot = [-0.150, -0.1475, -0.136, -0.116, -0.092, -0.0680, -0.0500, -0.0400, -0.0375]
    wid = [0.040, 0.039, 0.037, 0.035, 0.0335, 0.0320, 0.0310, 0.0305, 0.0305]
    stock = _stations(ys, top, bot, wid, 0.011, 3)
    m.add(stock, "walnut", col=WD, tile=0.5, tv=0.25, uaxis="y", nobevel=True, name="stock")
    pad = _stations([-0.0200, -0.0150, -0.0020, 0.0000], [-0.0268, -0.0250, -0.0250, -0.0262], [-0.1520, -0.1500, -0.1500, -0.1510],
                    [0.0410, 0.0420, 0.0420, 0.0412], 0.011, 3)
    m.add(pad, "steel", col=(0.045, 0.045, 0.05), tile=0.2, nobevel=True, name="butt_pad")
    # ---------------- receiver
    rp = fillet2d([(0.355, 0.0245), (0.560, 0.0245), (0.572, 0.0100), (0.572, -0.0300), (0.355, -0.0300)], [0.004, 0.004, 0.002, 0.004, 0.004], 3)
    rec = prism(rp, -0.0175, 0.0175, "yz")
    rcut = [box((0.0115, 0.4450, 0.0095), (0.0140, 0.0780, 0.0210)),                          # ejection port (right)
            box((0, 0.5120, -0.0220), (0.0250, 0.0700, 0.0200)),                               # loading port (bottom)
            box((0, 0.3600, 0.0200), (0.0360, 0.0060, 0.0090))]                                # rear top scallop
    for i in range(4):
        rcut.append(box((0.0173 + 0.0012, 0.490 + i * 0.0030, 0.0148 - 0.0140), (0.0030, 0.0014, 0.0140)))
    m.add(rec, "steel", col=BL, tile=0.4, cut=rcut, bevel=0.0007, segs=2, angle=34, name="receiver")
    bolt = box((0, 0.4350, 0.0050), (0.0180, 0.0700, 0.0140))
    m.add(bolt, "steel", col=(1.0, 1.0, 1.05), tile=0.2, bevel=0.0005, name="bolt")
    m.add(cyl((0, 0.4700, 0.0030), 0.0075, 0.0160, "y", 14), "steel", col=(1.1, 1.1, 1.15), tile=0.1, bevel=0.0003, name="bolt_head")
    m.add(box((0, 0.5000, -0.0230), (0.0150, 0.0420, 0.0040)), "steel", col=(0.9, 0.9, 0.95), tile=0.1, name="lifter")
    # ---------------- trigger group
    gp = [V((0, y, z)) for (y, z) in fillet2d([(0.4020, -0.0305), (0.4020, -0.0760), (0.5050, -0.0760), (0.5050, -0.0305)], [0.008, 0.012, 0.012, 0.008], 4)]
    gs = [(-0.0050, -0.0024), (0.0050, -0.0024), (0.0050, 0.0024), (-0.0050, 0.0024)]
    m.add(sweep(gp, gs, closed=True), "steel", col=BL, tile=0.2, bevel=0.0004, name="trigger_guard")
    m.add(box((0, 0.4450, -0.0325), (0.0300, 0.1200, 0.0045), 0.0015), "steel", col=BL, tile=0.2, bevel=0.0004, name="trigger_plate")
    tp = fillet2d([(0.4560, -0.0330), (0.4640, -0.0330), (0.4610, -0.0520), (0.4500, -0.0520)], 0.0008, 2)
    m.add(prism(tp, -0.0030, 0.0030, "yz"), "steel", col=(1.0, 1.0, 1.05), tile=0.1, bevel=0.0003, name="trigger")
    m.add(cyl((0, 0.4200, -0.0305), 0.0056, 0.0300, "x", 14), "steel", col=(1.0, 1.0, 1.05), tile=0.1, bevel=0.0003, name="safety_button")
    m.add(box((-0.0190, 0.4000, -0.0170), (0.0030, 0.0120, 0.0060), 0.001), "steel", col=(1.0, 1.0, 1.05), tile=0.1, bevel=0.0003, name="action_release")
    # ---------------- barrel, magazine tube, bands, sights
    bar = lathe([(0.5600, 0.0), (0.5600, 0.0128), (0.5900, 0.0116), (0.6400, 0.0112), (0.9850, 0.0108), (0.9850, 0.0092), (0.9500, 0.0092), (0.9500, 0.0)], "y", (0, 0, 0), 24)
    m.add(bar, "steel", col=BL, tile=0.5, nobevel=True, name="barrel")
    m.add(lathe([(0.9650, 0.0), (0.9650, 0.0036), (0.9690, 0.0036), (0.9690, 0.0014), (0.9740, 0.0016), (0.9780, 0.0)], "y", (0, 0, 0.0155), 10), "steel", col=(1.4, 1.2, 0.7), tile=0.05, nobevel=True, name="bead")
    m.add(box((0, 0.9690, 0.0135), (0.0050, 0.0140, 0.0040)), "steel", col=BL, tile=0.1, nobevel=True, name="bead_base")
    zt = -0.0212
    tube = lathe([(0.5720, 0.0), (0.5720, 0.0098), (0.7850, 0.0098), (0.7850, 0.0)], "y", (0, 0, zt), 22)
    m.add(tube, "steel", col=BL, tile=0.5, nobevel=True, name="mag_tube")
    cap = lathe([(0.7420, 0.0098), (0.7420, 0.0108), (0.7450, 0.0110), (0.7900, 0.0110), (0.7920, 0.0100), (0.7920, 0.0)], "y", (0, 0, zt), 22)
    cap = join(cap, lathe([(0.7915, 0.0), (0.7915, 0.0105), (0.7940, 0.0105), (0.7940, 0.0)], "y", (0, 0, zt), 22))
    m.add(cap, "steel", col=(0.9, 0.92, 0.98), tile=0.1, bevel=0.0003, name="mag_cap")
    for (yb, wb) in ((0.6000, 0.012), (0.7600, 0.012)):
        band = prism(fillet2d([(-0.0130, 0.0125), (0.0130, 0.0125), (0.0130, zt - 0.0115), (-0.0130, zt - 0.0115)], 0.0125, 6), yb, yb + wb, "xz")
        m.add(band, "steel", col=BL, tile=0.2, bevel=0.0004, name="band")
    m.add(join(cyl((0, 0.7660, zt - 0.0150), 0.0034, 0.0020, "y", 10), box((0, 0.7660, zt - 0.0130), (0.0060, 0.0100, 0.0040))), "steel", col=BL, tile=0.1, nobevel=True, name="sling_stud")
    # ---------------- pump forend with grip grooves
    fy = [0.585, 0.600, 0.640, 0.700, 0.738, 0.748]
    ftop = [-0.0010, -0.0030, -0.0060, -0.0060, -0.0070, -0.0090]
    fbot = [-0.0440, -0.0480, -0.0480, -0.0480, -0.0470, -0.0440]
    fw = [0.0420, 0.0470, 0.0480, 0.0470, 0.0440, 0.0400]
    fore = _stations(fy, [t - 0.0 for t in ftop], fbot, fw, 0.014, 3)
    fcut = [box((0, 0.632 + i * 0.0100, -0.0480), (0.0600, 0.0028, 0.0060)) for i in range(7)]
    m.add(fore, "walnut", col=WD, tile=0.5, tv=0.25, uaxis="y", cut=fcut, bevel=0.0010, segs=2, angle=30, name="forend")
    for sx_ in (-0.0070, 0.0070):
        m.add(box((sx_, 0.5780, -0.0100), (0.0050, 0.0300, 0.0100)), "steel", col=BL, tile=0.1, nobevel=True, name="slide_bar")
    m.add(cyl((0, 0.7480, -0.0260), 0.0210, 0.0040, "y", 20, sx=1.05, sz=1.0), "steel", col=BL, tile=0.2, bevel=0.0004, name="forend_cap")
    return m.finish()


# ---------------------------------------------------------------------------------------------- shared small pieces
def cartridge(c, axis="y", sign=1, case_len=0.0195, r=0.0050, rim=0.0054, bullet_len=0.0085, bullet_r=0.0045, tip=0.35, segs=14, round_nose=True):
    """One round: (brass case with rim + primer ring, bullet). Base at c, pointing along sign*axis. Returns (case, bullet) bmeshes."""
    k = sign
    case = lathe([(0.0, 0.0), (0.0, rim * 0.78), (0.0006, rim * 0.78), (0.0006, rim), (0.0020, rim), (0.0021, r * 0.97),
                  (case_len * 0.88, r * 0.93), (case_len, r * 0.86), (case_len, 0.0)], axis, (0, 0, 0), segs)
    prim = lathe([(-0.0002, 0.0), (-0.0002, r * 0.50), (0.0004, r * 0.50), (0.0004, 0.0)], axis, (0, 0, 0), segs)
    case = join(case, prim)
    t = bullet_len
    prof = [(case_len, 0.0), (case_len, bullet_r)] + [(case_len + t * f, bullet_r * g) for f, g in ((0.45, 1.0), (0.75, 0.86), (0.93, 0.55), (1.0, 0.25))] + [(case_len + t, 0.0)]
    if not round_nose:
        prof = [(case_len, 0.0), (case_len, bullet_r), (case_len + t * 0.8, bullet_r), (case_len + t, bullet_r * 0.8), (case_len + t, 0.0)]
    bul = lathe(prof, axis, (0, 0, 0), segs)
    for b in (case, bul):
        if k < 0:
            bmesh.ops.scale(b, vec=V({"x": (-1, 1, 1), "y": (1, -1, 1), "z": (1, 1, -1)}[axis]), verts=b.verts)
            bmesh.ops.reverse_faces(b, faces=b.faces)
        bmesh.ops.translate(b, vec=V(c), verts=b.verts)
    return case, bul


def curved_path(top, R, ang_deg, n):
    """Points + normals of an arc starting at `top`, heading down (-Z) and curving toward +Y."""
    pts = []
    for i in range(n + 1):
        ph = radians(ang_deg) * i / n
        P = V((top[0], top[1] + R - R * cos(ph), top[2] - R * sin(ph)))
        N = V((0, cos(ph), sin(ph)))      # forward-ish normal (depth direction)
        pts.append((P, N))
    return pts


def curved_mag(m, top, R=0.40, ang=23.0, w=0.0245, d=0.0405, n=10, mats=("poly", "steel"), holes=7, name="mag", tint=DARK, lipcol=(0.8, 0.82, 0.88)):
    """Scorpion-style curved box magazine (polymer body + steel feed lips + floor plate), witness holes on the right side."""
    pts = curved_path(top, R, ang, n)
    rings = [rrect(P, V((1, 0, 0)), N, w, d, 0.0045, 3) for P, N in pts]
    body = loft(rings)
    cuts = []
    for i in range(holes):
        P, N = _arc_at(top, R, ang, 0.10 + 0.78 * i / max(holes - 1, 1))
        cuts.append(cyl((w / 2, P.y, P.z), 0.0020 if i % 3 else 0.0028, 0.0060, "x", 10))
    m.add(body, mats[0], col=tint, tile=0.2, cut=cuts, bevel=0.0005, name=name)
    # floor plate
    P, N = pts[-1]
    ph = radians(ang)
    T = V((0, sin(ph), -cos(ph)))
    fp = loft([rrect(P - T * 0.0005, V((1, 0, 0)), N, w + 0.0030, d + 0.0040, 0.0050, 3),
               rrect(P + T * 0.0045, V((1, 0, 0)), N, w + 0.0030, d + 0.0040, 0.0050, 3)])
    m.add(fp, mats[1], col=(0.30, 0.30, 0.32), tile=0.2, bevel=0.0006, name=name + "_floor")
    # feed lips (steel) on top
    P0, N0 = pts[0]
    for sx in (-1, 1):
        m.add(box((sx * (w / 2 - 0.0016), P0.y + 0.0010, P0.z + 0.0030), (0.0030, d * 0.78, 0.0090)), mats[1], col=lipcol, tile=0.1, bevel=0.0004, name=name + "_lip")
    return pts


def _arc_at(top, R, ang_deg, f):
    ph = radians(ang_deg) * f
    return V((top[0], top[1] + R - R * cos(ph), top[2] - R * sin(ph))), V((0, cos(ph), sin(ph)))


def scorpion():
    """CZ Scorpion EVO 3 style SMG (~0.46 m, stock folded): aluminium upper with full-length slotted rail, charging handle
    + slot, ejection port, M-LOK/vented handguard, flash hider, folding sights, polymer lower / raked grip with stippling,
    magwell with a curved 30-round magazine, trigger guard, selector, mag release, folded-stock hinge + folded stock bar."""
    m = Model("scorpion", pivot=(0, 0.086, -0.078), mats=("steel", "poly"))
    AL = (0.55, 0.56, 0.60)
    # ---------------- upper receiver + handguard
    us = fillet2d([(-0.0185, -0.0230), (0.0185, -0.0230), (0.0185, 0.0170), (0.0135, 0.0270), (-0.0135, 0.0270), (-0.0185, 0.0170)], [0.003, 0.003, 0.004, 0.003, 0.003, 0.004], 3)
    up = prism(us, 0.000, 0.292, "xz")
    ucut = [box((0.0120, 0.1320, 0.0060), (0.0150, 0.0660, 0.0260)),                                  # ejection port
            box((-0.0178, 0.1200, 0.0110), (0.0080, 0.1500, 0.0042))]                                 # charging handle slot
    m.add(up, "steel", col=AL, tile=0.3, cut=ucut, bevel=0.0006, name="upper")
    hs = fillet2d([(-0.0200, -0.0215), (0.0200, -0.0215), (0.0200, 0.0150), (0.0150, 0.0270), (-0.0150, 0.0270), (-0.0200, 0.0150)], [0.004, 0.004, 0.006, 0.003, 0.003, 0.006], 3)
    hg = prism(hs, 0.292, 0.398, "xz")
    hcut = []
    for yc in (0.318, 0.352, 0.385):
        for zc in (0.0060, -0.0100):
            for sx in (-1, 1):
                hcut.append(box((sx * 0.0200, yc, zc), (0.0070, 0.0240, 0.0062)))
        hcut.append(box((0, yc, -0.0215), (0.0062, 0.0240, 0.0070)))
    for yc in (0.335, 0.370):
        hcut.append(cyl((0.0200, yc, -0.0020), 0.0034, 0.0080, "x", 8))
        hcut.append(cyl((-0.0200, yc, -0.0020), 0.0034, 0.0080, "x", 8))
    m.add(hg, "steel", col=AL, tile=0.3, cut=hcut, bevel=0.0005, name="handguard")
    # picatinny rail with cross slots
    rail = box((0, 0.199, 0.0300), (0.0210, 0.3980, 0.0058))
    slots = [box((0, 0.008 + i * 0.0100, 0.0314), (0.0260, 0.0038, 0.0034)) for i in range(38)]
    m.add(rail, "steel", col=(0.30, 0.31, 0.33), tile=0.2, cut=slots, nobevel=True, name="rail")
    # charging handle
    m.add(join(cyl((-0.0235, 0.0800, 0.0110), 0.0028, 0.0130, "x", 10), cyl((-0.0305, 0.0800, 0.0110), 0.0078, 0.0100, "x", 16, sx=1.0, sz=0.8)),
          "steel", col=(0.55, 0.56, 0.6), tile=0.1, bevel=0.0004, name="charging_handle")
    # bolt face / barrel chamber seen through the port
    m.add(box((0.0040, 0.1320, 0.0050), (0.0100, 0.0620, 0.0150)), "steel", col=(0.9, 0.9, 0.95), tile=0.2, bevel=0.0004, name="bolt")
    # ---------------- barrel + flash hider
    bar = lathe([(0.392, 0.0), (0.392, 0.0066), (0.4150, 0.0066), (0.4150, 0.0)], "y", (0, 0, 0), 14)
    m.add(bar, "steel", col=(0.5, 0.5, 0.55), tile=0.1, nobevel=True, name="barrel")
    fh = lathe([(0.4100, 0.0), (0.4100, 0.0085), (0.4120, 0.0100), (0.4400, 0.0100), (0.4500, 0.0085), (0.4560, 0.0075), (0.4560, 0.0048), (0.4300, 0.0048), (0.4300, 0.0)], "y", (0, 0, 0), 18)
    fcut = []
    for k in range(6):
        a = radians(15 + k * 60)
        fcut.append(box((0.0098 * sin(a), 0.4400, 0.0098 * cos(a)), (0.0030 if abs(sin(a)) < 0.5 else 0.0200, 0.0300, 0.0200 if abs(sin(a)) < 0.5 else 0.0030)))
    m.add(fh, "steel", col=AL, tile=0.1, cut=fcut, nobevel=True, name="flash_hider")
    hexr = lambda a: 1.0 / math.cos(((a % (pi / 3)) - pi / 6))
    m.add(flip(lathe([(0.4310, 0.0045), (0.4556, 0.0045)], "y", (0, 0, 0), 12, rmod=hexr)), "steel", col=(0.03, 0.03, 0.035), nobevel=True, name="bore")
    m.add(cyl((0, 0.3960, 0.0), 0.0215, 0.0060, "y", 20, sx=0.95, sz=1.05), "steel", col=(0.35, 0.36, 0.40), tile=0.2, bevel=0.0004, name="handguard_cap")
    # ---------------- sights (folding): rear aperture + front post
    rb = box((0, 0.0200, 0.0340), (0.0200, 0.0160, 0.0050))
    m.add(rb, "steel", col=(0.30, 0.31, 0.33), tile=0.1, bevel=0.0004, name="rear_base")
    ring = lathe([(-0.0025, 0.0042), (-0.0025, 0.0076), (0.0025, 0.0076), (0.0025, 0.0042)], "y", (0, 0.0200, 0.0412), 18, closed=True)
    m.add(ring, "steel", col=(0.25, 0.26, 0.28), tile=0.1, nobevel=True, name="rear_aperture")
    m.add(box((0, 0.0200, 0.0375), (0.0150, 0.0060, 0.0070)), "steel", col=(0.25, 0.26, 0.28), tile=0.1, bevel=0.0003, name="rear_arm")
    m.add(box((0, 0.3880, 0.0345), (0.0220, 0.0180, 0.0060)), "steel", col=(0.30, 0.31, 0.33), tile=0.1, bevel=0.0004, name="front_base")
    m.add(join(box((0, 0.3880, 0.0420), (0.0030, 0.0040, 0.0100)), box((-0.0075, 0.3880, 0.0400), (0.0030, 0.0090, 0.0100)), box((0.0075, 0.3880, 0.0400), (0.0030, 0.0090, 0.0100))),
          "steel", col=(0.25, 0.26, 0.28), tile=0.1, bevel=0.0003, name="front_post")
    # ---------------- lower receiver (polymer) + magwell + grip
    lw = fillet2d([(0.020, -0.0200), (0.2700, -0.0200), (0.2700, -0.0290), (0.2050, -0.0330), (0.1050, -0.0330), (0.0200, -0.0310)], 0.003, 2)
    m.add(prism(lw, -0.0165, 0.0165, "yz"), "poly", col=DARK, tile=0.2, bevel=0.0010, segs=2, name="lower")
    mw = fillet2d([(0.1500, -0.0300), (0.2020, -0.0300), (0.2050, -0.0760), (0.1470, -0.0760)], [0, 0, 0.003, 0.003], 2)
    mwc = box((0, 0.1766, -0.0770), (0.0265, 0.0445, 0.0100))
    m.add(prism(mw, -0.0170, 0.0170, "yz"), "poly", col=DARK, tile=0.2, cut=[mwc], bevel=0.0010, segs=2, name="magwell")
    piv = (0.086, -0.032)
    RK = -14.0
    gp = fillet2d([(0.062, -0.030), (0.112, -0.030), (0.1180, -0.085), (0.1100, -0.1340), (0.0560, -0.1360), (0.0500, -0.088)], [0.003, 0.004, 0.012, 0.006, 0.006, 0.012], 4)
    grip = prism(gp, -0.0175, 0.0175, "yz")
    rotx(grip, RK, (0, piv[0], piv[1]))
    m.add(grip, "poly", col=DARK, tile=0.2, bevel=0.0025, segs=3, angle=32, name="grip")
    pts = []
    z = -0.050
    rows = 0
    while z > -0.126:
        yy = 0.066 + (0.0025 if rows % 2 else 0.0)
        while yy < 0.108:
            pts.append((yy, z)); yy += 0.0058
        z -= 0.0042; rows += 1
    st = join(pyramid_bumps(pts, 0.0030, 0.0005, 0.0175, 1), pyramid_bumps(pts, 0.0030, 0.0005, -0.0175, -1))
    rotx(st, RK, (0, piv[0], piv[1]))
    m.add(st, "poly", col=DARK, tile=0.1, nobevel=True, name="stipple")
    gb = box((0, 0.0830, -0.1390), (0.0370, 0.0640, 0.0070), 0.0015)
    rotx(gb, RK, (0, piv[0], piv[1]))
    m.add(gb, "poly", col=(0.10, 0.10, 0.11), tile=0.1, bevel=0.0008, name="grip_cap")
    # trigger guard + trigger + selector + mag release
    gpath = [V((0, y, z)) for (y, z) in fillet2d([(0.1060, -0.0320), (0.1040, -0.0640), (0.1500, -0.0640), (0.1500, -0.0320)], [0, 0.008, 0.008, 0], 3)]
    m.add(sweep(gpath, [(-0.0050, -0.0016), (0.0050, -0.0016), (0.0050, 0.0016), (-0.0050, 0.0016)], closed=True), "poly", col=DARK, tile=0.2, bevel=0.0005, name="trigger_guard")
    tp = fillet2d([(0.1250, -0.0300), (0.1330, -0.0300), (0.1310, -0.0440), (0.1260, -0.0560), (0.1190, -0.0560), (0.1220, -0.0430)], 0.0008, 2)
    m.add(prism(tp, -0.0030, 0.0030, "yz"), "steel", col=(0.8, 0.82, 0.88), tile=0.1, bevel=0.0003, name="trigger")
    m.add(join(cyl((-0.0180, 0.0890, -0.0160), 0.0052, 0.0050, "x", 14),
               prism([(0.0850, -0.0170), (0.0930, -0.0170), (0.0990, -0.0110), (0.0940, -0.0090)], -0.0225, -0.0185, "yz")),
          "steel", col=(0.8, 0.82, 0.88), tile=0.1, bevel=0.0003, name="selector")
    m.add(join(cyl((-0.0172, 0.1470, -0.0520), 0.0044, 0.0050, "x", 12), cyl((0.0172, 0.1470, -0.0520), 0.0044, 0.0050, "x", 12)),
          "steel", col=(0.8, 0.82, 0.88), tile=0.1, bevel=0.0003, name="mag_release")
    # ---------------- folded-stock hinge + folded stock strut on the left side
    m.add(box((0, -0.0100, 0.0000), (0.0300, 0.0200, 0.0420), 0.004), "steel", col=(0.35, 0.36, 0.40), tile=0.2, bevel=0.0006, name="stock_hinge")
    m.add(cyl((-0.0250, -0.0100, 0.0000), 0.0050, 0.0300, "z", 12), "steel", col=(0.6, 0.62, 0.66), tile=0.1, bevel=0.0003, name="hinge_pin")
    m.add(box((-0.0290, 0.1200, 0.0000), (0.0100, 0.2700, 0.0300), 0.002), "steel", col=(0.30, 0.31, 0.34), tile=0.2, bevel=0.0005, name="folded_stock")
    m.add(box((-0.0290, 0.2600, 0.0000), (0.0180, 0.0120, 0.0420), 0.003), "poly", col=(0.08, 0.08, 0.09), tile=0.2, bevel=0.0006, name="folded_buttpad")
    # ---------------- magazine (30 rounds, curved)
    curved_mag(m, (0, 0.1766, -0.0500), R=0.45, ang=18.0, name="mag")
    return m.finish()


OLIVE = (1.0, 1.0, 1.0)


def _warhead(m, y0, fins=True, skip=-1e9, metal=0, soft=1):
    """PG-7V style round along +Y from y0 (tail): booster sleeve, sustainer tube + nozzle ring + fins, cone, 85 mm warhead with
    bands, ogive, piezo fuze nose. Parts entirely behind `skip` are left out (hidden inside the launcher). Metal = mats[0]."""
    def keep(y1):
        return y1 >= skip
    O = OLIVE
    if keep(y0 + 0.052):
        m.add(lathe([(y0, 0.0), (y0, 0.0150), (y0 + 0.004, 0.0195), (y0 + 0.052, 0.0195), (y0 + 0.052, 0.0)], "y", (0, 0, 0), 20), soft, col=(0.9, 0.8, 0.55), tile=0.1, nobevel=True, name="booster")
    if keep(y0 + 0.190):
        m.add(lathe([(y0 + 0.052, 0.0), (y0 + 0.052, 0.0200), (y0 + 0.184, 0.0200), (y0 + 0.184, 0.0)], "y", (0, 0, 0), 20), metal, col=(0.42, 0.43, 0.45), tile=0.2, nobevel=True, name="sustainer")
        ring = lathe([(y0 + 0.176, 0.0), (y0 + 0.176, 0.0212), (y0 + 0.182, 0.0222), (y0 + 0.196, 0.0222), (y0 + 0.202, 0.0212), (y0 + 0.202, 0.0)], "y", (0, 0, 0), 20)
        ports = [cyl((0.0225 * sin(radians(k * 60 + 30)), y0 + 0.189, 0.0225 * cos(radians(k * 60 + 30))), 0.0030, 0.0080, "y", 8) for k in range(6)]
        m.add(ring, metal, col=(0.30, 0.31, 0.33), tile=0.1, cut=ports, nobevel=True, name="nozzle_ring")
    if fins:
        for k in range(6):
            a = k * 60
            fin = prism([(y0 + 0.004, 0.0190), (y0 + 0.060, 0.0190), (y0 + 0.052, 0.0470), (y0 + 0.016, 0.0500)], -0.0007, 0.0007, "yz")
            rotz_axis(fin, a, "y")
            m.add(fin, metal, col=(0.40, 0.41, 0.43), tile=0.1, bevel=0.0003, name="fin")
    if keep(y0 + 0.420):
        # warhead: transition cone, body with bands, ogive, fuze nose
        wh = lathe([(y0 + 0.202, 0.0), (y0 + 0.202, 0.0218), (y0 + 0.226, 0.0330), (y0 + 0.240, 0.0425), (y0 + 0.300, 0.0425), (y0 + 0.306, 0.0420),
                    (y0 + 0.326, 0.0400), (y0 + 0.350, 0.0320), (y0 + 0.372, 0.0215), (y0 + 0.392, 0.0120), (y0 + 0.402, 0.0092), (y0 + 0.402, 0.0)], "y", (0, 0, 0), 28)
        m.add(wh, metal, col=O, tile=0.3, nobevel=True, name="warhead")
        for yb in (0.252, 0.262, 0.292):
            m.add(lathe([(y0 + yb, 0.0425), (y0 + yb, 0.0437), (y0 + yb + 0.004, 0.0437), (y0 + yb + 0.004, 0.0425)], "y", (0, 0, 0), 28, closed=True), metal,
                  col=(O[0] * 0.8, O[1] * 0.8, O[2] * 0.8), tile=0.3, nobevel=True, name="band")
        nose = lathe([(y0 + 0.398, 0.0), (y0 + 0.398, 0.0092), (y0 + 0.402, 0.0095), (y0 + 0.428, 0.0090), (y0 + 0.438, 0.0060), (y0 + 0.442, 0.0028), (y0 + 0.443, 0.0)], "y", (0, 0, 0), 14)
        m.add(nose, metal, col=(0.28, 0.29, 0.32), tile=0.1, nobevel=True, name="fuze")
        m.add(lathe([(y0 + 0.4005, 0.0095), (y0 + 0.4005, 0.0102), (y0 + 0.4075, 0.0102), (y0 + 0.4075, 0.0095)], "y", (0, 0, 0), 14, closed=True), metal,
              col=(0.85, 0.7, 0.3), tile=0.05, nobevel=True, name="fuze_ring")


def rotz_axis(bm, deg, axis):
    """rotate around the world axis through the origin"""
    M = Matrix.Rotation(radians(deg), 4, axis.upper())
    return xf(bm, M)


def rpg():
    """RPG-7 launcher: flared venturi, tube, wooden heat shield with clamps, trigger housing + wooden pistol grip + trigger,
    side optical sight + rail, iron sights, muzzle ring, and a loaded PG-7V warhead protruding from the muzzle."""
    m = Model("rpg", pivot=(0, 0.372, -0.070), mats=("olive", "pine"))
    DK = (0.42, 0.44, 0.40)
    # ---------------- tube: venturi + barrel
    tube = lathe([(0.000, 0.0432), (0.010, 0.0310), (0.040, 0.0225), (0.090, 0.0200), (0.940, 0.0200), (0.950, 0.0215), (0.958, 0.0222),
                  (0.958, 0.0188), (0.900, 0.0188), (0.090, 0.0180), (0.040, 0.0205), (0.010, 0.0290), (0.000, 0.0405)], "y", (0, 0, 0), 28, closed=True)
    m.add(tube, 0, col=DK, tile=0.5, nobevel=True, name="tube")
    m.add(lathe([(0.004, 0.0420), (0.004, 0.0440), (0.010, 0.0434), (0.010, 0.0420)], "y", (0, 0, 0), 28, closed=True), 0, col=(0.22, 0.23, 0.25), tile=0.1, nobevel=True, name="venturi_lip")
    m.add(lathe([(0.240, 0.0200), (0.240, 0.0215), (0.262, 0.0215), (0.262, 0.0200)], "y", (0, 0, 0), 28, closed=True), 0, col=DK, tile=0.2, nobevel=True, name="ring_rear")
    m.add(lathe([(0.860, 0.0200), (0.860, 0.0212), (0.880, 0.0212), (0.880, 0.0200)], "y", (0, 0, 0), 28, closed=True), 0, col=DK, tile=0.2, nobevel=True, name="ring_front")
    # ---------------- wooden heat shield (two halves, clamps)
    hs = lathe([(0.430, 0.0), (0.430, 0.0250), (0.438, 0.0300), (0.620, 0.0300), (0.628, 0.0250), (0.628, 0.0)], "y", (0, 0, 0), 24)
    hcut = [box((0, 0.530, 0.0), (0.0016, 0.2400, 0.1000)), box((0, 0.530, 0.0), (0.1000, 0.2400, 0.0016))]
    m.add(hs, 1, col=(0.55, 0.38, 0.28), tile=0.4, uaxis="y", cut=[hcut[0]], bevel=0.0005, name="heat_shield")
    for yb in (0.455, 0.595):
        m.add(lathe([(yb, 0.0300), (yb, 0.0318), (yb + 0.010, 0.0318), (yb + 0.010, 0.0300)], "y", (0, 0, 0), 24, closed=True), 0, col=DK, tile=0.2, bevel=0.0003, name="clamp")
        m.add(box((0.0, yb + 0.005, 0.0325), (0.0120, 0.0100, 0.0060), 0.001), 0, col=(0.3, 0.3, 0.32), tile=0.1, nobevel=True, name="clamp_lug")
    # ---------------- trigger group + pistol grip
    th = fillet2d([(0.300, -0.0180), (0.425, -0.0180), (0.425, -0.0560), (0.400, -0.0640), (0.300, -0.0640)], 0.004, 3)
    m.add(prism(th, -0.0150, 0.0150, "yz"), 0, col=DK, tile=0.3, bevel=0.0008, segs=2, name="trigger_housing")
    piv = (0.372, -0.060)
    RK = -22.0
    gp = fillet2d([(0.345, -0.056), (0.398, -0.056), (0.404, -0.110), (0.396, -0.170), (0.338, -0.172), (0.332, -0.110)], [0.003, 0.003, 0.012, 0.008, 0.008, 0.012], 4)
    gr = prism(gp, -0.0170, 0.0170, "yz")
    rotx(gr, RK, (0, piv[0], piv[1]))
    gr_cut = [cyl((0.0, 0.3980 + 0.0035, -0.0830 - 0.0150 * k), 0.0050, 0.040, "x", 8) for k in range(3)]
    for g in gr_cut:
        rotx(g, RK, (0, piv[0], piv[1]))
    m.add(gr, 1, col=(0.50, 0.34, 0.24), tile=0.5, tv=0.5, uaxis="z", cut=gr_cut, bevel=0.0030, segs=2, angle=30, name="pistol_grip")
    gb = box((0, 0.3500, -0.1750), (0.0360, 0.0680, 0.0080), 0.002)
    rotx(gb, RK, (0, piv[0], piv[1]))
    m.add(gb, 0, col=DK, tile=0.2, bevel=0.0008, name="grip_cap")
    gpth = [V((0, y, z)) for (y, z) in fillet2d([(0.4280, -0.0560), (0.4280, -0.0850), (0.3980, -0.0850), (0.3980, -0.0560)], [0, 0.008, 0.008, 0], 3)]
    m.add(sweep(gpth, [(-0.0045, -0.0017), (0.0045, -0.0017), (0.0045, 0.0017), (-0.0045, 0.0017)], closed=True), 0, col=DK, tile=0.2, bevel=0.0004, name="trigger_guard")
    tp = fillet2d([(0.4080, -0.0580), (0.4170, -0.0580), (0.4140, -0.0700), (0.4100, -0.0800), (0.4030, -0.0800), (0.4050, -0.0680)], 0.0008, 2)
    m.add(prism(tp, -0.0035, 0.0035, "yz"), 0, col=(0.6, 0.62, 0.66), tile=0.1, bevel=0.0003, name="trigger")
    m.add(join(cyl((-0.0165, 0.3200, -0.0300), 0.0070, 0.0040, "x", 14), box((-0.0185, 0.3300, -0.0290), (0.0040, 0.0200, 0.0060))), 0, col=(0.6, 0.62, 0.66), tile=0.1, bevel=0.0003, name="safety")
    m.add(box((0.0, 0.2820, -0.0150), (0.0300, 0.0300, 0.0300), 0.004), 0, col=DK, tile=0.2, bevel=0.0006, name="rear_block")
    # ---------------- sights: iron sights + side optic (PGO-7 style) on a dovetail rail
    rsb = box((0, 0.3000, 0.0250), (0.0120, 0.0200, 0.0140))
    m.add(rsb, 0, col=DK, tile=0.1, cut=[box((0, 0.3000, 0.0320), (0.0036, 0.0400, 0.0050))], bevel=0.0004, name="rear_sight")
    m.add(prism([(0.8500, 0.0200), (0.8560, 0.0320), (0.8640, 0.0320), (0.8680, 0.0200)], -0.0030, 0.0030, "yz"), 0, col=DK, tile=0.1, bevel=0.0003, name="front_sight")
    m.add(box((-0.0250, 0.4850, 0.0090), (0.0090, 0.1800, 0.0150)), 0, col=DK, tile=0.2,
          cut=[box((-0.0250, 0.4000 + i * 0.0200, 0.0150), (0.0120, 0.0040, 0.0050)) for i in range(9)], bevel=0.0004, name="side_rail")
    m.add(box((-0.0390, 0.4850, 0.0140), (0.0240, 0.0900, 0.0200), 0.002), 0, col=DK, tile=0.2, bevel=0.0005, name="optic_mount")
    scope = lathe([(0.390, 0.0), (0.390, 0.0150), (0.398, 0.0165), (0.440, 0.0165), (0.450, 0.0150), (0.470, 0.0150), (0.480, 0.0165), (0.600, 0.0165), (0.610, 0.0230),
                   (0.625, 0.0240), (0.628, 0.0215), (0.628, 0.0)], "y", (-0.0480, 0, 0.0300), 22)
    m.add(scope, 0, col=(0.12, 0.13, 0.14), tile=0.3, nobevel=True, name="optic")
    m.add(lathe([(0.3880, 0.0), (0.3880, 0.0100), (0.3900, 0.0100), (0.3900, 0.0)], "y", (-0.0480, 0, 0.0300), 16), 0, col=(0.05, 0.1, 0.12), tile=0.1, nobevel=True, name="eyepiece_glass")
    m.add(lathe([(0.6270, 0.0), (0.6270, 0.0195), (0.6280, 0.0195), (0.6280, 0.0)], "y", (-0.0480, 0, 0.0300), 22), 0, col=(0.05, 0.12, 0.2), tile=0.1, nobevel=True, name="objective_glass")
    m.add(join(cyl((-0.0480, 0.5400, 0.0480), 0.0045, 0.0100, "z", 10), cyl((-0.0480, 0.4600, 0.0480), 0.0045, 0.0100, "z", 10), cyl((-0.0480 - 0.0180, 0.5000, 0.0300), 0.0070, 0.0050, "x", 12)),
          0, col=(0.25, 0.26, 0.28), tile=0.1, nobevel=True, name="optic_knobs")
    # ---------------- loaded warhead (only the part outside the muzzle is modelled)
    _warhead(m, 0.760, fins=False, skip=0.945, metal=0, soft=1)
    return m.finish()


def sledgehammer():
    """Sledgehammer, 0.90 m: chamfered/domed steel head with neck bands, eye collar + wedge + rivets, turned ash handle (oval
    sections, beads and a swelled butt, grain along Y). Handle along Y, head at +Y with its faces along +-X."""
    m = Model("sledgehammer", pivot=(0, 0.0, 0.0), mats=("bright", "ash"))
    ST = (0.60, 0.61, 0.65)
    xs = [-0.1080, -0.1068, -0.1050, -0.1020, -0.0960, -0.0880, -0.0760, -0.0600, -0.0300, 0.0300, 0.0600, 0.0760, 0.0880, 0.0960, 0.1020, 0.1050, 0.1068, 0.1080]
    wd = [0.040, 0.0450, 0.0485, 0.0510, 0.0525, 0.0535, 0.0545, 0.0555, 0.0565, 0.0565, 0.0555, 0.0545, 0.0535, 0.0525, 0.0510, 0.0485, 0.0450, 0.040]
    rd = [0.019, 0.020, 0.0205, 0.0195, 0.0170, 0.0140, 0.0115, 0.0095, 0.0080, 0.0080, 0.0095, 0.0115, 0.0140, 0.0170, 0.0195, 0.0205, 0.020, 0.019]
    rings = [rrect(V((x, 0.585, 0.0)), V((0, 1, 0)), V((0, 0, 1)), w, w * 0.98, r, 4) for x, w, r in zip(xs, wd, rd)]
    head = loft(rings)
    plate = [box((0.0, 0.585 + 0.0, 0.0278), (0.0700, 0.0300, 0.0008))]      # recessed stamp panel on the +Z side
    m.add(head, "bright", col=ST, tile=0.25, cut=plate, bevel=0.0006, segs=2, angle=40, name="head")
    for k, ch in enumerate("10LB"):
        m.add(box((-0.0210 + k * 0.0140, 0.585, 0.0276), (0.0070 if ch != "1" else 0.0030, 0.0150, 0.0006)), "bright", col=(0.5, 0.5, 0.55), tile=0.1, nobevel=True, name="stamp")
    for sx in (-1, 1):        # raised neck bands
        xc = sx * 0.0460
        band = loft([rrect(V((xc - 0.0050, 0.585, 0.0)), V((0, 1, 0)), V((0, 0, 1)), 0.0605, 0.0595, 0.0100, 3),
                     rrect(V((xc + 0.0050, 0.585, 0.0)), V((0, 1, 0)), V((0, 0, 1)), 0.0605, 0.0595, 0.0100, 3)])
        m.add(band, "bright", col=(0.45, 0.45, 0.49), tile=0.1, bevel=0.0005, name="band")
    # eye collars (top and bottom of the head)
    for yy, sg in ((0.6130, 1), (0.5570, -1)):
        col = loft([rrect(V((0, yy - sg * 0.0040, 0.0)), V((1, 0, 0)), V((0, 0, 1)), 0.0560, 0.0480, 0.0120, 3),
                    rrect(V((0, yy + sg * 0.0040, 0.0)), V((1, 0, 0)), V((0, 0, 1)), 0.0520, 0.0440, 0.0110, 3)])
        m.add(col, "bright", col=(0.50, 0.50, 0.54), tile=0.1, bevel=0.0005, name="eye_collar")
    # ---------------- handle: ellipse loft with beads + swelled butt, grain along Y
    hy = [-0.2800, -0.2770, -0.2720, -0.2640, -0.2580, -0.2500, -0.2440, -0.2350, -0.2000, -0.1200, 0.0000, 0.1500, 0.3000, 0.4200, 0.5000, 0.5600, 0.6210]
    hw = [0.0380, 0.0440, 0.0460, 0.0440, 0.0360, 0.0360, 0.0420, 0.0370, 0.0325, 0.0300, 0.0295, 0.0305, 0.0330, 0.0370, 0.0400, 0.0420, 0.0400]
    hh = [0.0300, 0.0360, 0.0385, 0.0360, 0.0290, 0.0290, 0.0345, 0.0310, 0.0285, 0.0270, 0.0265, 0.0275, 0.0300, 0.0330, 0.0360, 0.0380, 0.0360]
    hr = [ellipse(V((0, y, 0)), V((1, 0, 0)), V((0, 0, 1)), w / 2, h / 2, 28) for y, w, h in zip(hy, hw, hh)]
    handle = loft(hr)
    m.add(handle, "ash", col=(0.85, 0.72, 0.58), tile=0.5, tv=0.25, uaxis="y", nobevel=True, name="handle")
    # wedge, rivets, lanyard hole ring
    m.add(box((0, 0.6215, 0), (0.0300, 0.0030, 0.0040), 0.0007), "bright", col=(0.45, 0.45, 0.48), tile=0.1, bevel=0.0004, name="wedge")
    rv = join([cyl((sx * 0.0240, 0.6180, 0.0), 0.0030, 0.0030, "y", 8) for sx in (-1, 1)])
    m.add(rv, "bright", col=(0.35, 0.35, 0.38), tile=0.1, nobevel=True, name="rivets")
    ring = sweep([V((0.0, -0.2800 - 0.0040 * (1 - cos(a)), 0.0040 * sin(a))) for a in [2 * pi * i / 12 for i in range(12)]], [(0.0016 * cos(2 * pi * j / 6), 0.0016 * sin(2 * pi * j / 6)) for j in range(6)], closed=True, up=V((1, 0, 0)))
    m.add(ring, "bright", col=(0.4, 0.4, 0.43), tile=0.05, nobevel=True, name="lanyard_ring")
    return m.finish()


# ================================================================================================ AMMO
BRASS = (0.95, 0.66, 0.24)
COPPER = (0.80, 0.42, 0.26)
LEAD = (0.50, 0.52, 0.56)


def ammo_glock():
    """17-round Glock magazine (straight, 0.12 m): hollow polymer body with witness holes showing the staggered brass cases,
    steel liner + zig-zag spring, steel feed lips, two live rounds at the top, ribbed polymer floor plate."""
    m = Model("ammo_glock", pivot=(0, 0.0, 0.0), mats=("poly_s", "bright_s"))
    ztop, zbot = 0.0600, -0.0560
    rings = [rrect(V((0, 0.0, z)), V((1, 0, 0)), V((0, 1, 0)), 0.0262, 0.0348, 0.0040, 3) for z in (ztop, zbot)]
    body = loft(rings)
    cav = box((0, 0.0, 0.0030), (0.0214, 0.0292, 0.1180))
    cuts = [cav]
    zs = [0.0455 - 0.0128 * k for k in range(8)]
    for i, z in enumerate(zs):
        sx = 1 if i % 2 == 0 else -1
        cuts.append(cyl((sx * 0.0130, 0.0020, z), 0.0024, 0.0080, "x", 10))
    cuts.append(box((0, -0.0170, -0.0050), (0.0070, 0.0040, 0.0840)))       # rear spring slot
    m.add(body, "poly_s", col=DARK, tile=0.15, cut=cuts, nobevel=True, name="body")
    # steel liner + spring
    for k in range(17):                                     # staggered column of brass cases (cylinders along Y)
        z = 0.0508 - 0.0051 * k
        sx = 0.0058 if k % 2 == 0 else -0.0058
        m.add(cyl((sx, 0.0010, z), 0.0049, 0.0190, "y", 8), "bright_s", col=BRASS, tile=0.05, nobevel=True, name="case")
    pts = [V((0.0075 * (1 if i % 2 == 0 else -1), -0.0015, -0.0530 + i * 0.0030)) for i in range(14)]
    m.add(sweep(pts, [(0.0008 * cos(2 * pi * i / 5), 0.0008 * sin(2 * pi * i / 5)) for i in range(5)], up=V((0, 1, 0))), "bright_s", col=(0.30, 0.31, 0.33), tile=0.05, nobevel=True, name="spring")
    # steel feed lips + top plate
    for sx in (-1, 1):
        lip = prism(fillet2d([(-0.0165, 0.0540), (0.0165, 0.0540), (0.0165, 0.0640), (0.0100, 0.0640), (0.0100, 0.0610), (-0.0165, 0.0610)], 0.0006, 2), sx * 0.0116, sx * 0.0126, "yz")
        m.add(lip, "bright_s", col=(0.45, 0.46, 0.5), tile=0.1, nobevel=True, name="lip")
    m.add(box((0, 0.0, 0.0612), (0.0262, 0.0348, 0.0016), 0.0015), "bright_s", col=(0.35, 0.36, 0.4), cut=[box((0, 0.0, 0.0612), (0.0170, 0.0250, 0.0030))], tile=0.1, bevel=0.0003, name="top_plate")
    # live rounds on top
    for (sx, zc, y0) in ((0.0058, 0.0642, -0.0120), (-0.0058, 0.0592, -0.0150)):
        ccase, bul = cartridge((sx, y0, zc), "y", 1, 0.0190, 0.0049, 0.0054, 0.0075, 0.0045)
        m.add(ccase, "bright_s", col=BRASS, tile=0.05, nobevel=True, name="round_case")
        m.add(bul, "bright_s", col=COPPER, tile=0.05, nobevel=True, name="round_bullet")
    # floor plate with ribs
    fp = loft([rrect(V((0, 0.0005, -0.0560)), V((1, 0, 0)), V((0, 1, 0)), 0.0290, 0.0400, 0.0040, 3),
               rrect(V((0, 0.0005, -0.0640)), V((1, 0, 0)), V((0, 1, 0)), 0.0290, 0.0400, 0.0040, 3)])
    fcuts = [box((0, 0.0005 + (i - 2.0) * 0.0062, -0.0640), (0.0260, 0.0016, 0.0020)) for i in range(5)]
    m.add(fp, "poly_s", col=(0.12, 0.12, 0.13), tile=0.15, cut=fcuts, bevel=0.0005, name="floor_plate")
    m.add(box((0, 0.0150, -0.0612), (0.0120, 0.0040, 0.0040), 0.001), "bright_s", col=(0.3, 0.3, 0.33), tile=0.05, nobevel=True, name="floor_lug")
    return m.finish()


def ammo_revolver():
    """Revolver speedloader: ribbed polymer body + twist knob holding six .357 rounds (brass cases, lead bullets with cannelures)."""
    m = Model("ammo_revolver", pivot=(0, 0.004, 0.0), mats=("bright_s", "poly_s"))
    R = 0.0128
    body = lathe([(-0.0100, 0.0), (-0.0100, 0.0200), (-0.0085, 0.0250), (-0.0020, 0.0262), (0.0100, 0.0262), (0.0100, 0.0), ], "y", (0, 0, 0), 24)
    pockets = [cyl((R * sin(radians(k * 60)), 0.0090, R * cos(radians(k * 60))), 0.0053, 0.0120, "y", 10) for k in range(6)]
    m.add(body, "poly_s", col=(0.12, 0.12, 0.13), tile=0.1, cut=pockets, nobevel=True, name="body")
    knob = lathe([(-0.0420, 0.0), (-0.0420, 0.0100), (-0.0400, 0.0125), (-0.0340, 0.0130), (-0.0200, 0.0120), (-0.0100, 0.0180), (-0.0100, 0.0)], "y", (0, 0, 0), 20)
    kc = [box((0.0128 * sin(radians(k * 45)), -0.0300, 0.0128 * cos(radians(k * 45))), (0.0030, 0.0200, 0.0030)) for k in range(8)]
    m.add(knob, "poly_s", col=(0.10, 0.10, 0.11), tile=0.1, cut=kc, nobevel=True, name="knob")
    m.add(cyl((0, -0.0425, 0.0), 0.0060, 0.0016, "y", 12), "bright_s", col=(0.6, 0.62, 0.66), tile=0.05, nobevel=True, name="knob_cap")
    for k in range(6):
        a = radians(k * 60)
        ccase, bul = cartridge((R * sin(a), -0.0110, R * cos(a)), "y", 1, 0.0340, 0.0048, 0.0054, 0.0150, 0.0045, segs=10, round_nose=False)
        m.add(ccase, "bright_s", col=BRASS, tile=0.05, nobevel=True, name="case")
        m.add(bul, "bright_s", col=LEAD, tile=0.05, nobevel=True, name="bullet")
    return m.finish()


def ammo_shells():
    """Bundle of seven 12-gauge shells (70 mm): red plastic hulls with crimped tops, brass heads with rims + primers, held by
    a paper band."""
    m = Model("ammo_shells", pivot=(0, 0.0, 0.0), mats=("bright_s", "poly_s"))
    pitch = 0.0208
    pos = [(0.0, 0.0)] + [(pitch * sin(radians(k * 60)), pitch * cos(radians(k * 60))) for k in range(6)]
    for i, (x, z) in enumerate(pos):
        y0 = -0.035 + (0.004 if i % 2 else 0.0)
        head = lathe([(0.0, 0.0), (0.0, 0.0108), (0.0016, 0.0108), (0.0020, 0.0100), (0.0170, 0.0100), (0.0185, 0.0097), (0.0185, 0.0)], "y", (x, y0, z), 12)
        prim = lathe([(-0.0003, 0.0), (-0.0003, 0.0036), (0.0005, 0.0036), (0.0010, 0.0028), (0.0010, 0.0)], "y", (x, y0, z), 10)
        m.add(join(head, prim), "bright_s", col=BRASS, tile=0.05, nobevel=True, name="head")
        hull = lathe([(0.0185, 0.0), (0.0185, 0.0097), (0.0600, 0.0099), (0.0680, 0.0096), (0.0692, 0.0088), (0.0700, 0.0070), (0.0690, 0.0050), (0.0672, 0.0040), (0.0672, 0.0)], "y", (x, y0, z), 12)
        m.add(hull, "poly_s", col=(0.85, 0.06, 0.05), tile=0.06, nobevel=True, name="hull")
    band = lathe([(-0.0100, 0.0330), (-0.0100, 0.0338), (0.0140, 0.0338), (0.0140, 0.0330)], "y", (0, 0, 0), 28, closed=True)
    m.add(band, "poly_s", col=(0.85, 0.75, 0.55), tile=0.1, nobevel=True, name="band")
    return m.finish()


def ammo_scorpion():
    """30-round curved box magazine (CZ Scorpion): polymer body with witness holes, steel feed lips + floor plate, two live
    9 mm rounds visible at the lips."""
    m = Model("ammo_scorpion", pivot=(0, 0.011, -0.075), mats=("poly_s", "bright_s"))
    pts = curved_mag(m, (0, 0.0, 0.0), R=0.45, ang=20.0, w=0.0245, d=0.0405, n=10, mats=("poly_s", "bright_s"), holes=8)
    P0 = pts[0][0]
    for (sx, zc, y0) in ((0.0056, 0.0075, -0.0160), (-0.0056, 0.0030, -0.0185)):
        ccase, bul = cartridge((sx, P0.y + y0, P0.z + zc), "y", 1, 0.0190, 0.0049, 0.0054, 0.0075, 0.0045)
        m.add(ccase, "bright_s", col=BRASS, tile=0.05, nobevel=True, name="round_case")
        m.add(bul, "bright_s", col=COPPER, tile=0.05, nobevel=True, name="round_bullet")
    return m.finish()


def ammo_rpg():
    """PG-7V warhead + sustainer on its own: olive painted 85 mm warhead with bands, ogive and piezo fuze, 40 mm sustainer with
    nozzle ring and six swept fins, booster sleeve."""
    m = Model("ammo_rpg", pivot=(0, 0.215, 0.0), mats=("olive", "poly"))
    _warhead(m, 0.0, fins=True, metal=0, soft=1)
    return m.finish()


ALL = ["glock17", "revolver", "remington870", "scorpion", "rpg", "sledgehammer", "ammo_glock", "ammo_revolver", "ammo_shells", "ammo_scorpion", "ammo_rpg"]


def build_all(only=None, do_export=True):
    """Build + export every model, then write export/sizes.json (Godot-axis extents: x width, y height, z length) for apply_data.py."""
    import json
    out = {}
    for n in (only or ALL):
        globals()[n]()
        if do_export:
            export(n)
        out[n] = INFO[n]
    sizes = {n: [round(INFO[n]["size"][0], 3), round(INFO[n]["size"][2], 3), round(INFO[n]["size"][1], 3)] for n in INFO}
    with open(SRC + "/export/sizes.json", "w") as f:
        json.dump(sizes, f, indent=1)
    return out
