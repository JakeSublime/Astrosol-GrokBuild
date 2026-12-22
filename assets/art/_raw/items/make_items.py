# Handheld inventory items for Astrosol.
# Each item is a meter-scale mesh with its origin at the center, +Z up, +Y forward.
# The glTF exporter swizzles (x, y, z) to (x, z, -y).
# Each kept item folder under assets/art/_raw/items holds only raw files.
# Finished GLBs and 64x64 inventory pictures go in assets/art/items.
# These files are art only. They are not wired into the game.

import math
import os
import shutil

import bpy
import mathutils
import numpy as np

DUMP = r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)\temp\_asset-dump\items"
RAW = ""
FIN = ""
TEX = ""

ITEMS = [
    "water",
    "oxygen",
    "hydrogen",
    "regolith_sand",
    "basalt_sand",
    "copper_ingot",
    "iron_ingot",
    "aluminum_ingot",
    "electrolyte",
    "basic_suit_recharger",
    "emergency_ration",
    "med_kit",
]


def say(msg):
    print(msg, flush=True)


def set_item_paths(stem):
    global RAW, FIN, TEX
    root = os.path.join(DUMP, stem)
    RAW = os.path.join(root, "raw")
    FIN = os.path.join(root, "finished")
    TEX = os.path.join(RAW, "textures")
    os.makedirs(RAW, exist_ok=True)
    os.makedirs(FIN, exist_ok=True)
    os.makedirs(TEX, exist_ok=True)


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0
    try:
        scene.render.engine = "BLENDER_EEVEE"
    except TypeError:
        scene.render.engine = "BLENDER_EEVEE_NEXT"
    scene.render.resolution_percentage = 100
    scene.render.film_transparent = False
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.view_settings.view_transform = "Standard"
    ee = scene.eevee
    if hasattr(ee, "taa_render_samples"):
        ee.taa_render_samples = 32
    if hasattr(ee, "use_raytracing"):
        ee.use_raytracing = True
    world = bpy.data.worlds.new("ItemWorld")
    scene.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes.get("Background")
    bg.inputs[0].default_value = (0.55, 0.56, 0.57, 1.0)
    bg.inputs[1].default_value = 0.22
    return scene


def activate(obj):
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    return obj


def apply_modifier(obj, name):
    activate(obj)
    with bpy.context.temp_override(
        object=obj,
        active_object=obj,
        selected_objects=[obj],
        selected_editable_objects=[obj],
    ):
        bpy.ops.object.modifier_apply(modifier=name)


def shade(obj, angle_deg=40):
    for poly in obj.data.polygons:
        poly.use_smooth = True
    try:
        activate(obj)
        with bpy.context.temp_override(
            object=obj,
            active_object=obj,
            selected_objects=[obj],
            selected_editable_objects=[obj],
        ):
            bpy.ops.object.shade_smooth_by_angle(angle=math.radians(angle_deg))
    except Exception as exc:
        say("item shade angle skipped: %s" % exc)


def unwrap(obj, cylindrical=False):
    activate(obj)
    try:
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.select_all(action="SELECT")
        if cylindrical:
            try:
                bpy.ops.uv.cylinder_project(
                    direction="ALIGN_TO_OBJECT",
                    align="POLAR_ZX",
                    scale_to_bounds=True,
                )
            except Exception:
                bpy.ops.uv.smart_project(angle_limit=math.radians(66.0), island_margin=0.02)
        else:
            try:
                bpy.ops.uv.smart_project(angle_limit=math.radians(66.0), island_margin=0.02)
            except TypeError:
                bpy.ops.uv.smart_project(angle_limit=66.0, island_margin=0.02)
        bpy.ops.object.mode_set(mode="OBJECT")
    except Exception as exc:
        try:
            bpy.ops.object.mode_set(mode="OBJECT")
        except Exception:
            pass
        say("item unwrap failed on %s: %s" % (obj.name, exc))


def apply_scale(obj):
    activate(obj)
    with bpy.context.temp_override(
        object=obj,
        active_object=obj,
        selected_objects=[obj],
        selected_editable_objects=[obj],
    ):
        bpy.ops.object.transform_apply(scale=True, rotation=True)


def save_rgba(path, rgba):
    rgba = np.clip(rgba, 0.0, 1.0).astype(np.float32)
    h, w, _ = rgba.shape
    img = bpy.data.images.new(os.path.basename(path), width=w, height=h, alpha=True)
    img.pixels = rgba[::-1].ravel().tolist()
    img.filepath_raw = path
    img.file_format = "PNG"
    img.save()
    return img


def fbm(h, w, seed, octaves=5, scale=8.0):
    rng = np.random.default_rng(seed)
    acc = np.zeros((h, w), dtype=np.float32)
    amp = 1.0
    total = 0.0
    for i in range(octaves):
        gh = max(2, int(scale * (2 ** i) * h / 256.0) + 2)
        gw = max(2, int(scale * (2 ** i) * w / 256.0) + 2)
        grid = rng.random((gh, gw)).astype(np.float32)
        ys = np.linspace(0, gh - 1, h, dtype=np.float32)
        xs = np.linspace(0, gw - 1, w, dtype=np.float32)
        y0 = np.floor(ys).astype(np.int32)
        x0 = np.floor(xs).astype(np.int32)
        y1 = np.clip(y0 + 1, 0, gh - 1)
        x1 = np.clip(x0 + 1, 0, gw - 1)
        fy = (ys - y0)[:, None]
        fx = (xs - x0)[None, :]
        n00 = grid[y0[:, None], x0[None, :]]
        n01 = grid[y0[:, None], x1[None, :]]
        n10 = grid[y1[:, None], x0[None, :]]
        n11 = grid[y1[:, None], x1[None, :]]
        n0 = n00 * (1 - fx) + n01 * fx
        n1 = n10 * (1 - fx) + n11 * fx
        acc += (n0 * (1 - fy) + n1 * fy) * amp
        total += amp
        amp *= 0.5
    return acc / total


def brushed(h, w, seed, base, streak=0.08):
    rng = np.random.default_rng(seed)
    col = rng.normal(0.0, streak * 0.35, size=(1, w)).astype(np.float32)
    col = np.repeat(col, h, axis=0)
    fine = rng.normal(0.0, streak * 0.35, size=(h, w)).astype(np.float32)
    grain = fbm(h, w, seed + 3, octaves=4, scale=18.0) - 0.5
    rgb = np.zeros((h, w, 4), dtype=np.float32)
    for c in range(3):
        rgb[:, :, c] = base[c] + col + fine * 0.4 + grain * 0.04
    rgb[:, :, 3] = 1.0
    return rgb


def cast_metal(h, w, seed, base, pit=0.10):
    n = fbm(h, w, seed, octaves=6, scale=10.0)
    pits = fbm(h, w, seed + 9, octaves=4, scale=28.0)
    rgb = np.zeros((h, w, 4), dtype=np.float32)
    shade = (n - 0.5) * pit + (pits - 0.55) * pit * 0.8
    for c in range(3):
        rgb[:, :, c] = base[c] + shade
    rgb[:, :, 3] = 1.0
    return rgb


def sand_map(h, w, seed, base):
    rng = np.random.default_rng(seed)
    n = fbm(h, w, seed, octaves=5, scale=14.0)
    grains = rng.random((h, w)).astype(np.float32)
    rgb = np.zeros((h, w, 4), dtype=np.float32)
    for c in range(3):
        rgb[:, :, c] = base[c] * (0.78 + 0.28 * n) + (grains - 0.5) * 0.08
    rgb[:, :, 3] = 1.0
    return rgb


