"""Standalone door study based on the Q3 F3 side elevation."""

import json
import math
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector


args = sys.argv[sys.argv.index("--") + 1:]
OUT = Path(args[0]).resolve()
REAR = "--rear" in args[1:]
RIGHT = "--right" in args[1:]
SIDE = -1 if RIGHT else 1
AREA = "rear" if REAR else "front"
ASSET_NAME = f"Q3-F3-{AREA}-door-study"
OUT.mkdir(parents=True, exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.unit_settings.system = "METRIC"
asset = bpy.data.collections.new(f"{AREA.title()} {'right' if RIGHT else 'left'} door")
studio = bpy.data.collections.new("Studio")
scene.collection.children.link(asset)
scene.collection.children.link(studio)


def material(name, color, roughness, metallic=0, alpha=1):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    shader = mat.node_tree.nodes.get("Principled BSDF")
    shader.inputs["Base Color"].default_value = (*color, 1)
    shader.inputs["Roughness"].default_value = roughness
    shader.inputs["Metallic"].default_value = metallic
    shader.inputs["Alpha"].default_value = alpha
    return mat


paint = material("Mythos blue metallic", (.023,.112,.235), .29, .45)
seal = material("EPDM seals", (.009,.011,.014), .48)
card = material("Door card grain", (.041,.045,.052), .61)
fabric = material("Black textile", (.023,.025,.030), .84)
metal = material("Satin metal", (.45,.48,.51), .28, .76)
glass = material("Side glazing", (.075,.115,.145), .13, alpha=.19)
glass.node_tree.nodes.get("Principled BSDF").inputs["Specular IOR Level"].default_value = .12

hinge = bpy.data.objects.new(f"{AREA.title()}Door_hinge_axis", None)
asset.objects.link(hinge)
hinge.location = (SIDE*-.060,.975 if REAR else 1.012,.380)
hinge.empty_display_size = .08


def surface(name, vertices, faces, mat, thickness=0, bevel=0):
    data = bpy.data.meshes.new(name)
    if RIGHT:
        vertices = [(-x,y,z) for x,y,z in vertices]
        faces = [tuple(reversed(face)) for face in faces]
    data.from_pydata(vertices, [], faces)
    data.update()
    obj = bpy.data.objects.new(name, data)
    asset.objects.link(obj)
    obj.data.materials.append(mat)
    for poly in data.polygons:
        poly.use_smooth = True
    obj.parent = hinge
    obj.matrix_parent_inverse = Matrix.Translation(-hinge.location)
    if thickness:
        solid = obj.modifiers.new("Wall thickness", "SOLIDIFY")
        solid.thickness = thickness
        solid.offset = 0
    if bevel:
        edge = obj.modifiers.new("Edge radii", "BEVEL")
        edge.width = bevel
        edge.segments = 3
    return obj


def strip(name, rings, mat, closed=False, thickness=0, bevel=0):
    count = len(rings[0])
    faces = []
    for row in range(len(rings)-1):
        for i in range(count if closed else count-1):
            a, b = row*count+i, row*count+(i+1)%count
            faces.append((a,b,b+count,a+count))
    return surface(name,[p for row in rings for p in row],faces,mat,thickness,bevel)


def box(name, x, y, z, width, length, height, mat, radius):
    vertices = [(x+sx*width/2,y+sy*length/2,z+sz*height/2)
                for sz in [-1,1] for sy in [-1,1] for sx in [-1,1]]
    faces = [(2,3,1,0),(4,5,7,6),(0,1,5,4),(1,3,7,5),(3,2,6,7),(2,0,4,6)]
    return surface(name,vertices,faces,mat,bevel=radius)


def lathe_vertical(name, x, y, bottom, radius, height, mat):
    count = 24
    points = [(x+radius*math.cos(i*math.tau/count),y+radius*math.sin(i*math.tau/count),z)
              for z in [bottom,bottom+height] for i in range(count)]
    faces = [(i,(i+1)%count,(i+1)%count+count,i+count) for i in range(count)]
    faces += [tuple(reversed(range(count))),tuple(range(count,2*count))]
    return surface(name,points,faces,mat,bevel=.002)


# Landmarks transcribed from Audi's side drawing. The wheelbase scale is
# 384 drawing pixels per 2.680 m. Height is relative to the door sill.
SCALE = 384 / 2.680


def yz(px, py):
    return (((614 if REAR else 470)-px)/SCALE, (669-py)/SCALE)


def crown(y, z):
    u = min(1,max(0,y/1.065))
    v = min(1,max(0,z/.84))
    return .053*math.sin(math.pi*u) + .022*math.sin(math.pi*v) + .018*v


# Back edge, front edge, elevation and outer stamping relief at each station.
stations = [(471,322,669,-.032),(471,322,665,-.027),(470,322,655,-.017),
            (470,322,646,.002),(470,322,642,.009),(470,322,634,-.004),
            (469,322,614,-.010),(469,322,588,-.005),(470,322,566,.004),
            (470,324,556,.016),(471,325,551,.017),(472,326,548,.008)]
if REAR:
    # The lower trailing edge follows the wheel opening.
    stations = [(570,471,669,-.032),(570,471,665,-.027),(568,470,655,-.017),
                (571,470,646,.002),(572,470,642,.009),(575,470,634,-.004),
                (585,470,614,-.010),(602,470,588,-.005),(614,470,566,.004),
                (617,471,556,.016),(613,472,551,.017),(610,474,548,.008)]
outside, structure = [], []
for back, front, elevation, relief in stations:
    rear, z = yz(back,elevation)
    leading, _ = yz(front,elevation)
    profile, backing = [], []
    for i in range(25):
        t = i/24
        y = rear+(leading-rear)*t
        rolled = .009*(abs(2*t-1)**10)
        x = crown(y,z)+relief-rolled
        profile.append((x,y,z))
        backing.append((x-.103-.018*math.sin(math.pi*t),y,z))
    outside.append(profile)
    structure.append(backing)

skin = strip("Curved outer stamped skin", outside, paint, thickness=.0012)
strip("Pressed inner door structure", structure, paint, thickness=.0015)
for i, label in [(0,"Trailing door shut face"),(-1,"Leading door shut face")]:
    strip(label,[[row[i] for row in outside],[row[i] for row in structure]],paint,thickness=.0015)
strip("Bottom folded hem", [outside[0],structure[0]], paint, thickness=.0015)
# Separate lips leave the waist open so the glass can pass inside the cavity.
for rows, label, direction in [(outside,"Outer belt seal",-1),(structure,"Inner belt seal",1)]:
    edge = rows[-1]
    strip(label,[edge,[(x+direction*.019,y,z+.004) for x,y,z in edge]],
          seal,thickness=.006)


# The ring follows the slanted B-pillar edge and the raked A-pillar edge.
# The two rings surrounding the pane are the rebate and inner return.
outer_frame = [(333,548),(348,531),(369,518),(399,505),(430,496),
               (488,491),(484,511),(480,532),(474,552),(411,554)]
window = [(345,548),(355,536),(372,524),(401,511),(431,503),
          (476,498),(474,515),(470,533),(466,546),(410,549)]
if REAR:
    outer_frame = [(474,548),(477,531),(481,513),(485,498),(487,491),
                   (557,492),(575,497),(587,514),(604,542),(610,548)]
    window = [(486,542),(489,531),(492,515),(495,503),(499,498),
              (551,499),(568,503),(577,516),(586,535),(578,541)]


def glass_x(y,z):
    height = max(0,(z-.835)/.42)
    return .025-.157*height + .028*math.sin(math.pi*max(0,min(1,y)))


def rounded(points):
    result = []
    for i,current in enumerate(points):
        a = Vector(current)
        for p in (points[i-1],points[(i+1)%len(points)]):
            delta = Vector(p)-a
            point = a+delta*min(.24,2.1/delta.length)
            result.append(yz(*point))
    return result


opening = rounded(window)
perimeter = rounded(outer_frame)
rim = [(glass_x(y,z)+.011,y,z) for y,z in perimeter]
rebate = [(glass_x(y,z)+.009,y,z) for y,z in opening]
inner_return = [(x-.026,y,z) for x,y,z in rim]
inner_rebate = [(x-.030,y,z) for x,y,z in rebate]
frame = strip("Formed steel window frame", [rim,rebate,inner_rebate,inner_return,rim],
              paint,closed=True,bevel=.002)
frame.data.materials.append(seal)
for poly in frame.data.polygons:
    if poly.index % len(rim) in (range(0,9) if REAR else range(10,18)):
        poly.material_index = 1
strip("Window run channel", [rebate,[(x-.009,y,z) for x,y,z in rebate],
                             [(x-.014,y,z) for x,y,z in rebate]],
      seal,closed=True,thickness=.004)

pane_perimeter = [(-.016+glass_x(y,z),y,z) for y,z in opening]
cy,cz = [sum(column)/len(opening) for column in zip(*opening)]
center = (glass_x(cy,cz)-.011,cy,cz)
glass_mesh = surface("Curved sliding side glass", pane_perimeter+[center],
                     [(i,(i+1)%len(opening),len(opening)) for i in range(len(opening))],
                     glass, thickness=.004, bevel=.0006)
glass_mesh["design_thickness_mm"] = 4


# Trim is further inboard than the pressed steel. The armrest and pocket
# have their own solids and remain independently editable.
trim_rings = []
for z, rear, front, offset in [(.09,.065,.947,.014),(.14,.031,.972,.031),
                               (.33,.025,.976,.050),(.49,.024,.978,.051),
                               (.63,.029,.971,.037),(.805,.029,.983,.021)]:
    if REAR:
        for low, high in zip(structure,structure[1:]):
            _, low_y, low_z = low[0]
            _, high_y, high_z = high[0]
            if low_z <= z <= high_z:
                rear = max(rear,low_y+(high_y-low_y)*(z-low_z)/(high_z-low_z)+.033)
                break
    trim_rings.append([(crown(rear+(front-rear)*i/14,z)-.114-offset,
                        rear+(front-rear)*i/14,z) for i in range(15)])
strip("Interior molded door card",trim_rings,card,thickness=.022,bevel=.012)
strip("Door card textile insert",[
    [(-.175,.105,.46),(-.137,.50,.475),(-.175,.895,.535)],
    [(-.151,.112,.661),(-.125,.50,.665),(-.156,.888,.676)]
],fabric,thickness=.008,bevel=.004)
box("Armrest",-.181,.502,.522,.117,.636,.061,card,.023)
box("Interior release bezel",-.153,.743,.709,.043,.138,.049,seal,.013)
box("Interior release lever",-.179,.745,.713,.023,.105,.018,metal,.008)
box("Map pocket lower lip",-.179,.594 if REAR else .484,.205,.059,.465 if REAR else .687,.097,card,.020)
box("Outer pull grip",.076,.143 if REAR else .164,.748,.035,.157,.028,paint,.011)
box("Latch insert",-.046,.165 if REAR else .007,.639,.059,.021,.058,seal,.006)
for z in [.243,.642]:
    box("Hinge leaf",-.052,hinge.location.y+.016,z+.021,.072,.062,.025,paint,.006)
    lathe_vertical("Hinge barrel", -.060, hinge.location.y,z,.012,.042,metal)


bpy.context.view_layer.update()
depsgraph = bpy.context.evaluated_depsgraph_get()


def extents(objects):
    points = []
    for source in objects:
        obj = source.evaluated_get(depsgraph)
        data = obj.to_mesh()
        try:
            points.extend(obj.matrix_world @ v.co for v in data.vertices)
        finally:
            obj.to_mesh_clear()
    return [round(max(v[i] for v in points)-min(v[i] for v in points),5) for i in range(3)]


body = [obj for obj in asset.objects if obj.type == "MESH"]
door_bounds = extents(body)
glass_bounds = extents([glass_mesh])
assert .24 < door_bounds[0] < .45 and 1.0 < door_bounds[1] < 1.24
assert .56 < glass_bounds[1] < 1 and .25 < glass_bounds[2] < .48
sample = max((v.co.copy() for v in glass_mesh.data.vertices),
             key=lambda p: ((glass_mesh.matrix_world @ p).xy-hinge.location.xy).length_squared)
glass_origin = glass_mesh.matrix_world @ sample
hinge.rotation_euler.z = math.radians(35)
bpy.context.view_layer.update()
glass_travel = ((glass_mesh.matrix_world @ sample)-glass_origin).length
assert glass_travel > .3
hinge.rotation_euler.z = 0
bpy.context.view_layer.update()
(OUT/"door-study.json").write_text(json.dumps({
    "axes": "depth X, longitudinal Y, height Z",
    "door": f"{AREA}-{'right' if RIGHT else 'left'}",
    "assembly_extents_m": door_bounds,
    "pane_extents_m": glass_bounds,
    "glass_nominal_thickness_m": .004,
    "outer_skin_nominal_thickness_m": .0012,
    "mesh_objects": len(body),
    "hinge_test_degrees": 35,
    "pane_test_point_travel_m": round(glass_travel,5),
},indent=2)+"\n",encoding="utf-8")

for obj in asset.objects:
    obj.select_set(True)
bpy.context.view_layer.objects.active = hinge
bpy.ops.export_scene.gltf(filepath=str(OUT/f"{ASSET_NAME}.glb"),
                          export_format="GLB", use_selection=True)

world = bpy.data.worlds.new("Studio ambience")
scene.world = world
world.use_nodes = True
world.node_tree.nodes.get("Background").inputs[0].default_value = (.24,.28,.34,1)
world.node_tree.nodes.get("Background").inputs[1].default_value = .44
for index, (pos, power, size) in enumerate([
    ((2.5,-1.8,3.8),460,3.0),((-3,-.6,2.9),550,2.8),((.3,3.5,2.6),300,2.4)
]):
    light = bpy.data.lights.new(f"Softbox {index+1}","AREA")
    light.energy,light.shape,light.size = power,"DISK",size
    obj = bpy.data.objects.new(light.name,light)
    studio.objects.link(obj)
    obj.location = pos
    obj.rotation_euler = (Vector((0,.49,.59))-obj.location).to_track_quat("-Z","Y").to_euler()
camera = bpy.data.objects.new("Study camera",bpy.data.cameras.new("Study camera"))
studio.objects.link(camera)
scene.camera = camera
scene.render.engine = "CYCLES"
scene.cycles.samples = 20
scene.cycles.use_denoising = True
scene.render.resolution_x = 1120
scene.render.resolution_y = 840
scene.render.resolution_percentage = 100
scene.render.image_settings.file_format = "PNG"
scene.view_settings.view_transform = "AgX"
bpy.context.preferences.filepaths.save_version = 0
for name, pos in [("exterior",(2.75,-.51,1.33)),("interior",(-2.51,-.82,1.37)),
                  ("edge",(1.39,-1.93,1.32))]:
    camera.location = (SIDE*pos[0],pos[1],pos[2])
    camera.data.lens = 47 if name != "edge" else 43
    camera.rotation_euler = (Vector((-.04,.51,.64))-camera.location).to_track_quat("-Z","Y").to_euler()
    if name == "exterior":
        bpy.ops.wm.save_as_mainfile(filepath=str(OUT/f"{ASSET_NAME}.blend"))
    scene.render.filepath = str(OUT/f"door-{name}.png")
    bpy.ops.render.render(write_still=True)
