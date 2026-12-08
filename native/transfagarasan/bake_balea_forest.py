"""Bake fixed tree locations from ESA WorldCover and the driveable DN7C terrain."""

import argparse
import csv
import json
from pathlib import Path

import numpy as np
import rasterio
from rasterio.enums import Resampling
from rasterio.warp import reproject, transform_bounds
from scipy.ndimage import gaussian_filter
from scipy.spatial import cKDTree

from dn7c_forest_habitat import HEIGHTS_M, SPECIES, species_at

BOUNDS = (24.592, 45.619, 24.627, 45.647)  # lon/lat, lower cable station and forest above it
CELL_M = 10
TILE_M = 96


def terrain_triangles(path, box):
    vertices = [None]
    triangles = []
    low, high = box
    with path.open(encoding="ascii") as source:
        for line in source:
            if line.startswith("v "):
                vertices.append(tuple(map(float, line.split()[1:])))
            elif line.startswith("f "):
                tri = [vertices[int(s.split("/")[0])] for s in line.split()[1:]]
                if all(min(p[axis] for p in tri) <= high[i] and max(p[axis] for p in tri) >= low[i]
                       for i, axis in enumerate((0, 2))):
                    triangles.append(tri)
    return np.asarray(triangles, dtype=float)


def ground_at(points, triangles, tree=None, max_faces=24):
    if tree is None:
        tree = cKDTree(triangles[:, :, [0, 2]].mean(axis=1))
    _, indices = tree.query(points, k=min(max_faces, len(triangles)))
    faces = triangles[indices]
    a, b, c = np.moveaxis(faces, 1 + indices.ndim - 1, 0)
    ab, ac = b - a, c - a
    x, z = (points[:, None] - a[:, :, [0, 2]]).transpose(2, 0, 1)
    determinant = ab[..., 0] * ac[..., 2] - ab[..., 2] * ac[..., 0]
    valid = np.abs(determinant) > 1e-8
    divisor = np.where(valid, determinant, 1.0)
    u = (x * ac[..., 2] - z * ac[..., 0]) / divisor
    v = (z * ab[..., 0] - x * ab[..., 2]) / divisor
    inside = valid & (u >= -1e-5) & (v >= -1e-5) & (u + v <= 1.00001)
    y = a[..., 1] + u * ab[..., 1] + v * ac[..., 1]
    return np.max(np.where(inside, y, -np.inf), axis=1)


def read_grid(filename, transform, crs, shape):
    grid = np.zeros(shape, dtype=np.uint8)
    with rasterio.open(filename) as source:
        reproject(rasterio.band(source, 1), grid, dst_transform=transform,
                  dst_crs=crs, dst_nodata=0, resampling=Resampling.nearest)
    return grid


def build(worldcover, sector_dir, output, canopy_density=None, leaf_type=None):
    sector = json.loads((sector_dir / "sector.json").read_text(encoding="utf-8-sig"))
    east, north, datum = sector["utm_origin_east_north_elevation"]
    crs = "EPSG:32635"
    west, south, right, top = transform_bounds("EPSG:4326", crs, *BOUNDS)
    width = int(np.ceil((right - west) / CELL_M))
    height = int(np.ceil((top - south) / CELL_M))
    transform = rasterio.transform.from_origin(west, top, CELL_M, CELL_M)
    classes = read_grid(worldcover, transform, crs, (height, width))
    forest = classes == 10
    density = gaussian_filter(forest.astype(float), 1.2)
    if canopy_density is not None:
        measured = read_grid(canopy_density, transform, crs, forest.shape)
        density = np.where(measured <= 100, measured * 0.01, density)
    leaf = read_grid(leaf_type, transform, crs, forest.shape) if leaf_type else np.zeros(forest.shape, np.uint8)
    rng = np.random.default_rng(86401)
    # One deterministic candidate in each measured tree-cover cell.
    ys, xs = np.where(forest & (rng.random(forest.shape) < 0.27 + 0.49 * density))
    points = np.column_stack((west - east + (xs + 0.5) * CELL_M, north - top + (ys + 0.5) * CELL_M))
    points += rng.uniform(-3.8, 3.8, points.shape)
    with (sector_dir / "dn7c.csv").open(newline="", encoding="utf-8-sig") as route_file:
        route = np.array([(float(r["east_m"]), -float(r["north_m"]), float(r["station_m"]),
                           float(r["latitude"]), float(r["longitude"])) for r in csv.DictReader(route_file)])
    distance, _ = cKDTree(route[:, :2]).query(points)
    keep = distance > 9.0
    points, xs, ys = points[keep], xs[keep], ys[keep]
    triangles = terrain_triangles(sector_dir / "terrain.obj", (points.min(axis=0), points.max(axis=0)))
    y = ground_at(points, triangles)
    valid = np.isfinite(y)
    points, xs, ys, y = points[valid], xs[valid], ys[valid], y[valid]
    alt = y + datum
    species = species_at(points, alt, rng, leaf[ys, xs])
    stature = HEIGHTS_M[species] * 1.065
    canopy_stand = 1.0 + 0.10 * np.sin(points[:, 0] * 0.013 + points[:, 1] * 0.010)
    timberline = 1.0 - 0.51 * np.clip((alt - 1530.0) / 320.0, 0.0, 1.0)
    stature *= rng.uniform(0.74, 1.23, len(y)) * timberline * canopy_stand
    variation = rng.uniform(0.82, 1.17, len(y)) * np.choose(species, [0.96, 1.10, 0.90, 0.96, 1.02])
    phase = rng.random(len(y))
    tiles = {}
    for (x, z), floor, kind, tree_height, spread, timing in zip(points, y, species, stature, variation, phase):
        tx, tz = int(np.floor(x / TILE_M)) * TILE_M, int(np.floor(z / TILE_M)) * TILE_M
        tile = tiles.setdefault((tx, tz), [])
        tile.extend((round(x - tx, 2), round(floor - 0.06, 2), round(z - tz, 2), int(kind),
                     round(tree_height, 2), round(spread, 3), round(timing, 3)))
    anchor = np.argmin(((route[:, 3:5] - [45.63647, 24.60731]) * [1.0, 0.70]) ** 2 @ np.ones(2))
    data = {"source": "ESA WorldCover 2021 v200", "tree_cover_resolution_m": CELL_M,
            "species": SPECIES, "elevation_origin_m": datum,
            "origin_utm35n": [east, north], "has_copernicus_density": canopy_density is not None,
            "has_copernicus_leaf_type": leaf_type is not None,
            "bounds": [west - east, north - top, right - east, north - south],
            "anchor_m": float(route[anchor, 2]),
            "tiles": [[x, z, values] for (x, z), values in sorted(tiles.items())]}
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(data, separators=(",", ":")) + "\n", encoding="utf-8")
    print(f"{len(y)} trees in {len(tiles)} tiles; road access {route[anchor, 2]:.2f} m")
    print(dict(zip(SPECIES, np.bincount(species, minlength=len(SPECIES)).tolist())))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("worldcover", type=Path)
    parser.add_argument("sector", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--canopy-density", type=Path)
    parser.add_argument("--leaf-type", type=Path)
    args = parser.parse_args()
    build(args.worldcover, args.sector, args.output, args.canopy_density, args.leaf_type)
