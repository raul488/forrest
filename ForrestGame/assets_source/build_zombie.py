"""Forrest zombie: low-poly rigged, textured humanoid with idle / walk / attack / die actions, built in Blender by script.

Run headless (paths are relative to this file, so it works on any machine):
    python3 prep_zombie_tex.py                       # once: writes tex/ZombieSkin_* and tex/ZombieCloth_*
    blender -b -P build_zombie.py                    # writes forrest_zombie.blend, export/zombie.glb, ../assets/parts/zombie.glb

Conventions (same as build_weapons.py): metres, Blender +Z up, the zombie faces Blender +Y, its right hand is +X.
glTF export turns Blender (x, y, z) into Godot (x, z, -y), so in Godot it faces -Z like every CharacterBody here.
Feet on z = 0, origin between the feet. Two materials: cloth (ambientCG Fabric087, CC0, grimed) and skin (procedural,
own work); both multiply a vertex colour, which paints the shirt / trousers / skin / eyes / blood.
Skin weights are computed here (distance to the bones of each body piece's own chain, best two), not by bone heat,
so nothing bleeds between the arms and the torso. Animations are authored as rotations about armature-space axes and
converted to each bone's local space, so the numbers below read as "+X pitch swings a hanging limb forward".
"""
import bpy, math, os, shutil
from math import pi, sin, cos
from mathutils import Vector, Matrix, Quaternion

HERE = os.path.dirname(os.path.abspath(__file__))
GAME = os.path.normpath(os.path.join(HERE, ".."))
TEX = os.path.join(HERE, "tex")
V = Vector
FPS = 30

SHIRT = (0.62, 0.66, 0.70)      # pale blue-grey, Godot tints it per zombie
PANTS = (0.30, 0.30, 0.36)
SKIN = (1.0, 1.0, 1.0)
DIRT = (0.62, 0.55, 0.45)
EYE = (1.9, 1.85, 1.45)         # > 1 so the pale eyes stay bright after the multiply (clamped to 1 on export)
MOUTH = (0.35, 0.08, 0.07)

# ------------------------------------------------------------------------------------------------ skeleton (rest)
BONES = [  # name, head, tail, parent
    ("hips", (0, 0, 0.93), (0, 0, 1.05), None),
    ("spine", (0, 0, 1.05), (0, 0.005, 1.25), "hips"),
    ("chest", (0, 0.005, 1.25), (0, 0.01, 1.47), "spine"),
    ("neck", (0, 0.01, 1.47), (0, 0.02, 1.60), "chest"),
    ("head", (0, 0.02, 1.60), (0, 0.02, 1.84), "neck"),
]
for side, sx in (("R", 1.0), ("L", -1.0)):
    BONES += [
        ("upperarm." + side, (0.19 * sx, 0, 1.43), (0.33 * sx, 0, 1.18), "chest"),
        ("forearm." + side, (0.33 * sx, 0, 1.18), (0.42 * sx, 0.03, 0.95), "upperarm." + side),
        ("hand." + side, (0.42 * sx, 0.03, 0.95), (0.465 * sx, 0.05, 0.79), "forearm." + side),
        ("thigh." + side, (0.095 * sx, 0, 0.93), (0.10 * sx, 0.02, 0.50), "hips"),
        ("shin." + side, (0.10 * sx, 0.02, 0.50), (0.105 * sx, -0.01, 0.09), "thigh." + side),
        ("foot." + side, (0.105 * sx, -0.01, 0.09), (0.11 * sx, 0.15, 0.025), "shin." + side),
    ]
BONE = {b[0]: b for b in BONES}