def foil_map(h, w, seed, base):
    n = fbm(h, w, seed, octaves=6, scale=7.0)
    wrinkle = fbm(h, w, seed + 4, octaves=4, scale=22.0)
    rgb = np.zeros((h, w, 4), dtype=np.float32)
    shade = (n - 0.5) * 0.16 + (wrinkle - 0.5) * 0.10
    for c in range(3):
        rgb[:, :, c] = base[c] + shade
    rgb[:, :, 3] = 1.0
    return rgb


def fabric_map(h, w, seed, base):
    n = fbm(h, w, seed, octaves=5, scale=16.0)
    wrinkle = fbm(h, w, seed + 5, octaves=4, scale=28.0)
    xs = np.linspace(0.0, 96.0 * math.pi, w, dtype=np.float32)
    ys = np.linspace(0.0, 96.0 * math.pi, h, dtype=np.float32)
    weave = (np.sin(xs)[None, :] + np.sin(ys)[:, None]) * 0.025
    rgb = np.zeros((h, w, 4), dtype=np.float32)
    shade = (n - 0.5) * 0.10 + (wrinkle - 0.5) * 0.08 + weave
    for c in range(3):
        rgb[:, :, c] = base[c] + shade
    rgb[:, :, 3] = 1.0
    return rgb


def rough_from(rgb, base, spread):
    lum = rgb[:, :, :3].mean(axis=2)
    out = np.zeros_like(rgb)
    val = np.clip(base + (lum - lum.mean()) * spread, 0.04, 0.95)
    out[:, :, 0] = val
    out[:, :, 1] = val
    out[:, :, 2] = val
    out[:, :, 3] = 1.0
    return out


def normal_from(rgb, strength=4.0):
    lum = rgb[:, :, :3].mean(axis=2)
    dx = np.zeros_like(lum)
    dy = np.zeros_like(lum)
    dx[:, 1:-1] = (lum[:, 2:] - lum[:, :-2]) * strength
    dy[1:-1, :] = (lum[2:, :] - lum[:-2, :]) * strength
    nz = np.ones_like(lum)
    length = np.sqrt(dx * dx + dy * dy + nz * nz)
    out = np.zeros_like(rgb)
    out[:, :, 0] = (-dx / length) * 0.5 + 0.5
    out[:, :, 1] = (-dy / length) * 0.5 + 0.5
    out[:, :, 2] = (nz / length) * 0.5 + 0.5
    out[:, :, 3] = 1.0
    return out


def prepare_maps(stem, rgb, rough_base, rough_spread, nstr=4.0):
    albedo = save_rgba(os.path.join(TEX, stem + "_albedo.png"), rgb)
    rough = save_rgba(os.path.join(TEX, stem + "_rough.png"), rough_from(rgb, rough_base, rough_spread))
    normal = save_rgba(os.path.join(TEX, stem + "_normal.png"), normal_from(rgb, nstr))
    return albedo, rough, normal


def principled(name):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = next(node for node in mat.node_tree.nodes if node.type == "BSDF_PRINCIPLED")
    return mat, bsdf


def link_maps(mat, bsdf, maps, metallic):
    albedo, rough, normal = maps
    nt = mat.node_tree
    coord = nt.nodes.new("ShaderNodeTexCoord")
    mapping = nt.nodes.new("ShaderNodeMapping")
    mapping.inputs["Scale"].default_value = (1.0, 1.0, 1.0)
    nt.links.new(coord.outputs["UV"], mapping.inputs["Vector"])

    def image_node(image, non_color):
        node = nt.nodes.new("ShaderNodeTexImage")
        node.image = image
        node.interpolation = "Smart"
        node.extension = "REPEAT"
        if non_color:
            image.colorspace_settings.name = "Non-Color"
        nt.links.new(mapping.outputs["Vector"], node.inputs["Vector"])
        return node

    albedo_node = image_node(albedo, False)
    rough_node = image_node(rough, True)
    normal_node = image_node(normal, True)
    nmap = nt.nodes.new("ShaderNodeNormalMap")
    nmap.inputs["Strength"].default_value = 0.85
    nt.links.new(albedo_node.outputs["Color"], bsdf.inputs["Base Color"])
    nt.links.new(rough_node.outputs["Color"], bsdf.inputs["Roughness"])
    nt.links.new(normal_node.outputs["Color"], nmap.inputs["Color"])
    nt.links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])
    bsdf.inputs["Metallic"].default_value = metallic


def solid_mat(name, color, metallic, roughness):
    mat, bsdf = principled(name)
    bsdf.inputs["Base Color"].default_value = (color[0], color[1], color[2], 1.0)
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness
    return mat


def glass_mat(name, color, roughness=0.04, transmission=1.0, alpha=1.0):
    mat, bsdf = principled(name)
    bsdf.inputs["Base Color"].default_value = (color[0], color[1], color[2], 1.0)
    bsdf.inputs["Metallic"].default_value = 0.0
    bsdf.inputs["Roughness"].default_value = roughness
    if "Transmission Weight" in bsdf.inputs:
        bsdf.inputs["Transmission Weight"].default_value = transmission
    elif "Transmission" in bsdf.inputs:
        bsdf.inputs["Transmission"].default_value = transmission
    if "IOR" in bsdf.inputs:
        bsdf.inputs["IOR"].default_value = 1.45
    if "Alpha" in bsdf.inputs:
        bsdf.inputs["Alpha"].default_value = alpha
    if hasattr(mat, "blend_method"):
        try:
            mat.blend_method = "HASHED"
        except Exception:
            pass
    if hasattr(mat, "use_screen_refraction"):
        mat.use_screen_refraction = True
    return mat


def assign(obj, mat, cylindrical=False):
    obj.data.materials.clear()
    obj.data.materials.append(mat)
    unwrap(obj, cylindrical=cylindrical)
    shade(obj)
    return obj


def box(loc, size, bevel=0.004, segments=3):
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc)
    obj = bpy.context.active_object
    obj.scale = size
    apply_scale(obj)
    if bevel > 0:
        mod = obj.modifiers.new("Bevel", "BEVEL")
        mod.width = min(bevel, min(size) * 0.45)
        mod.segments = segments
        mod.limit_method = "ANGLE"
        apply_modifier(obj, "Bevel")
    return obj


def cyl(loc, radius, depth, vertices=48, rot=(0, 0, 0)):
    bpy.ops.mesh.primitive_cylinder_add(
        vertices=vertices, radius=radius, depth=depth, location=loc, rotation=rot
    )
    return bpy.context.active_object


def sphere(loc, radius, segments=32, rings=16):
    bpy.ops.mesh.primitive_uv_sphere_add(
        segments=segments, ring_count=rings, radius=radius, location=loc
    )
    return bpy.context.active_object


def torus(loc, major, minor, rot=(0, 0, 0)):
    bpy.ops.mesh.primitive_torus_add(
        location=loc,
        rotation=rot,
        major_radius=major,
        minor_radius=minor,
        major_segments=36,
        minor_segments=12,
    )
    return bpy.context.active_object


def boolean_diff(obj, cutter, name="Cut"):
    mod = obj.modifiers.new(name, "BOOLEAN")
    mod.operation = "DIFFERENCE"
    mod.object = cutter
    if hasattr(mod, "solver"):
        try:
            mod.solver = "EXACT"
        except TypeError:
            pass
    try:
        apply_modifier(obj, name)
    except Exception as exc:
        say("item boolean failed on %s: %s" % (obj.name, exc))
        if name in obj.modifiers:
            obj.modifiers.remove(obj.modifiers[name])
    bpy.data.objects.remove(cutter, do_unlink=True)


