"""Create the runtime boulder from the downloaded Poly Haven glTF using Blender."""

import bpy

bpy.ops.object.select_all(action="SELECT")
bpy.ops.object.delete(use_global=False)
bpy.ops.import_scene.gltf(filepath="assets/world/terrain-scans/boulder-01/boulder_01_1k.gltf")
for obj in bpy.context.scene.objects:
    if obj.type != "MESH":
        continue
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.remove_doubles(threshold=0.00001)
    bpy.ops.object.mode_set(mode="OBJECT")
    modifier = obj.modifiers.new("Runtime mesh", "DECIMATE")
    modifier.ratio = 0.12
    bpy.ops.object.modifier_apply(modifier=modifier.name)
    print("Optimized triangles:", len(obj.data.polygons))
bpy.ops.export_scene.gltf(filepath="assets/world/terrain-scans/boulder-01-runtime.glb",
                          export_format="GLB")
