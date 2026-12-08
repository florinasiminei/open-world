"""Export vector shorelines and DN7C elevation contours for the OpenGlobe atlas."""

import argparse
import json
import struct
from collections import defaultdict
from pathlib import Path

import contourpy
import numpy as np
import rasterio
from rasterio.transform import from_bounds
from rasterio.warp import Resampling, reproject


def build(output, coastline, dem_paths):
    features = json.loads(coastline.read_text(encoding="utf-8"))["features"]
    shores = []
    for feature in features:
        geometry = feature["geometry"]
        lines = [geometry["coordinates"]] if geometry["type"] == "LineString" else geometry["coordinates"]
        for line in lines:
            shores.append([round(value, 5) for lon, lat in line for value in (lat, lon)])

    west, south, east, north = 24.40, 44.78, 24.89, 45.77
    width, height = 560, 1360
    transform = from_bounds(west, south, east, north, width, height)
    terrain = np.full((height, width), np.nan, np.float32)
    for filename in dem_paths:
        with rasterio.open(filename) as source:
            reproject(rasterio.band(source, 1), terrain, dst_transform=transform,
                      dst_crs="EPSG:4326", dst_nodata=np.nan, init_dest_nodata=False,
                      resampling=Resampling.bilinear)
    if not np.isfinite(terrain).all():
        raise ValueError("Both DN7C Copernicus tiles are required for continuous contours")
    longitude = west + (east - west) / width * (0.5 + np.arange(width))
    latitude = north - (north - south) / height * (0.5 + np.arange(height))
    contours = contourpy.contour_generator(x=longitude, y=latitude, z=terrain, chunk_size=56)

    # Geographic buckets keep the runtime projection local while panning.
    # Consecutive pieces share one endpoint; no triangulation or texture is needed.
    bands = defaultdict(list)
    for level in range(250, 2601, 50):
        for line in contours.lines(level):
            if len(line) < 4:
                continue
            for start in range(0, len(line) - 1, 40):
                part = line[start:start + 41]
                lon, lat = part.mean(axis=0)
                bucket = (int(lat * 20), int(lon * 20))
                points = np.round(part[:, ::-1] * 100000).astype(np.int32).ravel()
                bands[bucket].append([level, *points.tolist()])

    output.parent.mkdir(exist_ok=True, parents=True)
    output.write_text(json.dumps({"coastlines": shores}, separators=(",", ":")) + "\n", encoding="utf-8")
    contours_path = output.with_name("dn7c-contours.bin")
    with contours_path.open("wb") as file:
        file.write(struct.pack("<4sI", b"OVC1", len(bands)))
        file.write(bytes(16 * len(bands)))
        index = []
        for (lat, lon), lines in sorted(bands.items()):
            index.append((lat, lon, file.tell(), len(lines)))
            for level, *points in lines:
                file.write(struct.pack("<HH", level, len(points) // 2))
                file.write(np.asarray(points, dtype="<i4").tobytes())
        file.seek(8)
        for entry in index:
            file.write(struct.pack("<iiII", *entry))
    print(f"{len(shores)} coastlines, {len(bands)} terrain tiles, {contours_path.stat().st_size:,} contour bytes")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("coastline", type=Path)
    parser.add_argument("dem", type=Path, nargs=2)
    args = parser.parse_args()
    build(args.output, args.coastline, args.dem)
