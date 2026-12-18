"""One-handed survival matter converter. Writes only beside this script.

matter_converter_test.png is the mine beam: lumps travel toward the tool.
matter_converter_test_place.png is the place beam: lumps travel out toward the block.
"""
import math
import os

import bpy
from mathutils import Vector

DUMP = os.path.abspath(os.path.dirname(__file__))
BLEND_PATH = os.path.join(DUMP, "matter_converter_test.blend")
PNG_PATH = os.path.join(DUMP, "matter_converter_test.png")
PLACE_PNG_PATH = os.path.join(DUMP, "matter_converter_test_place.png")

HOUSING = (0.22, 0.24, 0.27)
METAL = (0.70, 0.74, 0.76)
GRIP = (0.08, 0.09, 0.10)
REGOLITH = (0.55, 0.52, 0.48)
PLASMA = (0.40, 0.86, 1.00)
CORE = (0.90, 0.98, 1.00)


def set_input(node, names, value):
    for name in names:
        socket = node.inputs.get(name)
        if socket is not None:
            socket.default_value = value
            return
    raise KeyError(names)


def principled(name, color, roughness, metallic, specular=0.0, emission=None, emission_strength=0.0):
    material = bpy.data.materials.new(name)
    material.use_nodes = True
    bsdf = material.node_tree.nodes.get("Principled BSDF")
    set_input(bsdf, ("Base Color",), (*color, 1.0))
    set_input(bsdf, ("Roughness",), roughness)
    set_input(bsdf, ("Metallic",), metallic)
    set_input(bsdf, ("Specular IOR Level", "Specular"), specular)
    if emission is not None:
        set_input(bsdf, ("Emission Color", "Emission"), (*emission, 1.0))
        set_input(bsdf, ("Emission Strength",), emission_strength)
    return material


def worn_housing():
    material = bpy.data.materials.new("Housing")
    material.use_nodes = True
    nodes = material.node_tree.nodes
    links = material.node_tree.links
    bsdf = nodes.get("Principled BSDF")
    noise = nodes.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = 22.0
    noise.inputs["Detail"].default_value = 6.0
    noise.inputs["Roughness"].default_value = 0.55
    ramp = nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].position = 0.35
    ramp.color_ramp.elements[0].color = (0.14, 0.15, 0.17, 1.0)
    ramp.color_ramp.elements[1].position = 0.75
    ramp.color_ramp.elements[1].color = (*HOUSING, 1.0)
    rough = nodes.new("ShaderNodeMapRange")
    rough.inputs["From Min"].default_value = 0.15
    rough.inputs["From Max"].default_value = 0.85
    rough.inputs["To Min"].default_value = 0.48
    rough.inputs["To Max"].default_value = 0.82
    links.new(noise.outputs["Fac"], ramp.inputs["Fac"])
    links.new(ramp.outputs["Color"], bsdf.inputs["Base Color"])
    links.new(noise.outputs["Fac"], rough.inputs["Value"])
    links.new(rough.outputs["Result"], bsdf.inputs["Roughness"])
    set_input(bsdf, ("Metallic",), 0.18)
    set_input(bsdf, ("Specular IOR Level", "Specular"), 0.12)
    return material


def regolith_material(shade):
    color = tuple(channel * shade for channel in REGOLITH)
    return principled(f"Regolith_{shade:.2f}", color, 0.96, 0.0, 0.0)


def add_cube(name, location, dimensions, material, bevel=0.0):
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=location)
    obj = bpy.context.active_object
    obj.name = name
    obj.dimensions = dimensions
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    obj.data.materials.append(material)
    if bevel > 0.0:
        modifier = obj.modifiers.new("Bevel", "BEVEL")
        modifier.width = bevel
        modifier.segments = 2
        modifier.affect = "EDGES"
    return obj


def add_cylinder(name, location, radius, depth, rotation, material, vertices=24):
    bpy.ops.mesh.primitive_cylinder_add(
        vertices=vertices,
        radius=radius,
        depth=depth,
        location=location,
        rotation=rotation,
    )
    obj = bpy.context.active_object
    obj.name = name
    obj.data.materials.append(material)
    return obj


def add_sphere(name, location, radius, material):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=16, ring_count=8, radius=radius, location=location)
    obj = bpy.context.active_object
    obj.name = name
    obj.data.materials.append(material)
    return obj


def add_torus(name, location, rotation, major, minor, material):
    bpy.ops.mesh.primitive_torus_add(
        major_radius=major,
        minor_radius=minor,
        major_segments=24,
        minor_segments=8,
        location=location,
        rotation=rotation,
    )
    obj = bpy.context.active_object
    obj.name = name
    obj.data.materials.append(material)
    return obj


