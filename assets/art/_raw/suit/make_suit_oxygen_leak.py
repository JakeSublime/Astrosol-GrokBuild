"""Oxygen leak on the heavy visor crack.

The leak is its own looping clip, oxygen_leak. It is not a body pose, so
walk, jump, hold, and visor clips can keep playing. The spray starts on
the bash of CrackHeavy and follows the Head bone. CrackLight stays dry.
The leak meshes stay hidden until the heavy crack is shown.
"""
import math
import os
import sys

import bpy
import mathutils
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from quantize_maps import quantize_glb_png16

PROJECT = r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)"
WORK = os.path.join(PROJECT, "temp", "_asset-dump", "suit")
RAW = os.path.join(WORK, "raw")
FIN = os.path.join(PROJECT, "assets", "art", "equipment", "suit")
BLEND = os.path.join(RAW, "suit_rig.blend")
GLB = os.path.join(FIN, "suit_with_helmet_rig.glb")
CHECK = os.path.join(RAW, "anim_check")
VAPOR_TEX = os.path.join(RAW, "leak_vapor.png")
JET_TEX = os.path.join(RAW, "leak_jet.png")

FPS = 24
LOOP = 24
PLANES = 6
KEEP = (
    "jog_forward",
    "jog_back",
    "jump",
    "float",
    "land",
    "fall_damage",
    "visor_down",
    "visor_up",
    "hold_item",
    "hold_tool",
)
FACE_COUNT = 4
PULSE_COUNT = 5
PULSE_LIFE = 14
WISP_COUNT = 3
WISP_LIFE = 14
JET_LENGTH = 0.066
JET_NEAR = 0.009
JET_FAR = 0.032
CORE_SIZE = (0.012, 0.016)
FACE_SIZES = (0.022, 0.028, 0.034, 0.040)
PULSE_SIZE = (0.014, 0.018)
MIST_SIZE = 0.034
WISP_SIZE = 0.020
WISP_TRAVEL = 0.024


def say(msg):
    print(msg, flush=True)


def leak_objects():
    return [
        obj
        for obj in bpy.data.objects
        if obj.type == "MESH" and obj.name.startswith("Leak")
    ]


def hide_leaks(hide):
    for obj in leak_objects():
        obj.hide_render = hide
        obj.hide_set(hide)


def save_blend(path):
    if os.path.exists(path):
        old = path + ".old"
        if os.path.exists(old):
            os.remove(old)
        os.replace(path, old)
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=path)
    say("saved %s" % path)


def export_glb(path, arm):
    bpy.ops.object.select_all(action="DESELECT")
    for obj in bpy.data.objects:
        if obj.type == "MESH":
            obj.hide_set(False)
            obj.select_set(True)
    ground = bpy.data.objects.get("FallGround")
    if ground is not None:
        ground.select_set(False)
    arm.select_set(True)
    for sock_name in ("CameraSocket", "HandSocket.R", "ToolSocket.R"):
        sock = bpy.data.objects.get(sock_name)
        if sock is not None:
            sock.select_set(True)
    bpy.context.view_layer.objects.active = arm
    bpy.ops.export_scene.gltf(
        filepath=path,
        export_format="GLB",
        use_selection=True,
        export_apply=False,
        export_yup=True,
        export_animations=True,
        export_animation_mode="ACTIONS",
        export_skins=True,
        export_morph=False,
        export_extras=True,
        export_materials="EXPORT",
        export_texcoords=True,
        export_normals=True,
        export_cameras=False,
        export_lights=False,
        export_frame_range=False,
    )
    say("exported %s" % path)
    quantize_glb_png16(path)


def fbm(u, v):
    return (
        0.50
        + 0.22 * np.sin(u * 9.0 + v * 6.0)
        + 0.14 * np.sin(u * 19.0 - v * 13.0)
        + 0.09 * np.sin(u * 37.0 + v * 29.0)
        + 0.05 * np.sin(u * 61.0 - v * 47.0)
        + 0.03 * np.sin(u * 97.0 + v * 71.0)
    )


