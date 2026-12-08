"""Rebuild the DN7C character with Blender. Usage is in APPEARANCE.md."""

import math
import sys
from pathlib import Path

import bpy
from mathutils import Quaternion, Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
from face_morphs import add_face_morphs, band, smooth
from fiber_asset import add_arm_fibers, add_scalp_fibers


WARDROBE = {"Body", "Hair", "Shoes", "Skin_shirt", "Skin_tee", "Top_shirt", "Top_tee", "Trousers"}
PROPORTIONS = {
    "shoulder_width": (1.43, 0.21, 0.13),
    "torso_width": (1.31, 0.28, 0.14),
    "waist_width": (1.07, 0.19, 0.14),
    "hip_width": (0.90, 0.23, 0.13),
    "head_width": (1.68, 0.24, 0.13),
}
BIPED = {"Hips": "Pelvis", "Spine": "Spine", "Spine1": "Spine1", "Spine2": "Spine2",
         "Neck": "Neck", "Head": "Head", "LeftEye": "LEye", "RightEye": "REye"}
for side, short in (("Left", "L"), ("Right", "R")):
    for limb, source in {"Shoulder": "Clavicle", "Arm": "UpperArm", "ForeArm": "Forearm", "Hand": "Hand",
                         "UpLeg": "Thigh", "Leg": "Calf", "Foot": "Foot", "ToeBase": "Toe0"}.items():
        BIPED[side + limb] = f"{short} {source}"
    for i, digit in enumerate(("Thumb", "Index", "Middle", "Ring", "Pinky")):
        for joint in range(1, 4):
            BIPED[f"{side}Hand{digit}{joint}"] = f"{short} Finger{i}{joint - 1 if joint > 1 else ''}"


def channels(action):
    for layer in action.layers:
        for strip in layer.strips:
            for bag in strip.channelbags:
                yield from bag.fcurves


def prepare_clips(arm):
    for track in list(arm.animation_data.nla_tracks):
        if track.name not in {"Idle", "Walk"}:
            arm.animation_data.nla_tracks.remove(track)
            continue
        if track.name == "Walk":
            action = track.strips[0].action
            for curve in channels(action):
                if curve.data_path.endswith('Hips"].location') and curve.array_index in (0, 1):
                    keys = curve.keyframe_points
                    if len(keys) < 2:
                        continue
                    first, last = keys[0].co.copy(), keys[-1].co.copy()
                    slope = (last.y - first.y) / (last.x - first.x)
                    for key in keys:
                        baseline = first.y + (key.co.x - first.x) * slope
                        key.co.y -= baseline
                    curve.update()
        track.mute = True


def add_track(arm, action):
    arm.animation_data.action = None
    track = arm.animation_data.nla_tracks.new()
    track.name = action.name
    track.strips.new(action.name, 0, action)
    track.mute = True


def bake_run(arm, path):
    scene = bpy.context.scene
    prior = set(bpy.data.objects)
    bpy.ops.import_scene.fbx(filepath=str(path), automatic_bone_orientation=False)
    imported = set(bpy.data.objects) - prior
    source = next(obj for obj in imported if obj.type == "ARMATURE")
    start, end = (round(frame) for frame in source.animation_data.action.frame_range)
    bones = list(arm.pose.bones)
    source_bones = {}
    for bone in bones:
        suffix = bone.name.removeprefix("mixamorig:")
        source_bones[bone.name] = source.pose.bones.get("Bip01 " + BIPED[suffix]) if suffix in BIPED else source.pose.bones.get(bone.name)
    hips = arm.pose.bones["mixamorig:Hips"]
    source_hips = source_bones[hips.name]
    source_rest = source.matrix_world @ source_hips.bone.matrix_local
    facing = (arm.matrix_world @ hips.bone.matrix_local).to_quaternion() @ source_rest.to_quaternion().inverted()
    facing = Quaternion((facing.w, 0.0, 0.0, facing.z)).normalized()
    action = bpy.data.actions.new("Run")
    arm.animation_data.action = action
    for frame in range(start, end + 1):
        scene.frame_set(frame)
        solved = {}
        for bone in bones:
            parent = bone.parent
            relative = parent.bone.matrix_local.inverted() @ bone.bone.matrix_local if parent else bone.bone.matrix_local
            parent_rotation = solved[parent.name] if parent else Quaternion()
            donor = source_bones[bone.name]
            if donor:
                world = facing @ (source.matrix_world @ donor.matrix).to_quaternion()
                shape = relative.to_quaternion().inverted() @ parent_rotation.inverted() @ world
            else:
                shape = Quaternion()
                world = parent_rotation @ relative.to_quaternion()
            solved[bone.name] = world
            bone.rotation_mode = "QUATERNION"
            bone.rotation_quaternion = shape
            bone.keyframe_insert("rotation_quaternion", frame=frame - start)
        offset = facing @ ((source.matrix_world @ source_hips.matrix).translation - source_rest.translation)
        hips.location = hips.bone.matrix_local.to_quaternion().inverted() @ Vector((0.0, 0.0, offset.z))
        hips.keyframe_insert("location", frame=frame - start)
    add_track(arm, action)
    for obj in imported:
        bpy.data.objects.remove(obj, do_unlink=True)


