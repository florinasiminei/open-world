"""Run in Blender background mode with the source glTF and output GLB after --."""

import sys

import bpy

source, output = sys.argv[sys.argv.index("--") + 1:]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=source)
if any(obj.name.startswith("fir_tree_01_c") for obj in bpy.context.view_layer.objects):
    for obj in list(bpy.data.objects):
        if obj.type == "MESH" and not obj.name.startswith("fir_tree_01_c"):
            bpy.data.objects.remove(obj, do_unlink=True)
for obj in list(bpy.context.view_layer.objects):
    if obj.type != "MESH":
        continue
    bpy.context.view_layer.objects.active = obj
    for poly in obj.data.polygons:
        poly.use_smooth = True
    faces = len(obj.data.polygons)
    if faces > 6000:
        modifier = obj.modifiers.new("Roadside LOD", "DECIMATE")
        modifier.ratio = 5600.0 / faces
        bpy.ops.object.modifier_apply(modifier=modifier.name)
    print(obj.name, len(obj.data.polygons), flush=True)
bpy.ops.export_scene.gltf(filepath=output, export_format="GLB")
