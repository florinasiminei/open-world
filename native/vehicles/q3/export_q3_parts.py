"""Export and check the replaceable assemblies from the open Q3 Blender file."""

import json
import struct
import sys
from pathlib import Path

import bpy
from mathutils import Vector


EXPORTABLE = {"MESH", "CURVE"}


def bounds(objects):
    depsgraph = bpy.context.evaluated_depsgraph_get()
    geometry = [obj.evaluated_get(depsgraph) for obj in objects if obj.type in EXPORTABLE]
    points = []
    for obj in geometry:
        evaluated_mesh = obj.to_mesh()
        try:
            points.extend(obj.matrix_world @ vertex.co for vertex in evaluated_mesh.vertices)
        finally:
            obj.to_mesh_clear()
    return [round(max(v[axis] for v in points) - min(v[axis] for v in points), 5)
            for axis in range(3)]


def glb_mesh_count(path):
    with path.open("rb") as file:
        magic, version, _, size, chunk_type = struct.unpack("<4sIII4s", file.read(20))
        if (magic, version, chunk_type) != (b"glTF", 2, b"JSON"):
            raise RuntimeError(f"Invalid GLB: {path}")
        return sum("mesh" in node for node in json.loads(file.read(size))["nodes"])


def check_hinge(hinge, attached, stationary, axis):
    bpy.context.view_layer.update()
    initial = attached.matrix_world.copy()
    fixed = stationary.matrix_world.copy()
    hinge.rotation_euler[axis] += 0.30
    bpy.context.view_layer.update()
    travel = (attached.matrix_world @ Vector(attached.bound_box[0]) -
              initial @ Vector(attached.bound_box[0])).length
    drift = (stationary.matrix_world.translation - fixed.translation).length
    hinge.rotation_euler[axis] -= 0.30
    bpy.context.view_layer.update()
    if travel < 0.01 or drift > 0.00001:
        raise RuntimeError(f"Incorrect hinge hierarchy: {hinge.name}")
    return round(travel, 5)


def render_exploded(path, objects):
    # This process never saves the scene, so the editable assembly stays closed.
    for sign, suffix, side in [(-1, "L", "left"), (1, "R", "right")]:
        for area in ("Front", "Rear"):
            objects[f"Door{area}_{suffix}"].location.x += sign * .57
            objects[f"WindowDoor{area}_{suffix}"].location.z += .22
        objects[f"WindowQuarter_{suffix}"].location.z += .21
        objects[f"TailLamp_{suffix}"].location.x += sign * .28
        for axle in ("front", "rear"):
            objects[f"wheel_{axle}_{side}"].location.x += sign * .96
    objects["Tailgate"].location += Vector((0, -.64, .31))
    objects["WindowTailgate"].location.z += .28
    for name in ("Rear painted bumper", "Satin rear diffuser insert",
                 "Bumper and diffuser joint", "Rear lower bumper"):
        objects[name].location.y -= .44

    scene = bpy.context.scene
    camera = scene.camera
    camera.location = (7.2, -8.7, 4.7)
    camera.rotation_euler = (Vector((0, -.28, .92)) - camera.location).to_track_quat("-Z", "Y").to_euler()
    camera.data.lens = 51
    scene.render.filepath = str(path)
    bpy.ops.render.render(write_still=True)


