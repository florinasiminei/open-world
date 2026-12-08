"""Fit the independent Q3 studies on an axle and hinge reference fixture."""

import json
import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree


build = Path(sys.argv[sys.argv.index("--") + 1]).resolve()
out = build / "Q3-Fit-Test"
out.mkdir(parents=True, exist_ok=True)
source_dir = Path(__file__).resolve().parent / "source"
studies = source_dir / "Q3-Component-Studies"
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.unit_settings.system = "METRIC"


def load(label, source, offset, yaw=0, exclude=()):
    with bpy.data.libraries.load(str(source)) as (available, loaded):
        loaded.objects = [name for name in available.objects
                          if not name.startswith(("Softbox", "Camera", "Study camera", *exclude))]
    fixture = bpy.data.objects.new(label, None)
    scene.collection.objects.link(fixture)
    fixture.location = offset
    fixture.rotation_euler.z = yaw
    fixture.empty_display_size = .08
    items = {}
    pivot = None
    for obj in loaded.objects:
        scene.collection.objects.link(obj)
        name = obj.name.split(".")[0]
        obj.name = f"{label} / {obj.name}"
        if obj.parent is None:
            obj.parent = fixture
        if obj.type == "EMPTY":
            pivot = obj
        elif obj.type == "MESH":
            items[name] = obj
    if pivot is None:
        raise RuntimeError(f"No editable pivot in {source}")
    return fixture, pivot, items


def study(label, source, offset, yaw=0, exclude=()):
    return load(label, studies/source/f"{source}.blend",offset,yaw,exclude)


doors = {}
wheels = {}
quarter = {}
lamps = {}
scale = 384/2.680
for side, sign in [("left",1),("right",-1)]:
    for area, reference in [("front",470),("rear",614)]:
        folder = f"door-{area}-{side}"
        directory = studies/folder if folder != "door-front-left" else source_dir/"Q3-Front-Door-Study"
        doors[area,side] = load(folder,directory/f"Q3-F3-{area}-door-study.blend",
                                (sign*.830,(444-reference)/scale,37/scale))
    for axle, station, track in [("front",1.339,1.584),("rear",-1.339,1.576)]:
        wheels[axle,side] = study(f"wheel-{axle}-{side}","wheel-s-line-19",
                                  (sign*track*.5,station,.3588),0 if sign>0 else math.pi)
    quarter[side] = study(f"quarter-glass-{side}",f"quarter-glass-{side}",
                          (sign*.744,-.993,1.145))
    lamps[side] = study(f"quarter-lamp-{side}",f"rear-stop-{side}",
                        (0,-2.096,0),math.pi,exclude=("Liftgate ",))

tail = study("liftgate","liftgate",(0,-1.613,0),math.pi)
bumper = study("rear-bumper","rear-bumper",(0,-2.055,0),math.pi)
study("windshield","windshield",(0,.642,0))
bpy.context.view_layer.update()


def triangles(obj):
    evaluated = obj.evaluated_get(bpy.context.evaluated_depsgraph_get())
    mesh = evaluated.to_mesh()
    try:
        mesh.calc_loop_triangles()
        return BVHTree.FromPolygons(
            [evaluated.matrix_world @ v.co for v in mesh.vertices],
            [tuple(t.vertices) for t in mesh.loop_triangles],all_triangles=True)
    finally:
        evaluated.to_mesh_clear()


def matching(items, prefix):
    return [obj for name,obj in items.items() if name.startswith(prefix)]


# Restrict the check to parts that can hit one another at the visible fit lines.
# Triangle overlap is a contact flag. It does not measure seam width or show how
# much material would need to move to clear an overlap.
door_visible = {key: [
    obj for name,obj in value[2].items()
    if name.startswith(("Curved outer", "Formed steel", "Leading door", "Trailing door"))
] for key,value in doors.items()}
checks = []
for side in ("left","right"):
    checks.extend([
        (f"{side}: front door / rear door",door_visible["front",side],door_visible["rear",side]),
        (f"{side}: rear door / quarter glass",door_visible["rear",side],
         matching(quarter[side][2],"Curved safety glass")),
        (f"{side}: rear door / rear tire",door_visible["rear",side],
         matching(wheels["rear",side][2],"235/50")),
        (f"{side}: hatch / fixed stop",matching(tail[2],"Outer stamped"),
         matching(lamps[side][2],"Quarter Lens housing")),
    ])
checks.append(("hatch / bumper",matching(tail[2],"Outer stamped"),
               matching(bumper[2],"Painted molded")))
assert all(a and b for _,a,b in checks), "A fit check has no geometry"


