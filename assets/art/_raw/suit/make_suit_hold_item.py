"""One-handed item hold on the suit-and-helmet rig.

The right arm goes out in front of the body. The palm faces up so a
generic item can sit on the open palm. This hold is the base for the
other hand gestures. The helmet camera can just barely see the hand.
A water bottle is only a check stand-in and is not exported.
HandSocket.R is the attach point on the palm.
"""
import math
import os
import sys

import bpy
import mathutils

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from quantize_maps import quantize_glb_png16

PROJECT = r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)"
WORK = os.path.join(PROJECT, "temp", "_asset-dump", "suit")
RAW = os.path.join(WORK, "raw")
FIN = os.path.join(PROJECT, "assets", "art", "equipment", "suit")
BLEND = os.path.join(RAW, "suit_rig.blend")
GLB = os.path.join(FIN, "suit_with_helmet_rig.glb")
CHECK = os.path.join(RAW, "anim_check")
WATER = os.path.join(PROJECT, "assets", "art", "items", "supplies", "water", "water.glb")

FPS = 24
END = 2
KEEP = (
    "jog_forward",
    "jog_back",
    "jump",
    "float",
    "land",
    "fall_damage",
    "visor_down",
    "visor_up",
    "hold_tool",
)
HOLD = {
    "UpperArm.R": (62.0, 0.0, -19.0),
    "Forearm.R": (22.0, 0.0, 0.0),
    "Hand.R": (90.0, 30.0, 120.0),
    "UpperArm.L": (0.0, 0.0, 8.0),
    "Forearm.L": (16.0, 0.0, 0.0),
}
ITEM_DROP = -0.012


def say(msg):
    print(msg, flush=True)


def rad(degrees):
    return math.radians(degrees)


def clear_pose(arm):
    for bone in arm.pose.bones:
        bone.rotation_mode = "XYZ"
        bone.rotation_euler = (0.0, 0.0, 0.0)
        bone.location = (0.0, 0.0, 0.0)


def key_pose(arm, frame, pose):
    clear_pose(arm)
    for name, rot in pose.items():
        arm.pose.bones[name].rotation_euler = tuple(rad(v) for v in rot)
    for bone in arm.pose.bones:
        bone.keyframe_insert(data_path="rotation_euler", frame=frame)
        bone.keyframe_insert(data_path="location", frame=frame)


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
    standin = bpy.data.objects.get("HoldStandIn")
    if standin is not None:
        standin.select_set(False)
        for child in standin.children:
            child.select_set(False)
    arm.select_set(True)
    bpy.data.objects["CameraSocket"].select_set(True)
    bpy.data.objects["HandSocket.R"].select_set(True)
    tool_sock = bpy.data.objects.get("ToolSocket.R")
    if tool_sock is not None:
        tool_sock.select_set(True)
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


def hand_points(obj_name):
    obj = bpy.data.objects.get(obj_name)
    if obj is None:
        raise RuntimeError("hold item missing %s" % obj_name)
    group = obj.vertex_groups.get("Hand.R")
    if group is None:
        raise RuntimeError("hold item missing Hand.R weights on %s" % obj_name)
    deps = bpy.context.evaluated_depsgraph_get()
    eval_obj = obj.evaluated_get(deps)
    mesh = eval_obj.to_mesh()
    pts = []
    try:
        for vert in mesh.vertices:
            weight = 0.0
            for item in vert.groups:
                if item.group == group.index:
                    weight = item.weight
                    break
            if weight >= 0.5:
                pts.append(eval_obj.matrix_world @ vert.co)
    finally:
        eval_obj.to_mesh_clear()
    return pts


