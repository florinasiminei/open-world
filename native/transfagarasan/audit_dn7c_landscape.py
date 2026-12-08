"""Audit DN7C land cover and the reservoir from multiple headings in parallel."""

import argparse
from concurrent.futures import ProcessPoolExecutor
import json
from pathlib import Path

import numpy as np
from PIL import Image


def image_samples(image, bounds, points):
    uv = (points - np.asarray(bounds[:2])) / np.asarray(bounds[2:])
    inside = np.all((uv >= 0.0) & (uv < 1.0), axis=-1)
    height, width = image.shape[:2]
    px, py = np.clip((uv * (width, height)).astype(int), 0, (width - 1, height - 1)).T
    return np.where(inside[:, None], image[py, px], 0)


def audit(job):
    samples, stride, cover_path, water_path, water_level = job
    with Image.open(cover_path) as source:
        cover = np.asarray(source.convert("RGB"))
    cover_bounds = json.loads(cover_path.with_suffix(".json").read_text())["bounds_m"]
    with Image.open(water_path) as source:
        water = np.asarray(source.convert("RGB"))
    mask = json.loads(water_path.with_suffix(".json").read_text())
    water_bounds = [mask[key] for key in ("min_x", "min_z", "span_x", "span_z")]
    axis = samples[:, 3:5] * (1.0, -1.0)
    tangent = np.gradient(axis, axis=0)
    tangent /= np.maximum(0.001, np.linalg.norm(tangent, axis=1, keepdims=True))
    left = tangent[:, ::-1] * (1.0, -1.0)
    center_water = image_samples(water, water_bounds, axis)[:, 0]
    outside_tunnel = samples[:, 8] == 0
    flooded = samples[(samples[:, 5] < water_level) & outside_tunnel & (center_water >= 135), 0]
    view_counts = {}
    for name, direction in (("forward", tangent), ("back", -tangent), ("left", left), ("right", -left)):
        land = image_samples(cover, cover_bounds, axis[::stride] + direction[::stride] * 38.0)
        view_counts[name] = dict(zip(("tree_cover", "cropland", "built_up"),
                                    (np.mean(land >= 128, axis=0) * 100.0).round(1).tolist()))
    return {"start_m": float(samples[0, 0]), "end_m": float(samples[-1, 0]),
            "flooded_centerline_m": flooded.round(3).tolist(), "view_cover_percent_at_38m": view_counts}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("sector", type=Path)
    parser.add_argument("land_cover", type=Path)
    parser.add_argument("report", type=Path)
    parser.add_argument("--workers", type=int, default=10)
    args = parser.parse_args()
    if args.workers < 1:
        parser.error("--workers must be at least 1")
    samples = np.loadtxt(args.sector / "dn7c.csv", skiprows=1, delimiter=",")
    workers = min(args.workers, len(samples) // 2)
    sector = json.loads((args.sector / "sector.json").read_text(encoding="utf-8-sig"))
    water_path = args.sector / "vidraru-road-mask.png"
    water_level = sector["vidraru_water_level_m"]
    jobs = [(part, 4, args.land_cover, water_path, water_level) for part in np.array_split(samples, workers)]
    with ProcessPoolExecutor(max_workers=workers) as executor:
        sectors = list(executor.map(audit, jobs))
    approach_start = sector["vidraru_crest_station_m"][1]
    approach = samples[(samples[:, 0] >= approach_start) & (samples[:, 0] <= approach_start + 162.0)]
    if approach.size == 0:
        raise ValueError("The corridor has no samples at the lakeside approach")
    minimum = float(approach[:, 5].min())
    flooded = sum(len(part["flooded_centerline_m"]) for part in sectors)
    args.report.parent.mkdir(parents=True, exist_ok=True)
    args.report.write_text(json.dumps({"workers": workers, "water_level_m": water_level,
                                      "lakeside_approach_minimum_m": minimum,
                                      "flooded_centerline_samples": flooded, "sectors": sectors}, indent=2) + "\n")
    print(f"{workers} workers, {len(samples)} road samples, lakeside approach {minimum:.3f} m, "
          f"reservoir {water_level:.2f} m, {flooded} flooded centerline samples")
    return int(minimum < water_level + 0.9 or flooded > 0)


if __name__ == "__main__":
    raise SystemExit(main())
