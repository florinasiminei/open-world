"""Build a metric corridor from a regional recipe, a mapped road graph and DEM rasters."""

import argparse
import csv
import json
from contextlib import ExitStack
from dataclasses import asdict
from pathlib import Path

import numpy as np
import rasterio
from rasterio.features import rasterize
from rasterio.io import MemoryFile
from rasterio.merge import merge
from rasterio.transform import from_bounds
from scipy.ndimage import distance_transform_edt
from scipy.spatial import cKDTree

from corridor_defects import rebase_defect, select_potholes
from corridor_features import write_mapped_features
from corridor_road import sample_centerline, road_width, road_crossfall
from corridor_mesh import RoadStrip, refine_road, write_corridor
from import_sector import GEO, UTM, project, road_profile
from region_recipe import DEFAULT_REGION, load_region, locate_waypoints, select_network
from terrain_refinement import RefinedTerrain
from vidraru_relief import downstream_profile

ROAD_STEP_M = 3.0
VIDRARU_CREST_M = 834.0
VIDRARU_APPROACH_CLEARANCE_M = 1.2
VIDRARU_WATER_OVERLAP_M = 28.0


def _monotone_curve(previous, start, end, following, t):
    slopes = np.diff(np.asarray([previous, start, end, following], dtype=float), axis=0)

    def tangent(a, b):
        return np.divide(2.0 * a * b, a + b, out=np.zeros_like(a), where=a * b > 0.0)

    m0 = tangent(slopes[0], slopes[1])
    m1 = tangent(slopes[1], slopes[2])
    return start + t * (m0 + t * (3.0 * slopes[1] - 2.0 * m0 - m1
                                  + t * (m0 + m1 - 2.0 * slopes[1])))


class Dem:
    def __init__(self, paths, projected_crs=UTM):
        self.projected_crs = projected_crs
        with ExitStack() as stack:
            sources = [stack.enter_context(rasterio.open(path)) for path in paths]
            self.raster_crs = sources[0].crs
            if self.raster_crs is None or any(source.crs != self.raster_crs for source in sources):
                raise ValueError("DEM tiles must supply a common CRS")
            for source in sources:
                if source.units[0] and source.units[0].lower() not in ("m", "metre", "metres", "meter", "meters"):
                    raise ValueError("DEM band elevations must be in metres")
                if source.scales[0] != 1.0 or source.offsets[0] != 0.0:
                    raise ValueError("Convert the encoded DEM to metre elevations before import")
            data, affine = merge(sources, indexes=[1], dtype="float32", nodata=-32768)
        self.band = data[0]
        self.inverse = ~affine

    def raster_coordinates(self, xy):
        ll = project(np.asarray(xy).reshape(-1, 2), self.projected_crs, self.raster_crs)
        px, py = self.inverse * ll.T
        return px - 0.5, py - 0.5

    def source_distance(self, xy):
        x, y = self.raster_coordinates(xy)
        return np.hypot(x - np.rint(x), y - np.rint(y))

    def __call__(self, xy, *, smooth=False):
        px, py = self.raster_coordinates(xy)
        i, j = np.floor(px).astype(int), np.floor(py).astype(int)
        if np.any(i < 0) or np.any(j < 0) or np.any(i >= self.band.shape[1] - 1) or np.any(j >= self.band.shape[0] - 1):
            raise ValueError("Road or terrain apron extends beyond the provided DEM tiles")
        corners = self.band[j, i], self.band[j, i + 1], self.band[j + 1, i], self.band[j + 1, i + 1]
        if any(np.any((heights == -32768) | ~np.isfinite(heights)) for heights in corners):
            raise ValueError("Road or terrain apron crosses NoData in the DEM mosaic")
        a, b, c, d = corners
        u, v = px - i, py - j
        linear = (a * (1 - u) + b * u) * (1 - v) + (c * (1 - u) + d * u) * v
        if not smooth:
            return linear
        # A terrain-only, shape-preserving spline rounds DEM cell edges.
        # Use the linear sample if the wider spline footprint touches NoData.
        cols = np.clip(i[None, :] + np.arange(-1, 3)[:, None], 0, self.band.shape[1] - 1)
        rows = np.clip(j[None, :] + np.arange(-1, 3)[:, None], 0, self.band.shape[0] - 1)
        samples = self.band[rows[:, None, :], cols[None, :, :]]
        along = _monotone_curve(*samples.swapaxes(0, 1), u)
        curved = _monotone_curve(*along, v)
        return np.where(np.any((samples == -32768) | ~np.isfinite(samples), axis=(0, 1)), linear, curved)