def palm_point(arm):
    soft = hand_points("SuitSoft")
    hard = hand_points("SuitHard")
    if not soft or not hard:
        raise RuntimeError("hold item found no palm verts")
    soft_c = sum(soft, mathutils.Vector()) / len(soft)
    hard_c = sum(hard, mathutils.Vector()) / len(hard)
    palm_n = (soft_c - hard_c).normalized()
    palm_pts = [p for p in soft if (p - soft_c).dot(palm_n) > 0.0]
    if not palm_pts:
        raise RuntimeError("hold item found no palm pad")
    palm_c = sum(palm_pts, mathutils.Vector()) / len(palm_pts)
    tip = max(palm_pts, key=lambda p: (p - palm_c).dot(palm_n))
    return mathutils.Vector((palm_c.x, palm_c.y, tip.z))


def add_hand_socket(arm):
    old = bpy.data.objects.get("HandSocket.R")
    if old is not None:
        bpy.data.objects.remove(old, do_unlink=True)
    empty = bpy.data.objects.new("HandSocket.R", None)
    empty.empty_display_type = "PLAIN_AXES"
    empty.empty_display_size = 0.04
    bpy.context.scene.collection.objects.link(empty)
    empty.parent = arm
    empty.parent_type = "BONE"
    empty.parent_bone = "Hand.R"
    bpy.context.view_layer.update()
    palm = palm_point(arm)
    palm.z += ITEM_DROP
    empty.matrix_world = mathutils.Matrix.Translation(palm)
    empty["attach"] = "held_item"
    empty["hand"] = "R"
    empty["hold"] = "item"
    say("HandSocket.R world %.4f %.4f %.4f" % (palm.x, palm.y, palm.z))
    return empty


def look_at(cam, loc, look):
    cam.location = loc
    cam.rotation_mode = "QUATERNION"
    direction = mathutils.Vector(look) - mathutils.Vector(loc)
    cam.rotation_quaternion = direction.to_track_quat("-Z", "Y")


def render_to(scene, path):
    scene.render.filepath = path
    scene.render.image_settings.file_format = "PNG"
    bpy.ops.render.render(write_still=True)
    say("rendered %s" % path)


def add_standin(arm):
    if not os.path.isfile(WATER):
        raise RuntimeError("hold item missing stand-in %s" % WATER)
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=WATER)
    root = bpy.data.objects.new("HoldStandIn", None)
    bpy.context.scene.collection.objects.link(root)
    for obj in list(bpy.data.objects):
        if obj not in before and obj != root:
            obj.parent = root
    palm = palm_point(arm)
    zs = []
    for obj in root.children:
        if obj.type != "MESH":
            continue
        for vert in obj.data.vertices:
            zs.append((obj.matrix_world @ vert.co).z)
    if not zs:
        raise RuntimeError("hold item stand-in has no mesh")
    root.location = mathutils.Vector((palm.x, palm.y, palm.z - min(zs) + 0.002 + ITEM_DROP))
    bpy.context.view_layer.update()
    say("stand-in water at %.3f %.3f %.3f" % tuple(root.location))
    return root


def clear_standin():
    root = bpy.data.objects.get("HoldStandIn")
    if root is None:
        return
    for child in list(root.children):
        bpy.data.objects.remove(child, do_unlink=True)
    bpy.data.objects.remove(root, do_unlink=True)


