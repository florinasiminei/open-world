"""Read a STEP assembly with Open CASCADE and stage selected exterior panels."""

import argparse
import hashlib
import json
import math
import re
from pathlib import Path

from OCP.BRep import BRep_Tool
from OCP.BRepMesh import BRepMesh_IncrementalMesh
from OCP.IFSelect import IFSelect_RetDone
from OCP.STEPCAFControl import STEPCAFControl_Reader
from OCP.TCollection import TCollection_AsciiString, TCollection_ExtendedString
from OCP.TDataStd import TDataStd_Name
from OCP.TDF import TDF_Label, TDF_LabelSequence, TDF_Tool
from OCP.TDocStd import TDocStd_Document
from OCP.TopAbs import TopAbs_COMPOUND, TopAbs_COMPSOLID, TopAbs_FACE, TopAbs_REVERSED
from OCP.TopExp import TopExp_Explorer
from OCP.TopLoc import TopLoc_Location
from OCP.TopoDS import TopoDS, TopoDS_Iterator
from OCP.XCAFDoc import XCAFDoc_DocumentTool, XCAFDoc_ShapeTool


PILOT_SLOTS = (
    "DoorFront_L", "DoorRear_L", "Fender_L", "BPillar_L", "Rocker_L", "RoofPanel", "Quarter_L",
)


def label_name(label):
    name = TDataStd_Name()
    if label.FindAttribute(TDataStd_Name.GetID_s(), name):
        return TCollection_AsciiString(name.Get(), "?").ToCString()
    return ""


def label_id(label):
    entry = TCollection_AsciiString()
    TDF_Tool.Entry_s(label, entry)
    return entry.ToCString()


def read_step(path):
    document = TDocStd_Document(TCollection_ExtendedString("MDTV-XCAF"))
    reader = STEPCAFControl_Reader()
    reader.SetNameMode(True)
    if reader.ReadFile(str(path)) != IFSelect_RetDone:
        raise ValueError(f"Cannot read STEP file: {path}")
    # OCCT's internal target length unit is expressed in millimetres.
    reader.Reader().SetSystemLengthUnit(1.0)
    if not reader.Transfer(document):
        raise ValueError(f"Cannot transfer STEP assembly: {path}")
    tool = XCAFDoc_DocumentTool.ShapeTool_s(document.Main())
    return document, tool


def instances(tool):
    def walk(instance, parent_id, parent_location):
        instance_id = label_id(instance)
        path = f"{parent_id}/{instance_id}" if parent_id else instance_id
        location = parent_location.Multiplied(XCAFDoc_ShapeTool.GetLocation_s(instance))
        definition = TDF_Label()
        if not XCAFDoc_ShapeTool.GetReferredShape_s(instance, definition):
            definition = instance
        children = TDF_LabelSequence()
        if XCAFDoc_ShapeTool.GetComponents_s(definition, children):
            for index in range(1, children.Length() + 1):
                yield from walk(children.Value(index), path, location)
        else:
            shape = XCAFDoc_ShapeTool.GetShape_s(definition)
            if not shape.IsNull():
                yield path, label_name(instance), label_name(definition), shape.Located(location)

    roots = TDF_LabelSequence()
    tool.GetFreeShapes(roots)
    for index in range(1, roots.Length() + 1):
        yield from walk(roots.Value(index), "", TopLoc_Location())


def compound_parts(uid, instance_name, part_name, shape):
    if shape.ShapeType() not in (TopAbs_COMPOUND, TopAbs_COMPSOLID):
        yield uid, instance_name, part_name, shape
        return
    children = TopoDS_Iterator(shape, True, True)
    index = 1
    while children.More():
        yield from compound_parts(f"{uid}#{index}", instance_name, f"{part_name or 'Body'}.{index}",
                                  children.Value())
        children.Next()
        index += 1


