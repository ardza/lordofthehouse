# Builds a long wool robe with bell sleeves and a deep hood with a shoulder
# mantle, skinned to the MRPG armature (custom distance weights), textured
# with a tinted CC0 fabric.
# usage: python -I robe.py -- mrpg.glb fabric_diff.jpg fabric_nor.jpg out.glb r,g,b [r,g,b trim]
import sys, math, bpy, bmesh, numpy as np
from mathutils import Vector
args = sys.argv[sys.argv.index("--") + 1:]
src, diff, nor, out, tint = args[0], args[1], args[2], args[3], [float(x) for x in args[4].split(",")]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src)
arm = next(o for o in bpy.data.objects if o.type == 'ARMATURE')
bodies = [o for o in bpy.data.objects if o.type == 'MESH' and o.parent == arm]
B = {b.name: (arm.matrix_world @ b.head_local, arm.matrix_world @ b.tail_local) for b in arm.data.bones}
ARMISH = ("arm_", "palm", "index", "middle", "ring", "pinky", "thumb", "wep")

# ---- body extents per height (arms excluded) ----
pts = []
for o in bodies:
    if "hair" in o.name:
        continue
    vg = {g.index: g.name for g in o.vertex_groups}
    for v in o.data.vertices:
        if v.groups:
            g = max(v.groups, key=lambda g: g.weight)
            if any(k in vg.get(g.group, "") for k in ARMISH):
                continue
        pts.append(tuple(o.matrix_world @ v.co))
pts = np.array(pts)
def ext(z, band=0.12):
    sel = pts[np.abs(pts[:, 2] - z) < band]
    if len(sel) == 0:
        return 0.3, 0.3, 0.0
    return np.abs(sel[:, 0]).max(), (sel[:, 1].max() - sel[:, 1].min()) * 0.5, (sel[:, 1].max() + sel[:, 1].min()) * 0.5

def ring_mesh(name, rings, seg, closed=True):
    """rings: list of lists of Vector (seg points each); returns object with quads between rings."""
    me = bpy.data.meshes.new(name)
    bm = bmesh.new()
    vs = [[bm.verts.new(p) for p in r] for r in rings]
    uv_l = bm.loops.layers.uv.new("UVMap")
    for i in range(len(vs) - 1):
        for j in range(seg if closed else seg - 1):
            a, b = vs[i][j], vs[i][(j + 1) % seg]
            c, d = vs[i + 1][(j + 1) % seg], vs[i + 1][j]
            f = bm.faces.new((a, b, c, d))
            for lp, (uu, vv) in zip(f.loops, ((j, i), (j + 1, i), (j + 1, i + 1), (j, i + 1))):
                lp[uv_l].uv = (uu / seg * 3.0, -vv * 0.35)
    bm.to_mesh(me)
    bm.free()
    o = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(o)
    return o

SEG = 28
# ---- robe body: shoulders -> hem ----
pel_z = B["pelvis"][0].z
hip_rx, hip_ry, hip_cy = ext(pel_z - 0.1, 0.2)
hem_rx, hem_ry, hem_cy = ext(0.25, 0.3)
hip_rx = hip_rx * 1.1 + 0.06; hip_ry = hip_ry * 1.15 + 0.07
hem_rx = max(hem_rx + 0.13, hip_rx * 1.26); hem_ry = max(hem_ry + 0.14, hip_ry * 1.34)
zs = list(np.linspace(3.32, 0.08, 22))
rings = []
for k, z in enumerate(zs):
    if z >= pel_z - 0.1:
        rx, ry, cy = ext(z)
        rx = rx * 1.06 + 0.05; ry = ry * 1.12 + 0.06
        if z > 3.15:
            s_ = (z - 3.15) / 0.17
            rx *= (1 - 0.3 * s_)
    else:
        t = (pel_z - 0.1 - z) / (pel_z - 0.1 - 0.08)
        e = t ** 1.3
        rx = hip_rx + (hem_rx - hip_rx) * e; ry = hip_ry + (hem_ry - hip_ry) * e
        cy = hip_cy + (hem_cy - hip_cy) * t
    ring = []
    pleat = 0.0 if z >= pel_z else min(1.0, (pel_z - z) / 1.0) * 0.022
    for j in range(SEG):
        a_ = 2 * math.pi * j / SEG
        fold = 1.0 + pleat * math.sin(a_ * 9)
        ring.append(Vector((math.sin(a_) * rx * fold, cy - math.cos(a_) * ry * fold, z)))
    rings.append(ring)
rings.insert(0, [Vector((math.sin(2 * math.pi * j / SEG) * 0.2, 0.03 - math.cos(2 * math.pi * j / SEG) * 0.18, 3.46)) for j in range(SEG)])
robe = ring_mesh("Robe", rings, SEG)

