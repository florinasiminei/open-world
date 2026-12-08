"""Extract attributed material references and coverage for the entire DN7C."""

import argparse
import csv
import hashlib
import io
import json
import math
import re
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from urllib.parse import urlsplit, urlunsplit
from urllib.request import Request, urlopen

import numpy as np
from PIL import Image, ImageDraw, ImageOps

USER_AGENT = "OpenGlobe-DN7C-material-audit/1.0 (Wikimedia and Panoramax photo attribution)"
ALLOWED_LICENSE = re.compile(r"^(CC[ -](BY(?:[ -]SA)?[ -][234]\.\d|0)|Public domain)", re.I)
ROAD_FEATURE = re.compile(r"vidraru|tunel|viadukt|335\.jpg|trasa transfogarska", re.I)
STREET_HOSTS = {"kartaview.org", "explore.panoramax.fr"}
MAX_BYTES = 22 * 1024 * 1024
COLOR_FILE = Path(__file__).with_name("source") / "DN7C-material-annotations.json"
CROP_FILENAME = re.compile(r"[a-f\d]{12}-\d{2}-[a-z_]+\.jpg")


def trusted_license(photo):
    match = ALLOWED_LICENSE.match(photo["license"])
    url = urlsplit(photo["license_url"])
    return bool(match and photo["artist"].strip() and url.hostname == "creativecommons.org"
                and url.path.startswith(("/licenses/by/", "/licenses/by-sa/", "/publicdomain/")))


def key_for(photo):
    return hashlib.sha256(photo["url"].encode()).hexdigest()[:12]


def street_media(cache):
    """Recover documented CDN variants from the route audit's API cache."""
    images = {}
    for path in cache.glob("*.json"):
        body = json.loads(path.read_text(encoding="utf-8"))
        for photo in (body.get("result") or {}).get("data") or []:
            cdn = photo.get("imageLthUrl") or photo.get("imageThUrl")
            if cdn and urlsplit(cdn).hostname == "cdn.kartaview.org":
                url = f"https://kartaview.org/details/{photo['sequenceId']}/{photo['sequenceIndex']}"
                images[url] = cdn
    return images


def source_urls(thumbnail):
    url = urlsplit(thumbnail)
    if not url.hostname or url.scheme != "https":
        return []
    clean = urlunsplit(url._replace(query="", fragment=""))
    if url.hostname != "thumb.wikimedia.org" or "/thumb/" not in url.path:
        return [clean]
    original = url.path.replace("/thumb/", "/").rsplit("/", 1)[0]
    return [clean, "https://upload.wikimedia.org" + url.path, "https://upload.wikimedia.org" + original]


def local_photo(item, photos_dir, offline):
    key, photo = item
    target = photos_dir / (key + ".jpg")
    if target.is_file():
        return key, target, ""
    if not trusted_license(photo):
        return key, None, "licență sau atribuire insuficientă"
    urls = source_urls(photo["thumb"])
    if not urls:
        return key, None, "fișier indisponibil în auditul foto"
    if offline:
        return key, None, "imagine necachată"
    failures = []
    for url in urls:
        try:
            request = Request(url, headers={"User-Agent": USER_AGENT})
            with urlopen(request, timeout=9) as response:
                data = response.read(MAX_BYTES + 1)
            if len(data) > MAX_BYTES:
                raise ValueError("imaginea depășește limita")
            with Image.open(io.BytesIO(data)) as decoded:
                image = ImageOps.exif_transpose(decoded).convert("RGB")
            image.thumbnail((1800, 1800), Image.Resampling.LANCZOS)
            image.save(target, quality=94)
            return key, target, ""
        except (OSError, ValueError) as error:
            failures.append(str(error))
    return key, None, " · ".join(dict.fromkeys(failures))