def displace(obj, strength, size=0.04, subdiv_levels=2):
    if subdiv_levels > 0:
        sub = obj.modifiers.new("Sub", "SUBSURF")
        sub.levels = subdiv_levels
        sub.render_levels = subdiv_levels
        apply_modifier(obj, "Sub")
    tex = bpy.data.textures.new(obj.name + "Disp", "CLOUDS")
    tex.noise_scale = size
    tex.noise_depth = 2
    mod = obj.modifiers.new("Disp", "DISPLACE")
    mod.texture = tex
    mod.strength = strength
    mod.mid_level = 0.5
    apply_modifier(obj, "Disp")
    return obj


def mesh_objects():
    return [obj for obj in bpy.context.scene.objects if obj.type == "MESH"]


def bounds(objects):
    low = mathutils.Vector((1.0e9, 1.0e9, 1.0e9))
    high = mathutils.Vector((-1.0e9, -1.0e9, -1.0e9))
    for obj in objects:
        for corner in obj.bound_box:
            point = obj.matrix_world @ mathutils.Vector(corner)
            for axis in range(3):
                low[axis] = min(low[axis], point[axis])
                high[axis] = max(high[axis], point[axis])
    return low, high


def center_meshes():
    objs = mesh_objects()
    bpy.context.view_layer.update()
    low, high = bounds(objs)
    center = (low + high) * 0.5
    for obj in objs:
        obj.location -= center
    bpy.context.view_layer.update()
    low, high = bounds(mesh_objects())
    say("bounds %s .. %s" % (tuple(round(v, 4) for v in low), tuple(round(v, 4) for v in high)))
    return low, high


def look_at(obj, target):
    direction = mathutils.Vector(target) - obj.location
    obj.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()


def add_lights(scene):
    key = bpy.data.lights.new("Key", "AREA")
    key.energy = 8
    key.size = 0.35
    key_obj = bpy.data.objects.new("Key", key)
    key_obj.location = (0.30, -0.34, 0.18)
    scene.collection.objects.link(key_obj)
    fill = bpy.data.lights.new("Fill", "AREA")
    fill.energy = 6
    fill.size = 0.45
    fill.color = (0.82, 0.88, 1.0)
    fill_obj = bpy.data.objects.new("Fill", fill)
    fill_obj.location = (-0.30, -0.18, 0.22)
    scene.collection.objects.link(fill_obj)
    rim = bpy.data.lights.new("Rim", "AREA")
    rim.energy = 10
    rim.size = 0.30
    rim_obj = bpy.data.objects.new("Rim", rim)
    rim_obj.location = (0.05, 0.34, 0.26)
    scene.collection.objects.link(rim_obj)


def add_camera(scene):
    data = bpy.data.cameras.new("ItemCam")
    data.lens = 50
    cam = bpy.data.objects.new("ItemCam", data)
    scene.collection.objects.link(cam)
    scene.camera = cam
    return cam


def frame_preview(cam, low, high):
    center = (low + high) * 0.5
    span = max((high - low).x, (high - low).y, (high - low).z)
    cam.data.type = "PERSP"
    cam.data.lens = 55
    cam.location = center + mathutils.Vector((span * 1.15, -span * 1.55, span * 0.85))
    look_at(cam, center)
    return span


def frame_icon(cam, low, high, stem=""):
    center = (low + high) * 0.5
    span = max((high - low).x, (high - low).y, (high - low).z)
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = span * 1.28
    if stem.endswith("_ingot"):
        cam.location = center + mathutils.Vector((span * 0.55, -span * 0.85, span * 1.35))
    elif stem in ("regolith_sand", "basalt_sand", "water", "oxygen", "hydrogen"):
        cam.location = center + mathutils.Vector((span * 0.22, -span * 1.48, span * 0.52))
    elif stem == "emergency_ration":
        cam.location = center + mathutils.Vector((span * 0.58, -span * 1.28, span * 0.46))
    elif stem == "med_kit":
        cam.location = center + mathutils.Vector((span * 0.42, -span * 1.38, span * 0.55))
    else:
        cam.location = center + mathutils.Vector((span * 0.95, -span * 1.25, span * 0.78))
    look_at(cam, center)


def render_to(scene, path, size):
    scene.render.filepath = path
    scene.render.resolution_x = size[0]
    scene.render.resolution_y = size[1]
    bpy.ops.render.render(write_still=True)
    say("rendered %s" % path)


def save_blend(path):
    if os.path.exists(path):
        old = path + ".old"
        if os.path.exists(old):
            os.remove(old)
        os.replace(path, old)
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=path)
    say("saved %s" % path)


def export_glb(path):
    meshes = mesh_objects()
    bpy.ops.object.select_all(action="DESELECT")
    for obj in meshes:
        obj.select_set(True)
    if meshes:
        bpy.context.view_layer.objects.active = meshes[0]
    bpy.ops.export_scene.gltf(
        filepath=path,
        export_format="GLB",
        use_selection=True,
        export_apply=True,
        export_yup=True,
        export_animations=False,
        export_skins=False,
        export_morph=False,
        export_materials="EXPORT",
        export_texcoords=True,
        export_normals=True,
        export_cameras=False,
        export_lights=False,
    )
    say("exported %s (%d bytes)" % (path, os.path.getsize(path)))


def make_icon(scene, cam, low, high, stem):
    frame_icon(cam, low, high, stem)
    scene.render.film_transparent = True
    large = os.path.join(RAW, stem + "_item_large.png")
    render_to(scene, large, (256, 256))
    image = bpy.data.images.load(large)
    image.scale(64, 64)
    item_path = os.path.join(FIN, stem + "_item.png")
    image.filepath_raw = item_path
    image.file_format = "PNG"
    image.save()
    say("item %s" % item_path)
    scene.render.film_transparent = False


def finish_item(scene, stem):
    low, high = center_meshes()
    add_lights(scene)
    cam = add_camera(scene)
    make_icon(scene, cam, low, high, stem)
    export_glb(os.path.join(FIN, stem + ".glb"))
    save_blend(os.path.join(RAW, stem + ".blend"))


def make_label(text, size, location, rotation, mat, name, extrude=0.0011):
    bpy.ops.object.text_add(location=location, rotation=rotation)
    obj = bpy.context.active_object
    obj.data.body = text
    obj.data.size = size
    obj.data.extrude = extrude
    obj.data.bevel_depth = 0.0002 if extrude > 0.0004 else 0.0
    obj.data.align_x = "CENTER"
    obj.data.align_y = "CENTER"
    activate(obj)
    bpy.ops.object.convert(target="MESH")
    obj = bpy.context.active_object
    assign(obj, mat)
    obj.name = name
    return obj


def apply_pose(obj):
    activate(obj)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)


def subdivide_label(obj, cuts):
    activate(obj)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.subdivide(number_cuts=cuts)
    bpy.ops.object.mode_set(mode="OBJECT")


def curve_label(obj, radius):
    # Bend a front-facing label around a cylinder on the Z axis and keep it on the skin.
    apply_pose(obj)
    subdivide_label(obj, 2)
    missed = 0
    for vert in obj.data.vertices:
        radius_here = -vert.co.y
        if radius_here < radius * 0.4:
            missed += 1
            continue
        theta = vert.co.x / radius
        vert.co.x = radius_here * math.sin(theta)
        vert.co.y = -radius_here * math.cos(theta)
    obj.data.update()
    if missed:
        say("label curve missed %d verts on %s" % (missed, obj.name))
    shade(obj)
    return obj


