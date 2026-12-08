"""Extract a region's directed road centreline and adjoining roads from OpenStreetMap JSON."""

import argparse
from collections import defaultdict
from dataclasses import dataclass
from heapq import heappop, heappush
import json
from math import asin, cos, isfinite, radians, sin, sqrt, tan
from pathlib import Path
import re


DEFAULT_REGION = Path(__file__).resolve().parents[2] / "assets/world/regions/dn7c.json"
OSM_API = "https://api.openstreetmap.org/api/0.6"


@dataclass(frozen=True)
class Edge:
    a: int
    b: int
    length_m: float
    way_id: int
    tags: dict

    def other(self, node):
        return self.b if self.a == node else self.a

    def key(self):
        return min(self.a, self.b), max(self.a, self.b)


def load_osm(sources):
    nodes, ways, relations = {}, {}, {}
    for path in sources:
        for item in json.loads(path.read_bytes())["elements"]:
            match item["type"]:
                case "node":
                    nodes[item["id"]] = (item["lon"], item["lat"])
                case "way":
                    ways[item["id"]] = item
                case "relation":
                    relations[item["id"]] = item
    return nodes, ways, relations


def distance_m(a, b):
    lon_a, lat_a = map(radians, a)
    lon_b, lat_b = map(radians, b)
    half_chord = sin((lat_b - lat_a) * 0.5) ** 2 + cos(lat_a) * cos(lat_b) * sin((lon_b - lon_a) * 0.5) ** 2
    return 12742017.6 * asin(min(1.0, sqrt(half_chord)))


def references(tags):
    return set(tags.get("ref", "").upper().replace(" ", "").split(";")) - {""}


def build_edges(nodes, ways):
    return [Edge(a, b, distance_m(nodes[a], nodes[b]), way["id"], way.get("tags", {}))
            for way in ways for a, b in zip(way["nodes"], way["nodes"][1:])
            if a in nodes and b in nodes and a != b and nodes[a] != nodes[b]]


def adjacency(edges, directed=False):
    result = defaultdict(list)
    for edge in edges:
        direction = edge.tags.get("oneway", "yes" if edge.tags.get("junction") == "roundabout" else "no")
        if not directed or direction != "-1":
            result[edge.a].append(edge)
        if not directed or direction not in {"yes", "1", "true"}:
            result[edge.b].append(edge)
    return result


def walk(graph, sources, targets=None, limit=float("inf")):
    distance = {node: 0.0 for node in sources}
    previous = {}
    pending = []
    for node in sources:
        heappush(pending, (0.0, node))
    while pending:
        cost, here = heappop(pending)
        if cost != distance[here]:
            continue
        if targets is not None and here in targets:
            return here, distance, previous
        for edge in graph[here]:
            there = edge.other(here)
            length = cost + edge.length_m
            if length <= limit and length < distance.get(there, float("inf")):
                distance[there] = length
                previous[there] = here, edge
                heappush(pending, (length, there))
    return None, distance, previous


def is_tagged(tags, key):
    return tags.get(key, "no") not in {"no", "0", "false"}


def _width_metres(value):
    match = re.fullmatch(r"\s*(\d+(?:\.\d+)?)\s*(m|ft)?\s*", value or "")
    if match:
        return float(match[1]) * (0.3048 if match[2] == "ft" else 1.0)
    imperial = re.fullmatch(r"""\s*(\d+)'\s*(\d+(?:\.\d+)?)?"?\s*""", value or "")
    if imperial:
        return float(imperial[1]) * 0.3048 + float(imperial[2] or 0) * 0.0254
    return None


