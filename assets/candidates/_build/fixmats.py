# usage: python -I fixmats.py -- chicken|dog in.blend out.glb
import sys, bpy
args = sys.argv[sys.argv.index("--") + 1:]
kind, src, out = args
bpy.ops.wm.open_mainfile(filepath=src, load_ui=False, use_scripts=False)
for o in list(bpy.data.objects):
    if o.type in ('CAMERA', 'LIGHT') or o.name == "Cylinder":
        bpy.data.objects.remove(o, do_unlink=True)
def principled(m):
    nt = m.node_tree
    for n in list(nt.nodes):
        if n.type in ('BSDF_DIFFUSE', 'FRAME') or (n.type == 'OUTPUT_MATERIAL' and n.name != 'Material Output'):
            nt.nodes.remove(n)
    p = next((n for n in nt.nodes if n.type == 'BSDF_PRINCIPLED'), None)
    if p is None:
        p = nt.nodes.new('ShaderNodeBsdfPrincipled')
    o = next(n for n in nt.nodes if n.type == 'OUTPUT_MATERIAL')
    o.target = 'ALL'
    o.is_active_output = True
    nt.links.new(p.outputs[0], o.inputs['Surface'])
    p.inputs['Roughness'].default_value = 0.9
    return p
if kind == "chicken":
    m = bpy.data.materials["Chicken"]
    p = principled(m)
    nt = m.node_tree
    uv = nt.nodes.new('ShaderNodeUVMap'); uv.uv_map = 'UVMap'
    tex = nt.nodes.new('ShaderNodeTexImage'); tex.image = bpy.data.images['UV-Texture.png']
    nt.links.new(uv.outputs[0], tex.inputs[0])
    nt.links.new(tex.outputs['Color'], p.inputs['Base Color'])
    ntex = nt.nodes.new('ShaderNodeTexImage'); ntex.image = bpy.data.images['Chicken-tex']
    ntex.image.colorspace_settings.name = 'Non-Color'
    nt.links.new(uv.outputs[0], ntex.inputs[0])
    nm = nt.nodes.new('ShaderNodeNormalMap'); nm.uv_map = 'UVMap'
    nt.links.new(ntex.outputs['Color'], nm.inputs['Color'])
    nt.links.new(nm.outputs[0], p.inputs['Normal'])
    for name, rgb in (("Comb", (0.62, 0.06, 0.05)), ("Material", (0.75, 0.55, 0.2)), ("Material.001", (0.03, 0.03, 0.03))):
        pp = principled(bpy.data.materials[name]); pp.inputs['Base Color'].default_value = (*rgb, 1)
elif kind == "dog":
    dog = bpy.data.objects["Dog"]
    me = dog.data
    mats = []
    for name, rgb in (("DogCoat", (0.30, 0.20, 0.12)), ("DogTan", (0.58, 0.45, 0.30)), ("DogDark", (0.12, 0.09, 0.07))):
        m = bpy.data.materials.new(name); m.use_nodes = True
        principled(m).inputs['Base Color'].default_value = (*rgb, 1)
        me.materials.append(m); mats.append(len(me.materials) - 1)
    mw = dog.matrix_world
    pts = [mw @ v.co for v in me.vertices]
    lo = [min(p[i] for p in pts) for i in range(3)]
    hi = [max(p[i] for p in pts) for i in range(3)]
    ax = 0 if (hi[0] - lo[0]) > (hi[1] - lo[1]) else 1
    # head end = the end whose top is higher
    n_end = [p for p in pts if p[ax] > hi[ax] - 0.15 * (hi[ax] - lo[ax])]
    p_end = [p for p in pts if p[ax] < lo[ax] + 0.15 * (hi[ax] - lo[ax])]
    head_hi = max(p[2] for p in n_end) > max(p[2] for p in p_end)
    for f in me.polygons:
        c = mw @ f.center
        zr = (c[2] - lo[2]) / (hi[2] - lo[2])
        fr = (c[ax] - lo[ax]) / (hi[ax] - lo[ax])
        fr = fr if head_hi else 1.0 - fr
        mi = mats[0]
        if zr < 0.18 or (fr > 0.9 and zr < 0.85):
            mi = mats[1]
        if zr > 0.88 or fr < 0.06:
            mi = mats[2]
        f.material_index = mi
bpy.ops.export_scene.gltf(filepath=out, export_format='GLB', export_animation_mode='ACTIONS',
    export_apply=False, export_yup=True, export_skins=True, export_animations=True)
print("exported", out)
