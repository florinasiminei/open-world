"""Split the fitted Q3 shell into independently mounted exterior panels."""

import bpy


def reparent(obj, mount):
    world = obj.matrix_world.copy()
    obj.parent = mount
    obj.matrix_world = world


def split_upper_shell(asset, make_mount):
    surface = bpy.data.objects["Body upper shell"]
    bpy.context.view_layer.update()
    points = [surface.matrix_world @ vertex.co for vertex in surface.data.vertices]
    stride = 9
    regions = {name: [] for name in ("BodyCore", "Hood", "Fender_L", "Fender_R", "Quarter_L", "Quarter_R")}
    for polygon in surface.data.polygons:
        index = min(polygon.vertices)
        row, column = divmod(index, stride)
        station = (points[row*stride+4].y + points[(row+1)*stride+4].y) * .5
        if station >= 1.19 and 1 <= column <= 6:
            name = "Hood"
        elif column in (0, 7) and (station >= .85 or station <= -1.12):
            name = ("Fender" if station >= .85 else "Quarter") + ("_L" if column == 0 else "_R")
        else:
            name = "BodyCore"
        regions[name].append(tuple(polygon.vertices))

    mounts = {name: make_mount(name) for name in regions}
    hood = mounts["Hood"]
    hood.location = (0, 1.19, 1.05)
    bpy.context.view_layer.update()
    for name, faces in regions.items():
        if not faces:
            raise RuntimeError(f"No surface faces allocated to {name}")
        select = sorted({index for face in faces for index in face})
        remap = {index: i for i, index in enumerate(select)}
        coords = [points[index].copy() for index in select]
        if name == "Hood":
            # Shrink the outline about its center to leave a narrow reveal.
            low, high = min(p.y for p in coords), max(p.y for p in coords)
            center = (low+high)*.5
            for point in coords:
                point.x *= .996
                point.y = center + (point.y-center)*.993
        inverse = mounts[name].matrix_world.inverted()
        data = bpy.data.meshes.new(f"{name}_surface")
        data.from_pydata([inverse @ p for p in coords], [],
                         [tuple(remap[index] for index in face) for face in faces])
        obj = bpy.data.objects.new(f"{name}_surface", data)
        asset.objects.link(obj)
        obj.parent = mounts[name]
        data.materials.append(surface.data.materials[0])
        for polygon in data.polygons:
            polygon.use_smooth = True
        if name == "Hood":
            uv = data.uv_layers.new(name="PanelUV")
            for loop in data.loops:
                p = coords[loop.vertex_index]
                uv.data[loop.index].uv = (p.x * 48.0, p.y * 48.0)
            depth = obj.modifiers.new("Hood panel thickness", "SOLIDIFY")
            depth.thickness = .002
            depth.offset = -1

    bpy.data.objects.remove(surface, do_unlink=True)
    for side in ("L", "R"):
        reparent(bpy.data.objects[f"FrontFender_{side}_skin"], mounts[f"Fender_{side}"])
        reparent(bpy.data.objects[f"RearQuarter_{side}_skin"], mounts[f"Quarter_{side}"])
    return mounts


def export_local_part(mount, output, alternate_material=None):
    """Export a panel with its mounting datum at the local origin."""
    roots = list(mount.children)
    temporary = bpy.data.objects.new("Part", None)
    bpy.context.scene.collection.objects.link(temporary)
    copies = []
    try:
        bpy.ops.object.select_all(action="DESELECT")
        temporary.select_set(True)
        for original in roots:
            obj = original.copy()
            obj.data = original.data.copy()
            bpy.context.scene.collection.objects.link(obj)
            obj.parent = temporary
            obj.matrix_parent_inverse.identity()
            obj.matrix_basis = original.matrix_local.copy()
            if alternate_material:
                obj.data.materials.clear()
                obj.data.materials.append(alternate_material)
            obj.select_set(True)
            copies.append(obj)
        bpy.context.view_layer.objects.active = temporary
        bpy.ops.export_scene.gltf(filepath=str(output), export_format="GLB",
                                  use_selection=True, export_animations=False)
    finally:
        for obj in copies:
            data = obj.data
            bpy.data.objects.remove(obj, do_unlink=True)
            if data.users == 0:
                bpy.data.meshes.remove(data)
        bpy.data.objects.remove(temporary, do_unlink=True)