# ------------------------------------------------------------------------------------------------ mesh builder
class Body:
    def __init__(self):
        self.verts, self.cols, self.chains = [], [], []
        self.faces = []          # (vert idx tuple, uv tuple, material)

    def loft(self, pts, radii, segs, chain, mat_of_ring, col_of_ring, side=V((1, 0, 0)), tile=0.3, cap0=True, cap1=True):
        """Tube through pts with elliptical rings radii[i] = (r_side, r_other). Rings are oriented by parallel transport
        starting from `side`. mat_of_ring(i) / col_of_ring(i, angle) choose material and vertex colour."""
        pts = [V(p) for p in pts]
        n = len(pts)
        tang = []
        for i in range(n):
            a = pts[max(i - 1, 0)]
            b = pts[min(i + 1, n - 1)]
            tang.append((b - a).normalized())
        x = (side - tang[0] * side.dot(tang[0])).normalized()
        rings, frames = [], []
        for i in range(n):
            t = tang[i]
            x = (x - t * x.dot(t)).normalized()
            y = t.cross(x).normalized()
            frames.append((x, y))
            rx, ry = radii[i]
            ring = []
            for k in range(segs):
                a = 2 * pi * k / segs
                p = pts[i] + x * (cos(a) * rx) + y * (sin(a) * ry)
                ring.append(self._v(p, col_of_ring(i, a, p), chain))
            rings.append(ring)
        # arc length for v, mean circumference for u
        s = [0.0]
        for i in range(1, n):
            s.append(s[-1] + (pts[i] - pts[i - 1]).length)
        circ = [pi * (1.5 * (r[0] + r[1]) - math.sqrt((3 * r[0] + r[1]) * (r[0] + 3 * r[1]))) for r in radii]
        for i in range(n - 1):
            m = mat_of_ring(i)
            cu = 0.5 * (circ[i] + circ[i + 1]) / tile
            for k in range(segs):
                k1 = (k + 1) % segs
                u0, u1 = cu * k / segs, cu * (k + 1) / segs
                self.faces.append(((rings[i][k], rings[i][k1], rings[i + 1][k1], rings[i + 1][k]),
                                   ((u0, s[i] / tile), (u1, s[i] / tile), (u1, s[i + 1] / tile), (u0, s[i + 1] / tile)), m))
        for end, ring, flip in ((cap0, rings[0], True), (cap1, rings[-1], False)):
            if not end:
                continue
            i = 0 if flip else n - 1
            c = self._v(pts[i], col_of_ring(i, 0.0, pts[i]), chain)
            m = mat_of_ring(max(i - 1, 0))
            for k in range(segs):
                k1 = (k + 1) % segs
                a0, a1 = 2 * pi * k / segs, 2 * pi * k1 / segs
                r = radii[i]
                uv = ((0.5 + 0.5 * cos(a0) * r[0] / tile, 0.5 + 0.5 * sin(a0) * r[1] / tile),
                      (0.5 + 0.5 * cos(a1) * r[0] / tile, 0.5 + 0.5 * sin(a1) * r[1] / tile), (0.5, 0.5))
                if flip:
                    self.faces.append(((ring[k1], ring[k], c), (uv[1], uv[0], uv[2]), m))
                else:
                    self.faces.append(((ring[k], ring[k1], c), uv, m))

    def _v(self, p, col, chain):
        self.verts.append(V(p))
        self.cols.append(col)
        self.chains.append(chain)
        return len(self.verts) - 1


def seg_dist(p, a, b):
    ab = b - a
    t = max(0.0, min(1.0, (p - a).dot(ab) / max(ab.length_squared, 1e-9)))
    return (a + ab * t - p).length


def weights(p, chain):
    ws = []
    for name in chain:
        _, h, t, _ = BONE[name]
        d = seg_dist(p, V(h), V(t))
        ws.append((1.0 / (d + 0.012) ** 4, name))
    ws.sort(reverse=True)
    ws = ws[:2]
    tot = sum(w for w, _ in ws)
    return [(n, w / tot) for w, n in ws if w / tot > 0.02]


def mix(a, b, t):
    return tuple(a[i] * (1 - t) + b[i] * t for i in range(3))