def write_image(name, path, pixels):
    height, width = pixels.shape[:2]
    image = bpy.data.images.get(name)
    if image is not None:
        bpy.data.images.remove(image)
    image = bpy.data.images.new(name, width, height, alpha=True)
    image.pixels = pixels.reshape(-1)
    image.filepath_raw = path
    image.file_format = "PNG"
    image.save()
    say("wrote %s" % path)
    return image


def border_fade(u, v, margin=0.08):
    edge_u = np.clip(np.minimum(u, 1.0 - u) / margin, 0.0, 1.0)
    edge_v = np.clip(np.minimum(v, 1.0 - v) / margin, 0.0, 1.0)
    return edge_u * edge_v


def write_vapor_texture(path):
    size = 256
    yy, xx = np.mgrid[0:size, 0:size]
    u = (xx + 0.5) / size
    v = (yy + 0.5) / size
    x = u * 2.0 - 1.0
    y = v * 2.0 - 1.0
    warp_x = x + 0.16 * (fbm(x * 2.4, y * 2.2) - 0.5)
    warp_y = y + 0.16 * (fbm(x * 2.1 + 2.7, y * 2.5 - 1.4) - 0.5)
    radius = np.sqrt(warp_x * warp_x + warp_y * warp_y)
    noise = fbm(warp_x * 3.6, warp_y * 3.4)
    lumps = (
        0.55 * np.clip(1.0 - np.sqrt((warp_x + 0.18) ** 2 + (warp_y - 0.10) ** 2) / 0.62, 0.0, 1.0)
        + 0.42 * np.clip(1.0 - np.sqrt((warp_x - 0.22) ** 2 + (warp_y + 0.16) ** 2) / 0.54, 0.0, 1.0)
        + 0.34 * np.clip(1.0 - np.sqrt((warp_x + 0.04) ** 2 + (warp_y + 0.24) ** 2) / 0.48, 0.0, 1.0)
    )
    body = np.clip(1.0 - radius / 0.92, 0.0, 1.0) ** 1.35
    core = np.clip(1.0 - radius / 0.34, 0.0, 1.0) ** 1.15
    alpha = np.clip(body * (0.42 + 0.58 * noise) * (0.55 + 0.45 * lumps) + core * 0.42, 0.0, 1.0)
    alpha *= np.clip(1.0 - (radius - 0.62) / 0.30, 0.0, 1.0)
    alpha *= border_fade(u, v, 0.12)
    rgb = 0.90 + 0.08 * core
    pixels = np.zeros((size, size, 4), dtype=np.float32)
    pixels[:, :, 0] = rgb
    pixels[:, :, 1] = rgb
    pixels[:, :, 2] = np.clip(rgb + 0.05, 0.0, 1.0)
    pixels[:, :, 3] = alpha
    return write_image("leak_vapor", path, pixels)


def write_jet_texture(path):
    size = 256
    yy, xx = np.mgrid[0:size, 0:size]
    u = (xx + 0.5) / size
    v = (yy + 0.5) / size
    warp = 0.10 * (fbm(u * 5.0, v * 6.5) - 0.5)
    across = np.abs((u + warp) * 2.0 - 1.0)
    noise = fbm(u * 7.0, v * 8.0)
    width = 0.10 + 0.78 * (v ** 0.62)
    side = np.clip(1.0 - across / np.maximum(width, 1e-4), 0.0, 1.0) ** 1.55
    along = np.clip(1.0 - v / 0.98, 0.0, 1.0) ** 0.55
    source = np.clip(1.0 - v / 0.16, 0.0, 1.0) ** 0.85
    core = np.clip(1.0 - across / np.maximum(width * 0.38, 1e-4), 0.0, 1.0) ** 1.2
    holes = np.clip(0.58 + 0.42 * fbm(u * 11.0 - v * 2.4, v * 9.0), 0.28, 1.0)
    alpha = side * along * holes * (0.48 + 0.52 * noise)
    alpha += source * side * 0.55
    alpha += core * along * 0.38
    alpha = np.clip(alpha, 0.0, 1.0)
    alpha *= np.clip(1.0 - (across - width * 0.82) / np.maximum(width * 0.18, 1e-4), 0.0, 1.0)
    alpha *= border_fade(u, v, 0.07)
    rgb = 0.90 + 0.08 * source + 0.04 * core
    pixels = np.zeros((size, size, 4), dtype=np.float32)
    pixels[:, :, 0] = np.clip(rgb, 0.0, 1.0)
    pixels[:, :, 1] = np.clip(rgb, 0.0, 1.0)
    pixels[:, :, 2] = np.clip(rgb + 0.05, 0.0, 1.0)
    pixels[:, :, 3] = alpha
    return write_image("leak_jet", path, pixels)