def bake_action(arm, name, frames):
    idle = next(track.strips[0].action for track in arm.animation_data.nla_tracks if track.name == "Idle")
    arm.animation_data.action = idle
    bpy.context.scene.frame_set(23)
    rest_rotations = {bone.name: bone.rotation_quaternion.copy() for bone in arm.pose.bones}
    action = bpy.data.actions.new(name)
    arm.animation_data.action = action
    hips = arm.pose.bones["mixamorig:Hips"]
    for frame, hip_drop, angles in frames:
        hips.location = hips.bone.matrix_local.to_quaternion().inverted() @ Vector((0.0, 0.0, hip_drop))
        hips.keyframe_insert("location", frame=frame)
        for bone in arm.pose.bones:
            identifier = bone.name.removeprefix("mixamorig:")
            axis = bone.bone.matrix_local.to_quaternion().inverted() @ Vector((1, 0, 0))
            angle = angles.get(identifier, 0)
            if isinstance(angle, tuple):
                flex = Quaternion((bone.bone.matrix_local.to_quaternion().inverted()
                                   @ Vector(angle[0])), math.radians(angle[1]))
            else:
                flex = Quaternion(axis, math.radians(angle))
            bone.rotation_quaternion = rest_rotations[bone.name] @ flex
            bone.keyframe_insert("rotation_quaternion", frame=frame)
    add_track(arm, action)


def add_proportions(obj, head_shift=0.0, head_only=False):
    if obj.data.shape_keys is None:
        obj.shape_key_add(name="Basis")
    original = obj.data.shape_keys.reference_key
    for name, (height, half_span, amount) in PROPORTIONS.items():
        if head_only and name != "head_width":
            continue
        if name == "head_width":
            height += head_shift
        if not any(abs(vert.co.z - height) < half_span for vert in original.data):
            continue
        key = obj.shape_key_add(name=name)
        for point, base in zip(key.data, original.data):
            phase = min(abs(base.co.z - height) / half_span, 1.0)
            envelope = (1.0 + math.cos(math.pi * phase)) * 0.5
            point.co.x = base.co.x * (1.0 + amount * envelope)

    if head_only:
        key = obj.shape_key_add(name="face_length")
        for point, base in zip(key.data, original.data):
            position = base.co.z - head_shift
            point.co.z += (position - 1.685) * 0.095 * smooth(1.48, 1.555, position)
        return
    if obj.name not in {"Top_shirt", "Top_tee", "Trousers", "Skin_shirt", "Skin_tee"}:
        return
    key = obj.shape_key_add(name="body_fat")
    key.slider_min = -1.0
    for point, base in zip(key.data, original.data):
        x, y, z = base.co
        torso = 1.0 - smooth(0.18, 0.32, abs(x))
        belly = band(z, 1.097, 0.10, 0.255) * torso
        hips = band(z, 0.91, 0.08, 0.24) * torso
        thighs = band(z, 0.70, 0.11, 0.29) * (1.0 - smooth(0.20, 0.31, abs(x)))
        front = smooth(-0.027, 0.10, -y)
        point.co.x += x * (0.18 * belly + 0.10 * hips + 0.12 * thighs)
        point.co.y += y * (0.23 * belly + 0.19 * hips + 0.12 * thighs) - 0.033 * belly * front
        point.co.z -= 0.012 * belly * front * smooth(0.81, 1.15, z)


def lower_feminine_bun(point):
    """Keep the original updo at weight zero. Tuck it under custom groom caps."""
    weight = smooth(0.101, 0.125, point.y) * smooth(1.662, 1.708, point.z)
    target = Vector((point.x, min(point.y, 0.111), min(point.z, 1.674)))
    return point.lerp(target, weight)