def build_mesh():
    B = Body()
    CLOTH, SKINM = 0, 1
    # ---- torso: pants below the belt, shirt (torn hem, open collar) above, skin neck
    tz = [0.84, 0.90, 0.97, 1.03, 1.10, 1.20, 1.30, 1.38, 1.45, 1.50, 1.54, 1.58]
    tr = [(0.07, 0.07), (0.16, 0.105), (0.175, 0.115), (0.165, 0.11), (0.16, 0.115), (0.17, 0.12), (0.19, 0.125),
          (0.205, 0.125), (0.205, 0.115), (0.15, 0.09), (0.07, 0.065), (0.058, 0.058)]
    ty = [0.0, 0.0, 0.0, 0.005, 0.012, 0.012, 0.01, 0.006, 0.0, 0.005, 0.012, 0.015]

    def torso_mat(i):
        return SKINM if tz[i] >= 1.50 else CLOTH

    def torso_col(i, a, p):
        z = p.z
        if z < 1.0:
            return PANTS
        if z >= 1.505:
            return SKIN
        c = SHIRT
        if z < 1.06 and sin(a * 3.0 + 1.0) > 0.55:              # ragged hem
            c = mix(c, DIRT, 0.6)
        if p.y > 0.06 and 1.12 < z < 1.30 and abs(p.x) < 0.09:  # bloody front
            c = mix(c, MOUTH, 0.55)
        return c
    B.loft([(0, ty[i], tz[i]) for i in range(len(tz))], tr, 12, ["hips", "spine", "chest", "neck"], torso_mat, torso_col)

    # ---- head + dead eyes
    hz = [1.57, 1.62, 1.66, 1.70, 1.745, 1.79, 1.83, 1.855, 1.868]
    hr = [(0.052, 0.052), (0.074, 0.082), (0.082, 0.095), (0.088, 0.103), (0.092, 0.104), (0.088, 0.098), (0.07, 0.078),
          (0.045, 0.05), (0.015, 0.017)]
    hy = [0.015, 0.02, 0.025, 0.025, 0.02, 0.018, 0.015, 0.012, 0.01]

    def head_col(i, a, p):
        front = p.y > 0.07
        if p.z > 1.80:                                            # matted hair
            return mix(DIRT, (0.18, 0.16, 0.14), 0.7)
        if front and 1.645 < p.z < 1.685 and abs(p.x) < 0.045:
            return MOUTH
        if front and 1.725 < p.z < 1.77 and 0.012 < abs(p.x) < 0.07:
            return (0.30, 0.26, 0.28)                             # sunken sockets
        return SKIN
    B.loft([(0, hy[i], hz[i]) for i in range(len(hz))], hr, 12, ["neck", "head"], lambda i: SKINM, head_col)
    for sx in (1.0, -1.0):
        ec = V((0.036 * sx, 0.104, 1.752))
        B.loft([ec + V((0, -0.012, 0)), ec + V((0, -0.004, 0)), ec + V((0, 0.004, 0)), ec + V((0, 0.009, 0))],
               [(0.004, 0.004), (0.014, 0.012), (0.012, 0.010), (0.003, 0.003)], 6, ["head"], lambda i: SKINM,
               lambda i, a, p: EYE, side=V((1, 0, 0)))

    # face: nose, brow ridge, ears
    B.loft([(0, 0.100, 1.745), (0, 0.112, 1.728), (0, 0.120, 1.708), (0, 0.116, 1.698)],
           [(0.010, 0.010), (0.013, 0.012), (0.016, 0.011), (0.008, 0.006)], 6, ["head"], lambda i: SKINM,
           lambda i, a, p: mix(SKIN, MOUTH, 0.25) if i == 3 else SKIN, side=V((1, 0, 0)))
    B.loft([(-0.07, 0.086, 1.772), (-0.035, 0.104, 1.782), (0.0, 0.108, 1.776), (0.035, 0.104, 1.782), (0.07, 0.086, 1.772)],
           [(0.008, 0.008), (0.013, 0.010), (0.010, 0.009), (0.013, 0.010), (0.008, 0.008)], 6, ["head"], lambda i: SKINM,
           lambda i, a, p: mix(SKIN, (0.30, 0.26, 0.28), 0.3), side=V((0, 0, 1)))
    for sx in (1.0, -1.0):
        B.loft([(0.086 * sx, 0.0, 1.745), (0.104 * sx, -0.012, 1.75), (0.110 * sx, -0.02, 1.758)],
               [(0.028, 0.008), (0.032, 0.007), (0.024, 0.005)], 6, ["head"], lambda i: SKINM,
               lambda i, a, p: mix(SKIN, MOUTH, 0.2), side=V((0, 0, 1)))

    # ---- arms: short torn sleeve, bare forearm, claw hand
    for side, sx in (("R", 1.0), ("L", -1.0)):
        ap = [(0.15 * sx, 0, 1.445), (0.21 * sx, 0, 1.40), (0.27 * sx, 0, 1.30), (0.33 * sx, 0, 1.18), (0.37 * sx, 0.015, 1.07),
              (0.42 * sx, 0.03, 0.95), (0.425 * sx, 0.032, 0.93)]
        ar = [(0.068, 0.068), (0.066, 0.062), (0.056, 0.052), (0.045, 0.042), (0.042, 0.038), (0.033, 0.03), (0.031, 0.029)]

        def arm_mat(i):
            return CLOTH if i < 2 else SKINM

        def arm_col(i, a, p):
            if i <= 1:
                return SHIRT
            if i == 2 and sin(a * 4.0) > 0.3:
                return mix(SHIRT, DIRT, 0.5)                      # frayed sleeve end
            return SKIN
        B.loft(ap, ar, 8, ["chest", "upperarm." + side, "forearm." + side], arm_mat, arm_col, side=V((0, 1, 0)))
        hp = [(0.418 * sx, 0.028, 0.955), (0.43 * sx, 0.035, 0.91), (0.445 * sx, 0.042, 0.865), (0.457 * sx, 0.047, 0.83)]
        hr2 = [(0.026, 0.03), (0.022, 0.045), (0.02, 0.048), (0.016, 0.042)]
        B.loft(hp, hr2, 8, ["forearm." + side, "hand." + side], lambda i: SKINM, lambda i, a, p: SKIN, side=V((1, 0, 0)))
        for f in range(4):                                         # bony claw fingers, slightly curled forward
            oy = -0.03 + f * 0.02
            base = V((0.457 * sx, 0.047 + oy, 0.833))
            fp = [base, base + V((0.006 * sx, 0.006, -0.035)), base + V((0.008 * sx, 0.018, -0.065)),
                  base + V((0.006 * sx, 0.03, -0.083))]
            B.loft(fp, [(0.009, 0.009), (0.008, 0.008), (0.006, 0.006), (0.002, 0.002)], 5, ["hand." + side],
                   lambda i: SKINM, lambda i, a, p: SKIN if i < 2 else DIRT, side=V((1, 0, 0)))

    # ---- legs: trousers torn off at mid shin, bare bony shins, bare dirty feet
        lp = [(0.095 * sx, 0, 0.99), (0.097 * sx, 0.006, 0.86), (0.099 * sx, 0.014, 0.70), (0.10 * sx, 0.02, 0.52),
              (0.101 * sx, 0.014, 0.40), (0.103 * sx, 0.006, 0.28), (0.104 * sx, -0.004, 0.15), (0.105 * sx, -0.01, 0.09)]
        lr = [(0.098, 0.09), (0.088, 0.085), (0.074, 0.072), (0.06, 0.062), (0.06, 0.064), (0.05, 0.052), (0.04, 0.04),
              (0.038, 0.04)]

        def leg_mat(i):
            return CLOTH if i < 5 else SKINM

        def leg_col(i, a, p):
            if i < 5:
                if i == 4 and sin(a * 3.0 + sx) > 0.2:
                    return mix(PANTS, DIRT, 0.7)                  # ragged hem
                return PANTS
            return mix(SKIN, DIRT, 0.35)
        B.loft(lp, lr, 8, ["hips", "thigh." + side, "shin." + side], leg_mat, leg_col, side=V((0, 1, 0)))
        fp = [(0.105 * sx, -0.06, 0.05), (0.105 * sx, -0.015, 0.075), (0.107 * sx, 0.06, 0.05), (0.109 * sx, 0.125, 0.032),
              (0.11 * sx, 0.165, 0.022)]
        fr = [(0.035, 0.035), (0.042, 0.045), (0.045, 0.035), (0.045, 0.024), (0.035, 0.014)]
        B.loft(fp, fr, 8, ["shin." + side, "foot." + side], lambda i: SKINM, lambda i, a, p: mix(SKIN, DIRT, 0.55),
               side=V((1, 0, 0)))
    return B


