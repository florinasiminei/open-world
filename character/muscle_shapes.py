"""Bake localized muscle volume changes from the skinned body's joint positions."""
import numpy as np


def build_muscle_shapes(points, rig, weights, names):
    shapes = {}
    bones = rig.data.bones
    front = np.array([0., -1., 0.])
    for side in ("Left", "Right"):
        regions = (
            ("biceps", side + "Arm", .49, .31, .75, .006),
            ("triceps", side + "Arm", .40, .32, -.78, .005),
            ("deltoid", side + "Arm", .10, .22, 0., .005),
            ("forearm", side + "ForeArm", .32, .32, .30, .0035),
            ("quadriceps", side + "UpLeg", .48, .34, .86, .007),
            ("hamstrings", side + "UpLeg", .49, .33, -.85, .006),
            ("calf", side + "Leg", .32, .28, -.9, .005),
            ("glutes", side + "UpLeg", .03, .32, -.94, .006),
            ("pectorals", "Spine2", .36, .55, .90, .0045),
            ("back", "Spine2", .29, .66, -.86, .004),
            ("abdomen", "Spine", .48, .63, .85, .004),
        )
        for region, joint, center, width, bias, amplitude in regions:
            bone = bones[joint]
            head = np.array(bone.head_local)
            axis = np.array(bone.tail_local) - head
            length = max(np.linalg.norm(axis), .001)
            axis /= length
            longitudinal = (points - head) @ axis
            radial = points - head - longitudinal[:, None] * axis
            radial /= np.maximum(np.linalg.norm(radial, axis=1, keepdims=True), .001)
            angle = radial @ front
            envelope = np.exp(-((longitudinal / length - center) / width)**2)
            envelope *= np.clip(weights[:, names.index(joint)] * 2.0, 0., 1.)
            if bias:
                envelope *= np.maximum(0., angle * np.sign(bias))**(1.0 + abs(bias))
            if not joint.startswith(side):
                sign = 1.0 if side == "Left" else -1.0
                envelope *= np.clip(points[:, 0] * sign / .055, 0., 1.)
            delta = amplitude * radial * envelope[:, None]
            shapes[f"contract_{region}_{side.lower()}"] = delta[:, [0, 2, 1]] * [10., 10., -10.]
    return shapes