def vapor_material(image, name, alpha, emission):
    mat = bpy.data.materials.get(name)
    if mat is not None:
        bpy.data.materials.remove(mat)
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    if hasattr(mat, "blend_method"):
        mat.blend_method = "BLEND"
    if hasattr(mat, "surface_render_method"):
        mat.surface_render_method = "BLENDED"
    if hasattr(mat, "shadow_method"):
        mat.shadow_method = "NONE"
    mat.use_backface_culling = False
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = image
    tex.extension = "CLIP"
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 1.0
    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = 0.0
    elif "Specular" in bsdf.inputs:
        bsdf.inputs["Specular"].default_value = 0.0
    bsdf.inputs["Emission Color"].default_value = (0.92, 0.95, 1.0, 1.0)
    bsdf.inputs["Emission Strength"].default_value = emission
    alpha_mul = nt.nodes.new("ShaderNodeMath")
    alpha_mul.operation = "MULTIPLY"
    alpha_mul.inputs[1].default_value = alpha
    nt.links.new(tex.outputs["Alpha"], alpha_mul.inputs[0])
    nt.links.new(alpha_mul.outputs["Value"], bsdf.inputs["Alpha"])
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    return mat


def mark_leak(obj):
    if hasattr(obj, "visible_shadow"):
        obj.visible_shadow = False
    obj["hidden_by_default"] = 1
    obj["shows_with"] = "CrackHeavy"
    return obj


def assign_quad_uvs(mesh):
    mesh.uv_layers.new(name="UVMap")
    uv = mesh.uv_layers.active.data
    for poly in mesh.polygons:
        for loop_index, uv_co in zip(
            poly.loop_indices, ((0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0))
        ):
            uv[loop_index].uv = uv_co


def make_cross_card(name, width, length, mat):
    mesh = bpy.data.meshes.new(name)
    hw = width * 0.5
    verts = []
    faces = []
    for plane in range(PLANES):
        ang = plane * math.pi / float(PLANES)
        cx = math.cos(ang) * hw
        cz = math.sin(ang) * hw
        base = len(verts)
        verts.extend(
            [
                (-cx, 0.0, -cz),
                (cx, 0.0, cz),
                (cx, length, cz),
                (-cx, length, -cz),
            ]
        )
        faces.append((base, base + 1, base + 2, base + 3))
    mesh.from_pydata(verts, [], faces)
    assign_quad_uvs(mesh)
    mesh.materials.append(mat)
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    return mark_leak(obj)


def make_jet_card(name, length, width_near, width_far, mat):
    mesh = bpy.data.meshes.new(name)
    n = width_near * 0.5
    f = width_far * 0.5
    verts = []
    faces = []
    for plane in range(PLANES):
        ang = plane * math.pi / float(PLANES)
        nx = math.cos(ang) * n
        nz = math.sin(ang) * n
        fx = math.cos(ang) * f
        fz = math.sin(ang) * f
        base = len(verts)
        verts.extend(
            [
                (-nx, 0.0, -nz),
                (nx, 0.0, nz),
                (fx, length, fz),
                (-fx, length, -fz),
            ]
        )
        faces.append((base, base + 1, base + 2, base + 3))
    mesh.from_pydata(verts, [], faces)
    assign_quad_uvs(mesh)
    mesh.materials.append(mat)
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    return mark_leak(obj)