# ------------------------------------------------------------------------------------------------ materials
def material(name, sid, tile_tint=(1, 1, 1)):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    m.use_backface_culling = True
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bs = nt.nodes.new("ShaderNodeBsdfPrincipled")
    nt.links.new(bs.outputs["BSDF"], out.inputs["Surface"])

    def img(tag, cs):
        n = nt.nodes.new("ShaderNodeTexImage")
        im = bpy.data.images.load(os.path.join(TEX, "%s_512_%s.jpg" % (sid, tag)), check_existing=True)
        im.colorspace_settings.name = cs
        im.pack()
        n.image = im
        return n
    c, n, mr = img("c", "sRGB"), img("n", "Non-Color"), img("mr", "Non-Color")
    vc = nt.nodes.new("ShaderNodeVertexColor")
    vc.layer_name = "Col"
    mx = nt.nodes.new("ShaderNodeMix")
    mx.data_type = "RGBA"
    mx.blend_type = "MULTIPLY"
    mx.inputs[0].default_value = 1.0
    nt.links.new(c.outputs["Color"], mx.inputs[6])
    nt.links.new(vc.outputs["Color"], mx.inputs[7])
    nt.links.new(mx.outputs[2], bs.inputs["Base Color"])
    nm = nt.nodes.new("ShaderNodeNormalMap")
    nt.links.new(n.outputs["Color"], nm.inputs["Color"])
    nt.links.new(nm.outputs["Normal"], bs.inputs["Normal"])
    sep = nt.nodes.new("ShaderNodeSeparateColor")
    nt.links.new(mr.outputs["Color"], sep.inputs["Color"])
    nt.links.new(sep.outputs["Green"], bs.inputs["Roughness"])
    nt.links.new(sep.outputs["Blue"], bs.inputs["Metallic"])
    return m