def path_distances(xy):
    return np.r_[0.0, np.cumsum(np.linalg.norm(np.diff(xy, axis=0), axis=1))]


def spans(mask):
    bounds = np.flatnonzero(np.diff(np.r_[False, mask, False]))
    return zip(bounds[::2], bounds[1::2])


def legacy_road_width(tags):
    try:
        return float(np.clip(float(tags["width_m"]), 4.0, 12.0))
    except (ValueError, KeyError):
        return 7.0 if tags.get("highway") in {"primary", "secondary", "trunk"} else 6.0


def mapped_flag(tags, field):
    return tags.get(field) not in (None, "", "no", False)


def sample_road(rows, dem, profile_main=None, *, projected_crs=UTM, gallery_way_ids=(), legacy=False):
    lon_lat = np.array([point[:2] for point in rows], dtype=float)
    raw_xy = project(lon_lat, GEO, projected_crs)
    raw_tags = [point[2] for point in rows]
    keep = np.r_[True, np.linalg.norm(np.diff(raw_xy, axis=0), axis=1) > 0.04]
    raw_xy = raw_xy[keep]
    tags = [tag for tag, retained in zip(raw_tags, keep) if retained]
    raw_s = path_distances(raw_xy)
    if len(raw_s) < 2 or raw_s[-1] < 5.0:
        raise ValueError("OSM path has insufficient non-overlapping geometry")
    regular_s = np.linspace(0.0, raw_s[-1], int(np.ceil(raw_s[-1] / ROAD_STEP_M)) + 1)
    # Keep every change of bridge/tunnel classification on the mesh station grid.
    def is_gallery(tag):
        return tag.get("tunnel_kind") == "avalanche_protector" or tag.get("way_id") in gallery_way_ids

    structure = [(mapped_flag(tag, "bridge"), mapped_flag(tag, "tunnel"), is_gallery(tag)) for tag in tags]
    if legacy:
        transitions = [raw_s[i] for i in range(1, len(tags) - 1) if structure[i] != structure[i - 1]]
        for boundary in transitions:
            regular_s = regular_s[np.abs(regular_s - boundary) >= 0.12]
        stations_osm = np.sort(np.r_[regular_s, transitions])
    else:
        upper = np.searchsorted(raw_s, regular_s).clip(1, len(raw_s) - 1)
        separation = np.minimum(raw_s[upper] - regular_s, regular_s - raw_s[upper - 1])
        stations_osm = np.sort(np.r_[raw_s, regular_s[separation >= 0.35]])
    if legacy:
        xy = np.column_stack([np.interp(stations_osm, raw_s, v) for v in raw_xy.T])
        xy[1:-1] = 0.12 * xy[:-2] + 0.76 * xy[1:-1] + 0.12 * xy[2:]
    else:
        xy = sample_centerline(raw_xy, raw_s, stations_osm)
    station = path_distances(xy)
    tag_at = [tags[i] for i in np.searchsorted(raw_s, stations_osm, side="right") - 1]
    tunnel = np.array([mapped_flag(tag, "tunnel") for tag in tag_at])
    gallery = np.array([is_gallery(tag) for tag in tag_at])
    bridge = np.array([mapped_flag(tag, "bridge") for tag in tag_at])
    width_at = legacy_road_width if legacy else road_width
    width = np.array([width_at(tag) for tag in tag_at])
    # A short taper avoids a hard edge where OSM width or highway class changes.
    if legacy:
        width = np.convolve(np.pad(width, 3, mode="edge"), np.ones(7) / 7.0, mode="valid")
    else:
        width = sum(np.interp(station + shift * ROAD_STEP_M, station, width) for shift in range(-3, 4)) / 7.0
    raw_height = dem(xy)
    surface = raw_height.copy()
    for first, last in spans(tunnel | bridge):
        before, after = max(0, first - 1), min(len(xy) - 1, last)
        # DSM reads the land above a tunnel and sometimes the land under a bridge.
        surface[first:last] = np.interp(station[first:last], station[[before, after]], surface[[before, after]])
    if legacy:
        height = road_profile(surface, station)
    else:
        # Anchor density varies around bends. Filter over metres of pavement.
        uniform = np.linspace(0.0, station[-1], int(np.ceil(station[-1] / ROAD_STEP_M)) + 1)
        height = np.interp(station, uniform, road_profile(np.interp(uniform, station, surface), uniform))
    for first, last in spans(tunnel):
        before, after = max(0, first - 1), min(len(xy) - 1, last)
        height[first:last] = np.interp(station[first:last], station[[before, after]], height[[before, after]])

    if profile_main is not None:
        main, tree = profile_main
        for at, distances in ((0, station), (-1, station[-1] - station)):
            gap, nearest = tree.query(xy[at])
            if gap < 4.0:
                blend = np.clip(1.0 - distances / min(45.0, 0.45 * station[-1]), 0.0, 1.0)
                height += blend * (main.elevation[nearest] - height[at])
    return RoadStrip(xy=xy, elevation=height, station=station, width=width, bridge=bridge,
                     tunnel=tunnel, gallery=gallery,
                     crossfall=None if legacy else road_crossfall(tag_at, width, station)), raw_height, raw_s[-1]