def add_groom_clearance(obj):
    base = obj.data.shape_keys.reference_key
    key = obj.shape_key_add(name="groom_clearance", from_mix=False)
    inverse = obj.matrix_world.inverted()
    for destination, source in zip(key.data, base.data):
        destination.co = inverse @ lower_feminine_bun(obj.matrix_world @ source.co)


def bake_traversal(arm):
    bake_action(arm, "Takeoff", [
        (0, 0.0, {}),
        (3, -0.10, {"Spine": 15, "LeftUpLeg": -26, "RightUpLeg": -23, "LeftLeg": 47,
                   "RightLeg": 43, "LeftFoot": -18, "RightFoot": -16, "LeftArm": 24, "RightArm": 20}),
        (6, -0.015, {"Spine": 5, "LeftUpLeg": -10, "RightUpLeg": -9, "LeftLeg": 15,
                     "RightLeg": 13, "LeftArm": -22, "RightArm": -16, "LeftForeArm": -32, "RightForeArm": -28}),
    ])
    bake_action(arm, "Jump", [
        (0, -0.02, {"Spine": 8, "LeftUpLeg": -16, "RightUpLeg": -12, "LeftLeg": 24, "RightLeg": 19,
                    "LeftArm": -31, "RightArm": -20, "LeftForeArm": -37, "RightForeArm": -30}),
        (5, 0.015, {"Spine": 15, "LeftUpLeg": -39, "RightUpLeg": -17, "LeftLeg": 53, "RightLeg": 43,
                    "LeftArm": -42, "RightArm": -35, "LeftForeArm": -50, "RightForeArm": -45}),
        (12, 0.0, {"Spine": 10, "LeftUpLeg": -31, "RightUpLeg": -19, "LeftLeg": 44, "RightLeg": 32,
                   "LeftArm": -30, "RightArm": -26, "LeftForeArm": -34, "RightForeArm": -32}),
    ])
    bake_action(arm, "Fall", [
        (0, 0.0, {"Spine": 9, "LeftUpLeg": -30, "RightUpLeg": -19, "LeftLeg": 43, "RightLeg": 30,
                  "LeftArm": -29, "RightArm": -25, "LeftForeArm": -32, "RightForeArm": -30}),
        (8, -0.035, {"Spine": 13, "LeftUpLeg": -16, "RightUpLeg": -14, "LeftLeg": 28, "RightLeg": 24,
                     "LeftArm": -12, "RightArm": -7, "LeftForeArm": -24, "RightForeArm": -26}),
    ])
    bake_action(arm, "Land", [
        (0, -0.04, {"Spine": 12, "LeftUpLeg": -20, "RightUpLeg": -18, "LeftLeg": 28, "RightLeg": 26}),
        (4, -0.20, {"Spine": 27, "LeftUpLeg": -41, "RightUpLeg": -37, "LeftLeg": 71, "RightLeg": 66,
                    "LeftFoot": -24, "RightFoot": -22, "LeftArm": -18, "RightArm": -10}),
        (9, -0.09, {"Spine": 12, "LeftUpLeg": -20, "RightUpLeg": -18, "LeftLeg": 30, "RightLeg": 28}),
        (14, 0.0, {}),
    ])
    bake_action(arm, "Vault", [
        (0, -0.025, {"Spine": 12, "LeftUpLeg": -17, "RightUpLeg": -12, "LeftLeg": 24, "RightLeg": 17,
                     "LeftArm": -40, "RightArm": -41, "LeftForeArm": -25, "RightForeArm": -25}),
        (5, -0.06, {"Spine": 23, "LeftUpLeg": -45, "RightUpLeg": -25, "LeftLeg": 59, "RightLeg": 39,
                    "LeftArm": -72, "RightArm": -64, "LeftForeArm": -32, "RightForeArm": -29}),
        (12, -0.18, {"Spine": 25, "LeftUpLeg": -76, "RightUpLeg": -57, "LeftLeg": 93, "RightLeg": 77,
                     "LeftArm": -63, "RightArm": -49, "LeftForeArm": -49, "RightForeArm": -36}),
        (21, -0.045, {"Spine": 9, "LeftUpLeg": -17, "RightUpLeg": -14, "LeftLeg": 29, "RightLeg": 24}),
        (27, 0.0, {}),
    ])
    bake_action(arm, "Mantle", [
        (0, -0.015, {"Spine": 8, "LeftArm": -49, "RightArm": -53, "LeftForeArm": -38, "RightForeArm": -35}),
        (6, -0.05, {"Spine": 13, "LeftArm": -98, "RightArm": -94, "LeftForeArm": -24, "RightForeArm": -26,
                    "LeftUpLeg": -24, "RightUpLeg": -18, "LeftLeg": 39, "RightLeg": 35}),
        (15, -0.19, {"Spine": 24, "LeftArm": -76, "RightArm": -69, "LeftForeArm": -56, "RightForeArm": -52,
                     "LeftUpLeg": -73, "RightUpLeg": -41, "LeftLeg": 96, "RightLeg": 71}),
        (24, -0.20, {"Spine": 34, "LeftArm": -35, "RightArm": -30, "LeftForeArm": -47, "RightForeArm": -42,
                     "LeftUpLeg": -67, "RightUpLeg": -57, "LeftLeg": 89, "RightLeg": 75}),
        (34, -0.065, {"Spine": 12, "LeftUpLeg": -22, "RightUpLeg": -15, "LeftLeg": 39, "RightLeg": 28}),
        (40, 0.0, {}),
    ])


