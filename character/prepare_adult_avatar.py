"""Build the in-game adult avatars from hm08, independently of wardrobe meshes."""
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import bpy
import numpy as np
from mathutils import Quaternion, Vector, geometry as math_geometry
from mathutils.bvhtree import BVHTree

from prepare_anatomy_preview import attachment_targets, read_target
from prepare_player_asset import add_track, refine_skin_and_clothes
from face_morphs import smooth
from fiber_asset import add_arm_fibers, add_scalp_fibers
from garment_fit import clear_waist_overlap, garment_layers, separate_shell, triangle_weights
from muscle_shapes import build_muscle_shapes
from anatomical_base import joint_correctives, regional_fat
from female_posterior import posterior_shapes


def read_mesh(path, body_only=False):
    points, uv, faces = [], [], []
    group = ""
    for row in path.read_text(encoding="utf-8-sig").splitlines():
        fields = row.split()
        if not fields:
            continue
        if fields[0] == "v":
            points.append(tuple(map(float, fields[1:4])))
        elif fields[0] == "vt":
            uv.append(tuple(map(float, fields[1:3])))
        elif fields[0] == "g":
            group = fields[1]
        elif fields[0] == "f" and (not body_only or group == "body"):
            faces.append([tuple(int(i) - 1 for i in item.split("/")[:2]) for item in fields[1:]])
    return np.array(points), uv, faces


def fit_proxy(path, body, count):
    rows = path.read_text(encoding="utf-8-sig").splitlines()
    start = next(i for i, row in enumerate(rows) if row.startswith("verts ")) + 1
    mapping = []
    for row in rows[start:]:
        fields = row.split()
        if not fields or not fields[0].isdigit():
            continue
        if len(fields) == 1:
            mapping.append(((int(fields[0]),), (1.0,), (0.0, 0.0, 0.0)))
        elif len(fields) == 9:
            mapping.append((tuple(map(int, fields[:3])), tuple(map(float, fields[3:6])),
                            tuple(map(float, fields[6:]))))
        if len(mapping) == count:
            break
    if len(mapping) != count:
        raise ValueError(f"{path} maps {len(mapping)} of {count} vertices")
    indices = np.array([list(ids) + [ids[0]] * (3 - len(ids)) for ids, _, _ in mapping])
    weights = np.array([list(w) + [0.] * (3 - len(w)) for _, w, _ in mapping])
    scale = np.ones(3)
    for row in path.read_text(encoding="utf-8-sig").splitlines():
        fields = row.split()
        if fields and fields[0] in ("x_scale", "y_scale", "z_scale"):
            axis = "xyz".index(fields[0][0])
            first, second = map(int, fields[1:3])
            scale[axis] = abs(body[first, axis] - body[second, axis]) / float(fields[3])
    return indices, weights, np.array([tuple(offset) for _, _, offset in mapping]) * scale


def interpolate(values, ids, weights):
    return np.einsum("ni,nij->nj", weights, values[ids])


def in_metres(points):
    return points[:, [0, 2, 1]] * np.array([.1, -.1, .1])


def bake_skin_relief(obj):
    """Keep mesoscopic skin relief in the triangulated silhouette and morphs."""
    shifts = np.zeros(len(obj.data.vertices) * 3, dtype=np.float32)
    for vertex in obj.data.vertices:
        x, y, z = vertex.co
        lateral = abs(x)
        front = smooth(.025, .09, -y)
        collar = (smooth(.018, .046, lateral) * (1. - smooth(.105, .172, lateral))
                  * np.exp(-((z - (1.322 + .24 * lateral)) / .021)**2) * front)
        temple = np.exp(-((lateral - .063) / .025)**2) * smooth(1.40, 1.55, z)
        fine = np.sin(x * 161. + z * 173.) * np.cos(y * 132. + z * 54.)
        shift = vertex.normal * float(.00052 * collar + (.00012 + .00015 * temple) * fine)
        at = vertex.index * 3
        shifts[at:at + 3] = shift
    coordinates = np.empty_like(shifts)
    obj.data.vertices.foreach_get("co", coordinates)
    displaced_base = coordinates + shifts
    for key in obj.data.shape_keys.key_blocks:
        key.data.foreach_get("co", coordinates)
        key.data.foreach_set("co", coordinates + shifts)
    obj.data.vertices.foreach_set("co", displaced_base)
    obj.data.update()


