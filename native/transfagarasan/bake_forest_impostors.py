"""Bake shared views of the staged forest GLBs with an orthographic CPU rasterizer."""

import argparse
import io
import json
import struct
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.ndimage import distance_transform_edt, maximum_filter


from dn7c_forest_habitat import SPECIES
VIEW_WIDTH_IN_HEIGHTS = 1.14
VIEW_SIZE = 384
VIEW_COUNT = 8


def normalized(vectors):
    return vectors / np.maximum(np.linalg.norm(vectors, axis=-1, keepdims=True), 1e-8)


def read_parts(filename):
    data = filename.read_bytes()
    size = struct.unpack_from("<I", data, 12)[0]
    doc = json.loads(data[20:20 + size])
    binary = memoryview(data)[28 + size:]

    def accessor(index):
        desc = doc["accessors"][index]
        view = doc["bufferViews"][desc["bufferView"]]
        dtype = np.dtype({5121: "u1", 5123: "<u2", 5125: "<u4", 5126: "<f4"}[desc["componentType"]])
        channels = {"SCALAR": 1, "VEC2": 2, "VEC3": 3}[desc["type"]]
        return np.ndarray((desc["count"], channels), dtype, binary,
                          view.get("byteOffset", 0) + desc.get("byteOffset", 0),
                          (view.get("byteStride", channels * dtype.itemsize), dtype.itemsize))

    parts = []
    for node in doc["nodes"]:
        for primitive in doc["meshes"][node["mesh"]]["primitives"]:
            attributes = primitive["attributes"]
            scale = np.asarray(node.get("scale", [1, 1, 1]))
            mesh = accessor(attributes["POSITION"]) * scale + node.get("translation", [0, 0, 0])
            normals = normalized(accessor(attributes["NORMAL"]) / scale)
            material = doc["materials"][primitive["material"]]
            base_color = material["pbrMetallicRoughness"]["baseColorTexture"]
            texture = base_color["index"]
            image = doc["images"][doc["textures"][texture]["source"]]
            view = doc["bufferViews"][image["bufferView"]]
            start = view.get("byteOffset", 0)
            bitmap = Image.open(io.BytesIO(binary[start:start + view["byteLength"]])).convert("RGBA")
            leaf = material.get("alphaMode") == "MASK"
            transform = base_color.get("extensions", {}).get("KHR_texture_transform", {})
            uv = accessor(attributes["TEXCOORD_0"]) * transform.get("scale", [1, 1])
            angle = transform.get("rotation", 0.0)
            if angle:
                uv = uv @ np.array([[np.cos(angle), np.sin(angle)], [-np.sin(angle), np.cos(angle)]])
            uv += transform.get("offset", [0, 0])
            parts.append((mesh, normals, uv, accessor(primitive["indices"]).reshape(-1, 3),
                          np.asarray(bitmap), leaf, material.get("alphaCutoff", 0.5)))
    return parts


