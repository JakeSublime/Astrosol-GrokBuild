"""Seal the helmet neck hole with a black layer.

The helmet gets a thick black disk across the neck hole. On the suit the
collar rises through that hole, so the suit floor also gets a black cap
over the collar. The cap stops short of the visor so a forward look stays clear.
"""
import math
import os
import sys

import bmesh
import bpy
import mathutils

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from quantize_maps import quantize_glb_png16

PROJECT = r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)"
WORK = os.path.join(PROJECT, "temp", "_asset-dump", "suit")
RAW = os.path.join(WORK, "raw")
HELMET_RAW = os.path.join(PROJECT, "temp", "_asset-dump", "helmet", "raw")
HELMET_FIN = os.path.join(PROJECT, "temp", "_asset-dump", "helmet", "finished")
BLEND = os.path.join(RAW, "suit_rig.blend")
GLB = os.path.join(PROJECT, "assets", "art", "equipment", "suit", "suit_with_helmet_rig.glb")
HELMET_BLEND = os.path.join(HELMET_RAW, "helmet_interior.blend")
HELMET_GLB = os.path.join(HELMET_FIN, "helmet_interior.glb")
CHECK = os.path.join(RAW, "anim_check")
DISK_THICK = 0.006
DISK_GROW = 1.02
CAP_Z = 0.608
CAP_FRONT_Y = 0.16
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
    "oxygen_leak",
)


def say(msg):
    print(msg, flush=True)


def save_blend(path):
    if os.path.exists(path):
        old = path + ".old"
        if os.path.exists(old):
            os.remove(old)
        os.replace(path, old)
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=path)
    say("saved %s" % path)


