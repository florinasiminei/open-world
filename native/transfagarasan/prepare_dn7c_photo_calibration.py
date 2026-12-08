"""Prepare repeatable DN7C photo comparisons from locally cached assets."""

import csv
import json
import math
import sys
from datetime import datetime, timezone
from pathlib import Path

from PIL import Image


def solar_position(captured, latitude, longitude, convergence):
    # NOAA fractional-year approximation. Source time is expressed in UTC.
    hours = captured.hour + captured.minute / 60 + captured.second / 3600
    year_days = (datetime(captured.year + 1, 1, 1) - datetime(captured.year, 1, 1)).days
    angle = math.tau / year_days * (captured.timetuple().tm_yday - 1 + (hours - 12) / 24)
    equation = 229.18 * (0.000075 + 0.001868 * math.cos(angle) - 0.032077 * math.sin(angle)
                        - 0.014615 * math.cos(2 * angle) - 0.040849 * math.sin(2 * angle))
    dec = (0.006918 - 0.399912 * math.cos(angle) + 0.070257 * math.sin(angle)
           - 0.006758 * math.cos(2 * angle) + 0.000907 * math.sin(2 * angle)
           - 0.002697 * math.cos(3 * angle) + 0.00148 * math.sin(3 * angle))
    solar_hour = (hours + (equation + 4 * longitude) / 60) % 24
    hour_angle = math.radians(15 * (solar_hour - 12))
    lat = math.radians(latitude)
    up = math.sin(lat) * math.sin(dec) + math.cos(lat) * math.cos(dec) * math.cos(hour_angle)
    east = -math.cos(dec) * math.sin(hour_angle)
    north = math.cos(lat) * math.sin(dec) - math.sin(lat) * math.cos(dec) * math.cos(hour_angle)
    azimuth = math.degrees(math.atan2(east, north)) % 360
    return {"solar_hour": solar_hour, "azimuth_deg": azimuth,
            "grid_azimuth_deg": (azimuth + convergence) % 360, "elevation_deg": math.degrees(math.asin(up))}


def main(root, config, output):
    mapped = json.loads((root / "photo-fit-refined/mapped-photos.json").read_text(encoding="utf-8"))
    with (root / "audit-materials/sources.csv").open(encoding="utf-8-sig", newline="") as stream:
        available = {photo["source"]: photo for photo in csv.DictReader(stream)}
    timestamps = {}
    for path in (root / "audit-photo-cache").glob("*.json"):
        page = json.loads(path.read_text(encoding="utf-8-sig"))
        for photo in (page.get("result") or {}).get("data") or []:
            if "sequenceId" in photo and "sequenceIndex" in photo and photo.get("shotDate"):
                timestamps[f"https://kartaview.org/details/{photo['sequenceId']}/{photo['sequenceIndex']}"] = photo["shotDate"]
    jobs = []
    for case in json.loads(config.read_text(encoding="utf-8"))["cases"]:
        url = case["source"]
        place = mapped[url]
        if place["confidence"] != "aligned":
            raise ValueError(f"{url} needs a verified street alignment")
        photo = available[url]
        image_path = (root / "audit-materials" / photo["local"]).resolve()
        with Image.open(image_path) as image:
            aspect = image.width / image.height
        captured = datetime.fromisoformat(timestamps[url])
        timestamp_basis = "explicit_offset"
        if captured.tzinfo is None:
            captured = captured.replace(tzinfo=timezone.utc)
            timestamp_basis = "assumed_utc"
        captured = captured.astimezone(timezone.utc)
        sun = solar_position(captured, place["lat"], place["lon"], place["grid_heading_deg"] - place["heading_deg"])
        jobs.append({**place, **case, "id": f"case-{len(jobs) + 1:02d}", "kind": "road",
                     "reference": image_path.as_posix(), "credit": photo["artist"], "license": photo["license"],
                     "license_url": photo["license_url"], "captured_utc": captured.isoformat(),
                     "timestamp_basis": timestamp_basis, "photo_aspect": aspect, "sun": sun})
    for name in ("before", "after"):
        folder = output / name
        (folder / "frames").mkdir(parents=True, exist_ok=True)
        manifest = {"width": 960, "height": 720, "views": jobs,
                    "photo_refinement": name == "after", "keep_previous_photo_refinement": True}
        (folder / "views.json").write_text(json.dumps(manifest, indent=2), encoding="utf-8")


if __name__ == "__main__":
    main(*(Path(arg) for arg in sys.argv[1:]))
