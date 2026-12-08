"""Capture the DN7C and pair each view with georeferenced photographic evidence."""

import argparse
from bisect import bisect_left
from concurrent.futures import ThreadPoolExecutor
import csv
from html import escape, unescape
import hashlib
from itertools import groupby
import json
import math
import os
from pathlib import Path
import re
import subprocess
from threading import Lock
from time import monotonic, sleep
from urllib.parse import urlencode, urlsplit
from urllib.error import HTTPError
from urllib.request import Request, urlopen


ROOT = Path(__file__).resolve().parents[2]
COMMONS = "https://commons.wikimedia.org"
KARTAVIEW = "https://api.kartaview.org/2.0/photo/"
PANORAMAX = "https://api.panoramax.xyz/api/search"
REQUEST_LOCK = Lock()
NEXT_REQUEST = 0.0
PAUSED_ENDPOINTS = set()
CURATED = {
    "dam": ["Barrage Vidraru-Top.jpg",
            "DN7C road sign to Bâlea Lac with a sleeping dog, Vidraru Dam (IMG 4161).jpg"],
    "portal_vidraru": ["Tunel u přehrady Vidraru.JPG"],
    "portal_balea": ["RO SB Transfagarasan 335.jpg", "Tunel.transfogaraski875m2027mnpm.jpg"],
    "bridge_vidraru": ["TransfagarasanViadukt.JPG"],
}


def route_views(samples, meta, step, quick):
    stations = [float(row["station_m"]) for row in samples]

    def row_at(at):
        i = min(bisect_left(stations, at), len(stations) - 1)
        if i and at - stations[i - 1] < stations[i] - at:
            i -= 1
        return samples[i]

    views = []

    def add(at, kind, label, **extra):
        at = min(max(at, 0.1), stations[-1] - 0.1)
        target = float(extra.get("target_m", at))
        here, subject = row_at(at), row_at(target)
        look_at = row_at(float(extra.get("target_m", at + extra.get("direction", 1) * 24)))
        dlat = float(look_at["latitude"]) - float(here["latitude"])
        dlon = float(look_at["longitude"]) - float(here["longitude"])
        bearing = math.degrees(math.atan2(dlon * math.cos(math.radians(float(here["latitude"]))), dlat)) % 360
        views.append({"kind": kind, "label": label, "station_m": round(at, 3),
                      "lat": float(here["latitude"]), "lon": float(here["longitude"]),
                      "target_lat": float(subject["latitude"]), "target_lon": float(subject["longitude"]),
                      "bearing_deg": round(bearing, 1),
                      **extra})

    if not quick:
        for at in range(0, math.ceil(stations[-1]), step):
            add(at, "road", "Drum", direction=1 if at < 24 else -1)
        add(stations[-1], "road", "Capăt DN7C", direction=-1)
    first, last = meta["vidraru_crest_station_m"]
    embed = max(0.0, (307.0 - (last - first)) / 2.0)
    cuts = [(first - embed - 8.0, first + 12.0), (first + 12.0, (first + last) / 2),
            ((first + last) / 2, last - 12.0), (last - 12.0, last + embed + 8.0)]
    for i, (start, end) in enumerate(cuts):
        add((start + end) / 2, "dam", "Vidraru · coronament și racord",
            direction=1 if i < 2 else -1, reference_group="dam",
            scan_begin_m=start, scan_end_m=end, scan_count=math.ceil((end - start) / 2.0) + 1)
    for span in meta["mesh"]["tunnel_spans"]:
        if span["route_index"] != 0:
            continue
        begin, end = span["start_m"], span["end_m"]
        if quick and not (57000 <= begin < 62500 or 114650 <= begin < 115100):
            continue
        for portal, direction in ((begin, 1), (end, -1)):
            ref = ("portal_balea" if 114650 <= begin < 115100 else
                   "portal_vidraru" if abs(portal - 61427.63) < 260.0 else "")
            add(portal - direction * 13.0, "portal", "Galerie" if span["kind"] == "avalanche_gallery" else "Portal",
                target_m=portal, direction=direction, reference_group=ref)

    def bridge_class(row):
        if row["tunnel"] == "1":
            return ""
        if row["bridge"] == "1":
            return "bridge"
        clearance = float(row["elevation_m"]) - float(row["dem_m"])
        if clearance >= 1.8 and not first - 40 <= float(row["station_m"]) <= last + 45:
            return "bridge_candidate"
        return ""

    for kind, group in groupby(samples, bridge_class):
        items = list(group)
        if not kind:
            continue
        a, b = float(items[0]["station_m"]), float(items[-1]["station_m"])
        center = (a + b) / 2
        if b - a < (2.0 if kind == "bridge" else 7.0):
            continue
        if quick and not (59000 <= center <= 60400 or 116400 <= center <= 119300):
            continue
        add(center, kind, "Pod cartografiat" if kind == "bridge" else "Sector ridicat de verificat",
            span_m=round(b - a, 2), reference_group="bridge_vidraru" if 59000 <= center <= 60400 else "")
    views.sort(key=lambda view: view["station_m"])
    for i, view in enumerate(views, 1):
        view["id"] = f"{i:04d}-{round(view['station_m'] * 10):07d}"
    return views


