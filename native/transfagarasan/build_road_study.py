"""Editable Bâlea road section, composed from the existing georeferenced meshes."""

import csv
import json
import math
import random
import sys
from pathlib import Path

import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree


args = sys.argv[sys.argv.index("--") + 1:]
source, out = (Path(arg).resolve() for arg in args[:2])
out.mkdir(parents=True, exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.unit_settings.system = "METRIC"
samples = list(csv.DictReader((source/"dn7c.csv").open()))
first, last, camera_sample = 1460, 1640, 1485


def read_obj(path):
    vertices, faces = [], []
    with path.open() as stream:
        for line in stream:
            if line.startswith("v "):
                x,y,z = map(float,line.split()[1:])
                vertices.append(Vector((x,-z,y)))
            elif line.startswith("f "):
                faces.append(tuple(int(field.split("/")[0])-1 for field in line.split()[1:]))
    return vertices, faces


road_src, _ = read_obj(source/"road.obj")
assert len(road_src) == 9*len(samples)
origin = road_src[9*camera_sample+4].copy()
stations = [float(row["station_m"]) for row in samples]


def road_point(station, lateral):
    # Width and crown interpolate the indexed road ribbon produced by the importer.
    i = min(len(samples)-2,int(station/2))
    t = (station-stations[i])/(stations[i+1]-stations[i])
    col = (lateral+3.5)/.875
    j = min(7,max(0,math.floor(col)))
    k = col-j
    a = road_src[i*9+j].lerp(road_src[i*9+j+1],k)
    b = road_src[(i+1)*9+j].lerp(road_src[(i+1)*9+j+1],k)
    return a.lerp(b,t)-origin


def group(name):
    collection = bpy.data.collections.new(name)
    scene.collection.children.link(collection)
    return collection


def mesh(name, points, faces, mat, collection, uv=None, smooth=False):
    data = bpy.data.meshes.new(name)
    data.from_pydata(points,[],faces)
    data.update()
    obj = bpy.data.objects.new(name,data)
    collection.objects.link(obj)
    data.materials.append(mat)
    if uv:
        layer = data.uv_layers.new(name="Metres")
        for i,loop in enumerate(data.loops):
            layer.data[i].uv = uv[loop.vertex_index]
    for face in data.polygons:
        face.use_smooth = smooth
    return obj


def strip(name, rings, mat, collection, uv=None, smooth=False):
    width = len(rings[0])
    points = [p for row in rings for p in row]
    faces = [(a,a+1,a+width+1,a+width) for i in range(len(rings)-1)
             for a in range(i*width,(i+1)*width-1)]
    a,b,_,d = map(points.__getitem__,faces[0])
    if (b-a).cross(d-a).z < 0:
        faces = [tuple(reversed(f)) for f in faces]
    return mesh(name,points,faces,mat,collection,uv,smooth)


def basic(name, color, roughness, metallic=0):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    p = mat.node_tree.nodes.get("Principled BSDF")
    p.inputs["Base Color"].default_value = (*color,1)
    p.inputs["Roughness"].default_value = roughness
    p.inputs["Metallic"].default_value = metallic
    return mat,p


def asphalt(manifest_name):
    folder = Path(__file__).parent/"materials"
    spec = json.loads((folder/manifest_name).read_text())
    mat,p = basic(spec["id"],(.10,.10,.10),.75)
    nodes,links = mat.node_tree.nodes,mat.node_tree.links
    texture = nodes.new("ShaderNodeTexCoord")
    maps = {}
    for key,name in spec["maps"].items():
        image = bpy.data.images.load(str(folder/name))
        if key != "albedo_srgb":
            image.colorspace_settings.name = "Non-Color"
        image.pack()
        tex = nodes.new("ShaderNodeTexImage")
        tex.image = image
        links.new(texture.outputs["UV"],tex.inputs["Vector"])
        maps[key] = tex.outputs["Color"]
    wet = nodes.new("ShaderNodeValue")
    wet.name = "Wetness"
    tone = nodes.new("ShaderNodeMixRGB")
    tone.blend_type = "MULTIPLY"
    tone.inputs[2].default_value = (.31,.34,.37,1)
    links.new(wet.outputs[0],tone.inputs[0])
    links.new(maps["albedo_srgb"],tone.inputs[1])
    links.new(tone.outputs[0],p.inputs["Base Color"])
    rough = nodes.new("ShaderNodeMixRGB")
    rough.inputs[2].default_value = (.27,.27,.27,1)
    links.new(wet.outputs[0],rough.inputs[0])
    links.new(maps["roughness_linear"],rough.inputs[1])
    links.new(rough.outputs[0],p.inputs["Roughness"])
    links.new(wet.outputs[0],p.inputs["Coat Weight"])
    p.inputs["Coat Roughness"].default_value = .25
    normal = nodes.new("ShaderNodeNormalMap")
    normal.inputs["Strength"].default_value = .48
    links.new(maps["normal_gl_linear"],normal.inputs["Color"])
    bump = nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = .29
    bump.inputs["Distance"].default_value = spec["visual_relief_metres"]
    links.new(normal.outputs[0],bump.inputs["Normal"])
    links.new(maps["height_linear"],bump.inputs["Height"])
    links.new(bump.outputs[0],p.inputs["Normal"])
    return mat,spec["tile_metres"],wet


def terrain_material():
    mat,p = basic("Alpine turf and exposed schist",(.12,.15,.07),.88)
    n,l = mat.node_tree.nodes,mat.node_tree.links
    tex=n.new("ShaderNodeTexCoord")
    colors=n.new("ShaderNodeTexNoise")
    colors.inputs["Scale"].default_value=.31
    l.new(tex.outputs["Object"],colors.inputs["Vector"])
    ramp=n.new("ShaderNodeValToRGB")
    for at,c in [(0.23,(.047,.063,.019,1)),(.48,(.15,.18,.064,1)),(.64,(.248,.242,.165,1)),(.82,(.36,.349,.32,1))]:
        r=ramp.color_ramp
        element=r.elements[0] if at==.23 else r.elements[1] if at==.82 else r.elements.new(at)
        element.position=at
        element.color=c
    l.new(colors.outputs["Fac"],ramp.inputs[0])
    l.new(ramp.outputs[0],p.inputs["Base Color"])
    grain=n.new("ShaderNodeTexNoise")
    grain.inputs["Scale"].default_value=7
    l.new(tex.outputs["Object"],grain.inputs["Vector"])
    bump=n.new("ShaderNodeBump")
    bump.inputs["Distance"].default_value=.16
    bump.inputs["Strength"].default_value=.52
    l.new(grain.outputs["Fac"],bump.inputs["Height"])
    l.new(bump.outputs[0],p.inputs["Normal"])
    return mat


rock = terrain_material()
terrain_v,terrain_f = read_obj(source/"terrain.obj")
terrain_v = [p-origin for p in terrain_v]
# Cut and grade the coarse DEM around the local road corridor. Keep the
# original elevations outside the transition belt.
cell = 20.0
nearby = {}
for index in range(first,last+1):
    p = road_src[9*index+4]-origin
    nearby.setdefault((math.floor(p.x/cell),math.floor(p.y/cell)),[]).append(p)
for vertex in terrain_v:
    ix,iy = math.floor(vertex.x/cell),math.floor(vertex.y/cell)
    best, height = 22.0**2, vertex.z
    for dx in range(-2,3):
        for dy in range(-2,3):
            for centerline in nearby.get((ix+dx,iy+dy),()):
                distance = (vertex.x-centerline.x)**2+(vertex.y-centerline.y)**2
                if distance < best:
                    best,height = distance,centerline.z
    blend = max(0.0,min(1.0,(22-math.sqrt(best))/14))
    vertex.z = (1-blend)*vertex.z+blend*(height-.52)
terrain = mesh("Copernicus terrain",terrain_v,terrain_f,rock,group("Terrain"),smooth=True)
ground = BVHTree.FromPolygons(terrain_v,terrain_f,all_triangles=True)

road_layer = group("Asphalt surface")
paint_layer = group("Road markings")
edge_layer = group("Shoulders and drainage")
barrier_layer = group("Guardrail modules")
water_layer = group("Water state")
damage_layer = group("Exposed aggregate and cracks")
main,tile,wet_main = asphalt("Asphalt033.json")
material_folder = Path(__file__).parent/"materials"
worn = json.loads((material_folder/"WornAsphalt.json").read_text())
paint,_ = basic("Weathered road paint",(.51,.49,.40),.61)
concrete,_ = basic("Concrete drainage",(.22,.22,.20),.77)
zinc,_ = basic("Galvanized steel",(.44,.45,.44),.32,.81)
reflector,p = basic("White delineator",(.78,.76,.62),.42)
p.inputs["Emission Color"].default_value = (.32,.27,.17,1)
p.inputs["Emission Strength"].default_value = .28
water,p = basic("Sediment in standing water",(.27,.247,.218),.19)
p.inputs["IOR"].default_value = 1.333
p.inputs["Transmission Weight"].default_value = .24
water_nodes,water_links = water.node_tree.nodes,water.node_tree.links
water_noise = water_nodes.new("ShaderNodeTexNoise")
water_noise.inputs["Scale"].default_value = 51
water_bump = water_nodes.new("ShaderNodeBump")
water_bump.inputs["Strength"].default_value = .11
water_bump.inputs["Distance"].default_value = .0017
water_links.new(water_noise.outputs["Fac"],water_bump.inputs["Height"])
water_links.new(water_bump.outputs[0],p.inputs["Normal"])
sediment = water_nodes.new("ShaderNodeValToRGB")
sediment.color_ramp.elements[0].position = .30
sediment.color_ramp.elements[0].color = (.235,.220,.199,1)
sediment.color_ramp.elements[1].position = .76
sediment.color_ramp.elements[1].color = (.42,.391,.334,1)
sediment.color_ramp.elements.new(.67).color = (.279,.257,.231,1)
water_links.new(water_noise.outputs["Fac"],sediment.inputs[0])
water_links.new(sediment.outputs["Color"],p.inputs["Base Color"])

start,end = stations[first],stations[last]
damage_s = stations[camera_sample]+6
damage_u, depth = 1.38,.092
long_radius, cross_radius = .79,.51


def rim_radius(angle):
    a = angle-.52
    notch = math.exp(-((math.atan2(math.sin(a),math.cos(a)))/.44)**2)
    return (1 + .13*math.cos(3*angle+.4) + .064*math.sin(5*angle-1)
            + .024*math.sin(19*angle+.6) + .013*math.sin(37*angle)-.48*notch)


def damage_coordinate(s,u):
    x,y = (s-damage_s)/long_radius,(u-damage_u)/cross_radius
    angle = math.atan2(y,x)
    return math.hypot(x,y)/rim_radius(angle),angle


def smooth(a,b,value):
    t=max(0.0,min(1.0,(value-a)/(b-a)))
    return t*t*(3-2*t)


def surface(s,u):
    point = road_point(s,u)
    radius,angle = damage_coordinate(s,u)
    fracture = smooth(.35,.82,radius)*(1-smooth(.94,1.08,radius))
    point.z -= depth*(1-smooth(.60,1.045,radius))
    point.z += fracture*(.008*math.sin(23*angle+11*radius)+.004*math.sin(39*angle-6*radius))
    return point


def stations_between(a,b,step):
    count = max(1,math.ceil((b-a)/step))
    return [a+(b-a)*i/count for i in range(count+1)]


# Match each row to the next by lateral coordinate. The extra vertices for a
# defect exist only in the repaired patch, with stitched transitions.
coarse_lane = [round(-3.5+i*.875,5) for i in range(9)]
fine_lane = sorted(set(coarse_lane) | {round(damage_u+i*.027,6) for i in range(-27,28)})
rings_s = (stations_between(start,damage_s-1.6,.78)[:-1]+
           [damage_s+i*.028 for i in range(-57,58)]+
           stations_between(damage_s+1.6,end,.78)[1:])
rings_s = sorted(set(rings_s+[damage_s]))
road_rows,coordinates,road_faces = [],[],[]
for s in rings_s:
    lane = fine_lane if abs(s-damage_s)<1.6 else coarse_lane
    road_rows.append((len(coordinates),lane))
    coordinates.extend((s,u) for u in lane)
for (a,upper),(b,lower) in zip(road_rows,road_rows[1:]):
    i,j = 0,0
    while i<len(upper)-1 or j<len(lower)-1:
        u = upper[i+1] if i+1<len(upper) else math.inf
        v = lower[j+1] if j+1<len(lower) else math.inf
        if u == v:
            road_faces.append((a+i,a+i+1,b+j+1,b+j))
            i += 1
            j += 1
        elif u < v:
            road_faces.append((a+i,a+i+1,b+j))
            i += 1
        else:
            road_faces.append((a+i,b+j+1,b+j))
            j += 1
points = [surface(s,u) for s,u in coordinates]
a,b,c = road_faces[0][:3]
if (points[b]-points[a]).cross(points[c]-points[a]).z<0:
    road_faces = [tuple(reversed(f)) for f in road_faces]
road = mesh("Carriageway and cut pothole",points,road_faces,main,road_layer,
            [(u/tile,s/tile) for s,u in coordinates],smooth=True)
repair = road.data.attributes.new("Repair coverage","FLOAT","POINT")
aggregate = road.data.attributes.new("Broken asphalt","FLOAT","POINT")
weathering = road.data.attributes.new("Oxidized asphalt","FLOAT","POINT")
for index, value in enumerate(repair.data):
    s,u = coordinates[index]
    r,a = damage_coordinate(s,u)
    value.value = .31*(1-smooth(.93,1.38,r+.12*math.sin(7*a)))
    aggregate.data[index].value = .93*(1-smooth(.93,1.10,r))
    w = math.hypot((s-damage_s)/3.2,(u-damage_u)/1.9)
    weathering.data[index].value = .71*(1-smooth(.4,1.1,w))
nodes,links = main.node_tree.nodes,main.node_tree.links
color_texture = next(node for node in nodes if node.type=="TEX_IMAGE" and "Color" in node.image.name)
wet_tint = next(node for node in nodes if node.type=="MIX_RGB" and node.blend_type=="MULTIPLY")
repair_texture = nodes.new("ShaderNodeTexImage")
repair_texture.image = bpy.data.images.load(str(material_folder/worn["maps"]["albedo_srgb"]))
repair_texture.image.pack()
source_uv = next(node for node in nodes if node.type=="TEX_COORD")
repair_uv = nodes.new("ShaderNodeVectorMath")
repair_uv.operation = "SCALE"
repair_uv.inputs["Scale"].default_value = tile/worn["tile_metres"]
links.new(source_uv.outputs["UV"],repair_uv.inputs[0])
links.new(repair_uv.outputs[0],repair_texture.inputs["Vector"])
mask = nodes.new("ShaderNodeAttribute")
mask.attribute_name = repair.name
blend = nodes.new("ShaderNodeMixRGB")
links.new(mask.outputs["Fac"],blend.inputs[0])
links.new(color_texture.outputs["Color"],blend.inputs[1])
links.new(repair_texture.outputs["Color"],blend.inputs[2])
def tinted(source, attribute, shade, mode):
    mask=nodes.new("ShaderNodeAttribute")
    mask.attribute_name=attribute.name
    mix=nodes.new("ShaderNodeMixRGB")
    mix.blend_type=mode
    mix.inputs[2].default_value=shade
    links.new(source,mix.inputs[1])
    links.new(mask.outputs["Fac"],mix.inputs[0])
    return mix.outputs[0]


aged = tinted(blend.outputs[0],weathering,(.39,.38,.35,1),"MIX")
broken = tinted(aged,aggregate,(.028,.024,.021,1),"MIX")
links.new(broken,wet_tint.inputs[1])


def ribbon(name, pairs, mat, layer, step=.35, lift=.003):
    a,b,u,v = pairs
    points = [[surface(s,x)+Vector((0,0,lift)) for x in [u,v]]
              for s in stations_between(a,b,step)]
    return strip(name,points,mat,layer)


for edge in [-3.27,3.27]:
    ribbon("Continuous edge marking",(start,end,edge-.047,edge+.047),paint,paint_layer)
for a in range(int(start)+4,int(end)-4,9):
    ribbon("Dashed lane stripe",(a,a+3,-.055,.055),paint,paint_layer)


def element_box(name, s,u, z, length,width,height, material):
    y = (road_point(s+.15,u)-road_point(s-.15,u)).normalized()
    x = (road_point(s,u+.12)-road_point(s,u-.12)).normalized()
    center=road_point(s,u)+Vector((0,0,z))
    vertices=[center+i*width*x/2+j*length*y/2+Vector((0,0,k*height/2))
              for k in (-1,1) for j in (-1,1) for i in (-1,1)]
    return mesh(name,vertices,[(2,3,1,0),(4,5,7,6),(0,1,5,4),(1,3,7,5),(3,2,6,7),(2,0,4,6)],
                material,barrier_layer)


look = stations[camera_sample]
for sign in [-1,1]:
    along = stations_between(start,end,1)
    shoulder = []
    for s in along:
        inner = road_point(s,sign*3.5)
        outer = road_point(s,sign*4.65)
        outer.z -= .085
        toe = road_point(s,sign*6.8)
        hit = ground.ray_cast(toe+Vector((0,0,20)),Vector((0,0,-1)),45)[0]
        toe.z = hit.z-.04 if hit is not None else outer.z-.22
        shoulder.append([inner,outer,toe])
    strip("Graded gravel shoulder",shoulder,rock,edge_layer,smooth=True)
    ss=stations_between(look-26,min(end,look+107),.75)
    if sign == -1:
        rows = [[road_point(s,sign*u)+Vector((0,0,z)) for u,z in
                 [(3.54,.005),(3.72,-.09),(4.03,-.12),(4.22,.005)]]
                for s in ss]
        strip("Concrete run-off channel",rows,concrete,edge_layer)
    else:
        for a,b in zip(ss[::8],ss[8::8]):
            profile=[(3.92,.52),(3.91,.56),(3.95,.60),(3.99,.64),(3.95,.68),(3.92,.71)]
            rail = [[road_point(s,u)+Vector((0,0,z)) for u,z in profile]
                    for s in stations_between(a,b,.72)]
            beam=strip("Corrugated W-beam section",rail,zinc,barrier_layer,smooth=True)
            beam.modifiers.new("Galvanized beam sheet","SOLIDIFY").thickness=.004
        for s in ss[::6]:
            element_box("Barrier steel post",s,4.0,.29,.12,.12,.83,zinc)
            element_box("Road reflector",s,3.89,.705,.075,.035,.092,reflector)


# Still water cannot rise above the lowest spill point on the sloped road.
# Trace the shoreline against the same triangles that supply wheel contact.
center = surface(damage_s,damage_u)
road.data.calc_loop_triangles()
road_bvh = BVHTree.FromPolygons([v.co.copy() for v in road.data.vertices],
                               [tuple(t.vertices) for t in road.data.loop_triangles],
                               all_triangles=True)


def mesh_height(s,u):
    p = road_point(s,u)
    hit = road_bvh.ray_cast(p+Vector((0,0,.50)),Vector((0,0,-1)),1.0)[0]
    if hit is None:
        raise RuntimeError("Shoreline left the collision geometry")
    return hit.z


shore_samples = 112
directions = []
for i in range(shore_samples):
    a = math.tau*i/shore_samples
    r = rim_radius(a)
    directions.append((math.cos(a)*long_radius*r,math.sin(a)*cross_radius*r))
spill = min(max(mesh_height(damage_s+ds*r,damage_u+du*r)
                for r in (.94,1.0,1.06,1.12)) for ds,du in directions)
water_level = min(center.z+.060,spill-.008)
assert water_level > center.z+.005
pverts = [(center.x,center.y,water_level)]
for ds,du in directions:
    high = next(r for r in (.88,.94,1.0,1.06,1.12)
                if mesh_height(damage_s+ds*r,damage_u+du*r)>=water_level)
    low = 0.0
    for _ in range(16):
        middle = (low+high)*.5
        if mesh_height(damage_s+ds*middle,damage_u+du*middle)<water_level:
            low = middle
        else:
            high = middle
    point = road_point(damage_s+ds*high,damage_u+du*high)
    pverts.append((point.x,point.y,water_level))
pfaces = [(0,i+1,(i+1)%shore_samples+1) for i in range(shore_samples)]
if (Vector(pverts[1])-Vector(pverts[0])).cross(Vector(pverts[2])-Vector(pverts[0])).z<0:
    pfaces = [tuple(reversed(f)) for f in pfaces]
puddle = mesh("Water pooled inside pothole",pverts,pfaces,water,water_layer)
puddle.visible_shadow=False

rng = random.Random(147)
crack_material,_ = basic("Dirt in asphalt fissures",(.027,.024,.021),.91)
for branch, angle in enumerate([.91,1.6,2.1,2.87,3.55,3.93,4.52,5.1,5.78]):
    length = rng.uniform(.26,.65)
    crack_rings = []
    initial_radius = rim_radius(angle)
    for i in range(26):
        t = i/25
        a = angle+t*(.092*math.sin(8*t+branch)+rng.uniform(-.014,.014))
        r = initial_radius*(1.025 + length*t)
        s = damage_s+r*long_radius*math.cos(a)
        u = damage_u+r*cross_radius*math.sin(a)
        width = .00055+(.0033+.0008*math.sin(t*23+branch))*(1-t)
        rings = []
        for w in (-width,width):
            ds,du = -w*math.sin(a),w*math.cos(a)
            p = road_point(s+ds,u+du)
            p.z = mesh_height(s+ds,u+du)+.001
            rings.append(p)
        crack_rings.append(rings)
    strip(f"Radial crack {branch+1}",crack_rings,crack_material,damage_layer)

chips,faces,tones = [],[],[]
stone_palette = [basic("Exposed stone "+str(i),c,.86)[0] for i,c in enumerate(
    [(.033,.029,.026),(.095,.087,.074),(.17,.152,.118),(.29,.268,.221)])]
for i in range(740):
    a = rng.uniform(0,math.tau)
    r = rng.uniform(.73,1.085) if i<660 else rng.uniform(1.09,2.25)
    r *= rim_radius(a)
    s = damage_s+r*long_radius*math.cos(a)
    u = damage_u+r*cross_radius*math.sin(a)
    p = road_point(s,u)
    p.z = mesh_height(s,u)-.002
    small = rng.uniform(.0028,.0141)
    if p.z+small*.7 < water_level and damage_coordinate(s,u)[0]<.95:
        continue
    start_index = len(chips)
    spin = rng.uniform(0,math.tau)
    for j in range(5):
        az = spin+j*math.tau/5
        length = small*rng.uniform(.68,1.28)
        chips.append(p+Vector((math.cos(az)*length,math.sin(az)*length,rng.uniform(0,.003))))
    chips.append(p+Vector((small*.19,-small*.16,small*rng.uniform(.51,.91))))
    tone = rng.choices(range(len(stone_palette)),[9,8,4,2])[0]
    for j in range(5):
        faces.append((start_index+j,start_index+(j+1)%5,start_index+5))
        tones.append(tone)
stones = mesh("Loose aggregate and torn asphalt",chips,faces,stone_palette[0],damage_layer)
for material in stone_palette[1:]:
    stones.data.materials.append(material)
for face,tone in zip(stones.data.polygons,tones):
    face.material_index=tone

# Parent frame is local ENU. This minimal collision mesh is the same surface
# used in the render. Paint, water and visual shoulders are excluded.
with (out/"carriageway-collision.obj").open("w") as file:
    for v in road.data.vertices:
        x,y,z=v.co
        file.write(f"v {x:.7f} {z:.7f} {-y:.7f}\n")
    for tri in road.data.loop_triangles:
        file.write("f "+" ".join(str(i+1) for i in tri.vertices)+"\n")
with (out/"carriageway-render.obj").open("w") as file:
    for v in road.data.vertices:
        x,y,z = v.co+origin
        file.write(f"v {x:.7f} {z:.7f} {-y:.7f}\n")
    for v in road.data.vertices:
        x,y,z = v.normal
        file.write(f"vn {x:.7f} {z:.7f} {-y:.7f}\n")
    for s,u in coordinates:
        file.write(f"vt {u+3.5:.6f} {s:.6f}\n")
    for tri in road.data.loop_triangles:
        file.write("f "+" ".join(f"{i+1}/{i+1}/{i+1}" for i in tri.vertices)+"\n")
incidence = {}
for face in road_faces:
    for a,b in zip(face,face[1:]+face[:1]):
        edge = tuple(sorted((a,b)))
        incidence[edge] = incidence.get(edge,0)+1
boundary = sum(n==1 for n in incidence.values())
assert max(incidence.values())==2 and boundary==2*(len(road_rows)-1)+2*(len(coarse_lane)-1)
assert abs((road_point(look,-3.5)-road_point(look,3.5)).length-7.0)<.005
measured = road_point(damage_s,damage_u).z-center.z
assert abs(measured-depth)<.00001
(out/"geometry-results.json").write_text(json.dumps({
    "station_start_m":start,"station_end_m":end,"length_m":end-start,
    "local_origin_source_east_north_up_m":list(origin),
    "collision_up_axis":"Y","collision_reference_xyz_m":[center.x,center.z,-center.y],
    "pothole_depth_m":measured,"water_depth_m":water_level-center.z,
    "water_faces":len(pfaces),"road_triangles":len(road.data.loop_triangles),
    "group_sizes":{c.name:len(c.objects) for c in scene.collection.children},
},indent=2)+"\n",encoding="utf-8")
(out/"contact-reference.txt").write_text(f"{center.x:.8f} {center.z:.8f} {-center.y:.8f}\n",
                                        encoding="utf-8")

world=bpy.data.worlds.new("Alpine atmosphere")
scene.world=world
world.use_nodes=True
wn=world.node_tree.nodes
sky=wn.new("ShaderNodeTexSky")
sky.sky_type="NISHITA"
sky.sun_disc=False
sky.sun_elevation=math.radians(26)
sky.sun_rotation=math.radians(121)
world.node_tree.links.new(sky.outputs["Color"],wn.get("Background").inputs[0])
wn.get("Background").inputs[1].default_value=.24
sun=bpy.data.lights.new("Morning sunlight","SUN")
sun.energy,sun.angle=2.15,math.radians(4)
sun_obj=bpy.data.objects.new("Morning sunlight",sun)
scene.collection.objects.link(sun_obj)
sun_obj.rotation_euler=Vector((.47,.58,-.66)).to_track_quat("-Z","Y").to_euler()
cam=bpy.data.objects.new("Road camera",bpy.data.cameras.new("Road camera"))
scene.collection.objects.link(cam)
scene.camera=cam
cam.data.clip_end=3500
scene.render.engine="CYCLES"
scene.cycles.samples=24
scene.cycles.use_denoising=True
scene.render.resolution_x,scene.render.resolution_y=1440,900
scene.render.resolution_percentage=100
scene.view_settings.view_transform="AgX"
bpy.context.preferences.filepaths.save_version=0


def camera(s,u,height,target,lens):
    cam.location = surface(s,u)+Vector((0,0,height))
    cam.rotation_euler=(target-cam.location).to_track_quat("-Z","Y").to_euler()
    cam.data.lens=lens


camera(look,1.22,1.57,road_point(look+34,.3)+Vector((0,0,.78)),31)
with bpy.context.temp_override(scene=scene):
    bpy.ops.object.select_all(action="DESELECT")
    for collection in [road_layer,paint_layer,edge_layer,barrier_layer,water_layer,damage_layer]:
        for obj in collection.objects:
            obj.select_set(True)
    bpy.ops.wm.usd_export(filepath=str(out/"Balea-Road.usdc"),
                          selected_objects_only=True,export_materials=True)
for condition,wet in [("wet",.83),("dry",0.0),("detail",.22)]:
    wet_main.outputs[0].default_value=wet
    puddle.hide_render=not wet
    sun.energy=1.35 if wet else 2.45
    if condition=="wet":
        bpy.ops.wm.save_as_mainfile(filepath=str(out/"Balea-Road.blend"))
        if "--export-only" in args[2:]:
            break
    if "--detail-only" in args[2:] and condition!="detail":
        continue
    if condition=="detail":
        sun.energy = 2.9
        sun.angle = math.radians(16)
        camera(damage_s-1.60,damage_u+.73,1.90,center+Vector((0,0,.045)),37)
    scene.render.filepath=str(out/f"balea-{condition}.png")
    bpy.ops.render.render(write_still=True)
print(f"Verified {end-start:.0f} m section and {measured*1000:.0f} mm road defect",flush=True)
