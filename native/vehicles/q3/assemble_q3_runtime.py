"""Fit the component studies to the Q3 shell and export the body for Bâlea."""

import math
import shutil
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
from q3_front_detail import build_front
from q3_finish import fit_window_materials, refine_door_reveal, seat_hatch_fittings, tune_studio
from q3_materials import build_materials
from q3_panels import export_local_part, reparent, split_upper_shell


build = Path(sys.argv[sys.argv.index("--") + 1]).resolve()
out = build / "Audi-Q3-Runtime"
out.mkdir(parents=True, exist_ok=True)
game_assets = Path(__file__).resolve().parents[3] / "assets" / "vehicles" / "q3"
source_dir = Path(__file__).resolve().parent / "source"
studies = source_dir / "Q3-Component-Studies"
bpy.ops.wm.open_mainfile(filepath=str(source_dir / "Audi-Q3-F3.blend"))
scene = bpy.context.scene
root = bpy.data.objects["Q3_F3_root"]
asset = root.users_collection[0]
paint = bpy.data.materials["Blue metallic lacquer"]
paint_shader = paint.node_tree.nodes["Principled BSDF"]
paint_shader.inputs["Base Color"].default_value = (.014, .085, .216, 1)
paint_shader.inputs["Roughness"].default_value = .34
paint_shader.inputs["Metallic"].default_value = .42
paint_shader.inputs["Coat Weight"].default_value = .28
paint_shader.inputs["Specular IOR Level"].default_value = .29
paint.diffuse_color = (.014, .085, .216, 1)
materials = build_materials(paint)


def remove_tree(obj):
    for child in list(obj.children):
        remove_tree(child)
    bpy.data.objects.remove(obj, do_unlink=True)


def read_study(directory, stem):
    with bpy.data.libraries.load(str(directory / f"{stem}.blend"), link=False) as (source, target):
        target.objects = [name for name in source.objects if not name.startswith(("Camera", "Softbox", "Study camera"))]
    for obj in target.objects:
        asset.objects.link(obj)
    bpy.context.view_layer.update()
    return target.objects


def fit_mesh(obj, parent, transform, name, mirror=False):
    source_to_world = obj.matrix_world.copy()
    world_to_parent = parent.matrix_world.inverted()
    for vertex in obj.data.vertices:
        p = source_to_world @ vertex.co
        if mirror:
            p.x = -p.x
        vertex.co = world_to_parent @ transform(p)
    if mirror:
        bm = bmesh.new()
        bm.from_mesh(obj.data)
        bmesh.ops.reverse_faces(bm, faces=list(bm.faces))
        bm.to_mesh(obj.data)
        bm.free()
    obj.data.update()
    obj.parent = parent
    obj.matrix_parent_inverse = Matrix.Identity(4)
    obj.matrix_basis = Matrix.Identity(4)
    obj.name = name
    for index, material in enumerate(obj.data.materials):
        if material and material.name.startswith(("Mythos blue metallic", "Metallic blue")):
            obj.data.materials[index] = paint


def mount_original_door(area, side, sign):
    study_side = "left" if side == "L" else "right"
    stem = f"Q3-F3-{area}-door-study"
    directory = (source_dir / "Q3-Front-Door-Study" if area == "front" and study_side == "left"
                 else studies / f"door-{area}-{study_side}")
    parts = read_study(directory, stem)
    source_hinge = next(obj for obj in parts if obj.type == "EMPTY" and obj.parent is None)
    prefix = f"Door{area.title()}_{side}"
    pivot = bpy.data.objects[prefix]
    for child in list(pivot.children):
        remove_tree(child)

    # The study uses X-left, while the car uses X-right. Keep the change of
    # handedness and the positioning entirely on the assembly transform.
    station = -.182 if area == "front" else -1.210
    placement = Matrix.Translation(Vector((sign*.821, station, .273))) @ Matrix.Diagonal((-1, 1, 1, 1))
    pivot.location = placement @ source_hinge.matrix_world.translation
    bpy.context.view_layer.update()

    mounted = bpy.data.objects.new(f"{prefix}_BlenderStudy", None)
    asset.objects.link(mounted)
    mounted.parent = pivot
    mounted.matrix_basis = pivot.matrix_world.inverted() @ placement
    mounted["source_blend"] = str((directory / f"{stem}.blend").relative_to(source_dir))
    mounted["mount_type"] = "rigid_study"
    source_hinge.parent = mounted
    for obj in parts:
        if obj.type == "MESH":
            obj["source_object"] = obj.name
            obj.name = f"{prefix}_{obj.name}"