def make_face_card(name, size, mat):
    """Quad facing along the spray, so the leak still reads head-on."""
    mesh = bpy.data.meshes.new(name)
    hw = size * 0.5
    verts = [
        (-hw, 0.0, -hw),
        (hw, 0.0, -hw),
        (hw, 0.0, hw),
        (-hw, 0.0, hw),
    ]
    mesh.from_pydata(verts, [], [(0, 1, 2, 3)])
    assign_quad_uvs(mesh)
    mesh.materials.append(mat)
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    return mark_leak(obj)


def crack_image(crack):
    mat = crack.data.materials[0]
    for node in mat.node_tree.nodes:
        if node.type == "TEX_IMAGE" and node.image and "crack_heavy" in node.image.name:
            return node.image
    raise RuntimeError("oxygen leak missing crack_heavy image")


def bash_point(crack, outward):
    """World point and face normal on the dense bash of the heavy crack."""
    image = crack_image(crack)
    width, height = image.size
    pixels = np.array(image.pixels[:], dtype=np.float32).reshape(
        height, width, image.channels
    )
    lum = pixels[:, :, 0]
    best = (-1.0, 0.0, 0.0)
    step = 8
    for y in range(0, height - step, 4):
        for x in range(0, width - step, 4):
            score = float(lum[y : y + step, x : x + step].sum())
            if score > best[0]:
                best = (score, x + step * 0.5, y + step * 0.5)
    u_t = best[1] / (width - 1)
    v_t = best[2] / (height - 1)
    mesh = crack.data
    uv = mesh.uv_layers.active.data
    hits = []
    for poly in mesh.polygons:
        normal = crack.matrix_world.to_3x3() @ poly.normal
        if outward and normal.y < 0.5:
            continue
        if (not outward) and normal.y > -0.5:
            continue
        corners = []
        uvs = []
        for loop_index in poly.loop_indices:
            vert = mesh.vertices[mesh.loops[loop_index].vertex_index]
            corners.append(crack.matrix_world @ vert.co)
            uvs.append(uv[loop_index].uv.copy())
        us = [co.x for co in uvs]
        vs = [co.y for co in uvs]
        if u_t < min(us) - 1e-4 or u_t > max(us) + 1e-4:
            continue
        if v_t < min(vs) - 1e-4 or v_t > max(vs) + 1e-4:
            continue
        p0, p1, p2 = corners[0], corners[1], corners[2]
        a, b, c = uvs[0], uvs[1], uvs[2]
        v0 = mathutils.Vector((b.x - a.x, b.y - a.y))
        v1 = mathutils.Vector((c.x - a.x, c.y - a.y))
        v2 = mathutils.Vector((u_t - a.x, v_t - a.y))
        den = v0.x * v1.y - v1.x * v0.y
        if abs(den) < 1e-12:
            continue
        b1 = (v2.x * v1.y - v1.x * v2.y) / den
        b2 = (v0.x * v2.y - v2.x * v0.y) / den
        b0 = 1.0 - b1 - b2
        if min(b0, b1, b2) < -0.02:
            continue
        world = p0 * b0 + p1 * b1 + p2 * b2
        hits.append((world, normal.normalized()))
    if not hits:
        side = "outer" if outward else "inner"
        raise RuntimeError("oxygen leak could not find the %s heavy crack bash" % side)
    world, normal = hits[0]
    say(
        "bash %s uv %.4f %.4f world %.4f %.4f %.4f n %.3f %.3f %.3f"
        % (
            "outer" if outward else "inner",
            u_t,
            v_t,
            world.x,
            world.y,
            world.z,
            normal.x,
            normal.y,
            normal.z,
        )
    )
    return world, normal


def place_on_head(obj, arm, world_loc, normal):
    obj.parent = arm
    obj.parent_type = "BONE"
    obj.parent_bone = "Head"
    bpy.context.view_layer.update()
    rot = normal.to_track_quat("Y", "Z")
    matrix = rot.to_matrix().to_4x4()
    matrix.translation = world_loc
    obj.matrix_world = matrix
    bpy.context.view_layer.update()