def material(name, texture=None, roughness=.55):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    shader = mat.node_tree.nodes.get("Principled BSDF")
    shader.inputs["Roughness"].default_value = roughness
    if texture:
        image = mat.node_tree.nodes.new("ShaderNodeTexImage")
        image.image = bpy.data.images.load(str(texture), check_existing=True)
        mat.node_tree.links.new(image.outputs["Color"], shader.inputs["Base Color"])
        if name in {"Hair", "Brow", "Lashes"}:
            mask = mat.node_tree.nodes.new("ShaderNodeMath")
            mask.operation = "GREATER_THAN"
            mask.inputs[1].default_value = .43
            mat.node_tree.links.new(image.outputs["Alpha"], mask.inputs[0])
            mat.node_tree.links.new(mask.outputs[0], shader.inputs["Alpha"])
    return mat


def surface(name, points, uv, faces, morphs, skin, rig, names, mat):
    used = sorted({v for face in faces for v, _ in face})
    remap = {v: i for i, v in enumerate(used)}
    mesh = bpy.data.meshes.new(name)
    neutral = in_metres(points[used])
    mesh.from_pydata(neutral.tolist(), [], [[remap[v] for v, _ in f] for f in faces])
    mesh.update()
    layer = mesh.uv_layers.new(name="UVMap")
    for polygon, face in zip(mesh.polygons, faces, strict=True):
        polygon.use_smooth = True
        for loop, (_, tex) in zip(polygon.loop_indices, face, strict=True):
            layer.data[loop].uv = uv[tex]
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    mesh.materials.append(mat)
    if morphs:
        obj.shape_key_add(name="Basis")
    for key, delta in morphs.items():
        local = in_metres(delta[used])
        if np.max(np.abs(local)) < 1e-6:
            continue
        shape = obj.shape_key_add(name=key)
        shape.slider_min = -1.0
        shape.data.foreach_set("co", (neutral + local).astype("float32").ravel())
    groups = [obj.vertex_groups.new(name=key) for key in names]
    for i, source in enumerate(used):
        weights = np.maximum(0, skin[source])
        strongest = np.argsort(weights)[-4:]
        total = weights[strongest].sum()
        if total < 1e-6:
            raise ValueError(f"{name} has an unweighted vertex {source}")
        for joint in strongest:
            if weights[joint] > 1e-6:
                groups[joint].add([i], float(weights[joint] / total), "REPLACE")
    obj.parent = rig
    mod = obj.modifiers.new("Human skeleton", "ARMATURE")
    mod.object = rig
    return obj


def create_rig(src, body):
    spec = json.loads((src / "talkinghead.mpfbskel").read_text())["bones"]
    cubes = {}
    group = ""
    for row in (src / "base.obj").read_text(encoding="utf-8-sig").splitlines():
        if row.startswith("g "):
            group = row.split()[1]
        elif group.startswith("joint-") and row.startswith("f "):
            cubes.setdefault(group, set()).update(int(i.split("/")[0]) - 1 for i in row.split()[1:])
    arm = bpy.data.armatures.new("HumanSkeleton")
    rig = bpy.data.objects.new("HumanRig", arm)
    bpy.context.collection.objects.link(rig)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode="EDIT")
    for name, setup in spec.items():
        bone = arm.edit_bones.new(name)
        for end in ("head", "tail"):
            anchor = setup[end]
            ids = anchor.get("vertex_indices") or [anchor.get("vertex_index")]
            if anchor.get("cube_name") in cubes:
                ids = sorted(cubes[anchor["cube_name"]])
            if None in ids:
                position = Vector(anchor["default_position"])
                position.z -= body[:, 1].min() * .1
            else:
                position = Vector(in_metres(body[ids]).mean(axis=0)) + Vector(anchor.get("offset", (0, 0, 0)))
            setattr(bone, end, position)
        if (bone.tail - bone.head).length < .001:
            bone.tail = bone.head + Vector((0, 0, .02))
        bone.align_roll(Vector(setup.get("roll_reference_z", (0, 0, 1))))
    for name, setup in spec.items():
        if setup["parent"]:
            arm.edit_bones[name].parent = arm.edit_bones[setup["parent"]]
    bpy.ops.object.mode_set(mode="OBJECT")
    rig.animation_data_create()
    return rig