def fetch_json(endpoint, params, cache):
    global NEXT_REQUEST
    url = endpoint + "?" + urlencode(params)
    filename = cache / f"{hashlib.sha256(url.encode()).hexdigest()}.json"
    if not filename.exists():
        request = Request(url,
                          headers={"User-Agent": "OpenGlobe-DN7C-Audit/1.0 (desktop route imagery comparison)"})
        with REQUEST_LOCK:
            if endpoint in PAUSED_ENDPOINTS:
                raise ValueError("Sursa a limitat cererile. Se utilizează răspunsurile deja în cache.")
            sleep(max(0.0, NEXT_REQUEST - monotonic()))
            NEXT_REQUEST = monotonic() + 0.45
        try:
            with urlopen(request, timeout=12) as result:
                data = json.load(result)
        except HTTPError as error:
            if error.code == 429:
                with REQUEST_LOCK:
                    PAUSED_ENDPOINTS.add(endpoint)
            raise
        if "error" in data:
            raise ValueError(data["error"].get("code", "Commons API error"))
        filename.write_text(json.dumps(data, ensure_ascii=False), encoding="utf-8")
    return json.loads(filename.read_text(encoding="utf-8"))


def commons_query(params, cache):
    data = fetch_json(COMMONS + "/w/api.php", {"action": "query", "format": "json", "formatversion": 2, **params}, cache)
    return data.get("query", {}).get("pages", [])


def photo_distance(lat, lon, photo_lat, photo_lon):
    return math.hypot((photo_lat - lat) * 111200,
                      (photo_lon - lon) * 111200 * math.cos(math.radians(lat)))


def street_references(views, sequences, cache, errors):
    street = []
    for sequence in sequences:
        for page in range(1, 61):
            try:
                body = fetch_json(KARTAVIEW, {"sequenceId": sequence, "page": page, "itemsPerPage": 150}, cache)
                result = body.get("result") or {}
                if body.get("status", {}).get("apiCode") not in (600, 601, 602):
                    raise ValueError(f"KartaView status code {body.get('status', {}).get('apiCode')}")
            except (OSError, ValueError) as error:
                errors.append(f"KartaView {sequence} / {page}: {error}")
                break
            for photo in result.get("data") or []:
                thumb = photo.get("fileurlTh") or photo.get("fileurlLTh")
                if not thumb or photo.get("projection") == "SPHERE":
                    continue
                try:
                    lat, lon, heading = (float(photo[key]) for key in ("lat", "lng", "heading"))
                except (KeyError, ValueError, TypeError):
                    continue
                street.append((lat, lon, heading, photo, thumb))
            if not (result.get("data") and result.get("hasMoreData")):
                break
    matches = {}
    for view in views:
        options = []
        is_bridge = view["kind"].startswith("bridge")
        for lat, lon, heading, photo, thumb in street:
            if abs(lat - view["lat"]) > 0.0007 or abs(lon - view["lon"]) > 0.001:
                continue
            distance = photo_distance(view["lat"], view["lon"], lat, lon)
            angle = abs((heading - view["bearing_deg"] + 180) % 360 - 180)
            if distance <= 65.0 and (is_bridge or angle <= 48.0):
                options.append((distance + (0.0 if is_bridge else 0.65 * angle),
                                distance, angle, lat, lon, heading, photo, thumb))
        if not options:
            continue
        _, distance, angle, lat, lon, heading, photo, thumb = min(options, key=lambda match: match[0])
        context = "vedere de pe drum" if is_bridge else f"diferență de orientare {round(angle)}°"
        matches[view["id"]] = {
            "title": f"KartaView · {(photo.get('shotDate') or '')[:10]}",
            "url": f"https://kartaview.org/details/{photo['sequenceId']}/{photo['sequenceIndex']}",
            "thumb": thumb, "artist": "© Grab and KartaView Contributors", "license": "CC BY-SA 4.0",
            "license_url": "https://creativecommons.org/licenses/by-sa/4.0/",
            "relation": f"La {round(distance)} m de cameră · {context}",
            "heading": heading, "coordinates": [{"lat": lat, "lon": lon}],
        }
    return matches


