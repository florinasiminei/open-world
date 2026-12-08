"""Export an interactive preview from the already built Blender study."""

import sys
from pathlib import Path

import bpy


path = Path(sys.argv[sys.argv.index("--") + 1]).resolve()
road = bpy.data.objects["Carriageway and cut pothole"]
data = road.data
colors = data.color_attributes.new(name="Damage masks", type="FLOAT_COLOR", domain="POINT")
data.color_attributes.active_color = colors
for i, color in enumerate(colors.data):
    color.color = tuple(data.attributes[name].data[i].value for name in (
        "Broken asphalt", "Oxidized asphalt", "Repair coverage")) + (1.0,)
for uv in data.uv_layers.active.data:
    uv.uv = (uv.uv.x * 2.5 + 3.5, uv.uv.y * 2.5)
road.data.materials.clear()
road.data.materials.append(bpy.data.materials.new("Preview asphalt masks"))
bpy.ops.object.select_all(action="DESELECT")
for obj in bpy.context.scene.objects:
    if obj.type == "MESH":
        obj.select_set(True)
bpy.ops.export_scene.gltf(filepath=str(path), export_format="GLB",
                          use_selection=True, export_vertex_color="ACTIVE",
                          export_all_vertex_colors=True)