def vidraru_data(path):
    landmarks = json.loads(path.read_text(encoding="utf-8-sig"))
    return {entry["id"]: entry for entry in landmarks}


def pin_vidraru_crest(route, index, landmarks, projected_crs=UTM):
    outline = np.asarray(landmarks[86100335]["coordinates"])
    # These are the two end faces of the mapped dam footprint.
    endpoints = np.array([outline[[0, -2]].mean(axis=0), outline[14]])
    _, nearest = index.query(project(endpoints[:, ::-1], GEO, projected_crs))
    lo, hi = np.sort(route.station[nearest])
    distance = np.maximum(0.0, np.maximum(lo - route.station, route.station - hi))
    t = np.clip(1.0 - distance / 95.0, 0.0, 1.0)
    route.elevation += t*t*(3.0 - 2.0*t) * (VIDRARU_CREST_M - route.elevation)
    return lo, hi


def grade_vidraru_lakeside(route, crest_end, water_level):
    """Keep the upstream shore approach dry where GLO-30 blends road and reservoir."""
    distance = route.station - crest_end
    fade_in = np.clip(distance / 20.0, 0.0, 1.0)
    fade_out = np.clip((182.0 - distance) / 22.0, 0.0, 1.0)
    weight = fade_in ** 2 * (3.0 - 2.0 * fade_in) * fade_out ** 2 * (3.0 - 2.0 * fade_out)
    floor = water_level + VIDRARU_APPROACH_CLEARANCE_M
    delta = floor - route.elevation
    softness = 0.85
    softness_offset = np.maximum(0.0, softness - np.abs(delta)) ** 2 / (4.0 * softness)
    route.elevation += weight * (np.maximum(0.0, delta) + softness_offset) * (~route.tunnel)


