"""Batch photo-to-game camera alignment and evidence collection for DN7C."""

import argparse
import csv
import json
import math
import os
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor, as_completed
from contextlib import contextmanager
from datetime import datetime, timezone
from html import escape
from pathlib import Path

import cv2
import numpy as np
from PIL import Image, ImageOps

from audit_dn7c_materials import key_for, local_photo
from map_dn7c_photos import map_photos
from photo_pose import estimate_pose
from prepare_dn7c_photo_calibration import solar_position


def load(path):
    return json.loads(path.read_text(encoding="utf-8-sig"))


def save(path, data):
    path.write_text(json.dumps(data, ensure_ascii=False, indent=2), encoding="utf-8")


def street_metadata(sector):
    result = {}
    for path in (sector / "audit-photo-cache").glob("*.json"):
        for photo in (load(path).get("result") or {}).get("data") or []:
            if "sequenceId" in photo and "sequenceIndex" in photo:
                result[f"https://kartaview.org/details/{photo['sequenceId']}/{photo['sequenceIndex']}"] = photo
    return result


def travel_direction(url, place, metadata, sequences):
    if url not in metadata:
        return {}
    raw = metadata[url]
    sequence, index = str(raw["sequenceId"]), int(raw["sequenceIndex"])
    route_bearing = place["route_azimuth_deg"]
    station = place["station_m"]
    position = np.asarray(place["camera_xz"])
    evidence = []
    for side in (-1, 1):
        for step in (3, 5, 8, 12):
            other = sequences.get((sequence, index + side * step))
            if not other or other.get("confidence") not in ("aligned", "approximate"):
                continue
            distance = (other["station_m"] - station) * side
            offset = (np.asarray(other["camera_xz"]) - position) * side
            horizontal = float(np.linalg.norm(offset))
            if not 6.0 <= abs(distance) <= 95.0 or not 4.0 <= horizontal <= 1.25 * abs(distance) + 10.0:
                continue
            if horizontal < abs(distance) * 0.43:
                continue
            azimuth = math.degrees(math.atan2(offset[0], -offset[1])) % 360.0
            heading_error = abs((azimuth - route_bearing + 180.0) % 360.0 - 180.0)
            sign = 1 if distance > 0 else -1
            if (heading_error < 80.0 and sign == 1) or (heading_error > 100.0 and sign == -1):
                evidence.append((sign, offset))
            break
    if not evidence or any(sign != evidence[0][0] for sign, _ in evidence):
        return {}
    sign = evidence[0][0]
    direction = sum((offset / np.linalg.norm(offset) for _, offset in evidence), start=np.zeros(2))
    bearing = math.degrees(math.atan2(direction[0], -direction[1])) % 360.0
    return {"camera_route_direction": sign, "travel_heading_deg": bearing,
            "travel_direction_source": "two_sided_sequence" if len(evidence) == 2 else "sequence"}