for side, sign in (("L", -1), ("R", 1)):
    for area in ("front", "rear"):
        mount_original_door(area, side, sign)
    for label in (f"Pillar {sign} 3", f"Pillar {sign} 5", f"Side window chrome surround {sign}"):
        remove_tree(bpy.data.objects[label])


# Recenter the factory R17 wheel on its hub before export. The scene instances
# one right-facing asset and mirrors its orientation on the opposite hubs.
wheel_17 = bpy.data.objects["wheel_front_right"]
wheel_17.location = (0, 0, 0)
bpy.ops.object.select_all(action="DESELECT")
for obj in [wheel_17, *wheel_17.children_recursive]:
    obj.select_set(True)
bpy.context.view_layer.objects.active = wheel_17
bpy.ops.export_scene.gltf(filepath=str(out / "Q3-wheel-17.glb"), export_format="GLB",
                          use_selection=True, export_animations=False)

tail = bpy.data.objects["Tailgate"]
for child in list(tail.children):
    if not child.name.startswith(("Rear plate recess", "Four-ring badge")):
        remove_tree(child)
for obj in list(root.children):
    if obj.name.startswith(("TailLamp_", "Rear painted bumper", "Satin rear diffuser insert",
                            "Bumper and diffuser joint", "Rear lower bumper",
                            "Rear horizontal reflector", "Rear exhaust trim recess",
                            "Satin outline on exhaust trim", "Rear bumper support", "wheel_")):
        remove_tree(obj)

brake_index = 0


def mount_rear(stem, parent, y_offset, selection=lambda obj: True, lateral_fit=lambda x, name: x,
               height_fit=lambda p: p.z, depth_fit=lambda p: 0.0):
    global brake_index
    parts = read_study(studies / stem, stem)
    for obj in parts:
        if obj.type != "MESH" or not selection(obj):
            continue
        original_name = obj.name
        name = f"{stem}_{original_name}"
        if "LED perimeter light guide" in original_name:
            name = f"BrakeLight_{brake_index}"
            brake_index += 1
            for mat in obj.data.materials:
                mat.node_tree.nodes["Principled BSDF"].inputs["Emission Strength"].default_value = .58
        fit_mesh(obj, parent, lambda p: Vector((
            lateral_fit(-p.x, original_name), y_offset-p.y+depth_fit(p), height_fit(p))), name)
    for obj in parts:
        if obj.parent != parent:
            bpy.data.objects.remove(obj, do_unlink=True)


def hatch_lamp_fit(x, name):
    if name.startswith(("Lens housing", "Polycarbonate lens", "LED perimeter", "Reverse optical")):
        return math.copysign(.226 + (abs(x)-.226)*1.075, x)
    return x


def hatch_lower_depth(p):
    blend = max(0.0, min(1.0, (.965 - p.z)/.22))
    return -.045 * blend * blend * (3 - 2*blend)


mount_rear("liftgate", tail, -1.613, lateral_fit=hatch_lamp_fit, depth_fit=hatch_lower_depth)
seat_hatch_fittings(tail)


def bumper_height(p):
    support = max(0.0, min(1.0, (p.z - .65) / .09))
    return p.z + .017 * support**2 * max(0.0, 1.0 - (abs(p.x)/.865)**4)


def mount_parent(name):
    part = bpy.data.objects.new(name, None)
    asset.objects.link(part)
    part.parent = root
    return part