def link_curve(name, curve, material):
    obj = bpy.data.objects.new(name, curve)
    bpy.context.scene.collection.objects.link(obj)
    if material is not None:
        obj.data.materials.append(material)
    return obj


def beam_wander(along, phase):
    """Small sideways drift so the stream is not a straight rod. along is 0 at the muzzle."""
    side = math.sin(along * 8.5 + phase) * 0.007 * (0.25 + along)
    lift = math.sin(along * 5.5 + phase * 1.4) * 0.004
    return side, lift


def stream_material(name, color, strength):
    material = principled(name, color, 0.35, 0.0, 0.0, color, strength)
    nodes = material.node_tree.nodes
    links = material.node_tree.links
    bsdf = nodes.get("Principled BSDF")
    noise = nodes.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = 9.0
    noise.inputs["Detail"].default_value = 4.0
    spread = nodes.new("ShaderNodeMapRange")
    spread.inputs["From Min"].default_value = 0.2
    spread.inputs["From Max"].default_value = 0.85
    spread.inputs["To Min"].default_value = strength * 0.45
    spread.inputs["To Max"].default_value = strength
    links.new(noise.outputs["Fac"], spread.inputs["Value"])
    links.new(spread.outputs["Result"], bsdf.inputs["Emission Strength"])
    return material


def make_stream(name, radius, material, phase):
    """Nearly even tube with a wobble in thickness and path. Not a cone."""
    curve = bpy.data.curves.new(name, "CURVE")
    curve.dimensions = "3D"
    curve.bevel_depth = radius
    curve.bevel_resolution = 3
    curve.resolution_u = 6
    curve.use_fill_caps = True
    spline = curve.splines.new("POLY")
    count = 20
    spline.points.add(count - 1)
    start = 0.31
    length = 0.72
    for index in range(count):
        along = index / (count - 1)
        side, lift = beam_wander(along, phase)
        spline.points[index].co = (start + along * length, side, 0.086 + lift, 1.0)
    taper_curve = bpy.data.curves.new(name + "Taper", "CURVE")
    taper_curve.dimensions = "3D"
    taper_spline = taper_curve.splines.new("POLY")
    steps = 10
    taper_spline.points.add(steps - 1)
    for index in range(steps):
        along = index / (steps - 1)
        thickness = 0.92 + 0.18 * math.sin(along * 16.0 + phase)
        taper_spline.points[index].co = (along, thickness, 0.0, 1.0)
    taper = link_curve(name + "Taper", taper_curve, None)
    taper.hide_render = True
    taper.hide_set(True)
    curve.taper_object = taper
    return link_curve(name, curve, material), taper


def make_lumps(name, material, toward_tool):
    """A bright head and a tail behind it. The head points the way the matter is traveling."""
    made = []
    for index, along in enumerate((0.14, 0.30, 0.46, 0.62, 0.78, 0.92)):
        side, lift = beam_wander(along, 0.6)
        x = 0.36 + along * 0.62
        z = 0.086 + lift
        if toward_tool:
            tip_x = -1.0
            size = 0.010 + 0.006 * (1.0 - along)
            spin = math.radians(-90.0)
        else:
            tip_x = 1.0
            size = 0.010 + 0.006 * along
            spin = math.radians(90.0)
        head = add_sphere(f"{name}Head{index}", (x, side, z), size, material)
        tail = add_cone(
            f"{name}Tail{index}",
            (x - tip_x * size * 1.35, side, z),
            size * 0.85,
            size * 0.12,
            size * 3.2,
            (0.0, spin, 0.0),
            material,
        )
        made.extend((head, tail))
    return made


def add_cone(name, location, radius_start, radius_end, depth, rotation, material):
    bpy.ops.mesh.primitive_cone_add(
        vertices=16,
        radius1=radius_start,
        radius2=radius_end,
        depth=depth,
        location=location,
        rotation=rotation,
    )
    obj = bpy.context.active_object
    obj.name = name
    obj.data.materials.append(material)
    return obj


def new_collection(name):
    collection = bpy.data.collections.new(name)
    bpy.context.scene.collection.children.link(collection)
    return collection


def move_to_collection(obj, collection):
    for owner in list(obj.users_collection):
        owner.objects.unlink(obj)
    collection.objects.link(obj)


