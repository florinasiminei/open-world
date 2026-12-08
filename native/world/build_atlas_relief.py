"""Convert the DN7C Copernicus source tiles into the atlas's local relief layer."""

import argparse
import json
from pathlib import Path

import numpy as np
import rasterio
from PIL import Image
from rasterio.transform import from_bounds
from rasterio.warp import Resampling, reproject
from scipy.ndimage import gaussian_filter


def build(tiles, output):
    west, south, east, north = 24.0, 44.0, 25.0, 46.0
    width, height = 2200, 4600
    transform = from_bounds(west, south, east, north, width, height)
    samples = np.full((height, width), np.nan, dtype=np.float32)
    for path in tiles:
        with rasterio.open(path) as source:
            reproject(rasterio.band(source, 1), samples, dst_transform=transform,
                      dst_crs="EPSG:4326", dst_nodata=np.nan, init_dest_nodata=False,
                      resampling=Resampling.bilinear)
    if not np.isfinite(samples).all():
        raise ValueError("The atlas region requires both E024 Copernicus tiles at N44 and N45")

    relief = gaussian_filter(samples, 0.75)
    step_n = 111132.0 * (north - south) / height
    step_e = 111320.0 * np.cos(np.deg2rad(0.5 * (north + south))) * (east - west) / width
    south_slope, east_slope = np.gradient(relief, step_n, step_e)
    normals = np.sqrt(1.0 + east_slope ** 2 + south_slope ** 2)
    light = np.clip((0.72 + 0.45 * east_slope + 0.53 * south_slope) / normals, 0.0, 1.0)
    lighting = (0.57 + light * 0.49)[..., None]
    breaks = (90, 400, 900, 1550, 1950, 2580)
    palette = np.asarray([(114, 132, 91), (104, 124, 81), (79, 104, 69),
                          (109, 124, 85), (139, 137, 106), (162, 157, 145)])
    colors = np.stack([np.interp(relief, breaks, channel) for channel in palette.T], axis=-1)
    output.mkdir(parents=True, exist_ok=True)
    Image.fromarray(np.rint(colors * lighting).astype(np.uint8)).save(
        output / "dn7c-relief.jpg", quality=89, subsampling=0, optimize=True)
    (output / "dn7c-relief.json").write_text(json.dumps({
        "bounds_west_south_east_north": [west, south, east, north],
        "source": "Copernicus GLO-30, N44/E024 and N45/E024",
    }, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("tiles", nargs=2, type=Path)
    args = parser.parse_args()
    build(args.tiles, args.output)
