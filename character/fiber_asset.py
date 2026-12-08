"""Build skinned scalp and forearm fibers for the Traveler GLB."""

import bisect
import math
import random

import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree


STYLES = {
    "Crop": (2500, 0.023, 0.006, -0.22, 0.14),
    "Sweep": (3100, 0.052, 0.012, 0.82, 0.17),
    "Waves": (3600, 0.082, 0.018, 0.31, 0.89),
}


def _bvh(obj, rest_deform=None):
    points = [obj.matrix_world @ vertex.co for vertex in obj.data.vertices]
    if rest_deform is not None:
        points = [rest_deform(point) for point in points]
    return BVHTree.FromPolygons(
        points,
        [tuple(face.vertices) for face in obj.data.polygons],
    )


class Fibers:
    def __init__(self):
        self.positions = []
        self.faces = []
        self.uv = []
        self.colors = []
        self.weights = []

    def strip(self, points, width, body_normal, seed, weights):
        # Two crossed ribbons keep the original silhouette as the camera orbits.
        # UV.v follows the fiber so Godot can recover the fiber axis from its binormal.
        side_count = 2
        start = len(self.positions)
        total = len(points) - 1
        for i, point in enumerate(points):
            t = i / total
            tangent = (points[min(i + 1, total)] - points[max(i - 1, 0)]).normalized()
            side = tangent.cross(body_normal).normalized()
            if side.length_squared < 0.25:
                side = tangent.cross(Vector((1, 0, 0))).normalized()
            if side.length_squared < 0.25:
                side = tangent.cross(Vector((0, 1, 0))).normalized()
            axes = (side, tangent.cross(side).normalized())
            half_width = width * (0.12 + 0.88 * (1.0 - t) ** 0.73)
            for axis in axes:
                for u in (0, 1):
                    self.positions.append(point + axis * half_width * (2 * u - 1))
                    self.uv.append((u, t))
                    self.colors.append((seed, t, 0.0, 1.0))
                    self.weights.append(weights)
            if i:
                for cross in range(side_count):
                    a = start + (i - 1) * 4 + cross * 2
                    self.faces.append((a, a + 1, a + 5, a + 4))

    def make_object(self, name, arm, material):
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata(self.positions, [], self.faces)
        mesh.update()
        for face in mesh.polygons:
            face.use_smooth = True
        uv = mesh.uv_layers.new(name="FiberUV")
        for loop in mesh.loops:
            uv.data[loop.index].uv = self.uv[loop.vertex_index]
        colors = mesh.color_attributes.new(name="Fiber", type="FLOAT_COLOR", domain="POINT")
        for i, rgba in enumerate(self.colors):
            colors.data[i].color = rgba
        mesh.color_attributes.active_color = colors
        obj = bpy.data.objects.new(name, mesh)
        bpy.context.collection.objects.link(obj)
        mesh.materials.append(material)
        obj.parent = arm
        obj.matrix_parent_inverse = arm.matrix_world.inverted()
        modifier = obj.modifiers.new("Skin", "ARMATURE")
        modifier.object = arm
        groups = {}
        for index, weights in enumerate(self.weights):
            for bone, amount in weights.items():
                if bone not in groups:
                    groups[bone] = obj.vertex_groups.new(name=bone)
                groups[bone].add([index], amount, "REPLACE")
        return obj


def _scalp_limit(phi):
    front = math.cos(phi)
    temple = 0.12 * math.exp(-((abs(phi) - 0.65) / 0.30) ** 2)
    return 1.12 + 0.44 * (1.0 - front) + temple


def _scalp_direction(phi, theta):
    return Vector((math.sin(phi) * math.sin(theta), -math.cos(phi) * math.sin(theta), math.cos(theta)))


def _scalp_cap(name, arm, material, scalp, center, lift, head_weights):
    # A thin base gives shadow and keeps the silhouette intact when fibers fade out.
    strand_mesh = Fibers()
    around = 56
    for row in range(17):
        level = max(0.001, row / 16.0)
        for column in range(around):
            phi = math.tau * column / around - math.pi
            direction = _scalp_direction(phi, _scalp_limit(phi) * level)
            hit, _normal, _, _ = scalp.ray_cast(center, direction, 0.27)
            position = (hit if hit is not None else center + direction * 0.095) + direction * (lift * (1.0 - 0.7 * level**6))
            strand_mesh.positions.append(position)
            strand_mesh.uv.append((column / around, level))
            strand_mesh.colors.append((0.42, 0.3, 1.0, 1.0))
            strand_mesh.weights.append(head_weights)
            if row:
                next_column = (column + 1) % around
                a = (row - 1) * around
                b = row * around
                strand_mesh.faces.append((a + column, b + column, b + next_column, a + next_column))
    for column in range(1, around - 1):
        strand_mesh.faces.append((0, column, column + 1))
    return strand_mesh.make_object(name, arm, material)