def main(output):
    output.mkdir(parents=True, exist_ok=True)
    objects = bpy.data.objects
    parts = {}
    hinge_travel = {}
    wheel_centers = {}
    for suffix, side in [("L", "left"), ("R", "right")]:
        for area in ("Front", "Rear"):
            door = objects[f"Door{area}_{suffix}"]
            glass_name = f"WindowDoor{area}_{suffix}"
            glass = objects[glass_name]
            skin = objects[f"{door.name}_skin"]
            if glass.parent != door or skin.parent != door:
                raise RuntimeError(f"Incorrect door assembly: {door.name}")
            parts[f"door-{area.lower()}-{side}"] = [door, *door.children_recursive]
            parts[f"glass-door-{area.lower()}-{side}"] = [glass]
            hinge_travel[door.name] = check_hinge(
                door, glass, objects[f"WindowQuarter_{suffix}"], 2)
        parts[f"glass-quarter-{side}"] = [objects[f"WindowQuarter_{suffix}"]]
        for area in ("Inner", "Outer"):
            lens = objects[f"TailLamp{area}_{suffix}"]
            signature = objects[f"TailLamp{area}LED_{suffix}"]
            expected_parent = "Tailgate" if area == "Inner" else f"TailLamp_{suffix}"
            if lens.parent != objects[expected_parent] or signature.parent != lens.parent:
                raise RuntimeError(f"Incorrect stop lamp mount: {lens.name}")
            parts[f"tail-lamp-{area.lower()}-{side}"] = [lens, signature]
        for axle in ("front", "rear"):
            wheel = objects[f"wheel_{axle}_{side}"]
            tire = next(obj for obj in wheel.children if obj.name.startswith("215/65 R17 tire"))
            wheel_centers[axle, side] = wheel.matrix_world.translation.copy()
            measured = bounds([tire])
            if any(abs(a - b) > .00001 for a, b in zip(measured, [.215, .712, .712])):
                raise RuntimeError(f"Incorrect tire size: {wheel.name}: {measured}")
            parts[f"wheel-{axle}-{side}"] = [wheel, *wheel.children_recursive]

    wheelbase = wheel_centers["front", "left"].y - wheel_centers["rear", "left"].y
    front_track = wheel_centers["front", "right"].x - wheel_centers["front", "left"].x
    rear_track = wheel_centers["rear", "right"].x - wheel_centers["rear", "left"].x
    if any(abs(a - b) > .00001 for a, b in zip(
            [wheelbase, front_track, rear_track], [2.678, 1.584, 1.576])):
        raise RuntimeError("Incorrect wheelbase or track")

    tailgate = objects["Tailgate"]
    inner = objects["TailLampInner_L"]
    outer = objects["TailLampOuter_L"]
    hinge_travel[tailgate.name] = check_hinge(tailgate, inner, outer, 0)
    parts.update({
        "windshield": [objects["Windshield"]],
        "rear-glass": [objects["WindowTailgate"]],
        "liftgate": [tailgate, *tailgate.children_recursive],
        "liftgate-skin": [objects["Tailgate_skin"]],
        "rear-bumper": [objects[name] for name in (
            "Rear painted bumper", "Satin rear diffuser insert",
            "Bumper and diffuser joint", "Rear lower bumper")],
        "rear-spoiler": [objects["Rear roof spoiler"]],
        "rear-wiper": [objects["Tailgate wiper"]],
    })

    models = {}
    for name, assembly in sorted(parts.items()):
        bpy.ops.object.select_all(action="DESELECT")
        for obj in assembly:
            obj.select_set(True)
        path = output / f"{name}.glb"
        bpy.ops.export_scene.gltf(filepath=str(path), export_format="GLB",
                                  use_selection=True)
        count = glb_mesh_count(path)
        if count != sum(obj.type in EXPORTABLE for obj in assembly):
            raise RuntimeError(f"Incorrect GLB mesh selection: {name}")
        models[name] = {"mesh_nodes": count, "size_m": bounds(assembly),
                        "objects": [obj.name for obj in assembly]}

    report = {
        "axes": "width X, length Y, height Z in the Blender source",
        "wheelbase_m": round(wheelbase, 3),
        "front_track_m": round(front_track, 3),
        "rear_track_m": round(rear_track, 3),
        "tire_width_m": .215,
        "tire_outside_diameter_m": .712,
        "test_hinge_corner_travel_m": hinge_travel,
        "parts": models,
    }
    (output / "parts.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(f"Verified and exported {len(models)} Q3 parts to {output}")
    if "--preview" in sys.argv[sys.argv.index("--") + 2:]:
        render_exploded(output.parent / "Q3-exploded.png", objects)


if __name__ == "__main__":
    main(Path(sys.argv[sys.argv.index("--") + 1]).resolve())
