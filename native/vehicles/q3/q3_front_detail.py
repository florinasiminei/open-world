"""Editable front-end components registered to one Q3 F3 front surface."""

import math

import bpy


def build_front(asset, root):
    prefixes = (
        "Curved Singleframe grille insert", "Octagonal grille surround", "Grille satin vertical vane",
        "Grille depth louvre", "Lower splitter", "Front lower intake", "Angular front lamp housing",
        "Front light gasket", "Front light signature", "LED chevron", "Front DRL lower",
        "Corner intake", "Four-ring badge", "Front bumper support",
    )
    for obj in list(root.children):
        if obj.name.startswith(prefixes):
            bpy.data.objects.remove(obj, do_unlink=True)

    def material(name, color, roughness, metallic=0, opacity=1, emission=0):
        mat = bpy.data.materials.new(name)
        mat.use_nodes = True
        mat.diffuse_color = (*color, opacity)
        shader = mat.node_tree.nodes["Principled BSDF"]
        shader.inputs["Base Color"].default_value = (*color, 1)
        shader.inputs["Roughness"].default_value = roughness
        shader.inputs["Metallic"].default_value = metallic
        shader.inputs["Alpha"].default_value = opacity
        shader.inputs["Emission Color"].default_value = (*color, 1)
        shader.inputs["Emission Strength"].default_value = emission
        return mat

    aluminium = material("Singleframe and intake satin aluminium", (.44, .47, .50), .29, .72)
    dark = material("Recessed bumper and grille black", (.012, .015, .019), .39)
    ribs = material("Grille satin blades", (.078, .087, .095), .31, .54)
    gasket = material("Headlamp EPDM gasket", (.009, .011, .015), .56)
    optics = material("Headlamp projector surround", (.075, .094, .117), .20, .58)
    lens = material("Clear headlamp polycarbonate", (.67, .81, .94), .12, opacity=.18)
    drl = material("Cool white daytime light guide", (.72, .87, 1), .26, emission=1.35)
    projector = material("LED projector optic", (.38, .51, .65), .16, .43)
    paint = bpy.data.materials["Blue metallic lacquer"]

    def link(name, data, mat, parent):
        obj = bpy.data.objects.new(name, data)
        asset.objects.link(obj)
        obj.parent = parent
        data.materials.append(mat)
        return obj

    def point(x, z, depth=0):
        return x, 2.236 - .26 * (abs(x) / .731) ** 1.65 + depth*.72, z

    def mesh(name, verts, faces, mat, parent):
        data = bpy.data.meshes.new(name)
        data.from_pydata(verts, [], faces)
        data.update()
        return link(name, data, mat, parent)

    def contour(name, outline, depths, mat, parent, scale=1, closed_face=False):
        cx = sum(x for x, _ in outline) / len(outline)
        cz = sum(z for _, z in outline) / len(outline)
        vertices = [point(cx + (x-cx)*scale*s, cz + (z-cz)*scale*s, depth)
                    for depth, s in depths for x, z in outline]
        n = len(outline)
        faces = [(row*n+i, row*n+(i+1)%n, (row+1)*n+(i+1)%n, (row+1)*n+i)
                 for row in range(len(depths)-1) for i in range(n)]
        if closed_face:
            faces.append(tuple(range(len(vertices)-n, len(vertices))))
        return mesh(name, vertices, faces, mat, parent)

    def tube(name, path, thickness, mat, parent, cyclic=False):
        curve = bpy.data.curves.new(name, "CURVE")
        curve.dimensions = "3D"
        curve.resolution_u = 1
        curve.bevel_depth = thickness
        curve.bevel_resolution = 2
        spline = curve.splines.new("POLY")
        spline.points.add(len(path)-1)
        for control, coord in zip(spline.points, path):
            control.co = (*coord, 1)
        spline.use_cyclic_u = cyclic
        return link(name, curve, mat, parent)

    bumper = bpy.data.objects.new("FrontBumperAssembly", None)
    asset.objects.link(bumper)
    bumper.parent = root
    for obj in list(root.children):
        if obj.name.startswith(("Front plate", "European plate band", "Registration lettering")):
            world = obj.matrix_world.copy()
            obj.parent = bumper
            obj.matrix_world = world

    # The painted fascia backs the pockets continuously up to the fender
    # returns. All bright trim sits on the same curved fit surface.
    stations = ((.319,.734),(.352,.774),(.424,.815),(.535,.846),
                (.659,.867),(.792,.881),(.882,.885),(.931,.874))
    stride = 41
    vertices = [point(w*i/20, z+(.040*abs(i/20)**2 if z>.79 else 0), .008)
                for z,w in stations for i in range(-20,21)]
    faces = [(i,i+1,i+stride+1,i+stride) for i in range((len(stations)-1)*stride)
             if i%stride != stride-1]
    fascia = mesh("Continuous painted bumper fascia", vertices, faces, paint, bumper)
    for polygon in fascia.data.polygons:
        polygon.use_smooth = True
    for sign, side in ((-1,"L"),(1,"R")):
        # Return the front fascia around the nose to the fender shut line.
        rows = []
        for z, width in stations:
            edge_z = z + (.04 if z > .79 else 0)
            edge = point(sign*width, edge_z, .008)
            aft_x = sign * (.845 + .035*min(1.0, max(0.0, (z-.34)/.29)))
            aft_y = 1.775 + .035*min(1.0, max(0.0, (z-.35)/.45))
            rows.extend((edge, ((edge[0]+aft_x)*.5, (edge[1]+aft_y)*.5, edge_z), (aft_x,aft_y,edge_z)))
        bridge_faces = [(i,i+1,i+4,i+3) for i in range(len(rows)-3) if i%3 < 2]
        bridge = mesh(f"Painted bumper return_{side}", rows, bridge_faces, paint, bumper)
        for polygon in bridge.data.polygons:
            polygon.use_smooth = True

    grille = bpy.data.objects.new("Singleframe", None)
    asset.objects.link(grille)
    grille.parent = root
    boundary = [(0.427,.927), (.552,.789), (.490,.508), (.405,.455),
                (-.405,.455), (-.490,.508), (-.552,.789), (-.427,.927)]
    contour("Recessed grille throat", boundary, ((.011, .91), (.048, 1)), dark, grille)
    contour("Singleframe aluminium profile", boundary,
            ((.038,1.028),(.051,1.013),(.055,.988),(.041,.972)), aluminium, grille)
    widths = ((.467,.407),(.511,.482),(.789,.541),(.916,.432),(.923,.424))

    def grille_width(z):
        for (lo, a), (hi, b) in zip(widths, widths[1:]):
            if z <= hi:
                return a+(b-a)*max(0.0, (z-lo)/(hi-lo))
        return widths[-1][1]

    levels = sorted({z for z, _ in widths} | {0.467 + i*.027 for i in range(17)})
    surface = [point(grille_width(z)*i/8, z, .036) for z in levels for i in range(-8,9)]
    faces = [(i,i+1,i+18,i+17) for i in range((len(levels)-1)*17) if i%17 != 16]
    mesh("Black grille backing", surface, faces, dark, grille)
    for index in range(8):
        u = (index-3.5)/4.3
        tube(f"Upright blade {index+1}",
             [point(u*grille_width(z),z,.063) for z in (.472,.511,.655,.789,.909)], .0048, ribs, grille)
    for z in (.513,.571,.629,.687,.745,.803,.861,.906):
        width = grille_width(z)
        tube("Recessed horizontal slat", [point(width*i/12,z,.051) for i in range(-12,13)],
             .0037, dark, grille)
    for index in range(4):
        tube("Four-ring emblem",
             [point((index-1.5)*.045 + .028*math.cos(a),.842 + .028*math.sin(a),.078)
              for a in (i*math.tau/32 for i in range(32))], .0031, aluminium, grille, True)

    for sign, side in ((-1,"L"),(1,"R")):
        lamp = bpy.data.objects.new(f"HeadlampAssembly_{side}",None)
        asset.objects.link(lamp)
        lamp.parent = root
        outline = [(sign*x,z) for x,z in (
            (.528,.921),(.628,.933),(.799,.970),(.885,.974),(.869,.920),
            (.821,.865),(.772,.868),(.698,.893),(.564,.902),
        )]
        contour("Painted lamp recess", outline, ((.009,1.04),(.020,1.11),(.046,1.04)), paint, lamp)
        contour("Perimeter gasket", outline, ((.032,1.04),(.052,1.01),(.052,.95)), gasket, lamp)
        contour("Molded housing and black backing", outline, ((.030,.95),(.039,.94)), dark, lamp, closed_face=True)
        for index, (x,z) in enumerate(((.669,.919),(.719,.923),(.767,.938),(.809,.941))):
            profile = [(sign*(x+.021*math.cos(a)), z+.010*math.sin(a)) for a in (
                i*math.tau/16 for i in range(16))]
            contour(f"Reflector module {index+1}", profile, ((.043,1),(.058,.54)), optics, lamp, closed_face=True)
            contour(f"Projector optic {index+1}", profile, ((.058,.44),(.062,.36)), projector, lamp, closed_face=True)
        tube("Upper LED light guide",
             [point(sign*x,z,.070) for x,z in ((.548,.918),(.658,.928),(.810,.959),(.864,.966))],
             .0030,drl,lamp)
        for offset in (0,.021,.042):
            tube("Matrix DRL chevron", [point(sign*(x+offset),z,.071) for x,z in (
                (.804,.928),(.829,.912),(.803,.880))],.0028,drl,lamp)
        tube("Lower LED light guide",
             [point(sign*x,z,.069) for x,z in ((.553,.907),(.690,.900),(.763,.880),(.790,.879))],
             .0025,drl,lamp)
        contour("Clear shaped outer lens",outline,((.055,.99),(.080,.94),(.083,.65)),
                lens,lamp,closed_face=True)

        inlet = [(sign*x,z) for x,z in (
            (.564,.465),(.611,.625),(.690,.621),(.760,.539),(.744,.443),(.621,.427))]
        contour(f"Outer intake housing_{side}",inlet,((.016,1.0),(.052,.84)),dark,bumper,closed_face=True)
        contour(f"S line intake frame_{side}",inlet,((.047,1.025),(.069,.95),(.062,.86)),aluminium,bumper)
        for z in (.475,.513,.550):
            tube("Intake horizontal slat",[point(sign*x,z,.061) for x in (.619,.662,.701)],
                 .0032,ribs,bumper)

    lower = [(-.756,.360),(-.658,.417),(.658,.417),(.756,.360),(.721,.315),(-.721,.315)]
    contour("Lower black bumper insert",lower,((.008,1),(.054,.97)),dark,bumper,closed_face=True)
    tube("Lower splitter edge",[point(i*.073,.329,.066) for i in range(-10,11)],.013,gasket,bumper)