def bind_action(obj, action):
    obj.animation_data_create()
    obj.animation_data.action = action
    slot = None
    for candidate in action.slots:
        ident = getattr(candidate, "identifier", "")
        display = getattr(candidate, "name_display", "")
        if obj.name == display or ident == "OB" + obj.name:
            slot = candidate
            break
    if slot is None:
        return
    if hasattr(obj.animation_data, "action_slot"):
        obj.animation_data.action_slot = slot


def clear_old_leak():
    for obj in list(leak_objects()):
        mesh = obj.data if obj.type == "MESH" else None
        bpy.data.objects.remove(obj, do_unlink=True)
        if mesh is not None:
            bpy.data.meshes.remove(mesh)
    for name in ("LeakCam", "LeakSun", "OxygenLeakCam", "OxygenLeakSun"):
        old_obj = bpy.data.objects.get(name)
        if old_obj is not None:
            data = old_obj.data
            bpy.data.objects.remove(old_obj, do_unlink=True)
            if data is not None and data.users == 0:
                if isinstance(data, bpy.types.Camera):
                    bpy.data.cameras.remove(data)
                elif isinstance(data, bpy.types.Light):
                    bpy.data.lights.remove(data)
    old = bpy.data.actions.get("oxygen_leak")
    if old is not None:
        bpy.data.actions.remove(old)


def key_leak(action, obj, frame, world_loc, scale):
    obj.animation_data_create()
    obj.animation_data.action = action
    matrix = obj.matrix_world.copy()
    matrix.translation = world_loc
    obj.matrix_world = matrix
    obj.scale = scale
    obj.keyframe_insert("location", frame=frame)
    obj.keyframe_insert("scale", frame=frame)


