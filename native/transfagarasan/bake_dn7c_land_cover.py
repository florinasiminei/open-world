"""Bake registered ESA WorldCover classes in the local metric frame of a route."""

import argparse
import json
from pathlib import Path

import numpy as np
import rasterio
from PIL import Image
from rasterio.crs import CRS
from rasterio.enums import Resampling
from rasterio.transform import from_origin
from rasterio.warp import reproject

DEFAULT_PROFILE = Path(__file__).parent / "source" / "DN7C-worldcover.json"
SOURCE = "ESA WorldCover 2021 v200, CC BY 4.0, doi:10.5281/zenodo.7254221"
LAYERS = {
    "land": (("tree_cover", 10), ("cropland", 40), ("built_up", 50)),
    "habitat": (("bare_sparse", 60), ("shrubland", 20), ("tree_cover", 10)),
}


def bake(sector, output, tiles, *, profile=DEFAULT_PROFILE, layer="land", stations=None):
    metadata = json.loads((sector / "sector.json").read_text(encoding="utf-8-sig"))
    crs = CRS.from_user_input(metadata.get("projected_crs", "EPSG:32635"))
    if not crs.is_projected or not np.isclose(crs.linear_units_factor[1], 1.0):
        raise ValueError("The route projection must use metres")
    origin = metadata.get("projected_origin_east_north_elevation", metadata.get("utm_origin_east_north_elevation"))
    east, north, _ = origin
    settings = json.loads(profile.read_text(encoding="utf-8-sig"))[layer]
    step, margin = float(settings["resolution_m"]), float(settings["margin_m"])
    if not np.all(np.isfinite([step, margin])) or step <= 0 or margin < 0:
        raise ValueError("Invalid WorldCover resolution or margin")
    axis = np.genfromtxt(sector / metadata.get("route_csv", "dn7c.csv"), delimiter=",",
                         names=True, usecols=("station_m", "east_m", "north_m"), ndmin=1)
    window = stations if stations is not None else settings.get("station_range_m")
    if window is not None:
        low, high = window
        if not low < high:
            raise ValueError("Station range must increase")
        axis = axis[(axis["station_m"] >= low) & (axis["station_m"] <= high)]
    if not len(axis):
        raise ValueError("No route samples in the selected footprint")
    xz = np.column_stack((axis["east_m"], -axis["north_m"]))
    west, top = np.floor((xz.min(axis=0) - margin) / step) * step
    # Pixel bins are half-open. Include a point exactly on the last grid line.
    width, height = np.maximum(np.ceil((xz.max(axis=0) + margin - (west, top)) / step),
                               np.floor((xz.max(axis=0) - (west, top)) / step) + 1).astype(int)
    transform = from_origin(east + west, north - top, step, step)
    cover = np.zeros((height, width), dtype=np.uint8)
    for tile in tiles:
        with rasterio.open(tile) as dataset:
            if dataset.crs is None:
                raise ValueError(f"Missing CRS for {tile}")
            result = np.zeros_like(cover)
            reproject(rasterio.band(dataset, 1), result, dst_transform=transform,
                      dst_crs=crs, src_nodata=dataset.nodata if dataset.nodata is not None else 0,
                      dst_nodata=0, resampling=Resampling.mode)
            cover[result != 0] = result[result != 0]
    col, row = np.floor((xz - (west, top)) / step).astype(int).T
    if np.any(cover[row, col] == 0):
        raise ValueError("WorldCover has missing coverage on the selected centerline")

    classes = LAYERS[layer]
    # RGB is the existing material mask; alpha is data, never opacity. 0 is nodata.
    channels = [(cover == value).astype(np.uint8) * 255 for _, value in classes]
    atlas = np.stack([*channels, cover], axis=-1)
    descriptor = {
        "origin_east_north": [east, north], "projected_crs": crs.to_string(),
        "bounds_m": [west, top, width * step, height * step], "resolution_m": step,
        "channels": [name for name, _ in classes], "alpha": "worldcover_class",
        "source": SOURCE, "source_tiles": [tile.name for tile in tiles],
        "station_range_m": [float(axis["station_m"][0]), float(axis["station_m"][-1])],
    }
    if crs.to_epsg() == 32635:
        descriptor["origin_utm35n"] = [east, north]
    output.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray(atlas).save(output)
    output.with_suffix(".json").write_text(json.dumps(descriptor, indent=2) + "\n", encoding="utf-8")
    print(f"{layer}: {width} x {height} at {step:g} m, {np.count_nonzero(cover)} classified cells")


def bake_alpine(sector, output, tiles):
    bake(sector, output, tiles, layer="habitat")


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("sector", type=Path)
    cli.add_argument("output", type=Path)
    cli.add_argument("tiles", nargs="+", type=Path)
    cli.add_argument("--alpine", action="store_true", help="Export the detailed habitat layer")
    cli.add_argument("--profile", type=Path, default=DEFAULT_PROFILE)
    cli.add_argument("--stations", type=float, nargs=2, metavar=("START_M", "END_M"))
    args = cli.parse_args()
    bake(args.sector, args.output, args.tiles, profile=args.profile,
         layer="habitat" if args.alpine else "land", stations=args.stations)
