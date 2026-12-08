"""Bake impostor placements along the DN7C from the land-cover raster and drive terrain."""

import argparse
import json
from pathlib import Path

import numpy as np
from PIL import Image
import rasterio
from rasterio.enums import Resampling
from rasterio.transform import from_origin
from rasterio.warp import reproject
from scipy.ndimage import gaussian_filter
from scipy.spatial import cKDTree

from bake_balea_forest import ground_at, terrain_triangles
from dn7c_forest_habitat import HEIGHTS_M, SPECIES, species_at


ROOT = Path(__file__).resolve().parents[2]
TILE_M = 384
RECORD_SIZE = 7
REACH_M = 4050.0
ROAD_MARGIN_M = 42.0


def load_cover(path):
    meta = json.loads(path.with_suffix(".json").read_text(encoding="utf-8-sig"))
    with Image.open(path) as image:
        mask = np.array(image.getchannel("R")) >= 128
    bounds = np.asarray(meta["bounds_m"])
    step = bounds[2:] / np.array(mask.shape[::-1])
    return meta, mask, bounds, step


def projected_raster(path, meta, mask, bounds, step):
    dst = np.full(mask.shape, np.nan, dtype=np.float32)
    if path:
        east, north = meta["origin_utm35n"]
        with rasterio.open(path) as dataset:
            reproject(rasterio.band(dataset, 1), dst,
                      dst_transform=from_origin(east + bounds[0], north - bounds[1], *step),
                      dst_crs="EPSG:32635", dst_nodata=np.nan, resampling=Resampling.average)
    return dst


def bake(sector, cover_path, output, height_map, density_map):
    meta, forest, bounds, step = load_cover(cover_path)
    datum = json.loads((sector / "sector.json").read_text(encoding="utf-8-sig"))["utm_origin_east_north_elevation"]
    if not np.allclose(meta["origin_utm35n"], datum[:2], atol=0.01, rtol=0.0):
        raise ValueError("Forest raster and terrain use different origins")
    route = np.loadtxt(sector / "dn7c.csv", delimiter=",", skiprows=1, usecols=(3, 4))
    route[:, 1] *= -1.0
    centerline = cKDTree(route)
    detailed = json.loads((output.parent / "placement.json").read_text(encoding="utf-8-sig"))
    lo_x, lo_z, hi_x, hi_z = detailed["bounds"]
    z, x = np.where(forest)
    cells = bounds[:2] + (np.column_stack((x, z)) + 0.5) * step
    distance, _ = centerline.query(cells, workers=4)
    keep = (distance < REACH_M) & (distance > ROAD_MARGIN_M)
    x, z, cells, distance = x[keep], z[keep], cells[keep], distance[keep]
    canopy = gaussian_filter(forest.astype(np.float32), 1.15)[z, x]
    measured = projected_raster(density_map, meta, forest, bounds, step)[z, x]
    canopy = np.where((measured >= 0.0) & (measured <= 100.0), measured * 0.01, canopy)
    measured_height = projected_raster(height_map, meta, forest, bounds, step)[z, x]
    rng = np.random.default_rng(86417)
    # Far patches use fewer silhouettes per cell. Tree heights remain in metres.
    expectation = (0.50 + 2.45 * canopy) * np.interp(distance, [400.0, 1350.0, 3400.0, REACH_M], [1.0, 0.83, 0.51, 0.33])
    count = np.floor(expectation + rng.random(len(cells))).astype(int)
    points = np.repeat(cells, count, axis=0)
    heights = np.repeat(measured_height, count)
    offsets = np.array([[-0.24, -0.21], [0.23, -0.19], [-0.06, 0.28], [0.26, 0.21]])
    slots = np.arange(len(points)) - np.repeat(np.cumsum(count) - count, count)
    points += (offsets[slots] + rng.uniform(-0.15, 0.15, points.shape)) * step
    road_distance, _ = centerline.query(points, workers=4)
    detailed_bounds = ((lo_x <= points[:, 0]) & (points[:, 0] < hi_x)
                       & (lo_z <= points[:, 1]) & (points[:, 1] < hi_z))
    valid = ~detailed_bounds & (road_distance > ROAD_MARGIN_M)
    points, heights = points[valid], heights[valid]
    area = (points.min(axis=0), points.max(axis=0))
    triangles = np.concatenate([terrain_triangles(sector / name, area) for name in ("terrain.obj", "landscape.obj")])
    tree = cKDTree(triangles[:, :, [0, 2]].mean(axis=1))
    ground = np.empty(len(points))
    for begin in range(0, len(points), 8192):
        end = begin + 8192
        ground[begin:end] = ground_at(points[begin:end], triangles, tree)
    missing = ~np.isfinite(ground)
    if missing.any():
        ground[missing] = ground_at(points[missing], triangles, tree, max_faces=64)
    altitude = ground + datum[2]
    valid = np.isfinite(altitude) & (altitude < 1890.0)
    points, ground, altitude, heights = points[valid], ground[valid], altitude[valid], heights[valid]
    species = species_at(points, altitude, rng)
    stature = HEIGHTS_M[species]
    timberline = np.interp(altitude, [300, 1490, 1820, 1890], [0.86, 1.0, 0.45, 0.27])
    measured = (heights >= 3.0) & (heights <= 62.0)
    stature = np.where(measured, heights, stature * timberline) * rng.uniform(0.82, 1.16, len(points))
    spread = rng.uniform(0.78, 1.19, len(points)) * np.choose(species, [0.95, 1.10, 0.88, 0.97, 1.02])
    phase = rng.random(len(points))
    keys = np.floor(points / TILE_M).astype(np.int32)
    order = np.lexsort((keys[:, 1], keys[:, 0]))
    boundary = np.r_[0, np.flatnonzero(np.any(np.diff(keys[order], axis=0), axis=1)) + 1, len(points)]
    output.parent.mkdir(parents=True, exist_ok=True)
    index = []
    with output.open("wb") as file:
        for start, end in zip(boundary, boundary[1:]):
            ids = order[start:end]
            key = keys[ids[0]]
            xy = points[ids] - key * TILE_M
            roots, tall = ground[ids] - 0.16, stature[ids]
            records = np.column_stack((xy[:, 0], roots, xy[:, 1], species[ids], tall, spread[ids], phase[ids]))
            index.append([*map(int, key), int(start), int(end - start), round(float(roots.min()), 2),
                          round(float((roots + tall).max()), 2)])
            records.astype("<f4").tofile(file)
    output.with_suffix(".json").write_text(json.dumps({
        "version": 1, "origin": datum, "tile_m": TILE_M, "record_floats": RECORD_SIZE,
        "source": meta["source"], "height_source": ("ETH Global Canopy Height 2020" if height_map and measured.any()
                                                    else "Habitat and altitude estimate"),
        "height_measured_trees": int(measured.sum()), "trees": len(points), "tiles": index,
        "species": SPECIES,
    }, separators=(",", ":")) + "\n", encoding="utf-8")
    print(f"{len(points):,} impostors in {len(index):,} tiles; {int(measured.sum()):,} with reference canopy height.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--sector", type=Path, default=ROOT / "build/DN7C")
    parser.add_argument("--cover", type=Path, default=ROOT / "assets/world/terrain-scans/dn7c-land-cover.png")
    parser.add_argument("--output", type=Path, default=ROOT / "assets/world/vegetation/balea-forest/dn7c-canopy.bin")
    parser.add_argument("--height-map", type=Path)
    parser.add_argument("--density-map", type=Path)
    args = parser.parse_args()
    bake(args.sector, args.cover, args.output, args.height_map, args.density_map)