def panoramax_references(views, cache, errors):
    lats = [view["lat"] for view in views]
    lons = [view["lon"] for view in views]
    bbox = [min(lons) - 0.003, min(lats) - 0.003, max(lons) + 0.003, max(lats) + 0.003]
    try:
        body = fetch_json(PANORAMAX, {"bbox": ",".join(f"{value:.5f}" for value in bbox), "limit": 100}, cache)
    except (OSError, ValueError) as error:
        errors.append(f"Panoramax: {error}")
        return {}
    matches = {}
    for view in views:
        close = []
        for photo in body.get("features", []):
            position = (photo.get("geometry") or {}).get("coordinates", [])
            thumb = photo.get("assets", {}).get("thumb", {}).get("href")
            if len(position) < 2 or not thumb:
                continue
            lon, lat = position[:2]
            distance = photo_distance(view["target_lat"], view["target_lon"], lat, lon)
            if distance <= 220.0:
                close.append((distance, photo, thumb, lat, lon))
        if not close:
            continue
        distance, photo, thumb, lat, lon = min(close, key=lambda match: match[0])
        props = photo.get("properties", {})
        url = f"https://explore.panoramax.fr/#focus=pic&pic={photo['id']}"
        license_name = props.get("license", "")
        license_url = "https://creativecommons.org/licenses/by-sa/4.0/" if license_name == "CC-BY-SA-4.0" else url
        matches[view["id"]] = {
            "title": f"Panoramax · {props.get('datetime', '')[:10]}", "url": url, "thumb": thumb,
            "artist": props.get("geovisio:producer", "Panoramax"), "license": license_name, "license_url": license_url,
            "relation": f"La {round(distance)} m de reper · unghiul de verificat",
            "heading": props.get("view:azimuth"), "coordinates": [{"lat": lat, "lon": lon}],
        }
    return matches


def check_street_thumbnails(photos, errors):
    servers = {}
    for photo in photos.values():
        host = urlsplit(photo["thumb"]).netloc
        if host not in servers:
            request = Request(photo["thumb"], headers={"User-Agent": "OpenGlobe-DN7C-Audit/1.0"})
            try:
                with urlopen(request, timeout=4) as response:
                    servers[host] = response.headers.get_content_type().startswith("image/")
            except OSError as error:
                servers[host] = False
                errors.append(f"Serverul miniaturilor {host}: {error}")
        if not servers[host]:
            photo["thumb"] = ""


def reference(page, relation):
    title = page["title"]
    info = next(iter(page.get("imageinfo", [])), {})
    metadata = info.get("extmetadata", {})

    def value(key):
        return unescape(re.sub(r"<[^>]*>", "", metadata.get(key, {}).get("value", ""))).strip()

    if not info.get("thumburl"):
        return None
    return {"title": title.removeprefix("File:"), "url": info["descriptionurl"],
            "thumb": info["thumburl"], "artist": value("Artist"), "license": value("LicenseShortName"),
            "license_url": value("LicenseUrl"), "relation": relation,
            "heading": value("GPSImgDirection"), "coordinates": page.get("coordinates", [])}


