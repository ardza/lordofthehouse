# Usage: python -I tree_lods.py -- <in.gltf> <out.gltf> [bark1 leaf1 bark2 leaf2]
import bpy, sys, bmesh, random
from mathutils import Vector
a = sys.argv[sys.argv.index('--')+1:]
src, dst = a[0], a[1]
r = [float(x) for x in a[2:6]] if len(a) >= 6 else [0.12, 0.5, 0.035, 0.25]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src)
base = [o for o in bpy.data.objects if o.type == 'MESH'][0]
bpy.ops.object.select_all(action='DESELECT')
base.select_set(True); bpy.context.view_layer.objects.active = base
bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
base.name = 'LOD0'
def is_leaf(mat): return mat is not None and 'Bark' not in mat.name
def make_lod(name, bark_ratio, leaf_keep, leaf_grow, seed):
    me = base.data.copy(); ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    bm = bmesh.new(); bm.from_mesh(me)
    mats = me.materials
    leaf_faces = [f for f in bm.faces if is_leaf(mats[f.material_index])]
    # loose leaf islands
    seen = set(); islands = []
    for f in leaf_faces:
        if f.index in seen: continue
        stack = [f]; isl = []; seen.add(f.index)
        while stack:
            g = stack.pop(); isl.append(g)
            for e in g.edges:
                for h in e.link_faces:
                    if h.index not in seen and is_leaf(mats[h.material_index]):
                        seen.add(h.index); stack.append(h)
        islands.append(isl)
    rng = random.Random(seed)
    kill = []
    for isl in islands:
        if rng.random() > leaf_keep:
            kill.extend(isl)
        else:
            vs = {v for fc in isl for v in fc.verts}
            c = sum((v.co for v in vs), Vector()) / len(vs)
            for v in vs: v.co = c + (v.co - c) * leaf_grow
    bmesh.ops.delete(bm, geom=kill, context='FACES')
    bm.to_mesh(me); bm.free()
    # decimate bark only: split it off, collapse, join back
    bpy.ops.object.select_all(action='DESELECT'); ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    bpy.ops.object.mode_set(mode='EDIT'); bpy.ops.mesh.select_all(action='DESELECT')
    bpy.ops.object.mode_set(mode='OBJECT')
    for p in me.polygons: p.select = not is_leaf(mats[p.material_index])
    bpy.ops.object.mode_set(mode='EDIT'); bpy.ops.mesh.separate(type='SELECTED')
    bpy.ops.object.mode_set(mode='OBJECT')
    bark = [o for o in bpy.context.selected_objects if o != ob][0]
    bmb = bmesh.new(); bmb.from_mesh(bark.data)
    bmesh.ops.remove_doubles(bmb, verts=bmb.verts, dist=0.002); bmb.to_mesh(bark.data); bmb.free()
    m = bark.modifiers.new('dec', 'DECIMATE'); m.ratio = bark_ratio; m.use_collapse_triangulate = True
    bpy.context.view_layer.objects.active = bark
    bpy.ops.object.select_all(action='DESELECT'); bark.select_set(True)
    bpy.ops.object.modifier_apply(modifier='dec')
    bark.select_set(True); ob.select_set(True); bpy.context.view_layer.objects.active = ob
    bpy.ops.object.join()
    return ob
l1 = make_lod('LOD1', r[0], r[1], 1.0 / max(r[1], 0.01) ** 0.5 * 0.9, 1)
l2 = make_lod('LOD2', r[2], r[3], 1.0 / max(r[3], 0.01) ** 0.5 * 0.85, 2)
for o in (l1, l2): o.location.x = 0
def tris(o): return sum(len(p.vertices) - 2 for p in o.data.polygons)
print('TRIS', dst.split('/')[-1], tris(base), tris(l1), tris(l2))
bpy.ops.object.select_all(action='SELECT')
bpy.ops.export_scene.gltf(filepath=dst, export_format='GLTF_SEPARATE', use_selection=True, export_image_format='AUTO', export_apply=True)
for o in (base, l1, l2):
    per = {}
    for p in o.data.polygons:
        k = o.data.materials[p.material_index].name; per[k] = per.get(k, 0) + len(p.vertices) - 2
    print('SPLIT', o.name, per)