# ---- bell sleeves ----
sleeves = []
for side in ("L", "R"):
    sh, el = B["arm_upper_" + side]
    _, wr = B["arm_lower_" + side]
    path = [sh + (sh - el).normalized() * 0.02, el, wr - (wr - el).normalized() * 0.04]
    radii = [0.2, 0.16, 0.27]
    rs = []
    n_along = 9
    for i in range(n_along):
        t = i / (n_along - 1)
        if t < 0.5:
            p = path[0].lerp(path[1], t * 2); r = radii[0] + (radii[1] - radii[0]) * t * 2
        else:
            p = path[1].lerp(path[2], (t - 0.5) * 2); r = radii[1] + (radii[2] - radii[1]) * ((t - 0.5) * 2) ** 1.6
        d = (path[2] - path[0]).normalized()
        u = d.cross(Vector((0, 0, 1))).normalized(); w = d.cross(u).normalized()
        seg = 16
        ring = []
        for j in range(seg):
            a = 2 * math.pi * j / seg
            # bell hangs: lower half of the cuff drops further
            sag = 1.0 + 0.35 * t * max(0.0, -math.sin(a))
            ring.append(p + (u * math.cos(a) + w * math.sin(a)) * r * sag)
        rs.append(ring)
    sleeves.append(ring_mesh("Sleeve_" + side, rs, 16))

# ---- hood + mantle ----
# Built as an open grid: each ring spans the angle range outside the face
# opening, so the opening rim is a smooth oval edge (no deleted quads).
hc = B["head"][0] + Vector((0, 0.03, 0.3))     # cranium centre
HU = 40
prof = []   # (z, rx, ry_back, ry_front, dy, opening half-angle)
N = 22
zc = 3.83
for i in range(N):
    t = i / (N - 1.0)          # 0 top .. 1 jaw
    ang = t * math.pi * 0.62
    z = hc.z + 0.42 * math.cos(ang) + 0.04
    r = 0.36 * math.sin(ang) + (0.035 if i > 0 else 0.0)
    q = (z - zc) / 0.34
    op = math.radians(62) * max(0.0, 1.0 - q * q) ** 0.5 if abs(q) < 1 else 0.0
    prof.append((z, r * 0.95, r * 1.12, r * 1.1, 0.0, op))
for (z, rx, ry) in ((3.53, 0.36, 0.33), (3.47, 0.53, 0.39), (3.37, 0.62, 0.45), (3.24, 0.66, 0.48), (3.1, 0.68, 0.5), (2.97, 0.69, 0.51)):
    prof.append((z, rx, ry, ry, -0.1, 0.0))
hood_rings = []
for (z, rx, ryb, ryf, dy, op) in prof:
    ring = []
    for j in range(HU + 1):
        a_ = op + (2 * math.pi - 2 * op) * j / HU      # a_=0 is straight forward
        y = -math.cos(a_)
        ry = ryf if y < 0 else ryb
        p = Vector((math.sin(a_) * rx, hc.y + y * ry + dy, z))
        if dy == 0.0 and y < 0:          # brim projects past the face and droops
            k = max(0.0, -y - 0.3) / 0.7
            p.y -= 0.09 * k
            if z > zc:
                p.z -= 0.05 * k * min(1.0, (z - zc) / 0.2)
        if z > hc.z and y > 0:            # soft cowl peak toward the back
            p.y += 0.16 * ((z - hc.z) / 0.45) * y ** 3
        ring.append(p)
    hood_rings.append(ring)
apex = sum(hood_rings[1], Vector()) / len(hood_rings[1]) + Vector((0, 0, 0.015))
hood_rings[0] = [apex.copy() for _ in hood_rings[0]]
# grid (not closed around: the seam is the face opening, or a duplicate seam behind)
me = bpy.data.meshes.new("Hood"); bm = bmesh.new()
vs = [[bm.verts.new(p) for p in r] for r in hood_rings]
uvl = bm.loops.layers.uv.new("UVMap")
for i in range(len(vs) - 1):
    for j in range(HU):
        f = bm.faces.new((vs[i][j], vs[i][j + 1], vs[i + 1][j + 1], vs[i + 1][j]))
        for lp, (uu, vv) in zip(f.loops, ((j, i), (j + 1, i), (j + 1, i + 1), (j, i + 1))):
            lp[uvl].uv = (uu / HU * 3.0, -vv * 0.3)
bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.002)
bm.to_mesh(me); bm.free()
hood = bpy.data.objects.new("Hood", me); bpy.context.collection.objects.link(hood)

# ---- weights ----
def seg_dist(p, a, b):
    ab = b - a; t = max(0.0, min(1.0, (p - a).dot(ab) / max(ab.dot(ab), 1e-9)))
    return (p - (a + ab * t)).length
def weigh(o, fn):
    names = set()
    data = []
    for v in o.data.vertices:
        w = fn(o.matrix_world @ v.co)
        s = sum(w.values()) or 1.0
        w = {k: x / s for k, x in w.items() if x / s > 0.01}
        data.append(w); names |= set(w)
    grp = {n: o.vertex_groups.new(name=n) for n in names}
    for v, w in zip(o.data.vertices, data):
        for k, x in w.items():
            grp[k].add([v.index], x, 'REPLACE')