def references(views, cache, workers, offline, sequences):
    cache.mkdir(parents=True, exist_ok=True)
    props = {"prop": "imageinfo|coordinates", "iiprop": "url|extmetadata", "iiurlwidth": 640,
             "iiextmetadatafilter": "Artist|LicenseShortName|LicenseUrl|GPSImgDirection"}
    curated = {}
    errors = []
    selected = {name for view in views for name in CURATED.get(view.get("reference_group"), ())}
    if offline:
        return {}, errors
    street = street_references(views, sequences, cache, errors)
    panoramic = panoramax_references(views, cache, errors)
    check_street_thumbnails(street, errors)
    if selected:
        try:
            pages = commons_query({**props, "titles": "|".join(f"File:{title}" for title in sorted(selected))}, cache)
            for page in pages:
                info = reference(page, "Reper documentat · unghiul camerei diferă")
                if info:
                    curated[info["title"]] = info
        except (OSError, ValueError) as error:
            errors.append(f"Referințe selectate: {error}")
    def location_key(view):
        return round(view["target_lat"], 2), round(view["target_lon"], 2)

    # Keep a geographical fallback even when only street-view metadata are reachable.
    buckets = {location_key(view) for view in views}

    def nearby(point):
        try:
            pages = commons_query({**props, "generator": "geosearch", "ggsprimary": "all",
                                   "ggsnamespace": 6, "ggsradius": 1000, "ggslimit": 35,
                                   "ggscoord": "|".join(map(str, point))}, cache)
            photos = [info for page in sorted(pages, key=lambda page: page.get("index", 99))
                      if (info := reference(page, "În apropiere · subiectul și unghiul de verificat"))]
            return point, photos, ""
        except (OSError, ValueError) as error:
            return point, [], str(error)

    with ThreadPoolExecutor(max_workers=workers) as pool:
        by_location = {}
        for key, photos, error in pool.map(nearby, sorted(buckets)):
            by_location[key] = photos
            if error:
                errors.append(f"{key}: {error}")
    matched = {}
    for view in views:
        location = location_key(view)
        known = [curated[title] for title in CURATED.get(view.get("reference_group"), ()) if title in curated]
        nearby_matches = []
        for item in by_location.get(location, []):
            if not item["coordinates"]:
                continue
            point = item["coordinates"][0]
            offset = photo_distance(view["target_lat"], view["target_lon"], point["lat"], point["lon"])
            if offset <= 220.0:
                nearby_matches.append((offset, item))
        closest = [dict(item, relation=f"La {round(metres)} m de reper · unghiul de verificat")
                   for metres, item in sorted(nearby_matches, key=lambda match: match[0])[:2]]
        additional = [source[view["id"]] for source in (panoramic, street) if view["id"] in source]
        matched[view["id"]] = list({item["url"]: item for item in [*known, *closest, *additional]}.values())
    return matched, errors


def findings(view, geometry):
    items = []
    hits = geometry.get("concrete_intrusions", [])
    if hits:
        worst = max(hits, key=lambda hit: hit["above_road_m"])
        stations = [hit["station_m"] for hit in hits]
        items.append(f"Beton peste asfalt la km {min(stations)/1000:.3f}–{max(stations)/1000:.3f}. "
                     f"{len(hits)} din {geometry['asphalt_probes']} probe, până la {worst['above_road_m']:.3f} m "
                     f"la km {worst['station_m']/1000:.3f}.")
    missing = geometry.get("uncovered_lining", [])
    if missing and view["label"] != "Galerie":
        items.append(f"Racord de portal de verificat. La {len(missing)}/{geometry['cover_probes']} probe "
                     "a fost detectată bolta, iar terenul de deasupra lipsește pe verticala probei.")
    if geometry.get("has_deck_structure") is False:
        depth = geometry["ground_below_m"]
        if view["kind"] == "bridge":
            items.append("Pod cartografiat. Proba din ax caută tablierul sub asfalt și nu l-a întâlnit.")
        elif depth is not None and depth >= 1.45:
            items.append(f"Asfalt ridicat cu {depth:.2f} m peste teren, fără tablier detectat în ax. "
                         "Candidat pentru verificare în fotografie.")
    return items