def build_leak(arm, crack, vapor, jet):
    clear_old_leak()
    bash, normal = bash_point(crack, True)
    inner, inner_n = bash_point(crack, False)
    origin = bash + normal * 0.0032
    mist_at = inner + inner_n * 0.0045
    core_mat = vapor_material(vapor, "LeakCore", 0.88, 0.46)
    jet_mat = vapor_material(jet, "LeakJet", 0.78, 0.38)
    face_mat = vapor_material(vapor, "LeakFace", 0.62, 0.32)
    pulse_mat = vapor_material(vapor, "LeakPulse", 0.50, 0.28)
    mist_mat = vapor_material(vapor, "LeakMist", 0.70, 0.36)
    wisp_mat = vapor_material(vapor, "LeakWisp", 0.52, 0.28)
    core = make_cross_card("LeakCore", CORE_SIZE[0], CORE_SIZE[1], core_mat)
    place_on_head(core, arm, origin, normal)
    jet_obj = make_jet_card("LeakJet", JET_LENGTH, JET_NEAR, JET_FAR, jet_mat)
    place_on_head(jet_obj, arm, origin, normal)
    faces = []
    face_homes = []
    for index, size in enumerate(FACE_SIZES):
        along = (index + 0.35) / float(FACE_COUNT)
        home = origin + normal * (JET_LENGTH * along)
        face = make_face_card("LeakFace%d" % index, size, face_mat)
        place_on_head(face, arm, home, normal)
        faces.append(face)
        face_homes.append(home)
    pulses = []
    for index in range(PULSE_COUNT):
        pulse = make_cross_card(
            "LeakPulse%d" % index, PULSE_SIZE[0], PULSE_SIZE[1], pulse_mat
        )
        place_on_head(pulse, arm, origin, normal)
        pulses.append(pulse)
    mist = make_face_card("LeakMist", MIST_SIZE, mist_mat)
    place_on_head(mist, arm, mist_at, inner_n)
    wisps = []
    for index in range(WISP_COUNT):
        wisp = make_cross_card("LeakWisp%d" % index, WISP_SIZE, WISP_SIZE, wisp_mat)
        place_on_head(wisp, arm, mist_at, inner_n)
        wisps.append(wisp)

    action = bpy.data.actions.new("oxygen_leak")
    action.use_fake_user = True
    side = normal.cross(mathutils.Vector((0.0, 0.0, 1.0)))
    if side.length < 0.001:
        side = normal.cross(mathutils.Vector((1.0, 0.0, 0.0)))
    side.normalize()
    up = side.cross(normal).normalized()
    inner_side = inner_n.cross(mathutils.Vector((0.0, 0.0, 1.0)))
    if inner_side.length < 0.001:
        inner_side = inner_n.cross(mathutils.Vector((1.0, 0.0, 0.0)))
    inner_side.normalize()
    inner_up = inner_side.cross(inner_n).normalized()

    for frame in range(1, LOOP + 2):
        t = (frame - 1) / float(LOOP)
        pulse = 1.0 + 0.08 * math.sin(t * math.tau * 2.0)
        wobble = 0.0008 * math.sin(t * math.tau * 3.0)
        key_leak(action, core, frame, origin, (pulse, pulse, pulse))
        jet_loc = origin + side * wobble
        jet_scale = (
            0.96 + 0.08 * pulse,
            0.97 + 0.07 * pulse,
            0.96 + 0.08 * pulse,
        )
        key_leak(action, jet_obj, frame, jet_loc, jet_scale)
        mist_scale = 0.92 + 0.14 * (0.5 + 0.5 * math.sin(t * math.tau * 2.0 + 0.5))
        key_leak(action, mist, frame, mist_at, (mist_scale, mist_scale, mist_scale))
        for index, face in enumerate(faces):
            phase = t * math.tau * 2.0 + index * 0.85
            face_scale = 0.90 + 0.16 * (0.5 + 0.5 * math.sin(phase))
            face_loc = (
                face_homes[index]
                + normal * (0.0016 * math.sin(phase))
                + side * (0.0011 * math.sin(phase * 1.3))
            )
            key_leak(
                action,
                face,
                frame,
                face_loc,
                (face_scale, face_scale, face_scale),
            )

    pulse_gap = LOOP / float(PULSE_COUNT)
    for index, pulse in enumerate(pulses):
        spawn = 1 + index * pulse_gap
        heading = 1.0 if index % 2 == 0 else -1.0
        lift = 0.45 if index % 3 == 0 else -0.28
        for frame in range(1, LOOP + 2):
            age = (frame - spawn) % LOOP
            if age >= PULSE_LIFE:
                world_loc = origin
                scale = (0.001, 0.001, 0.001)
            else:
                t = age / float(PULSE_LIFE - 1)
                grow = 0.72 + 0.42 * t
                fade = 1.0 if t < 0.70 else max(0.12, 1.0 - (t - 0.70) / 0.30)
                travel = JET_LENGTH * 0.92 * t
                world_loc = (
                    origin
                    + normal * travel
                    + side * (heading * 0.0024 * math.sin(t * math.pi))
                    + up * (lift * 0.0018 * math.sin(t * math.pi * 1.2))
                )
                pulse_scale = grow * fade
                scale = (pulse_scale, pulse_scale, pulse_scale)
            key_leak(action, pulse, frame, world_loc, scale)
        say("keyed LeakPulse%d" % index)

    wisp_gap = LOOP / float(WISP_COUNT)
    for index, wisp in enumerate(wisps):
        spawn = 1 + index * wisp_gap
        heading = 1.0 if index % 2 == 0 else -1.0
        lift = 0.8 if index % 2 == 0 else -0.55
        for frame in range(1, LOOP + 2):
            age = (frame - spawn) % LOOP
            if age >= WISP_LIFE:
                world_loc = mist_at
                scale = (0.001, 0.001, 0.001)
            else:
                t = age / float(WISP_LIFE - 1)
                grow = 0.70 + 0.40 * t
                fade = 1.0 if t < 0.62 else max(0.14, 1.0 - (t - 0.62) / 0.38)
                travel = WISP_TRAVEL * t
                world_loc = (
                    mist_at
                    + inner_n * (travel * 0.55)
                    + inner_side * (heading * travel * 0.42)
                    + inner_up * (lift * travel * 0.28)
                )
                wisp_scale = grow * fade
                scale = (wisp_scale, wisp_scale, wisp_scale)
            key_leak(action, wisp, frame, world_loc, scale)
        say("keyed LeakWisp%d" % index)

    for obj in leak_objects():
        bind_action(obj, action)
        if obj.animation_data is None or obj.animation_data.action_slot is None:
            raise RuntimeError("oxygen leak missing action slot for %s" % obj.name)

    bpy.context.scene.frame_set(1)
    bpy.context.view_layer.update()
    placed = core.matrix_world.translation
    if (placed - origin).length > 0.01:
        raise RuntimeError(
            "oxygen leak missed the bash %.4f %.4f %.4f"
            % (placed.x, placed.y, placed.z)
        )
    say("LeakCore world %.4f %.4f %.4f" % (placed.x, placed.y, placed.z))
    hide_leaks(True)
    return origin, normal


