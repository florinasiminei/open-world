"""Build a metre-scale DN7C sector from an OSM XML extract and Copernicus DEM."""
import argparse
import csv
import json
from collections import defaultdict, deque
from pathlib import Path
import xml.etree.ElementTree as ET

import numpy as np
import rasterio
from rasterio.warp import transform
from rasterio.windows import Window
from PIL import Image, ImageDraw

GATE_NORTH = "260314658"
PORTAL = "435247999"
UTM = "EPSG:32635"
GEO = "EPSG:4326"
WIDTH = 7.0
ROAD_STEP = 2.0
DEM_STEP = 10.0


def extract(osm):
    root = ET.parse(osm).getroot()
    nodes = {n.get("id"): (float(n.get("lon")), float(n.get("lat"))) for n in root.findall("node")}
    adjacency = defaultdict(list)
    for way in root.findall("way"):
        tags = {t.get("k"): t.get("v") for t in way.findall("tag")}
        if tags.get("ref", "").replace(" ", "") != "DN7C" or tags.get("tunnel", "no") != "no":
            continue
        refs = [n.get("ref") for n in way.findall("nd")]
        for a, b in zip(refs[:-1], refs[1:]):
            if a in nodes and b in nodes:
                adjacency[a].append((b, way.get("id"), tags.get("bridge", "no") != "no"))
                adjacency[b].append((a, way.get("id"), tags.get("bridge", "no") != "no"))
    previous = {GATE_NORTH: None}
    frontier = deque([GATE_NORTH])
    while frontier and PORTAL not in previous:
        at = frontier.popleft()
        for there, way, bridge in adjacency[at]:
            if there not in previous:
                previous[there] = (at, way, bridge)
                frontier.append(there)
    if PORTAL not in previous:
        raise ValueError("The chosen DN7C anchors are disconnected")
    keys, ways, bridges = [PORTAL], [], []
    while keys[-1] != GATE_NORTH:
        before, way, bridge = previous[keys[-1]]
        keys.append(before)
        ways.append(way)
        bridges.append(bridge)
    return np.array([nodes[k] for k in reversed(keys)]), sorted(set(ways)), list(reversed(bridges))


def project(points, source, target):
    return np.array(transform(source, target, points[:, 0], points[:, 1])).T


def sample(dem, xy):
    ll = project(xy, UTM, GEO)
    inv = ~dem.transform
    px, py = inv * (ll[:, 0], ll[:, 1])
    px, py = px - 0.5, py - 0.5
    i, j = np.floor(px).astype(int), np.floor(py).astype(int)
    x0, y0 = int(i.min()), int(j.min())
    band = dem.read(1, window=Window(x0, y0, int(i.max()-x0+2), int(j.max()-y0+2)))
    if not band.size or not np.isfinite(band).all() or np.min(band) < -100:
        raise ValueError("DEM contains invalid samples in the selected window")
    u, v = px-i, py-j
    i, j = i-x0, j-y0
    return (band[j, i]*(1-u) + band[j, i+1]*u)*(1-v) + (band[j+1, i]*(1-u) + band[j+1, i+1]*u)*v


def road_profile(height, station):
    # Preserve the measured gradient at landscape scale, suppress DSM edge spikes.
    kernel = np.hanning(31)
    smooth = np.convolve(np.pad(height, 15, mode="edge"), kernel / kernel.sum(), mode="valid")
    low, high = smooth.copy(), smooth.copy()
    for i in range(1, len(height)):
        step = 0.115 * (station[i] - station[i-1])
        low[i] = min(low[i], low[i-1] + step)
        high[i] = max(high[i], high[i-1] - step)
    for i in range(len(height)-2, -1, -1):
        step = 0.115 * (station[i+1] - station[i])
        low[i] = min(low[i], low[i+1] + step)
        high[i] = max(high[i], high[i+1] - step)
    return (low + high) / 2


def obj(path, xyz, columns, road_uv=None):
    positions = np.asarray(xyz, dtype=np.float64)
    grid = positions.reshape(-1, columns, 3)
    normals = np.cross(np.gradient(grid, axis=1), np.gradient(grid, axis=0))
    normals = normals.reshape(-1, 3)
    normals *= np.where(normals[:, 1:2] >= 0.0, 1.0, -1.0)
    normals /= np.maximum(1e-12, np.linalg.norm(normals, axis=1, keepdims=True))
    with path.open("w", encoding="ascii") as f:
        f.write("# OpenGlobe Transfagarasan proof mesh, metres, Y up\n")
        for x, y, z in positions:
            f.write(f"v {x:.4f} {y:.4f} {z:.4f}\n")
        for x, y, z in normals:
            f.write(f"vn {x:.6f} {y:.6f} {z:.6f}\n")
        if road_uv is not None:
            for u, v in road_uv:
                f.write(f"vt {u:.6f} {v:.6f}\n")
        flip = np.cross(grid[0, 1] - grid[0, 0], grid[1, 0] - grid[0, 0])[1] < 0
        for i in range(len(positions)-columns):
            if i % columns == columns-1:
                continue
            a, b, c, d = (i+1, i+2, i+columns+1, i+columns+2)
            for triangle in ((a, b, c), (b, d, c)):
                order = triangle[::-1] if flip else triangle
                values = [f"{n}/{n}/{n}" if road_uv is not None else f"{n}//{n}" for n in order]
                f.write("f " + " ".join(values) + "\n")