def pistol_grip(grip_mat, dark):
    """Curved one-hand grip: palm swell, finger grooves, pommel. Bottom sits on z = 0."""
    curve = bpy.data.curves.new("GripPath", "CURVE")
    curve.dimensions = "3D"
    curve.resolution_u = 16
    curve.bevel_depth = 0.018
    curve.bevel_resolution = 6
    curve.use_fill_caps = True
    spline = curve.splines.new("BEZIER")
    spline.bezier_points.add(3)
    points = spline.bezier_points
    coords = (
        (0.058, 0.0, 0.078),
        (0.028, 0.0, 0.052),
        (-0.002, 0.0, 0.030),
        (-0.020, 0.0, 0.012),
    )
    for point, co in zip(points, coords):
        point.co = co
        point.handle_left_type = "AUTO"
        point.handle_right_type = "AUTO"
    grip_obj = link_curve("Grip", curve, grip_mat)
    grip_obj.scale = (1.0, 1.15, 1.0)
    bpy.context.view_layer.objects.active = grip_obj
    grip_obj.select_set(True)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    parts = [grip_obj]
    parts.append(add_sphere("Pommel", (-0.022, 0.0, 0.010), 0.016, dark))
    parts[-1].scale = (1.05, 1.25, 0.72)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    for index, height in enumerate((0.046, 0.032, 0.018)):
        groove = add_torus(
            f"FingerGroove{index}",
            (0.026 - index * 0.012, 0.0, height),
            (math.radians(78.0), 0.0, math.radians(18.0)),
            0.016,
            0.0032,
            dark,
        )
        parts.append(groove)
    return parts


def keep_previous_blend(path: str) -> None:
    """Move the current blend aside as path + '.old'. Blender's .blend1 copies stay off."""
    bpy.context.preferences.filepaths.save_version = 0
    if not os.path.isfile(path):
        return
    previous = path + ".old"
    if os.path.isfile(previous):
        os.remove(previous)
    os.replace(path, previous)


def look_at(obj, target):
    direction = Vector(target) - obj.location
    obj.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()