def seat_label(obj, pouch, gap=0.00016):
    # Keep the letter shapes intact and set them on the bag face.
    # Shrinkwrap was opening the strokes, so tan showed through M and E.
    apply_pose(obj)
    bpy.context.view_layer.update()
    inv = pouch.matrix_world.inverted()
    xs = [vert.co.x for vert in obj.data.vertices]
    zs = [vert.co.z for vert in obj.data.vertices]
    hits = []
    for i in range(5):
        x = min(xs) + (max(xs) - min(xs)) * (i / 4.0)
        for j in range(3):
            z = min(zs) + (max(zs) - min(zs)) * (j / 2.0)
            origin = inv @ mathutils.Vector((x, -0.06, z))
            direction = (inv @ mathutils.Vector((x, 0.02, z))) - origin
            hit, loc, _normal, _index = pouch.ray_cast(origin, direction)
            if hit:
                hits.append((pouch.matrix_world @ loc).y)
    if not hits:
        say("ration label missed the bag: %s" % obj.name)
        return obj
    bag_front = min(hits)
    label_back = max(vert.co.y for vert in obj.data.vertices)
    shift = (bag_front - gap) - label_back
    for vert in obj.data.vertices:
        vert.co.y += shift
    obj.data.update()
    for poly in obj.data.polygons:
        poly.use_smooth = False
    say("ration label seated %s on y %.4f" % (obj.name, bag_front))
    return obj


def stamp_ingot(obj, letters, mat):
    # Top of the ingot faces +Z. The icon camera looks from -Y, so the stamp
    # is turned to read left to right in that view.
    bpy.context.view_layer.update()
    top = max((obj.matrix_world @ mathutils.Vector(corner)).z for corner in obj.bound_box)
    label = make_label(
        letters,
        0.038,
        (0.0, 0.0, top - 0.0004),
        (0.0, 0.0, 0.0),
        mat,
        obj.name + "Stamp",
    )
    cutter = label.copy()
    cutter.data = label.data.copy()
    bpy.context.scene.collection.objects.link(cutter)
    cutter.location.z = top + 0.0006
    cutter.scale = (1.08, 1.08, 1.6)
    boolean_diff(obj, cutter, "StampCut")
    if obj.data.materials:
        assign(obj, obj.data.materials[0])
    # Sit the letters in the recess so the stamp reads from above.
    label.location.z = top - 0.0022
    say("stamp %s top %.4f label z %.4f" % (letters, top, label.location.z))
    return label


def build_gas_tank(prefix, shoulder_rgb, mark_text, mark_rgb, seed):
    brushed_alu = prepare_maps(prefix + "_alu", brushed(512, 512, seed, (0.78, 0.79, 0.80), 0.07), 0.28, 1.4, 3.2)
    shoulder = prepare_maps(prefix + "_shoulder", cast_metal(512, 512, seed + 1, shoulder_rgb, 0.03), 0.28, 0.5, 1.6)
    chrome = prepare_maps(prefix + "_chrome", brushed(512, 512, seed + 2, (0.72, 0.73, 0.75), 0.04), 0.18, 1.0, 2.4)
    alu_mat, alu_bsdf = principled(prefix + "Body")
    link_maps(alu_mat, alu_bsdf, brushed_alu, 1.0)
    shoulder_mat, shoulder_bsdf = principled(prefix + "Shoulder")
    link_maps(shoulder_mat, shoulder_bsdf, shoulder, 0.0)
    chrome_mat, chrome_bsdf = principled(prefix + "Valve")
    link_maps(chrome_mat, chrome_bsdf, chrome, 1.0)

    body = assign(cyl((0, 0, 0.10), 0.042, 0.20, 64), alu_mat, cylindrical=True)
    body.name = prefix + "Body"
    base = assign(cyl((0, 0, 0.004), 0.0432, 0.008, 64), alu_mat, cylindrical=True)
    base.name = prefix + "Base"
    dome = sphere((0, 0, 0.20), 0.042, 48, 24)
    dome.scale = (1.0, 1.0, 0.72)
    apply_scale(dome)
    cutter = box((0, 0, 0.16), (0.12, 0.12, 0.08), bevel=0)
    boolean_diff(dome, cutter, "DomeCut")
    assign(dome, shoulder_mat, cylindrical=True)
    dome.name = prefix + "Shoulder"
    neck = assign(cyl((0, 0, 0.232), 0.012, 0.022, 32), chrome_mat, cylindrical=True)
    neck.name = prefix + "Neck"
    collar = assign(cyl((0, 0, 0.246), 0.016, 0.010, 32), chrome_mat, cylindrical=True)
    collar.name = prefix + "Collar"
    stem = assign(cyl((0, 0, 0.260), 0.007, 0.018, 24), chrome_mat, cylindrical=True)
    stem.name = prefix + "Stem"
    knob = assign(cyl((0, 0, 0.272), 0.011, 0.008, 24), chrome_mat, cylindrical=True)
    knob.name = prefix + "Knob"
    post = assign(cyl((0.014, 0, 0.254), 0.0045, 0.014, 16, rot=(0, math.radians(90), 0)), chrome_mat, cylindrical=True)
    post.name = prefix + "Post"
    mark = solid_mat(prefix + "Mark", mark_rgb, 0.05, 0.40)
    face = (math.radians(90.0), 0.0, 0.0)
    skin = -0.04235
    if mark_text == "O2":
        letter = make_label("O", 0.026, (-0.007, skin, 0.102), face, mark, prefix + "Mark", extrude=0.00045)
        sub = make_label("2", 0.014, (0.011, skin, 0.093), face, mark, prefix + "Sub", extrude=0.0004)
        curve_label(letter, 0.042)
        curve_label(sub, 0.042)
    else:
        letter = make_label(mark_text, 0.028, (0.0, skin, 0.100), face, mark, prefix + "Mark", extrude=0.00045)
        curve_label(letter, 0.042)


def build_oxygen():
    build_gas_tank("Oxygen", (0.38, 0.72, 0.80), "O2", (0.18, 0.42, 0.50), 11)


def build_hydrogen():
    # Same cylinder as oxygen. The shoulder and the H are white.
    build_gas_tank("Hydrogen", (0.90, 0.91, 0.92), "H", (0.94, 0.95, 0.96), 21)


