"""Fit the glazing details and light the assembled vehicle for inspection."""

import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree


def refine_door_reveal(parts, frame):
    rings = 20
    if len(frame.data.vertices) != rings * 5:
        raise RuntimeError("Door study frame no longer has the expected five rings")
    outline = [vertex.co.copy() for vertex in frame.data.vertices[:rings]]
    for obj in parts:
        if obj == frame:
            vertices = obj.data.vertices[rings:rings*3]
        elif obj.name.startswith("Window run channel"):
            vertices = obj.data.vertices
        elif obj.name.startswith("Curved sliding side glass"):
            vertices = obj.data.vertices[:rings]
        else:
            continue
        # The window and seal follow the same rebate, retaining the study topology.
        for i, vertex in enumerate(vertices):
            edge = outline[i % rings]
            vertex.co.y += (edge.y - vertex.co.y) * .55
            vertex.co.z += (edge.z - vertex.co.z) * .55
        obj.data.update()


def fit_window_materials(frame, parts, rubber):
    rubber.node_tree.nodes["Principled BSDF"].inputs["Specular IOR Level"].default_value = .18
    for index in range(len(frame.data.materials)):
        frame.data.materials[index] = rubber
    for obj in parts:
        if not obj.name.startswith("Curved sliding side glass"):
            continue
        for mat in obj.data.materials:
            shader = mat.node_tree.nodes["Principled BSDF"]
            shader.inputs["Base Color"].default_value = (.020,.034,.044,1)
            shader.inputs["Roughness"].default_value = .10
            shader.inputs["Alpha"].default_value = .34


def seat_hatch_fittings(tail):
    bpy.context.view_layer.update()
    depsgraph = bpy.context.evaluated_depsgraph_get()
    skin = next(obj for obj in tail.children if obj.name.startswith("liftgate_Outer stamped"))
    evaluated = skin.evaluated_get(depsgraph)
    mesh = evaluated.to_mesh()
    try:
        tree = BVHTree.FromPolygons(
            [evaluated.matrix_world @ vertex.co for vertex in mesh.vertices],
            [tuple(face.vertices) for face in mesh.polygons])
    finally:
        evaluated.to_mesh_clear()

    def surface_y(x, z):
        point, _, _, _ = tree.ray_cast(Vector((x,-3,z)), Vector((0,1,0)), 1.5)
        if point is None:
            raise RuntimeError(f"No hatch contact at x={x:.4f}, z={z:.4f}")
        return point.y

    for obj in tail.children:
        if obj.name.startswith("Four-ring badge"):
            transform = obj.matrix_world.copy()
            inverse = transform.inverted()
            for spline in obj.data.splines:
                for control in spline.points:
                    point = transform @ Vector(control.co[:3])
                    point.y = surface_y(point.x, point.z)-.005
                    control.co = (*(inverse @ point),1)
        elif obj.name.startswith("Rear plate recess"):
            transform = obj.matrix_world.copy()
            inverse = transform.inverted()
            y = surface_y(0, .897)
            for vertex in obj.data.vertices:
                point = transform @ vertex.co
                point.y += y - .012 - (-2.276)
                vertex.co = inverse @ point
            obj.data.update()


def tune_studio(scene):
    world = scene.world.node_tree.nodes["Background"]
    world.inputs[0].default_value = (.17,.23,.31,1)
    world.inputs[1].default_value = .43
    for name, energy, color in (
            ("Main softbox",740,(1.0,.90,.78)), ("Front strip",650,(.80,.89,1.0)),
            ("Rear edge",380,(.76,.86,1.0)), ("Side fill",650,(.88,.94,1.0))):
        light = bpy.data.lights[name]
        light.energy = energy
        light.color = color
    mat = bpy.data.objects["Studio floor"].data.materials[0]
    nodes = mat.node_tree.nodes
    links = mat.node_tree.links
    shader = nodes["Principled BSDF"]
    shader.inputs["Roughness"].default_value = .91
    coordinates = nodes.new("ShaderNodeTexCoord")
    grain = nodes.new("ShaderNodeTexNoise")
    grain.inputs["Scale"].default_value = 72.0
    grain.inputs["Detail"].default_value = 2.0
    links.new(coordinates.outputs["Object"], grain.inputs["Vector"])
    ramp = nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].color = (.037,.041,.046,1)
    ramp.color_ramp.elements[1].color = (.118,.123,.127,1)
    links.new(grain.outputs["Fac"], ramp.inputs["Fac"])
    links.new(ramp.outputs["Color"], shader.inputs["Base Color"])
    bump = nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = .25
    bump.inputs["Distance"].default_value = .0015
    links.new(grain.outputs["Fac"], bump.inputs["Height"])
    links.new(bump.outputs["Normal"], shader.inputs["Normal"])
