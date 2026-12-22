"""Backward jog on the suit-and-helmet rig.

The cycle stays in place. Forward is +Y, so a backward step uses a
negative thigh swing. jog_forward is left in place.
"""
import math
import os
import sys
import shutil

import bpy

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from quantize_maps import quantize_glb_png16

PROJECT = r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)"
KEPT_SUIT = os.path.join(PROJECT, "assets", "art", "_raw", "suit")
WORK = os.path.join(PROJECT, "temp", "_asset-dump", "suit")
RAW = os.path.join(WORK, "raw")
FIN = os.path.join(PROJECT, "assets", "art", "equipment", "suit")
BLEND = os.path.join(RAW, "suit_rig.blend")
GLB = os.path.join(FIN, "suit_with_helmet_rig.glb")

FPS = 24
END = 24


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
    for name, values in pose.items():
        bone = arm.pose.bones[name]
        if "rot" in values:
            bone.rotation_euler = tuple(rad(v) for v in values["rot"])
        if "loc" in values:
            bone.location = values["loc"]
    for bone in arm.pose.bones:
        bone.keyframe_insert(data_path="rotation_euler", frame=frame)
        bone.keyframe_insert(data_path="location", frame=frame)


def jog_back_poses():
    # Frame 1 and 25: left foot reaches back. Frame 13: right foot reaches back.
    left_contact = {
        "Hips": {"loc": (0.0, -0.028, 0.0), "rot": (3.0, 0.0, -3.0)},
        "Chest": {"rot": (5.0, 0.0, 2.0)},
        "Head": {"rot": (-4.0, 0.0, -1.0)},
        "Thigh.L": {"rot": (-28.0, 0.0, 0.0)},
        "Shin.L": {"rot": (-36.0, 0.0, 0.0)},
        "Foot.L": {"rot": (-8.0, 0.0, 0.0)},
        "Thigh.R": {"rot": (22.0, 0.0, 0.0)},
        "Shin.R": {"rot": (-8.0, 0.0, 0.0)},
        "Foot.R": {"rot": (4.0, 0.0, 0.0)},
        "UpperArm.L": {"rot": (16.0, 0.0, 10.0)},
        "Forearm.L": {"rot": (22.0, 0.0, 0.0)},
        "Hand.L": {"rot": (4.0, 0.0, 0.0)},
        "UpperArm.R": {"rot": (-14.0, 0.0, -10.0)},
        "Forearm.R": {"rot": (18.0, 0.0, 0.0)},
        "Hand.R": {"rot": (4.0, 0.0, 0.0)},
    }
    left_pass = {
        "Hips": {"loc": (0.0, 0.022, 0.0), "rot": (4.0, 0.0, 0.0)},
        "Chest": {"rot": (6.0, 0.0, 0.0)},
        "Head": {"rot": (-5.0, 0.0, 0.0)},
        "Thigh.L": {"rot": (-32.0, 0.0, 0.0)},
        "Shin.L": {"rot": (-72.0, 0.0, 0.0)},
        "Foot.L": {"rot": (6.0, 0.0, 0.0)},
        "Thigh.R": {"rot": (6.0, 0.0, 0.0)},
        "Shin.R": {"rot": (-10.0, 0.0, 0.0)},
        "Foot.R": {"rot": (-2.0, 0.0, 0.0)},
        "UpperArm.L": {"rot": (4.0, 0.0, 10.0)},
        "Forearm.L": {"rot": (20.0, 0.0, 0.0)},
        "Hand.L": {"rot": (4.0, 0.0, 0.0)},
        "UpperArm.R": {"rot": (-3.0, 0.0, -10.0)},
        "Forearm.R": {"rot": (20.0, 0.0, 0.0)},
        "Hand.R": {"rot": (4.0, 0.0, 0.0)},
    }
    right_contact = {
        "Hips": {"loc": (0.0, -0.028, 0.0), "rot": (3.0, 0.0, 3.0)},
        "Chest": {"rot": (5.0, 0.0, -2.0)},
        "Head": {"rot": (-4.0, 0.0, 1.0)},
        "Thigh.R": {"rot": (-28.0, 0.0, 0.0)},
        "Shin.R": {"rot": (-36.0, 0.0, 0.0)},
        "Foot.R": {"rot": (-8.0, 0.0, 0.0)},
        "Thigh.L": {"rot": (22.0, 0.0, 0.0)},
        "Shin.L": {"rot": (-8.0, 0.0, 0.0)},
        "Foot.L": {"rot": (4.0, 0.0, 0.0)},
        "UpperArm.R": {"rot": (16.0, 0.0, -10.0)},
        "Forearm.R": {"rot": (22.0, 0.0, 0.0)},
        "Hand.R": {"rot": (4.0, 0.0, 0.0)},
        "UpperArm.L": {"rot": (-14.0, 0.0, 10.0)},
        "Forearm.L": {"rot": (18.0, 0.0, 0.0)},
        "Hand.L": {"rot": (4.0, 0.0, 0.0)},
    }
    right_pass = {
        "Hips": {"loc": (0.0, 0.022, 0.0), "rot": (4.0, 0.0, 0.0)},
        "Chest": {"rot": (6.0, 0.0, 0.0)},
        "Head": {"rot": (-5.0, 0.0, 0.0)},
        "Thigh.R": {"rot": (-32.0, 0.0, 0.0)},
        "Shin.R": {"rot": (-72.0, 0.0, 0.0)},
        "Foot.R": {"rot": (6.0, 0.0, 0.0)},
        "Thigh.L": {"rot": (6.0, 0.0, 0.0)},
        "Shin.L": {"rot": (-10.0, 0.0, 0.0)},
        "Foot.L": {"rot": (-2.0, 0.0, 0.0)},
        "UpperArm.R": {"rot": (4.0, 0.0, -10.0)},
        "Forearm.R": {"rot": (20.0, 0.0, 0.0)},
        "Hand.R": {"rot": (4.0, 0.0, 0.0)},
        "UpperArm.L": {"rot": (-3.0, 0.0, 10.0)},
        "Forearm.L": {"rot": (20.0, 0.0, 0.0)},
        "Hand.L": {"rot": (4.0, 0.0, 0.0)},
    }
    return (
        (1, left_contact),
        (7, left_pass),
        (13, right_contact),
        (19, right_pass),
        (25, left_contact),
    )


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
    arm.select_set(True)
    bpy.data.objects["CameraSocket"].select_set(True)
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


def main():
    if not os.path.isfile(BLEND):
        raise RuntimeError("backward jog missing rig %s" % BLEND)
    bpy.ops.wm.open_mainfile(filepath=BLEND)
    arm = bpy.data.objects.get("SuitRig")
    if arm is None or bpy.data.actions.get("jog_forward") is None:
        raise RuntimeError("backward jog needs the existing jog_forward action")

    scene = bpy.context.scene
    scene.render.fps = FPS
    scene.frame_start = 1
    scene.frame_end = END

    old = bpy.data.actions.get("jog_back")
    if old is not None:
        bpy.data.actions.remove(old)
    action = bpy.data.actions.new("jog_back")
    arm.animation_data_create()
    arm.animation_data.action = action

    for frame, pose in jog_back_poses():
        key_pose(arm, frame, pose)
        say("keyed jog_back frame %d" % frame)

    for action_name in ("jog_forward", "jog_back"):
        kept = bpy.data.actions.get(action_name)
        if kept is None:
            raise RuntimeError("backward jog lost %s" % action_name)
        kept.use_fake_user = True

    save_blend(BLEND)
    export_glb(GLB, arm)
    say("backward jog done actions %s" % ",".join(item.name for item in bpy.data.actions))


if __name__ == "__main__":
    main()