def build_water():
    shell_maps = prepare_maps("water_shell", brushed(512, 512, 31, (0.78, 0.80, 0.82), 0.03), 0.32, 0.8, 2.2)
    shell, shell_bsdf = principled("WaterShell")
    link_maps(shell, shell_bsdf, shell_maps, 0.35)
    glass = glass_mat("WaterGlass", (0.78, 0.90, 0.98), roughness=0.03, transmission=1.0, alpha=0.10)
    liquid = glass_mat("WaterLiquid", (0.10, 0.36, 0.78), roughness=0.05, transmission=0.18, alpha=0.94)
    valve = solid_mat("WaterValve", (0.12, 0.38, 0.78), 0.05, 0.38)
    tube = solid_mat("WaterTube", (0.82, 0.88, 0.92), 0.0, 0.22)
    ink = solid_mat("WaterMark", (0.12, 0.28, 0.48), 0.0, 0.45)

    # Upright suit bottle. The water window and the drink valve face -Y, toward the icon camera.
    body = cyl((0, 0, 0.062), 0.028, 0.112, 56)
    window = box((0, -0.024, 0.064), (0.036, 0.020, 0.062), bevel=0.006, segments=3)
    boolean_diff(body, window, "Window")
    assign(body, shell, cylindrical=True)
    body.name = "WaterBottle"
    fill = assign(cyl((0, 0, 0.060), 0.0254, 0.100, 40), liquid, cylindrical=True)
    fill.name = "WaterLiquid"
    pane = assign(box((0, -0.0274, 0.064), (0.032, 0.0016, 0.058), bevel=0.004, segments=2), glass)
    pane.name = "WaterGlass"
    shoulder = sphere((0, 0, 0.118), 0.028, 40, 16)
    shoulder.scale = (1.0, 1.0, 0.42)
    apply_scale(shoulder)
    assign(shoulder, shell, cylindrical=True)
    shoulder.name = "WaterShoulder"
    neck = assign(cyl((0, 0, 0.132), 0.012, 0.016, 28), shell, cylindrical=True)
    neck.name = "WaterNeck"
    cap = assign(cyl((0, 0, 0.144), 0.014, 0.012, 28), shell, cylindrical=True)
    cap.name = "WaterCap"
    stem = assign(cyl((0, -0.004, 0.158), 0.0032, 0.020, 16), tube, cylindrical=True)
    stem.name = "WaterTube"
    bite = assign(box((0, -0.010, 0.170), (0.010, 0.016, 0.008), bevel=0.002, segments=2), valve)
    bite.name = "WaterBiteValve"
    face = (math.radians(90.0), 0.0, 0.0)
    skin = -0.02825
    h = make_label("H", 0.013, (-0.010, skin, 0.028), face, ink, "WaterMark", extrude=0.0003)
    two = make_label("2", 0.007, (-0.0022, skin, 0.0242), face, ink, "WaterSub", extrude=0.00028)
    o = make_label("O", 0.013, (0.0074, skin, 0.028), face, ink, "WaterO", extrude=0.0003)
    curve_label(h, 0.028)
    curve_label(two, 0.028)
    curve_label(o, 0.028)


def build_electrolyte():
    glass = glass_mat("ElectrolyteGlass", (0.92, 0.95, 0.90), roughness=0.03, transmission=1.0, alpha=0.18)
    liquid = glass_mat("ElectrolyteLiquid", (0.72, 0.84, 0.18), roughness=0.05, transmission=0.20, alpha=0.95)
    cap_maps = prepare_maps("elec_cap", brushed(512, 512, 41, (0.42, 0.44, 0.40), 0.04), 0.38, 0.8, 2.2)
    cap_mat, cap_bsdf = principled("ElectrolyteCap")
    link_maps(cap_mat, cap_bsdf, cap_maps, 0.55)
    seal = solid_mat("ElectrolyteSeal", (0.55, 0.62, 0.28), 0.0, 0.45)

    body = assign(cyl((0, 0, 0.055), 0.034, 0.11, 48), glass, cylindrical=True)
    body.name = "ElectrolyteBody"
    shoulder = sphere((0, 0, 0.108), 0.034, 40, 20)
    shoulder.scale = (1.0, 1.0, 0.55)
    apply_scale(shoulder)
    cutter = box((0, 0, 0.09), (0.09, 0.09, 0.04), bevel=0)
    boolean_diff(shoulder, cutter, "ShoulderCut")
    assign(shoulder, glass)
    shoulder.name = "ElectrolyteShoulder"
    neck = assign(cyl((0, 0, 0.132), 0.016, 0.028, 32), glass)
    neck.name = "ElectrolyteNeck"
    fill = assign(cyl((0, 0, 0.048), 0.030, 0.088, 40), liquid)
    fill.name = "ElectrolyteLiquid"
    fill_top = assign(cyl((0, 0, 0.096), 0.028, 0.016, 32), liquid)
    fill_top.name = "ElectrolyteMeniscus"
    cap = assign(cyl((0, 0, 0.152), 0.019, 0.018, 32), cap_mat)
    cap.name = "ElectrolyteCap"
    for i, z in enumerate((0.146, 0.152, 0.158)):
        ring = assign(torus((0, 0, z), 0.0192, 0.0014), cap_mat)
        ring.name = "ElectrolyteRidge%d" % i
    band = assign(cyl((0, 0, 0.140), 0.0175, 0.006, 32), seal)
    band.name = "ElectrolyteSeal"


def build_sand(stem, sand_color, seed):
    steel = prepare_maps(stem + "_tin", brushed(512, 512, seed, (0.46, 0.47, 0.49), 0.030), 0.42, 0.7, 2.2)
    lid_maps = prepare_maps(stem + "_lid", brushed(512, 512, seed + 7, (0.34, 0.35, 0.37), 0.028), 0.62, 0.45, 2.0)
    sand = prepare_maps(stem + "_sand", sand_map(512, 512, seed + 1, sand_color), 0.84, 0.35, 6.5)
    tin_mat, tin_bsdf = principled(stem + "Tin")
    link_maps(tin_mat, tin_bsdf, steel, 0.72)
    lid_mat, lid_bsdf = principled(stem + "Lid")
    link_maps(lid_mat, lid_bsdf, lid_maps, 0.55)
    # The flat lid faces the rim light and clips to white if it stays glossy.
    for link in list(lid_mat.node_tree.links):
        if link.to_socket == lid_bsdf.inputs["Roughness"]:
            lid_mat.node_tree.links.remove(link)
    lid_bsdf.inputs["Roughness"].default_value = 0.74
    if "Specular IOR Level" in lid_bsdf.inputs:
        lid_bsdf.inputs["Specular IOR Level"].default_value = 0.22
    sand_mat, sand_bsdf = principled(stem + "Sand")
    link_maps(sand_mat, sand_bsdf, sand, 0.0)
    glass = glass_mat(stem + "Glass", (0.90, 0.94, 0.96), roughness=0.02, transmission=1.0, alpha=0.08)
    gasket = solid_mat(stem + "Gasket", (0.18, 0.18, 0.19), 0.15, 0.55)

    # Thin tin. The sand window faces -Y, toward the icon camera, with a slim rim.
    body = cyl((0, 0, 0.046), 0.040, 0.086, 72)
    window = box((0, -0.036, 0.044), (0.062, 0.018, 0.060), bevel=0.006, segments=3)
    boolean_diff(body, window, "Window")
    assign(body, tin_mat, cylindrical=True)
    body.name = stem + "Tin"
    fill = assign(cyl((0, 0, 0.044), 0.0384, 0.078, 56), sand_mat, cylindrical=True)
    fill.name = stem + "Fill"
    pane = assign(box((0, -0.0396, 0.044), (0.058, 0.0014, 0.056), bevel=0.004, segments=2), glass)
    pane.name = stem + "Glass"
    lid = assign(cyl((0, 0, 0.092), 0.0412, 0.006, 72), lid_mat)
    lid.name = stem + "Lid"
    lip = assign(cyl((0, 0, 0.088), 0.0414, 0.0024, 72), lid_mat, cylindrical=True)
    lip.name = stem + "Lip"
    ring = assign(torus((0, 0, 0.094), 0.0404, 0.0008), lid_mat)
    ring.name = stem + "LidRing"
    for i, radius in enumerate((0.018, 0.028, 0.036)):
        groove = assign(torus((0, 0, 0.0951), radius, 0.00055), lid_mat)
        groove.name = stem + "LidGroove%d" % i
    seal = assign(torus((0, 0, 0.087), 0.0396, 0.0010), gasket)
    seal.name = stem + "Gasket"
    foot = assign(cyl((0, 0, 0.0024), 0.0410, 0.0036, 72), tin_mat)
    foot.name = stem + "Foot"


