"""Split the fused Fiat shell into real hinged panels, in Blender's CAD frame."""

import sys
from pathlib import Path

import bpy
from mathutils import Vector


# Coordinates in metres, side projection (+Y forward, +Z up). Fit against
# the seams and front window of the Vehicle4em shell in its lateral view.
OUTLINE = (
    (-0.49, 0.34), (0.73, 0.34), (0.75, 0.61), (0.73, 0.88),
    (0.66, 1.13), (0.50, 1.30), (0.26, 1.42), (-0.03, 1.47),
    (-0.47, 1.47),
)


def partition(polygon, plane):
    inside, outside = [], []
    normal, distance = plane
    before = polygon[-1]
    d0 = normal.dot(before[0]) - distance
    for after in polygon:
        d1 = normal.dot(after[0]) - distance
        if (d0 < 0.0) != (d1 < 0.0):
            ratio = d0 / (d0 - d1)
            hit = (before[0].lerp(after[0], ratio), before[1].lerp(after[1], ratio).normalized())
            inside.append(hit)
            outside.append(hit)
        (inside if d1 >= 0.0 else outside).append(after)
        before, d0 = after, d1
    return inside, outside


def shell_faces(mesh_obj):
    mesh = mesh_obj.data
    mesh.calc_loop_triangles()
    normal_frame = mesh_obj.matrix_world.to_3x3().inverted().transposed()
    for triangle in mesh.loop_triangles:
        yield [(mesh_obj.matrix_world @ mesh.vertices[mesh.loops[i].vertex_index].co,
                (normal_frame @ mesh.corner_normals[i].vector).normalized()) for i in triangle.loops]


def separate(faces, side):
    door, rest = [], []
    planes = [(Vector((side, 0, 0)), 0.535)]
    for i, (y, z) in enumerate(OUTLINE):
        y1, z1 = OUTLINE[(i + 1) % len(OUTLINE)]
        normal = Vector((0, z - z1, y1 - y))
        planes.append((normal, normal.dot(Vector((0, y, z)))))
    for face in faces:
        for plane in planes:
            face, outside = partition(face, plane)
            if len(outside) >= 3:
                rest.append(outside)
            if len(face) < 3:
                break
        if len(face) >= 3:
            door.append(face)
    if not door:
        raise ValueError(f"No Fiat door faces found on side {side}")
    return rest, door


def replace_panel(parent, name, faces, clay, solid=False):
    positions, polygons, normals, indices = [], [], [], {}
    for face in faces:
        poly = []
        loop_normals = []
        for pos, norm in face:
            key = tuple(round(v, 6) for v in pos)
            if key not in indices:
                indices[key] = len(positions)
                positions.append(pos)
            idx = indices[key]
            if idx not in poly:
                poly.append(idx)
                loop_normals.append(norm)
        if len(poly) >= 3:
            polygons.append(poly)
            normals.extend(loop_normals)
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(positions, [], polygons)
    mesh.materials.append(clay)
    for polygon in mesh.polygons:
        polygon.use_smooth = True
    mesh.normals_split_custom_set(normals)
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    obj.parent = parent
    if solid:
        lining = bpy.data.materials.new(name + "_inside")
        lining.diffuse_color = (0.065, 0.065, 0.064, 1.0)
        mesh.materials.append(lining)
        thickness = obj.modifiers.new("Panel and inner trim", "SOLIDIFY")
        thickness.thickness = 0.027
        thickness.offset = -1.0
        thickness.material_offset = 1
        thickness.material_offset_rim = 1


def main(source, output):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(source))
    bpy.context.view_layer.update()
    anchor = bpy.data.objects["BodyCore"]
    old_shell = next(child for child in anchor.children if child.type == "MESH")
    clay = old_shell.data.materials[0]
    remainder, left = separate(shell_faces(old_shell), -1)
    remainder, right = separate(remainder, 1)
    bpy.data.objects.remove(old_shell, do_unlink=True)
    replace_panel(anchor, "BodyShell", remainder, clay)
    replace_panel(anchor.parent, "DoorPanel_L", left, clay, True)
    replace_panel(anchor.parent, "DoorPanel_R", right, clay, True)
    bpy.ops.export_scene.gltf(filepath=str(output), export_format="GLB",
                              export_animations=False, export_apply=True, export_extras=True)
    print("Fiat shell and two doors exported", len(remainder), len(left), len(right))


if __name__ == "__main__":
    main(*(Path(arg).resolve() for arg in sys.argv[sys.argv.index("--") + 1:]))