def render(parts, angle, bare, view_size):
    raster_size = view_size * 2
    direction = np.array([np.sin(angle), 0.0, np.cos(angle)])
    across = np.array([direction[2], 0.0, -direction[0]])
    depth = np.full((raster_size, raster_size), -np.inf)
    rgba = np.zeros((raster_size, raster_size, 4), dtype=np.uint8)
    foliage = np.zeros((raster_size, raster_size), dtype=np.uint8)
    normal_field = np.zeros((raster_size, raster_size, 3), dtype=np.float32)
    floor = min(part[0][:, 1].min() for part in parts)
    height = max(part[0][:, 1].max() for part in parts) - floor
    for mesh, normals, uv, faces, bitmap, leaf, cutoff in parts:
        if bare and leaf:
            continue
        screen = np.column_stack((mesh @ across / (height * VIEW_WIDTH_IN_HEIGHTS) + 0.5,
                                  0.985 - (mesh[:, 1] - floor) / height * 0.97)) * raster_size
        distance = mesh @ direction
        for face in faces:
            a, b, c = screen[face]
            begin = np.maximum(0, np.floor(np.min([a, b, c], axis=0)).astype(int))
            end = np.minimum(raster_size, np.ceil(np.max([a, b, c], axis=0)).astype(int))
            if np.any(end <= begin):
                continue
            u, v = b - a, c - a
            det = u[0] * v[1] - u[1] * v[0]
            if abs(det) < 1e-8:
                continue
            yy, xx = np.mgrid[begin[1]:end[1], begin[0]:end[0]]
            dx, dy = xx + 0.5 - a[0], yy + 0.5 - a[1]
            weights = np.array([0 * dx, (dx * v[1] - dy * v[0]) / det, (u[0] * dy - u[1] * dx) / det])
            weights[0] = 1.0 - weights[1] - weights[2]
            visible = np.min(weights, axis=0) >= 0.0
            z = np.einsum("i,ijk->jk", distance[face], weights)
            visible &= z > depth[yy, xx]
            if not np.any(visible):
                continue
            visible_weights = weights[:, visible]
            tex = (uv[face].T @ visible_weights).T % 1.0
            color = bitmap[(tex[:, 1] * bitmap.shape[0]).astype(int), (tex[:, 0] * bitmap.shape[1]).astype(int)]
            keep = color[:, 3] >= cutoff * 255 if leaf else np.ones(len(color), dtype=bool)
            y, x = yy[visible][keep], xx[visible][keep]
            depth[y, x] = z[visible][keep]
            rgba[y, x, :3] = color[keep, :3]
            rgba[y, x, 3] = 255
            foliage[y, x] = 255 if leaf else 0
            face_normal = normalized((normals[face].T @ visible_weights[:, keep]).T)
            if leaf:
                face_normal = np.where((face_normal @ direction)[:, None] < 0.0, -face_normal, face_normal)
            normal_field[y, x] = face_normal

    def downsample(values):
        return values.reshape(view_size, 2, view_size, 2, *values.shape[2:]).sum(axis=(1, 3))

    covered = rgba[..., 3] != 0
    coverage = downsample(covered.astype(np.float32))
    count = np.maximum(coverage, 1.0)
    color = np.rint(downsample(rgba[..., :3]) / count[..., None]).astype(np.uint8)
    fraction = np.rint(downsample(foliage) / count).astype(np.uint8)
    farthest = maximum_filter(depth, size=47)
    shelter = np.zeros_like(depth)
    shelter[covered] = np.clip((farthest[covered] - depth[covered]) / (height * 0.29), 0.0, 1.0)
    light = np.rint(255.0 * (1.0 - 0.52 * downsample(shelter) / count)).astype(np.uint8)
    normals = np.rint((normalized(downsample(normal_field)) * 0.5 + 0.5) * 255).astype(np.uint8)
    transparent = coverage == 0
    nearest = distance_transform_edt(transparent, return_distances=False, return_indices=True)
    nearest_pixel = nearest[0][transparent], nearest[1][transparent]
    for layer in (color, fraction, normals, light):
        layer[transparent] = layer[nearest_pixel]
    rgba = np.dstack((color, np.rint(coverage * 63.75).astype(np.uint8)))
    lighting = np.dstack((normals, light))
    return Image.fromarray(rgba), Image.fromarray(fraction), Image.fromarray(lighting)


def bake(directory, species_list):
    for species in species_list:
        evergreen = species in ("norway-spruce", "silver-fir")
        parts = read_parts(directory / f"{species}-1.glb")
        atlas = Image.new("RGBA", (VIEW_COUNT * VIEW_SIZE, (1 if evergreen else 2) * VIEW_SIZE))
        lighting = Image.new("RGBA", atlas.size)
        leaf_mask = Image.new("L", (VIEW_COUNT * VIEW_SIZE, VIEW_SIZE)) if not evergreen else None
        for view in range(VIEW_COUNT):
            angle = 0.18 + view * 2.0 * np.pi / VIEW_COUNT
            full, foliage, full_lighting = render(parts, angle, False, VIEW_SIZE)
            atlas.paste(full, (view * VIEW_SIZE, 0))
            lighting.paste(full_lighting, (view * VIEW_SIZE, 0))
            if not evergreen:
                leaf_mask.paste(foliage, (view * VIEW_SIZE, 0))
                bare, _, bare_lighting = render(parts, angle, True, VIEW_SIZE)
                atlas.paste(bare, (view * VIEW_SIZE, VIEW_SIZE))
                lighting.paste(bare_lighting, (view * VIEW_SIZE, VIEW_SIZE))
        atlas.save(directory / f"{species}-impostor.png")
        lighting.save(directory / f"{species}-impostor-lighting.png")
        if leaf_mask is not None:
            leaf_mask.save(directory / f"{species}-impostor-leaf-mask.png")
            atlas.crop((0, VIEW_SIZE, atlas.width, VIEW_SIZE * 2)).save(directory / f"{species}-reflection-winter.png")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("--species", choices=SPECIES, action="append")
    args = parser.parse_args()
    bake(args.directory, args.species or SPECIES)
