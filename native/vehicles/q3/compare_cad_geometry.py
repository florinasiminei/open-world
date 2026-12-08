"""Compare two registered geometry manifests in both directions inside Blender."""

import argparse
import bisect
import json
import math
import sys
from pathlib import Path
from random import Random

import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree


def by_slot(data):
    slots = {}
    for part in data["parts"]:
        vertices, triangles = slots.setdefault(part["slot"], ([], []))
        offset = len(vertices)
        vertices.extend(Vector(point) for point in part["vertices_m"])
        triangles.extend(tuple(offset + i for i in triangle) for triangle in part["triangles"])
    return slots


def load_mesh_candidate(path, reference):
    if path.suffix.lower() == ".blend":
        bpy.ops.wm.open_mainfile(filepath=str(path.resolve()))
    else:
        bpy.ops.wm.read_factory_settings(use_empty=True)
        bpy.ops.import_scene.gltf(filepath=str(path.resolve()))
    graph = bpy.context.evaluated_depsgraph_get()
    parts = []
    for obj in bpy.context.scene.objects:
        if obj.type != "MESH" or "slot" not in obj:
            continue
        evaluated = obj.evaluated_get(graph)
        mesh = evaluated.to_mesh()
        try:
            mesh.calc_loop_triangles()
            parts.append({
                "slot": obj["slot"],
                "vertices_m": [tuple(evaluated.matrix_world @ vertex.co) for vertex in mesh.vertices],
                "triangles": [tuple(triangle.vertices) for triangle in mesh.loop_triangles],
            })
        finally:
            evaluated.to_mesh_clear()
    metadata = next((obj for obj in bpy.context.scene.objects if "cad_vehicle" in obj), {})
    return {"vehicle": metadata.get("cad_vehicle", reference["vehicle"]),
            "coordinate_frame": metadata.get("coordinate_frame", reference["coordinate_frame"]),
            "reference": path.name, "parts": parts}


def measure(source, target, sample_count):
    vertices, triangles = source
    valid, cumulative, area = [], [], 0.0
    for a, b, c in triangles:
        p, q, r = vertices[a], vertices[b], vertices[c]
        triangle_area = (q-p).cross(r-p).length * .5
        if triangle_area > 0:
            area += triangle_area
            valid.append((p, q, r))
            cumulative.append(area)
    if not valid:
        raise ValueError("A selected slot has no non-degenerate triangles")

    tree = BVHTree.FromPolygons(*target, all_triangles=True)
    rng = Random(538)
    deviations = []
    for index in range(sample_count):
        area_position = area * (index + .5) / sample_count
        p, q, r = valid[bisect.bisect_left(cumulative, area_position)]
        u, v = math.sqrt(rng.random()), rng.random()
        point = p*(1-u) + q*(u*(1-v)) + r*(u*v)
        _, _, _, distance = tree.find_nearest(point)
        if distance is None:
            raise ValueError("Could not measure distance to target triangles")
        deviations.append(distance * 1000)
    deviations.sort()
    return {
        "samples": sample_count,
        "median_mm": (deviations[(sample_count-1)//2] + deviations[sample_count//2]) / 2,
        "p95_mm": deviations[math.ceil(sample_count * .95)-1],
        "sample_max_mm": deviations[-1],
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("reference", type=Path)
    parser.add_argument("candidate", type=Path)
    parser.add_argument("report", type=Path)
    parser.add_argument("--samples-per-slot", type=int, default=4000)
    parser.add_argument("--max-p95-mm", type=float)
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:])
    if args.samples_per_slot < 100:
        parser.error("Use at least 100 samples per slot")
    if args.max_p95_mm is not None and (not math.isfinite(args.max_p95_mm) or args.max_p95_mm <= 0):
        parser.error("--max-p95-mm must be positive and finite")
    reference = json.loads(args.reference.read_text(encoding="utf-8"))
    if args.candidate.suffix.lower() in (".blend", ".glb"):
        candidate = load_mesh_candidate(args.candidate, reference)
    else:
        candidate = json.loads(args.candidate.read_text(encoding="utf-8"))
    if any(reference[key] != candidate[key] for key in ("vehicle", "coordinate_frame")):
        parser.error("Use matching vehicles and registered coordinate conventions")
    reference_slots, candidate_slots = by_slot(reference), by_slot(candidate)
    if not reference_slots or reference_slots.keys() != candidate_slots.keys():
        parser.error("The reference and candidate must cover the same slots")
    report = {
        "vehicle": reference["vehicle"],
        "reference": reference["reference"],
        "reference_kind": reference["source_kind"],
        "reference_step_sha256": reference["source_sha256"],
        "candidate": candidate["reference"],
        "method": "Unsigned nearest distances from area-sampled triangles, without realignment",
        "slots": {
            slot: {
                "reference_to_candidate": measure(reference_slots[slot], candidate_slots[slot], args.samples_per_slot),
                "candidate_to_reference": measure(candidate_slots[slot], reference_slots[slot], args.samples_per_slot),
            } for slot in reference_slots
        },
    }
    if args.max_p95_mm is not None:
        report["max_p95_mm"] = args.max_p95_mm
        report["over_limit_slots"] = [
            slot for slot, directions in report["slots"].items()
            if any(result["p95_mm"] > args.max_p95_mm for result in directions.values())
        ]
    with args.report.open("x", encoding="utf-8") as file:
        json.dump(report, file, ensure_ascii=False, allow_nan=False, indent=2)
    print(f"Compared {len(reference_slots)} slots in both directions")
    if report.get("over_limit_slots"):
        raise ValueError(f"p95 tolerance exceeded: {', '.join(report['over_limit_slots'])}")


if __name__ == "__main__":
    main()
