"""Export the licensed adult pelvis meshes used by the anatomical fitting view."""

import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
from face_morphs import smooth


ORIGINS = ("african", "asian", "caucasian")


def read_obj(path, body_only=False):
    vertices = []
    faces = []
    group = ""
    for line in path.read_text(encoding="utf-8-sig").splitlines():
        if line.startswith("v "):
            vertices.append(Vector(tuple(map(float, line.split()[1:4]))))
        elif line.startswith("g "):
            group = line.split()[1]
        elif line.startswith("f ") and (not body_only or group == "body"):
            faces.append(tuple(int(index.split("/")[0]) - 1 for index in line.split()[1:]))
    return vertices, faces


def read_target(path, count):
    result = [Vector() for _ in range(count)]
    for row in path.read_text(encoding="utf-8-sig").splitlines():
        row = row.strip()
        if row and row[0].isdigit():
            index, x, y, z = row.split()
            result[int(index)] = Vector((float(x), float(y), float(z)))
    return result


def read_mapping(path, count):
    rows = path.read_text(encoding="utf-8-sig").splitlines()
    start = next(index for index, row in enumerate(rows) if row.startswith("verts ")) + 1
    mapping = []
    for row in rows[start:start + count]:
        fields = row.split()
        if len(fields) == 1:
            mapping.append(((int(fields[0]),), (1.0,), Vector()))
        else:
            mapping.append((tuple(map(int, fields[:3])), tuple(map(float, fields[3:6])),
                            Vector(tuple(map(float, fields[6:9])))))
    return mapping


def mapped(mapping, source, add_offsets=True):
    return [sum((source[index] * weight for index, weight in zip(indices, weights)), Vector())
            + (offset if add_offsets else Vector()) for indices, weights, offset in mapping]


def restraint(p):
    # Keep the clinical view on the pelvic region, away from mesh boundaries.
    return -2.35 < p.y < 2.45


def make_surface(name, src, faces, morphs, origin):
    selected = [face for face in faces if all(restraint(src[index]) for index in face)]
    used = sorted({index for face in selected for index in face})
    remap = {source: index for index, source in enumerate(used)}
    if not used:
        raise ValueError(f"No pelvic geometry for {name}")

    def convert(point):
        x, y, z = (point - origin) / 10.0
        # Blender Z up, front towards -Y. Godot sees the front at +Z.
        return (x, -z, y)

    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata([convert(src[index]) for index in used], [],
                     [tuple(remap[index] for index in face) for face in selected])
    mesh.update()
    uv = mesh.uv_layers.new(name="SkinUV")
    for loop in mesh.loops:
        x, y, z = src[used[loop.vertex_index]]
        uv.data[loop.index].uv = (0.5 + math.atan2(x, z) / math.tau, (y + 2.35) / 4.8)
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    for face in mesh.polygons:
        face.use_smooth = True
    obj.shape_key_add(name="Basis")
    for field, deltas in morphs.items():
        shape = obj.shape_key_add(name=field)
        shape.slider_min = -1.0
        for item, index in zip(shape.data, used):
            item.co = convert(src[index] + deltas[index])

    modifier = obj.modifiers.new(name="Smooth anatomy", type="SUBSURF")
    modifier.levels = 1
    modifier.render_levels = 1
    bake_subdivision(obj)
    return obj


def bake_subdivision(obj):
    source = obj.data
    keys = list(source.shape_keys.key_blocks)[1:]
    graph = bpy.context.evaluated_depsgraph_get()
    evaluated = bpy.data.meshes.new_from_object(obj.evaluated_get(graph))
    target = bpy.data.objects.new("Refined anatomy targets", evaluated)
    target.shape_key_add(name="Basis")
    for key in keys:
        key.value = 1.0
        bpy.context.view_layer.update()
        bake = bpy.data.meshes.new_from_object(obj.evaluated_get(graph))
        result = target.shape_key_add(name=key.name)
        result.slider_min = key.slider_min
        for destination, vertex in zip(result.data, bake.vertices, strict=True):
            destination.co = vertex.co
        key.value = 0.0
        bpy.data.meshes.remove(bake)
    obj.modifiers.clear()
    obj.data = evaluated
    bpy.data.objects.remove(target, do_unlink=True)


def attachment_targets(vertices):
    lengths, widths = [], []
    for x, y, z in vertices:
        exposure = smooth(0.74, 1.22, z) * (1.0 - smooth(0.34, 0.62, abs(x)))
        lengths.append(Vector((0, (y - 0.51) * 0.42, (z - 0.78) * 0.31)) * exposure)
        widths.append(Vector((x * 0.37, 0, (z - 1.02) * 0.125)) * exposure)
    return {"anatomy_width": widths, "anatomy_length": lengths}


def export(source, output, body):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    base, faces = read_obj(source / "base.obj", body_only=True)
    count = len(base)
    body_type = [read_target(source / f"{population}-{body}.target", count) for population in ORIGINS]
    neutral = [p + sum((target[i] for target in body_type), Vector()) / len(body_type)
               for i, p in enumerate(base)]
    heavier = read_target(source / f"{body}-heavy.target", count)
    leaner = read_target(source / f"{body}-lean.target", count)
    physique = {"body_fat_up": heavier, "body_fat_down": leaner}
    for channel, strength in (("muscle_up", "max"), ("muscle_down", "min")):
        physique[channel] = read_target(source / f"universal-{body}-young-{strength}muscle-averageweight.target", count)
    origin = Vector((0, 0.32, 0))
    if body == "female":
        vertices, shape_faces = read_obj(source / "female.obj")
        proxy = read_mapping(source / "female.proxy", len(vertices))
        make_surface("Pelvis", mapped(proxy, neutral), shape_faces, {
            **{key: mapped(proxy, delta, add_offsets=False) for key, delta in physique.items()},
            "anatomy_width": [-0.75 * delta for delta in mapped(
                proxy, read_target(source / "female_width.target", count), add_offsets=False)],
            "anatomy_length": [-0.75 * delta for delta in mapped(
                proxy, read_target(source / "female_length.target", count), add_offsets=False)],
        }, origin)
    else:
        make_surface("Pelvis", neutral, faces, physique, origin)
        attachment, attachment_faces = read_obj(source / "man_attachment.obj")
        proxy = read_mapping(source / "man_attachment.mhclo", len(attachment))
        neutral_attachment = mapped(proxy, neutral)
        make_surface("Anatomy", neutral_attachment, attachment_faces, {
            **{key: mapped(proxy, delta, add_offsets=False) for key, delta in physique.items()},
            **attachment_targets(neutral_attachment),
        }, origin)
    bpy.ops.export_scene.gltf(filepath=str(output), export_format="GLB")


if __name__ == "__main__":
    source_path, output_path, sex = sys.argv[sys.argv.index("--") + 1:]
    export(Path(source_path).resolve(), Path(output_path).resolve(), sex)