def build():
    bpy.ops.wm.read_factory_settings(use_empty=True)

    housing = worn_housing()
    metal = principled("BodyMetal", METAL, 0.42, 0.78, 0.22)
    grip_mat = principled("Grip", GRIP, 0.88, 0.0, 0.0)
    dark = principled("DarkMetal", (0.10, 0.11, 0.12), 0.46, 0.55, 0.12)
    plasma = stream_material("Plasma", PLASMA, 5.0)
    core = stream_material("PlasmaCore", CORE, 11.0)
    lump_mat = stream_material("Lump", PLASMA, 16.0)

    tool = bpy.data.objects.new("MatterConverter", None)
    bpy.context.scene.collection.objects.link(tool)
    tool.location = (0.0, 0.0, 0.0)

    along = (0.0, math.radians(90.0), 0.0)
    parts = pistol_grip(grip_mat, dark)
    parts.append(add_cube("Body", (0.145, 0.0, 0.092), (0.175, 0.050, 0.046), housing, 0.006))
    parts.append(add_cube("TopSpine", (0.145, 0.0, 0.118), (0.150, 0.016, 0.010), metal, 0.0015))
    parts.append(add_cube("SidePlate", (0.150, 0.027, 0.090), (0.120, 0.006, 0.030), metal, 0.001))
    parts.append(add_cube("ChargeWindow", (0.125, 0.0, 0.116), (0.026, 0.012, 0.005), plasma, 0.001))
    for index in range(5):
        parts.append(
            add_cube(
                f"Fin{index}",
                (0.195 + index * 0.014, 0.0, 0.108),
                (0.004, 0.040, 0.016),
                dark,
                0.0006,
            )
        )
        parts.append(
            add_cylinder(
                f"Bolt{index}",
                (0.110 + index * 0.028, 0.032, 0.090),
                0.0032,
                0.006,
                (math.radians(90.0), 0.0, 0.0),
                dark,
                8,
            )
        )
    parts.append(add_cylinder("GuardStem", (0.072, 0.0, 0.055), 0.004, 0.042, (0.0, 0.0, 0.0), dark, 10))
    parts.append(add_cylinder("GuardBar", (0.048, 0.0, 0.036), 0.004, 0.050, along, dark, 10))
    parts.append(add_cylinder("Barrel", (0.255, 0.0, 0.086), 0.016, 0.070, along, dark))
    parts.append(add_cylinder("Sleeve", (0.230, 0.0, 0.086), 0.022, 0.022, along, metal))
    parts.append(add_cylinder("Nozzle", (0.300, 0.0, 0.086), 0.026, 0.020, along, dark))
    parts.append(add_torus("NozzleRing", (0.308, 0.0, 0.086), along, 0.020, 0.004, metal))
    parts.append(add_cylinder("Bore", (0.312, 0.0, 0.086), 0.010, 0.008, along, plasma))

    hose, hose_taper = make_stream("Hose", 0.0045, dark, 1.2)
    # The helper builds a long muzzle stream. Rebuild a short hose on that object.
    while hose.data.splines:
        hose.data.splines.remove(hose.data.splines[0])
    hose.data.bevel_depth = 0.0045
    hose.data.taper_object = None
    hose_spline = hose.data.splines.new("POLY")
    hose_spline.points.add(3)
    for index, co in enumerate(
        ((0.08, 0.0, 0.070), (0.14, 0.0, 0.062), (0.20, 0.0, 0.070), (0.24, 0.0, 0.078))
    ):
        hose_spline.points[index].co = (*co, 1.0)
    bpy.data.objects.remove(hose_taper, do_unlink=True)
    parts.append(hose)

    outer, outer_taper = make_stream("Beam", 0.010, plasma, 0.6)
    inner, inner_taper = make_stream("BeamCore", 0.0035, core, 0.6)
    parts.extend((outer, outer_taper, inner, inner_taper))

    mine_lumps = make_lumps("Mine", lump_mat, toward_tool=True)
    place_lumps = make_lumps("Place", lump_mat, toward_tool=False)
    mine_col = new_collection("MineLumps")
    place_col = new_collection("PlaceLumps")
    for lump in mine_lumps:
        move_to_collection(lump, mine_col)
    for lump in place_lumps:
        move_to_collection(lump, place_col)
    parts.extend(mine_lumps)
    parts.extend(place_lumps)

    for part in parts:
        part.parent = tool
        part.matrix_parent_inverse = tool.matrix_world.inverted()
    # Cube tops sit at z = 1. The pommel rests on that surface. Local X runs toward the muzzle.
    tool.location = (1.85, 1.70, 1.0)
    tool.rotation_euler = (0.0, 0.0, math.radians(-34.0))

    shades = (0.92, 1.0, 1.06, 0.96, 1.03, 0.88)
    index = 0
    for ix in range(4):
        for iy in range(3):
            shade = shades[index % len(shades)]
            index += 1
            add_cube(
                f"Regolith_{ix}_{iy}",
                (ix + 0.5, iy + 0.5, 0.5),
                (1.0, 1.0, 1.0),
                regolith_material(shade),
            )

    sun_data = bpy.data.lights.new("Sun", "SUN")
    sun_data.energy = 6.0
    sun_data.angle = math.radians(0.45)
    sun_data.color = (1.0, 0.97, 0.90)
    sun = bpy.data.objects.new("Sun", sun_data)
    bpy.context.scene.collection.objects.link(sun)
    sun.rotation_euler = (math.radians(38.0), math.radians(0.0), math.radians(125.0))

    muzzle_data = bpy.data.lights.new("MuzzleGlow", "POINT")
    muzzle_data.energy = 1.2
    muzzle_data.color = PLASMA
    muzzle_data.shadow_soft_size = 0.03
    muzzle = bpy.data.objects.new("MuzzleGlow", muzzle_data)
    bpy.context.scene.collection.objects.link(muzzle)
    muzzle.parent = tool
    muzzle.location = (0.32, 0.0, 0.086)

    world = bpy.data.worlds.new("Moon")
    bpy.context.scene.world = world
    world.use_nodes = True
    background = world.node_tree.nodes.get("Background")
    background.inputs["Color"].default_value = (0.015, 0.016, 0.02, 1.0)
    background.inputs["Strength"].default_value = 0.03

    camera_data = bpy.data.cameras.new("Hero")
    camera_data.lens = 38.0
    camera = bpy.data.objects.new("HeroCam", camera_data)
    bpy.context.scene.collection.objects.link(camera)
    camera.location = (2.15, 0.28, 1.52)
    look_at(camera, (2.05, 1.42, 1.08))
    bpy.context.scene.camera = camera

    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 64
    scene.cycles.use_denoising = True
    scene.render.resolution_x = 1280
    scene.render.resolution_y = 720
    scene.render.resolution_percentage = 100
    scene.render.filepath = PNG_PATH
    scene.render.image_settings.file_format = "PNG"
    scene.render.film_transparent = False
    scene.view_settings.view_transform = "AgX"
    scene.view_settings.look = "AgX - Medium High Contrast"
    scene.view_settings.exposure = -0.15

    mine_col.hide_render = False
    place_col.hide_render = True
    place_col.hide_viewport = True

    keep_previous_blend(BLEND_PATH)
    bpy.ops.wm.save_as_mainfile(filepath=BLEND_PATH)

    scene.render.filepath = PNG_PATH
    bpy.ops.render.render(write_still=True)
    print("CONVERTER_PNG", PNG_PATH, os.path.getsize(PNG_PATH))

    mine_col.hide_render = True
    place_col.hide_render = False
    scene.render.filepath = PLACE_PNG_PATH
    bpy.ops.render.render(write_still=True)
    print("CONVERTER_PLACE_PNG", PLACE_PNG_PATH, os.path.getsize(PLACE_PNG_PATH))
    print("CONVERTER_BLEND", BLEND_PATH)


if __name__ == "__main__":
    build()
