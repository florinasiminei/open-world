"""Compare mapped woodland and instantiated trees by DN7C sector, bearing and distance."""

import argparse
import csv
import json
from pathlib import Path

import numpy as np

from bake_dn7c_forest import ROOT, RECORD_SIZE, load_cover, projected_raster


BEARINGS = (("înainte", 0), ("dreapta", 90), ("înapoi", 180), ("stânga", 270))
RINGS = ((45, 300), (300, 900), (900, 2200), (2200, 3900))


def build_grid(package, shape, bounds, step):
    manifest = json.loads(package.with_suffix(".json").read_text(encoding="utf-8-sig"))
    if manifest["record_floats"] != RECORD_SIZE:
        raise ValueError("Unexpected canopy record format")
    tiled = np.fromfile(package, dtype="<f4").reshape(-1, RECORD_SIZE)
    if len(tiled) != manifest["trees"]:
        raise ValueError("Canopy manifest and data have different lengths")
    counts = np.zeros(shape, np.uint16)
    summed_height = np.zeros(shape, np.float32)

    def add(records, corner):
        xz = records[:, [0, 2]] + corner
        x, z = np.floor((xz - bounds[:2]) / step).astype(int).T
        keep = (x >= 0) & (x < shape[1]) & (z >= 0) & (z < shape[0])
        indices = z[keep], x[keep]
        np.add.at(counts, indices, 1)
        np.add.at(summed_height, indices, records[keep, 4])

    for tx, tz, start, count, *_ in manifest["tiles"]:
        add(tiled[start:start + count], np.array([tx, tz]) * manifest["tile_m"])
    fine = json.loads((package.parent / "placement.json").read_text(encoding="utf-8-sig"))
    for x, z, records in fine["tiles"]:
        add(np.asarray(records, dtype=np.float32).reshape(-1, RECORD_SIZE), np.array([x, z]))
    return counts, summed_height


def audit(sector, cover, canopy, height_map, density_map, interval):
    meta, forest, bounds, step = load_cover(cover)
    route = np.loadtxt(sector / "dn7c.csv", delimiter=",", skiprows=1, usecols=(0, 1, 2, 3, 4))
    route[:, 4] *= -1.0
    counts, summed_height = build_grid(canopy, forest.shape, bounds, step)
    height_ref = projected_raster(height_map, meta, forest, bounds, step)
    density_ref = projected_raster(density_map, meta, forest, bounds, step)
    grid_radius = int(np.ceil(RINGS[-1][1] / min(step)))
    xx, zz = np.meshgrid(np.arange(-grid_radius, grid_radius + 1), np.arange(-grid_radius, grid_radius + 1))
    offsets = np.column_stack((xx.ravel(), zz.ravel()))
    offsets_m = offsets * step
    distance = np.linalg.norm(offsets_m, axis=1)
    within_reach = (distance >= RINGS[0][0]) & (distance < RINGS[-1][1])
    offsets, offsets_m, distance = offsets[within_reach], offsets_m[within_reach], distance[within_reach]
    azimuth = np.degrees(np.arctan2(offsets_m[:, 0], -offsets_m[:, 1]))
    output = []
    centers = np.unique(np.searchsorted(route[:, 0], np.arange(interval * 0.5, route[-1, 0], interval)))
    for i in centers:
        station, lat, lon, east, south = route[i]
        a = route[max(i - 6, 0), 3:]
        b = route[min(i + 6, len(route) - 1), 3:]
        heading = np.degrees(np.arctan2(b[0] - a[0], a[1] - b[1]))
        x, z = (np.floor((np.array([east, south]) - bounds[:2]) / step).astype(int) + offsets).T
        inside = (x >= 0) & (x < forest.shape[1]) & (z >= 0) & (z < forest.shape[0])
        for direction, turn in BEARINGS:
            bearing = (heading + turn) % 360
            cone = inside & (np.abs((azimuth - bearing + 180) % 360 - 180) <= 35.0)
            for near, far in RINGS:
                use = cone & (distance >= near) & (distance < far)
                if not use.any():
                    continue
                index = z[use], x[use]
                mapped = forest[index]
                instances = counts[index]
                n = int(instances.sum())
                hectares = use.sum() * np.prod(step) / 10000.0
                occupied = (instances[mapped] > 0).mean() * 100.0 if mapped.any() else None
                height_values = height_ref[index][mapped]
                height_values = height_values[np.isfinite(height_values) & (height_values >= 3.0) & (height_values <= 62.0)]
                density_values = density_ref[index]
                density_values = density_values[(density_values >= 0.0) & (density_values <= 100.0)]
                output.append({
                    "km": round(station / 1000, 3), "lat": round(lat, 6), "lon": round(lon, 6),
                    "direction": direction, "bearing_grid_deg": round(bearing, 1), "from_m": near, "to_m": far,
                    "mapped_forest_pct": round(float(mapped.mean()) * 100.0, 1),
                    "mapped_cells_with_trees_pct": None if occupied is None else round(float(occupied), 1),
                    "tree_instances_per_ha": round(n / hectares, 2),
                    "tree_height_game_mean_m": round(float(summed_height[index].sum()) / n, 2) if n else None,
                    "canopy_height_eth_mean_m": round(float(height_values.mean()), 2) if len(height_values) else None,
                    "canopy_cover_reference_pct": round(float(density_values.mean()), 2) if len(density_values) else None,
                })
    return output


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--sector", type=Path, default=ROOT / "build/DN7C")
    parser.add_argument("--cover", type=Path, default=ROOT / "assets/world/terrain-scans/dn7c-land-cover.png")
    parser.add_argument("--canopy", type=Path, default=ROOT / "assets/world/vegetation/balea-forest/dn7c-canopy.bin")
    parser.add_argument("--height-map", type=Path)
    parser.add_argument("--density-map", type=Path)
    parser.add_argument("--interval-m", type=int, default=750)
    parser.add_argument("--output", type=Path, default=ROOT / "build/DN7C/forest-by-view.csv")
    args = parser.parse_args()
    if not 50 <= args.interval_m <= 150000:
        parser.error("--interval-m must be between 50 and 150000")
    rows = audit(args.sector, args.cover, args.canopy, args.height_map, args.density_map, args.interval_m)
    args.output.parent.mkdir(exist_ok=True, parents=True)
    with args.output.open("w", newline="", encoding="utf-8-sig") as file:
        writer = csv.DictWriter(file, fieldnames=rows[0].keys())
        writer.writeheader()
        writer.writerows(rows)
    print(f"{len(rows)} sector, view and distance combinations written to {args.output}")


if __name__ == "__main__":
    main()