# ------------------------------------------------------------------------------------------------ scene
def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.render.fps = FPS
    sc.unit_settings.system = "METRIC"


def make_armature():
    ad = bpy.data.armatures.new("ZombieRig")
    ob = bpy.data.objects.new("ZombieRig", ad)
    bpy.context.scene.collection.objects.link(ob)
    bpy.context.view_layer.objects.active = ob
    ob.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    eb = {}
    for name, h, t, parent in BONES:
        b = ad.edit_bones.new(name)
        b.head, b.tail = V(h), V(t)
        b.roll = 0.0
        if parent:
            b.parent = eb[parent]
            b.use_connect = (V(BONE[parent][2]) - V(h)).length < 1e-6
        eb[name] = b
    bpy.ops.object.mode_set(mode="OBJECT")
    return ob


def make_mesh(B, rig):
    me = bpy.data.meshes.new("Zombie")
    me.from_pydata([tuple(v) for v in B.verts], [], [f[0] for f in B.faces])
    me.update()
    uv = me.uv_layers.new(name="UVMap")
    col = me.color_attributes.new("Col", "BYTE_COLOR", "CORNER")
    for poly, (vs, uvs, mat) in zip(me.polygons, B.faces):
        poly.material_index = mat
        poly.use_smooth = True
        for li, vi, u in zip(poly.loop_indices, vs, uvs):
            uv.data[li].uv = u
            c = B.cols[vi]
            if mat == 1 and c in (SHIRT, PANTS):     # a ring shared by cloth and skin faces: skin side stays skin
                c = SKIN
            col.data[li].color = (min(c[0], 1), min(c[1], 1), min(c[2], 1), 1.0)
    me.materials.append(material("zombie_cloth", "ZombieCloth"))
    me.materials.append(material("zombie_skin", "ZombieSkin"))
    ob = bpy.data.objects.new("Zombie", me)
    bpy.context.scene.collection.objects.link(ob)
    for name, *_ in BONES:
        ob.vertex_groups.new(name=name)
    for i, (p, chain) in enumerate(zip(B.verts, B.chains)):
        for name, w in weights(p, chain):
            ob.vertex_groups[name].add([i], w, "REPLACE")
    ob.parent = rig
    mod = ob.modifiers.new("Armature", "ARMATURE")
    mod.object = rig
    return ob