def add_cabin_structure():
    trim = materials["plastic"]
    cabin = mount_parent("Interior")
    for obj in list(root.children):
        if obj.name.startswith(("Dashboard", "Front seatback", "Front head restraint",
                                "Rear head restraint", "Rear bench seatback")):
            reparent(obj, cabin)
            obj.data.materials[0] = trim if obj.name.startswith("Dashboard") else materials["leather"]

    def reinforcement(name, start, end, width, length):
        start, end = Vector(start), Vector(end)
        axis = end - start
        scale = Vector((width*.5, length*.5, axis.length*.5))
        vertices = [(scale.x*x, scale.y*y, scale.z*z) for x, y, z in (
            (-1,-1,-1),(1,-1,-1),(1,1,-1),(-1,1,-1),
            (-1,-1,1),(1,-1,1),(1,1,1),(-1,1,1))]
        data = bpy.data.meshes.new(name)
        data.from_pydata(vertices, [], [(3,2,1,0),(4,5,6,7),(0,1,5,4),(1,2,6,5),(2,3,7,6),(3,0,4,7)])
        data.materials.append(trim)
        piece = bpy.data.objects.new(name, data)
        asset.objects.link(piece)
        piece.parent = cabin
        piece.location = (start+end)*.5
        piece.rotation_euler = axis.to_track_quat("Z", "Y").to_euler()
        bevel = piece.modifiers.new("Rolled edge", "BEVEL")
        bevel.width = .012
        bevel.segments = 2

    reinforcement("Cabin floor and carpet", (0,-1.34,.38), (0,.97,.38), 1.48, .064)
    for sign, side in ((-1,"L"),(1,"R")):
        reinforcement(f"Inner sill_{side}", (sign*.755,-1.12,.41), (sign*.755,.85,.41), .11, .13)
        reinforcement(f"Fixed B pillar_{side}", (sign*.765,-.17,.43), (sign*.664,-.164,1.550), .049, .074)


add_cabin_structure()
mount_rear("rear-bumper", mount_parent("RearBumperAssembly"), -2.055, height_fit=bumper_height)
for side, slot in (("left", "R"), ("right", "L")):
    # Give the fixed lens housing clearance from the stamped hatch edge.
    mount_rear(f"rear-stop-{side}", mount_parent(f"TailLampAssembly_{slot}"), -2.096,
               lambda obj: obj.name.startswith("Quarter "),
               lambda x, name: math.copysign(.666 + (abs(x)-.607)*.78, x))

for name in ("Windshield", "WindowQuarter_L", "WindowQuarter_R"):
    pane = bpy.data.objects[name]
    modifier = pane.modifiers.new("Glazing 4.5 mm", "SOLIDIFY")
    modifier.thickness = 0.0045
    modifier.offset = 0

# Close the front corner of the side glazing with a narrow painted A-pillar.
# The two upper points on the former cowl panel already follow the windscreen.
for sign, side in ((-1, "L"), (1, "R")):
    pane = bpy.data.objects[f"A-pillar and cowl skirt {sign}"]
    pane.name = f"FrontFixedGlass_{side}"
    pane.data.materials[0] = bpy.data.materials["Tinted glass"]
    glazing = pane.modifiers.new("Tempered glazing 4 mm", "SOLIDIFY")
    glazing.thickness = 0.004
    glazing.offset = 0
    bpy.data.objects.remove(bpy.data.objects[f"Pillar {sign} 8"], do_unlink=True)

    data = bpy.data.curves.new(f"A-pillar_{side}", "CURVE")
    data.dimensions = "3D"
    data.bevel_depth = 0.018
    data.bevel_resolution = 2
    spline = data.splines.new("POLY")
    spline.points.add(1)
    for point, index in zip(spline.points, (2, 5)):
        point.co = (*pane.data.vertices[index].co, 1.0)
    data.materials.append(paint)
    pillar = bpy.data.objects.new(f"A-pillar_{side}", data)
    asset.objects.link(pillar)
    pillar.parent = root

build_front(asset, root)
panels = split_upper_shell(asset, mount_parent)
roof_panel = mount_parent("RoofPanel")
for obj in list(root.children):
    if obj.name.startswith(("Roof skin", "Roof rail", "Roof antenna")):
        reparent(obj, roof_panel)
    if obj.name.startswith("Wheel arch cladding"):
        obj.data.materials[0] = materials["rubber"]
for obj in root.children_recursive:
    if obj.name.startswith(("Four-ring emblem", "Four-ring badge")):
        obj.data.materials[0] = materials["chrome"]

# Fit the same 19-inch wheels that the suspension loads in Bâlea.
# This collection stays outside the body GLB.
wheel_collection = bpy.data.collections.new("S line 19-inch wheels · studio fit")
scene.collection.children.link(wheel_collection)
wheel_parts = read_study(studies / "wheel-s-line-19", "wheel-s-line-19")
wheel_root = next(obj for obj in wheel_parts if obj.type == "EMPTY")
for obj in wheel_parts:
    asset.objects.unlink(obj)
    wheel_collection.objects.link(obj)