def propose_patches(image):
    # Find textured, visually even regions. Scene understanding and lighting
    # removal require a separate validation step, so these crops remain unlabelled.
    rgb = np.asarray(image).astype(np.float32) / 255.0
    light = rgb @ np.array([0.2126, 0.7152, 0.0722], dtype=np.float32)
    height, width = light.shape
    proposals = []
    for size in sorted({max(52, min(height, width) // n) for n in (4, 6, 9)}):
        for top in range(height // 5, height - size + 1, size // 2):
            for left in range(0, width - size + 1, size // 2):
                patch = light[top:top + size, left:left + size]
                mean = patch.mean()
                if not 0.11 < mean < 0.87:
                    continue
                within = (np.abs(np.diff(patch, axis=0)).mean()
                          + np.abs(np.diff(patch, axis=1)).mean()) * 0.5
                half = size // 2
                blocks = [patch[y:y + half, x:x + half].mean() for y in (0, half) for x in (0, half)]
                variation = max(blocks) - min(blocks)
                clipped = ((patch < 0.04) | (patch > 0.96)).mean()
                score = min(within * 8, 0.48) - variation * 1.4 - clipped * 1.3
                if score > 0.035:
                    proposals.append((float(score), (left, top, left + size, top + size)))
    selected = []
    for score, box in sorted(proposals, reverse=True):
        center = ((box[0] + box[2]) / 2, (box[1] + box[3]) / 2)
        if any(other[0] <= center[0] <= other[2] and other[1] <= center[1] <= other[3]
               for other, _ in selected):
            continue
        selected.append((box, score))
        if len(selected) == 6:
            break
    return selected


def write_rows(path, fields, rows):
    with path.open("w", encoding="utf-8-sig", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=fields)
        writer.writeheader()
        writer.writerows(rows)


def contact_sheet(items, output, tile_width=180, tile_height=134):
    if not items:
        return
    columns = 6
    canvas = Image.new("RGB", (columns * tile_width, math.ceil(len(items) / columns) * tile_height),
                       (23, 24, 27))
    draw = ImageDraw.Draw(canvas)
    for i, (path, label) in enumerate(items):
        x, y = i % columns * tile_width, i // columns * tile_height
        with Image.open(path) as source:
            source.thumbnail((tile_width - 12, tile_height - 25))
            canvas.paste(source, (x + (tile_width - source.width) // 2, y + 3))
        draw.text((x + 5, y + tile_height - 19), label[:27], fill=(231, 234, 239))
    canvas.save(output, quality=88)


def audit(args):
    views = json.loads(args.audit.read_text(encoding="utf-8"))["views"]
    route = json.loads(args.sector.read_text(encoding="utf-8"))["length_m"]
    annotations = json.loads(COLOR_FILE.read_text(encoding="utf-8")) if COLOR_FILE.is_file() else {}
    photos = {}
    bins = [set() for _ in range(math.ceil(route / args.step))]
    station_by_photo = {}
    for view in views:
        station = view["station_m"]
        segment = min(int(station // args.step), len(bins) - 1)
        for photo in view["references"]:
            key = key_for(photo)
            if key not in photos or photo["thumb"]:
                photos[key] = photo
            station_by_photo.setdefault(key, set()).add(station)
            bins[segment].add(key)

    cdn = street_media(args.audit.parent.parent / "audit-photo-cache")
    for key, photo in photos.items():
        if photo["url"] in cdn:
            photos[key] = dict(photo, thumb=cdn[photo["url"]])

    photos_dir = args.output / "photos"
    crops_dir = args.output / "crops"
    photos_dir.mkdir(parents=True, exist_ok=True)
    crops_dir.mkdir(exist_ok=True)
    (args.output / ".gdignore").touch()
    with ThreadPoolExecutor(max_workers=args.workers) as pool:
        downloads = {key: (path, error) for key, path, error
                     in pool.map(lambda item: local_photo(item, photos_dir, args.offline), photos.items())}

    source_rows = []
    crop_rows = []
    photo_sheet = []
    crop_sheet = []
    crop_keys = set()
    for key, photo in photos.items():
        path, error = downloads[key]
        identity = {"photo_id": key, "source": photo["url"], "artist": photo["artist"],
                    "license": photo["license"], "license_url": photo["license_url"],
                    "stations_m": " ".join(f"{at:.1f}" for at in sorted(station_by_photo[key])),
                    "photo_title": photo["title"]}
        source_rows.append(dict(identity, media=photo["thumb"],
                                local=str(path.relative_to(args.output)) if path else "", status=error or "local"))
        if not path:
            continue
        photo_sheet.append((path, key))
        with Image.open(path) as image:
            labels = annotations.get(key, [])
            candidates = [
                (tuple(round(value * image.size[i % 2]) for i, value in enumerate(item["box"])),
                 item["category"], "confirmat_vizual", item["notes"], "")
                for item in labels
            ]
            if urlsplit(photo["url"]).hostname in STREET_HOSTS or ROAD_FEATURE.search(photo["title"]):
                candidates += [(box, "neclasificat", "candidat", "", round(score, 4))
                               for box, score in propose_patches(image)]
            for i, (box, category, status, notes, score) in enumerate(candidates, 1):
                filename = f"{key}-{i:02d}-{category}.jpg"
                patch = image.crop(box)
                patch.save(crops_dir / filename, quality=94)
                crop_rows.append(dict(identity, path=f"crops/{filename}", category=category, status=status,
                                      box_px=" ".join(map(str, box)), width=patch.width, height=patch.height,
                                      score=score, notes=notes, modification="decupare și scalarea fotografiei-sursă"))
                crop_keys.add(key)
                if status == "confirmat_vizual":
                    crop_sheet.append((crops_dir / filename, category.replace("_", " ")))

    coverage = []
    for i, keys in enumerate(bins):
        local = sum(downloads[key][0] is not None for key in keys)
        coverage.append({"from_m": i * args.step, "to_m": min((i + 1) * args.step, round(route, 3)),
                         "known_photos": len(keys), "downloaded_photos": local,
                         "photos_with_crops": len(keys & crop_keys), "photo_ids": " ".join(sorted(keys))})
    fields = ("photo_id", "photo_title", "source", "artist", "license", "license_url", "stations_m")
    write_rows(args.output / "sources.csv", (*fields, "media", "local", "status"), source_rows)
    write_rows(args.output / "manifest.csv", (*fields, "path", "category", "status", "box_px", "width", "height",
                                             "score", "notes", "modification"), crop_rows)
    write_rows(args.output / "route_coverage.csv", tuple(coverage[0]), coverage)
    written = {Path(crop["path"]).name for crop in crop_rows}
    for existing in crops_dir.iterdir():
        if CROP_FILENAME.fullmatch(existing.name) and existing.name not in written and existing.is_file():
            existing.unlink()
    contact_sheet(photo_sheet, args.output / "sources.jpg")
    contact_sheet(crop_sheet, args.output / "verified.jpg")
    summary = {"route_m": route, "sections": len(bins), "photo_references": len(photos),
               "downloaded_photos": len(photo_sheet), "sections_with_downloads": sum(r["downloaded_photos"] > 0 for r in coverage),
               "crops": len(crop_rows), "visually_verified": len(crop_sheet)}
    (args.output / "summary.json").write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(summary))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--audit", type=Path, default=Path("build/DN7C/audit-visual/audit.json"))
    parser.add_argument("--sector", type=Path, default=Path("build/DN7C/sector.json"))
    parser.add_argument("--output", type=Path, default=Path("build/DN7C/audit-materials"))
    parser.add_argument("--step", type=int, default=250)
    parser.add_argument("--workers", type=int, default=5)
    parser.add_argument("--offline", action="store_true", help="Use previously downloaded photographs")
    options = parser.parse_args()
    if options.step <= 0 or options.workers <= 0:
        parser.error("--step and --workers must be positive")
    audit(options)