# ------------------------------------------------------------------------------------------------ animation
def _rest_rot(rig, name):
    return rig.data.bones[name].matrix_local.to_3x3()


def key_pose(rig, frame, pose):
    """pose: {bone: (pitch_x, roll_y, yaw_z)} radians about armature-space axes (XYZ order), plus
    {'hips_loc': (x, y, z)} armature-space offset of the hips. Every bone is keyed on every key frame."""
    for pb in rig.pose.bones:
        pb.rotation_mode = "QUATERNION"
        e = pose.get(pb.name, (0.0, 0.0, 0.0))
        qg = (Quaternion((0, 0, 1), e[2]) @ Quaternion((0, 1, 0), e[1]) @ Quaternion((1, 0, 0), e[0]))
        r = _rest_rot(rig, pb.name)
        ql = (r.inverted() @ qg.to_matrix() @ r).to_quaternion()
        pb.rotation_quaternion = ql
        pb.keyframe_insert("rotation_quaternion", frame=frame, group=pb.name)
        if pb.name == "hips":
            pb.location = r.inverted() @ V(pose.get("hips_loc", (0, 0, 0)))
            pb.keyframe_insert("location", frame=frame, group=pb.name)


def make_action(rig, name, keys, cyclic):
    act = bpy.data.actions.new(name)
    act.use_fake_user = True
    rig.animation_data_create()
    rig.animation_data.action = act
    for f, pose in keys:
        key_pose(rig, f, pose)
    for fc in _fcurves(act):
        for kp in fc.keyframe_points:
            kp.interpolation = "BEZIER"
        if cyclic:
            fc.modifiers.new("CYCLES")
    act.use_frame_range = True
    act.frame_range = (keys[0][0], keys[-1][0])
    act.use_cyclic = cyclic
    tr = rig.animation_data.nla_tracks.new()
    tr.name = name
    tr.strips.new(name, int(keys[0][0]), act)
    rig.animation_data.action = None
    return act


def _fcurves(act):
    if hasattr(act, "fcurves") and len(getattr(act, "fcurves", [])) > 0:
        return list(act.fcurves)
    out = []
    for layer in getattr(act, "layers", []):
        for strip in layer.strips:
            for bag in strip.channelbags:
                out.extend(bag.fcurves)
    return out


def arms(p, f_extra=0.0, spread=0.0, d=0.0):
    """Both arms reaching forward at pitch p (with small per-arm offset d)."""
    # the rest pose is an A-pose (arms 29 deg out), so a forward reach needs an inward yaw (+Z for the right arm)
    yaw = 0.5 * sin(max(0.0, min(p, pi / 2))) - spread
    return {"upperarm.R": (p + d, 0.0, yaw), "upperarm.L": (p - d, 0.0, -yaw),
            "forearm.R": (0.25 + f_extra, 0.0, 0.0), "forearm.L": (0.25 + f_extra, 0.0, 0.0),
            "hand.R": (0.1, 0.0, 0.0), "hand.L": (0.1, 0.0, 0.0)}


