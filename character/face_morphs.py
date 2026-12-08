"""Identity morphs for Traveler in the Blender source coordinates, in metres."""

from mathutils import Vector


def smooth(lo, hi, value):
    p = max(0.0, min(1.0, (value - lo) / (hi - lo)))
    return p * p * (3.0 - 2.0 * p)


def band(value, center, plateau, radius):
    return 1.0 - smooth(plateau, radius, abs(value - center))


def face_offsets(co):
    x, y, z = co
    front = -y
    lateral = abs(x)
    side = (1.0 if x >= 0.0 else -1.0) * smooth(0.0, 0.018, lateral)
    lower_face = smooth(0.012, 0.094, front)
    facial_surface = smooth(0.062, 0.106, front)

    # Eyeballs and eyelids share the same central influence around the eye bones.
    eye_x = lateral - 0.0319
    eye_z = z - 1.6860
    eye = (band(lateral, 0.0319, 0.0195, 0.036)
           * band(z, 1.6860, 0.020, 0.038)
           * band(front, 0.104, 0.021, 0.039))
    brow = (band(lateral, 0.036, 0.023, 0.055)
            * band(z, 1.704, 0.007, 0.024) * facial_surface)
    cheek = (band(lateral, 0.054, 0.012, 0.040)
             * band(z, 1.651, 0.010, 0.044) * lower_face)
    jaw = (band(lateral, 0.060, 0.019, 0.049)
           * band(z, 1.597, 0.010, 0.048) * smooth(-0.027, 0.065, front))
    chin = band(lateral, 0.012, 0.013, 0.048) * band(z, 1.578, 0.010, 0.038) * facial_surface
    nose_wing = band(lateral, 0.016, 0.010, 0.026) * band(z, 1.644, 0.010, 0.030) * facial_surface
    nose_tip = band(lateral, 0.0, 0.012, 0.032) * band(z, 1.650, 0.013, 0.035) * smooth(0.117, 0.142, front)
    bridge = band(lateral, 0.0, 0.009, 0.027) * band(z, 1.674, 0.008, 0.027) * smooth(0.119, 0.140, front)
    mouth = band(lateral, 0.0, 0.027, 0.051) * band(z, 1.614, 0.012, 0.033) * smooth(0.102, 0.126, front)
    lips = band(lateral, 0.0, 0.012, 0.035) * band(z, 1.614, 0.008, 0.022) * smooth(0.112, 0.131, front)
    ear = smooth(0.067, 0.089, lateral) * band(z, 1.650, 0.024, 0.061) * band(front, 0.015, 0.031, 0.069)

    return {
        "face_length": (0.0, 0.0, (z - 1.685) * 0.095 * smooth(1.480, 1.555, z)),
        "jaw_width": (side * jaw * 0.010, 0.0, 0.0),
        "cheekbone_height": (side * cheek * 0.002, -cheek * 0.0026, cheek * 0.007),
        "chin_projection": (0.0, -chin * 0.009, 0.0),
        "chin_width": (x * chin * 0.32, 0.0, 0.0),
        "eye_spacing": (side * eye * 0.0058, 0.0, 0.0),
        "eye_size": (side * eye_x * eye * 0.19, (y + 0.0940) * eye * 0.10, eye_z * eye * 0.23),
        "eye_tilt": (-side * eye_z * eye * 0.22, 0.0, eye_x * eye * 0.22),
        "eyebrow_height": (0.0, 0.0, brow * 0.007),
        "nose_width": (side * nose_wing * 0.0048, 0.0, 0.0),
        "nose_projection": (0.0, -nose_tip * 0.010, 0.0),
        "nose_bridge_depth": (0.0, -bridge * 0.0058, 0.0),
        "nose_tip_height": (0.0, 0.0, nose_tip * 0.005),
        "mouth_width": (x * mouth * 0.23, 0.0, 0.0),
        "mouth_height": (0.0, 0.0, mouth * 0.007),
        "lip_volume": (0.0, -lips * 0.0039, (z - 1.614) * lips * 0.24),
        "ear_size": (side * ear * 0.0045, (y + 0.015) * ear * 0.15, (z - 1.653) * ear * 0.21),
    }


def add_face_morphs(obj, reference_offset=None):
    if obj.name not in {"Body", "Hair"}:
        return
    offset = reference_offset if reference_offset is not None else Vector()
    base = obj.data.shape_keys.reference_key
    neutral = [face_offsets(point.co + offset) for point in base.data]
    fields = neutral[0].keys() if obj.name == "Body" else ["face_length"]
    for field in fields:
        key = obj.shape_key_add(name=field, from_mix=False)
        key.slider_min = -1.0
        for dst, point, offsets in zip(key.data, base.data, neutral, strict=True):
            dst.co = point.co + Vector(offsets[field])
    if obj.name == "Hair":
        return

    # Apply the same eye deformation to the closed eyelid. The runtime weights
    # these corrections by identity * blink, preserving the original blink rig.
    for side in ("Left", "Right"):
        blink = obj.data.shape_keys.key_blocks["eyeBlink" + side]
        for field in ("eye_size", "eye_tilt"):
            key = obj.shape_key_add(name=f"{field}_blink_{side.lower()}", from_mix=False)
            key.slider_min = -1.0
            for dst, point, closed, offsets in zip(key.data, base.data, blink.data, neutral, strict=True):
                if (closed.co - point.co).length_squared < 1e-12:
                    continue
                dst.co = point.co + Vector(face_offsets(closed.co + offset)[field]) - Vector(offsets[field])
