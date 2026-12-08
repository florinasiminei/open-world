"""Fit two CT2Hair reference grooms to the Traveler scalps for local review."""

import math
import random
import struct
import sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
from fiber_asset import Fibers, _bvh, _scalp_limit
from prepare_player_asset import lower_feminine_bun


def scan_density(bins):
    """Convert measured roots to a smoothed optical coverage in scalp UVs."""
    for _ in range(5):
        bins = (2 * bins + np.roll(bins, 1, 1) + np.roll(bins, -1, 1)) * .25
        axial = np.pad(bins, ((1, 1), (0, 0)), mode="edge")
        bins = (2 * bins + axial[:-2] + axial[2:]) * .25
    latitude = np.linspace(.035, 1., len(bins))
    bins /= np.maximum(.25, np.sin(latitude * 1.5))[:, None]
    opacity = np.clip(bins / max(0.1, np.percentile(bins, 82)), 0, 1) ** .68
    img = bpy.data.images.new("CT root coverage", opacity.shape[1], opacity.shape[0])
    img.alpha_mode = "NONE"
    pixels = np.repeat(opacity[:, :, None], 4, axis=2)
    pixels[:, :, 3] = 1
    img.pixels.foreach_set(pixels.astype("float32").ravel())
    img.pack()
    mat = bpy.data.materials.new("CT root coverage")
    mat.use_nodes = True
    node = mat.node_tree.nodes.new("ShaderNodeTexImage")
    node.image = img
    mat.node_tree.links.new(node.outputs["Color"], mat.node_tree.nodes.get("Principled BSDF").inputs["Base Color"])
    return mat


def build(avatar, source, output, feminine):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(avatar))
    arm = next(obj for obj in bpy.context.scene.objects if obj.type == "ARMATURE")
    head = bpy.data.objects["Body"]
    adult_rig = "Head" in arm.data.bones
    scalp = _bvh(head, lower_feminine_bun if feminine and not adult_rig else None)
    available_garments = [bpy.data.objects.get("Top_" + outfit) for outfit in ("shirt", "tee")]
    garments = [_bvh(garment) for garment in available_garments if garment]
    head_bone = arm.data.bones["Head" if adult_rig else "mixamorig:Head"]
    center = arm.matrix_world @ head_bone.head_local + Vector((0, -0.012, 0.099))
    if feminine:  # CT2Hair Bob
        right, up, forward = Vector((0, 1, 0)), Vector((1, 0, 0)), Vector((0, 0, -1))
        origin = Vector((155, 143, -181))
    else:  # CT2Hair Pixie
        right, up, forward = Vector((0, -1, 0)), Vector((0.5, 0, 0.866)), Vector((-0.866, 0, 0.5))
        origin = Vector((-94, 126, -15))
    data = source.read_bytes()
    count = struct.unpack_from("<I", data)[0]
    stride = 28
    randomizer = random.Random(31)
    indices = set(randomizer.sample(range(count), min(count, 54000)))
    roots = np.zeros((64, 144), dtype=np.float32)
    fibers = Fibers()
    at = 4
    for i in range(count):
        size = struct.unpack_from("<I", data, at)[0]
        at += 4
        if size < 2 or at + size * stride > len(data):
            raise ValueError(f"Incomplete CT strand {i}")
        if i in indices:
            samples = [Vector(struct.unpack_from("<3f", data, at + j * stride)) for j in range(size)]
            initial = samples[0]
            radial = Vector((initial.dot(right) - origin.x, -(initial.dot(forward) - origin.z),
                             initial.dot(up) - origin.y)).normalized()
            phi = math.atan2(radial.x, -radial.y)
            theta = math.acos(max(-1.0, min(1.0, radial.z)))
            limit = _scalp_limit(phi)
            if theta <= limit + 0.11:
                root, _, _, _ = scalp.ray_cast(center, radial, 0.24)
                if root is not None:
                    if theta <= limit:
                        roots[min(63, int(64 * theta / limit)), int(144 * (phi / math.tau + .5)) % 144] += 1
                    root += radial * 0.0016
                    steps = min(9, size)
                    trajectory = []
                    strand_phase = randomizer.uniform(-math.pi, math.pi)
                    across = Vector((-radial.y, radial.x, 0.0)).normalized()
                    for j in range(steps):
                        t = j / (steps - 1)
                        delta = samples[round(j * (size - 1) / (steps - 1))] - initial
                        point = root + Vector((delta.dot(right), -delta.dot(forward), delta.dot(up))) * 0.00105
                        if feminine:
                            lift = math.sin(math.pi * (.78 * t)) * (0.011 + 0.004 * max(radial.z, 0.))
                            point += radial * lift + across * (math.sin(t * 7. + strand_phase) * t * .006)
                            point.z -= .028 * t * t * (1. - max(0., radial.z))
                        # The scan and game use different skulls. Keep each shaft just outside
                        # the fitted scalp when the donor curve intersects the avatar.
                        ray = (point - center).normalized()
                        if point.z > center.z - 0.057:
                            surface, _, _, _ = scalp.ray_cast(center, ray, 0.24)
                            if surface is not None and (point - center).length < (surface - center).length + 0.0015:
                                point = surface + ray * 0.0015
                        elif j:
                            # Longer strands retain their scanned curve while
                            # settling onto the actual neck, shoulder or collar.
                            for collider in (scalp, *garments):
                                contact, normal, _, _ = collider.find_nearest(point, .033)
                                if contact is not None:
                                    clearance = (point - contact).dot(normal)
                                    if clearance < .002:
                                        point += normal * (.002 - clearance)
                        trajectory.append(point)
                    half_width = randomizer.uniform(.000031, .000060)
                    fibers.strip(trajectory, half_width, radial, randomizer.random(), {})
        at += size * stride
    if at != len(data) or not fibers.faces:
        raise ValueError("Invalid or empty captured groom")
    mesh = bpy.data.meshes.new("Captured strands")
    mesh.from_pydata(fibers.positions, [], fibers.faces)
    mesh.update()
    uv = mesh.uv_layers.new(name="FiberUV")
    for loop in mesh.loops:
        uv.data[loop.index].uv = fibers.uv[loop.vertex_index]
    colors = mesh.color_attributes.new(name="Fiber", type="FLOAT_COLOR", domain="POINT")
    for vertex, rgba in zip(colors.data, fibers.colors, strict=True):
        vertex.color = rgba
    mesh.color_attributes.active_color = colors
    for face in mesh.polygons:
        face.use_smooth = True
    obj = bpy.data.objects.new("Captured strands", mesh)
    mesh.materials.append(scan_density(roots))
    bpy.context.collection.objects.link(obj)
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.ops.export_scene.gltf(filepath=str(output), export_format="GLB", use_selection=True,
                              export_tangents=True, export_vertex_color="ACTIVE",
                              export_all_vertex_colors=True)
    print(f"{source.stem}: exported {len(fibers.faces)} quads")


if __name__ == "__main__":
    avatar, source, output, body = sys.argv[sys.argv.index("--") + 1:]
    build(Path(avatar), Path(source), Path(output), body == "feminine")