def report(out, views, geometry, photos, errors):
    geometry = {row["id"]: row for row in geometry}
    table = []
    details = []
    cards = []
    for view in views:
        key = view["id"]
        probes = geometry.get(key, {})
        differences = findings(view, probes)
        references_here = photos.get(key, [])
        row = {**view, "frame": f"frames/{key}.jpg", "findings": differences,
               "geometry": probes, "references": references_here}
        table.append(row)
        station = view.get("target_m", view["station_m"]) / 1000
        heading = f"km {station:.3f} · {view['label']}"
        if differences:
            details.append(f"- **{heading}** · {' '.join(differences)}")
        images = []
        for image in references_here:
            link, thumb = escape(image["url"], quote=True), escape(image["thumb"], quote=True)
            credit = escape(" · ".join(filter(None, (image["artist"], image["license"]))))
            license_url = escape(image["license_url"], quote=True)
            preview = (f'<a href="{link}"><img loading="lazy" src="{thumb}" alt="{escape(image["title"])}"></a>'
                       if thumb else '<p>Miniatura sursei este indisponibilă.</p>')
            images.append(f'<figure>{preview}'
                          f'<figcaption>{escape(image["relation"])}<br><a href="{link}">{escape(image["title"])}</a>'
                          f'<br><a href="{license_url}">{credit}</a></figcaption></figure>')
        flags = "".join(f"<li>{escape(item)}</li>" for item in differences)
        camera = f"https://www.openstreetmap.org/?mlat={view['lat']}&mlon={view['lon']}#map=18/{view['lat']}/{view['lon']}"
        cards.append(f'<article id="{key}" data-kind="{view["kind"]}" data-flagged="{int(bool(differences))}">'
                     f'<h2>{escape(heading)}</h2><p><a href="{camera}">Poziția camerei pe hartă</a></p><ul>{flags}</ul>'
                     f'<div class="pair"><figure><a href="{row["frame"]}"><img loading="lazy" src="{row["frame"]}" '
                     'alt="Captură din joc"></a><figcaption>OpenGlobe</figcaption></figure>'
                     f'{"".join(images) or "<p>Nu a fost găsită o fotografie pentru acest punct.</p>"}</div></article>')
    (out / "audit.json").write_text(json.dumps({"views": table, "reference_errors": errors},
                                               ensure_ascii=False, indent=2), encoding="utf-8")
    coverage = sum(any(image["thumb"] for image in photos.get(view["id"], ())) for view in views)
    metadata_only = sum(bool(photos.get(view["id"])) and not any(image["thumb"] for image in photos[view["id"]])
                        for view in views)
    summary = (f"{len(views)} cadre · {coverage} cu miniaturi de referință · "
               f"{metadata_only} doar cu metadate foto · {len(details)} cu diferențe semnalate")
    review = (' · <a href="observatii-foto.md">Observații din fotografii</a>'
              if (out / "observatii-foto.md").is_file() else "")
    (out / "diferente.md").write_text(
        f"# Audit DN7C\n\n{summary}.\n\n" + "\n".join(details or ["Probele executate nu au semnalat diferențe."])
        + "\n\nFotografiile fără unghi confirmat sunt orientative. Probele n-au nevoie de fotografie.\n",
        encoding="utf-8")
    (out / "index.html").write_text(
        """<!doctype html><html lang="ro"><meta charset="utf-8"><meta name="viewport" content="width=device-width">
<title>Audit DN7C</title><style>
body{background:#11191e;color:#e5ecee;font:16px system-ui;margin:0 auto;padding:24px;max-width:1450px}
a{color:#8ed8ca}article{border-top:1px solid #46585d;padding:18px 0}article[hidden]{display:none}
h1,h2{margin:0}.pair{display:flex;gap:12px;flex-wrap:wrap;align-items:flex-start}
figure{margin:0;flex:0 1 320px}img{width:100%;height:auto;border-radius:4px}figcaption{font-size:.87rem}
label{margin-right:16px}select{font:inherit}li{color:#ffcb98}
</style>""" + f"<h1>Audit DN7C</h1><p>{summary}</p>"
        f'<p><a href="diferente.md">Lista diferențelor</a> · <a href="audit.json">Datele auditului</a>{review}</p>'
        '<p>Compară geometria și elementele structurale. Lumina, poziția camerei și data fotografiei pot diferi.</p>'
        '<label><input id="flag" type="checkbox"> Doar punctele semnalate</label>'
        '<label>Sector <select id="kind"><option value="">Toate</option><option value="road">Drum</option>'
        '<option value="dam">Baraj</option><option value="portal">Portaluri</option>'
        '<option value="bridge">Poduri</option><option value="bridge_candidate">Sectoare ridicate</option></select></label>'
        + "".join(cards) + """<script>
const flag=document.querySelector('#flag'), kind=document.querySelector('#kind');
function filter(){for(const card of document.querySelectorAll('article')){
  card.hidden=(flag.checked && card.dataset.flagged!=='1') || (kind.value && card.dataset.kind!==kind.value);
}}
flag.onchange=kind.onchange=filter;
</script></html>""", encoding="utf-8")
    print(f"{len(views)} captures, {coverage} with thumbnails, {metadata_only} metadata-only, {len(details)} flagged")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    default_godot = Path(os.environ.get("LOCALAPPDATA", ".")) / (
        "OpenGlobeToolchain/Godot-4.5.1/Godot_v4.5.1-stable_win64.exe")
    parser.add_argument("--godot", type=Path, default=Path(os.environ.get("OPENGLOBE_GODOT", default_godot)))
    parser.add_argument("--out", type=Path, default=ROOT / "build/DN7C/audit-visual")
    parser.add_argument("--step-m", type=int, default=500)
    parser.add_argument("--workers", type=int, default=4, help="parallel reference lookups")
    parser.add_argument("--kartaview-sequence", action="append", type=int,
                        help="public street-view sequence ID, default: 1278559")
    parser.add_argument("--quick", action="store_true", help="Vidraru, Capra–Bâlea and selected small bridges")
    parser.add_argument("--offline", action="store_true", help="only run geometry and capture")
    parser.add_argument("--refresh-photos", action="store_true", help="reuse the existing captures in --out")
    args = parser.parse_args()
    if args.step_m < 25 or not 1 <= args.workers <= 10:
        parser.error("--step-m must be at least 25 and --workers must be between 1 and 10")
    out = args.out.resolve()
    manifest = out / "views.json"
    if args.refresh_photos:
        views = json.loads(manifest.read_text(encoding="utf-8"))["views"]
    else:
        sector = ROOT / "build/DN7C"
        with (sector / "dn7c.csv").open(newline="", encoding="utf-8-sig") as file:
            samples = list(csv.DictReader(file))
        meta = json.loads((sector / "sector.json").read_text(encoding="utf-8-sig"))
        views = route_views(samples, meta, args.step_m, args.quick)
        (out / "frames").mkdir(parents=True, exist_ok=True)
        manifest.write_text(json.dumps({"width": 960, "height": 540, "views": views}), encoding="utf-8")
        log_path = out / "godot.log"
        print(f"Capturing {len(views)} views in Vulkan...", flush=True)
        subprocess.run([str(args.godot.resolve()), "--path", str(ROOT), "--rendering-driver", "vulkan",
                        "--rendering-method", "forward_plus", "--resolution", "320x180", "--position", "32000,32000",
                        "--max-fps", "30", "--log-file", str(log_path),
                        "--script", "res://native/transfagarasan/capture_dn7c_audit.gd", "--",
                        "--route=dn7c_full", "--worn", f"--audit-manifest={manifest}"],
                       check=True, timeout=max(180, 5 * len(views)),
                       creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
    geometry = json.loads((out / "geometry.json").read_text(encoding="utf-8"))
    if {row["id"] for row in geometry} != {view["id"] for view in views}:
        parser.error("Capture did not complete for this manifest")
    print("Matching georeferenced photos...", flush=True)
    photos, errors = references(views, out.parent / "audit-photo-cache", args.workers, args.offline,
                                args.kartaview_sequence or [1278559])
    report(out, views, geometry, photos, errors)


if __name__ == "__main__":
    main()
