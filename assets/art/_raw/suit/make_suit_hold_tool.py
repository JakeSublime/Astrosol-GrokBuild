"""One-handed tool hold on the suit-and-helmet rig.

The right arm starts from the item-hold base and rises just enough that
the helmet camera can see the tool. The wrist matches the g9 grip look.
The glove sits to the right of the pistol grip. The grip sits against
the fingers, and the tool sits back toward the palm, closer to the
person. The matter converter is only a check stand-in and is not
exported. ToolSocket.R is the attach point at the pommel, muzzle
forward. HandSocket.R stays the item attach.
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
CONVERTER = os.path.join(
    PROJECT, "assets", "art", "equipment", "matter converter", "matter_converter.glb"
)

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
    "hold_item",
)
HOLD = {
    "UpperArm.R": (70.0, 0.0, -19.0),
    "Forearm.R": (22.0, 0.0, 0.0),
    "Hand.R": (10.0, 80.0, -20.0),
    "UpperArm.L": (0.0, 0.0, 8.0),
    "Forearm.L": (16.0, 0.0, 0.0),
}
GRIP_SINK = 0.012
# World offset from the palm pocket. Player faces +Y, so -X is left,
# -Y is toward the player, and -Z is down. The hand stays put.
TOOL_OFFSET = mathutils.Vector((-0.030, -0.022, -0.008))
# Converter local: muzzle +X, up +Z, origin at the pommel.
GRIP = mathutils.Vector((0.0031, -0.0003, 0.0279))
# Yaw so the muzzle points Blender +Y, Godot -Z after export.
TOOL_YAW = 90.0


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
    bpy.data.objects["ToolSocket.R"].select_set(True)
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
        raise RuntimeError("hold tool missing %s" % obj_name)
    group = obj.vertex_groups.get("Hand.R")
    if group is None:
        raise RuntimeError("hold tool missing Hand.R weights on %s" % obj_name)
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


def grip_pocket(arm):
    soft = hand_points("SuitSoft")
    hard = hand_points("SuitHard")
    if not soft or not hard:
        raise RuntimeError("hold tool found no palm verts")
    soft_c = sum(soft, mathutils.Vector()) / len(soft)
    hard_c = sum(hard, mathutils.Vector()) / len(hard)
    palm_n = (soft_c - hard_c).normalized()
    palm_pts = [p for p in soft if (p - soft_c).dot(palm_n) > 0.0]
    if not palm_pts:
        raise RuntimeError("hold tool found no palm pad")
    palm_c = sum(palm_pts, mathutils.Vector()) / len(palm_pts)
    pocket = palm_c - palm_n * GRIP_SINK + TOOL_OFFSET
    return pocket, palm_c, palm_n


def tool_matrix(pocket):
    rot = mathutils.Euler((0.0, 0.0, rad(TOOL_YAW)), "XYZ").to_matrix()
    origin = pocket - rot @ GRIP
    mat = rot.to_4x4()
    mat.translation = origin
    return mat


def add_tool_socket(arm, pocket):
    old = bpy.data.objects.get("ToolSocket.R")
    if old is not None:
        bpy.data.objects.remove(old, do_unlink=True)
    empty = bpy.data.objects.new("ToolSocket.R", None)
    empty.empty_display_type = "PLAIN_AXES"
    empty.empty_display_size = 0.04
    bpy.context.scene.collection.objects.link(empty)
    empty.parent = arm
    empty.parent_type = "BONE"
    empty.parent_bone = "Hand.R"
    bpy.context.view_layer.update()
    empty.matrix_world = tool_matrix(pocket)
    empty["attach"] = "held_tool"
    empty["hand"] = "R"
    empty["hold"] = "tool"
    loc = empty.matrix_world.translation
    say("ToolSocket.R world %.4f %.4f %.4f" % (loc.x, loc.y, loc.z))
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


def add_standin(pocket):
    if not os.path.isfile(CONVERTER):
        raise RuntimeError("hold tool missing stand-in %s" % CONVERTER)
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=CONVERTER)
    root = bpy.data.objects.new("HoldStandIn", None)
    bpy.context.scene.collection.objects.link(root)
    for obj in list(bpy.data.objects):
        if obj not in before and obj != root:
            obj.parent = root
    root.matrix_world = tool_matrix(pocket)
    bpy.context.view_layer.update()
    say("stand-in converter at %.3f %.3f %.3f" % tuple(root.location))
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
    pocket, palm, _palm_n = grip_pocket(arm)
    scene.render.resolution_x = 800
    scene.render.resolution_y = 900
    cam.data.sensor_fit = "AUTO"
    cam.data.lens = 50
    look_at(cam, (0.35, 2.15, 0.42), (0.12, 0.28, 0.22))
    render_to(scene, os.path.join(CHECK, "hold_tool_front.png"))
    look_at(cam, (1.7, 1.5, 0.42), (0.18, 0.32, 0.22))
    render_to(scene, os.path.join(CHECK, "hold_tool_side.png"))
    scene.render.resolution_x = 800
    scene.render.resolution_y = 800
    cam.data.lens = 50
    look_at(
        cam,
        (palm.x + 0.18, palm.y - 0.22, palm.z + 0.16),
        (palm.x, palm.y + 0.04, palm.z),
    )
    render_to(scene, os.path.join(CHECK, "hold_tool_close.png"))
    look_at(
        cam,
        (palm.x + 0.16, palm.y + 0.10, palm.z + 0.04),
        (palm.x - 0.02, palm.y, palm.z),
    )
    render_to(scene, os.path.join(CHECK, "hold_tool_grip.png"))
    look_at(
        cam,
        (palm.x - 0.22, palm.y + 0.06, palm.z + 0.08),
        (palm.x, palm.y, palm.z),
    )
    render_to(scene, os.path.join(CHECK, "hold_tool_left.png"))
    # Helmet eye. Godot Camera3D fov 75 is vertical. Hide the helmet shell
    # for this check so the eye can look out; the shell stays on the rig.
    for name in ("VisorGlass", "VisorShade", "HelmetRing", "HelmetFloor"):
        obj = bpy.data.objects.get(name)
        if obj is not None:
            obj.hide_render = True
    sock = bpy.data.objects.get("CameraSocket")
    if sock is None:
        raise RuntimeError("hold tool missing CameraSocket")
    scene.render.resolution_x = 960
    scene.render.resolution_y = 540
    cam.data.sensor_fit = "VERTICAL"
    cam.data.sensor_height = 24.0
    cam.data.lens = 12.0 / math.tan(math.radians(37.5))
    cam.data.clip_start = 0.01
    cam.location = sock.matrix_world.translation
    cam.rotation_mode = "XYZ"
    cam.rotation_euler = (math.radians(90.0), 0.0, 0.0)
    render_to(scene, os.path.join(CHECK, "hold_tool_helmet.png"))
    for name in ("VisorGlass", "VisorShade", "HelmetRing", "HelmetFloor"):
        obj = bpy.data.objects.get(name)
        if obj is not None:
            obj.hide_render = False
    say("hold tool pocket %.4f %.4f %.4f" % (pocket.x, pocket.y, pocket.z))


def main():
    if not os.path.isfile(BLEND):
        raise RuntimeError("hold tool missing rig %s" % BLEND)
    bpy.ops.wm.open_mainfile(filepath=BLEND)
    arm = bpy.data.objects.get("SuitRig")
    if arm is None:
        raise RuntimeError("hold tool missing SuitRig")
    for needed in KEEP:
        if bpy.data.actions.get(needed) is None:
            raise RuntimeError("hold tool needs the existing %s action" % needed)
    if bpy.data.objects.get("HandSocket.R") is None:
        raise RuntimeError("hold tool missing HandSocket.R")

    scene = bpy.context.scene
    scene.render.fps = FPS
    scene.frame_start = 1
    scene.frame_end = END
    bpy.context.preferences.edit.keyframe_new_interpolation_type = "LINEAR"

    old = bpy.data.actions.get("hold_tool")
    if old is not None:
        bpy.data.actions.remove(old)
    action = bpy.data.actions.new("hold_tool")
    action.use_fake_user = True
    arm.animation_data_create()
    arm.animation_data.action = action
    key_pose(arm, 1, HOLD)
    key_pose(arm, END, HOLD)
    say("keyed hold_tool")

    scene.frame_set(1)
    bpy.context.view_layer.update()
    pocket, _palm, _palm_n = grip_pocket(arm)
    add_tool_socket(arm, pocket)
    add_standin(pocket)
    render_checks(arm)
    clear_standin()

    for name in KEEP + ("hold_tool",):
        kept = bpy.data.actions.get(name)
        if kept is None:
            raise RuntimeError("hold tool lost %s" % name)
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

    item = bpy.data.actions.get("hold_item")
    arm.animation_data.action = item
    scene.frame_set(1)
    save_blend(BLEND)
    export_glb(GLB, arm)
    say("hold tool done actions %s" % ",".join(sorted(a.name for a in bpy.data.actions)))


if __name__ == "__main__":
    main()