def build_ingot(stem, color, seed, metallic, rough, pit, letters):
    maps = prepare_maps(stem, cast_metal(512, 512, seed, color, pit), rough, 1.1, 5.5)
    mat, bsdf = principled(stem)
    link_maps(mat, bsdf, maps, metallic)
    if stem == "iron_ingot":
        stamp_color = (0.62, 0.63, 0.65)
    else:
        stamp_color = (color[0] * 0.16, color[1] * 0.16, color[2] * 0.16)
    stamp = solid_mat(stem + "Stamp", stamp_color, metallic, min(0.82, rough + 0.28))

    bpy.ops.mesh.primitive_cube_add(size=1, location=(0, 0, 0))
    obj = bpy.context.active_object
    obj.scale = (0.14, 0.072, 0.046)
    apply_scale(obj)
    mesh = obj.data
    for vert in mesh.vertices:
        if vert.co.z > 0:
            vert.co.x *= 0.78
            vert.co.y *= 0.78
        if abs(vert.co.y) > 0.02:
            vert.co.y *= 0.96
    mesh.update()
    bevel = obj.modifiers.new("Bevel", "BEVEL")
    bevel.width = 0.004
    bevel.segments = 3
    apply_modifier(obj, "Bevel")
    displace(obj, 0.0018, size=0.03, subdiv_levels=2)
    assign(obj, mat)
    obj.name = stem
    stamp_ingot(obj, letters, stamp)


def build_recharger():
    shell_maps = prepare_maps(
        "recharge_shell",
        cast_metal(512, 512, 61, (0.45, 0.62, 0.38), 0.07),
        0.48,
        0.8,
        3.5,
    )
    panel_maps = prepare_maps(
        "recharge_panel",
        cast_metal(512, 512, 62, (0.10, 0.11, 0.12), 0.08),
        0.62,
        0.6,
        3.0,
    )
    metal_maps = prepare_maps(
        "recharge_metal",
        brushed(512, 512, 63, (0.62, 0.63, 0.64), 0.05),
        0.28,
        1.0,
        2.4,
    )
    shell, shell_bsdf = principled("RechargerShell")
    link_maps(shell, shell_bsdf, shell_maps, 0.08)
    panel, panel_bsdf = principled("RechargerPanel")
    link_maps(panel, panel_bsdf, panel_maps, 0.15)
    metal, metal_bsdf = principled("RechargerMetal")
    link_maps(metal, metal_bsdf, metal_maps, 1.0)
    rubber = solid_mat("RechargerRubber", (0.08, 0.09, 0.08), 0.0, 0.72)

    body = assign(box((0, 0, 0), (0.14, 0.086, 0.072), bevel=0.008, segments=3), shell)
    body.name = "RechargerBody"
    recess = box((0, -0.040, 0.0), (0.10, 0.016, 0.046), bevel=0.003)
    boolean_diff(body, recess, "PanelCut")
    assign(body, shell)
    plate = assign(box((0, -0.038, 0.0), (0.096, 0.006, 0.042), bevel=0.003), panel)
    plate.name = "RechargerPanel"
    for sx in (-1, 1):
        for sy in (-1, 1):
            for sz in (-1, 1):
                corner = assign(
                    box((sx * 0.062, sy * 0.036, sz * 0.028), (0.022, 0.020, 0.020), bevel=0.004),
                    shell,
                )
                corner.name = "RechargerCorner"
    for i, x in enumerate((-0.028, 0.0, 0.028)):
        rib = assign(box((x, 0.0, 0.037), (0.010, 0.078, 0.006), bevel=0.002), shell)
        rib.name = "RechargerRib%d" % i
    for i, y in enumerate((-0.022, 0.022)):
        strap = assign(box((0.0, y, 0.0), (0.146, 0.008, 0.076), bevel=0.002), shell)
        strap.name = "RechargerStrap%d" % i
    for i, x in enumerate((-0.038, 0.038)):
        post = assign(cyl((x, 0.0, 0.044), 0.008, 0.014, 24), metal)
        post.name = "RechargerPost%d" % i
        cap = assign(cyl((x, 0.0, 0.053), 0.010, 0.006, 24), metal)
        cap.name = "RechargerCap%d" % i
        washer = assign(torus((x, 0.0, 0.038), 0.010, 0.002), rubber)
        washer.name = "RechargerWasher%d" % i
    vent = assign(box((0.0, 0.044, 0.0), (0.070, 0.004, 0.036), bevel=0.002), panel)
    vent.name = "RechargerVent"


def ration_label(text, size, location, rotation, mat, name, align="CENTER", bold=False, extrude=0.00028):
    bpy.ops.object.text_add(location=location, rotation=rotation)
    obj = bpy.context.active_object
    obj.data.body = text
    obj.data.size = size
    obj.data.extrude = extrude
    obj.data.bevel_depth = 0.00015 if bold else 0.0
    obj.data.align_x = align
    obj.data.align_y = "CENTER"
    font_path = r"C:\Windows\Fonts\arialbd.ttf" if bold else r"C:\Windows\Fonts\arial.ttf"
    if os.path.exists(font_path):
        obj.data.font = bpy.data.fonts.load(font_path)
    else:
        say("ration font missing %s" % font_path)
    activate(obj)
    bpy.ops.object.convert(target="MESH")
    obj = bpy.context.active_object
    assign(obj, mat)
    obj.name = name
    return obj


def join_mesh(base, extra):
    bpy.ops.object.select_all(action="DESELECT")
    extra.select_set(True)
    base.select_set(True)
    bpy.context.view_layer.objects.active = base
    bpy.ops.object.join()
    return bpy.context.active_object


def fill_poly(x, y, pts):
    inside = np.zeros(x.shape, dtype=bool)
    j = len(pts) - 1
    for i in range(len(pts)):
        xi, yi = pts[i]
        xj, yj = pts[j]
        crosses = ((yi > y) != (yj > y)) & (x < (xj - xi) * (y - yi) / ((yj - yi) + 1e-12) + xi)
        inside ^= crosses
        j = i
    return inside


def ration_emblem_rgba(size=256):
    # Upright eagle seal: head and beak at the top, wings left and right, tail down.
    sample = 4
    n = size * sample
    yy, xx = np.mgrid[0:n, 0:n]
    x = (xx + 0.5) / n
    y = 1.0 - (yy + 0.5) / n
    radius = np.sqrt((x - 0.5) ** 2 + (y - 0.5) ** 2)
    tan = np.array((0.74, 0.62, 0.40, 1.0), dtype=np.float32)
    ink = np.array((0.08, 0.07, 0.06, 1.0), dtype=np.float32)
    hi = np.zeros((n, n, 4), dtype=np.float32)
    hi[radius <= 0.47] = tan
    hi[(radius <= 0.47) & (radius >= 0.405)] = ink

    def ellipse(cx, cy, rx, ry):
        return ((x - cx) / rx) ** 2 + ((y - cy) / ry) ** 2 <= 1.0

    eagle = np.zeros((n, n), dtype=bool)
    eagle |= ellipse(0.50, 0.47, 0.055, 0.105)
    eagle |= ellipse(0.50, 0.545, 0.038, 0.040)
    eagle |= ellipse(0.455, 0.655, 0.046, 0.040)
    eagle |= fill_poly(x, y, (
        (0.418, 0.668),
        (0.338, 0.652),
        (0.418, 0.632),
    ))
    eagle |= fill_poly(x, y, (
        (0.448, 0.688),
        (0.430, 0.718),
        (0.462, 0.692),
    ))
    eagle |= fill_poly(x, y, (
        (0.468, 0.575),
        (0.400, 0.640),
        (0.300, 0.675),
        (0.195, 0.655),
        (0.145, 0.600),
        (0.175, 0.575),
        (0.205, 0.548),
        (0.235, 0.568),
        (0.265, 0.530),
        (0.300, 0.552),
        (0.335, 0.512),
        (0.375, 0.535),
        (0.430, 0.500),
        (0.468, 0.515),
    ))
    eagle |= fill_poly(x, y, (
        (0.532, 0.575),
        (0.600, 0.640),
        (0.700, 0.675),
        (0.805, 0.655),
        (0.855, 0.600),
        (0.825, 0.575),
        (0.795, 0.548),
        (0.765, 0.568),
        (0.735, 0.530),
        (0.700, 0.552),
        (0.665, 0.512),
        (0.625, 0.535),
        (0.570, 0.500),
        (0.532, 0.515),
    ))
    eagle |= fill_poly(x, y, (
        (0.468, 0.385),
        (0.430, 0.300),
        (0.455, 0.318),
        (0.478, 0.275),
        (0.500, 0.312),
        (0.522, 0.275),
        (0.545, 0.318),
        (0.570, 0.300),
        (0.532, 0.385),
    ))
    eagle |= fill_poly(x, y, (
        (0.478, 0.375),
        (0.468, 0.335),
        (0.486, 0.335),
        (0.492, 0.375),
    ))
    eagle |= fill_poly(x, y, (
        (0.508, 0.375),
        (0.514, 0.335),
        (0.532, 0.335),
        (0.522, 0.375),
    ))
    eagle &= radius < 0.392
    hi[eagle] = ink
    hi[ellipse(0.442, 0.662, 0.010, 0.010) & (radius < 0.392)] = tan

    rgba = hi.reshape(size, sample, size, sample, 4).mean(axis=(1, 3))
    return rgba.astype(np.float32)


