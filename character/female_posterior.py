"""Fit the posterior silhouette in Blender metres. Positive Y is posterior."""
import numpy as np


def _bump(distance):
    return np.maximum(0.0, 1.0 - distance ** 2) ** 3


def _ramp(low, high, value):
    t = np.clip((value - low) / (high - low), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def posterior_shapes(points, bones):
    x, y, z = points.T
    lateral = np.abs(x)
    pelvis = np.array(bones["Hips"].head_local)
    hip = np.array(bones["LeftUpLeg"].head_local)
    lumbar = np.array(bones["Spine"].head_local)
    thorax = np.array(bones["Spine2"].head_local)
    half_hip = abs(hip[0] - pelvis[0])

    lobe_x = _bump((lateral - 0.86 * half_hip) / (0.95 * half_hip))
    rear_hip = _ramp(hip[1] + .025, hip[1] + .090, y)
    glute_z = hip[2] + .022

    def lobe(height):
        return rear_hip * lobe_x * _bump((z - height) / .105)

    glute = lobe(glute_z)
    upper_glute = rear_hip * _bump((lateral - half_hip) / (.80 * half_hip))
    upper_glute *= _bump((z - glute_z - .049) / .072)
    lateral_hip = _ramp(half_hip, 1.55 * half_hip, lateral)
    lateral_hip *= _bump((z - hip[2] - .052) / .103) * _ramp(hip[1] - .055, hip[1] + .025, y)
    rear_lumbar = _ramp(lumbar[1] + .035, lumbar[1] + .075, y)
    lumbar_band = rear_lumbar * _bump((z - lumbar[2] - .020) / .145)
    erectors = lumbar_band * _bump((lateral - .039) / .043)
    midline = lumbar_band * _bump(lateral / .071)
    latissimus = _ramp(thorax[1] + .005, thorax[1] + .055, y)
    latissimus *= _bump((lateral - .122) / .085) * _bump((z - thorax[2] + .012) / .160)

    def offsets(width=0.0, depth=0.0, height=0.0):
        delta = np.empty_like(points)
        delta[:, 0], delta[:, 1], delta[:, 2] = width, depth, height
        return delta

    side = np.sign(x)
    # Apply the neutral silhouette to the body before fitting every garment.
    neutral = offsets(side * .005 * lateral_hip, .013 * glute + .006 * upper_glute
                      - .007 * midline + .005 * erectors + .004 * latissimus)
    pairs = {
        "glute_volume": offsets(side * .005 * glute, .031 * glute),
        "glute_upper_fullness": offsets(depth=.020 * upper_glute),
        "hip_side_fullness": offsets(side * .023 * lateral_hip, .005 * lateral_hip),
        "lumbar_curve": offsets(depth=-.020 * midline),
        "lumbar_definition": offsets(depth=.014 * erectors),
        "lat_definition": offsets(side * .012 * latissimus, .010 * latissimus),
    }
    shapes = {f"{name}_{direction}": gain * delta for name, delta in pairs.items()
              for direction, gain in (("up", 1.0), ("down", -1.0))}
    for direction, gain in (("up", 1.0), ("down", -1.0)):
        # Redistribute projection above or below the neutral crest.
        shapes[f"glute_height_{direction}"] = offsets(depth=.032 * (lobe(glute_z + gain * .030) - glute))
    for direction, sign in (("left", 1.0), ("right", -1.0)):
        own_side = _ramp(0, .035, x * sign)
        shapes[f"posterior_hip_flex_{direction}"] = offsets(
            side * .009 * glute * own_side, -.010 * glute * own_side,
            .007 * glute * own_side)
    return neutral, shapes