def render_checks(arm):
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_WORKBENCH"
    scene.display.shading.light = "STUDIO"
    scene.display.shading.color_type = "MATERIAL"
    scene.view_settings.view_transform = "Standard"
    for name in ("CrackLight", "CrackHeavy"):
        obj = bpy.data.objects.get(name)
        if obj is not None:
            obj.hide_render = True
            obj.hide_set(True)
    for obj in bpy.data.objects:
        if obj.type == "MESH" and obj.name.startswith("Leak"):
            obj.hide_render = True
            obj.hide_set(True)
    cam = bpy.data.objects.get("HoldCam")
    if cam is None:
        cam = bpy.data.objects.new("HoldCam", bpy.data.cameras.new("HoldCam"))
        scene.collection.objects.link(cam)
    scene.camera = cam
    os.makedirs(CHECK, exist_ok=True)
    scene.frame_set(1)
    bpy.context.view_layer.update()
    palm = palm_point(arm)
    scene.render.resolution_x = 800
    scene.render.resolution_y = 900
    cam.data.sensor_fit = "AUTO"
    cam.data.lens = 50
    look_at(cam, (0.35, 2.15, 0.32), (0.12, 0.2, 0.1))
    render_to(scene, os.path.join(CHECK, "hold_item_front.png"))
    look_at(cam, (1.7, 1.5, 0.35), (0.15, 0.2, 0.1))
    render_to(scene, os.path.join(CHECK, "hold_item_side.png"))
    scene.render.resolution_x = 800
    scene.render.resolution_y = 800
    cam.data.lens = 45
    look_at(cam, (palm.x + 0.02, palm.y - 0.12, palm.z + 0.38), (palm.x, palm.y, palm.z + 0.05))
    render_to(scene, os.path.join(CHECK, "hold_item_close.png"))
    # Helmet eye. Godot Camera3D fov 75 is vertical. Hide the helmet shell
    # for this check so the eye can look out; the shell stays on the rig.
    for name in ("VisorGlass", "VisorShade", "HelmetRing", "HelmetFloor"):
        obj = bpy.data.objects.get(name)
        if obj is not None:
            obj.hide_render = True
    sock = bpy.data.objects.get("CameraSocket")
    if sock is None:
        raise RuntimeError("hold item missing CameraSocket")
    scene.render.resolution_x = 960
    scene.render.resolution_y = 540
    cam.data.sensor_fit = "VERTICAL"
    cam.data.sensor_height = 24.0
    cam.data.lens = 12.0 / math.tan(math.radians(37.5))
    cam.data.clip_start = 0.01
    cam.location = sock.matrix_world.translation
    cam.rotation_mode = "XYZ"
    cam.rotation_euler = (math.radians(90.0), 0.0, 0.0)
    render_to(scene, os.path.join(CHECK, "hold_item_helmet.png"))
    for name in ("VisorGlass", "VisorShade", "HelmetRing", "HelmetFloor"):
        obj = bpy.data.objects.get(name)
        if obj is not None:
            obj.hide_render = False


def main():
    if not os.path.isfile(BLEND):
        raise RuntimeError("hold item missing rig %s" % BLEND)
    bpy.ops.wm.open_mainfile(filepath=BLEND)
    arm = bpy.data.objects.get("SuitRig")
    if arm is None:
        raise RuntimeError("hold item missing SuitRig")
    for needed in KEEP:
        if needed == "hold_tool":
            continue
        if bpy.data.actions.get(needed) is None:
            raise RuntimeError("hold item needs the existing %s action" % needed)

    scene = bpy.context.scene
    scene.render.fps = FPS
    scene.frame_start = 1
    scene.frame_end = END
    bpy.context.preferences.edit.keyframe_new_interpolation_type = "LINEAR"

    old = bpy.data.actions.get("hold_item")
    if old is not None:
        bpy.data.actions.remove(old)
    action = bpy.data.actions.new("hold_item")
    action.use_fake_user = True
    arm.animation_data_create()
    arm.animation_data.action = action
    key_pose(arm, 1, HOLD)
    key_pose(arm, END, HOLD)
    say("keyed hold_item")

    scene.frame_set(1)
    bpy.context.view_layer.update()
    add_hand_socket(arm)
    add_standin(arm)
    render_checks(arm)
    clear_standin()

    for name in KEEP + ("hold_item",):
        kept = bpy.data.actions.get(name)
        if kept is None:
            if name == "hold_tool":
                continue
            raise RuntimeError("hold item lost %s" % name)
        kept.use_fake_user = True

    for name in ("CrackLight", "CrackHeavy"):
        crack = bpy.data.objects.get(name)
        if crack is not None:
            crack.hide_render = True
            crack.hide_set(True)
    for obj in bpy.data.objects:
        if obj.type == "MESH" and obj.name.startswith("Leak"):
            obj.hide_render = True
            obj.hide_set(True)

    save_blend(BLEND)
    export_glb(GLB, arm)
    say("hold item done actions %s" % ",".join(sorted(a.name for a in bpy.data.actions)))


if __name__ == "__main__":
    main()
