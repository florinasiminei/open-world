"""Reusable metallic-roughness materials for the editable vehicle assembly."""

import math

import bpy


def build_materials(paint):
    def material(name, color, roughness, metallic=0, opacity=1, coat=0):
        mat = bpy.data.materials.new(name)
        mat.use_nodes = True
        mat.diffuse_color = (*color, opacity)
        shader = mat.node_tree.nodes["Principled BSDF"]
        shader.inputs["Base Color"].default_value = (*color, 1)
        shader.inputs["Roughness"].default_value = roughness
        shader.inputs["Metallic"].default_value = metallic
        shader.inputs["Alpha"].default_value = opacity
        shader.inputs["Coat Weight"].default_value = coat
        shader.inputs["Coat Roughness"].default_value = .22
        return mat

    materials = {
        "paint": paint,
        "glass": bpy.data.materials["Tinted glass"],
        "rubber": material("Automotive rubber", (.014,.016,.019), .78),
        "chrome": material("Polished automotive chrome", (.63,.66,.68), .18, .92),
        "plastic": material("Textured interior plastic", (.027,.031,.036), .60),
        "leather": material("Charcoal automotive leather", (.038,.032,.029), .55),
        "carbon_fiber": material("Carbon fiber clearcoat", (.065,.074,.082), .33, .25, coat=.32),
    }
    for role, mat in materials.items():
        mat["material_role"] = role
        mat.use_fake_user = True

    carbon = materials["carbon_fiber"]
    # Store a small seamless twill tile as image data so glTF can carry it.
    size = 128
    image = bpy.data.images.new("Carbon fiber 2x2 twill", size, size, alpha=False)
    pixels = []
    for y in range(size):
        for x in range(size):
            u, v = x / 16.0, y / 16.0
            warp = (int(u) - int(v)) % 4 < 2
            thread = 0.5 + 0.5 * math.cos(math.tau * (u if warp else v))
            intensity = .09 + (.10 if warp else .065) * thread
            pixels.extend((intensity*.89, intensity*.95, intensity, 1))
    image.pixels[:] = pixels
    image.pack()
    texture = carbon.node_tree.nodes.new("ShaderNodeTexImage")
    texture.image = image
    carbon.node_tree.links.new(texture.outputs["Color"], carbon.node_tree.nodes["Principled BSDF"].inputs["Base Color"])
    return materials