def references(args):
    mapped = load(args.mapped_catalog) if args.mapped_catalog else map_photos(args.sector)
    metadata = street_metadata(args.sector)
    sequences = {(str(row["sequenceId"]), int(row["sequenceIndex"])): mapped[url]
                 for url, row in metadata.items() if url in mapped}
    material = args.sector / "audit-materials"
    local = {}
    with (material / "sources.csv").open(encoding="utf-8-sig", newline="") as stream:
        for row in csv.DictReader(stream):
            image = material / row["local"]
            if image.is_file():
                local[row["source"]] = {"image": image.resolve().as_posix(), "credit": row["artist"],
                                         "license": row["license"], "license_url": row["license_url"]}
    candidates = [(url, item) for url, item in mapped.items()
                  if item["confidence"] in ("aligned", "approximate") and item.get("grid_heading_deg") is not None
                  and args.start * 1000 <= item["station_m"] <= args.end * 1000]
    candidates.sort(key=lambda hit: (hit[1]["station_m"], hit[0]))
    if args.fetch:
        folder = args.output / "source-cache"
        folder.mkdir(exist_ok=True)
        requests = []
        seen = set()
        for url, item in candidates:
            bin_id = int(item["station_m"] // args.spacing)
            photo = metadata.get(url, {})
            thumbnail = photo.get("fileurlLTh") or photo.get("imageLthUrl") or photo.get("fileurlTh")
            if url not in local and bin_id not in seen and thumbnail and thumbnail.startswith("https://cdn.kartaview.org/"):
                seen.add(bin_id)
                requests.append({"url": url, "thumb": thumbnail, "artist": "Grab and KartaView contributors",
                                 "license": "CC BY-SA 4.0", "license_url": "https://creativecommons.org/licenses/by-sa/4.0/"})
        requests = requests[:args.fetch]
        with ThreadPoolExecutor(max_workers=4) as pool:
            work = [(key_for(photo), photo) for photo in requests]
            downloads = pool.map(lambda item: local_photo(item, folder, False), work)
            for photo, (_, path, error) in zip(requests, downloads, strict=True):
                if path:
                    local[photo["url"]] = {"image": path.resolve().as_posix(), "credit": photo["artist"],
                                            "license": photo["license"], "license_url": photo["license_url"]}
                else:
                    print(f"{photo['url']}: {error}")
    bins = {}
    for url, place in candidates:
        if url not in local:
            continue
        bin_id = int(place["station_m"] // args.spacing)
        slot = (bin_id, int(place["grid_heading_deg"] // 60))
        rank = (place["confidence"] != "aligned", place["offset_m"])
        if slot not in bins or rank < bins[slot][0]:
            bins[slot] = (rank, url, place)
    choices = []
    # Spread the default batch over the route before adding extra angles in the same sector.
    by_bin = {}
    for (bin_id, _), entry in bins.items():
        by_bin.setdefault(bin_id, []).append(entry)
    for item in by_bin.values():
        item.sort(key=lambda value: value[0])
    for i in range(max(map(len, by_bin.values()), default=0)):
        subset = sorted((items[i] for items in by_bin.values() if len(items) > i), key=lambda hit: hit[2]["station_m"])
        slots = min(len(subset), args.limit - len(choices))
        if slots:
            choices.extend(subset[j] for j in np.linspace(0, len(subset) - 1, slots).astype(int))
    result = []
    for _, url, place in choices:
        motion = travel_direction(url, place, metadata, sequences)
        job = {**place, **local[url], **motion, "source": url, "kind": "road", "max_shift_m": 32, "fov_deg": 54}
        shot = metadata.get(url, {}).get("shotDate")
        if shot:
            moment = datetime.fromisoformat(shot)
            job["timestamp_basis"] = "explicit_offset" if moment.tzinfo else "assumed_utc"
            moment = (moment if moment.tzinfo else moment.replace(tzinfo=timezone.utc)).astimezone(timezone.utc)
            job["sun"] = solar_position(moment, job["lat"], job["lon"], job["grid_heading_deg"] - job["heading_deg"])
            job["captured_utc"] = moment.isoformat()
            job["season"] = ((moment.month % 12) // 3 - 1) % 4
        result.append(job)
    if args.references:
        commons = args.sector / "vidraru-photo-audit" / "commons.json"
        catalog = load(commons)["photos"] if commons.is_file() else {}
        for job in load(args.references)["views"]:
            if not args.start * 1000 <= job["station_m"] <= args.end * 1000:
                continue
            if "image" in job:
                image = args.references.parent / job["image"]
            elif job.get("local"):
                image = material / "photos" / job["local"]
            else:
                photo = catalog.get(job.get("commons"), {})
                if not photo.get("local"):
                    continue
                image = commons.parent / photo["local"]
            if not image.is_file():
                continue
            source = job.get("source") or job.get("reference")
            credentials = local.get(source, {})
            if job.get("commons") in catalog:
                photo = catalog[job["commons"]]
                credentials = {"credit": photo["artist"], "license": photo["license"], "license_url": photo["license_url"]}
            result.append({"max_shift_m": 160 if "camera_gps" in job else 32, **credentials, **job,
                           "source": source or "", "image": image.resolve().as_posix(),
                           "kind": "free" if "camera_gps" in job else "road"})
    return sorted(result, key=lambda row: row["station_m"])


@contextmanager
def render_slot(args, geometry_only):
    if geometry_only or args.render_slots is None or sys.platform != "win32":
        yield
        return
    import msvcrt

    directory = args.render_slots
    while True:
        for index in range(args.gpu_workers):
            with (directory / f"{index:02}.lock").open("a+b") as slot:
                slot.seek(0)
                try:
                    msvcrt.locking(slot.fileno(), msvcrt.LK_NBLCK, 1)
                except OSError:
                    continue
                try:
                    yield
                finally:
                    slot.seek(0)
                    msvcrt.locking(slot.fileno(), msvcrt.LK_UNLCK, 1)
                return
        time.sleep(0.35)


def render(args, phase, jobs, scene=None):
    folder = args.output / phase
    (folder / "frames").mkdir(parents=True, exist_ok=True)
    geometry_only = phase == "rays" and all("ray_pixels" in job for job in jobs)
    manifest = {"width": args.width, "height": round(args.width * 0.75),
                "settle_frames": args.settle_frames, "views": jobs, "camera_metadata": True,
                "probe_structures": geometry_only, "geometry_only": geometry_only,
                "audit_fast": args.fast_capture and phase in ("seeds", "route-scan")}
    override = scene if scene is not None else args.scene
    if override:
        manifest["corridor_scene"] = override
    path = folder / "views.json"
    if args.resume and (folder / "geometry.json").is_file() and path.is_file() and load(path) == manifest \
            and all("ray_pixels" in job or (folder / "frames" / f"{job['id']}.jpg").is_file() for job in jobs):
        return {row["id"]: row for row in load(folder / "geometry.json")}
    save(path, manifest)
    print(f"{phase}: {len(jobs)} views", flush=True)
    command = [str(args.godot), "--path", ".", "--disable-vsync", "--resolution", "320x240"]
    if geometry_only:
        command.extend(("--headless", "--fixed-fps", "60", "--max-fps", "120"))
    command.extend(("--script", "res://native/transfagarasan/capture_dn7c_audit.gd", "--", "--route=dn7c_full",
                    f"--audit-manifest={path.resolve().as_posix()}"))
    with render_slot(args, geometry_only):
        for attempt in range(2):
            log_name = "render.log" if attempt == 0 else "render-retry.log"
            with (folder / log_name).open("w", encoding="utf-8") as log:
                try:
                    subprocess.run(command, stdout=log, stderr=subprocess.STDOUT, check=True,
                                   timeout=max(180, 90 + len(jobs) * 7))
                    break
                except (subprocess.CalledProcessError, subprocess.TimeoutExpired) as error:
                    if attempt or geometry_only:
                        raise
                    print(f"{phase}: render error, retrying. {error}", flush=True)
                    time.sleep(2.0)
    records = {row["id"]: row for row in load(folder / "geometry.json")}
    if set(records) != {job["id"] for job in jobs}:
        raise RuntimeError(f"Incomplete capture: {folder}")
    return records


def image_gray(path):
    with Image.open(path) as image:
        gray = np.asarray(image.convert("L"))
    scale = min(1.0, 960 / gray.shape[1])
    return cv2.resize(gray, None, fx=scale, fy=scale, interpolation=cv2.INTER_AREA)


def road_lines(gray):
    width, height = 320, 240
    image = cv2.resize(gray, (width, height), interpolation=cv2.INTER_AREA)
    lines = cv2.HoughLinesP(cv2.Canny(image, 60, 135), 1, np.pi / 180, 22, minLineLength=25, maxLineGap=7)
    edges = [[], []]
    for x1, y1, x2, y2 in [] if lines is None else lines.reshape(-1, 4):
        if max(y1, y2) < height * 0.71 or min(y1, y2) < height * 0.49 or abs(y2 - y1) < 19:
            continue
        slope = (x2 - x1) / (y2 - y1)
        bottom = (x1 + (height - y1) * slope) / width
        middle = (x1 + (height * 0.67 - y1) * slope) / width
        if slope < -0.37 and -0.55 < bottom < 0.48 and 0.12 < middle < 0.59:
            edges[0].append((bottom, middle))
        elif slope > 0.37 and 0.52 < bottom < 1.55 and 0.41 < middle < 0.88:
            edges[1].append((bottom, middle))
    return [np.unique(points, axis=0) for points in edges]


def road_similarity(photo, frame):
    if any(not len(points) for points in [*photo, *frame]):
        return None
    distances = [float(np.min(np.linalg.norm(a[:, None] - b[None, :], axis=2))) for a, b in zip(photo, frame)]
    return float(np.exp(-4.0 * sum(distances)))


def features(gray):
    gray = cv2.createCLAHE(clipLimit=2.0, tileGridSize=(8, 8)).apply(gray)
    keypoints, descriptors = cv2.SIFT_create(nfeatures=1700, contrastThreshold=0.018).detectAndCompute(gray, None)
    if descriptors is not None:
        descriptors = np.sqrt(descriptors / np.maximum(descriptors.sum(axis=1, keepdims=True), 1e-8))
    return np.asarray([point.pt for point in keypoints], dtype=float).reshape(-1, 2) / gray.shape[::-1], descriptors


def match(photo_features, gray):
    uv, a = photo_features
    screen, b = features(gray)
    if a is None or b is None or min(len(a), len(b)) < 2:
        return [], 0
    matcher = cv2.BFMatcher()
    reverse = {pair[0].queryIdx: pair[0].trainIdx for pair in matcher.knnMatch(b, a, k=1) if pair}
    matches = [(p.queryIdx, p.trainIdx, p.distance / q.distance) for pair in matcher.knnMatch(a, b, k=2)
               if len(pair) == 2 for p, q in [pair] if q.distance > 0 and p.distance < 0.88 * q.distance
               and reverse.get(p.trainIdx) == p.queryIdx]
    unique = []
    cells_photo, cells_game = set(), set()
    for i, j, ratio in sorted(matches, key=lambda match: match[2]):
        photo_cell, game_cell = tuple((uv[i] * 60).astype(int)), tuple((screen[j] * 60).astype(int))
        if photo_cell not in cells_photo and game_cell not in cells_game:
            cells_photo.add(photo_cell)
            cells_game.add(game_cell)
            unique.append((i, j, ratio))
    if len(unique) >= 12:
        left = np.asarray([uv[i] for i, _, _ in unique])
        right = np.asarray([screen[j] for _, j, _ in unique])
        try:
            _, mask = cv2.findFundamentalMat(left, right, cv2.FM_RANSAC, 0.004, 0.99, 2000)
        except cv2.error:
            # Degenerate candidates still have the strict descriptor matches.
            mask = None
        if mask is not None and mask.size == len(unique) and int(mask.sum()) >= max(12, len(unique) // 2):
            subset = [row for row, keep in zip(unique, mask.ravel(), strict=True) if keep]
            return [(uv[i].tolist(), screen[j].tolist()) for i, j, _ in subset], len(unique)
    return [(uv[i].tolist(), screen[j].tolist()) for i, j, ratio in unique if ratio < 0.80], len(unique)


def camera_variants(ref, count):
    if "camera_gps" in ref or "camera_local" in ref:
        return [{}]
    if "travel_heading_deg" in ref:
        travel = ref["travel_heading_deg"]
        measured = ref["grid_heading_deg"]
        difference = (measured - travel + 180.0) % 360.0 - 180.0
        aim = (travel + np.clip(difference, -26.0, 26.0)) % 360.0
        variants = [
            {"road_camera": False, "fov_deg": 54, "grid_heading_deg": float(aim)},
            {"road_camera": True, "fov_deg": 45, "pitch_deg": -5},
            {"road_camera": True, "fov_deg": 61, "pitch_deg": 3},
            {"road_camera": False, "fov_deg": 52, "grid_heading_deg": travel, "pitch_deg": -2, "lateral_m": 2.0},
            {"road_camera": False, "fov_deg": 43, "grid_heading_deg": travel, "heading_offset_deg": -9},
            {"road_camera": False, "fov_deg": 57, "grid_heading_deg": travel, "heading_offset_deg": 9},
        ]
    else:
        variants = [
            {"road_camera": False, "fov_deg": 54},
            {"road_camera": True, "fov_deg": 45, "pitch_deg": -5},
            {"road_camera": True, "fov_deg": 61, "pitch_deg": 3},
            {"road_camera": True, "fov_deg": 52, "pitch_deg": -2, "lateral_m": 2.0},
            {"road_camera": False, "fov_deg": 43, "pitch_deg": 1, "heading_offset_deg": -7},
            {"road_camera": False, "fov_deg": 57, "pitch_deg": -4, "heading_offset_deg": 7},
        ]
    for offset in (-9.0, 9.0, -18.0, 18.0, -31.0, 31.0):
        variants.append({"road_camera": True, "fov_deg": 52, "pitch_deg": -3,
                         "camera_station_m": max(0.0, ref["station_m"] + offset)})
    return variants[:count]


def audit(args):
    args.output.mkdir(parents=True, exist_ok=True)
    (args.output / ".gdignore").touch()
    refs = references(args)
    manual = {}
    if args.ties:
        for item in load(args.ties):
            key = (item["source"], int(item["variant"]))
            uv, pixel = item["reference_uv"], item["game_uv"]
            if not all(len(point) == 2 and all(0 <= number <= 1 for number in point) for point in (uv, pixel)):
                raise ValueError(f"Invalid normalized pixel in {key}")
            manual.setdefault(key, []).append((uv, pixel))
    if not refs and not args.scan_step:
        report(args, [])
        print("No matching reference photographs within this range.")
        return
    photo_dir = args.output / "photos"
    photo_dir.mkdir(exist_ok=True)
    candidates = []
    for i, ref in enumerate(refs, 1):
        ref["id"] = f"photo-{i:04d}"
        with Image.open(ref.pop("image")) as original:
            picture = ImageOps.exif_transpose(original).convert("RGB")
            picture.thumbnail((args.width, args.width), Image.Resampling.LANCZOS)
            picture.save(photo_dir / f"{ref['id']}.jpg", quality=94)
            ref["size"] = list(picture.size)
        for j, variant in enumerate(camera_variants(ref, args.variants), 1):
            candidates.append({**ref, **variant, "id": f"{ref['id']}-{j}", "photo_id": ref["id"], "variant": j})
    seeds = render(args, "seeds", candidates) if candidates else {}
    cv2.setNumThreads(1)
    reference_images = {}
    for row in refs:
        if not row.get("anchors"):
            gray = image_gray(photo_dir / f"{row['id']}.jpg")
            reference_images[row["id"]] = (features(gray), road_lines(gray) if row["kind"] == "road" else None)

    def evaluate(job):
        if job["photo_id"] not in reference_images:
            return [], 0, None
        photo, photo_lines = reference_images[job["photo_id"]]
        gray = image_gray(args.output / "seeds/frames" / f"{job['id']}.jpg")
        matched, raw = match(photo, gray)
        road = road_similarity(photo_lines, road_lines(gray)) if photo_lines is not None else None
        return matched, raw, road

    with ThreadPoolExecutor(max_workers=args.workers) as pool:
        evaluations = dict(zip((job["id"] for job in candidates), pool.map(evaluate, candidates), strict=True))
    pairs = {key: value[0] for key, value in evaluations.items()}
    for job in candidates:
        annotated = manual.get((job.get("source"), job["variant"]))
        if annotated:
            pairs[job["id"]] = annotated
    ray_jobs = [{**job, "camera_local": seeds[job["id"]]["camera"], "ray_pixels": [p[1] for p in pairs[job["id"]]]}
                for job in candidates if len(pairs[job["id"]]) >= 10]
    rays = render(args, "rays", ray_jobs) if ray_jobs else {}
    best = {}
    estimates = {}
    available_landmarks = {}
    for job in candidates:
        key, photo_id = job["id"], job["photo_id"]
        world = [{"xyz": hit, "uv": pair[0]}
                 for hit, pair in zip(rays[key]["hits"], pairs[key], strict=True) if hit is not None] if key in rays else []
        anchors = job.get("anchors") or world
        solution = estimate_pose(anchors, job["size"], seeds[key]["camera"], job["max_shift_m"], args.max_error)
        previous = best.get(photo_id)
        if solution and (previous is None or solution["validation_median_px"] < previous[0]["validation_median_px"]):
            method = ("reference_anchors" if job.get("anchors") else "reviewed_pixels"
                      if (job.get("source"), job["variant"]) in manual else "image_features")
            best[photo_id] = (solution, key, method)
        count, raw, road = len(pairs[key]), evaluations[key][1], evaluations[key][2]
        available_landmarks[photo_id] = max(available_landmarks.get(photo_id, 0), len(anchors))
        rank = (min(count, 7) + 10 * (road or 0.0), raw, -job["variant"])
        if photo_id not in estimates or rank > estimates[photo_id][0]:
            estimates[photo_id] = (rank, key, count, raw, road)
    final = []
    results = []
    for ref in refs:
        photo_id = ref["id"]
        _, seed_id, n, raw, road = estimates[photo_id]
        row = {**ref, "candidate": seed_id, "feature_matches": n, "raw_matches": raw,
               "usable_3d_landmarks": available_landmarks[photo_id],
               "road_geometry_similarity": road, "status": "needs_landmarks"}
        if photo_id in best:
            fit, seed_id, method = best[photo_id]
            row.update(fit, candidate=seed_id, status="aligned", method=method)
            final.append({**ref, "camera_local": fit["pose"]})
        results.append(row)
    if final:
        render(args, "aligned", final)
        edge_folder = args.output / "edges"
        edge_folder.mkdir(exist_ok=True)
        for row in results:
            if row["status"] == "aligned":
                key = row["id"]
                row["edge_difference_by_band"] = edge_map(photo_dir / f"{key}.jpg",
                    args.output / "aligned/frames" / f"{key}.jpg", edge_folder / f"{key}.png")
    if args.compare_scene:
        locked = [{**row, "camera_local": row.get("pose") or seeds[row["candidate"]]["camera"]} for row in results]
        render(args, "comparison", locked, args.compare_scene)
    if args.scan_step:
        route = np.genfromtxt(args.sector / "dn7c.csv", names=True, delimiter=",")
        scan = []
        for station in np.arange(max(20, args.start * 1000), min(route["station_m"][-1] - 20, args.end * 1000), args.scan_step):
            for angle in (0, 90, 180, 270):
                a, b = [np.interp([station - 5, station + 5], route["station_m"], route[axis]) for axis in ("east_m", "north_m")]
                heading = (math.degrees(math.atan2(a[1] - a[0], b[1] - b[0])) + angle) % 360
                scan.append({"id": f"km-{round(station):06d}-{angle:03d}", "kind": "road", "station_m": station,
                             "camera_xz": [float(a.mean()), float(-b.mean())], "grid_heading_deg": heading, "fov_deg": 61})
        if scan:
            render(args, "route-scan", scan)
            route_scan_page(args.output / "route-scan", scan)
    report(args, results)
    print(f"{len(refs)} references; {len(final)} fitted; {len(refs)-len(final)} need landmarks. {args.output / 'index.html'}")

def edge_map(photo, render_path, output):
    masks = []
    for path in (photo, render_path):
        with Image.open(path) as image:
            gray = np.asarray(image.convert("L"))
        masks.append(cv2.Canny(cv2.GaussianBlur(gray, (5, 5), 0), 52, 124) > 0)
    a, b = masks
    kernel = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (9, 9))
    near_b = cv2.dilate(b.astype(np.uint8), kernel) != 0
    near_a = cv2.dilate(a.astype(np.uint8), kernel) != 0
    rgb = np.full(a.shape + (3,), 23, dtype=np.uint8)
    rgb[a & ~near_b] = [244, 145, 73]
    rgb[b & ~near_a] = [99, 167, 234]
    rgb[(a & near_b) | (b & near_a)] = [131, 224, 161]
    Image.fromarray(rgb).save(output)
    return [{"reference_unmatched": int((a[rows] & ~near_b[rows]).sum()) / max(1, int(a[rows].sum())),
             "game_unmatched": int((b[rows] & ~near_a[rows]).sum()) / max(1, int(b[rows].sum()))}
            for rows in np.array_split(np.arange(len(a)), 3)]


def route_scan_page(folder, jobs):
    rows = []
    for i in range(0, len(jobs), 4):
        station = jobs[i]["station_m"] / 1000
        images = "".join(f'<a href="frames/{job["id"]}.jpg"><img src="frames/{job["id"]}.jpg" '
                         f'alt="Azimut {job["grid_heading_deg"]:.0f}°" loading="lazy"></a>'
                         for job in jobs[i:i + 4])
        rows.append(f"<section><h2>Km {station:.3f}</h2><div>{images}</div></section>")
    (folder / "index.html").write_text(
        '<!doctype html><html lang="ro"><meta charset="utf-8"><title>OpenGlobe · patru unghiuri</title>'
        '<style>body{background:#121920;color:#e8eef3;font:16px system-ui;margin:2rem}'
        'section div{display:grid;grid-template-columns:repeat(4,1fr);gap:.6rem}img{width:100%}</style>'
        '<h1>Vederi de inspecție DN7C</h1>' + "\n".join(rows) + '</html>', encoding="utf-8")


def report(args, results):
    meta = load(args.sector / "sector.json")
    track = np.genfromtxt(args.sector / meta["route_csv"], names=True, delimiter=",")
    route_station = track["station_m"]
    bridge_stations = route_station[track["bridge"] != 0]
    prior = args.output / "review-sectors.json"
    previous = {row["start_m"]: row for row in load(prior)} if prior.is_file() else {}
    sectors = {}
    for row in results:
        at = row["station_m"]
        start = math.floor(at / args.review_span) * args.review_span
        sector = sectors.setdefault(start, {"start_m": start, "end_m": min(start + args.review_span, meta["length_m"]),
                                            "review": previous.get(start, {}).get("review", {"relief": [], "road": [], "structures": []}),
                                            "photos": [], "aligned": 0, "mapped_structures": []})
        sector["photos"].append(row["id"])
        sector["aligned"] += row["status"] == "aligned"
        spans = meta.get("mesh", {}).get("tunnel_spans", [])
        row["mapped_structures"] = sorted({span["kind"] for span in spans if span["route_index"] == 0
                                          and span["start_m"] - 150 <= at <= span["end_m"] + 150})
        dam = meta.get("vidraru_crest_station_m")
        if dam and dam[0] - 180 <= at <= dam[1] + 180:
            row["mapped_structures"].append("dam")
        if np.any(np.abs(bridge_stations - at) <= 150):
            row["mapped_structures"].append("bridge")
        sector["mapped_structures"] = sorted(set(sector["mapped_structures"]) | set(row["mapped_structures"]))
        ends = np.interp([at - 25, at + 25], route_station, track["elevation_m"])
        row["observed_road_grade_pct"] = round(float((ends[1] - ends[0]) * 2), 1)
    save(args.output / "results.json", results)
    save(args.output / "review-sectors.json", list(sectors.values()))
    cards = []
    for ref in results:
        key = ref["id"]
        src = f"photos/{key}.jpg"
        aligned = ref["status"] == "aligned"
        game = f"aligned/frames/{key}.jpg" if aligned else f"seeds/frames/{ref['candidate']}.jpg"
        outcome = (f'{ref["validation_median_px"]:.1f} px eroare mediană pe repere de validare · '
                   f'{100*ref["landmark_coverage"]:.0f}% distribuție în imagine · {ref["median_landmark_distance_m"]:.1f} m până la repere'
                   if aligned else f'Poziție estimată · {ref["feature_matches"]} perechi filtrate · {ref["usable_3d_landmarks"]} repere 3D · verificare necesară')
        motion = ""
        if "travel_heading_deg" in ref:
            direction = "kilometraj crescător" if ref["camera_route_direction"] > 0 else "kilometraj descrescător"
            motion = f'<p>Sens din secvența GPS · {direction} · azimut {ref["travel_heading_deg"]:.0f}°</p>'
        source = escape(ref.get("source", ""), quote=True)
        credit = escape(ref.get("credit", ""))
        license_name = escape(ref.get("license", ""))
        license_url = escape(ref.get("license_url", ""), quote=True)
        variants = [path for path in sorted((args.output / "seeds/frames").glob(f"{key}-*.jpg"))]
        options = "".join(f'<option value="{path.stem.rsplit("-", 1)[1]}">Cadru {path.stem.rsplit("-", 1)[1]}</option>'
                          for path in variants)
        edge_link = f'<p><a href="edges/{key}.png">Diferențe de contur</a></p>' if aligned else ""
        compared = (f'<details><summary>Geometria alternativă din aceeași poziție</summary>'
                    f'<div class="pair"><img src="{game}" alt="Scenă de bază" loading="lazy">'
                    f'<img src="comparison/frames/{key}.jpg" alt="Scenă alternativă" loading="lazy"></div></details>'
                    if args.compare_scene else "")
        cards.append(f"""<section>
<h2>Km {ref['station_m']/1000:.3f} · {key}</h2><p>{outcome}. {escape(", ".join(ref["mapped_structures"]))}</p>
{motion}
<div class="pair"><img src="{src}" alt="Fotografie" loading="lazy"><img src="{game}" alt="Cadru din joc" loading="lazy"></div>
<details><summary>Suprapunere</summary><div class="overlay"><img src="{src}" alt="Fotografie" loading="lazy">
<img src="{game}" alt="Joc" loading="lazy"></div><label>Opacitate joc <input type="range" min="0" max="1" step=".05" value=".5"
oninput="this.parentElement.previousElementSibling.style.setProperty('--mix',this.value)"></label></details>
{edge_link}
{compared}
<details class="ties" data-source="{source}" data-id="{key}"><summary>Adaugă repere comune</summary>
<p>Fă clic pe un reper fix în fotografie, apoi pe același reper în joc. Alege minimum 10 puncte răspândite în cadru și la distanțe diferite.</p>
<label>Cadru din joc <select>{options}</select></label>
<div class="pair"><img class="reference" src="{src}" alt="Fotografie pentru repere" loading="lazy">
<img class="seed" src="seeds/frames/{key}-1.jpg" alt="Cadru inițial pentru repere" loading="lazy"></div>
<output></output></details>
<p><a href="{source}">Sursă</a> · {credit} · <a href="{license_url}">{license_name}</a></p></section>""")
    scan_link = ('<p><a href="route-scan/index.html">Parcursul în patru unghiuri</a></p>'
                 if args.scan_step and (args.output / "route-scan/index.html").is_file() else "")
    (args.output / "index.html").write_text("""<!doctype html><html lang="ro"><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1"><title>OpenGlobe · audit fotografic DN7C</title>
<style>body{background:#121920;color:#e8eef3;font:16px system-ui;max-width:92rem;margin:2rem auto;padding:0 1rem}
a{color:#8cd2ff}section{border-top:1px solid #536775;margin-top:1.6rem}.pair{display:flex;gap:.8rem}
.pair img{width:calc(50% - .4rem);object-fit:contain;align-self:start}.ties img{cursor:crosshair}.overlay{position:relative;width:min(100%,960px)}
.overlay img{display:block;width:100%}.overlay img+img{position:absolute;inset:0;opacity:var(--mix,.5)}</style>
<h1>Audit fotografic DN7C</h1><p>Cadrul din joc păstrează proiecția camerei. Eroarea indică potrivirea reperelor verificate.
O poziție estimată cere verificare vizuală. Diferențele de relief și construcție rămân vizibile.</p>
<p><a href="review-sectors.json">Sectoare pentru revizuire</a> · <a href="results.json">Rezultate pe cadru</a></p>
<button id="export" disabled>Descarcă reperele</button>
""" + scan_link + "\n".join(cards) + """
<script>
const pairs = [];
const exportButton = document.querySelector('#export');
function point(event) {
  const box = event.target.getBoundingClientRect();
  return [(event.clientX - box.left) / box.width, (event.clientY - box.top) / box.height];
}
for (const panel of document.querySelectorAll('.ties')) {
  let reference = null;
  const choice = panel.querySelector('select');
  const seed = panel.querySelector('.seed');
  const output = panel.querySelector('output');
  choice.onchange = () => {
    reference = null;
    seed.src = 'seeds/frames/' + panel.dataset.id + '-' + choice.value + '.jpg';
    output.textContent = '';
  };
  panel.querySelector('.reference').onclick = event => {
    reference = point(event);
    output.textContent = 'Alege reperul corespondent din cadru.';
  };
  seed.onclick = event => {
    if (!reference || !panel.dataset.source) return;
    pairs.push({source: panel.dataset.source, variant: Number(choice.value), reference_uv: reference, game_uv: point(event)});
    reference = null;
    output.textContent = pairs.filter(p => p.source === panel.dataset.source && p.variant === Number(choice.value)).length + ' repere alese pentru acest cadru';
    exportButton.disabled = false;
  };
}
exportButton.onclick = () => {
  const link = document.createElement('a');
  link.download = 'dn7c-ties.json';
  link.href = URL.createObjectURL(new Blob([JSON.stringify(pairs, null, 2)], {type:'application/json'}));
  link.click();
  setTimeout(() => URL.revokeObjectURL(link.href), 500);
};
</script></html>
""", encoding="utf-8")


def run_shards(args):
    args.output.mkdir(parents=True, exist_ok=True)
    (args.output / ".gdignore").touch()
    boundaries = np.linspace(args.start, args.end, args.shards + 1)
    slots = args.output / "render-slots"
    slots.mkdir(exist_ok=True)
    catalog = args.output / "mapped-catalog.json"
    save(catalog, map_photos(args.sector))

    def run(index):
        begin, end = boundaries[index:index + 2]
        if index < args.shards - 1:
            end = np.nextafter(end, begin)
        name = f"sector-{index+1:02d}"
        folder = args.output / name
        folder.mkdir(exist_ok=True)
        limit = (args.limit + args.shards - index - 1) // args.shards
        fetch = (args.fetch + args.shards - index - 1) // args.shards
        command = [sys.executable, "-X", "utf8", __file__, "--godot", str(args.godot), "--output", str(folder),
                   "--sector", str(args.sector), "--mapped-catalog", str(catalog),
                   "--render-slots", str(slots), "--gpu-workers", str(args.gpu_workers),
                   "--start", str(begin), "--end", str(end), "--limit", str(limit),
                   "--fetch", str(fetch), "--scan-step", str(args.scan_step), "--variants", str(args.variants),
                   "--width", str(args.width), "--workers", str(max(1, args.workers // min(args.shard_workers, args.shards))),
                   "--spacing", str(args.spacing), "--review-span", str(args.review_span),
                   "--settle-frames", str(args.settle_frames), "--max-error", str(args.max_error)]
        for flag, value in (("--references", args.references), ("--ties", args.ties), ("--scene", args.scene),
                            ("--compare-scene", args.compare_scene)):
            if value:
                command.extend((flag, str(value)))
        if args.resume:
            command.append("--resume")
        if args.fast_capture:
            command.append("--fast-capture")
        print(f"{name}: km {begin:.3f}–{end:.3f}", flush=True)
        with (folder / "pipeline.log").open("w", encoding="utf-8") as log:
            env = {**os.environ, "OPENBLAS_NUM_THREADS": "1", "OMP_NUM_THREADS": "1", "MKL_NUM_THREADS": "1"}
            status = subprocess.run(command, stdout=log, stderr=subprocess.STDOUT, env=env).returncode
        rows = load(folder / "results.json") if status == 0 else []
        return {"name": name, "start_km": float(begin), "end_km": float(end), "exit_code": status,
                "photos": len(rows), "aligned": sum(row["status"] == "aligned" for row in rows),
                "scan_frames": len(list((folder / "route-scan/frames").glob("*.jpg"))) if args.scan_step else 0}

    def publish(runs):
        save(args.output / "batch.json", runs)
        links = []
        completed = {row["name"]: row for row in runs}
        for index in range(args.shards):
            name = f"sector-{index+1:02d}"
            row = completed.get(name)
            begin, end = boundaries[index:index + 2]
            label = f'Km {begin:.1f}–{end:.1f}'
            if row:
                label += (f' · {row["photos"]} fotografii, {row["aligned"]} aliniate, {row["scan_frames"]} vederi · '
                          + (f'<a href="{name}/index.html">Raport</a>' if row["exit_code"] == 0 else "Eșuat"))
            else:
                label += " · În așteptare sau în lucru"
            links.append(f'<li>{label} · <a href="{name}/pipeline.log">Log</a></li>')
        (args.output / "index.html").write_text(
            '<!doctype html><html lang="ro"><meta charset="utf-8"><title>OpenGlobe · loturi DN7C</title>'
            f'<h1>Audit DN7C pe sectoare</h1><p>{len(runs)} din {args.shards} sectoare procesate</p>'
            '<ul>' + "\n".join(links) + '</ul></html>', encoding="utf-8")

    runs = []
    publish(runs)
    with ThreadPoolExecutor(max_workers=min(args.shard_workers, args.shards)) as pool:
        futures = [pool.submit(run, index) for index in range(args.shards)]
        for future in as_completed(futures):
            row = future.result()
            runs.append(row)
            runs.sort(key=lambda result: result["name"])
            print(f'{row["name"]}: exit {row["exit_code"]}, {row["photos"]} photos, {row["aligned"]} aligned', flush=True)
            publish(runs)
    if any(row["exit_code"] for row in runs):
        raise SystemExit(f"One or more sectors failed. See {args.output / 'index.html'}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--sector", type=Path, default=Path("build/DN7C"))
    parser.add_argument("--output", type=Path, default=Path("build/DN7C/route-overlap-audit"))
    parser.add_argument("--godot", type=Path, default=Path(os.environ["LOCALAPPDATA"]) /
                        "OpenGlobeToolchain/Godot-4.5.1/Godot_v4.5.1-stable_win64_console.exe")
    parser.add_argument("--references", type=Path)
    parser.add_argument("--ties", type=Path, help="Reviewed point pairs exported by the overlay report")
    parser.add_argument("--scene", help="Optional res:// path to a staged corridor scene")
    parser.add_argument("--compare-scene", help="Re-render with another corridor scene from exactly the same poses")
    parser.add_argument("--start", type=float, default=0, help="Start kilometre")
    parser.add_argument("--end", type=float, default=150, help="End kilometre")
    parser.add_argument("--limit", type=int, default=150, help="Max cached street photographs")
    parser.add_argument("--spacing", type=float, default=275, help="Station bin size in metres")
    parser.add_argument("--review-span", type=int, default=2500, help="Review sector length in metres")
    parser.add_argument("--scan-step", type=float, default=0, help="Optional four-angle game survey spacing in metres")
    parser.add_argument("--fetch", type=int, default=0, help="Attempt to fetch up to this many additional cached KartaView references")
    parser.add_argument("--variants", type=int, choices=range(1, 13), default=3)
    parser.add_argument("--width", type=int, default=960, help="Maximum frame dimensions in pixels")
    parser.add_argument("--workers", type=int, default=6)
    parser.add_argument("--shards", type=int, default=1, help="Split the range into independent sectors")
    parser.add_argument("--shard-workers", type=int, default=3, help="Maximum concurrent sector renderers")
    parser.add_argument("--settle-frames", type=int, default=4)
    parser.add_argument("--max-error", type=float, default=0.007, help="Maximum landmark error as a fraction of image diagonal")
    parser.add_argument("--resume", action="store_true")
    parser.add_argument("--fast-capture", action="store_true", help="Reduce rendering cost for the camera search and survey")
    parser.add_argument("--mapped-catalog", type=Path, help=argparse.SUPPRESS)
    parser.add_argument("--render-slots", type=Path, help=argparse.SUPPRESS)
    parser.add_argument("--gpu-workers", type=int, default=4, help="Maximum simultaneous Vulkan captures on Windows")
    args = parser.parse_args()
    if not (0 <= args.start < args.end and args.limit >= 0 and args.spacing > 0 and args.review_span > 0
            and args.scan_step >= 0 and args.fetch >= 0 and args.width >= 128 and args.workers > 0
            and args.shards >= 1 and args.shard_workers >= 1 and args.gpu_workers >= 1
            and args.settle_frames >= 1 and 0 < args.max_error <= 0.025):
        parser.error("Invalid route range, sample sizes or pose threshold.")
    (run_shards if args.shards > 1 else audit)(args)
