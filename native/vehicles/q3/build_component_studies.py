"""Independent editable Q3 F3 studies. Coordinates are in metres."""

import json
import math
import struct
import sys
from pathlib import Path

import bpy
from mathutils import Vector


ROOT = Path(sys.argv[sys.argv.index("--") + 1]).resolve()


class Study:
    def __init__(self, name, pivot=(0, 0, 0)):
        bpy.ops.wm.read_factory_settings(use_empty=True)
        self.scene = bpy.context.scene
        self.scene.unit_settings.system = "METRIC"
        self.output = ROOT / name
        self.output.mkdir(parents=True, exist_ok=True)
        self.name = name
        self.root = bpy.data.objects.new(name, None)
        self.scene.collection.objects.link(self.root)
        self.root.location = pivot
        self.root.empty_display_size = .08
        self.parts = []

    def material(self, name, color, roughness, metal=0, opacity=1, emission=0):
        mat = bpy.data.materials.new(name)
        mat.use_nodes = True
        shader = mat.node_tree.nodes.get("Principled BSDF")
        for key, value in {
            "Base Color": (*color, 1), "Roughness": roughness, "Metallic": metal,
            "Alpha": opacity, "Emission Color": (*color, 1), "Emission Strength": emission,
        }.items():
            shader.inputs[key].default_value = value
        return mat

    def mesh(self, name, vertices, faces, mat, thickness=0, bevel=0, smooth=True):
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata([Vector(p)-self.root.location for p in vertices], [], faces)
        mesh.update()
        obj = bpy.data.objects.new(name, mesh)
        self.scene.collection.objects.link(obj)
        obj.parent = self.root
        obj.data.materials.append(mat)
        self.parts.append(obj)
        for face in mesh.polygons:
            face.use_smooth = smooth
        if thickness:
            modifier = obj.modifiers.new("Wall thickness", "SOLIDIFY")
            modifier.thickness = thickness
            modifier.offset = 0
        if bevel:
            modifier = obj.modifiers.new("Rounded edges", "BEVEL")
            modifier.width = bevel
            modifier.segments = 3
            obj.modifiers.new("Corner normals", "WEIGHTED_NORMAL")
        return obj

    def loft(self, name, rings, mat, wrap=False, cap=False, **options):
        n = len(rings[0])
        faces = [(j*n+i,j*n+(i+1)%n,(j+1)*n+(i+1)%n,(j+1)*n+i)
                 for j in range(len(rings)-1) for i in range(n if wrap else n-1)]
        if cap:
            faces += [tuple(reversed(range(n))),tuple(range((len(rings)-1)*n,len(rings)*n))]
        return self.mesh(name,[point for ring in rings for point in ring],faces,mat,**options)

    def rod(self, name, points, radius, mat, cyclic=False):
        path = [Vector(p) for p in points]
        rings=[]
        for i, center in enumerate(path):
            previous = path[i-1] if cyclic or i else path[0]
            following = path[(i+1)%len(path)] if cyclic else path[min(i+1,len(path)-1)]
            axis = (following-previous).normalized()
            radial = axis.cross(Vector((0,0,1)))
            if radial.length < .1:
                radial = axis.cross(Vector((1,0,0)))
            radial.normalize()
            binormal = axis.cross(radial)
            rings.append([center+radius*(radial*math.cos(j*math.tau/8)+binormal*math.sin(j*math.tau/8))
                          for j in range(8)])
        return self.loft(name,rings+[rings[0]] if cyclic else rings,mat,wrap=True,cap=not cyclic)

    def verify_rotation(self, part, axis=0):
        bpy.context.view_layer.update()
        coordinate = part.data.vertices[len(part.data.vertices)//2].co
        before = part.matrix_world @ coordinate
        self.root.rotation_euler[axis] = math.radians(30)
        bpy.context.view_layer.update()
        travel = ((part.matrix_world @ coordinate)-before).length
        self.root.rotation_euler[axis] = 0
        bpy.context.view_layer.update()
        if travel < .01:
            raise RuntimeError(f"Pivot check failed for {self.name}")
        return round(travel,5)

    def save(self, target, views, report=None):
        bpy.context.view_layer.update()
        report = {"objects": {obj.name: dimensions([obj]) for obj in self.parts}, **(report or {})}
        (self.output/"study.json").write_text(json.dumps(report,indent=2)+"\n",encoding="utf-8")
        bpy.ops.object.select_all(action="DESELECT")
        for obj in [self.root,*self.parts]:
            obj.select_set(True)
        bpy.context.view_layer.objects.active = self.root
        output_glb = self.output/f"{self.name}.glb"
        bpy.ops.export_scene.gltf(filepath=str(output_glb),export_format="GLB",use_selection=True)
        with output_glb.open("rb") as file:
            magic, version, _, size, kind = struct.unpack("<4sIII4s",file.read(20))
            nodes = json.loads(file.read(size))["nodes"]
        if (magic,version,kind) != (b"glTF",2,b"JSON") or sum("mesh" in node for node in nodes)!=len(self.parts):
            raise RuntimeError(f"GLB validation failed for {self.name}")
        self.studio(Vector(target), views)
        print(f"Verified {self.name}: {len(self.parts)} editable mesh objects",flush=True)

    def studio(self, target, views):
        scene = self.scene
        scale = max((Vector(pos)-target).length for _,pos in views)
        world = bpy.data.worlds.new("Studio ambience")
        scene.world = world
        world.use_nodes = True
        world.node_tree.nodes.get("Background").inputs[0].default_value = (.20,.24,.31,1)
        world.node_tree.nodes.get("Background").inputs[1].default_value = .45
        for index,(direction,power,size) in enumerate([
            ((-.4,-.9,1),90,1.05),((.8,.65,.94),55,.85),((.15,-.82,.35),22,.70)]):
            lamp = bpy.data.lights.new(f"Softbox {index+1}","AREA")
            lamp.energy,lamp.shape,lamp.size = power*scale**2,"DISK",size*scale
            obj = bpy.data.objects.new(lamp.name,lamp)
            scene.collection.objects.link(obj)
            obj.location = target+Vector(direction)*scale
            obj.rotation_euler = (target-obj.location).to_track_quat("-Z","Y").to_euler()
        cam = bpy.data.objects.new("Camera",bpy.data.cameras.new("Camera"))
        scene.collection.objects.link(cam)
        scene.camera = cam
        scene.render.engine = "CYCLES"
        scene.cycles.samples = 18
        scene.cycles.use_denoising = True
        scene.render.resolution_x = 1040
        scene.render.resolution_y = 760
        scene.render.resolution_percentage = 100
        scene.render.image_settings.file_format = "PNG"
        scene.view_settings.view_transform = "AgX"
        bpy.context.preferences.filepaths.save_version = 0
        for i,(label,pos) in enumerate(views):
            cam.location = pos
            cam.rotation_euler = (target-cam.location).to_track_quat("-Z","Y").to_euler()
            cam.data.lens = 47
            if i == 0:
                bpy.ops.wm.save_as_mainfile(filepath=str(self.output/f"{self.name}.blend"))
            scene.render.filepath = str(self.output/f"{label}.png")
            bpy.ops.render.render(write_still=True)


def dimensions(objects):
    dg = bpy.context.evaluated_depsgraph_get()
    points = []
    for source in objects:
        obj = source.evaluated_get(dg)
        evaluated = obj.to_mesh()
        try:
            points.extend(obj.matrix_world @ vert.co for vert in evaluated.vertices)
        finally:
            obj.to_mesh_clear()
    return [round(max(v[i] for v in points)-min(v[i] for v in points),5) for i in range(3)]


def wheel():
    study = Study("wheel-s-line-19")
    rubber = study.material("Sidewall rubber",(.018,.019,.022),.67)
    groove = study.material("Groove rubber",(.008,.009,.011),.82)
    graphite = study.material("Titanium grey cast aluminium",(.074,.085,.098),.29,.70)
    silver = study.material("Diamond-cut aluminium face",(.55,.58,.61),.23,.84)
    iron = study.material("Brake disc",(.22,.23,.24),.4,.74)
    radius = 19*.0254/2
    width = .235
    outside = radius + width*.50
    slices = 384
    profile = [(-.096,radius),(-.113,.271),(-width/2,.295),(-.114,.324),(-.106,.343),
               (-.095,.352),(-.088,.355)]
    profile += [(x,outside-.002*(x/.085)**2) for x in [
        -.084,-.077,-.070,-.064,-.050,-.041,-.037,-.031,-.025,-.014,
        0,.014,.025,.031,.037,.041,.050,.064,.070,.077,.084]]
    profile += [(-x,r) for x,r in reversed(profile[:7])]
    profile.append(profile[0])
    circumference = []
    for row,(x,r) in enumerate(profile):
        ring=[]
        for j in range(slices):
            theta = math.tau*j/slices
            cut = 0
            if 7 <= row < len(profile)-8:
                if min(abs(abs(x)-.037),abs(abs(x)-.070)) < .0005:
                    cut = .006
                elif abs(x) > .023:
                    phase = (j+(int(abs(x)*450) if x>0 else -int(abs(x)*450))) % 12
                    cut = .0038 if phase in (0,1) else 0
            ring.append((x,(r-cut)*math.cos(theta),(r-cut)*math.sin(theta)))
        circumference.append(ring)
    tire=study.loft("235/50 R19 pneumatic tire",circumference,rubber,wrap=True)
    tire.data.materials.append(groove)
    for polygon in tire.data.polygons:
        ring,spoke = divmod(polygon.index,slices)
        if 8 <= ring <= 25 and (
            min(abs(abs(profile[ring][0])-.037),abs(abs(profile[ring][0])-.070)) < .0005
            or ((spoke+(int(abs(profile[ring][0])*450) if profile[ring][0]>0
                        else -int(abs(profile[ring][0])*450))) % 12 in (0,1)
                and abs(profile[ring][0])>.023)
        ):
            polygon.material_index=1

    def turn(name, cross_section, mat, count=128, center_y=0, center_z=0, cap=False):
        rings=[[(x,center_y+r*math.cos(j*math.tau/count),center_z+r*math.sin(j*math.tau/count))
                for j in range(count)] for x,r in cross_section]
        return study.loft(name,rings,mat,wrap=True,cap=cap)

    seat = 7*.0254/2
    turn("7J cast rim barrel",[
        (-.098,radius-.006),(-seat,radius),(-.071,radius-.009),(.071,radius-.013),
        (seat,radius),(.100,radius-.005),(.100,radius-.016),(.064,radius-.024),
        (-.090,radius-.025),(-.098,radius-.006)],graphite)
    turn("Machined rim lip",[(.097,.232),(.100,.239),(.106,.237),(.106,.228),
                           (.097,.228),(.097,.232)],silver)
    turn("Cast hub",[(.050,.078),(.090,.076),(.106,.069),(.113,.060),(.113,.034)],graphite,cap=True)
    turn("Center cap",[(.111,.036),(.116,.035),(.117,.032)],silver,cap=True)
    turn("Ventilated brake rotor",[(.003,.154),(.017,.154),(.017,.071),(.003,.071),(.003,.154)],iron)
    turn("Rotor hat",[(.004,.081),(.046,.070),(.046,.052),(.004,.052),(.004,.081)],graphite)

    for i in range(5):
        angle=i*math.tau/5
        for side in [-1,1]:
            rows=[]
            for r,spread,half,depth in [(.056,.16,.135,.111),(.080,.16,.132,.113),
                                       (.121,.23,.101,.110),(.188,.27,.078,.099),
                                       (.234,.235,.056,.103)]:
                a=angle+side*spread+.15*(r/.234)**2
                shoulder=[(depth,r*math.cos(a+t),r*math.sin(a+t)) for t in [-half,half]]
                rows.append(shoulder+[(x-.025,y,z) for x,y,z in reversed(shoulder)])
            spoke=study.loft(f"Cast spoke {i+1} {'A' if side<0 else 'B'}",rows,graphite,
                            wrap=True,cap=True,bevel=.004)
            spoke.data.materials.append(silver)
            for face in spoke.data.polygons:
                if face.index < 16 and face.index%4 == 0:
                    face.material_index=1
        a=angle+math.pi/5
        turn(f"Wheel fastener {i+1}",[(.108,.008),(.115,.008),(.117,.006)],
             iron,count=12,center_y=.055*math.cos(a),center_z=.055*math.sin(a),cap=True)
    measured = dimensions([tire])
    if any(abs(a-b) > .00002 for a,b in zip(measured,[width,2*outside,2*outside])):
        raise RuntimeError(f"Tire size mismatch: {measured}")
    study.save((0,0,0),[("front",(1.23,-.43,.34)),("tread",(.76,-1.22,.46))],
               {"nominal_tire":"235/50 R19","rim_bead_seat_m":[round(2*seat,5),round(2*radius,5)],
                "tire_extents_m":measured,"wheel_rotation_test_m":study.verify_rotation(tire)})


def lamp_parts(study, side, inner, move=(0,0,0)):
    housing=study.material("Molded housing",(.012,.014,.017),.51)
    red=study.material("Red polycarbonate lens",(.30,.015,.022),.19,opacity=.55)
    light=study.material("Red illuminated light guide",(.65,.015,.025),.24,emission=2.2)
    clear=study.material("Reverse lamp optics",(.68,.74,.81),.22,.35)
    scale=[(.226,.988),(.600,1.012),(.625,.933),(.372,.944)] if inner else [
        (.612,1.012),(.772,1.034),(.830,1.008),(.830,.965),(.793,.911),(.761,.896),(.625,.932)]
    # X is transverse, Y is the outward direction of the rear lens.
    contour=[(side*x,.08-.66*max(0,x-.61),z) for x,z in scale]
    center=sum((Vector(p) for p in contour),Vector())/len(contour)
    offset=Vector(move)

    def ring(inset, depth):
        return [center.lerp(Vector(p),inset)+offset+Vector((0,depth,0)) for p in contour]

    holder=study.loft("Lens housing", [ring(.86,-.066),ring(1.0,-.015),ring(1.02,0)],
                      housing,wrap=True,cap=True,bevel=.004)
    study.loft("Polycarbonate lens", [ring(.97,-.001),ring(.95,.006),ring(.84,.018)],red,
               wrap=True,cap=True,bevel=.001)
    study.rod("LED perimeter light guide",ring(.78,.011),.0037,light,cyclic=True)
    study.rod("Reverse optical strip",ring(.57,.013)[-2:]+[ring(.57,.013)[0]],.004,clear)
    return holder


def lamp_pair(side):
    study = Study(f"rear-stop-{'left' if side<0 else 'right'}")
    for inner in [True,False]:
        marker=len(study.parts)
        lamp_parts(study,side,inner)
        for obj in study.parts[marker:]:
            obj.name=("Liftgate " if inner else "Quarter ")+obj.name
    study.save((side*.53,.015,.972),[("exterior",(side*1.03,.81,1.21)),
                                      ("housing",(side*.90,-.68,1.23))])


def glass_study(name, points, target, view):
    study=Study(name)
    pane=study.material("Automotive glazing",(.075,.12,.17),.16,opacity=.22)
    frame=study.material("Black frit and weather seal",(.014,.017,.025),.49)
    glass=study.loft("Curved safety glass",points,pane,thickness=.0045)
    outline=points[0]+[ring[-1] for ring in points[1:]]+list(reversed(points[-1][:-1]))+[
        ring[0] for ring in reversed(points[1:-1])]
    study.rod("Perimeter weather seal",outline,.006,frame,cyclic=True)
    study.save(target,[("glass",view)],{"pane_extents_m":dimensions([glass]),"model_thickness_m":.0045})


def rear_glass_profile():
    return [[(w*i/9,y-.055*(i/9)**2,z-.018*(i/9)**2) for i in range(-9,10)]
            for z,w,y in [(1.15,.66,.23),(1.23,.64,.14),(1.33,.60,.028),
                          (1.42,.552,-.11),(1.491,.527,-.24)]]


def glazing():
    glass_study("rear-glass",rear_glass_profile(),(0,0,1.31),(.73,1.95,2.13))
    front=[[(w*i/9,y-.080*(i/9)**2,z-.019*(i/9)**2) for i in range(-9,10)]
           for z,w,y in [(1.07,.72,.44),(1.175,.707,.25),(1.29,.677,.053),(1.40,.641,-.14),
                         (1.49,.618,-.31)]]
    glass_study("windshield",front,(0,.02,1.29),(.74,2.12,2.19))
    for sign in [-1,1]:
        # Side profile narrows toward the rear behind the rear door frame.
        contours=[(.0,.115,.290),(-.12,.112,.254),(-.23,.109,.177),(-.275,.109,.128)]
        rings=[[(sign*(.041*(z-.11)/.18-.03*y),y,z) for z in [low,(low+high)/2,high]]
               for y,low,high in contours]
        glass_study(f"quarter-glass-{'left' if sign<0 else 'right'}",
                    rings,(0,-.136,.174),(sign*.58,-.34,.34))


def liftgate():
    study = Study("liftgate", (0,-.23,1.49))
    paint=study.material("Metallic blue",(.020,.110,.235),.29,.48)
    trim=study.material("Inner trim and rubber",(.022,.026,.031),.54)
    glass=study.material("Heated rear glass",(.08,.12,.16),.15,opacity=.23)
    metal=study.material("Hinge and latch metal",(.37,.40,.43),.3,.67)
    bottom=[]
    for z,w,y,sweep in [(.746,.50,.572,.085),(.768,.575,.588,.088),(.84,.627,.605,.083),
                         (.945,.645,.585,.071),(1.008,.652,.572,.069),
                         (1.06,.659,.511,.066),(1.11,.667,.323,.063),(1.15,.66,.230,.055)]:
        bottom.append([(w*i/13,y-sweep*(i/13)**2,z-.018*(i/13)**2) for i in range(-13,14)])
    skin=study.loft("Outer stamped liftgate skin",bottom,paint,thickness=.0011)
    inner=[[(x*.968,y-.085,z+.017) for x,y,z in row] for row in bottom]
    study.loft("Inner liftgate pressing",inner,paint,thickness=.0015)
    for index,name in [(0,"Left shut face"),(-1,"Right shut face")]:
        study.loft(name,[[row[index] for row in bottom],[row[index] for row in inner]],paint,
                   thickness=.002)
    study.loft("Lower folded hem",[bottom[0],inner[0]],paint,thickness=.0018)
    rear=rear_glass_profile()
    for edge,label in [(0,"Left frame"),(-1,"Right frame")]:
        rail=[]
        for row in rear:
            x,y,z=row[edge]
            sign=1 if x>0 else -1
            rail.append([(x-.009*sign,y+.003,z),(x+.043*sign,y+.002,z+.01),
                         (x+.040*sign,y-.048,z+.004),(x-.010*sign,y-.032,z)])
        study.loft(label,rail,paint,wrap=True,cap=True,bevel=.003)
    study.loft("Heated rear window",rear,glass,thickness=.0045)
    for row in rear[1:4]:
        study.rod("Heated glass element",[(x,y-.003,z) for x,y,z in row],.00065,trim)
    study.loft("Spoiler and glass top header",[
        [(i*.059,-.26,1.512-.012*(i/9)**2) for i in range(-9,10)],
        [(i*.065,-.14,1.524-.018*(i/9)**2) for i in range(-9,10)],
        [(i*.065,-.11,1.501-.018*(i/9)**2) for i in range(-9,10)],
        [(i*.059,-.26,1.512-.012*(i/9)**2) for i in range(-9,10)]],paint,thickness=.003)
    study.rod("Wiper arm and blade",[(-.22,.225,1.184),(-.15,.236,1.175),
                                    (.03,.242,1.177),(.26,.223,1.182)],.007,trim)
    for side in [-1,1]:
        x=side*.382
        study.rod("Hinge barrel",[(x-.024,-.225,1.484),(x+.025,-.225,1.484)],.016,metal)
        lamp_parts(study,side,True,(0,.483,0))
    study.rod("Latch lower striker",[(-.019,.48,.772),(-.019,.49,.79),
                                     (.019,.49,.79),(.019,.48,.772)],.005,metal)
    lo=[[(x*.91,y-.105,z+.034) for x,y,z in row] for row in bottom[:5]]
    study.loft("Liftgate inner cabin trim",lo,trim,thickness=.018,bevel=.007)
    study.save((0,.22,1.14),[("exterior",(.72,2.38,1.92)),("interior",(-.73,-1.90,1.92))],
               {"hinge_test_degrees":30,"skin_test_point_travel_m":study.verify_rotation(skin)})


def bumper():
    study=Study("rear-bumper")
    paint=study.material("Metallic blue",(.02,.11,.235),.29,.48)
    graphite=study.material("Bumper insert",(.041,.045,.054),.44)
    rubber=study.material("Energy absorber",(.018,.02,.025),.82)
    red=study.material("Retroreflector",(.41,.016,.025),.24)

    def fascia(z,w,projection):
        return [(w*i/24,projection-.24*(abs(i)/24)**3,z-.023*(i/24)**2)
                for i in range(-24,25)]

    panel=[fascia(z,w,y) for z,w,y in [(.30,.84,.09),(.37,.88,.14),(.48,.899,.177),
                                        (.565,.914,.187),(.62,.918,.177),(.703,.894,.151),
                                        (.74,.849,.129)]]
    study.loft("Painted molded bumper cover",panel,paint,thickness=.0035,bevel=.002)
    study.loft("Energy absorbing beam",[
        [(x*.90,y-.108,z+.020) for x,y,z in panel[i]] for i in [2,3,4]],rubber,
        thickness=.041,bevel=.010)
    study.loft("Lower diffuser insert", [fascia(z,w,y) for z,w,y in [
        (.244,.805,.045),(.270,.83,.09),(.308,.84,.125),(.368,.855,.147)]],
        graphite,thickness=.007,bevel=.004)
    for side in [-1,1]:
        study.rod("Rear reflector",[(side*x,.184-.24*(x/.906)**3,.486)
                                    for x in [.45,.55,.65,.75]],.010,red)
        for x in [.27,.68]:
            y=.191-.24*(x/.914)**3
            study.rod("Parking sensor plug",[(side*x,y-.008,.558),(side*x,y+.003,.558)],.008,graphite)
    study.save((0,.03,.49),[("exterior",(1.27,2.55,1.26)),("interior",(-1.25,-2.36,1.32))])


BUILDERS = {"wheel":wheel,"rear-stops":lambda: (lamp_pair(-1),lamp_pair(1)),
            "glazing":glazing,"liftgate":liftgate,"rear-bumper":bumper}
for key in sys.argv[sys.argv.index("--")+2:] or BUILDERS:
    BUILDERS[key]()
