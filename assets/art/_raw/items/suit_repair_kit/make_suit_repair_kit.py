"""Suit repair kit for Astrosol.

A red-and-black toolbox with a top handle, lid bins, front latches, and
REPAIR KIT on the front. Origin is the center, +Z up, front faces -Y.
The glTF exporter swizzles (x, y, z) to (x, z, -y).
Raw files stay in this folder. The finished GLB and 64x64 picture go in
assets/art/items/rechargers/suit_repair_kit.
"""
import math
import os
import sys

import bpy
import mathutils
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
from quantize_maps import quantize_glb_png16

PROJECT = r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)"
RAW = os.path.join(PROJECT, "assets", "art", "_raw", "items", "suit_repair_kit")
TEX = os.path.join(RAW, "textures")
FIN = os.path.join(PROJECT, "assets", "art", "items", "rechargers", "suit_repair_kit")
STEM = "suit_repair_kit"

os.makedirs(RAW, exist_ok=True)
os.makedirs(TEX, exist_ok=True)
os.makedirs(FIN, exist_ok=True)


def say(msg):
    print(msg, flush=True)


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
        say("repair kit shade angle skipped: %s" % exc)


def unwrap(obj):
    activate(obj)
    try:
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.select_all(action="SELECT")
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
        say("repair kit unwrap failed on %s: %s" % (obj.name, exc))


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


def plastic_map(h, w, seed, base, pit=0.06):
    n = fbm(h, w, seed, octaves=6, scale=10.0)
    pits = fbm(h, w, seed + 9, octaves=4, scale=28.0)
    rgb = np.zeros((h, w, 4), dtype=np.float32)
    shade = (n - 0.5) * pit + (pits - 0.55) * pit * 0.7
    for c in range(3):
        rgb[:, :, c] = base[c] + shade
    rgb[:, :, 3] = 1.0
    return rgb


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


def assign(obj, mat):
    obj.data.materials.clear()
    obj.data.materials.append(mat)
    unwrap(obj)
    shade(obj)
    if obj.data is not None:
        obj.data.name = obj.name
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


def cyl(loc, radius, depth, vertices=32, rot=(0, 0, 0)):
    bpy.ops.mesh.primitive_cylinder_add(
        vertices=vertices, radius=radius, depth=depth, location=loc, rotation=rot
    )
    return bpy.context.active_object


def make_label(text, size, location, rotation, mat, name):
    bpy.ops.object.text_add(location=location, rotation=rotation)
    obj = bpy.context.active_object
    obj.data.body = text
    obj.data.size = size
    obj.data.extrude = 0.0007
    obj.data.bevel_depth = 0.00012
    obj.data.align_x = "CENTER"
    obj.data.align_y = "CENTER"
    font_path = r"C:\Windows\Fonts\arialbd.ttf"
    if os.path.exists(font_path):
        obj.data.font = bpy.data.fonts.load(font_path)
    else:
        say("repair kit font missing %s" % font_path)
    activate(obj)
    bpy.ops.object.convert(target="MESH")
    obj = bpy.context.active_object
    assign(obj, mat)
    obj.name = name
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
    key.energy = 18
    key.size = 0.40
    key_obj = bpy.data.objects.new("Key", key)
    key_obj.location = (0.32, -0.38, 0.28)
    scene.collection.objects.link(key_obj)
    fill = bpy.data.lights.new("Fill", "AREA")
    fill.energy = 10
    fill.size = 0.50
    fill.color = (0.82, 0.88, 1.0)
    fill_obj = bpy.data.objects.new("Fill", fill)
    fill_obj.location = (-0.34, -0.20, 0.24)
    scene.collection.objects.link(fill_obj)
    rim = bpy.data.lights.new("Rim", "AREA")
    rim.energy = 14
    rim.size = 0.32
    rim_obj = bpy.data.objects.new("Rim", rim)
    rim_obj.location = (0.04, 0.38, 0.30)
    scene.collection.objects.link(rim_obj)


def add_camera(scene):
    data = bpy.data.cameras.new("ItemCam")
    data.lens = 50
    cam = bpy.data.objects.new("ItemCam", data)
    scene.collection.objects.link(cam)
    scene.camera = cam
    return cam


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


def bind_to_root():
    root = bpy.data.objects.get("SuitRepairKit")
    if root is None:
        root = bpy.data.objects.new("SuitRepairKit", None)
        root.empty_display_type = "PLAIN_AXES"
        root.empty_display_size = 0.04
        bpy.context.scene.collection.objects.link(root)
    for obj in mesh_objects():
        world = obj.matrix_world.copy()
        obj.parent = root
        obj.matrix_world = world
    bpy.context.view_layer.update()
    say("bound %d parts to SuitRepairKit" % len(mesh_objects()))
    return root


