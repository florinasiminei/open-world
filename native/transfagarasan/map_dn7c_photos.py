"""Match cached DN7C photographs to metric road segments and build camera audits."""

import argparse
import csv
import json
from pathlib import Path

import numpy as np
from scipy.spatial import cKDTree

from import_sector import GEO, project


def photos(root):
    refs = {}
    audit = root / "audit-visual/audit.json"
    if audit.is_file():
        for view in json.loads(audit.read_text(encoding="utf-8-sig"))["views"]:
            for photo in view.get("references", []):
                position = next(iter(photo.get("coordinates") or []), {})
                refs[photo["url"]] = (position.get("lon"), position.get("lat"), photo.get("heading"),
                                      "street" if "kartaview.org" in photo["url"] else "reference")
    for path in sorted((root / "audit-photo-cache").glob("*.json")):
        page = json.loads(path.read_text(encoding="utf-8-sig"))
        for photo in (page.get("result") or {}).get("data") or []:
            if "sequenceId" in photo and "sequenceIndex" in photo:
                url = f"https://kartaview.org/details/{photo['sequenceId']}/{photo['sequenceIndex']}"
                refs[url] = (photo.get("lng"), photo.get("lat"), photo.get("heading"), "street")
        for photo in page.get("features", []):
            geometry = photo.get("geometry") or {}
            if geometry.get("type") == "Point" and "id" in photo:
                lon, lat = geometry["coordinates"][:2]
                url = f"https://explore.panoramax.fr/#focus=pic&pic={photo['id']}"
                refs[url] = (lon, lat, photo["properties"].get("view:azimuth"), "panorama")
    return refs


def map_photos(root):
    meta = json.loads((root / "sector.json").read_text(encoding="utf-8-sig"))
    track = np.genfromtxt(root / meta["route_csv"], names=True, delimiter=",")
    start = np.column_stack((track["east_m"], track["north_m"]))[:-1]
    vectors = np.diff(np.column_stack((track["east_m"], track["north_m"])), axis=0)
    bearing = np.degrees(np.arctan2(vectors[:, 0], vectors[:, 1]))
    index = cKDTree(start + vectors * 0.5)
    result = {}
    for url, (lon, lat, heading, kind) in photos(root).items():
        try:
            lon, lat = float(lon), float(lat)
        except (ValueError, TypeError):
            result[url] = {"confidence": "missing_coordinates"}
            continue
        if not (np.isfinite(lon) and np.isfinite(lat) and abs(lon) <= 180 and abs(lat) <= 90):
            result[url] = {"confidence": "missing_coordinates"}
            continue
        try:
            heading = float(str(heading).strip("° "))
            heading = heading % 360.0 if np.isfinite(heading) else None
        except ValueError:
            heading = None
        geographic = [[lon, lat]]
        if heading is not None:
            azimuth = np.radians(heading)
            geographic.append([lon + 0.0003 * np.sin(azimuth) / np.cos(np.radians(lat)),
                               lat + 0.0003 * np.cos(azimuth)])
        projected = project(np.asarray(geographic), GEO, meta["projected_crs"])
        east, north = projected[0] - meta["projected_origin_east_north_elevation"][:2]
        grid_heading = None
        if heading is not None:
            dx, dy = projected[1] - projected[0]
            grid_heading = float(np.degrees(np.arctan2(dx, dy)) % 360.0)
        position = np.array([east, north])
        choices = np.array(index.query_ball_point(position, 30.0), dtype=int)
        if not len(choices):
            choices = np.atleast_1d(index.query(position, k=8)[1])
        relative = position - start[choices]
        direction = vectors[choices]
        fraction = np.clip(np.sum(relative * direction, axis=1) / np.maximum(1e-8, np.sum(direction ** 2, axis=1)), 0, 1)
        gap = np.linalg.norm(relative - fraction[:, None] * direction, axis=1)
        station = track["station_m"][choices] + fraction * np.diff(track["station_m"])[choices]
        angle = np.abs((grid_heading - bearing[choices] + 90) % 180 - 90) if heading is not None else np.zeros(len(choices))
        use_heading = kind == "street" and heading is not None
        score = gap + (angle * 0.12 if use_heading else 0)
        best = int(np.argmin(score))
        ambiguous = np.any((np.abs(station - station[best]) > 35.0) & (score < score[best] + 3.0))
        distance = float(gap[best])
        confidence = "aligned" if use_heading and angle[best] <= 25.0 and distance <= 8.0 and not ambiguous else "approximate"
        if ambiguous:
            confidence = "ambiguous"
        if distance > 30.0:
            confidence = "off_route"
        result[url] = {"station_m": float(station[best]), "offset_m": distance, "confidence": confidence,
                       "heading_deg": heading, "grid_heading_deg": grid_heading, "lat": lat, "lon": lon,
                       "camera_xz": [float(east), float(-north)], "source_kind": kind,
                       "route_azimuth_deg": float(bearing[choices[best]] % 360.0)}
    return result


def write_audit(root, output, mapped, station, limit):
    with (root / "audit-materials/sources.csv").open(encoding="utf-8-sig", newline="") as stream:
        available = {photo["source"]: photo["local"] for photo in csv.DictReader(stream) if photo.get("local")}
    candidates = [(url, photo) for url, photo in mapped.items() if photo["confidence"] == "aligned" and url in available]
    candidates.sort(key=lambda item: abs(item[1]["station_m"] - station))
    views = []
    for index, (url, photo) in enumerate(candidates[:limit]):
        views.append({"id": f"photo-{index+1:02d}", "kind": "road", **photo,
                      "reference": (root / "audit-materials" / available[url]).resolve().as_posix(), "source": url})
    (output / "views.json").write_text(json.dumps({"width": 960, "height": 720, "views": views}, indent=2), encoding="utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("sector", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--km", type=float, default=119.67)
    parser.add_argument("--views", type=int, default=4)
    args = parser.parse_args()
    (args.output / "frames").mkdir(parents=True, exist_ok=True)
    mapped = map_photos(args.sector)
    (args.output / "mapped-photos.json").write_text(json.dumps(mapped, indent=2), encoding="utf-8")
    write_audit(args.sector, args.output, mapped, args.km * 1000, args.views)
    counts = {key: sum(photo["confidence"] == key for photo in mapped.values())
              for key in sorted({photo["confidence"] for photo in mapped.values()})}
    print(f"{len(mapped)} photos: {counts}")