wheel_children = list(wheel_root.children)
for index, (axle, side, sign, station, track) in enumerate((
        ("Front", "R", 1, 1.339, 1.584), ("Front", "L", -1, 1.339, 1.584),
        ("Rear", "R", 1, -1.339, 1.576), ("Rear", "L", -1, -1.339, 1.576))):
    wheel = wheel_root if index == 0 else bpy.data.objects.new("Wheel", None)
    wheel.name = f"StudioWheel_{axle}_{side}"
    wheel.location = (sign * track * .5, station, .3588)
    wheel.rotation_euler.z = 0.0 if sign > 0 else math.pi
    if index != 0:
        wheel_collection.objects.link(wheel)
        for component in wheel_children:
            copy = component.copy()
            copy.parent = wheel
            wheel_collection.objects.link(copy)

tune_studio(scene)
export_local_part(panels["Hood"], out / "Q3-hood-paint.glb")
export_local_part(panels["Hood"], out / "Q3-hood-carbon.glb", materials["carbon_fiber"])
bpy.ops.object.select_all(action="DESELECT")
root.select_set(True)
for obj in root.children_recursive:
    obj.select_set(True)
bpy.context.view_layer.objects.active = root
bpy.context.preferences.filepaths.save_version = 0
bpy.ops.wm.save_as_mainfile(filepath=str(out / "Q3-assembled.blend"))
bpy.ops.export_scene.gltf(filepath=str(out / "Q3-body.glb"), export_format="GLB",
                          use_selection=True, export_animations=False, export_extras=True)
game_assets.mkdir(parents=True, exist_ok=True)
for source, name in (
        (out / "Q3-body.glb", "body.glb"),
        (out / "Q3-hood-paint.glb", "hood-paint.glb"),
        (out / "Q3-hood-carbon.glb", "hood-carbon.glb"),
        (out / "Q3-wheel-17.glb", "wheel-17.glb"),
        (studies / "wheel-s-line-19" / "wheel-s-line-19.glb", "wheel-19.glb")):
    shutil.copyfile(source, game_assets / name)
print(f"Exported {len(root.children_recursive)} body objects and {brake_index} brake light nodes", flush=True)

if "--preview" in sys.argv[sys.argv.index("--") + 2:]:
    scene.cycles.samples = 20
    scene.render.resolution_percentage = 80
    scene.view_settings.exposure = -.20
    for label, location, focal, lens in (
            ("front", (6.0, 5.0, 1.47), (0,.05,.80), 53),
            ("side", (8.2, 0, 1.01), (0,0,.82), None),
            ("rear", (5.4,-7.2,1.82), (0,-.08,.79), 58),
            ("door", (-4.5,1.7,1.65), (-.79,.16,.91), 55)):
        if label == "door":
            bpy.data.objects["DoorFront_L"].rotation_euler.z = math.radians(-32.0)
        scene.camera.location = location
        scene.camera.rotation_euler = (Vector(focal) - scene.camera.location).to_track_quat("-Z", "Y").to_euler()
        scene.camera.data.type = "PERSP" if lens else "ORTHO"
        if lens:
            scene.camera.data.lens = lens
        else:
            scene.camera.data.ortho_scale = 5.55
        scene.render.filepath = str(out / f"{label}-preview.png")
        bpy.ops.render.render(write_still=True)

if "--panel-preview" in sys.argv[sys.argv.index("--") + 2:]:
    bpy.data.objects["DoorFront_L"].rotation_euler.z = 0.0
    for name, shift in {
        "Hood": (0,.16,.51), "RoofPanel": (0,-.08,.64),
        "Fender_L": (-.46,.06,.10), "Fender_R": (.46,.06,.10),
        "DoorFront_L": (-.63,.02,.10), "DoorFront_R": (.63,.02,.10),
        "DoorRear_L": (-.63,-.09,.12), "DoorRear_R": (.63,-.09,.12),
        "Quarter_L": (-.43,-.10,.11), "Quarter_R": (.43,-.10,.11),
        "FrontBumperAssembly": (0,.57,.07), "RearBumperAssembly": (0,-.64,.07),
        "Tailgate": (0,-.48,.46),
    }.items():
        bpy.data.objects[name].location += Vector(shift)
    scene.camera.data.type = "PERSP"
    scene.camera.data.lens = 50
    scene.camera.location = (7.5, 6.7, 4.65)
    scene.camera.rotation_euler = (Vector((0,.03,1.05))-scene.camera.location).to_track_quat("-Z","Y").to_euler()
    scene.render.resolution_percentage = 90
    scene.cycles.samples = 20
    scene.render.filepath = str(out / "panels-preview.png")
    bpy.ops.render.render(write_still=True)