def overlaps_for_pose():
    bpy.context.view_layer.update()
    objects = {obj for _,a,b in checks for obj in [*a,*b]}
    models = {obj:triangles(obj) for obj in objects}
    pairs = {}
    for label,a,b in checks:
        intersections = [[x.name,y.name] for x in a for y in b if models[x].overlap(models[y])]
        if intersections:
            pairs[label] = intersections
    return pairs


centers = {key:value[1].matrix_world.translation.copy() for key,value in wheels.items()}
wheelbase = centers["front","left"].y-centers["rear","left"].y
front_track = centers["front","left"].x-centers["front","right"].x
rear_track = centers["rear","left"].x-centers["rear","right"].x
assert all(abs(a-b)<.00001 for a,b in zip(
    (wheelbase,front_track,rear_track),(2.678,1.584,1.576)))

contacts = {"closed":overlaps_for_pose()}
for (area,side), (_,pivot,_) in doors.items():
    for angle in [15,30,45]:
        pivot.rotation_euler.z = math.radians(angle*(1 if side=="left" else -1))
        contacts[f"{area}-{side}-{angle}deg"] = overlaps_for_pose()
    pivot.rotation_euler.z = 0
for angle in [15,30,50]:
    tail[1].rotation_euler.x = math.radians(angle)
    contacts[f"liftgate-{angle}deg"] = overlaps_for_pose()
tail[1].rotation_euler.x = 0
bpy.context.view_layer.update()

(out/"fit-results.json").write_text(json.dumps({
    "coordinate_system": "X left, Y forward, Z up",
    "wheelbase_m": round(wheelbase,3), "front_track_m": round(front_track,3),
    "rear_track_m": round(rear_track,3),
    "checked_mesh_pairs": [name for name,_,_ in checks],
    "contacts_by_pose": {pose:list(pairs) for pose,pairs in contacts.items()},
    "intersecting_meshes_in_closed_pose": contacts["closed"],
    "scope": "Reference fixture, no production body, nine limited mesh-pair checks",
},indent=2)+"\n",encoding="utf-8")

world = bpy.data.worlds.new("Fit inspection studio")
world.use_nodes = True
world.node_tree.nodes.get("Background").inputs[0].default_value = (.31,.35,.42,1)
world.node_tree.nodes.get("Background").inputs[1].default_value = .45
scene.world = world
for index,(xyz,energy) in enumerate([((3.5,-4,5),1900),((-3,-3,3),1250),((1,5,4),1550)]):
    light = bpy.data.lights.new(f"Fit light {index+1}","AREA")
    light.energy,light.shape,light.size = energy,"DISK",4
    obj = bpy.data.objects.new(light.name,light)
    scene.collection.objects.link(obj)
    obj.location = xyz
    obj.rotation_euler = (-obj.location).to_track_quat("-Z","Y").to_euler()
camera = bpy.data.objects.new("Inspection camera",bpy.data.cameras.new("Inspection camera"))
scene.collection.objects.link(camera)
scene.camera = camera
camera.location = (6.2,-7.2,3.8)
camera.rotation_euler = (Vector((0,-.17,.77))-camera.location).to_track_quat("-Z","Y").to_euler()
camera.data.lens = 53
scene.render.engine = "CYCLES"
scene.cycles.samples = 18
scene.cycles.use_denoising = True
scene.render.resolution_x = 1120
scene.render.resolution_y = 760
scene.render.resolution_percentage = 100
scene.frame_start, scene.frame_end = 1, 60
for frame, door_angle, hatch_angle in [(1,0,0),(30,38,50),(45,38,50),(60,0,0)]:
    for (_,side),(_,pivot,_) in doors.items():
        pivot.rotation_euler.z = math.radians(door_angle if side=="left" else -door_angle)
        pivot.keyframe_insert(data_path="rotation_euler",index=2,frame=frame)
    tail[1].rotation_euler.x = math.radians(hatch_angle)
    tail[1].keyframe_insert(data_path="rotation_euler",index=0,frame=frame)
scene.timeline_markers.new("Closed",frame=1)
scene.timeline_markers.new("Open",frame=30)
scene.frame_set(1)
bpy.context.preferences.filepaths.save_version = 0
bpy.ops.wm.save_as_mainfile(filepath=str(out/"Q3-fit-test.blend"))
for frame, label in [(1,"closed"),(30,"open")]:
    scene.frame_set(frame)
    scene.render.filepath = str(out/f"{label}.png")
    bpy.ops.render.render(write_still=True)
print(f"Verified axle placement and captured {len(contacts)} fit poses",flush=True)