def map_front_uv(obj):
    # Keep the emblem upright on the bag face: +X to the right, +Z up.
    mesh = obj.data
    if not mesh.uv_layers:
        mesh.uv_layers.new(name="UVMap")
    uv = mesh.uv_layers.active.data
    xs = [vert.co.x for vert in mesh.vertices]
    zs = [vert.co.z for vert in mesh.vertices]
    xmin, xmax = min(xs), max(xs)
    zmin, zmax = min(zs), max(zs)
    dx = max(xmax - xmin, 1e-8)
    dz = max(zmax - zmin, 1e-8)
    for poly in mesh.polygons:
        for loop_index in poly.loop_indices:
            vert = mesh.vertices[mesh.loops[loop_index].vertex_index]
            uv[loop_index].uv = ((vert.co.x - xmin) / dx, (vert.co.z - zmin) / dz)


def build_ration():
    # Filled MRE: thick center, thin pressed top and bottom seals, printed meal face.
    bag = prepare_maps("ration_foil", foil_map(512, 512, 71, (0.70, 0.58, 0.38)), 0.36, 0.4, 4.8)
    seal_maps = prepare_maps("ration_crimp", foil_map(512, 512, 72, (0.58, 0.47, 0.30)), 0.42, 0.35, 3.4)
    bag_mat, bag_bsdf = principled("RationBag")
    link_maps(bag_mat, bag_bsdf, bag, 0.04)
    seal_mat, seal_bsdf = principled("RationSeal")
    link_maps(seal_mat, seal_bsdf, seal_maps, 0.04)
    ink = solid_mat("RationInk", (0.06, 0.05, 0.04), 0.0, 0.72)
    mark = solid_mat("RationMarkInk", (0.74, 0.62, 0.40), 0.0, 0.55)
    badge = solid_mat("RationBadge", (0.72, 0.60, 0.38), 0.02, 0.46)

    pouch = box((0, 0.0, -0.002), (0.100, 0.042, 0.112), bevel=0.008, segments=4)
    displace(pouch, 0.0056, size=0.020, subdiv_levels=3)
    assign(pouch, bag_mat)
    pouch.name = "RationBag"

    top = assign(box((0, 0.0, 0.062), (0.106, 0.0046, 0.016), bevel=0.0006, segments=2), seal_mat)
    top.name = "RationTopSeal"
    bottom = assign(box((0, 0.0, -0.066), (0.106, 0.0046, 0.016), bevel=0.0006, segments=2), seal_mat)
    bottom.name = "RationBottomSeal"
    for i, z in enumerate((0.058, 0.062, 0.066)):
        ridge = assign(box((0, -0.0024, z), (0.100, 0.0007, 0.0011), bevel=0.00015), seal_mat)
        ridge.name = "RationTopRib%d" % i
    for i, z in enumerate((-0.070, -0.066, -0.062)):
        ridge = assign(box((0, -0.0024, z), (0.100, 0.0007, 0.0011), bevel=0.00015), seal_mat)
        ridge.name = "RationBottomRib%d" % i
    for side, x in (("L", -0.046), ("R", 0.046)):
        notch = box((x, 0.0, 0.068), (0.014, 0.012, 0.012), bevel=0)
        notch.rotation_euler[1] = math.radians(45)
        apply_scale(notch)
        boolean_diff(top, notch, "Tear" + side)
        assign(top, seal_mat)

    tilt = math.radians(-32.0)
    banner = box((0.0, -0.024, 0.012), (0.096, 0.0016, 0.028), bevel=0.0004, segments=2)
    banner.rotation_euler[1] = tilt
    apply_pose(banner)
    assign(banner, ink)
    banner.name = "RationBanner"
    seat_label(banner, pouch, gap=0.00012)
    bpy.context.view_layer.update()
    bag_xs = [(pouch.matrix_world @ vert.co).x for vert in pouch.data.vertices]
    banner_xs = [(banner.matrix_world @ vert.co).x for vert in banner.data.vertices]
    banner_shift_x = ((min(bag_xs) + max(bag_xs)) * 0.5) - ((min(banner_xs) + max(banner_xs)) * 0.5)
    for vert in banner.data.vertices:
        vert.co.x += banner_shift_x
    banner.data.update()

    face = (math.radians(90.0), 0.0, 0.0)
    mark_face = (math.radians(90.0), tilt, 0.0)
    meal = ration_label("Meal, Ready-to-Eat", 0.0056, (-0.018, -0.028, 0.044), face, ink, "RationMeal", align="LEFT")
    seat_label(meal, pouch, gap=0.00010)
    individual = ration_label("Individual", 0.0054, (-0.018, -0.028, 0.036), face, ink, "RationIndividual", align="LEFT")
    seat_label(individual, pouch, gap=0.00010)
    letters = ration_label("MRE", 0.020, (0.0, -0.028, 0.012), mark_face, mark, "RationMark", bold=True, extrude=0.00022)
    seat_label(letters, banner, gap=0.00006)
    bpy.context.view_layer.update()
    banner_center = sum((banner.matrix_world @ mathutils.Vector(corner) for corner in banner.bound_box), mathutils.Vector()) / 8.0
    letter_center = sum((letters.matrix_world @ mathutils.Vector(corner) for corner in letters.bound_box), mathutils.Vector()) / 8.0
    shift = banner_center - letter_center
    for vert in letters.data.vertices:
        vert.co.x += shift.x
        vert.co.z += shift.z
    letters.data.update()
    banner = join_mesh(banner, letters)
    banner.name = "RationBanner"

    menu = ration_label("MENU 1", 0.0105, (0.0, -0.028, -0.024), face, ink, "RationMenu", bold=True, extrude=0.00032)
    seat_label(menu, pouch, gap=0.00010)
    chili = ration_label("CHILI WITH BEANS", 0.0062, (0.0, -0.028, -0.034), face, ink, "RationChili", bold=True)
    seat_label(chili, pouch, gap=0.00010)
    for i, (width, z, x) in enumerate((
        (0.046, -0.044, -0.004),
        (0.038, -0.048, 0.002),
        (0.042, -0.052, -0.002),
        (0.028, -0.056, 0.006),
    )):
        squiggle = assign(box((x, -0.024, z), (width, 0.0008, 0.0011), bevel=0.0002), ink)
        squiggle.name = "RationSquiggle%d" % i
        seat_label(squiggle, pouch, gap=0.00008)

    emblem_rgba = ration_emblem_rgba(256)
    emblem_img = save_rgba(os.path.join(TEX, "ration_emblem.png"), emblem_rgba)
    emblem_mat, emblem_bsdf = principled("RationEmblem")
    emblem_node = emblem_mat.node_tree.nodes.new("ShaderNodeTexImage")
    emblem_node.image = emblem_img
    emblem_mat.node_tree.links.new(emblem_node.outputs["Color"], emblem_bsdf.inputs["Base Color"])
    emblem_bsdf.inputs["Roughness"].default_value = 0.48
    if "Alpha" in emblem_bsdf.inputs:
        emblem_mat.node_tree.links.new(emblem_node.outputs["Alpha"], emblem_bsdf.inputs["Alpha"])
    if hasattr(emblem_mat, "blend_method"):
        try:
            emblem_mat.blend_method = "CLIP"
        except Exception:
            pass

    bpy.ops.mesh.primitive_plane_add(size=0.0172, location=(-0.034, -0.024, 0.040), rotation=(math.radians(90.0), 0.0, 0.0))
    emblem = bpy.context.active_object
    emblem.name = "RationEmblem"
    emblem.data.materials.clear()
    emblem.data.materials.append(emblem_mat)
    apply_pose(emblem)
    map_front_uv(emblem)
    seat_label(emblem, pouch, gap=0.00012)

    for side, x in (("L", -0.040), ("R", 0.040)):
        mark_box = assign(box((x, -0.0026, -0.066), (0.008, 0.0008, 0.006), bevel=0.0002), ink)
        mark_box.name = "RationCorner" + side


