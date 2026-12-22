# Turns the CC0 rigged duck into a domestic grey goose: longer, thinner,
# more upright neck, bigger longer body, grey-brown plumage with a pale
# belly, orange bill and feet. usage: python -I goose.py -- duck.blend out.glb
import sys, bpy, mathutils
args = sys.argv[sys.argv.index("--") + 1:]
bpy.ops.wm.open_mainfile(filepath=args[0], load_ui=False, use_scripts=False)
for o in list(bpy.data.objects):
    if o.type in ('CAMERA', 'LIGHT'):
        bpy.data.objects.remove(o, do_unlink=True)
duck = bpy.data.objects["Duck"]
arm = bpy.data.objects["Duck Skeleton"]
NECK = 0.62     # extra neck length (blender units; duck is ~2 tall)
mw = duck.matrix_world
inv = mw.inverted()
amw = arm.matrix_world
# Neck base / top in world space from the neck bone.
nb = arm.data.bones["Bone"]
base_w = amw @ nb.head_local
top_w = amw @ nb.tail_local
gi = {g.name: g.index for g in duck.vertex_groups}
for v in duck.data.vertices:
    w = {g.group: g.weight for g in v.groups}
    wn = w.get(gi["Bone"], 0.0)
    wh = w.get(gi["Bone.001"], 0.0)
    if wn + wh < 0.05:
        continue
    p = mw @ v.co
    t = max(0.0, min(1.0, (p.z - base_w.z) / max(top_w.z - base_w.z, 1e-4)))
    head_part = wh / max(wn + wh, 1e-4)
    t = max(t, head_part)
    lift = NECK * t * (wn + wh)
    # thin the neck (not the head) toward the neck axis
    axis_x = base_w.x + (top_w.x - base_w.x) * t
    if head_part < 0.5:
        p.x = axis_x + (p.x - axis_x) * (1.0 - 0.28 * t)
        p.y = p.y * (1.0 - 0.28 * t)
    p.z += lift
    p.x += 0.08 * t
    v.co = inv @ p
# Move the neck/head bones to match.
bpy.context.view_layer.objects.active = arm
arm.select_set(True)
bpy.ops.object.mode_set(mode='EDIT')
eb = arm.data.edit_bones
ainv = amw.inverted()
d = ainv.to_3x3() @ mathutils.Vector((0.08, 0.0, NECK))
eb["Bone"].tail = eb["Bone"].tail + d
eb["Bone.001"].head = eb["Bone"].tail
eb["Bone.001"].tail = eb["Bone.001"].tail + d
bpy.ops.object.mode_set(mode='OBJECT')
# Longer, heavier body.
duck.scale = (duck.scale[0] * 1.12, duck.scale[1] * 1.05, duck.scale[2])
def col(name, rgb, rough=0.85):
    m = bpy.data.materials.get(name)
    if m is None or not m.node_tree:
        return
    for n in m.node_tree.nodes:
        if n.type == 'BSDF_PRINCIPLED':
            n.inputs['Base Color'].default_value = (*rgb, 1.0)
            n.inputs['Roughness'].default_value = rough
col("DuckBodyMaterial", (0.30, 0.28, 0.25))
col("DuckBeakMaterial", (0.85, 0.42, 0.10), 0.6)
col("FootMaterial", (0.85, 0.42, 0.10), 0.7)
col("NoseMaterial", (0.06, 0.05, 0.05))
bpy.ops.export_scene.gltf(filepath=args[1], export_format='GLB', export_animation_mode='ACTIONS',
    export_apply=False, export_yup=True, export_skins=True, export_animations=True)
print("exported", args[1])