def retarget(rig, donor):
    scene = bpy.context.scene
    scene.render.fps = 30
    bones = list(rig.pose.bones)
    sources = {b.name.removeprefix("mixamorig:"): b for b in donor.pose.bones}
    axes = donor.matrix_world.to_quaternion()
    for track in donor.animation_data.nla_tracks:
        track.mute = True
    tracks = list(donor.animation_data.nla_tracks)
    for track in tracks:
        action = bpy.data.actions.new(track.name)
        rig.animation_data.action = action
        strip = track.strips[0]
        donor.animation_data.action = strip.action
        start, end = map(round, strip.action.frame_range)
        for frame in range(start, end + 1):
            scene.frame_set(frame)
            rotations = {}
            for bone in bones:
                parent = bone.parent
                parent_rest = parent.bone.matrix_local.to_quaternion() if parent else Quaternion()
                parent_pose = rotations[parent.name] if parent else parent_rest
                relative = parent_rest.inverted() @ bone.bone.matrix_local.to_quaternion()
                src = sources.get(bone.name)
                world = parent_pose @ relative
                if src:
                    world = axes @ src.matrix.to_quaternion() @ src.bone.matrix_local.to_quaternion().inverted() @ axes.inverted() @ bone.bone.matrix_local.to_quaternion()
                rotations[bone.name] = world
                bone.rotation_mode = "QUATERNION"
                bone.rotation_quaternion = relative.inverted() @ parent_pose.inverted() @ world
                bone.keyframe_insert("rotation_quaternion", frame=frame-start)
                if bone.name == "Hips" and src:
                    offset = axes @ (src.matrix.translation - src.bone.matrix_local.translation)
                    bone.location = bone.bone.matrix_local.to_quaternion().inverted() @ Vector((0, 0, offset.z))
                    bone.keyframe_insert("location", frame=frame-start)
        add_track(rig, action)
    for track in rig.animation_data.nla_tracks:
        track.mute = False