def export_glb(path):
    meshes = mesh_objects()
    root = bpy.data.objects.get("SuitRepairKit")
    bpy.ops.object.select_all(action="DESELECT")
    if root is not None:
        root.select_set(True)
    for obj in meshes:
        obj.select_set(True)
    if root is not None:
        bpy.context.view_layer.objects.active = root
    elif meshes:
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
    quantize_glb_png16(path)


def build_kit():
    red_maps = prepare_maps("kit_red", plastic_map(512, 512, 101, (0.74, 0.07, 0.08), 0.05), 0.42, 0.55, 2.6)
    black_maps = prepare_maps("kit_black", plastic_map(512, 512, 102, (0.05, 0.05, 0.055), 0.05), 0.48, 0.50, 2.4)
    metal_maps = prepare_maps("kit_metal", brushed(512, 512, 103, (0.70, 0.71, 0.73), 0.05), 0.28, 0.9, 2.2)
    red, red_bsdf = principled("KitRed")
    link_maps(red, red_bsdf, red_maps, 0.04)
    black, black_bsdf = principled("KitBlack")
    link_maps(black, black_bsdf, black_maps, 0.06)
    metal, metal_bsdf = principled("KitMetal")
    link_maps(metal, metal_bsdf, metal_maps, 1.0)
    rubber = solid_mat("KitRubber", (0.04, 0.04, 0.045), 0.0, 0.78)
    bin_mat = solid_mat("KitBin", (0.07, 0.075, 0.08), 0.04, 0.34)
    cover = solid_mat("KitCover", (0.10, 0.11, 0.12), 0.02, 0.22)
    frame = solid_mat("KitFrame", (0.42, 0.43, 0.45), 0.15, 0.38)
    ink = solid_mat("KitInk", (0.92, 0.92, 0.90), 0.0, 0.38)
    latch_red = solid_mat("KitLatchRed", (0.62, 0.05, 0.06), 0.0, 0.46)

    body = assign(box((0.0, 0.0, 0.046), (0.210, 0.132, 0.084), bevel=0.008, segments=3), red)
    body.name = "KitBody"
    lip = assign(box((0.0, 0.0, 0.086), (0.214, 0.136, 0.010), bevel=0.003, segments=2), red)
    lip.name = "KitLip"

    lid = assign(box((0.0, 0.0, 0.104), (0.206, 0.128, 0.028), bevel=0.006, segments=3), black)
    lid.name = "KitLid"

    # Lid organizer: dark wells and smoked covers.
    wells = (
        (-0.062, 0.028, 0.046, 0.036),
        (-0.010, 0.028, 0.046, 0.036),
        (0.046, 0.028, 0.052, 0.036),
        (-0.062, -0.022, 0.046, 0.040),
        (-0.010, -0.022, 0.046, 0.040),
        (0.046, -0.022, 0.052, 0.040),
    )
    for i, (x, y, sx, sy) in enumerate(wells):
        rim = assign(box((x, y, 0.116), (sx + 0.006, sy + 0.006, 0.006), bevel=0.0015, segments=2), frame)
        rim.name = "KitRim%d" % i
        well = assign(box((x, y, 0.114), (sx, sy, 0.010), bevel=0.0015, segments=2), bin_mat)
        well.name = "KitWell%d" % i
        pane = assign(box((x, y, 0.120), (sx - 0.006, sy - 0.006, 0.0024), bevel=0.0008, segments=1), cover)
        pane.name = "KitCover%d" % i
    tray = assign(box((0.046, -0.022, 0.122), (0.028, 0.008, 0.004), bevel=0.001), latch_red)
    tray.name = "KitTrayBit"

    # Front panel and REPAIR KIT mark.
    panel = assign(box((0.0, -0.068, 0.046), (0.078, 0.008, 0.052), bevel=0.003, segments=2), red)
    panel.name = "KitPanel"
    grip = assign(box((0.0, -0.073, 0.028), (0.046, 0.008, 0.012), bevel=0.003, segments=2), rubber)
    grip.name = "KitFrontGrip"
    for i, z in enumerate((0.034, 0.040, 0.046)):
        ridge = assign(box((0.0, -0.072, z), (0.070, 0.003, 0.003), bevel=0.0006), red)
        ridge.name = "KitPanelRidge%d" % i
    face = (math.radians(90.0), 0.0, 0.0)
    label = make_label("REPAIR KIT", 0.0135, (0.0, -0.0735, 0.056), face, ink, "RepairKitLabel")
    say("label %s" % label.name)

    # Front latches.
    for i, x in enumerate((-0.062, 0.062)):
        base = assign(box((x, -0.070, 0.078), (0.028, 0.010, 0.030), bevel=0.002, segments=2), black)
        base.name = "KitLatch%d" % i
        for j, dx in enumerate((-0.008, -0.003, 0.003, 0.008)):
            tooth = assign(box((x + dx, -0.076, 0.068), (0.003, 0.004, 0.008), bevel=0.0005), latch_red)
            tooth.name = "KitLatchTooth%d_%d" % (i, j)
        for side, dx in (("L", -0.009), ("R", 0.009)):
            leg = assign(box((x + dx, -0.078, 0.086), (0.0032, 0.0032, 0.026), bevel=0.0006), metal)
            leg.name = "KitLatchLeg%d%s" % (i, side)
        top = assign(box((x, -0.078, 0.098), (0.021, 0.0032, 0.0032), bevel=0.0006), metal)
        top.name = "KitLatchTop%d" % i

    # Side rails and corner caps.
    for side, x in (("L", -0.108), ("R", 0.108)):
        rail = assign(box((x, 0.0, 0.050), (0.010, 0.062, 0.058), bevel=0.002, segments=2), metal)
        rail.name = "KitRail" + side
        for end, y in (("F", -0.056), ("B", 0.056)):
            cap = assign(box((x * 0.94, y, 0.050), (0.018, 0.018, 0.068), bevel=0.003, segments=2), red)
            cap.name = "KitCorner%s%s" % (side, end)

    # Feet.
    for i, (x, y) in enumerate(((-0.078, -0.046), (0.078, -0.046), (-0.078, 0.046), (0.078, 0.046))):
        foot = assign(box((x, y, 0.004), (0.028, 0.022, 0.008), bevel=0.002, segments=2), black)
        foot.name = "KitFoot%d" % i

    # Top handle.
    for side, x in (("L", -0.078), ("R", 0.078)):
        post = assign(box((x, 0.0, 0.148), (0.016, 0.018, 0.078), bevel=0.004, segments=3), black)
        post.name = "KitHandlePost" + side
        elbow = assign(box((x, 0.0, 0.186), (0.018, 0.018, 0.016), bevel=0.004, segments=3), black)
        elbow.name = "KitHandleElbow" + side
    bar_l = assign(cyl((-0.050, 0.0, 0.192), 0.007, 0.040, 24, rot=(0.0, math.radians(90.0), 0.0)), metal)
    bar_l.name = "KitHandleBarL"
    bar_r = assign(cyl((0.050, 0.0, 0.192), 0.007, 0.040, 24, rot=(0.0, math.radians(90.0), 0.0)), metal)
    bar_r.name = "KitHandleBarR"
    grip_bar = assign(cyl((0.0, 0.0, 0.192), 0.009, 0.062, 24, rot=(0.0, math.radians(90.0), 0.0)), rubber)
    grip_bar.name = "KitHandleGrip"
    for i, x in enumerate(np.linspace(-0.026, 0.026, 9)):
        rib = assign(cyl((float(x), 0.0, 0.192), 0.0102, 0.0032, 20, rot=(0.0, math.radians(90.0), 0.0)), rubber)
        rib.name = "KitHandleRib%d" % i
    for side, x in (("L", -0.078), ("R", 0.078)):
        collar = assign(cyl((x, 0.0, 0.192), 0.009, 0.016, 20, rot=(0.0, math.radians(90.0), 0.0)), black)
        collar.name = "KitHandleCollar" + side
    for obj in mesh_objects():
        if obj.data is not None:
            obj.data.name = obj.name