def anim_idle():
    keys = []
    for f in range(0, 61, 10):
        t = f / 60 * 2 * pi
        p = {"spine": (-0.12, 0.03 * sin(t), 0.0), "chest": (-0.12, 0.04 * sin(t + 0.5), 0.03 * sin(t)),
             "neck": (-0.1, 0.0, 0.0), "head": (0.18 + 0.06 * sin(t + 1.0), 0.28 + 0.08 * sin(t), 0.12 * sin(t * 1.0)),
             "thigh.R": (0.08, 0.0, 0.0), "thigh.L": (0.12, 0.0, 0.0), "shin.R": (-0.14, 0.0, 0.0), "shin.L": (-0.2, 0.0, 0.0),
             "foot.R": (0.06, 0.0, 0.0), "foot.L": (0.08, 0.0, 0.0), "hips_loc": (0.0, 0.0, -0.012 + 0.006 * sin(t))}
        p.update(arms(0.55 + 0.06 * sin(t + 0.4), 0.15, 0.05, 0.05 * sin(t)))
        keys.append((f, p))
    return keys


def anim_walk():
    """Shambling walk, one stride cycle = 36 frames (1.2 s), stride ~1.3 m: matches ~1.1 m/s at speed_scale 1.
    The left leg drags (shorter swing, stiffer knee)."""
    keys = []
    for f in range(0, 37, 3):
        t = f / 36 * 2 * pi
        sw = sin(t)
        p = {
            "hips_loc": (0.02 * sin(t), 0.0, -0.025 + 0.022 * abs(cos(t))),
            "hips": (0.0, 0.07 * sin(t), 0.10 * sin(t)),
            "spine": (-0.16, -0.04 * sin(t), -0.06 * sin(t)), "chest": (-0.18, -0.05 * sin(t), -0.05 * sin(t)),
            "neck": (-0.12, 0.0, 0.0), "head": (0.22, 0.22 + 0.08 * sin(t * 2), 0.1 * sin(t)),
            "thigh.R": (0.42 * sw + 0.05, 0.0, 0.0), "thigh.L": (-0.30 * sw + 0.05, 0.0, 0.0),
            "shin.R": (-0.12 - 0.55 * max(0.0, -cos(t + 0.6)), 0.0, 0.0),
            "shin.L": (-0.10 - 0.25 * max(0.0, cos(t + 0.6)), 0.0, 0.0),
            "foot.R": (0.15 * max(0.0, -sw), 0.0, 0.0), "foot.L": (0.25, 0.0, 0.0),
        }
        p.update(arms(1.30 + 0.08 * sin(t * 2), 0.1, 0.0, 0.08 * sin(t)))
        keys.append((f, p))
    return keys


def anim_attack():
    """Two-handed overhead claw, 24 frames (0.8 s); the hit lands around frame 11."""
    def pose(arm_p, fore, chest, lean_y):
        p = {"spine": (chest * 0.5, 0.0, 0.0), "chest": (chest, 0.0, 0.0), "neck": (-0.1, 0.0, 0.0), "head": (0.15, 0.1, 0.0),
             "thigh.R": (0.35, 0.0, 0.0), "thigh.L": (-0.15, 0.0, 0.0), "shin.R": (-0.35, 0.0, 0.0), "shin.L": (-0.1, 0.0, 0.0),
             "foot.R": (0.0, 0.0, 0.0), "foot.L": (0.15, 0.0, 0.0), "hips_loc": (0.0, lean_y, -0.03)}
        p.update(arms(arm_p, fore, -0.05))
        return p
    return [(0, pose(1.3, 0.1, -0.18, 0.0)), (6, pose(2.5, 0.6, 0.05, -0.03)), (11, pose(0.6, 0.0, -0.6, 0.1)),
            (16, pose(0.35, 0.1, -0.55, 0.1)), (24, pose(1.3, 0.1, -0.18, 0.0))]


