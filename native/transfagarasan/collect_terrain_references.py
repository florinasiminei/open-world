"""Index public Sentinel-2 scenes and cache selected reference thumbnails."""

import argparse
import hashlib
import io
import itertools
import json
import sqlite3
import threading
import time
from concurrent.futures import ThreadPoolExecutor, as_completed
from contextlib import closing
from pathlib import Path
from urllib.error import HTTPError, URLError
from urllib.parse import urlencode, urlsplit
from urllib.request import Request, urlopen

from PIL import Image

CATALOG = "https://earth-search.aws.element84.com/v1/search"
HOSTS = {"earth-search.aws.element84.com", "sentinel-cogs.s3.us-west-2.amazonaws.com"}
USER_AGENT = "OpenGlobe-TerrainReference/1.0"
_REQUEST_LOCK = threading.Lock()
_next_request = 0.0
REGIONS = {
    "balea": (24.57, 45.56, 24.70, 45.67),
    "vidraru": (24.56, 45.33, 24.72, 45.53),
    "dn7c-sud": (24.55, 44.84, 24.78, 45.34),
    "dn7c-vest": (24.47, 45.09, 24.58, 45.34),
    "dn7c-nord": (24.56, 45.53, 24.72, 45.78),
}
PERIODS = {
    "2017-2019": "2017-01-01T00:00:00Z/2019-12-31T23:59:59Z",
    "2020-2021": "2020-01-01T00:00:00Z/2021-12-31T23:59:59Z",
    "2022-2023": "2022-01-01T00:00:00Z/2023-12-31T23:59:59Z",
    "2024-2026": "2024-01-01T00:00:00Z/2026-10-31T23:59:59Z",
    "late-2026": "2026-11-01T00:00:00Z/2026-12-06T23:59:59Z",
}


def wait_for_request(retry_seconds=0.0):
    global _next_request
    if retry_seconds > 0.0:
        with _REQUEST_LOCK:
            _next_request = max(_next_request, time.monotonic() + retry_seconds)
        return
    while True:
        with _REQUEST_LOCK:
            now = time.monotonic()
            remaining = _next_request - now
            if remaining <= 0.0:
                _next_request = now + 0.55
                return
        time.sleep(remaining)


def fetch(url, byte_limit):
    endpoint = urlsplit(url)
    if endpoint.scheme != "https" or endpoint.hostname not in HOSTS:
        raise ValueError(f"Unexpected reference endpoint: {url}")
    request = Request(url, headers={"User-Agent": USER_AGENT})
    for attempt in range(6):
        wait_for_request()
        try:
            with urlopen(request, timeout=25) as response:
                payload = response.read(byte_limit + 1)
            break
        except HTTPError as error:
            if error.code not in {429, 500, 502, 503, 504} or attempt == 5:
                raise
            delay = error.headers.get("Retry-After", "")
            wait_for_request(max(2 ** attempt, int(delay) if delay.isdigit() else 0))
        except (URLError, TimeoutError, ConnectionError):
            if attempt == 5:
                raise
            time.sleep(2 ** attempt)
    if len(payload) > byte_limit:
        raise ValueError(f"Reference exceeded its transfer limit: {url}")
    return payload


def index(db, query, max_pages, pause):
    db.executescript("""
        CREATE TABLE IF NOT EXISTS searches (query TEXT PRIMARY KEY, next_page TEXT);
        CREATE TABLE IF NOT EXISTS scenes (
            id TEXT PRIMARY KEY, acquired TEXT NOT NULL, cloud REAL,
            tile TEXT NOT NULL, visual TEXT NOT NULL, preview TEXT,
            metadata TEXT NOT NULL
        );
        CREATE TABLE IF NOT EXISTS matches (
            query TEXT NOT NULL, scene TEXT NOT NULL REFERENCES scenes(id),
            PRIMARY KEY (query, scene)
        );
    """)
    saved = db.execute("SELECT next_page FROM searches WHERE query=?", (query,)).fetchone()
    url = saved[0] if saved else query
    for _ in range(max_pages) if max_pages else itertools.count():
        if not url:
            break
        if urlsplit(url).hostname != urlsplit(CATALOG).hostname:
            raise ValueError("Pagination must stay on the Earth Search API")
        page = json.loads(fetch(url, 16 * 1024 * 1024))
        following = next((link["href"] for link in page["links"] if link["rel"] == "next"), None)
        if following == url:
            raise ValueError("Catalog pagination did not advance")
        with db:
            for scene in page["features"]:
                properties, assets = scene["properties"], scene["assets"]
                if "visual" not in assets:
                    continue
                db.execute("INSERT OR REPLACE INTO scenes VALUES (?,?,?,?,?,?,?)", (
                    scene["id"], properties["datetime"], properties.get("eo:cloud_cover"),
                    properties.get("grid:code", "unknown"), assets["visual"]["href"],
                    assets.get("thumbnail", {}).get("href"), json.dumps(scene, separators=(",", ":"))))
                db.execute("INSERT OR IGNORE INTO matches VALUES (?,?)", (query, scene["id"]))
            db.execute("INSERT OR REPLACE INTO searches VALUES (?,?)", (query, following))
        url = following
        if url:
            time.sleep(pause)
    return not url