def finish(scene):
    low, high = center_meshes()
    bind_to_root()
    add_lights(scene)
    cam = add_camera(scene)
    center = (low + high) * 0.5
    span = max((high - low).x, (high - low).y, (high - low).z)

    scene.render.film_transparent = False
    cam.data.type = "PERSP"
    cam.data.lens = 55
    cam.location = center + mathutils.Vector((span * 0.58, -span * 1.22, span * 0.52))
    look_at(cam, center)
    render_to(scene, os.path.join(RAW, "suit_repair_kit_preview.png"), (900, 900))
    cam.location = center + mathutils.Vector((0.0, -span * 1.70, span * 0.18))
    look_at(cam, center)
    render_to(scene, os.path.join(RAW, "suit_repair_kit_front.png"), (900, 900))

    cam.data.type = "ORTHO"
    cam.data.ortho_scale = span * 1.12
    cam.location = center + mathutils.Vector((span * 0.58, -span * 1.22, span * 0.52))
    look_at(cam, center)
    scene.render.film_transparent = True
    large = os.path.join(RAW, STEM + "_item_large.png")
    render_to(scene, large, (256, 256))
    image = bpy.data.images.load(large)
    image.scale(64, 64)
    item_path = os.path.join(FIN, STEM + "_item.png")
    image.filepath_raw = item_path
    image.file_format = "PNG"
    image.save()
    say("item %s" % item_path)
    scene.render.film_transparent = False

    export_glb(os.path.join(FIN, STEM + ".glb"))
    save_blend(os.path.join(RAW, STEM + ".blend"))


def main():
    scene = clear_scene()
    build_kit()
    finish(scene)
    say("suit repair kit done")


if __name__ == "__main__":
    main()