def black_floor_material(obj):
    mat = obj.data.materials[0] if obj.data.materials else None
    if mat is None:
        mat = bpy.data.materials.new("HelmetFloor")
        obj.data.materials.append(mat)
    mat.use_nodes = True
    bsdf = next((n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
    if bsdf is None:
        raise RuntimeError("neck black HelmetFloor has no Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (0.0, 0.0, 0.0, 1.0)
    bsdf.inputs["Roughness"].default_value = 1.0
    bsdf.inputs["Metallic"].default_value = 0.0
    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = 0.0
    bsdf.inputs["Alpha"].default_value = 1.0
    try:
        mat.blend_method = "OPAQUE"
    except Exception:
        pass
    mat.use_backface_culling = False
    say("HelmetFloor material black opaque")


def add_disk(bm, inv, cx, cy, radius, z0, z1):
    segs = 72
    bottom = []
    top = []
    for i in range(segs):
        a = (2.0 * math.pi * i) / segs
        x = cx + radius * math.cos(a)
        y = cy + radius * math.sin(a)
        bottom.append(bm.verts.new(inv @ mathutils.Vector((x, y, z0))))
        top.append(bm.verts.new(inv @ mathutils.Vector((x, y, z1))))
    bm.faces.new(list(reversed(bottom)))
    bm.faces.new(top)
    for i in range(segs):
        j = (i + 1) % segs
        bm.faces.new((bottom[i], bottom[j], top[j], top[i]))


def add_cap(bm, inv, x0, x1, y0, y1, z0, z1):
    corners = (
        (x0, y0, z0),
        (x1, y0, z0),
        (x1, y1, z0),
        (x0, y1, z0),
        (x0, y0, z1),
        (x1, y0, z1),
        (x1, y1, z1),
        (x0, y1, z1),
    )
    verts = [bm.verts.new(inv @ mathutils.Vector(c)) for c in corners]
    faces = (
        (0, 1, 2, 3),
        (4, 7, 6, 5),
        (0, 4, 5, 1),
        (1, 5, 6, 2),
        (2, 6, 7, 3),
        (3, 7, 4, 0),
    )
    for face in faces:
        bm.faces.new([verts[i] for i in face])


def replace_floor(obj, grow, cap):
    mesh = obj.data
    pts = [obj.matrix_world @ v.co for v in mesh.vertices]
    cx = sum(p.x for p in pts) / len(pts)
    cy = sum(p.y for p in pts) / len(pts)
    z0 = min(p.z for p in pts)
    # A previous plug may have raised the mesh. Keep the neck bottom.
    if cap:
        z0 = 0.520
        cx = 0.0
        cy = 0.036
        radius = 0.231
    else:
        radius = max(((p.x - cx) ** 2 + (p.y - cy) ** 2) ** 0.5 for p in pts) * grow
        if radius > 0.28:
            radius = 0.226 * grow
    z1 = z0 + DISK_THICK
    bm = bmesh.new()
    inv = obj.matrix_world.inverted()
    add_disk(bm, inv, cx, cy, radius, z0, z1)
    if cap:
        add_cap(bm, inv, -0.21, 0.21, -0.22, CAP_FRONT_Y, z0, CAP_Z)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    mesh.update()
    bm.free()
    say(
        "HelmetFloor black layer center %.4f %.4f radius %.4f Z %.4f..%.4f cap %s"
        % (cx, cy, radius, z0, CAP_Z if cap else z1, cap)
    )
    return CAP_Z if cap else z1


def bind_floor_head(obj):
    group = obj.vertex_groups.get("Head")
    if group is None:
        group = obj.vertex_groups.new(name="Head")
    group.add(list(range(len(obj.data.vertices))), 1.0, "REPLACE")
    missing = 0
    for vert in obj.data.vertices:
        try:
            weight = group.weight(vert.index)
        except RuntimeError:
            weight = 0.0
        if weight < 0.999:
            missing += 1
    if missing:
        raise RuntimeError("neck black HelmetFloor unbound verts %d" % missing)
    say("HelmetFloor bound to Head")


def hide_play_meshes():
    for name in ("CrackLight", "CrackHeavy"):
        obj = bpy.data.objects.get(name)
        if obj is not None:
            obj.hide_render = True
            obj.hide_set(True)
    for obj in bpy.data.objects:
        if obj.type == "MESH" and obj.name.startswith("Leak"):
            obj.hide_render = True
            obj.hide_set(True)


def export_suit(path, arm):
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


def export_helmet(path):
    names = ("HelmetRing", "HelmetFloor", "VisorGlass", "VisorShade", "CrackLight", "CrackHeavy")
    bpy.ops.object.select_all(action="DESELECT")
    ring = bpy.data.objects["HelmetRing"]
    for name in names:
        obj = bpy.data.objects.get(name)
        if obj is None:
            raise RuntimeError("neck black missing helmet mesh %s" % name)
        obj.hide_set(False)
        obj.select_set(True)
    bpy.context.view_layer.objects.active = ring
    bpy.ops.export_scene.gltf(
        filepath=path,
        export_format="GLB",
        use_selection=True,
        export_apply=True,
        export_yup=True,
        export_animations=False,
        export_skins=False,
        export_morph=False,
        export_extras=True,
        export_materials="EXPORT",
        export_texcoords=True,
        export_normals=True,
        export_cameras=False,
        export_lights=False,
    )
    say("exported %s" % path)
    quantize_glb_png16(path)


def render_forward(path, eye):
    scene = bpy.context.scene
    try:
        scene.render.engine = "BLENDER_EEVEE"
    except TypeError:
        scene.render.engine = "BLENDER_EEVEE_NEXT"
    cam = bpy.data.objects.get("NeckBlackCam")
    if cam is None:
        cam = bpy.data.objects.new("NeckBlackCam", bpy.data.cameras.new("NeckBlackCam"))
        scene.collection.objects.link(cam)
    scene.camera = cam
    cam.location = eye
    cam.rotation_mode = "XYZ"
    cam.rotation_euler = (1.57079632679, 0.0, 0.0)
    cam.data.sensor_fit = "VERTICAL"
    cam.data.angle = 1.308996939
    cam.data.clip_start = 0.01
    scene.render.resolution_x = 960
    scene.render.resolution_y = 540
    hide_play_meshes()
    os.makedirs(os.path.dirname(path), exist_ok=True)
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    say("rendered %s" % path)


def render_look_down(path, eye, pitch):
    scene = bpy.context.scene
    try:
        scene.render.engine = "BLENDER_EEVEE"
    except TypeError:
        scene.render.engine = "BLENDER_EEVEE_NEXT"
    cam = bpy.data.objects.get("NeckBlackCam")
    if cam is None:
        cam = bpy.data.objects.new("NeckBlackCam", bpy.data.cameras.new("NeckBlackCam"))
        scene.collection.objects.link(cam)
    scene.camera = cam
    cam.location = eye
    cam.rotation_mode = "XYZ"
    cam.rotation_euler = (1.57079632679 - pitch, 0.0, 0.0)
    cam.data.sensor_fit = "VERTICAL"
    cam.data.angle = 1.308996939
    cam.data.clip_start = 0.01
    scene.render.resolution_x = 960
    scene.render.resolution_y = 540
    hide_play_meshes()
    os.makedirs(os.path.dirname(path), exist_ok=True)
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    say("rendered %s" % path)


def seal_helmet():
    if not os.path.isfile(HELMET_BLEND):
        raise RuntimeError("neck black missing helmet blend %s" % HELMET_BLEND)
    bpy.ops.wm.open_mainfile(filepath=HELMET_BLEND)
    floor = bpy.data.objects.get("HelmetFloor")
    if floor is None:
        raise RuntimeError("neck black helmet blend is missing HelmetFloor")
    black_floor_material(floor)
    replace_floor(floor, DISK_GROW, False)
    hide_play_meshes()
    save_blend(HELMET_BLEND)
    export_helmet(HELMET_GLB)
    raw_copy = os.path.join(HELMET_RAW, "helmet_interior.glb")
    with open(HELMET_GLB, "rb") as src, open(raw_copy, "wb") as dst:
        dst.write(src.read())
    say("copied %s" % raw_copy)


def seal_suit():
    if not os.path.isfile(BLEND):
        raise RuntimeError("neck black missing rig %s" % BLEND)
    bpy.ops.wm.open_mainfile(filepath=BLEND)
    arm = bpy.data.objects.get("SuitRig")
    floor = bpy.data.objects.get("HelmetFloor")
    sock = bpy.data.objects.get("CameraSocket")
    if arm is None or floor is None or sock is None:
        raise RuntimeError("neck black rig is missing SuitRig, HelmetFloor, or CameraSocket")
    for needed in KEEP:
        if bpy.data.actions.get(needed) is None:
            raise RuntimeError("neck black needs the existing %s action" % needed)
    black_floor_material(floor)
    top_z = replace_floor(floor, DISK_GROW, True)
    bind_floor_head(floor)
    bpy.context.view_layer.update()
    eye = sock.matrix_world.translation.copy()
    deps = bpy.context.evaluated_depsgraph_get()
    hit, loc, _n, _i, obj, _m = bpy.context.scene.ray_cast(
        deps, eye, mathutils.Vector((0.0, 0.0, -1.0)), distance=0.4
    )
    say("down ray hit %s z %s" % (obj.name if obj else None, None if not hit else round(loc.z, 4)))
    if obj is None or obj.name != "HelmetFloor":
        raise RuntimeError("neck black downward ray missed HelmetFloor")
    if loc.z < top_z - 0.01:
        raise RuntimeError("neck black downward ray hit below the collar cap")
    render_look_down(os.path.join(CHECK, "neck_black_look_down.png"), eye, 1.15)
    render_forward(os.path.join(CHECK, "neck_black_forward.png"), eye)
    for name in KEEP:
        bpy.data.actions[name].use_fake_user = True
    hide_play_meshes()
    item = bpy.data.actions.get("hold_item")
    arm.animation_data_create()
    arm.animation_data.action = item
    bpy.context.scene.frame_set(1)
    save_blend(BLEND)
    export_suit(GLB, arm)
    say("neck black done actions %s" % ",".join(sorted(a.name for a in bpy.data.actions)))


def main():
    seal_helmet()
    seal_suit()


if __name__ == "__main__":
    main()