def bake_water(arm):
    # Loops have coincident first/last poses. Breaststroke sculling supplies the
    # stationary pose and alternating recovery/power strokes supply propulsion.
    bake_action(arm, "Tread", [
        (0, 0.00, {"LeftArm": -37, "RightArm": -47, "LeftForeArm": -64, "RightForeArm": -54,
                   "LeftUpLeg": -25, "RightUpLeg": 12, "LeftLeg": 47, "RightLeg": 20}),
        (10, 0.026, {"LeftArm": -58, "RightArm": -60, "LeftForeArm": -36, "RightForeArm": -39,
                     "LeftUpLeg": -15, "RightUpLeg": -19, "LeftLeg": 24, "RightLeg": 35}),
        (20, 0.0, {"LeftArm": -47, "RightArm": -37, "LeftForeArm": -54, "RightForeArm": -64,
                   "LeftUpLeg": 12, "RightUpLeg": -25, "LeftLeg": 20, "RightLeg": 47}),
        (30, -0.023, {"LeftArm": -62, "RightArm": -62, "LeftForeArm": -36, "RightForeArm": -39,
                      "LeftUpLeg": -16, "RightUpLeg": -13, "LeftLeg": 32, "RightLeg": 29}),
        (40, 0.00, {"LeftArm": -37, "RightArm": -47, "LeftForeArm": -64, "RightForeArm": -54,
                    "LeftUpLeg": -25, "RightUpLeg": 12, "LeftLeg": 47, "RightLeg": 20}),
    ])
    phases = [
        (-148, -12, -9, 21, -17), (-97, -39, -19, 17, -8),
        (-32, -75, -8, 32, -22), (22, -39, 20, 12, -26),
        (-37, -96, 4, 25, -14), (-113, -52, -13, 30, -18),
    ]
    frames = []
    for i in range(len(phases) + 1):
        phase = i % len(phases)
        pose = {"Spine": -7, "Head": -18,
                "Spine2": ((0, 0, 1), -8 * math.cos(phase * math.tau / len(phases)))}
        for side, index in (("Left", phase), ("Right", (phase + 3) % len(phases))):
            arm_flex, elbow, thigh, knee, ankle = phases[index]
            pose.update({side + "Arm": arm_flex, side + "ForeArm": elbow, side + "UpLeg": thigh,
                         side + "Leg": knee, side + "Foot": ankle})
        frames.append((i * 7, 0.016 * math.sin(phase * math.tau / 3), pose))
    bake_action(arm, "Swim", frames)