def build(src, donor_path, output, sex, fbx_output=None):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(donor_path))
    donor = next(o for o in bpy.context.scene.objects if o.type == "ARMATURE")
    imported = list(bpy.context.scene.objects)
    for obj in imported:
        obj.name = "Donor_" + obj.name
        if obj.data and obj != donor:
            obj.data.name = "Donor_" + obj.data.name
    for action in bpy.data.actions:
        action.name = "Donor_" + action.name
    base, uv, faces = read_mesh(src / "base.obj", True)
    count = len(base)
    def target(path):
        return np.array([tuple(v) for v in read_target(path, count)])
    body = base + np.mean([target(src / f"{origin}-{sex}.target") for origin in ("african", "asian", "caucasian")], axis=0)
    floor_y = body[:, 1].min()
    body[:, 1] -= floor_y
    rig = create_rig(src, body)
    posterior = {}
    if sex == "female":
        neutral, shapes = posterior_shapes(in_metres(body), rig.data.bones)
        body += neutral[:, [0, 2, 1]] * [10., 10., -10.]
        posterior = {name: delta[:, [0, 2, 1]] * [10., 10., -10.] for name, delta in shapes.items()}
    weights = json.loads((src / "talkinghead.mhw").read_text())["weights"]
    names = [name for name in weights if name in rig.data.bones]
    skin = np.zeros((count, len(names)))
    for column, name in enumerate(names):
        for index, value in weights[name]:
            skin[index, column] = value
    for i in np.flatnonzero(skin.sum(axis=1) < .001):
        skin[i, names.index("Head" if body[i, 1] > 12 else "Hips")] = 1
    proportions = {"body_fat_up": target(src / f"{sex}-heavy.target"),
                   "body_fat_down": target(src / f"{sex}-lean.target")}
    fat_shapes = regional_fat(body, proportions["body_fat_up"], proportions["body_fat_down"])
    proportions.update(fat_shapes)
    for channel, strength in (("muscle_up", "max"), ("muscle_down", "min")):
        proportions[channel] = target(src / f"universal-{sex}-young-{strength}muscle-averageweight.target")
    upper_body_dir = src / "upper-body"
    upper_body = {
        "ribcage_depth_down": "torso-scale-depth-decr",
        "ribcage_depth_up": "torso-scale-depth-incr",
    }
    if sex == "female":
        bust = "female-young-averagemuscle-averageweight"
        upper_body["bust_volume_down"] = f"{bust}-mincup-averagefirmness"
        upper_body["bust_volume_up"] = f"{bust}-maxcup-averagefirmness"
    proportions.update({channel: target(upper_body_dir / f"{stem}.target") for channel, stem in upper_body.items()})
    lower_body_dir = src / "lower-body"
    lower_body = {}
    for channel, variation in (("down", "decr"), ("up", "incr")):
        if sex == "male":
            lower_body[f"glute_volume_{channel}"] = target(lower_body_dir / f"buttocks-volume-{variation}.target")
        lower_body[f"thigh_volume_{channel}"] = target(lower_body_dir / f"measure-thigh-circ-{variation}.target")
        lower_body[f"leg_definition_{channel}"] = sum(
            target(lower_body_dir / f"{side}-{segment}-muscle-{variation}.target")
            for side in ("l", "r") for segment in ("upperleg", "lowerleg")
        )
    proportions.update(lower_body)
    proportions.update(posterior)
    for name, centre, radius, amount in (("shoulder_width", .82, .11, .13),
            ("torso_width", .73, .13, .12), ("waist_width", .60, .11, .16), ("hip_width", .51, .11, .15)):
        height = body[:, 1] / body[:, 1].max()
        delta = np.zeros_like(body)
        delta[:, 0] = body[:, 0] * np.maximum(0, 1 - ((height - centre) / radius) ** 2) ** 2 * amount
        proportions[name] = delta
    face = {p.stem: target(p) for p in (src / "faceunits" / "targets" / "faceunits").glob("*.target")}
    x, y, z = base.T
    lateral = np.abs(x)
    front = np.clip((z - .84) / .42, 0., 1.)
    regions = (
        ("wrinkle_brow", .11, 7.72, .24, .24, 25.),
        ("wrinkle_crows", .53, 7.37, .13, .16, 29.),
        ("wrinkle_nasolabial", .33, 6.89, .14, .30, 11.),
        ("wrinkle_lips", .17, 6.65, .19, .085, 23.),
    )
    for channel, center_x, center_y, width, height, frequency in regions:
        envelope = front * np.exp(-((lateral - center_x) / width)**2 - ((y - center_y) / height)**2)
        delta = np.zeros_like(base)
        delta[:, 2] = .006 * envelope * np.cos((y - center_y) * frequency + lateral * 5.)
        face[channel] = delta
    identity = {}
    for path in sorted((src / "identity").glob("*.target")):
        key = path.stem.rsplit("-", 1)[0]
        identity[key] = identity.get(key, 0) + target(path)
    widening = {side: face["eyeWide" + side.title()] * .55 for side in ("left", "right")}
    identity["eye_opening"] = widening["left"] + widening["right"]
    face.update({f"eye_opening_blink_{side}": -delta for side, delta in widening.items()})
    breath = np.zeros_like(body)
    for i, (x, y, z) in enumerate(body):
        relative = y / body[:, 1].max()
        weight = (smooth(.60, .70, relative) * (1.0 - smooth(.77, .85, relative))
                  * (1.0 - smooth(1.0, 2.45, abs(x))))
        upper_ribs = (smooth(.70, .76, relative) * (1.0 - smooth(.80, .89, relative))
                      * (1.0 - smooth(1.0, 2.05, abs(x))))
        front = smooth(.02, .75, z)
        breath[i] = (x * .013 * weight, .012 * weight + .015 * upper_ribs,
                     z * .024 * weight + .014 * upper_ribs * front)
    proportions["breathing"] = breath
    # Rest-space tissue displacement, tapered before the pelvis, knee and rib
    # boundaries. The same field is sampled by every fitted clothing vertex.
    height = body[:, 1] / body[:, 1].max()
    left_right = np.abs(body[:, 0])
    belly = np.exp(-((height - .596) / .065) ** 2 - (left_right / 1.24) ** 4)
    thigh = np.exp(-((height - .40) / .087) ** 2 - ((left_right - .86) / .58) ** 4)
    front = np.clip((body[:, 2] + .35) / 1.1, 0, 1)
    tissue = np.zeros_like(body)
    tissue[:, 1] = -.055 * (belly + .67 * thigh) * front
    tissue[:, 2] = .025 * (belly + .32 * thigh) * front
    proportions["tissue_settle"] = tissue
    front_thigh = np.clip((body[:, 2] + .04) / .95, 0, 1)
    outer_glute = np.exp(-((height - .506) / .055) ** 2 - ((left_right - .83) / .61) ** 4)
    back_glute = np.clip((.27 - body[:, 2]) / .85, 0, 1)
    squat_load = np.zeros_like(body)
    rear_load = outer_glute * back_glute if sex == "male" else np.zeros_like(outer_glute)
    squat_load[:, 0] = np.sign(body[:, 0]) * (.046 * thigh * front_thigh + .044 * rear_load)
    squat_load[:, 1] = -.053 * rear_load
    squat_load[:, 2] = .073 * thigh * front_thigh - .065 * rear_load
    proportions["squat_load"] = squat_load
    glute_settle = np.zeros_like(body)
    glute_settle[:, 1] = -.053 * outer_glute * back_glute
    glute_settle[:, 2] = .028 * outer_glute * back_glute
    proportions["glute_settle"] = glute_settle
    proportions.update(build_muscle_shapes(in_metres(body), rig, skin, names))
    proportions.update(joint_correctives(in_metres(body), rig, skin, names))
    system = src / "system"
    skin_image = next((system / "skins" / f"young_caucasian_{sex}").glob("*.png"))
    body_mat = material("Adult skin", skin_image, .46)
    if sex == "female":
        points, body_uv, body_faces = read_mesh(src / "female.obj")
        ids, blend, offset = fit_proxy(src / "female.proxy", body, len(points))
        for dimension in ("length", "width"):
            proportions["anatomy_" + dimension] = -.75 * target(src / f"female_{dimension}.target")
        body_shapes = {k: interpolate(v, ids, blend) for k, v in (proportions | face | identity).items()}
        human = surface("Body", interpolate(body, ids, blend) + offset, body_uv, body_faces,
                        body_shapes, interpolate(skin, ids, blend), rig, names, body_mat)
    else:
        human = surface("Body", body, uv, faces, proportions | face | identity, skin, rig, names, body_mat)
    micro = human.data.uv_layers.new(name="SkinMicro", do_init=True)
    for loop in micro.data:
        loop.uv *= 38.0
    refine_skin_and_clothes(human)
    bake_skin_relief(human)
    fiber = bpy.data.materials.new("Keratin")
    scalp_meshes = list(add_scalp_fibers(rig, human, fiber))
    # Fit the upper skull of this specific identity. An affine field keeps each
    # strand continuous, including long CT grooms installed after export.
    visible_body = sorted({v for polygon in faces for v, _ in polygon})
    skull_ids = np.array([i for i in visible_body if base[i, 1] > 7.48])
    skull = in_metres(body[skull_ids])
    for part in scalp_meshes:
        part.shape_key_add(name="Basis")
    for field in ("head_width", "face_length", "forehead_height", "forehead_projection", "temple_width"):
        deltas = in_metres(identity[field][skull_ids])
        slopes, offsets = np.array([np.polyfit(skull[:, axis], deltas[:, axis], 1)
                                    for axis in range(3)]).T
        marker = bpy.data.objects.new("ScalpFit_" + field, None)
        marker.location = offsets
        marker.scale = 1 + slopes
        bpy.context.collection.objects.link(marker)
        for part in scalp_meshes:
            coords = np.empty(len(part.data.vertices) * 3, dtype=np.float32)
            part.data.vertices.foreach_get("co", coords)
            fitted = coords.reshape(-1, 3) * (1 + slopes) + offsets
            key = part.shape_key_add(name=field)
            key.slider_min = -1.0
            key.data.foreach_set("co", fitted.astype("float32").ravel())
    human.data.calc_loop_triangles()
    triangles = [tuple(t.vertices) for t in human.data.loop_triangles]
    refined_points = [v.co.copy() for v in human.data.vertices]
    body_surface = BVHTree.FromPolygons(refined_points, triangles, all_triangles=True)
    pelvic_surface = None
    if sex == "male":
        points, _, attachment_faces = read_mesh(src / "man_attachment.obj")
        ids, blend, offset = fit_proxy(src / "man_attachment.mhclo", body, len(points))
        fitted = interpolate(body, ids, blend) + offset
        centered = fitted.copy()
        centered[:, 1] += floor_y
        pelvic_shapes = {name: np.array(delta) for name, delta in attachment_targets(centered).items()}
        # Project into the body's skin atlas at the join instead of borrowing a clothing material.
        attachment_uvs = []
        for point in in_metres(fitted):
            near, _, tri, _ = body_surface.find_nearest(Vector(point))
            polygon = human.data.loop_triangles[tri]
            loops = polygon.loops
            a, b, c = (refined_points[v] for v in polygon.vertices)
            weights_uv = math_geometry.barycentric_transform(near, a, b, c,
                Vector((1, 0, 0)), Vector((0, 1, 0)), Vector((0, 0, 1)))
            attachment_uvs.append(tuple(sum((human.data.uv_layers[0].data[k].uv * w
                for k, w in zip(loops, weights_uv)), Vector((0, 0)))))
        mapped_faces = [[(i, i) for i, _ in polygon] for polygon in attachment_faces]
        anatomy = surface("AdultAnatomy", fitted, attachment_uvs, mapped_faces,
                          {k: interpolate(v, ids, blend) for k, v in proportions.items()} | pelvic_shapes,
                          interpolate(skin, ids, blend), rig, names, body_mat)
        anatomy.data.calc_loop_triangles()
        pelvic_triangles = [tuple(t.vertices) for t in anatomy.data.loop_triangles]
        pelvic_points = [v.co.copy() for v in anatomy.data.vertices]
        pelvic_surface = BVHTree.FromPolygons(pelvic_points, pelvic_triangles, all_triangles=True)
    refined_skin = np.zeros((len(refined_points), len(names)))
    for vertex in human.data.vertices:
        for weight in vertex.groups:
            refined_skin[vertex.index, weight.group] = weight.weight

    def proxy(name, path, morphs, roughness=.62):
        settings = dict(line.split(maxsplit=1) for line in path.read_text(encoding="utf-8-sig").splitlines()
                        if line.startswith(("obj_file ", "material ")))
        points, tex, polygons = read_mesh(path.parent / settings["obj_file"])
        ids, blend, offset = fit_proxy(path, body, len(points))
        info = path.parent / settings.get("material", "")
        texture = None
        if info.is_file():
            for row in info.read_text(encoding="utf-8-sig").splitlines():
                if row.startswith("diffuseTexture "):
                    texture = info.parent / row.split(maxsplit=1)[1]
                    break
        if name.startswith("Top_") or name == "Shoes":
            offset *= 1.13
        fitted = interpolate(body, ids, blend) + offset
        fitted_skin = interpolate(skin, ids, blend)
        garment_motion = {}
        if name.startswith("Top_"):
            garment_motion = {side: np.zeros_like(fitted) for side in ("cloth_left", "cloth_right")}
        if name.startswith(("Top_", "Underwear_")):
            clearance = .012 if name.startswith("Top_") else .004
            if pelvic_surface:
                for channel in pelvic_shapes:
                    garment_motion[channel] = np.zeros_like(fitted)
            for i, point in enumerate(in_metres(fitted)):
                nearest, normal, triangle, distance = body_surface.find_nearest(Vector(point), .085)
                if nearest is None:
                    continue
                gap = (Vector(point) - nearest).dot(normal)
                if gap < clearance:
                    shift = normal * (clearance - gap)
                    fitted[i] += np.array([shift.x, shift.z, -shift.y]) * 10
                if "cloth_left" in garment_motion:
                    # Allow extra motion where the garment has ease. Pin cuffs,
                    # waistband, collar and the center seam. Motion is outward.
                    height = fitted[i, 1] / body[:, 1].max()
                    panel = max(0., 1. - ((height - .30) / .17) ** 2,
                                1. - ((height - .68) / .115) ** 2)
                    ease = smooth(.003, .041, gap)
                    side = "cloth_left" if point[0] > 0 else "cloth_right"
                    amplitude = .105 * ease * panel ** 2 * smooth(.006, .083, abs(point[0]))
                    garment_motion[side][i] = np.array([normal.x, normal.z, -normal.y]) * amplitude
                if distance < .035:
                    vertex_ids = triangles[triangle]
                    weight = triangle_weights(nearest, vertex_ids, refined_points)
                    fitted_skin[i] = weight @ refined_skin[list(vertex_ids)]
                if pelvic_surface:
                    near, outward, triangle_id, _ = pelvic_surface.find_nearest(Vector(point), .115)
                    if near is not None and outward.y < -.20:
                        separation = (Vector(point) - near).dot(outward)
                        if separation < clearance:
                            shift = outward * (clearance - separation)
                            fitted[i] += np.array([shift.x, shift.z, -shift.y]) * 10
                        influence = 1.0 - smooth(clearance, .060, separation)
                        tri = pelvic_triangles[triangle_id]
                        for channel, delta in pelvic_shapes.items():
                            garment_motion[channel][i] = delta[list(tri)].mean(axis=0) * influence
            garment_faces = [[i for i, _ in polygon] for polygon in polygons]
            fitted_metres = in_metres(fitted)
            fitted_metres, normals = separate_shell(fitted_metres, garment_faces, [body_surface], clearance, .035)
            if pelvic_surface:
                # The front of a fitted garment must clear the full shell, even
                # where a nearest-point query lands on its back or bottom.
                for i, point in enumerate(fitted_metres):
                    if abs(point[0]) > .104 or not .42 < point[2] / (body[:, 1].max() * .1) < .57 or normals[i, 1] > -.35:
                        continue
                    hit, _, tri, _ = pelvic_surface.ray_cast(Vector((point[0], point[1] - .12, point[2])),
                                                           Vector((0, 1, 0)), .19)
                    if hit is None:
                        continue
                    fitted_metres[i, 1] = min(point[1], hit.y - clearance - .006)
                    for channel, delta in pelvic_shapes.items():
                        weight = triangle_weights(hit, pelvic_triangles[tri], pelvic_points)
                        garment_motion[channel][i] = weight @ delta[list(pelvic_triangles[tri])]
            fitted = fitted_metres[:, [0, 2, 1]] * np.array([10., 10., -10.])
        fitted_shapes = {k: interpolate(v, ids, blend) for k, v in morphs.items()} | garment_motion
        if name.startswith(("Top_", "Underwear_")):
            for channel in (*upper_body, *lower_body, *fat_shapes, *posterior):
                body_key = human.data.shape_keys.key_blocks[channel]
                deformed_skin = BVHTree.FromPolygons([v.co.copy() for v in body_key.data], triangles,
                                                      all_triangles=True)
                shaped = in_metres(fitted + fitted_shapes[channel])
                active = np.clip(np.linalg.norm(fitted_shapes[channel], axis=1) / .025, 0., 1.)
                corrected, _ = separate_shell(shaped, garment_faces, [deformed_skin], clearance, .035,
                                              influenced=active > .001)
                change = corrected - shaped
                # Preserve the falloff where the sculpted target returns to neutral.
                fitted_shapes[channel] += change[:, [0, 2, 1]] * np.array([10., 10., -10.]) * active[:, None]
        if sex == "female" and name.startswith("Top_"):
            shirt, trousers = garment_layers(points, garment_faces)
            if trousers:
                # The source tee and jeans overlap at the waist. Fit the hem
                # over the waistband and preserve their separation in morphs.
                reference = in_metres(fitted)
                clean = clear_waist_overlap(reference, shirt, trousers)
                for channel in (*lower_body, *fat_shapes, *posterior, "hip_width", "waist_width", "squat_load", "body_fat_up", "body_fat_down"):
                    shaped = reference + in_metres(fitted_shapes[channel])
                    clear = clear_waist_overlap(shaped, shirt, trousers)
                    fitted_shapes[channel] = (clear - clean)[:, [0, 2, 1]] * np.array([10., 10., -10.])
                fitted = clean[:, [0, 2, 1]] * np.array([10., 10., -10.])
        result = surface(name, fitted, tex, polygons, fitted_shapes,
                         fitted_skin, rig, names, material(name, texture, roughness))
        return result

    for outfit, suffix in (("shirt", "01"), ("tee", "02")):
        filename = f"{sex}_casualsuit{suffix}"
        garment = proxy("Top_" + outfit, system / "clothes" / filename / (filename + ".mhclo"), proportions)
        add_arm_fibers(rig, human, garment, fiber, outfit)
    add_arm_fibers(rig, human, None, fiber, "bare")
    proxy("Shoes", system / "clothes" / "shoes01" / "shoes01.mhclo", proportions)
    eye_shapes = {key: value for key, value in face.items() if key.startswith("eyeLook")}
    proxy("Eyes", system / "eyes" / "high-poly" / "high-poly.mhclo", identity | eye_shapes, .17)
    expressions = {name: delta for name, delta in face.items() if not name.startswith("wrinkle_")}
    proxy("Teeth", system / "teeth" / "teeth_base" / "teeth_base.mhclo", expressions | identity, .32)
    proxy("Tongue", system / "tongue" / "tongue01" / "tongue01.mhclo", expressions | identity, .38)
    proxy("Brow", system / "eyebrows" / "eyebrow001" / "eyebrow001.mhclo", expressions | identity)
    proxy("Lashes", system / "eyelashes" / "eyelashes01" / "eyelashes01.mhclo", expressions | identity)
    style = "short01" if sex == "male" else "bob01"
    proxy("Hair", system / "hair" / style / (style + ".mhclo"), identity, .72)
    if sex == "female":
        for garment in ("top", "panties"):
            asset = f"wolgade_female_{garment}_01"
            proxy("Underwear_" + garment, src / "under01" / "clothes" / asset / (asset + ".mhclo"), proportions)
    else:
        proxy("Underwear_boxers", src / "boxers" / "Boxer_Breifs_-_CausalUnderwear.mhclo", proportions)
    retarget(rig, donor)
    for obj in imported:
        bpy.data.objects.remove(obj, do_unlink=True)
    temporary = output.with_name(output.stem + ".tmp.glb")
    bpy.ops.export_scene.gltf(filepath=str(temporary), export_format="GLB",
                              export_animation_mode="NLA_TRACKS", export_tangents=True,
                              export_vertex_color="ACTIVE", export_all_vertex_colors=True)
    temporary.replace(output)
    if fbx_output is not None:
        bpy.ops.export_scene.fbx(filepath=str(fbx_output), add_leaf_bones=False,
                                 bake_anim=True, bake_anim_use_nla_strips=True,
                                 bake_anim_use_all_actions=False, path_mode="COPY", embed_textures=True)


if __name__ == "__main__":
    source, donor, output, sex, *options = sys.argv[sys.argv.index("--") + 1:]
    fbx = Path(options[0]).resolve() if options else None
    build(Path(source).resolve(), Path(donor).resolve(), Path(output).resolve(), sex, fbx)



