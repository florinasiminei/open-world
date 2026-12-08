"""Inputs and frame of a regional corridor. Geographic inputs use longitude, latitude."""

import json
import re
from pathlib import Path

import numpy as np
from rasterio.crs import CRS

from import_sector import GEO, project


REGIONS = Path(__file__).resolve().parents[2] / "assets/world/regions"
DEFAULT_REGION = REGIONS / "dn7c.json"


def load_region(path):
    region = json.loads(Path(path).read_text(encoding="utf-8-sig"))
    if not re.fullmatch(r"[a-z0-9][a-z0-9_-]*", region["id"]):
        raise ValueError("Invalid region id")
    filename = region.get("route_csv", "route.csv")
    if not re.fullmatch(r"[a-zA-Z0-9_-]+\.csv", filename):
        raise ValueError("route_csv must be a local CSV filename")
    crs = CRS.from_user_input(region["projected_crs"])
    if not crs.is_projected or not np.isclose(crs.linear_units_factor[1], 1.0):
        raise ValueError("The region requires a projected coordinate system in metres")
    for key in ("road_focus_m", "alpine_focus_m", "route_length_m"):
        if key in region:
            low, high = region[key]
            if not 0 <= low < high or not np.isfinite(high):
                raise ValueError(f"Invalid {key} station range")
    return region


def select_network(data, region):
    rows = data["route"]
    branches = data.get("connections", [])
    metadata = data.get("connection_metadata")
    if metadata is not None and len(branches) != len(metadata):
        raise ValueError("Each connection needs matching metadata")
    if metadata is not None:
        branches = [branch for branch, info in zip(branches, metadata) if info["length_m"] >= 5.0]
    if "route_node_span" in region:
        start, end = region["route_node_span"]
        nodes = [point[2]["node_id"] for point in rows]
        if nodes.count(start) != 1 or nodes.count(end) != 1 or nodes.index(start) >= nodes.index(end):
            raise ValueError("Expected distinct, ordered OSM anchor nodes on the route")
        rows = rows[nodes.index(start):nodes.index(end) + 1]
        # Tags describe the outgoing way; the last point has no outgoing edge in the excerpt.
        rows[-1] = [*rows[-1][:2], {**rows[-2][2], "node_id": end}]
        kept = {point[2]["node_id"] for point in rows}
        branches = [line for line in branches if line[0][2]["node_id"] in kept or line[-1][2]["node_id"] in kept]
    return rows, branches


def locate_waypoints(region, route, index, tunnels):
    longest = max(tunnels, key=lambda span: span[1] - span[0], default=None)
    if region.get("min_longest_tunnel_m", 0) > (longest[1] - longest[0] if longest else 0):
        raise ValueError("The route does not contain its required mapped tunnel")
    waypoints = []
    spawn = 0.0
    for point in region.get("waypoints", []):
        if "lon_lat" in point:
            xy = project(np.array([point["lon_lat"]]), GEO, region["projected_crs"])[0]
            station = route.station[index.query(xy)[1]]
        elif "tunnel_endpoint" in point:
            if longest is None:
                raise ValueError("Cannot anchor waypoint to a missing tunnel")
            station = longest[{"start": 0, "end": 1}[point["tunnel_endpoint"]]] + point.get("offset_m", 0)
        elif "from_end_m" in point:
            station = route.station[-1] - point["from_end_m"]
        else:
            station = point["station_m"]
        if not 0 <= station <= route.station[-1]:
            raise ValueError(f"Waypoint outside route: {point['label']}")
        waypoints.append({"label": point["label"], "station_m": float(station)})
        if point.get("spawn"):
            spawn = float(station)
    return sorted(waypoints, key=lambda point: point["station_m"]), spawn