def cache_previews(db, query, count, max_cloud, folder, pause):
    if not count:
        return []
    folder.mkdir(parents=True, exist_ok=True)
    rows = db.execute("""
        SELECT scenes.id, scenes.preview FROM matches JOIN scenes ON matches.scene=scenes.id
        WHERE matches.query=? AND preview IS NOT NULL AND cloud<=?
        ORDER BY cloud, acquired DESC, id LIMIT ?
    """, (query, max_cloud, count))
    cached = []
    for identifier, url in rows:
        key = hashlib.sha256(url.encode()).hexdigest()[:20]
        target = folder / f"{key}.jpg"
        if not target.is_file():
            content = fetch(url, 2 * 1024 * 1024)
            stage = target.with_suffix(".tmp")
            # Some Sentinel items serve JPEG 2000 even at a preview.jpg URL.
            with Image.open(io.BytesIO(content), formats=("JPEG", "JPEG2000", "PNG")) as source:
                if max(source.size) > 4096:
                    raise ValueError(f"Unexpected preview dimensions for {identifier}")
                source.load()
                if source.format == "JPEG":
                    stage.write_bytes(content)
                else:
                    source.convert("RGB").save(stage, format="JPEG", quality=94)
            stage.replace(target)
            time.sleep(pause)
        cached.append({"scene": identifier, "file": target.name, "source": url})
    return cached


def collect(output, bbox, interval, pages, previews_count, max_cloud, pause=0.0):
    query = CATALOG + "?" + urlencode({"collections": "sentinel-2-l2a",
        "bbox": ",".join(map(str, bbox)), "datetime": interval, "limit": 32})
    output.mkdir(parents=True, exist_ok=True)
    with closing(sqlite3.connect(output / "catalog.sqlite")) as db:
        complete = index(db, query, pages, pause)
        previews = cache_previews(db, query, previews_count, max_cloud, output / "previews", pause)
        total, = db.execute("SELECT COUNT(*) FROM matches WHERE query=?", (query,)).fetchone()
    manifest = {"query": query, "complete": complete, "scenes": total, "previews": previews,
                "attribution": "Contains modified Copernicus Sentinel data. Indexed via Element 84 Earth Search."}
    stage = output / "last-query.tmp"
    stage.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    stage.replace(output / "last-query.json")
    print(f"{output.name}: {total} scenes indexed, {len(previews)} previews cached, query complete: {complete}", flush=True)


def collect_dn7c(output, workers, previews, max_cloud):
    # Resume the same query key and directory used by the earlier pilot.
    jobs = [(output / name, REGIONS[name], PERIODS["2024-2026"])
            for name in ("dn7c-sud", "balea", "vidraru")]
    for name, coordinates in REGIONS.items():
        for period, interval in PERIODS.items():
            if period != "2024-2026" or name not in {"dn7c-sud", "balea", "vidraru"}:
                jobs.append((output / f"{name}-{period}", coordinates, interval))
    failures = 0
    print(f"Starting {len(jobs)} geographic/time shards with {workers} workers", flush=True)
    with ThreadPoolExecutor(max_workers=workers) as pool:
        pending = {pool.submit(collect, folder, bbox, interval, 0, previews, max_cloud): folder
                   for folder, bbox, interval in jobs}
        for task in as_completed(pending):
            try:
                task.result()
            except (OSError, sqlite3.Error, ValueError, KeyError) as error:
                failures += 1
                print(f"{pending[task].name}: {error}. Run again to resume from SQLite.", flush=True)
    return int(failures > 0)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("--bbox", nargs=4, type=float, metavar=("WEST", "SOUTH", "EAST", "NORTH"))
    parser.add_argument("--datetime", help="STAC UTC interval")
    parser.add_argument("--pages", type=int, default=3, help="Maximum new catalog pages, zero runs to exhaustion")
    parser.add_argument("--dn7c-shards", action="store_true", help="Collect all DN7C zones and periods to exhaustion")
    parser.add_argument("--workers", type=int, default=4, choices=range(1, 7))
    parser.add_argument("--previews", type=int, default=6)
    parser.add_argument("--max-cloud", type=float, default=25.0)
    args = parser.parse_args()
    if args.pages < 0 or args.previews < 0 or not 0 <= args.max_cloud <= 100:
        parser.error("Use nonnegative pages and previews and cloud coverage between zero and 100")
    if args.dn7c_shards:
        if args.bbox or args.datetime:
            parser.error("--dn7c-shards supplies its own search bounds and intervals")
        return collect_dn7c(args.output, args.workers, args.previews, args.max_cloud)
    if not args.bbox or not args.datetime:
        parser.error("Specify --bbox and --datetime, or use --dn7c-shards")
    west, south, east, north = args.bbox
    if not (-180 <= west < east <= 180 and -90 <= south < north <= 90):
        parser.error("Use a nonempty WGS84 bounding box")
    collect(args.output, args.bbox, args.datetime, args.pages, args.previews, args.max_cloud)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
