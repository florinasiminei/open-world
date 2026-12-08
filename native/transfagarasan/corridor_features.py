"""Export mapped buildings and surface water in the road mesh's local X/Z frame."""

from collections import Counter, defaultdict
import json
from pathlib import Path

import numpy as np

from corridor_osm import _width_metres, load_osm
from import_sector import GEO, project


def _kind(tags):
    for key in ("building:part", "building"):
        if tags.get(key) not in (None, "", "no"):
            return key
    if tags.get("natural") == "water" or tags.get("waterway") == "riverbank":
        return "water_area"
    if tags.get("waterway") in {"river", "stream", "canal", "drain", "ditch", "tidal_channel"}:
        return "water_area" if tags.get("area") == "yes" else "watercourse"
    return None


def _rings(segments):
    """Join ways by exact OSM node ids, including reversed member ways."""
    remaining = set(range(len(segments)))
    ends = defaultdict(list)
    for i, ids in enumerate(segments):
        if len(ids) < 2:
            raise ValueError("short_member")
        ends[ids[0]].append(i)
        ends[ids[-1]].append(i)
    rings = []
    while remaining:
        index = min(remaining)
        remaining.remove(index)
        ring = list(segments[index])
        while ring[-1] != ring[0]:
            links = [i for i in ends[ring[-1]] if i in remaining]
            if len(links) != 1:
                raise ValueError("open_or_ambiguous_ring")
            other = segments[links[0]]
            ring.extend(other[1:] if other[0] == ring[-1] else other[-2::-1])
            remaining.remove(links[0])
        if len(set(ring)) < 3 or len(set(ring)) != len(ring) - 1:
            raise ValueError("degenerate_or_touching_ring")
        rings.append(ring)
    return rings


def _inside(point, ring):
    a, b = ring[:-1], ring[1:]
    crossed = (a[:, 1] > point[1]) != (b[:, 1] > point[1])
    a, b = a[crossed], b[crossed]
    x = a[:, 0] + (point[1] - a[:, 1]) * (b[:, 0] - a[:, 0]) / (b[:, 1] - a[:, 1])
    return np.count_nonzero(point[0] < x) % 2 == 1


def _height(tags):
    source = tags.get("source:height", "").lower()
    for key in ("height", "est_height"):
        value = _width_metres(tags.get(key))
        if value is not None:
            status = "tagged"
            if key == "est_height" or "estimat" in source:
                status = "estimated"
            elif source in {"measured", "survey", "laser", "lidar"}:
                status = "surveyed"
            return value, status
    return None, "unknown"


