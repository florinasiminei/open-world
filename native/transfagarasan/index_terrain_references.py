"""Join Sentinel-2 STAC footprints to sampled points on an OpenGlobe route."""

import argparse
import csv
import hashlib
import json
import sqlite3
import tempfile
from contextlib import closing
from pathlib import Path

import numpy as np


def sample_route(path, step):
    rows = np.genfromtxt(path, delimiter=",", names=True,
                         usecols=("station_m", "longitude", "latitude", "elevation_m"), encoding="utf-8-sig")
    station = np.r_[np.arange(0, rows["station_m"][-1], step), rows["station_m"][-1]]
    fields = [np.interp(station, rows["station_m"], rows[name])
              for name in ("longitude", "latitude", "elevation_m")]
    return station, *fields


def inside_ring(x, y, ring):
    inside = np.zeros(x.size, dtype=bool)
    for (ax, ay), (bx, by) in zip(ring, ring[1:]):
        if ay != by:
            crosses = (ay > y) != (by > y)
            inside ^= crosses & (x < ax + (y - ay) * (bx - ax) / (by - ay))
    return inside


def footprint_mask(lon, lat, geometry):
    kind, coordinates = geometry["type"], geometry["coordinates"]
    polygons = [coordinates] if kind == "Polygon" else coordinates if kind == "MultiPolygon" else []
    mask = np.zeros(lon.size, dtype=bool)
    for exterior, *holes in polygons:
        inside = inside_ring(lon, lat, exterior)
        for hole in holes:
            inside &= ~inside_ring(lon, lat, hole)
        mask |= inside
    return mask


def reindex(root, route, step):
    stations, lon, lat, elevation = sample_route(route, step)
    previews = {path.name: path.relative_to(root).as_posix()
                for path in sorted(root.glob("**/previews/*.jpg"))}
    sources = {}
    with tempfile.TemporaryDirectory(dir=root) as temporary:
        stage = Path(temporary) / "route-index.sqlite"
        with closing(sqlite3.connect(stage)) as db:
            db.executescript("""
                CREATE TABLE route (sample INTEGER PRIMARY KEY, station_m REAL UNIQUE,
                                    longitude REAL, latitude REAL, elevation_m REAL);
                CREATE TABLE scenes (id TEXT PRIMARY KEY, acquired TEXT, cloud REAL,
                                     tile TEXT, visual TEXT, preview_path TEXT, metadata TEXT);
                CREATE TABLE coverage (scene TEXT, first_sample INTEGER, last_sample INTEGER,
                                       PRIMARY KEY (scene, first_sample));
                CREATE TABLE sources (catalog TEXT PRIMARY KEY, indexed INTEGER, pending INTEGER);
            """)
            with db:
                db.executemany("INSERT INTO route VALUES (?,?,?,?,?)",
                               ((i, *row) for i, row in enumerate(zip(stations, lon, lat, elevation))))
                for catalog in sorted(root.glob("**/catalog.sqlite")):
                    with closing(sqlite3.connect(catalog.resolve().as_uri() + "?mode=ro", uri=True)) as source:
                        if not source.execute("SELECT 1 FROM sqlite_master WHERE name='scenes'").fetchone():
                            continue
                        indexed, = source.execute("SELECT count(*) FROM scenes").fetchone()
                        pending, = source.execute("SELECT count(*) FROM searches WHERE next_page IS NOT NULL").fetchone()
                        sources[catalog.relative_to(root).as_posix()] = (indexed, pending)
                        db.executemany(
                            "INSERT OR IGNORE INTO scenes VALUES (?,?,?,?,?,?,?)",
                            ((identifier, acquired, cloud, tile, visual,
                              previews.get(hashlib.sha256(preview.encode()).hexdigest()[:20] + ".jpg") if preview else None,
                              metadata)
                             for identifier, acquired, cloud, tile, visual, preview, metadata
                             in source.execute("SELECT * FROM scenes")))
                db.executemany("INSERT INTO sources VALUES (?,?,?)",
                               ((path, *counts) for path, counts in sources.items()))
                for identifier, raw in db.execute("SELECT id, metadata FROM scenes"):
                    geometry = json.loads(raw).get("geometry")
                    if not geometry:
                        continue
                    mask = footprint_mask(lon, lat, geometry)
                    boundary = np.flatnonzero(np.diff(np.r_[False, mask, False]))
                    db.executemany("INSERT INTO coverage VALUES (?,?,?)",
                                   ((identifier, int(start), int(end - 1))
                                    for start, end in zip(boundary[::2], boundary[1::2])))
            scene_count, = db.execute("SELECT count(*) FROM scenes").fetchone()
            covered_scenes, = db.execute("SELECT count(DISTINCT scene) FROM coverage").fetchone()
            with (Path(temporary) / "route-coverage.csv").open("w", newline="", encoding="utf-8") as stream:
                writer = csv.writer(stream)
                writer.writerow(("station_m", "longitude", "latitude", "elevation_m", "scenes", "cloud_below_25_pct"))
                for row in db.execute("""
                    SELECT station_m, longitude, latitude, elevation_m, count(scenes.id),
                           sum(CASE WHEN scenes.cloud <= 25 THEN 1 ELSE 0 END)
                    FROM route LEFT JOIN coverage ON sample BETWEEN first_sample AND last_sample
                    LEFT JOIN scenes ON scene=scenes.id GROUP BY sample ORDER BY sample
                """):
                    writer.writerow(row)
        stage.replace(root / stage.name)
        (Path(temporary) / "route-coverage.csv").replace(root / "route-coverage.csv")
    print(f"{len(sources)} catalogs · {scene_count} unique scenes · {covered_scenes} intersect route samples · "
          f"{len(stations)} route points · {sum(counts[1] for counts in sources.values())} queries still paginating")


def references_at(root, station, limit):
    index = (root / "route-index.sqlite").resolve()
    with closing(sqlite3.connect(index.as_uri() + "?mode=ro", uri=True)) as db:
        sample, actual = db.execute(
            "SELECT sample, station_m FROM route ORDER BY abs(station_m - ?) LIMIT 1", (station,)).fetchone()
        db.row_factory = sqlite3.Row
        rows = db.execute("""
            SELECT id, acquired, cloud, tile, visual AS visual_geotiff, preview_path
            FROM coverage JOIN scenes ON scenes.id = coverage.scene
            WHERE ? BETWEEN first_sample AND last_sample
            ORDER BY cloud IS NULL, cloud, acquired DESC, id LIMIT ?
        """, (sample, limit))
        return {"station_m": actual, "references": [dict(row) for row in rows]}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("catalog", type=Path)
    parser.add_argument("--route", type=Path, default=Path("build/DN7C/dn7c.csv"))
    parser.add_argument("--step", type=float, default=250.0)
    parser.add_argument("--km", type=float, help="Query the nearest indexed point instead of rebuilding")
    parser.add_argument("--limit", type=int, default=4)
    args = parser.parse_args()
    if not np.isfinite(args.step) or args.step <= 0 or args.limit < 1:
        parser.error("Use a positive sample spacing and result limit")
    if args.km is None:
        reindex(args.catalog, args.route, args.step)
    else:
        print(json.dumps(references_at(args.catalog, args.km * 1000, args.limit), indent=2))