def anim_die():
    """Knees buckle, then a fall onto the back; 40 frames, holds the last pose."""
    k0 = {"spine": (-0.16, 0, 0), "chest": (-0.18, 0, 0), "head": (0.2, 0.2, 0), "hips_loc": (0, 0, -0.02)}
    k0.update(arms(1.3, 0.1))
    k1 = {"spine": (-0.3, 0.1, 0), "chest": (-0.2, 0.1, 0), "head": (0.5, 0.3, 0.2), "hips_loc": (0, 0.05, -0.32),
          "thigh.R": (1.1, 0, -0.1), "thigh.L": (0.9, 0, 0.1), "shin.R": (-1.9, 0, 0), "shin.L": (-1.6, 0, 0),
          "foot.R": (0.5, 0, 0), "foot.L": (0.4, 0, 0)}
    k1.update(arms(0.6, 0.4, 0.2))
    k2 = {"hips": (0.9, 0.1, 0.05), "spine": (0.1, 0, 0), "chest": (0.1, 0, 0), "head": (-0.3, 0.5, 0.3),
          "hips_loc": (0, -0.3, -0.62), "thigh.R": (0.5, 0, -0.1), "thigh.L": (0.4, 0, 0.15), "shin.R": (-1.2, 0, 0),
          "shin.L": (-0.9, 0, 0), "foot.R": (0.3, 0, 0), "foot.L": (0.3, 0, 0)}
    k2.update(arms(-0.2, 0.3, 0.5))
    k3 = {"hips": (1.52, 0.06, 0.08), "spine": (0.06, 0, 0), "chest": (0.04, 0, 0), "neck": (0.1, 0, 0), "head": (-0.25, 0.25, 0.9),
          "hips_loc": (0, -0.55, -0.80), "thigh.R": (0.12, 0, -0.18), "thigh.L": (0.0, 0, 0.12), "shin.R": (-0.35, 0, 0),
          "shin.L": (-0.15, 0, 0), "foot.R": (-0.5, 0.3, 0), "foot.L": (-0.4, -0.2, 0),
          "upperarm.R": (-0.3, 0.0, -0.9), "upperarm.L": (-0.2, 0.0, 1.1), "forearm.R": (0.4, 0, 0), "forearm.L": (0.2, 0, 0)}
    return [(0, k0), (12, k1), (24, k2), (32, k3), (40, k3)]


def build(export=True):
    reset()
    rig = make_armature()
    body = make_mesh(build_mesh(), rig)
    make_action(rig, "idle", anim_idle(), True)
    make_action(rig, "walk", anim_walk(), True)
    make_action(rig, "attack", anim_attack(), False)
    make_action(rig, "die", anim_die(), False)
    tris = sum(len(p.vertices) - 2 for p in body.data.polygons)
    print("ZOMBIE tris=%d verts=%d bones=%d actions=%s" % (tris, len(body.data.vertices), len(rig.data.bones),
                                                          [a.name for a in bpy.data.actions]))
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(HERE, "forrest_zombie.blend"), compress=True)
    if export:
        path = os.path.join(HERE, "export", "zombie.glb")
        os.makedirs(os.path.dirname(path), exist_ok=True)
        for o in bpy.data.objects:
            o.select_set(o.name in ("Zombie", "ZombieRig"))
        bpy.context.view_layer.objects.active = rig
        bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_yup=True,
                                  export_materials="EXPORT", export_image_format="AUTO", export_vertex_color="NAME",
                                  export_vertex_color_name="Col",
                                  export_normals=True, export_tangents=True, export_skins=True, export_animations=True,
                                  export_animation_mode="NLA_TRACKS", export_force_sampling=True, export_def_bones=False,
                                  export_optimize_animation_size=True, export_cameras=False, export_lights=False)
        os.makedirs(os.path.join(GAME, "assets", "parts"), exist_ok=True)
        shutil.copyfile(path, os.path.join(GAME, "assets", "parts", "zombie.glb"))
        print("ZOMBIE exported", path, os.path.getsize(path))


if __name__ == "__main__":
    build()