def vidraru_shoreline(lake, dam, route, dam_span, projected_crs=UTM):
    outline = np.asarray(lake["coordinates"])
    # The mapped lake ring and upstream footprint share this bank. The GLO-30
    # water edge is offset from the crest road's mapped alignment here.
    upstream_bank = set(map(tuple, dam["coordinates"][:14]))
    shared = np.array([tuple(point) in upstream_bank for point in outline])
    runs = list(spans(shared))
    if len(runs) != 1 or runs[0][1] - runs[0][0] < 3:
        raise ValueError("Cannot identify the shared Vidraru dam and lake boundary")
    first, end = runs[0]
    lake_xy = project(outline[:, ::-1], GEO, projected_crs)
    crest = route.xy[(route.station >= dam_span[0]) & (route.station <= dam_span[1])]
    tangent = np.gradient(crest, axis=0)
    upstream = tangent[:, ::-1] * [-1.0, 1.0] / np.linalg.norm(tangent, axis=1, keepdims=True)
    # Keep the raster aligned with the crest. Runtime water geometry uses the
    # rendered dam's own cross-section at the reservoir elevation.
    water_edge = crest + 2.45 * upstream
    if np.linalg.norm(lake_xy[first] - water_edge[0]) > np.linalg.norm(lake_xy[first] - water_edge[-1]):
        water_edge = water_edge[::-1]
    return np.concatenate((lake_xy[:first], water_edge, lake_xy[end:]))


def write_shore_mask(out, stem, routes, lake, outline, origin, overlap_m):
    padding = max(8.0, overlap_m + 3.0)
    lo, hi = outline.min(axis=0) - padding, outline.max(axis=0) + padding
    columns, rows = np.ceil((hi - lo) / 2.0).astype(int)
    polygons = []
    for route in routes:
        tangent = np.gradient(route.xy, axis=0)
        side = tangent[:, ::-1] * [1.0, -1.0] / np.linalg.norm(tangent, axis=1, keepdims=True)
        offset = side * (0.5 * route.width + 2.5)[:, None]
        left, right = route.xy - offset, route.xy + offset
        nearby = np.all((route.xy >= lo - 15.0) & (route.xy <= hi + 15.0), axis=1)
        low = nearby & ~route.tunnel & (route.elevation < lake["elevation_m"] + 1.0)
        for i in np.flatnonzero((low[:-1] | low[1:]) & ~(route.tunnel[:-1] & route.tunnel[1:])):
            ring = [left[i], left[i+1], right[i+1], right[i], left[i]]
            polygons.append(({"type": "Polygon", "coordinates": [np.asarray(ring).tolist()]}, 0))
    transform = from_bounds(*lo, *hi, columns, rows)
    raster = {"out_shape": (rows, columns), "dtype": "uint8", "transform": transform}
    road_clearance = (rasterize(polygons, fill=255, all_touched=True, **raster) if polygons
                      else np.full((rows, columns), 255, dtype=np.uint8))
    lake_polygon = {"type": "Polygon", "coordinates": [outline.tolist()]}
    water = rasterize([(lake_polygon, 1)], fill=0, all_touched=True, **raster)
    pixel_size = ((hi[1] - lo[1]) / rows, (hi[0] - lo[0]) / columns)
    pixels_from_shore = distance_transform_edt(water, sampling=pixel_size)
    shore = (255.0 * np.clip(pixels_from_shore / 26.0, 0.0, 1.0)).astype(np.uint8)
    dry_shore = distance_transform_edt(water == 0, sampling=pixel_size)
    mask = road_clearance * ((water != 0) | (dry_shore <= overlap_m))
    dry_shore = (255.0 * np.clip(dry_shore / 26.0, 0.0, 1.0)).astype(np.uint8)
    with MemoryFile() as png:
        with png.open(driver="PNG", width=columns, height=rows, count=3, dtype="uint8") as image:
            image.write(mask, 1)
            image.write(shore, 2)
            image.write(dry_shore, 3)
        (out / f"{stem}.png").write_bytes(png.read())
    bounds = {"min_x": float(lo[0] - origin[0]), "min_z": float(origin[1] - hi[1]),
              "span_x": float(hi[0] - lo[0]), "span_z": float(hi[1] - lo[1]),
              "bank_overlap_m": overlap_m}
    (out / f"{stem}.json").write_text(json.dumps(bounds), encoding="utf-8")


