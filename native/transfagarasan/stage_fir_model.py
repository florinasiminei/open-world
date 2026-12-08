"""Stage the bundled CC0 fir mesh with its trunk centered at the origin."""

import argparse
import io
import json
import struct
from pathlib import Path

import numpy as np
from PIL import Image


def crown_geometry():
    rng = np.random.default_rng(24719)
    points, normals, coords, triangles = [], [], [], []
    cutout = np.array([[155 / 512, 398 / 512], [325 / 512, 398 / 512],
                       [155 / 512, 204 / 512], [325 / 512, 204 / 512]])

    def card(start, tip, across, breadth):
        direction = tip - start
        normal = np.cross(across, direction)
        normal /= np.linalg.norm(normal)
        offset = across * breadth
        base = len(points)
        points.extend((start - offset, start + offset, tip - offset, tip + offset))
        normals.extend([normal] * 4)
        coords.extend(cutout)
        triangles.extend((base, base + 1, base + 2, base + 1, base + 3, base + 2))

    for level in range(13):
        height = 4.35 + level * 0.79
        scale = np.interp(level, [0, 3, 10, 12], [0.83, 1.0, 0.44, 0.19])
        branches = 7 if level < 8 else 5
        for i in range(branches):
            azimuth = (i / branches + level * 0.082) * np.pi * 2 + rng.uniform(-0.15, 0.15)
            along = np.array([np.cos(azimuth), 0.0, np.sin(azimuth)])
            side = np.array([-along[2], 0.0, along[0]])
            radius = 3.75 * scale * rng.uniform(0.82, 1.17)
            root = np.array([0.0, height + rng.uniform(-0.20, 0.20), 0.0])
            for position in (0.32, 0.57, 0.77):
                start = root + along * radius * (position - 0.20)
                for sign in (-1, 1):
                    tip = root + along * radius * (position + 0.20) + side * sign * radius * 0.22
                    tip[1] += radius * rng.uniform(-0.04, 0.17)
                    across = side * 0.67 + np.array([0.0, sign * 0.74, 0.0])
                    card(start, tip, across, radius * 0.19)
            tip = root + along * radius
            tip[1] += 0.34 * radius
            card(root + along * radius * 0.58, tip, side * 0.42 + np.array([0.0, 0.91, 0.0]), radius * 0.175)
    for azimuth in (0.0, np.pi / 2):
        side = np.array([np.cos(azimuth), 0.0, np.sin(azimuth)])
        card(np.array([0.0, 13.41, 0.0]), np.array([0.0, 14.85, 0.0]), side, 0.60)
    return points, normals, coords, triangles


def stage(source, needles, output):
    data = source.read_bytes()
    size = struct.unpack_from("<I", data, 12)[0]
    doc = json.loads(data[20:20 + size])
    binary = bytearray(data[28 + size:])
    node, = doc["nodes"]
    node["translation"] = [0.0, 0.0, 0.0]
    node["name"] = "fir_trunk_and_needles"
    mesh = doc["meshes"][node["mesh"]]
    mesh["primitives"] = [p for p in mesh["primitives"]
                          if doc["materials"][p["material"]].get("alphaMode") != "BLEND"]

    def append_view(raw, target=None):
        binary.extend(b"\0" * (-len(binary) % 4))
        view = {"buffer": 0, "byteOffset": len(binary), "byteLength": len(raw)}
        if target is not None:
            view["target"] = target
        doc["bufferViews"].append(view)
        binary.extend(raw)
        return len(doc["bufferViews"]) - 1

    def accessor(values, shape, dtype, code, target, limits=False):
        array = np.asarray(values, dtype=dtype)
        desc = {"bufferView": append_view(array.tobytes(), target), "componentType": code,
                "count": len(array), "type": shape}
        if limits:
            desc.update(min=array.min(axis=0).tolist(), max=array.max(axis=0).tolist())
        doc["accessors"].append(desc)
        return len(doc["accessors"]) - 1

    points, normals, coords, triangles = crown_geometry()
    texture_file = io.BytesIO()
    with Image.open(needles) as bitmap:
        bitmap.convert("RGBA").save(texture_file, format="PNG")
    doc["images"].append({"mimeType": "image/png", "bufferView": append_view(texture_file.getvalue()), "name": "fir_green_needles"})
    doc["textures"].append({"source": len(doc["images"]) - 1, "sampler": 0})
    doc["materials"].append({"name": "fir_regular_needles", "alphaMode": "MASK", "alphaCutoff": 0.33,
                             "doubleSided": True, "pbrMetallicRoughness": {"metallicFactor": 0,
                             "roughnessFactor": 0.86, "baseColorTexture": {"index": len(doc["textures"]) - 1}}})
    mesh["primitives"].append({"material": len(doc["materials"]) - 1, "indices": accessor(triangles, "SCALAR", "<u2", 5123, 34963),
                               "attributes": {"POSITION": accessor(points, "VEC3", "<f4", 5126, 34962, limits=True),
                                              "NORMAL": accessor(normals, "VEC3", "<f4", 5126, 34962),
                                              "TEXCOORD_0": accessor(coords, "VEC2", "<f4", 5126, 34962)}})
    binary.extend(b"\0" * (-len(binary) % 4))
    doc["buffers"][0]["byteLength"] = len(binary)
    updated = json.dumps(doc, separators=(",", ":")).encode()
    updated += b" " * (-len(updated) % 4)
    output.write_bytes(struct.pack("<4sIIII", b"glTF", 2, 28 + len(updated) + len(binary),
                                   len(updated), 0x4E4F534A) + updated
                       + struct.pack("<II", len(binary), 0x004E4942) + binary)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("needles", type=Path, help="Fir Tree 01 twig diffuse with the separate alpha map applied")
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    stage(args.source, args.needles, args.output)
