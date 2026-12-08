"""Editable Audi Q3 F3 exterior model. Run inside Blender with -- <output-dir>."""
import math
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector


OUT = Path(sys.argv[sys.argv.index("--") + 1])
OUT.mkdir(parents=True, exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.unit_settings.system = "METRIC"
asset = bpy.data.collections.new("Q3 F3 · metres · +Y forward")
studio = bpy.data.collections.new("Studio · preview only")
scene.collection.children.link(asset)
scene.collection.children.link(studio)


def material(name, color, roughness, metallic=0, coat=0, emission=0):
    mat = bpy.data.materials.new(name)
    mat.diffuse_color = (*color, 1)
    mat.use_nodes = True
    shader = mat.node_tree.nodes.get("Principled BSDF")
    for key, value in {
        "Base Color": (*color, 1), "Roughness": roughness, "Metallic": metallic,
        "Coat Weight": coat, "Coat Roughness": 0.18,
        "Emission Color": (*color, 1), "Emission Strength": emission,
    }.items():
        shader.inputs[key].default_value = value
    return mat


paint = material("Blue metallic lacquer", (0.018, 0.123, 0.260), .27, .54, .41)
trim = material("Satin graphite", (.023, .026, .029), .51, .12)
gasket = material("Panel gap", (.009, .011, .014), .52)
glass = material("Tinted glass", (.009, .015, .021), .30, 0)
glass_shader = glass.node_tree.nodes.get("Principled BSDF")
glass_shader.inputs["Specular IOR Level"].default_value = .07
glass_shader.inputs["Alpha"].default_value = .69
chrome = material("Satin anodized aluminium", (.51, .55, .57), .24, .80)
graphite = material("Graphite alloy", (.104, .111, .123), .30, .68)
rubber = material("Tire rubber", (.017, .017, .019), .78)
red = material("Tail lens", (.27, .009, .019), .24, .31)
led = material("Tail LED", (.65, .025, .04), .24, .20, emission=.75)
white = material("Daylight LED", (.66, .84, 1.0), .21, .22, emission=.65)
reflector = material("Headlight optics", (.15, .20, .25), .18, .49)
seat_leather = material("Interior charcoal", (.023,.025,.030), .83)
plate_white = material("Registration plate", (.68,.70,.70), .58)
plate_blue = material("Blue country band", (.018,.071,.32), .55)


def mesh(name, vertices, faces, mat, smooth=False):
    data = bpy.data.meshes.new(name)
    data.from_pydata(vertices, [], faces)
    data.update()
    obj = bpy.data.objects.new(name, data)
    asset.objects.link(obj)
    obj.data.materials.append(mat)
    for poly in data.polygons:
        poly.use_smooth = smooth
    return obj


def tube(name, points, radius, mat, closed=False):
    data = bpy.data.curves.new(name, "CURVE")
    data.dimensions = "3D"
    data.resolution_u = 1
    data.bevel_depth = radius
    data.bevel_resolution = 2
    curve = data.splines.new("POLY")
    curve.points.add(len(points)-1)
    for item, point in zip(curve.points, points):
        item.co = (*point, 1.0)
    curve.use_cyclic_u = closed
    obj = bpy.data.objects.new(name, data)
    asset.objects.link(obj)
    obj.data.materials.append(mat)
    return obj


def box(name, point, size, mat, bevel=.015):
    v = [tuple((sign if bit else -sign)*dim*.5+at for sign, bit, dim, at in zip((1,1,1), flags, size, point))
         for flags in [(0,0,0),(1,0,0),(1,1,0),(0,1,0),(0,0,1),(1,0,1),(1,1,1),(0,1,1)]]
    obj = mesh(name, v, [(3,2,1,0),(4,5,6,7),(0,1,5,4),(1,2,6,5),(2,3,7,6),(3,0,4,7)], mat)
    if bevel > 0:
        mod = obj.modifiers.new("Edge radius", "BEVEL")
        mod.width = bevel
        mod.segments = 3
        obj.modifiers.new("Weighted normals", "WEIGHTED_NORMAL")
    return obj


FRONT, REAR = 2.236, -2.249
AXLE = 1.339
BODY_WIDTH, ROOF_HEIGHT = 1.849, 1.616
TIRE_RADIUS, TIRE_WIDTH = .356, .215

# Rear bumper -> front bumper. Width, sill, shoulder and hood/hatch centre height.
SECTIONS = [
    (REAR,.72,.386,.915,.941),(-2.20,.804,.340,.971,1.005),(-2.10,.870,.298,1.002,1.035),
    (-1.88,.899,.292,1.039,1.052),(-1.51,.923,.286,1.047,1.045),
    (-1.28,.9245,.283,1.046,1.048),(-.91,.910,.282,1.017,1.029),(-.54,.897,.278,.998,1.033),
    (0,.899,.277,.998,1.030),(.50,.900,.278,1.005,1.040),(.89,.907,.282,1.032,1.077),
    (1.29,.9245,.291,1.060,1.098),(1.60,.905,.297,1.047,1.083),(1.89,.880,.307,.992,1.033),
    (2.11,.816,.323,.935,1.008),(2.20,.786,.340,.917,.991),(FRONT,.731,.350,.891,.969),
]


def profile(y):
    for a, b in zip(SECTIONS, SECTIONS[1:]):
        if y <= b[0]:
            t = max(0, (y-a[0])/(b[0]-a[0]))
            return tuple(i+(j-i)*t for i, j in zip(a[1:], b[1:]))
    return SECTIONS[-1][1:]


def arch(y):
    offset = min(abs(y-AXLE), abs(y+AXLE))
    return .348 + math.sqrt(max(0, .427**2-offset**2)) if offset < .427 else .232


def cross_section(y):
    w, sill, shoulder, centre = profile(y)
    low = max(sill, arch(y)+.020)
    half = [
        (.0,centre),(.31*w,centre-.004),(.67*w,shoulder+.013),(.90*w,shoulder-.034),
        (.988*w,shoulder-.085),(w, min(shoulder-.13, max(low+.022, .80))),
        (.985*w, max(low+.012,.57)),(.942*w,low),
    ]
    nose_blend = min(1.0, max(0.0, (y-1.6)/(FRONT-1.6)))**1.7
    rear_blend = min(1.0, max(0.0, (-y-1.76)/(-REAR-1.76)))**1.6
    lateral = [(x,y+(rear_blend*.19-nose_blend*.26)*(x/max(w,.01))**1.65,z) for x,z in half]
    return [(-x,station,z) for x,station,z in reversed(lateral[1:])] + lateral


def loft(name, rings, mat, cap=True):
    ring_size = len(rings[0])
    vertices = [p for ring in rings for p in ring]
    faces = []
    for row in range(len(rings)-1):
        for i in range(ring_size-1):
            a = row*ring_size+i
            faces.append((a,a+1,a+ring_size+1,a+ring_size))
    if cap:
        faces.extend([tuple(reversed(range(ring_size))), tuple(range(len(vertices)-ring_size,len(vertices)))])
    return mesh(name, vertices, faces, mat, True)


def attach(child, parent):
    child.parent = parent
    child.matrix_parent_inverse = Matrix.Translation(-parent.location)
    return child


def pivot(name, where):
    obj = bpy.data.objects.new(name, None)
    asset.objects.link(obj)
    obj.location = where
    obj.empty_display_size = 0.13
    return obj


body_rings = [cross_section(REAR+(FRONT-REAR)*i/160) for i in range(161)]
loft("Body upper shell", [ring[3:12] for ring in body_rings], paint, False)
mesh("Front bumper support", body_rings[-1], [tuple(range(15))], paint)
rear_support=[(x,y,min(z,.745)) for x,y,z in body_rings[0]]
mesh("Rear bumper support",rear_support,[tuple(reversed(range(15)))],paint)

doors = {}
for side, lateral in [(-1, "L"), (1, "R")]:
    # Side elevation partitions derived from the Audi orthographic silhouette.
    # Each entry gives the boundary station at shoulder, belt, lower door and sill.
    edges = [(REAR,)*4, (-1.20,-1.12,-.97,-.89), (-.16,-.16,-.17,-.18),
             (.86,.85,.84,.83), (FRONT,)*4]
    for zone, label in enumerate(["RearQuarter", "DoorRear", "DoorFront", "FrontFender"]):
        rings = []
        is_door = label.startswith("Door")
        for i in range(37):
            alpha = i / 36
            row = []
            for j in range(4):
                first, last = edges[zone][j], edges[zone+1][j]
                trim_gap = .00135
                first += trim_gap if zone > 0 else 0
                last -= trim_gap if zone < 3 else 0
                x, y, z = cross_section(first+(last-first)*alpha)[11+j]
                row.append((side*x,y,z-.001 if is_door else z))
            rings.append(row)
        obj = loft(label+"_"+lateral+"_skin",rings,paint,False)
        if is_door:
            axis = pivot(label+"_"+lateral,(side*.86,edges[zone+1][0],.84))
            doors[side,label] = axis
            attach(obj, axis)

# The liftgate is an assembly with its own hinge, glass, plate, wiper and inner lamps.
tailgate = pivot("Tailgate", (0, -1.45, 1.48))

# The separate greenhouse keeps the A/C-pillars and roof available for retopology.
CABIN = [
    (-1.93,.665,1.161,.665,1.167,1.172),(-1.68,.741,1.074,.588,1.350,1.368),
    (-1.37,.780,1.071,.617,1.486,1.518),(-.99,.804,1.052,.665,1.537,1.568),
    (-.52,.809,1.035,.681,1.568,1.595),(-.16,.808,1.035,.689,1.567,1.597),
    (.08,.804,1.033,.688,1.566,1.595),
    (.49,.801,1.043,.666,1.542,1.574),(.69,.792,1.049,.628,1.491,1.534),
    (1.21,.740,1.083,.717,1.084,1.095),
]
roof_rings = [[(-wx,y,z),(-wx*.58,y,peak-.007),(0,y,peak),(wx*.58,y,peak-.007),(wx,y,z)]
              for y, _,_,wx,z,peak in CABIN]
loft("Roof skin", roof_rings[2:-1], paint, False)


def outer_skin(y, z):
    rings = cross_section(y)[7:]
    for a, b in zip(rings, rings[1:]):
        if a[2] >= z >= b[2] and a[2] != b[2]:
            return a[0]+(b[0]-a[0])*(z-a[2])/(b[2]-a[2])
    return rings[-1][0]


for side in [-1,1]:
    lateral = "L" if side < 0 else "R"
    windows = [[(side*bottom,y,base),(side*(bottom*.45+top*.55),y-.006,base*.45+upper*.55),(side*top,y,upper)]
               for y,bottom,base,top,upper,_ in CABIN]
    attach(loft("WindowDoorRear_"+lateral,windows[3:6],glass,False),doors[side,"DoorRear"])
    attach(loft("WindowDoorFront_"+lateral,windows[5:-1],glass,False),doors[side,"DoorFront"])
    loft("WindowQuarter_"+lateral,windows[2:4],glass,False)
    loft("C-pillar skin "+str(side),windows[:3],paint,False)
    loft("A-pillar and cowl skirt "+str(side),windows[-2:],paint,False)
    for i, span in [(2,.065),(3,.070),(5,.056),(8,.045)]:
        low, _, high = windows[i]
        tube(f"Pillar {side} {i}",[low,high],span*.48,paint if i in (2,8) else trim)
    tube("Side window chrome surround "+str(side),
         [edge[0] for edge in windows[2:-1]] + [edge[-1] for edge in reversed(windows[2:-1])], .0065, chrome, True)
    tube("Roof rail "+str(side), [(side*.56,-1.34,1.485),(side*.56,-1.03,1.574),
         (side*.56,-.63,1.613),(side*.56,.25,1.611),(side*.55,.57,1.578)], .013, chrome)
    for y, part in [(-.75,"DoorRear"),(.04,"DoorFront")]:
        handle=box("Door handle "+part,(side*(outer_skin(y,.89)+.009),y,.89),(.032,.15,.033),paint,.011)
        attach(handle,doors[side,part])
    for y in [-AXLE,AXLE]:
        border = [(side*(profile(y+.429*math.cos(a))[0]*.967+.009),y+.429*math.cos(a),.348+.429*math.sin(a))
                  for a in [math.pi*i/50 for i in range(51)]]
        tube("Wheel arch cladding",border,.020,trim)
    box("Lower rocker",(side*.863,0,.329),(.103,1.96,.122),trim,.026)
    box("Mirror stem",(side*.865,.694,1.096),(.125,.091,.048),trim,.019)
    box("Mirror cap",(side*.952,.720,1.134),(.120,.175,.094),paint,.032)
    box("Mirror glass",(side*.954,.639,1.134),(.091,.018,.062),chrome,.009)


loft("Windshield", roof_rings[-2:], glass, False)
rear_window=[]
for y, w, z in [(-1.94,.665,1.170),(-1.79,.626,1.274),(-1.58,.568,1.408),(-1.43,.527,1.489)]:
    rear_window.append([(w*i/4, y+.034*(i/4)**2, z-.018*(i/4)**2) for i in range(-4,5)])
attach(loft("WindowTailgate",rear_window,glass,False),tailgate)
attach(tube("Rear glass seal", rear_window[0]+[ring[-1] for ring in rear_window[1:-1]]+
            list(reversed(rear_window[-1]))+[ring[0] for ring in reversed(rear_window[1:-1])],.011,trim,True),tailgate)
for label, ring in [("Windshield seal",roof_rings[-2])]:
    tube(label,ring,.005,trim)
box("Roof antenna",(0,-.96,1.575),(.065,.092,.032),paint,.013)
box("Dashboard",(0,.90,1.012),(1.33,.38,.122),seat_leather,.045)
for sign in [-1,1]:
    box("Front seatback",(sign*.38,.10,1.035),(.34,.15,.43),seat_leather,.068)
    box("Front head restraint",(sign*.38,.075,1.277),(.213,.13,.144),seat_leather,.034)
    box("Rear head restraint",(sign*.43,-1.03,1.231),(.18,.12,.143),seat_leather,.035)
box("Rear bench seatback",(0,-1.05,.994),(1.15,.18,.38),seat_leather,.067)


def plaque(name, coords, mat):
    return mesh(name, coords, [tuple(range(len(coords)))], mat)


def fascia(x,z,offset=.0):
    return (x, FRONT - .26*(abs(x)/.731)**1.65 + offset, z)


def tail_face(x,z,offset=.0):
    return (x, REAR + .19*(abs(x)/.72)**1.65 - offset, z)


grille = [(-.564,.782),(-.458,.924),(.458,.924),(.564,.782),(.475,.482),(.393,.441),(-.393,.441),(-.475,.482)]
trim_ring = [fascia(x,z,.021) for x,z in grille]
grille_rows=[
    [fascia(x,.448,.025) for x in [-.392,-.285,-.13,0,.13,.285,.392]],
    [fascia(x,.496,.025) for x in [-.464,-.32,-.16,0,.16,.32,.464]],
    [fascia(x,.776,.025) for x in [-.552,-.36,-.18,0,.18,.36,.552]],
    [fascia(x,.917,.025) for x in [-.457,-.31,-.15,0,.15,.31,.457]],
]
loft("Curved Singleframe grille insert",grille_rows,trim,False)
tube("Octagonal grille surround",trim_ring,.011,chrome,True)
for idx in range(-4,5):
    x=idx*.104
    tube("Grille satin vertical vane",[fascia(x*.88,.475,.034),fascia(x*1.10,.685,.034),fascia(x,.907,.034)],.0046,chrome)
for z in [.493,.545,.598,.652,.706,.762,.816,.865,.905]:
    width_at = .460 + (.544-.460)*min(1.0,(z-.493)/.289) if z<.782 else .544-(.544-.453)*(z-.782)/.135
    tube("Grille depth louvre",[fascia(width_at*i/10,z,.031) for i in range(-10,11)],.0033,graphite)
tube("Lower splitter", [fascia(i*.074,.357,.016) for i in range(-9,10)],.022,trim)
tube("Front lower intake", [fascia(i*.077,.402,.018) for i in range(-8,9)],.032,trim)
box("Front plate mount",(0,FRONT+.032,.552),(.393,.021,.104),trim,.009)
box("Front plate",(0,FRONT+.045,.552),(.378,.008,.088),plate_white,.003)
box("European plate band",(.174,FRONT+.051,.552),(.026,.002,.083),plate_blue,.001)
font = bpy.data.curves.new("Registration lettering",type="FONT")
font.body = "IN  Q3 35"
font.align_x = "CENTER"
font.align_y = "CENTER"
font.size = .046
plate = bpy.data.objects.new("Registration lettering",font)
asset.objects.link(plate)
plate.location = (-.010,FRONT+.051,.552)
plate.rotation_euler = (math.pi*.5,0,math.pi)
font.materials.append(gasket)
hatch_sections = [(.745,.487,-2.238,.066),(.770,.558,-2.252,.073),(.861,.626,-2.264,.071),
                  (.980,.649,-2.253,.081),(1.044,.657,-2.232,.057),(1.116,.665,-2.052,.038),
                  (1.166,.665,-1.940,.034)]
hatch=[]
for z, w, y, sweep in hatch_sections:
    hatch.append([(w*i/9,y+sweep*(i/9)**2,z-.018*(i/9)**2) for i in range(-9,10)])
attach(loft("Tailgate_skin",hatch,paint,False),tailgate)
for sign, side_name in [(-1, "L"), (1, "R")]:
    # Fixed quarter-panel return following the hatch shut line under the lamp.
    # Recess the inner boundary so it backs the seam without covering the hatch.
    end = cross_section(REAR)[7:]
    rows = []
    for row in hatch:
        x, y, z = row[-1]
        outer_z = min(z, .925)
        if outer_z <= end[-1][2]:
            outer_x, outer_y, _ = end[-1]
        else:
            for a, b in zip(end, end[1:]):
                if a[2] >= outer_z >= b[2]:
                    t = (a[2] - outer_z) / (a[2] - b[2])
                    outer_x, outer_y, _ = Vector(a).lerp(Vector(b), t)
                    break
        rows.append([(sign*(x-.006),y+.012,z), (sign*(x+.035),y+.022,z),
                     (sign*outer_x,outer_y,outer_z)])
    loft("RearHatchJamb_" + side_name, rows, paint, False)
loft("Rear sill below tailgate", [
    [tail_face(x,.730,.013) for x,_,_ in hatch[0]],
    [(x,y+.012,z) for x,y,z in hatch[0]]
], paint, False)
attach(tube("Tailgate perimeter seal",hatch[0]+[ring[-1] for ring in hatch[1:]]
            +[ring[0] for ring in reversed(hatch[1:])],.0035,gasket,True),tailgate)
attach(tube("Tailgate wiper",[(-.196,-1.891,1.229),(-.087,-1.898,1.218),(.113,-1.902,1.218),(.289,-1.906,1.214)],.008,trim),tailgate)
attach(tube("Rear roof spoiler",[(i*.060,-1.49,1.501-abs(i)*.003) for i in range(-9,10)],.021,paint),tailgate)
loft("Rear painted bumper",[[tail_face(i*.073,z,.014) for i in range(-10,11)]
     for z in [.391,.486,.579,.668,.741]],paint,False)
rear_valance = [[tail_face(i*.073,z,.022) for i in range(-9,10)] for z in [.282,.309,.359,.397]]
loft("Satin rear diffuser insert",rear_valance,graphite,False)
loft("Bumper and diffuser joint", [[tail_face(i*.073,z,.012) for i in range(-9,10)] for z in [.386,.402,.435,.462]],paint,False)
tube("Rear lower bumper", [tail_face(i*.073,.273,.010) for i in range(-9,10)],.022,trim)
attach(box("Rear plate recess",(0,-2.276,.897),(.386,.024,.13),trim,.012),tailgate)


def rear_lamp_surface(x, z, offset):
    lateral = abs(x)
    sample = min(lateral, .620)
    sections = [(height-.018*(sample/width)**2, y+sweep*(sample/width)**2)
                for height,width,y,sweep in hatch_sections]
    for (lo, near), (hi, far) in zip(sections, sections[1:]):
        if lo <= z <= hi:
            y = near + (far-near)*(z-lo)/(hi-lo)
            # The outer lamp wraps around the quarter panel after the shut line.
            y += max(0, lateral-.620)*.71
            return (x, y-offset, z)
    raise ValueError(f"Lamp outside rear elevation: {x}, {z}")


for sign in [-1,1]:
    face = [fascia(sign*x,z,depth) for x,z,depth in [
        (.510,.925,.039),(.785,.970,.016),(.839,.953,.009),(.828,.907,.016),(.718,.873,.023),(.558,.907,.032)]]
    plaque("Angular front lamp housing",face,reflector)
    tube("Front light gasket",face,.009,gasket,True)
    tube("Front light signature",[fascia(sign*x,z,d) for x,z,d in [(.530,.927,.052),(.762,.960,.027),(.804,.948,.026),(.799,.926,.027)]],.006,white)
    for offset in [.0,.028,.054]:
        tube("LED chevron",[fascia(sign*(x+offset),z,.043) for x,z in [(.716,.944),(.674,.910),(.658,.922)]],.0035,white)
    tube("Front DRL lower",[fascia(sign*x,z,d) for x,z,d in [(.796,.914,.031),(.716,.889,.041),(.553,.915,.050)]],.0045,white)
    side_name = "L" if sign < 0 else "R"
    lamp_pivot = pivot("TailLamp_"+side_name,(sign*.68,-2.13,.97))
    for label, holder, contour, stripe in [
        ("Inner",tailgate,[(.226,.988),(.600,1.014),(.625,.928),(.371,.944)],
         [(.242,.984),(.603,1.006),(.617,.940),(.373,.951)]),
        ("Outer",lamp_pivot,[(.605,1.014),(.793,1.026),(.837,.991),(.823,.938),(.769,.899),(.627,.927)],
         [(.614,1.006),(.788,1.012),(.819,.984),(.805,.945),(.769,.913),(.635,.939)]),
    ]:
        lens=[rear_lamp_surface(sign*x,z,.015) for x,z in contour]
        attach(plaque("TailLamp"+label+"_"+side_name,lens,red),holder)
        attach(tube("TailLamp"+label+"LED_"+side_name,
                    [rear_lamp_surface(sign*x,z,.027) for x,z in stripe],
                    .0051,led),holder)
    intake=[fascia(sign*x,z,.052) for x,z in [(.536,.474),(.582,.600),(.700,.599),(.744,.509),(.685,.445),(.587,.446)]]
    plaque("Corner intake",intake,trim)
    tube("Corner intake gunmetal surround",intake,.011,graphite,True)
    tube("Rear horizontal reflector",[tail_face(sign*x,.457,.027) for x in [.446,.522,.633,.701]],.009,red)
    exhaust=[tail_face(sign*x,z,.035) for x,z in [(.423,.349),(.632,.345),(.664,.309),(.616,.298),(.473,.307)]]
    plaque("Rear exhaust trim recess",exhaust,trim)
    tube("Satin outline on exhaust trim",exhaust,.0045,chrome,True)
for plane,z in [(FRONT+.043,.845),(-2.227,1.068)]:
    for index in range(4):
        points = [((index-1.5)*.043+.028*math.cos(i*math.tau/36),plane,z+.028*math.sin(i*math.tau/36)) for i in range(36)]
        badge=tube("Four-ring badge",points,.0031,chrome,True)
        if plane < 0:
            attach(badge,tailgate)


def lathe(name, origin, side, rings, mat, count=64):
    vertices = [(origin[0]+side*x,origin[1]+r*math.cos(i*math.tau/count),origin[2]+r*math.sin(i*math.tau/count))
                for x,r in rings for i in range(count)]
    faces = []
    for k in range(len(rings)-1):
        for i in range(count):
            a, b = k*count+i,k*count+(i+1)%count
            face = (a,b,b+count,a+count)
            faces.append(face if side > 0 else face[::-1])
    return mesh(name,vertices,faces,mat,True)


for axle, track, y in [("front",1.584,AXLE),("rear",1.576,-AXLE)]:
    for side in [-1,1]:
        name = f"wheel_{axle}_{'right' if side > 0 else 'left'}"
        origin = (side*track*.5,y,TIRE_RADIUS)
        pivot = bpy.data.objects.new(name,None)
        asset.objects.link(pivot)
        pivot.location = origin
        objects = [lathe("215/65 R17 tire",origin,side,
                    [(-.104,.213),(-.1075,.288),(-.098,.325),(-.076,.348),(-.045,.356),(.045,.356),
                     (.076,.348),(.098,.325),(.1075,.287),(.104,.212),(-.104,.213)],rubber),
                   lathe("Alloy rim",origin,side,[(.022,.214),(.104,.214),(.115,.203),(.114,.181),(.089,.173),(.085,.210),(.022,.214)],chrome),
                   lathe("Brake disc",origin,side,[(.019,.001),(.019,.151),(.039,.151),(.039,.001)],graphite),
                   lathe("Center cap",origin,side,[(.090,.0),(.090,.057),(.116,.055),(.119,.0)],chrome)]
        for j in range(5):
            angle = j*math.tau/5
            for fork in [-1,1]:
                points = []
                for r, spread, x in [(.051,.055,.111),(.104,.095,.105),(.198,.228,.102),(.201,.111,.111),(.079,-.036,.116)]:
                    a=angle+spread*fork
                    points.append((origin[0]+side*x,origin[1]+r*math.cos(a),origin[2]+r*math.sin(a)))
                objects.append(plaque("Diamond-cut split spoke",points,chrome))
        for obj in objects:
            obj.parent = pivot
            obj.location = -pivot.location

root = bpy.data.objects.new("Q3_F3_root", None)
asset.objects.link(root)
root["wheelbase_m"] = 2*AXLE
root["body_width_m"] = BODY_WIDTH
root["length_m"] = FRONT-REAR
root["height_with_rails_m"] = ROOF_HEIGHT
for obj in list(asset.objects):
    if obj != root and obj.parent is None:
        obj.parent = root

# Recalculate face orientations after loft construction. Thin panels remain double sided.
import bmesh
for obj in asset.objects:
    if obj.type != "MESH":
        continue
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    bm.to_mesh(obj.data)
    bm.free()

bpy.ops.object.select_all(action="DESELECT")
for obj in asset.objects:
    obj.select_set(True)
bpy.context.view_layer.objects.active = root
bpy.ops.export_scene.gltf(filepath=str(OUT/"Audi-Q3-F3.glb"), export_format="GLB", use_selection=True)
bpy.ops.wm.usd_export(filepath=str(OUT/"Audi-Q3-F3.usdc"), selected_objects_only=True, export_materials=True)
bpy.ops.object.select_all(action="DESELECT")


def to_studio(obj):
    for collection in list(obj.users_collection):
        collection.objects.unlink(obj)
    studio.objects.link(obj)


floor = box("Studio floor",(0,0,-.100),(1500,1500,.20),material("Studio slate",(.068,.080,.094),.78),0)
to_studio(floor)
scene.world = bpy.data.worlds.new("Ambient studio")
scene.world.use_nodes = True
scene.world.node_tree.nodes["Background"].inputs[0].default_value = (.31,.38,.48,1)
scene.world.node_tree.nodes["Background"].inputs[1].default_value = .30
for name, pos, size, power in [
    ("Main softbox",(1.7,1.6,5.6),4.0,1550),
    ("Front strip",(-3.5,4.1,2.5),3.9,1000),
    ("Rear edge",(3.4,-3.0,2.7),3.7,1050),
    ("Side fill",(-3.0,-2.8,4.3),3.8,750)]:
    light = bpy.data.lights.new(name,"AREA")
    light.energy,light.shape,light.size = power,"DISK",size
    obj=bpy.data.objects.new(name,light)
    studio.objects.link(obj)
    obj.location=pos
    obj.rotation_euler=(-obj.location).to_track_quat("-Z","Y").to_euler()
cam = bpy.data.objects.new("Studio camera",bpy.data.cameras.new("Studio camera"))
studio.objects.link(cam)
scene.camera = cam
cam.data.clip_end = 2000.0
scene.render.engine = "CYCLES"
scene.cycles.samples = 20
scene.cycles.use_denoising = True
scene.render.resolution_x = 1100
scene.render.resolution_y = 760
scene.render.resolution_percentage = 100
scene.render.image_settings.file_format = "PNG"
scene.view_settings.view_transform = "AgX"
bpy.context.preferences.filepaths.save_version = 0
views = [("front",(6.3,5.3,2.15),56),("rear",(5.4,-7.2,2.08),59),("side",(-8.8,.0,1.65),54)]
for label, position, focal in views:
    cam.location = position
    cam.data.lens = focal
    cam.rotation_euler=(Vector((0,0,.79))-cam.location).to_track_quat("-Z","Y").to_euler()
    if label == "front":
        bpy.ops.wm.save_as_mainfile(filepath=str(OUT/"Audi-Q3-F3.blend"))
    scene.render.filepath = str(OUT/f"Q3-{label}.png")
    bpy.ops.render.render(write_still=True)