def edge_metadata(node, edge, forward=True):
    tags = edge.tags
    raw_lanes = tags.get("lanes", "")
    lanes = int(raw_lanes) if raw_lanes.isascii() and raw_lanes.isdigit() else 0
    if not lanes:
        single = tags.get("oneway", "yes" if tags.get("junction") == "roundabout" else "no")
        lanes = 1 if single in {"yes", "1", "true", "-1"} else 2
    width = 3.25 * lanes + 0.5
    width_source = "estimated_from_lanes" if raw_lanes.isdigit() else "estimated_default"
    for key in ("width", "width:carriageway", "est_width"):
        metres = _width_metres(tags.get(key))
        if metres and metres > 0.0:
            width, width_source = metres, "osm" if key != "est_width" else "osm_estimate"
            break
    result = {"node_id": node, "way_id": edge.way_id, "ref": tags.get("ref", ""),
            "name": tags.get("name", ""), "tunnel": is_tagged(tags, "tunnel"),
            "tunnel_kind": tags.get("tunnel", ""),
            "bridge": is_tagged(tags, "bridge"), "junction": tags.get("junction", ""),
            "highway": tags.get("highway", ""), "surface": tags.get("surface", ""),
            "lanes": lanes, "width_m": width, "width_source": width_source}
    across = re.fullmatch(r"\s*([+-]?\d+(?:\.\d+)?)\s*(%|°)\s*", tags.get("incline:across", ""))
    if across:
        value = float(across[1])
        if across[2] == "%" or abs(value) < 90.0:
            percent = value if across[2] == "%" else 100.0 * tan(radians(value))
            # OSM records positive downhill to the right of the directed way.
            result["crossfall_right_percent"] = -percent if forward else percent
            result["crossfall_source"] = "osm:incline:across"
    return result


def line_points(nodes, node_ids, edges):
    # Each record describes the outgoing edge. The final node repeats the
    # preceding edge to make interpolation at the endpoint unambiguous.
    rows = []
    for i, node in enumerate(node_ids):
        segment = min(i, len(edges) - 1)
        edge = edges[segment]
        rows.append([*nodes[node], edge_metadata(node, edge, node_ids[segment] == edge.a)])
    return rows


def route_chain(nodes, ways, relation, spec, length_range=None):
    start = spec["start_node_id"]
    ends = set(spec["end_node_ids"])
    if not ends or start in ends:
        raise ValueError("Provide at least one route end node distinct from the start")
    allowed = (references({"ref": ";".join(spec["route_refs"])}) if "route_refs" in spec
               else references(relation.get("tags", {})))
    main_ways = []
    for member in relation["members"]:
        if member["type"] != "way":
            continue
        way = ways[member["ref"]]
        tags = way.get("tags", {})
        refs = references(tags)
        if tags.get("highway") and (not allowed or not refs or refs.intersection(allowed)):
            main_ways.append(way)
    candidates = build_edges(nodes, main_ways)
    target, _, previous = walk(adjacency(candidates, directed=True), {start}, ends)
    if target is None:
        raise ValueError(f"No directed path on OSM relation {relation['id']} from node {start} to {sorted(ends)}")
    node_ids, edges = [target], []
    while node_ids[-1] != start:
        node, edge = previous[node_ids[-1]]
        node_ids.append(node)
        edges.append(edge)
    node_ids.reverse()
    edges.reverse()
    length = sum(edge.length_m for edge in edges)
    if length_range and not length_range[0] <= length <= length_range[1]:
        raise ValueError(f"Directed path length {length:.1f} m outside configured range {length_range}")
    missing = set(spec.get("required_way_ids", [])) - {edge.way_id for edge in edges}
    if missing:
        raise ValueError(f"Directed path does not cover required OSM ways {sorted(missing)}")
    return node_ids, edges, candidates


def split_paths(edges, anchors):
    graph = adjacency(edges)
    split_nodes = anchors | {node for node, linked in graph.items() if len(linked) != 2}
    seen = set()

    def trace(start, edge):
        here = start
        nodes, chain = [here], []
        while edge.key() not in seen:
            seen.add(edge.key())
            chain.append(edge)
            here = edge.other(here)
            nodes.append(here)
            if here in split_nodes or here == start:
                break
            edge = next(link for link in graph[here] if link.key() != edge.key())
        return nodes, chain

    for node in sorted(split_nodes):
        for edge in graph.get(node, []):
            if edge.key() not in seen:
                yield trace(node, edge)
    for edge in edges:
        if edge.key() not in seen:
            yield trace(edge.a, edge)