def add_scalp_fibers(arm, head, material, rest_deform=None):
    scalp = _bvh(head, rest_deform)
    head_bone = arm.data.bones.get("Head") or arm.data.bones["mixamorig:Head"]
    center = arm.matrix_world @ head_bone.head_local + Vector((0, -0.012, 0.099))
    head_weights = {head_bone.name: 1.0}
    for style, (count, length, lift, side_sweep, wave) in STYLES.items():
        rng = random.Random(211)
        fibers = Fibers()
        for _ in range(count):
            phi = rng.uniform(-math.pi, math.pi)
            limit = _scalp_limit(phi) + rng.uniform(-0.035, 0.025)
            theta = math.acos(rng.uniform(math.cos(limit), 1.0))
            radial = _scalp_direction(phi, theta)
            hit, _normal, _, _ = scalp.ray_cast(center, radial, 0.26)
            if hit is None:
                continue
            # Flow varies across the hairline, the crown and the sides of the head.
            side = math.sin(phi)
            sweep = side_sweep + 0.55 * math.tanh((hit.x + 0.035) * 25)
            guide = Vector((sweep, 0.72, -0.18 - 0.68 * max(0.0, theta - 0.7)))
            guide += Vector((side * 0.28, 0, rng.uniform(-0.22, 0.22)))
            guide = (guide - radial * guide.dot(radial)).normalized()
            cross = radial.cross(guide).normalized()
            length_m = length * rng.uniform(0.64, 1.23) * (1.0 - 0.37 * max(0.0, theta - 1.10))
            arch = lift * rng.uniform(0.68, 1.37)
            radius = (hit - center).length
            root = hit + radial * 0.002
            phase = hit.x * 26 + hit.z * 20 + rng.uniform(-0.8, 0.8)
            points = []
            for i in range(7):
                t = i / 6
                arc = length_m * t
                curl = wave * 0.013 * t * math.sin(t * 7.2 + phase)
                raise_m = arch * math.sin(t * math.pi * 0.79) + lift * t * 0.34
                points.append(root + guide * arc + cross * curl + radial * (raise_m - arc**2 / (2.5 * radius)))
            fibers.strip(points, rng.uniform(0.00034, 0.00058), radial, rng.random(), head_weights)
        yield fibers.make_object(f"Fiber_{style}", arm, material)
        yield _scalp_cap(f"Cap_{style}", arm, material, scalp, center, lift * 0.27, head_weights)


def add_arm_fibers(arm, skin, sleeves, material, outfit):
    rng = random.Random(391)
    cloth = _bvh(sleeves) if sleeves is not None else None
    fit_names = ("body_fat_up", "body_fat_down", "muscle_up", "muscle_down", "shoulder_width", "torso_width")
    keys = skin.data.shape_keys
    fit = {name: [] for name in fit_names if keys and name in keys.key_blocks}
    mesh = skin.data
    mesh.calc_loop_triangles()
    normal_matrix = skin.matrix_world.to_3x3()
    bones = {bone.name for bone in arm.data.bones}
    triangles = []
    cumulative = []
    total = 0.0
    for face in mesh.loop_triangles:
        vertices = [mesh.vertices[index] for index in face.vertices]
        points = [skin.matrix_world @ vertex.co for vertex in vertices]
        x = abs(sum(p.x for p in points) / 3)
        if x < (0.20 if "Head" in bones else 0.30) or x > 0.642:
            continue
        total += (points[1] - points[0]).cross(points[2] - points[0]).length
        triangles.append((vertices, points))
        cumulative.append(total)
    fibers = Fibers()
    for _ in range(3000):
        if not cumulative:
            break
        vertices, points = triangles[bisect.bisect_left(cumulative, rng.random() * total)]
        u, v = rng.random(), rng.random()
        if u + v > 1:
            u, v = 1 - u, 1 - v
        proportions = (1 - u - v, u, v)
        root = sum((point * weight for point, weight in zip(points, proportions)), Vector())
        normal = normal_matrix @ sum((vert.normal * w for vert, w in zip(vertices, proportions)), Vector())
        normal.normalize()
        # Skip skin under a garment, even for narrow sleeve borders.
        if cloth and cloth.ray_cast(root - normal * 0.002, normal, 0.037)[0] is not None:
            continue
        skin_weights = {}
        for vert, w in zip(vertices, proportions):
            for parent in vert.groups:
                name = skin.vertex_groups[parent.group].name
                if name in bones:
                    skin_weights[name] = skin_weights.get(name, 0.0) + w * parent.weight
        largest = sorted(skin_weights, key=skin_weights.get, reverse=True)[:4]
        total_weight = sum(skin_weights[name] for name in largest)
        if total_weight < 0.01 or not any("Hand" in name or "ForeArm" in name for name in largest):
            continue
        if any("Hand" in name and not name.endswith("Hand") for name in largest[:1]):
            continue
        weights = {name: skin_weights[name] / total_weight for name in largest}
        drift = Vector((math.copysign(0.63, root.x), -0.22, -0.73))
        drift = (drift - normal * drift.dot(normal)).normalized()
        length = rng.uniform(0.0024, 0.009)
        path = [root + normal * (0.00045 + length * 0.40 * math.sin(t * 2.2)) + drift * length * t
                for t in (0.0, 0.33, 0.67, 1.0)]
        start = len(fibers.positions)
        fibers.strip(path, rng.uniform(0.000075, 0.00015), normal, rng.random(), weights)
        for name, shifts in fit.items():
            key = keys.key_blocks[name]
            delta = sum(((key.data[v.index].co - v.co) * w for v, w in zip(vertices, proportions)), Vector())
            shifts.extend([normal_matrix @ delta] * (len(fibers.positions) - start))
    if fibers.positions:
        obj = fibers.make_object(f"Fiber_Body_{outfit}", arm, material)
        if fit:
            obj.shape_key_add(name="Basis")
            for name, shifts in fit.items():
                key = obj.shape_key_add(name=name)
                key.slider_min = -1.0
                for point, shift in zip(key.data, shifts, strict=True):
                    point.co += shift
        return obj
    return None
