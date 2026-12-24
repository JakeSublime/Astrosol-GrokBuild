"""Open the visor hole in HelmetRing.

The visor cut left two flat cap faces just in front of the eye. Those
faces sit on HelmetRing and hide VisorGlass from inside the helmet.
This pass deletes the caps, keeps the helmet frame, and writes the rig.
"""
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


def clear_visor_caps(ring, glass, eye):
    glass_pts = [glass.matrix_world @ v.co for v in glass.data.vertices]
    x0 = min(p.x for p in glass_pts)
    x1 = max(p.x for p in glass_pts)
    z0 = min(p.z for p in glass_pts)
    z1 = max(p.z for p in glass_pts)
    glass_y = min(p.y for p in glass_pts)
    bm = bmesh.new()
    bm.from_mesh(ring.data)
    kill = []
    for face in bm.faces:
        pts = [ring.matrix_world @ v.co for v in face.verts]
        ys = [p.y for p in pts]
        if max(ys) - min(ys) > 0.003:
            continue
        cy = sum(ys) / len(ys)
        if cy <= eye.y + 0.002 or cy >= glass_y - 0.02:
            continue
        cx = sum(p.x for p in pts) / len(pts)
        cz = sum(p.z for p in pts) / len(pts)
        if (x0 + 0.008) < cx < (x1 - 0.008) and (z0 + 0.008) < cz < (z1 - 0.008):
            kill.append(face)
    if kill:
        bmesh.ops.delete(bm, geom=kill, context="FACES")
        loose = [v for v in bm.verts if not v.link_faces]
        if loose:
            bmesh.ops.delete(bm, geom=loose, context="VERTS")
    bm.to_mesh(ring.data)
    ring.data.update()
    bm.free()
    say("%s caps removed %d" % (ring.name, len(kill)))
    return len(kill)


def first_hit(origin, direction):
    deps = bpy.context.evaluated_depsgraph_get()
    hit, loc, _n, _i, obj, _m = bpy.context.scene.ray_cast(
        deps, origin, direction, distance=0.6
    )
    if not hit or obj is None:
        return None, None
    return obj.name, (loc - origin).length


def assert_open(origin, direction, label):
    name, dist = first_hit(origin, direction)
    say("%s first hit %s dist %s" % (label, name, None if dist is None else round(dist, 4)))
    if name != "VisorGlass":
        raise RuntimeError("%s visor still blocked by %s" % (label, name))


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


def render_eye(path, origin, clip_start):
    scene = bpy.context.scene
    try:
        scene.render.engine = "BLENDER_EEVEE"
    except TypeError:
        scene.render.engine = "BLENDER_EEVEE_NEXT"
    scene.render.resolution_x = 960
    scene.render.resolution_y = 540
    scene.render.film_transparent = False
    cam = bpy.data.objects.get("OpenVisorCam")
    if cam is None:
        cam = bpy.data.objects.new("OpenVisorCam", bpy.data.cameras.new("OpenVisorCam"))
        scene.collection.objects.link(cam)
    scene.camera = cam
    cam.location = origin
    cam.rotation_mode = "XYZ"
    cam.rotation_euler = (1.57079632679, 0.0, 0.0)
    cam.data.lens = 16
    cam.data.clip_start = clip_start
    cam.data.sensor_fit = "AUTO"
    ring = bpy.data.objects.get("HelmetRing")
    if ring is not None:
        ring.hide_render = False
        ring.hide_set(False)
    glass = bpy.data.objects.get("VisorGlass")
    if glass is not None:
        glass.hide_render = False
        glass.hide_set(False)
    hide_play_meshes()
    os.makedirs(os.path.dirname(path), exist_ok=True)
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    say("rendered %s" % path)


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
            raise RuntimeError("open visor missing helmet mesh %s" % name)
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


def open_helmet():
    if not os.path.isfile(HELMET_BLEND):
        raise RuntimeError("open visor missing helmet blend %s" % HELMET_BLEND)
    bpy.ops.wm.open_mainfile(filepath=HELMET_BLEND)
    ring = bpy.data.objects.get("HelmetRing")
    glass = bpy.data.objects.get("VisorGlass")
    if ring is None or glass is None:
        raise RuntimeError("open visor helmet blend is missing HelmetRing or VisorGlass")
    eye = mathutils.Vector((0.0, 0.0, 0.0))
    removed = clear_visor_caps(ring, glass, eye)
    if removed < 1:
        raise RuntimeError("open visor found no helmet cap faces to remove")
    assert_open(eye, mathutils.Vector((0.0, 1.0, 0.0)), "helmet")
    hide_play_meshes()
    save_blend(HELMET_BLEND)
    export_helmet(HELMET_GLB)
    raw_copy = os.path.join(HELMET_RAW, "helmet_interior.glb")
    if os.path.abspath(raw_copy) != os.path.abspath(HELMET_GLB):
        with open(HELMET_GLB, "rb") as src, open(raw_copy, "wb") as dst:
            dst.write(src.read())
        say("copied %s" % raw_copy)


def open_suit():
    if not os.path.isfile(BLEND):
        raise RuntimeError("open visor missing rig %s" % BLEND)
    bpy.ops.wm.open_mainfile(filepath=BLEND)
    arm = bpy.data.objects.get("SuitRig")
    ring = bpy.data.objects.get("HelmetRing")
    glass = bpy.data.objects.get("VisorGlass")
    sock = bpy.data.objects.get("CameraSocket")
    if arm is None or ring is None or glass is None or sock is None:
        raise RuntimeError("open visor rig is missing SuitRig, HelmetRing, VisorGlass, or CameraSocket")
    for needed in KEEP:
        if bpy.data.actions.get(needed) is None:
            raise RuntimeError("open visor needs the existing %s action" % needed)
    eye = sock.matrix_world.translation.copy()
    removed = clear_visor_caps(ring, glass, eye)
    if removed < 1:
        raise RuntimeError("open visor found no suit cap faces to remove")
    # Head weights must stay on the ring after the cap faces leave.
    head = ring.vertex_groups.get("Head")
    if head is None:
        raise RuntimeError("open visor HelmetRing lost the Head group")
    missing = 0
    for vert in ring.data.vertices:
        try:
            weight = head.weight(vert.index)
        except RuntimeError:
            weight = 0.0
        if weight < 0.999:
            missing += 1
    if missing:
        raise RuntimeError("open visor HelmetRing unbound verts %d" % missing)
    assert_open(eye, mathutils.Vector((0.0, 1.0, 0.0)), "suit")
    render_eye(os.path.join(CHECK, "visor_open_eye.png"), eye, 0.005)
    render_eye(os.path.join(CHECK, "visor_open_eye_near.png"), eye, 0.05)
    for name in KEEP:
        bpy.data.actions[name].use_fake_user = True
    hide_play_meshes()
    item = bpy.data.actions.get("hold_item")
    arm.animation_data_create()
    arm.animation_data.action = item
    bpy.context.scene.frame_set(1)
    save_blend(BLEND)
    export_suit(GLB, arm)
    say("open visor done actions %s" % ",".join(sorted(a.name for a in bpy.data.actions)))


def main():
    open_helmet()
    open_suit()


if __name__ == "__main__":
    main()