def make_map(path, terrain, route, lo, hi, stats, station, elevation):
    gx, gy = np.gradient(terrain.astype(float))
    shade = np.clip(0.65 + (gx - gy) / 53, 0.22, 1.0)
    rgb = shade[..., None] * np.array([118, 144, 123]) + np.array([18, 30, 32])
    panel = Image.fromarray(rgb.astype(np.uint8)).transpose(Image.Transpose.FLIP_TOP_BOTTOM)
    panel.thumbnail((1120, 710))
    panel = panel.resize((round(710 * panel.width / panel.height), 710), Image.Resampling.BICUBIC)
    img = Image.new("RGB", (panel.width+445, 825), "#16252b")
    img.paste(panel, (32, 75))
    draw = ImageDraw.Draw(img)
    draw.text((32, 22), "DN7C  /  BALEA NORTH", fill="#f3f0e2", font_size=25)
    draw.text((32, 54), f"{stats['length_m']/1000:.2f} km   /   terrain: Copernicus GLO-30", fill="#a8c9c4", font_size=15)
    px = (route[:, 0]-lo[0])/(hi[0]-lo[0]) * (panel.width-1) + 32
    py = (hi[1]-route[:, 1])/(hi[1]-lo[1]) * 709 + 75
    line = list(zip(px, py))
    draw.line(line, fill="#192b30", width=6, joint="curve")
    draw.line(line, fill="#ffd577", width=3, joint="curve")
    for x, y, label in [(*line[0], "North anchor"), (*line[-1], "Balea tunnel portal")]:
        draw.ellipse((x-5, y-5, x+5, y+5), fill="white")
        draw.text((x+10, y-8), label, fill="white", stroke_width=2, stroke_fill="#17232b", font_size=16)
    left = panel.width + 66
    draw.text((left, 91), "DRIVABLE PROFILE", fill="#f3f0e2", font_size=19)
    end = stats["end_elevation_m"]
    start = stats["start_elevation_m"]
    draw.text((left, 123), f"{start:,.0f} m  →  {end:,.0f} m", fill="#ffd577", font_size=22)
    low, high = 1600, 2100
    for level in range(low, high+1, 100):
        y = 415 - (level-low)/(high-low)*225
        draw.line((left+44, y, left+334, y), fill="#38505a", width=1)
        draw.text((left, y-7), str(level), fill="#a8c9c4", font_size=12)
    curve = [(left+44+290*s/station[-1], 415-225*(z-low)/(high-low)) for s, z in zip(station, elevation)]
    draw.line(curve, fill="#ffd577", width=3)
    draw.text((left+44, 425), "0 km", fill="#a8c9c4", font_size=13)
    draw.text((left+277, 425), f"{station[-1]/1000:.2f} km", fill="#a8c9c4", font_size=13)
    for i, label in enumerate(["Centerline sampled every 2 m", "Road width assumed: 7.0 m",
                               "Terrain source resolution: ca. 30 m", "Road profile smoothed for simulation"]):
        draw.text((left, 493+32*i), label, fill="#c6d9d6", font_size=15)
    draw.text((32, 798), "OSM contributors   /   Copernicus WorldDEM-30   /   north up", fill="#a8c9c4", font_size=14)
    img.save(path)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("osm", type=Path)
    parser.add_argument("dem", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--dem-step", type=float, choices=(5.0, 10.0, 15.0, 30.0), default=DEM_STEP,
                        help="Terrain mesh grid spacing in metres")
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    gps, ways, bridges = extract(args.osm)
    xy = project(gps, GEO, UTM)
    raw_s = np.r_[0, np.cumsum(np.linalg.norm(np.diff(xy, axis=0), axis=1))]
    station = np.r_[np.arange(0, raw_s[-1], ROAD_STEP), raw_s[-1]]
    route = np.column_stack([np.interp(station, raw_s, v) for v in xy.T])
    for _ in range(2):
        route[1:-1] = route[:-2]*0.13 + route[1:-1]*0.74 + route[2:]*0.13
    along = np.r_[0, np.cumsum(np.linalg.norm(np.diff(route, axis=0), axis=1))]
    station_on_osm = station
    station = np.r_[np.arange(0, along[-1], ROAD_STEP), along[-1]]
    route = np.column_stack([np.interp(station, along, v) for v in route.T])
    matching_osm = np.interp(station, along, station_on_osm)
    gps_sampled = project(route, UTM, GEO)
    grid_step = args.dem_step
    lo = np.floor((route.min(axis=0)-530) / grid_step)*grid_step
    hi = np.ceil((route.max(axis=0)+530) / grid_step)*grid_step
    gx, gy = np.meshgrid(np.arange(lo[0], hi[0]+1, grid_step), np.arange(lo[1], hi[1]+1, grid_step))
    with rasterio.open(args.dem) as dem:
        measured = sample(dem, route)
        terrain = sample(dem, np.c_[gx.ravel(), gy.ravel()]).reshape(gx.shape)
    h = road_profile(measured, station)
    grade = np.diff(h) / np.diff(station)
    tangent = np.gradient(route, axis=0)
    tangent /= np.linalg.norm(tangent, axis=1, keepdims=True)
    side = tangent[:, ::-1] * [1, -1]
    bridge = np.array(bridges)[np.minimum(len(bridges)-1, np.searchsorted(raw_s, matching_osm, side="right")-1)]
    origin = np.r_[route[0], h[0]]

    # Find the nearest road sample first, then blend once from the original terrain.
    # A bridge sample masks the terrain fit in its span.
    best = np.full(gx.shape, np.inf)
    road_bed = np.zeros(gx.shape)
    bridge_zone = np.zeros(gx.shape, dtype=bool)
    blend_limit = 30.0
    shoulder = WIDTH / 2.0 + 1.5
    radius = int(np.ceil(blend_limit / grid_step))
    for (x, y), height, elevated in zip(route, h, bridge):
        i, j = int((x-lo[0])/grid_step), int((y-lo[1])/grid_step)
        box = np.s_[max(0,j-radius):j+radius+2, max(0,i-radius):i+radius+2]
        distance = np.hypot(gx[box]-x, gy[box]-y)
        select = (distance < best[box]) & (distance < blend_limit)
        best[box][select] = distance[select]
        road_bed[box][select] = height - 0.18
        bridge_zone[box][select] = elevated
    coverage = np.clip((blend_limit - best) / (blend_limit - shoulder), 0.0, 1.0)
    blend = coverage * coverage * (3.0 - 2.0 * coverage)
    fitted = terrain + np.where(bridge_zone, 0.0, blend) * (road_bed - terrain)
    obj(args.output/"terrain.obj", np.c_[gx.ravel()-origin[0], fitted.ravel()-origin[2], origin[1]-gy.ravel()], gx.shape[1])
    across = np.linspace(-WIDTH/2, WIDTH/2, 9)
    edge = route[:, None, :] + across[None, :, None] * side[:, None, :]
    crown = 0.075 * (1-np.abs(across)/(WIDTH/2))
    road = np.stack([edge[:,:,0]-origin[0], h[:,None]+crown-origin[2], origin[1]-edge[:,:,1]], axis=-1)
    uv = np.stack(np.meshgrid(across + WIDTH/2, station), axis=-1)
    obj(args.output/"road.obj", road.reshape(-1,3), len(across), uv.reshape(-1,2))
    with (args.output/"dn7c.csv").open("w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow(["station_m","latitude","longitude","east_m","north_m","elevation_m","dem_m","bridge"])
        for s, (lon, lat), (x, y), z, raw, b in zip(station, gps_sampled, route-origin[:2], h, measured, bridge):
            w.writerow([f"{s:.3f}", f"{lat:.8f}", f"{lon:.8f}", f"{x:.3f}", f"{y:.3f}", f"{z:.3f}", f"{raw:.3f}", int(b)])
    stats = {"length_m": float(station[-1]), "osm_length_m": float(raw_s[-1]), "samples": len(station), "osm_nodes": len(gps), "osm_ways": ways,
             "start_lon_lat": gps[0].tolist(), "end_lon_lat": gps[-1].tolist(),
             "start_elevation_m": float(h[0]), "end_elevation_m": float(h[-1]), "peak_elevation_m": float(h.max()),
             "max_grade_percent": float(100*np.max(np.abs(grade))), "road_width_assumed_m": WIDTH,
             "dem_mesh_spacing_m": grid_step, "terrain_vertices": int(gx.size), "road_vertices": int(len(station)*len(across)),
             "height_profile_rmse_from_dsm_m": float(np.sqrt(np.mean((h-measured)**2))),
             "utm_origin_east_north_elevation": origin.tolist(), "elevation_source": args.dem.name}
    (args.output/"sector.json").write_text(json.dumps(stats, indent=2)+"\n", encoding="utf-8")
    make_map(args.output/"sector.png", terrain, route, lo, hi, stats, station, h)
    print(json.dumps(stats, indent=2))


if __name__ == "__main__":
    main()