def tessellate(shape, linear_mm, angular_deg, allow_partial_mesh):
    mesher = BRepMesh_IncrementalMesh(shape, linear_mm, False, math.radians(angular_deg), True)
    if not mesher.IsDone():
        raise ValueError("OCCT failed to mesh selected part")
    points, triangles = [], []
    omitted_faces = 0
    explorer = TopExp_Explorer(shape, TopAbs_FACE)
    while explorer.More():
        face = TopoDS.Face_s(explorer.Current())
        explorer.Next()
        location = TopLoc_Location()
        mesh = BRep_Tool.Triangulation_s(face, location)
        if mesh is None or mesh.NbTriangles() == 0:
            if not allow_partial_mesh:
                raise ValueError("Selected part has a face without triangles")
            omitted_faces += 1
            continue
        offset = len(points)
        transform = location.Transformation()
        for index in range(1, mesh.NbNodes() + 1):
            point = mesh.Node(index).Transformed(transform)
            points.append((point.X(), point.Y(), point.Z()))
        reverse = (face.Orientation() == TopAbs_REVERSED) != transform.IsNegative()
        for index in range(1, mesh.NbTriangles() + 1):
            a, b, c = mesh.Triangle(index).Get()
            triangles.append(tuple(offset + i - 1 for i in ((a, c, b) if reverse else (a, b, c))))
    if not triangles:
        raise ValueError("Selected part has no surface faces")
    return points, triangles, omitted_faces


def bounds(points):
    return [[min(axis), max(axis)] for axis in zip(*points)]


def register_frame(config, length_scale):
    axes = config["axes"]
    unit_vectors = {(1, 0, 0), (0, 1, 0), (0, 0, 1), (-1, 0, 0), (0, -1, 0), (0, 0, -1)}
    basis = [tuple(axes[key]) for key in ("right", "forward", "up")]
    if any(vector not in unit_vectors for vector in basis) or len({tuple(map(abs, v)) for v in basis}) != 3:
        raise ValueError("Use three distinct signed CAD axes for right, forward and up")
    a, b, c = basis
    cross = (a[1]*b[2]-a[2]*b[1], a[2]*b[0]-a[0]*b[2], a[0]*b[1]-a[1]*b[0])
    if cross != c:
        raise ValueError("The registration must be right-handed")
    origin = config["origin_mm"]
    if len(origin) != 3 or not all(math.isfinite(x) for x in origin):
        raise ValueError("Invalid CAD origin")

    def point_m(coordinates):
        return tuple(sum(axis[i] * (coordinates[i] * length_scale - origin[i]) for i in range(3)) / 1000.0
                     for axis in basis)

    return point_m