def refine_skin_and_clothes(obj):
    """Apply one subdivision level to the mesh and to each morph in the same topology."""
    original = obj.data
    morphs = list(original.shape_keys.key_blocks)[1:] if original.shape_keys else []
    saved_values = [morph.value for morph in morphs]
    for morph in morphs:
        morph.value = 0.0
    armatures = [modifier for modifier in obj.modifiers if modifier.type == "ARMATURE" and modifier.show_viewport]
    for modifier in armatures:
        modifier.show_viewport = False
    subdiv = obj.modifiers.new("Silhouette refinement", "SUBSURF")
    subdiv.levels = 1
    subdiv.uv_smooth = "PRESERVE_BOUNDARIES"
    depsgraph = bpy.context.evaluated_depsgraph_get()
    refined = bpy.data.meshes.new_from_object(obj.evaluated_get(depsgraph), preserve_all_data_layers=True,
                                             depsgraph=depsgraph)
    if morphs:
        # A temporary object owns the new keys until all old keys have been sampled.
        target = bpy.data.objects.new("Refined morph targets", refined)
        target.shape_key_add(name="Basis")
        for morph, saved in zip(morphs, saved_values):
            morph.value = 1.0
            depsgraph.update()
            sample = obj.evaluated_get(depsgraph).data
            key = target.shape_key_add(name=morph.name, from_mix=False)
            for dest, vertex in zip(key.data, sample.vertices, strict=True):
                dest.co = vertex.co
            key.slider_min, key.slider_max, key.value = morph.slider_min, morph.slider_max, saved
            morph.value = 0.0
        bpy.data.objects.remove(target)
    obj.modifiers.remove(subdiv)
    obj.data = refined
    for modifier in armatures:
        modifier.show_viewport = True
    for polygon in refined.polygons:
        polygon.use_smooth = True
    print(f"{obj.name}: {len(original.polygons)} to {len(refined.polygons)} faces, {len(morphs)} morphs")


def main(source, run, output, body):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.render.fps = 30
    bpy.ops.import_scene.gltf(filepath=str(source))
    arm = next(obj for obj in bpy.context.scene.objects if obj.type == "ARMATURE")
    head_shift = -0.065 if body == "feminine" else 0.0
    face_offset = Vector((0.002, -0.070, -head_shift)) if body == "feminine" else Vector()
    fiber_material = bpy.data.materials.new("Traveler_Fiber")
    scalp_objects = list(add_scalp_fibers(arm, bpy.data.objects["Body"], fiber_material,
                                        lower_feminine_bun if body == "feminine" else None))
    body_fibers = [
        add_arm_fibers(arm, bpy.data.objects[f"Skin_{outfit}"], bpy.data.objects[f"Top_{outfit}"], fiber_material, outfit)
        for outfit in ("shirt", "tee")
    ]
    for obj in list(bpy.context.scene.objects):
        if obj.type != "MESH":
            continue
        if obj.name in WARDROBE:
            add_proportions(obj, head_shift)
            add_face_morphs(obj, face_offset)
            if obj.name == "Body" and body == "feminine":
                add_groom_clearance(obj)
            if obj.name != "Hair":
                refine_skin_and_clothes(obj)
            if obj.name in {"Body", "Skin_shirt", "Skin_tee"}:
                micro_uv = obj.data.uv_layers.new(name="SkinMicro", do_init=True)
                for loop in micro_uv.data:
                    loop.uv *= 45.0
        elif obj in scalp_objects:
            add_proportions(obj, head_shift, head_only=True)
        elif obj in body_fibers:
            continue
        else:
            bpy.data.objects.remove(obj, do_unlink=True)
    prepare_clips(arm)
    bake_run(arm, run)
    bake_traversal(arm)
    bake_water(arm)
    bake_action(arm, "Board", [
        (0, 0.0, {}),
        (6, -0.12, {"Spine": 23, "LeftUpLeg": -38, "RightUpLeg": -22, "LeftLeg": 45, "RightLeg": 31,
                    "LeftArm": -12, "RightArm": -10, "LeftForeArm": -22, "RightForeArm": -18}),
        (15, -0.35, {"Spine": 32, "LeftUpLeg": -67, "RightUpLeg": -50, "LeftLeg": 83, "RightLeg": 76,
                     "LeftArm": -27, "RightArm": -20, "LeftForeArm": -37, "RightForeArm": -30}),
        (23, -0.40, {"Spine": 8, "LeftUpLeg": -79, "RightUpLeg": -77, "LeftLeg": 87, "RightLeg": 88,
                     "LeftArm": -32, "RightArm": -29, "LeftForeArm": -36, "RightForeArm": -35}),
    ])
    bpy.context.scene.render.fps = 30
    for track in arm.animation_data.nla_tracks:
        track.mute = False
    bpy.ops.export_scene.gltf(filepath=str(output), export_format="GLB", export_image_format="AUTO",
                              export_animation_mode="NLA_TRACKS", export_frame_range=False,
                              export_force_sampling=True, export_tangents=True, export_vertex_color="ACTIVE")
    print("Exported DN7C traveler", output)


if __name__ == "__main__":
    source, run, output, *options = sys.argv[sys.argv.index("--") + 1:]
    main(Path(source).resolve(), Path(run).resolve(), Path(output).resolve(), options[0] if options else "masculine")