def write_mapped_features(output_dir, sources, projected_crs, origin, bounds):
    """Select whole features by bounding-box overlap, preserving the mapped direction of flow lines."""
    sources = tuple(sources)
    nodes, ways, relations = load_osm(sources)
    ids = list(nodes)
    origin = np.asarray(origin[:2])
    world = project(np.array([nodes[node] for node in ids]), GEO, projected_crs) if ids else np.empty((0, 2))
    local = dict(zip(ids, (world - origin) * [1, -1]))
    x0, n0, x1, n1 = bounds
    lower = [x0 - origin[0], origin[1] - n1]
    upper = [x1 - origin[0], origin[1] - n0]
    features, skipped, consumed = [], [], set()

    def coordinates(node_ids):
        try:
            return np.array([local[node] for node in node_ids])
        except KeyError as missing:
            raise ValueError("missing_node_" + str(missing.args[0])) from missing

    def add(source_id, kind, tags, geometry_type, parts, vertices):
        if np.any(vertices.max(axis=0) < lower) or np.any(vertices.min(axis=0) > upper):
            return
        props = {key: tags[key] for key in ("name", "building", "building:part", "building:levels",
                 "height", "est_height", "source:height", "min_height", "roof:shape", "water", "waterway",
                 "width", "intermittent", "seasonal", "tunnel", "layer") if key in tags}
        if kind.startswith("building"):
            props["height_m"], props["height_status"] = _height(tags)
        features.append({"id": source_id, "kind": kind, "geometry": geometry_type, "coordinates": parts,
                         "tags": props})

    for relation_id, relation in sorted(relations.items()):
        tags = relation.get("tags", {})
        members = relation.get("members", [])
        kind = _kind(tags)
        if not kind and tags.get("type") == "multipolygon":
            # Old-style OSM multipolygons can place the feature tags on their
            # outer member. Only inherit a consistent classification.
            outlines = [ways[m["ref"]].get("tags", {}) for m in members if m["type"] == "way"
                        and m.get("role") in ("", "outer") and m["ref"] in ways]
            typed = [t for t in outlines if _kind(t)]
            types = {_kind(t) for t in typed}
            if len(types) == 1:
                kind = types.pop()
                tags = {**typed[0], **tags}
        if not kind:
            continue
        source_id = f"relation/{relation_id}"
        try:
            if tags.get("type") != "multipolygon" or kind == "watercourse":
                raise ValueError("unsupported_relation_geometry")
            groups = {"outer": [], "inner": []}
            # Rendering the outer member of an incomplete relation as an
            # independent polygon would silently fill its missing courtyards.
            consumed.update((m["ref"], kind) for m in members
                            if m["type"] == "way" and m.get("role") in ("outer", ""))
            for member in members:
                role = member.get("role") or "outer"
                if member["type"] != "way" or role not in groups:
                    raise ValueError("unsupported_member_role_or_type")
                ref = member["ref"]
                if ref not in ways:
                    raise ValueError(f"missing_way_{ref}")
                groups[role].append(ways[ref]["nodes"])
            outer = [coordinates(ring) for ring in _rings(groups["outer"])]
            if not outer:
                raise ValueError("missing_outer")
            parts = [[ring.round(3).tolist()] for ring in outer]
            for ring in _rings(groups["inner"]):
                hole = coordinates(ring)
                owners = [i for i, polygon in enumerate(outer) if _inside(hole[0], polygon)]
                if len(owners) != 1:
                    raise ValueError("ambiguous_inner_ring")
                parts[owners[0]].append(hole.round(3).tolist())
            add(source_id, kind, tags, "MultiPolygon", parts, np.concatenate(outer))
        except ValueError as error:
            skipped.append({"id": source_id, "reason": str(error)})

    for way_id, way in sorted(ways.items()):
        tags = way.get("tags", {})
        kind = _kind(tags)
        if not kind or (way_id, kind) in consumed:
            continue
        source_id = f"way/{way_id}"
        try:
            path = way["nodes"]
            points = coordinates(path)
            if kind == "watercourse":
                if len(set(path)) < 2:
                    raise ValueError("short_watercourse")
                add(source_id, kind, tags, "LineString", points.round(3).tolist(), points)
            else:
                if len(path) < 4 or path[0] != path[-1] or len(set(path)) != len(path) - 1:
                    raise ValueError("open_or_degenerate_polygon")
                add(source_id, kind, tags, "Polygon", [points.round(3).tolist()], points)
        except ValueError as error:
            skipped.append({"id": source_id, "reason": str(error)})

    file_name = "mapped-features.json"
    summary = {"file": file_name, "counts": dict(sorted(Counter(f["kind"] for f in features).items())),
               "skipped": len(skipped)}
    data = {"schema": 1, "source": "© OpenStreetMap contributors", "license": "https://www.openstreetmap.org/copyright",
            "source_files": [Path(path).name for path in sources],
            "projected_crs": str(projected_crs), "origin_east_north_m": origin.tolist(),
            "axes": ["east_m", "south_m"], "bounds_east_north_m": list(bounds),
            "features": features, "skipped": skipped}
    path = Path(output_dir) / file_name
    path.write_text(json.dumps(data, ensure_ascii=False, allow_nan=False, separators=(",", ":")) + "\n",
                    encoding="utf-8")
    return summary