def look_at(cam, location, target):
    cam.location = location
    look = mathutils.Vector(target) - mathutils.Vector(location)
    cam.rotation_mode = "QUATERNION"
    cam.rotation_quaternion = look.to_track_quat("-Z", "Y")


def render_to(scene, path):
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    say("rendered %s" % path)


def render_checks(origin):
    scene = bpy.context.scene
    try:
        scene.render.engine = "BLENDER_EEVEE"
    except TypeError:
        scene.render.engine = "BLENDER_EEVEE_NEXT"
    scene.render.film_transparent = False
    scene.view_settings.view_transform = "Standard"
    if hasattr(scene, "eevee") and hasattr(scene.eevee, "use_bloom"):
        scene.eevee.use_bloom = False
    world = scene.world
    if world is None:
        world = bpy.data.worlds.new("LeakWorld")
        scene.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes.get("Background")
    if bg is not None:
        bg.inputs[0].default_value = (0.04, 0.045, 0.055, 1.0)
        bg.inputs[1].default_value = 1.0

    crack_h = bpy.data.objects["CrackHeavy"]
    crack_h.hide_set(False)
    crack_h.hide_render = False
    crack_l = bpy.data.objects["CrackLight"]
    crack_l.hide_set(True)
    crack_l.hide_render = True
    hide_leaks(False)

    sun = bpy.data.objects.get("OxygenLeakSun")
    if sun is None:
        light = bpy.data.lights.new("OxygenLeakSun", "SUN")
        light.energy = 2.4
        sun = bpy.data.objects.new("OxygenLeakSun", light)
        scene.collection.objects.link(sun)
        sun.rotation_euler = (0.7, 0.2, 0.5)
    cam = bpy.data.objects.get("OxygenLeakCam")
    if cam is None:
        cam = bpy.data.objects.new(
            "OxygenLeakCam", bpy.data.cameras.new("OxygenLeakCam")
        )
        scene.collection.objects.link(cam)
    scene.camera = cam
    os.makedirs(CHECK, exist_ok=True)

    target = (origin.x, origin.y, origin.z)
    shots = (
        ("front", (0.0, 0.72, 0.66), (0.0, 0.28, 0.66), 50, 800, 800),
        ("frontclose", (origin.x, origin.y + 0.26, origin.z), target, 62, 800, 800),
        ("side", (0.78, 0.42, 0.66), (0.0, 0.32, 0.66), 55, 800, 800),
        ("threeq", (0.42, 0.62, 0.70), (0.0, 0.32, 0.66), 50, 800, 800),
        ("close", (origin.x + 0.16, origin.y + 0.18, origin.z + 0.02), target, 70, 800, 800),
    )
    pulse = bpy.data.objects.get("LeakPulse0")
    for frame in (1, 7, 13, 19):
        scene.frame_set(frame)
        bpy.context.view_layer.update()
        if pulse is not None:
            loc = pulse.matrix_world.translation
            say(
                "frame %d LeakPulse0 %.4f %.4f %.4f scale %.3f"
                % (frame, loc.x, loc.y, loc.z, pulse.scale.x)
            )
        for name, loc, aim, lens, rx, ry in shots:
            scene.render.resolution_x = rx
            scene.render.resolution_y = ry
            cam.data.lens = lens
            cam.data.sensor_fit = "AUTO"
            look_at(cam, loc, aim)
            render_to(
                scene, os.path.join(CHECK, "oxygen_leak_%s_%02d.png" % (name, frame))
            )

    hide_leaks(True)
    scene.frame_set(1)
    scene.render.resolution_x = 800
    scene.render.resolution_y = 800
    cam.data.lens = 50
    look_at(cam, (0.0, 0.72, 0.66), (0.0, 0.28, 0.66))
    render_to(scene, os.path.join(CHECK, "oxygen_leak_front_dry.png"))
    cam.data.lens = 62
    look_at(cam, (origin.x, origin.y + 0.26, origin.z), target)
    render_to(scene, os.path.join(CHECK, "oxygen_leak_frontclose_dry.png"))
    cam.data.lens = 55
    look_at(cam, (0.78, 0.42, 0.66), (0.0, 0.32, 0.66))
    render_to(scene, os.path.join(CHECK, "oxygen_leak_side_dry.png"))
    hide_leaks(False)

    sock = bpy.data.objects.get("CameraSocket")
    if sock is None:
        raise RuntimeError("oxygen leak missing CameraSocket")
    scene.render.resolution_x = 960
    scene.render.resolution_y = 540
    cam.data.sensor_fit = "AUTO"
    cam.data.lens = 16
    cam.data.clip_start = 0.005
    cam.data.clip_end = 20.0
    ring = bpy.data.objects.get("HelmetRing")
    for frame in (1, 7, 13):
        scene.frame_set(frame)
        bpy.context.view_layer.update()
        if ring is not None:
            ring.hide_render = True
        cam.location = sock.matrix_world.translation
        cam.rotation_mode = "XYZ"
        cam.rotation_euler = (math.radians(90.0), 0.0, 0.0)
        render_to(scene, os.path.join(CHECK, "oxygen_leak_eye_%02d.png" % frame))
        if ring is not None:
            ring.hide_render = False

    hide_leaks(True)
    scene.frame_set(1)
    if ring is not None:
        ring.hide_render = True
    cam.location = sock.matrix_world.translation
    cam.rotation_mode = "XYZ"
    cam.rotation_euler = (math.radians(90.0), 0.0, 0.0)
    render_to(scene, os.path.join(CHECK, "oxygen_leak_eye_dry.png"))
    if ring is not None:
        ring.hide_render = False

    crack_h.hide_render = True
    crack_h.hide_set(True)
    hide_leaks(True)