def build_med_kit():
    # Soft red first-aid pouch: fabric body, white cross, zipper, and a carry handle.
    cloth_maps = prepare_maps(
        "med_cloth",
        fabric_map(512, 512, 91, (0.68, 0.08, 0.08)),
        0.72,
        0.35,
        3.4,
    )
    trim_maps = prepare_maps(
        "med_trim",
        fabric_map(512, 512, 92, (0.52, 0.05, 0.05)),
        0.68,
        0.3,
        2.8,
    )
    cross_maps = prepare_maps(
        "med_cross",
        fabric_map(512, 512, 93, (0.92, 0.92, 0.90)),
        0.62,
        0.25,
        2.0,
    )
    cloth, cloth_bsdf = principled("MedCloth")
    link_maps(cloth, cloth_bsdf, cloth_maps, 0.0)
    trim, trim_bsdf = principled("MedTrim")
    link_maps(trim, trim_bsdf, trim_maps, 0.0)
    cross_mat, cross_bsdf = principled("MedCross")
    link_maps(cross_mat, cross_bsdf, cross_maps, 0.0)
    tooth = solid_mat("MedTooth", (0.42, 0.08, 0.08), 0.15, 0.38)
    pull_mat = solid_mat("MedPull", (0.55, 0.06, 0.06), 0.05, 0.48)

    body = box((0.0, 0.0, -0.004), (0.112, 0.048, 0.092), bevel=0.012, segments=4)
    displace(body, 0.0024, size=0.022, subdiv_levels=2)
    assign(body, cloth)
    body.name = "MedPouch"

    panel = box((0.002, -0.022, -0.006), (0.096, 0.010, 0.076), bevel=0.008, segments=3)
    displace(panel, 0.0012, size=0.018, subdiv_levels=1)
    assign(panel, cloth)
    panel.name = "MedPanel"

    for i, (loc, size) in enumerate((
        ((0.002, -0.026, 0.034), (0.098, 0.006, 0.006)),
        ((0.002, -0.026, -0.046), (0.098, 0.006, 0.006)),
        ((0.050, -0.026, -0.006), (0.006, 0.006, 0.078)),
        ((-0.046, -0.026, -0.006), (0.006, 0.006, 0.078)),
    )):
        pipe = assign(box(loc, size, bevel=0.002, segments=2), trim)
        pipe.name = "MedPipe%d" % i

    bar_a = assign(box((0.004, -0.028, -0.004), (0.042, 0.004, 0.012), bevel=0.001), cross_mat)
    bar_a.name = "MedCrossA"
    bar_b = assign(box((0.004, -0.028, -0.004), (0.012, 0.004, 0.042), bevel=0.001), cross_mat)
    bar_b.name = "MedCrossB"

    tape = assign(box((-0.054, -0.006, -0.004), (0.008, 0.040, 0.086), bevel=0.002), trim)
    tape.name = "MedZipTape"
    for i, z in enumerate(np.linspace(-0.042, 0.036, 18)):
        bit = assign(box((-0.058, -0.018, float(z)), (0.004, 0.006, 0.0032), bevel=0.0004), tooth)
        bit.name = "MedTooth%d" % i
    for i, x in enumerate(np.linspace(-0.050, -0.018, 8)):
        bit = assign(box((float(x), -0.018, 0.040), (0.0032, 0.006, 0.004), bevel=0.0004), tooth)
        bit.name = "MedTopTooth%d" % i
    slider = assign(box((-0.056, -0.022, -0.044), (0.010, 0.008, 0.008), bevel=0.0012), tooth)
    slider.name = "MedSlider"
    pull = assign(box((-0.056, -0.028, -0.054), (0.006, 0.004, 0.014), bevel=0.001), pull_mat)
    pull.name = "MedPull"

    handle = torus((0.0, 0.0, 0.050), 0.026, 0.0042, rot=(math.radians(90.0), 0.0, 0.0))
    cutter = box((0.0, 0.0, 0.028), (0.070, 0.020, 0.040), bevel=0)
    boolean_diff(handle, cutter, "HandleCut")
    assign(handle, cloth)
    handle.name = "MedHandle"
    for i, x in enumerate((-0.024, 0.024)):
        tab = assign(box((x, 0.0, 0.044), (0.014, 0.012, 0.008), bevel=0.002), trim)
        tab.name = "MedHandleTab%d" % i


def build_item(stem):
    if stem == "oxygen":
        build_oxygen()
    elif stem == "hydrogen":
        build_hydrogen()
    elif stem == "water":
        build_water()
    elif stem == "electrolyte":
        build_electrolyte()
    elif stem == "regolith_sand":
        build_sand("regolith_sand", (0.68, 0.62, 0.52), 51)
    elif stem == "basalt_sand":
        build_sand("basalt_sand", (0.30, 0.30, 0.32), 55)
    elif stem == "copper_ingot":
        build_ingot("copper_ingot", (0.78, 0.40, 0.18), 81, 1.0, 0.38, 0.12, "Cu")
    elif stem == "iron_ingot":
        build_ingot("iron_ingot", (0.28, 0.29, 0.30), 82, 1.0, 0.42, 0.10, "Fe")
    elif stem == "aluminum_ingot":
        build_ingot("aluminum_ingot", (0.84, 0.86, 0.88), 83, 1.0, 0.26, 0.05, "Al")
    elif stem == "basic_suit_recharger":
        build_recharger()
    elif stem == "emergency_ration":
        build_ration()
    elif stem == "med_kit":
        build_med_kit()
    else:
        say("item unknown stem %s" % stem)


def main():
    only = os.environ.get("ASTROSOL_ITEM", "").strip()
    stems = [only] if only else ITEMS
    for stem in stems:
        say("building %s" % stem)
        set_item_paths(stem)
        scene = clear_scene()
        build_item(stem)
        finish_item(scene, stem)
    say("items done")


if __name__ == "__main__":
    main()