def stage(path, config, parts, linear_mm, angular_deg):
    if not config["vehicle"].strip() or config["source_kind"] not in ("vehicle_cad", "synthetic_fixture"):
        raise ValueError("The manifest must identify the vehicle and the source kind")
    if not config["reference"].strip():
        raise ValueError("Provide the source or donor reference")
    length_scale = config.get("length_scale", 1.0)
    if not math.isfinite(length_scale) or length_scale <= 0:
        raise ValueError("The CAD length scale must be finite and positive")
    if length_scale != 1 and not config.get("scale_note", "").strip():
        raise ValueError("Document why this source needs a length correction")
    point_m = register_frame(config, length_scale)
    slots = config["slots"]
    if not slots or "VehicleCAD" in slots or any(not re.fullmatch(r"[A-Za-z][A-Za-z0-9_]*", name)
                                                 for name in slots):
        raise ValueError("Map at least one slot using a valid Blender and Godot node name")
    if any(not isinstance(ids, list) or not ids or not all(isinstance(uid, str) for uid in ids)
           for ids in slots.values()):
        raise ValueError("Each slot must list one or more CAD instance paths")
    selected = [uid for ids in slots.values() for uid in ids]
    if len(selected) != len(set(selected)) or set(selected) - parts.keys():
        raise ValueError("The manifest has duplicate or unknown instance paths")
    if config["vehicle"] == "Audi Q3 F3 SUV" and set(slots) != set(PILOT_SLOTS):
        raise ValueError("Map all seven pilot slots listed by the inventory")
    pivots_m = {}
    for slot, pivot in config.get("pivots_mm", {}).items():
        if slot not in slots or len(pivot) != 3 or not all(math.isfinite(x) for x in pivot):
            raise ValueError(f"Invalid pivot for slot: {slot}")
        pivots_m[slot] = [x / 1000.0 for x in pivot]
    output = {"vehicle": config["vehicle"], "source_kind": config["source_kind"],
              "reference": config["reference"], "source_file": path.name, "source_sha256": "",
              "coordinate_frame": "metres, +X right, +Y forward, +Z up",
              "origin_mm": config["origin_mm"], "axes": config["axes"],
              "length_scale": length_scale, "scale_note": config.get("scale_note", ""),
              "pivots_m": pivots_m,
              "linear_deflection_mm": linear_mm, "angular_deflection_deg": angular_deg, "parts": []}
    allow_partial_mesh = config.get("allow_partial_mesh", False)
    if not isinstance(allow_partial_mesh, bool):
        raise ValueError("allow_partial_mesh must be a boolean")
    output["allow_partial_mesh"] = allow_partial_mesh
    with path.open("rb") as source:
        output["source_sha256"] = hashlib.file_digest(source, "sha256").hexdigest()
    if config.get("source_sha256", output["source_sha256"]).lower() != output["source_sha256"]:
        raise ValueError("The STEP file does not match the manifest SHA-256")
    for slot, ids in slots.items():
        for uid in ids:
            _, instance_name, part_name, shape = parts[uid]
            try:
                points, triangles, omitted_faces = tessellate(shape, linear_mm / length_scale, angular_deg,
                                                              allow_partial_mesh)
            except ValueError as error:
                raise ValueError(f"{slot} ({uid}): {error}") from error
            points = [point_m(p) for p in points]
            output["parts"].append({"slot": slot, "instance": uid, "name": part_name or instance_name,
                                    "omitted_faces": omitted_faces,
                                    "bounds_m": bounds(points), "vertices_m": points, "triangles": triangles})
    return output


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("step", type=Path)
    parser.add_argument("--manifest", type=Path)
    parser.add_argument("--output", type=Path)
    parser.add_argument("--linear-mm", type=float, default=0.25)
    parser.add_argument("--angular-deg", type=float, default=8)
    parser.add_argument("--split-compounds", action="store_true", help="Expose geometric children of compound parts")
    args = parser.parse_args()
    if (args.manifest is None) != (args.output is None):
        parser.error("--manifest and --output must be supplied together")
    if not (0 < args.linear_mm <= 5 and 0 < args.angular_deg <= 45):
        parser.error("Use a positive deflection up to 5 mm and 45 degrees")
    document, tool = read_step(args.step)
    entries = instances(tool)
    if args.split_compounds:
        entries = (child for part in entries for child in compound_parts(*part))
    parts = {part[0]: part for part in entries}
    if not parts:
        parser.error("The STEP document contains no parts")
    if args.manifest is None:
        print(json.dumps({"pilot_slots": PILOT_SLOTS, "instances": [
            {"id": uid, "instance": name, "part": part_name} for uid, name, part_name, _ in parts.values()
        ]}, indent=2, ensure_ascii=False))
        return
    config = json.loads(args.manifest.read_text(encoding="utf-8-sig"))
    output = stage(args.step, config, parts, args.linear_mm, args.angular_deg)
    with args.output.open("x", encoding="utf-8") as file:
        json.dump(output, file, ensure_ascii=False, allow_nan=False, separators=(",", ":"))
    print(f"Staged {len(output['parts'])} CAD instances in {args.output}")


if __name__ == "__main__":
    main()