def main():
    if not os.path.isfile(BLEND):
        raise RuntimeError("oxygen leak missing rig %s" % BLEND)
    bpy.ops.wm.open_mainfile(filepath=BLEND)
    arm = bpy.data.objects.get("SuitRig")
    if arm is None:
        raise RuntimeError("oxygen leak missing SuitRig")
    crack = bpy.data.objects.get("CrackHeavy")
    if crack is None:
        raise RuntimeError("oxygen leak missing CrackHeavy")
    for needed in KEEP:
        if bpy.data.actions.get(needed) is None:
            raise RuntimeError("oxygen leak needs the existing %s action" % needed)

    scene = bpy.context.scene
    scene.render.fps = FPS
    scene.frame_start = 1
    scene.frame_end = LOOP + 1
    bpy.context.preferences.edit.keyframe_new_interpolation_type = "LINEAR"

    vapor = write_vapor_texture(VAPOR_TEX)
    jet = write_jet_texture(JET_TEX)
    origin, _normal = build_leak(arm, crack, vapor, jet)
    render_checks(origin)

    for name in KEEP + ("oxygen_leak",):
        kept = bpy.data.actions.get(name)
        if kept is None:
            raise RuntimeError("oxygen leak lost %s" % name)
        kept.use_fake_user = True

    hide_leaks(True)
    for crack_name in ("CrackLight", "CrackHeavy"):
        obj = bpy.data.objects[crack_name]
        obj.hide_render = True
        obj.hide_set(True)

    item = bpy.data.actions.get("hold_item")
    arm.animation_data_create()
    arm.animation_data.action = item
    scene.frame_set(1)
    save_blend(BLEND)
    export_glb(GLB, arm)
    hide_leaks(True)
    say(
        "oxygen leak done actions %s"
        % ",".join(sorted(a.name for a in bpy.data.actions))
    )


if __name__ == "__main__":
    main()