def smooth(e0, e1, x):
    t = max(0.0, min(1.0, (x - e0) / (e1 - e0))); return t * t * (3 - 2 * t)
def robe_w(p):
    if p.z > pel_z + 0.15:
        up = smooth(2.6, 3.3, p.z)
        w = {"torso": 1.0 - 0.6 * up * 0}
        if p.z > 3.15:
            side = "L" if p.x > 0 else "R"
            w["shoulder_" + side] = smooth(0.15, 0.45, abs(p.x)) * 0.6
        if p.z < 2.6:
            w["pelvis"] = 1.0 - smooth(2.3, 2.6, p.z)
        return w
    # Above the knee line the front panel rides on the thighs and the back
    # panel stays with the pelvis; below the knee line the whole skirt hangs
    # from the shins. Seated, the robe drapes over the lap and knees and falls
    # straight from the knee line; standing and walking it hangs as before.
    knee_z = B["leg_lower_L"][0].z
    front = smooth(0.1, -0.3, p.y - hip_cy)          # -Y is forward
    t = smooth(pel_z + 0.12, pel_z - 0.3, p.z)
    below = 1.0 - smooth(knee_z - 0.2, knee_z + 0.15, p.z)
    sL = smooth(-0.22, 0.22, p.x)
    thigh = t * (0.45 + 0.55 * front) * (1.0 - below)
    shin = t * below
    w = {"pelvis": max(0.0, 1.0 - thigh - shin)}
    for side, sh in (("L", sL), ("R", 1 - sL)):
        w["leg_upper_" + side] = thigh * sh
        w["leg_lower_" + side] = shin * sh
    return w
def sleeve_w(side):
    sh, el = B["arm_upper_" + side]; _, wr = B["arm_lower_" + side]
    def f(p):
        du = seg_dist(p, sh, el); dl = seg_dist(p, el, wr)
        w = {"arm_upper_" + side: 1 / (du ** 3 + 1e-4), "arm_lower_" + side: 1 / (dl ** 3 + 1e-4)}
        return w
    return f
def hood_w(p):
    hd = smooth(3.3, 3.6, p.z)
    w = {"head": hd, "torso": 1 - hd}
    if p.z < 3.35 and abs(p.x) > 0.25:
        side = "L" if p.x > 0 else "R"
        w["shoulder_" + side] = (1 - hd) * smooth(0.25, 0.6, abs(p.x)) * 0.8
    return w
weigh(robe, robe_w); weigh(sleeves[0], sleeve_w("L")); weigh(sleeves[1], sleeve_w("R")); weigh(hood, hood_w)

# ---- material ----
def fabric(name, rgb):
    m = bpy.data.materials.new(name); m.use_nodes = True; m.use_backface_culling = False
    nt = m.node_tree; p = nt.nodes["Principled BSDF"]
    img = bpy.data.images.load(diff)
    # pre-tint the albedo (multiply) so the glTF carries the dyed cloth
    px = np.empty(len(img.pixels), dtype=np.float32); img.pixels.foreach_get(px)
    px = px.reshape(-1, 4); lum = px[:, :3].mean(axis=1, keepdims=True)
    px[:, :3] = (px[:, :3] * 0.35 + lum * 0.65) * np.array(rgb, dtype=np.float32) * 1.6
    img2 = bpy.data.images.new(name + "_albedo", img.size[0], img.size[1])
    img2.pixels.foreach_set(np.clip(px, 0, 1).ravel()); img2.file_format = 'JPEG'
    img2.filepath_raw = "/tmp/claude-0/s/819118326917/scratchpad/out_glb/" + name + "_albedo.jpg"; img2.save()
    t = nt.nodes.new('ShaderNodeTexImage'); t.image = img2
    nt.links.new(t.outputs['Color'], p.inputs['Base Color'])
    n = nt.nodes.new('ShaderNodeTexImage'); n.image = bpy.data.images.load(nor); n.image.colorspace_settings.name = 'Non-Color'
    nm = nt.nodes.new('ShaderNodeNormalMap'); nm.inputs['Strength'].default_value = 0.7
    nt.links.new(n.outputs['Color'], nm.inputs['Color']); nt.links.new(nm.outputs[0], p.inputs['Normal'])
    p.inputs['Roughness'].default_value = 0.95
    return m
mat = fabric("Robe_" + out.split("/")[-1].split(".")[0], tint)
for o in [robe, hood] + sleeves:
    o.data.materials.append(mat)
    for poly in o.data.polygons: poly.use_smooth = True
    o.parent = arm
    mod = o.modifiers.new("Armature", 'ARMATURE'); mod.object = arm
for o in bodies:
    bpy.data.objects.remove(o, do_unlink=True)
for o in list(bpy.data.objects):
    if o.type == 'MESH' and o.parent is None:
        bpy.data.objects.remove(o, do_unlink=True)
bpy.ops.export_scene.gltf(filepath=out, export_format='GLB', export_animations=False, export_skins=True, export_yup=True)
print("exported", out)
