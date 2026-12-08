"""Bake terrain horizons above the DN7C forest for stable distant sunlight."""

import argparse
import json
import math
from pathlib import Path

import numpy as np
import rasterio
from PIL import Image
from rasterio.enums import Resampling
from rasterio.transform import from_origin
from rasterio.warp import reproject


STEP = 72.0
MARGIN_PIXELS = 96
DIRECTIONS = 16
OBSERVER_HEIGHT_M = 12.0
ANGLE_MIN, ANGLE_MAX = -0.16, 1.26


def project_height(bounds, origin, tiles):
    east, north = origin
    west, top, width, height = bounds
    pad = MARGIN_PIXELS
    transform = from_origin(east + west - STEP * pad, north - top + STEP * pad, STEP, STEP)
    terrain = np.full((height + 2 * pad, width + 2 * pad), np.nan, dtype=np.float32)
    for tile in tiles:
        with rasterio.open(tile) as source:
            result = np.full_like(terrain, np.nan)
            reproject(rasterio.band(source, 1), result, dst_transform=transform,
                      dst_crs="EPSG:32635", resampling=Resampling.bilinear, dst_nodata=np.nan)
            valid = np.isfinite(result)
            terrain[valid] = result[valid]
    return terrain


def build(cover, output, tiles):
    reference = json.loads(cover.read_text(encoding="utf-8-sig"))
    west, top, span_x, span_z = reference["bounds_m"]
    width, height = math.ceil(span_x / STEP), math.ceil(span_z / STEP)
    origin = reference["origin_utm35n"]
    terrain = project_height((west, top, width, height), origin, tiles)
    pad = MARGIN_PIXELS
    base = terrain[pad:pad + height, pad:pad + width] + OBSERVER_HEIGHT_M
    channels = []
    radii = [*range(1, 21), *range(22, 49, 2), *range(52, 97, 4)]
    for direction in range(DIRECTIONS):
        azimuth = direction * math.tau / DIRECTIONS
        x, z = math.sin(azimuth), math.cos(azimuth)
        horizon = np.full((height, width), math.tan(ANGLE_MIN), dtype=np.float32)
        steps = {(round(x * radius), round(z * radius)) for radius in radii}
        for dx, dz in steps:
            distance = STEP * math.hypot(dx, dz)
            shifted = terrain[pad + dz:pad + dz + height, pad + dx:pad + dx + width]
            np.fmax(horizon, (shifted - base) / distance, out=horizon)
        angles = np.arctan(horizon)
        channels.append(np.uint8(np.rint(np.clip((angles - ANGLE_MIN) / (ANGLE_MAX - ANGLE_MIN), 0.0, 1.0) * 255.0)))
    output.parent.mkdir(parents=True, exist_ok=True)
    for group in range(DIRECTIONS // 4):
        Image.fromarray(np.stack(channels[group * 4:group * 4 + 4], axis=-1)).save(
            output.with_name(f"{output.name}-{group}.png"))
    output.with_suffix(".json").write_text(json.dumps({
        "origin_utm35n": origin, "bounds_m": [west, top, width * STEP, height * STEP],
        "observer_height_m": OBSERVER_HEIGHT_M, "angle_range_rad": [ANGLE_MIN, ANGLE_MAX],
        "directions": DIRECTIONS, "source": "Copernicus GLO-30",
    }, indent=2) + "\n", encoding="utf-8")
    print(f"Forest horizon {width}×{height}, {DIRECTIONS} azimuths, {STEP:g} m per sample")


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("land_cover", type=Path)
    cli.add_argument("output_prefix", type=Path)
    cli.add_argument("dem", nargs="+", type=Path)
    args = cli.parse_args()
    build(args.land_cover, args.output_prefix, args.dem)