def approach_paths(nodes, ways, main_nodes, main_edges, main_candidates, approach_m, approach_refs):
    if not approach_refs or approach_m == 0:
        return
    main_keys = {edge.key() for edge in main_edges}
    road_ways = [way for way in ways.values() if way.get("tags", {}).get("highway")
                 and references(way["tags"]).intersection(approach_refs)]
    edges = {edge.key(): edge for edge in [*build_edges(nodes, road_ways), *main_candidates]
             if edge.key() not in main_keys}
    # Include the unused inbound/outbound arms on the real approach junctions
    # when reachable from a paved national road in the query window.
    anchors = set(main_nodes)
    for ref in approach_refs:
        ref_seeds = {node for edge in edges.values() if ref in references(edge.tags)
                     for node in (edge.a, edge.b)}
        eligible = {key: edge for key, edge in edges.items()
                    if ref in references(edge.tags) or not references(edge.tags).intersection(approach_refs)}
        seeds = anchors.intersection(ref_seeds)
        if not seeds:
            # Some connectors meet the unused arm of a divided junction.
            # Start from that national-road arm's shared node in the graph.
            seeds = anchors.intersection(adjacency(eligible.values()))
            seeds = {node for node in seeds if any(distance_m(nodes[node], nodes[ref_node]) < 150.0
                                                  for ref_node in ref_seeds)}
        if not seeds:
            continue
        _, distances, _ = walk(adjacency(eligible.values()), seeds, limit=approach_m)
        selection = [edge for edge in eligible.values() if edge.a in distances and edge.b in distances]
        for connected_nodes, chain in split_paths(selection, anchors):
            yield ref, connected_nodes, chain
            for edge in chain:
                edges.pop(edge.key(), None)


def extract(relation_file, approach_files, approach_m=None, *, region=DEFAULT_REGION):
    recipe = json.loads(Path(region).read_text(encoding="utf-8-sig"))
    spec = recipe.get("osm_extract")
    if not spec:
        raise ValueError(f"{region} has no osm_extract definition")
    relation_id = spec["relation_id"]
    if approach_m is None:
        approach_m = spec.get("approach_m", 1900.0)
    if not isfinite(approach_m) or approach_m < 0:
        raise ValueError("approach_m must be a non-negative distance in metres")
    approach_refs = [ref.upper().replace(" ", "") for ref in spec.get("approach_refs", [])]
    nodes, ways, relations = load_osm([relation_file, *approach_files])
    if relation_id not in relations:
        raise ValueError(f"The supplied OSM extracts do not contain relation {relation_id}")
    relation = relations[relation_id]
    main_nodes, main_edges, main_candidates = route_chain(nodes, ways, relation, spec, recipe.get("route_length_m"))
    connections, connection_metadata = [], []
    for ref, node_ids, edges in approach_paths(nodes, ways, main_nodes, main_edges, main_candidates, approach_m, approach_refs):
        connections.append(line_points(nodes, node_ids, edges))
        connection_metadata.append({"ref": ref, "length_m": sum(edge.length_m for edge in edges),
                                    "start_node_id": node_ids[0], "end_node_id": node_ids[-1]})
    approach_apis = {key: f"{OSM_API}/map.json?bbox=" + ",".join(map(str, box))
                     for key, box in spec.get("approach_boxes", {}).items()}
    return {"source_url": f"https://www.openstreetmap.org/relation/{relation_id}",
            "source_api": f"{OSM_API}/relation/{relation_id}/full.json", "approach_api": approach_apis,
            "attribution": "© OpenStreetMap contributors", "license": "ODbL 1.0",
            "relation_version": relation.get("version"), "relation_timestamp": relation.get("timestamp"),
            "length_m": sum(edge.length_m for edge in main_edges),
            "route": line_points(nodes, main_nodes, main_edges),
            "connections": connections, "connection_metadata": connection_metadata}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("relation", type=Path, help="Local OSM API relation/full.json including member ways and nodes")
    parser.add_argument("output", type=Path)
    parser.add_argument("approaches", nargs="*", type=Path, help="Optional API JSON bounding-box extracts")
    parser.add_argument("--region", type=Path, default=DEFAULT_REGION, help="Region recipe containing osm_extract")
    parser.add_argument("--approach-m", type=float, help="Override the recipe's approach length in metres")
    args = parser.parse_args()
    result = extract(args.relation, args.approaches, args.approach_m, region=args.region)
    args.output.write_text(json.dumps(result, ensure_ascii=False, separators=(",", ":")) + "\n", encoding="utf-8")
    print(f"{result['source_url']}: {result['length_m'] / 1000:.3f} km, {len(result['route'])} OSM nodes, "
          f"{len(result['connections'])} adjoining polylines")
