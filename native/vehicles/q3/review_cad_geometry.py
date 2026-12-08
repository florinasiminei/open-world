"""Build a neutral Blender review scene from staged vehicle CAD surfaces."""

import argparse
import json
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Vector


def aim(obj, point):
    obj.rotation_euler = (point - obj.location).to_track_quat("-Z", "Y").to_euler()


def make_scene(data):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    rig = bpy.data.collections.new("CAD review")
    scene.collection.children.link(rig)
    clay = bpy.data.materials.new("Neutral inspection clay")
    clay.diffuse_color = (.46, .49, .52, 1)
    clay.use_nodes = True
    shader = clay.node_tree.nodes["Principled BSDF"]
    shader.inputs["Base Color"].default_value = clay.diffuse_color
    shader.inputs["Roughness"].default_value = .32
    root = bpy.data.objects.new("VehicleCAD", None)
    rig.objects.link(root)
    root["cad_vehicle"] = data["vehicle"]
    root["coordinate_frame"] = data["coordinate_frame"]
    root["omitted_faces"] = sum(part.get("omitted_faces", 0) for part in data["parts"])
    for key in ("reference", "source_kind", "source_file", "source_sha256", "length_scale", "scale_note",
                "linear_deflection_mm", "angular_deflection_deg"):
        if key in data:
            scene[key] = root[key] = data[key]
    slots = {}
    slot_pivots = data.get("pivots_m", {})
    for slot in dict.fromkeys(part["slot"] for part in data["parts"]):
        anchor = bpy.data.objects.new(slot, None)
        rig.objects.link(anchor)
        anchor.parent = root
        anchor.location = slot_pivots.get(slot, (0, 0, 0))
        anchor["vehicle_slot"] = slot
        anchor["pivot_registered"] = slot in slot_pivots
        slots[slot] = anchor
    for part in data["parts"]:
        slot = part["slot"]
        anchor = slots[slot]
        mesh = bpy.data.meshes.new(part["name"])
        pivot = tuple(anchor.location)
        local_points = [tuple(value - origin for value, origin in zip(point, pivot))
                        for point in part["vertices_m"]]
        mesh.from_pydata(local_points, [], part["triangles"])
        if mesh.validate():
            raise ValueError(f"{part['name']} required geometry correction during import")
        # STEP faces have separate edge samples. Join only coincident points
        # within each part so inspectable seams between components are preserved.
        bm = bmesh.new()
        try:
            bm.from_mesh(mesh)
            bmesh.ops.remove_doubles(bm, verts=list(bm.verts), dist=0.000001)
            for edge in bm.edges:
                edge.smooth = edge.is_manifold and edge.calc_face_angle(0.0) < .35
            for face in bm.faces:
                face.smooth = True
            bm.to_mesh(mesh)
        finally:
            bm.free()
        obj = bpy.data.objects.new(part["name"], mesh)
        obj["cad_instance"] = part["instance"]
        obj["slot"] = slot
        obj["omitted_faces"] = part.get("omitted_faces", 0)
        rig.objects.link(obj)
        obj.parent = anchor
        mesh.materials.append(clay)
    low = Vector(tuple(min(part["bounds_m"][i][0] for part in data["parts"]) for i in range(3)))
    high = Vector(tuple(max(part["bounds_m"][i][1] for part in data["parts"]) for i in range(3)))
    center = (low + high) / 2
    span = max(high - low)
    if span <= 0:
        raise ValueError("The reviewed geometry has no extent")

    scene.world = bpy.data.worlds.new("Inspection studio")
    scene.world.use_nodes = True
    scene.world.node_tree.nodes["Background"].inputs[0].default_value = (.20, .22, .25, 1)
    scene.world.node_tree.nodes["Background"].inputs[1].default_value = .45
    for index, direction in enumerate(((-2, 1, 2), (-1, -2, 1), (0, 0, 3))):
        light = bpy.data.lights.new(f"Area {index+1}", "AREA")
        light.energy = span * span * (240 if index == 0 else 95)
        light.shape = "RECTANGLE"
        light.size = span
        light.size_y = span * .45
        obj = bpy.data.objects.new(light.name, light)
        scene.collection.objects.link(obj)
        obj.location = center + Vector(direction) * span
        aim(obj, center)
    views = {}
    for name, direction in (("lateral-stanga", (-1, 0, 0)),
                            ("oblic-fata", (-1.6, 1, .34)), ("oblic-spate", (-1.6, -1, .34))):
        camera = bpy.data.cameras.new(name)
        camera.type = "ORTHO"
        camera.ortho_scale = span * 1.28
        obj = bpy.data.objects.new(name, camera)
        scene.collection.objects.link(obj)
        obj.location = center + Vector(direction).normalized() * (span * 3)
        aim(obj, center)
        views[name] = obj
    scene.camera = views["lateral-stanga"]
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 24
    scene.cycles.use_denoising = True
    scene.render.resolution_x = 1440
    scene.render.resolution_y = 900
    scene.render.resolution_percentage = 100
    return scene, views, tuple(rig.objects)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("geometry", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--render", action="store_true")
    parser.add_argument("--glb", type=Path, help="Export the neutral geometry with slot identifiers")
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:])
    if args.output.suffix.lower() != ".blend" or args.output.exists():
        parser.error("Choose a new .blend output path")
    if args.glb and (args.glb.suffix.lower() != ".glb" or args.glb.exists()):
        parser.error("Choose a new .glb output path")
    scene, views, geometry_objects = make_scene(json.loads(args.geometry.read_text(encoding="utf-8")))
    bpy.ops.wm.save_as_mainfile(filepath=str(args.output.resolve()))
    if args.glb:
        bpy.ops.object.select_all(action="DESELECT")
        for obj in geometry_objects:
            obj.select_set(True)
        bpy.ops.export_scene.gltf(filepath=str(args.glb.resolve()), export_format="GLB",
                                  use_selection=True, export_animations=False, export_extras=True)
    if args.render:
        for name, camera in views.items():
            scene.camera = camera
            scene.render.filepath = str(args.output.resolve().with_suffix(f".{name}.png"))
            bpy.ops.render.render(write_still=True)


if __name__ == "__main__":
    main()