def branch_structures(branches, dem, origin):
    results = []
    for branch in branches:
        if not np.any(branch.bridge | branch.tunnel):
            continue
        x, north = (branch.xy - origin[:2]).T
        rows = np.column_stack((branch.station, x, branch.elevation - origin[2], -north,
                                branch.width, dem(branch.xy) - origin[2], branch.bridge & ~branch.tunnel))
        results.append({"samples": rows.round(3).tolist(),
                        "tunnels": [[float(branch.station[a]), float(branch.station[min(b, len(rows) - 1)])]
                                    for a, b in spans(branch.tunnel)]})
    return results


def generate(osm, dem_paths, out, mask_only=False, *, region_path=DEFAULT_REGION,
             relief="dem", spacing=10.0, iterations=36, seed=51431, legacy=False, cover=None):
    region = load_region(region_path)
    crs = region["projected_crs"]
    data = json.loads(osm.read_text(encoding="utf-8-sig"))
    rows, branches = select_network(data, region)
    dem = Dem(dem_paths, crs)
    road_options = dict(projected_crs=crs, gallery_way_ids=set(region.get("gallery_way_ids", [])), legacy=legacy)
    route, raw_height, raw_length = sample_road(rows, dem, **road_options)
    if "route_length_m" in region:
        low, high = region["route_length_m"]
        if not low <= raw_length <= high:
            raise ValueError(f"{region['id']}: OSM route length {raw_length:.1f} m outside expected range")
    index = cKDTree(route.xy)
    dam_span = None
    shores = []
    landmark_metadata = {}
    if "dn7c_landmarks" in region:
        landmarks = vidraru_data(Path(region_path).parent / region["dn7c_landmarks"])
        dam_span = pin_vidraru_crest(route, index, landmarks, crs)
        lake = next(entry for entry in landmarks.values() if entry["name"] == "Lacul Vidraru")
        grade_vidraru_lakeside(route, dam_span[1], lake["elevation_m"])
        shoreline = vidraru_shoreline(lake, landmarks[86100335], route, dam_span, crs)
        shores.append(("vidraru-road-mask", lake, shoreline, VIDRARU_WATER_OVERLAP_M))
        balea_lake = next(entry for entry in landmarks.values() if entry["name"] == "Lacul Bâlea")
        bank = project(np.asarray(balea_lake["coordinates"])[:, ::-1], GEO, crs)
        shores.append(("balea-road-mask", balea_lake, bank, 4.0))
        landmark_metadata = {"vidraru_crest_station_m": [float(x) for x in dam_span],
                             "vidraru_water_level_m": float(lake["elevation_m"])}
    attachments = [sample_road(points, dem, (route, index), **road_options)[0] for points in branches]
    tunnels = [[float(route.station[a]), float(route.station[min(b, len(route.xy) - 1)])]
               for a, b in spans(route.tunnel)]
    waypoints, spawn = locate_waypoints(region, route, index, tunnels)
    focus = np.searchsorted(route.station, spawn)
    origin = np.r_[route.xy[focus].round(), np.round(route.elevation[focus])]
    focus_span = region.get("road_focus_m")
    alpine_span = region.get("alpine_focus_m")
    potholes = []
    if region.get("procedural_road_damage"):
        potholes = select_potholes(route, attachments, [place["station_m"] for place in waypoints], origin,
                                   excluded_spans=region.get("damage_exclusions_m", []))
    render_route = refine_road(route, focus_span) if focus_span else route
    if focus_span:
        potholes = [rebase_defect(d, render_route, origin) if focus_span[0] <= d.station_m <= focus_span[1]
                    else d for d in potholes]
    out.mkdir(parents=True, exist_ok=True)
    for stem, lake, bank, overlap in shores:
        write_shore_mask(out, stem, [route, *attachments], lake, bank, origin, overlap)
    if mask_only:
        return
    strips = [render_route, *attachments]
    corridor_radius = region.get("corridor_radius_m", 1100.0)
    landscape_radius = region.get("landscape_radius_m", 0.0)
    anchors = np.concatenate([strip.xy for strip in strips])
    protected_water = [{"type": "Polygon", "coordinates": [s[2].tolist()]} for s in shores]
    features_metadata = {}
    if region.get("osm_features"):
        margin = corridor_radius + landscape_radius
        bounds = [*(anchors.min(axis=0) - margin), *(anchors.max(axis=0) + margin)]
        sources = [Path(region_path).parent / src for src in region["osm_features"]]
        summary = write_mapped_features(out, sources, crs, origin, bounds)
        features_metadata["mapped_features"] = summary
        if relief != "dem":
            features = json.loads((out / summary["file"]).read_text(encoding="utf-8"))["features"]
            for feature in features:
                if feature["kind"] != "water_area":
                    continue
                polygons = feature["coordinates"]
                if feature["geometry"] == "Polygon":
                    polygons = [polygons]
                for rings in polygons:
                    metric_rings = [(np.asarray(ring) * [1, -1] + origin[:2]).tolist() for ring in rings]
                    protected_water.append({"type": "Polygon", "coordinates": metric_rings})
    def base_terrain(xy):
        return dem(xy, smooth=True)

    sample_terrain = base_terrain
    if relief != "dem":
        if relief in ("balea", "focus"):
            if not alpine_span:
                raise ValueError("Focused erosion requires alpine_focus_m in the region recipe")
            first, last = alpine_span
            anchors = route.xy[(route.station >= first) & (route.station <= last)]
            if not len(anchors):
                raise ValueError("The erosion focus is outside the route")
            margin = 1800.0
        else:
            margin = region.get("relief_margin_m", 1600.0)
        sample_terrain = RefinedTerrain(base_terrain, anchors, strips, protected_water,
                                        step=spacing, iterations=iterations, seed=seed, margin=margin,
                                        source_distance=dem.source_distance, crs=crs, cover=cover)
        sample_terrain.export_provenance(out / "terrain-confidence.tif")
    terrain_focus = [(project(np.asarray([patch["lon_lat"]]), GEO, crs)[0], float(patch["radius_m"]))
                     for patch in region.get("terrain_profile_focus", [])]
    if dam_span is not None:
        terrain_sampler = downstream_profile(sample_terrain, route, dam_span)
    else:
        terrain_sampler = sample_terrain
    stats, potholes = write_corridor(
        out, strips, dem, origin, landscape_radius=landscape_radius,
        radius=corridor_radius, focus_span=focus_span, alpine_span=alpine_span,
        sample_terrain=terrain_sampler, refine_curvature=relief != "dem", terrain_focus=terrain_focus,
        verges_enabled=True, potholes=potholes, exposed_deck_span=dam_span)
    if relief != "dem":
        stats["offline_relief"] = {"coverage": relief, "provenance": "terrain-confidence.tif", **sample_terrain.stats}

    gps = project(route.xy, crs, GEO)
    csv_name = region.get("route_csv", "route.csv")
    with (out / csv_name).open("w", newline="", encoding="utf-8") as file:
        writer = csv.writer(file)
        writer.writerow(["station_m", "latitude", "longitude", "east_m", "north_m", "elevation_m", "dem_m", "bridge", "tunnel", "width_m"])
        for station, (lon, lat), (east, north), h, raw, bridge, tunnel, width in zip(
                route.station, gps, route.xy - origin[:2], route.elevation, raw_height, route.bridge, route.tunnel, route.width):
            writer.writerow([f"{station:.3f}", f"{lat:.8f}", f"{lon:.8f}", f"{east:.3f}", f"{north:.3f}",
                             f"{h:.3f}", f"{raw:.3f}", int(bridge), int(tunnel), f"{width:.3f}"])
    # Branch centerlines remain independent of main-road stationing in the atlas.
    branches = [project(strip.xy[np.r_[0:len(strip.xy)-1:6, len(strip.xy)-1]], crs, GEO).tolist()
                for strip in attachments]
    metadata = {
        "length_m": float(route.station[-1]), "osm_axis_m": float(raw_length), "sample_count": len(route.xy),
        "osm_source": data.get("source_url"), "osm_attribution": "© OpenStreetMap contributors (ODbL)",
        "region_id": region["id"], "projected_crs": crs, "route_csv": csv_name,
        "projected_origin_east_north_elevation": origin.tolist(),
        "road_geometry": "legacy" if legacy else "osm_spline",
        "dem_source": region["dem_source"], "dem_tiles": sorted(path.name for path in dem_paths),
        "osm_relation_version": data.get("relation_version"), "osm_timestamp": data.get("relation_timestamp"),
        **({"utm_origin_east_north_elevation": origin.tolist()} if dem.projected_crs == UTM or
           rasterio.crs.CRS.from_user_input(crs).to_dict().get("proj") == "utm" else {}),
        **({"land_cover": region["land_cover"]} if "land_cover" in region else {}),
        "start_lon_lat": gps[0].tolist(), "end_lon_lat": gps[-1].tolist(),
        "links_m": [float(strip.station[-1]) for strip in attachments], "link_shapes_lon_lat": branches,
        "tunnel_spans_station_m": tunnels, "waypoints": waypoints, "spawn_station_m": spawn,
        **landmark_metadata, **features_metadata,
        "branch_structures": branch_structures(attachments, dem, origin),
        "potholes": [asdict(defect) for defect in potholes],
        "elevation_min_m": float(route.elevation.min()), "elevation_max_m": float(route.elevation.max()),
        "mesh": stats,
    }
    (out / "sector.json").write_text(json.dumps(metadata, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    (out / (csv_name + ".import")).write_text('[remap]\n\nimporter="keep"\n', encoding="utf-8")
    print(f"{region['id']} {route.station[-1]/1000:.3f} km | {sum(metadata['links_m'])/1000:.3f} km of connections | {len(tunnels)} tunnel sections")
    print(stats)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("osm_graph", type=Path, nargs="?")
    parser.add_argument("output", type=Path, nargs="?")
    parser.add_argument("dem_tiles", nargs="*", type=Path)
    parser.add_argument("--region", type=Path, default=DEFAULT_REGION)
    parser.add_argument("--data-dir", type=Path, help="Directory holding the DEM tiles named by the recipe")
    parser.add_argument("--cache-dir", type=Path, help="Generate or reuse a complete regional bake here")
    parser.add_argument("--legacy-road", action="store_true", help="Reproduce the installed legacy DN7C axis and surface")
    parser.add_argument("--mask-only", action="store_true", help="Refresh only the lake shoreline rasters")
    parser.add_argument("--relief", choices=("dem", "focus", "region", "balea", "dn7c"), default="dem",
                        help="Apply deterministic erosion and surface detail to the selected area")
    parser.add_argument("--spacing", type=float, default=10.0, help="Offline terrain field spacing in metres")
    parser.add_argument("--erosion-steps", type=int, default=36)
    parser.add_argument("--seed", type=int, default=51431)
    parser.add_argument("--surface-cover", type=Path, help="Optional ESA WorldCover GeoTIFF used to gate inferred relief")
    args = parser.parse_args()
    if not 6.0 <= args.spacing <= 25.0 or not 1 <= args.erosion_steps <= 96 or not 0 <= args.seed <= 2**31 - 1:
        parser.error("Use spacing 6-25 m, 1-96 erosion steps and a non-negative 31-bit seed")
    options = dict(relief=args.relief, legacy=args.legacy_road, spacing=args.spacing,
                   iterations=args.erosion_steps, seed=args.seed)
    if args.surface_cover:
        if args.relief == "dem":
            parser.error("--surface-cover requires a refinement mode")
        options["cover"] = str(args.surface_cover.resolve())
    if args.cache_dir or args.data_dir:
        if not (args.data_dir and args.cache_dir) or args.osm_graph or args.output or args.dem_tiles or args.mask_only:
            parser.error("Use --data-dir and --cache-dir together, without positional arguments or --mask-only")
        from region_cache import bake_cached
        bake_cached(args.region, args.data_dir, args.cache_dir, generate, options)
    elif args.osm_graph and args.output and args.dem_tiles:
        generate(args.osm_graph, args.dem_tiles, args.output, args.mask_only, region_path=args.region, **options)
    else:
        parser.error("Provide an OSM graph, output and DEM tiles, or --data-dir and --cache-dir")
