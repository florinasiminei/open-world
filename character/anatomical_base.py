"""Rest-space soft-tissue and joint correctives for the adult hm08 base."""
import numpy as np


def regional_fat(body, high, low):
    height = body[:, 1] / body[:, 1].max()
    lateral = np.abs(body[:, 0])
    masks = {
        "fat_abdominal": np.exp(-((height - .594) / .086)**4 - (lateral / 1.94)**4),
        "fat_gluteofemoral": np.exp(-((height - .448) / .125)**4) * np.clip(lateral / .56, 0., 1.),
        "fat_upper_body": np.exp(-((height - .755) / .093)**4),
    }
    return {f"{name}_{direction}": field * mask[:, None] * .64
            for name, mask in masks.items() for direction, field in (("up", high), ("down", low))}


def joint_correctives(points, rig, weights, names):
    shapes = {}
    bones = rig.data.bones
    for side in ("Left", "Right"):
        for region, proximal, distal, span, gain in (
            ("elbow", "Arm", "ForeArm", .046, .105),
            ("knee", "UpLeg", "Leg", .067, .14),
            ("ankle", "Leg", "Foot", .040, .08),
            ("shoulder", "Shoulder", "Arm", .062, .087),
            ("hip", "Hips", "UpLeg", .067, .095),
        ):
            parent = proximal if proximal == "Hips" else side + proximal
            child = side + distal
            center = np.array(bones[child].head_local)
            axis = np.array(bones[child].tail_local) - center
            axis /= max(np.linalg.norm(axis), 1e-5)
            offset = points - center
            axial = offset @ axis
            radial = offset - axial[:, None] * axis
            radius = np.linalg.norm(radial, axis=1)
            skin = np.clip((weights[:, names.index(parent)] + weights[:, names.index(child)]) * 1.45, 0., 1.)
            envelope = np.exp(-(axial / span)**2 - (radius / (span * 1.72))**4) * skin
            # Expand the area most affected by linear skinning's joint pinch.
            shift = radial * (gain * envelope[:, None])
            shapes[f"correct_{region}_{side.lower()}"] = shift[:, [0, 2, 1]] * [10., 10., -10.]
    return shapes
