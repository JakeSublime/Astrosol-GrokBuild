"""Fall-damage recovery on the suit-and-helmet rig.

Both feet hit, the suit falls forward onto hands and knees, holds, plants
one foot, and stands. The ordinary land, the jump, the float, and both
jogs stay.
"""
import math
import os
import sys
import shutil

import bpy
import mathutils

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from quantize_maps import quantize_glb_png16

PROJECT = r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)"
KEPT_SUIT = os.path.join(PROJECT, "assets", "art", "_raw", "suit")
WORK = os.path.join(PROJECT, "temp", "_asset-dump", "suit")
RAW = os.path.join(WORK, "raw")
FIN = os.path.join(PROJECT, "assets", "art", "equipment", "suit")
BLEND = os.path.join(RAW, "suit_rig.blend")
GLB = os.path.join(FIN, "suit_with_helmet_rig.glb")
CHECK = os.path.join(RAW, "anim_check")

FPS = 24
END = 52
KEEP = ("jog_forward", "jog_back", "jump", "float", "land", "fall_damage")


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


def fall_poses():
    hit = {
        "Hips": {"loc": (0.0, -0.01, 0.0), "rot": (-2.0, 0.0, 0.0)},
        "Chest": {"rot": (-3.0, 0.0, 0.0)},
        "Head": {"rot": (3.0, 0.0, 0.0)},
        "Thigh.L": {"rot": (6.0, 0.0, 0.0)},
        "Thigh.R": {"rot": (6.0, 0.0, 0.0)},
        "Shin.L": {"rot": (-12.0, 0.0, 0.0)},
        "Shin.R": {"rot": (-12.0, 0.0, 0.0)},
        "Foot.L": {"rot": (2.0, 0.0, 0.0)},
        "Foot.R": {"rot": (2.0, 0.0, 0.0)},
        "UpperArm.L": {"rot": (8.0, 0.0, 12.0)},
        "UpperArm.R": {"rot": (8.0, 0.0, -12.0)},
        "Forearm.L": {"rot": (16.0, 0.0, 0.0)},
        "Forearm.R": {"rot": (16.0, 0.0, 0.0)},
    }
    buckle = {
        "Hips": {"loc": (0.0, -0.10, 0.02), "rot": (-14.0, 0.0, 0.0)},
        "Spine": {"rot": (-8.0, 0.0, 0.0)},
        "Chest": {"rot": (-16.0, 0.0, 0.0)},
        "Head": {"rot": (10.0, 0.0, 0.0)},
        "Thigh.L": {"rot": (42.0, 0.0, 0.0)},
        "Thigh.R": {"rot": (42.0, 0.0, 0.0)},
        "Shin.L": {"rot": (-78.0, 0.0, 0.0)},
        "Shin.R": {"rot": (-78.0, 0.0, 0.0)},
        "Foot.L": {"rot": (12.0, 0.0, 0.0)},
        "Foot.R": {"rot": (12.0, 0.0, 0.0)},
        "UpperArm.L": {"rot": (62.0, 0.0, 8.0)},
        "UpperArm.R": {"rot": (62.0, 0.0, -8.0)},
        "Forearm.L": {"rot": (18.0, 0.0, 0.0)},
        "Forearm.R": {"rot": (18.0, 0.0, 0.0)},
        "Hand.L": {"rot": (30.0, 10.0, 40.0)},
        "Hand.R": {"rot": (30.0, -10.0, -40.0)},
    }
    # Palms face the ground and press it. The helmet camera looks down at the backs of the hands.
    kneel = {
        "Hips": {"loc": (0.0, -0.53, 0.02), "rot": (-20.0, 0.0, 0.0)},
        "Spine": {"rot": (-16.0, 0.0, 0.0)},
        "Chest": {"rot": (-48.0, 0.0, 0.0)},
        "Neck": {"rot": (6.0, 0.0, 0.0)},
        "Head": {"rot": (-16.0, 0.0, 0.0)},
        "Thigh.L": {"rot": (72.0, 0.0, 0.0)},
        "Thigh.R": {"rot": (72.0, 0.0, 0.0)},
        "Shin.L": {"rot": (-150.0, 0.0, 0.0)},
        "Shin.R": {"rot": (-150.0, 0.0, 0.0)},
        "Foot.L": {"rot": (15.0, 0.0, 0.0)},
        "Foot.R": {"rot": (15.0, 0.0, 0.0)},
        "UpperArm.L": {"rot": (94.0, 0.0, 8.0)},
        "UpperArm.R": {"rot": (94.0, 0.0, -8.0)},
        "Forearm.L": {"rot": (2.0, 0.0, 0.0)},
        "Forearm.R": {"rot": (2.0, 0.0, 0.0)},
        "Hand.L": {"rot": (60.0, 20.0, 80.0)},
        "Hand.R": {"rot": (60.0, -20.0, -80.0)},
    }
    # Right foot comes under the hips. The left knee and the left palm stay down.
    plant = {
        "Hips": {"loc": (0.0, -0.59, 0.03), "rot": (-12.0, 0.0, 0.0)},
        "Spine": {"rot": (-8.0, 0.0, 0.0)},
        "Chest": {"rot": (-48.0, 0.0, 0.0)},
        "Neck": {"rot": (2.0, 0.0, 0.0)},
        "Head": {"rot": (-14.0, 0.0, 0.0)},
        "Thigh.R": {"rot": (110.0, 0.0, 0.0)},
        "Shin.R": {"rot": (-50.0, 0.0, 0.0)},
        "Foot.R": {"rot": (15.0, 0.0, 0.0)},
        "Thigh.L": {"rot": (76.0, 0.0, 0.0)},
        "Shin.L": {"rot": (-148.0, 0.0, 0.0)},
        "Foot.L": {"rot": (-22.0, 0.0, 0.0)},
        "UpperArm.L": {"rot": (68.0, 0.0, 10.0)},
        "UpperArm.R": {"rot": (14.0, 0.0, -10.0)},
        "Forearm.L": {"rot": (10.0, 0.0, 0.0)},
        "Forearm.R": {"rot": (16.0, 0.0, 0.0)},
        "Hand.L": {"rot": (74.0, 20.0, 70.0)},
        "Hand.R": {"rot": (12.0, -6.0, -8.0)},
    }
    rise = {
        "Hips": {"loc": (0.0, -0.02, 0.0), "rot": (-6.0, 0.0, 0.0)},
        "Chest": {"rot": (-8.0, 0.0, 0.0)},
        "Head": {"rot": (6.0, 0.0, 0.0)},
        "Thigh.L": {"rot": (28.0, 0.0, 0.0)},
        "Thigh.R": {"rot": (22.0, 0.0, 0.0)},
        "Shin.L": {"rot": (-28.0, 0.0, 0.0)},
        "Shin.R": {"rot": (-22.0, 0.0, 0.0)},
        "Foot.L": {"rot": (6.0, 0.0, 0.0)},
        "Foot.R": {"rot": (4.0, 0.0, 0.0)},
        "UpperArm.L": {"rot": (10.0, 0.0, 10.0)},
        "UpperArm.R": {"rot": (6.0, 0.0, -10.0)},
        "Forearm.L": {"rot": (18.0, 0.0, 0.0)},
        "Forearm.R": {"rot": (16.0, 0.0, 0.0)},
    }
    stand = {
        "Hips": {"loc": (0.0, 0.0, 0.0), "rot": (-2.0, 0.0, 0.0)},
        "Chest": {"rot": (-3.0, 0.0, 0.0)},
        "Head": {"rot": (2.0, 0.0, 0.0)},
        "Thigh.L": {"rot": (4.0, 0.0, 0.0)},
        "Thigh.R": {"rot": (4.0, 0.0, 0.0)},
        "Shin.L": {"rot": (-6.0, 0.0, 0.0)},
        "Shin.R": {"rot": (-6.0, 0.0, 0.0)},
        "UpperArm.L": {"rot": (0.0, 0.0, 8.0)},
        "UpperArm.R": {"rot": (0.0, 0.0, -8.0)},
        "Forearm.L": {"rot": (16.0, 0.0, 0.0)},
        "Forearm.R": {"rot": (16.0, 0.0, 0.0)},
    }
    return (
        (1, hit),
        (8, buckle),
        (20, kneel),
        (28, kneel),
        (36, plant),
        (44, rise),
        (52, stand),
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
    ground = bpy.data.objects.get("FallGround")
    if ground is not None:
        ground.select_set(False)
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


def render_to(scene, path, loc, look):
    cam = bpy.data.objects.get("FallCam")
    if cam is None:
        cam = bpy.data.objects.new("FallCam", bpy.data.cameras.new("FallCam"))
        scene.collection.objects.link(cam)
        cam.data.lens = 40
        cam.data.clip_start = 0.01
        cam.data.clip_end = 100.0
    scene.camera = cam
    cam.location = loc
    cam.rotation_mode = "QUATERNION"
    direction = mathutils.Vector(look) - mathutils.Vector(loc)
    cam.rotation_quaternion = direction.to_track_quat("-Z", "Y")
    scene.render.resolution_x = 900
    scene.render.resolution_y = 900
    scene.render.filepath = path
    scene.render.image_settings.file_format = "PNG"
    bpy.ops.render.render(write_still=True)
    say("rendered %s" % path)


def render_checks():
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_WORKBENCH"
    scene.display.shading.light = "STUDIO"
    scene.display.shading.color_type = "MATERIAL"
    for name in ("CrackLight", "CrackHeavy"):
        obj = bpy.data.objects.get(name)
        if obj is not None:
            obj.hide_render = True
    for obj in bpy.data.objects:
        if obj.type == "MESH" and obj.name.startswith("Leak"):
            obj.hide_render = True
            obj.hide_set(True)
    os.makedirs(CHECK, exist_ok=True)
    if bpy.data.objects.get("FallGround") is None:
        bpy.ops.mesh.primitive_plane_add(size=6.0, location=(0.0, 0.5, -0.86))
        bpy.context.object.name = "FallGround"
    for frame in (1, 8, 20, 28, 36, 44, 52):
        scene.frame_set(frame)
        bpy.context.view_layer.update()
        render_to(
            scene,
            os.path.join(CHECK, "fall_%02d.png" % frame),
            (2.7, 0.35, -0.1),
            (0.0, 0.12, -0.2),
        )


def main():
    if not os.path.isfile(BLEND):
        raise RuntimeError("fall missing rig %s" % BLEND)
    bpy.ops.wm.open_mainfile(filepath=BLEND)
    arm = bpy.data.objects.get("SuitRig")
    if arm is None:
        raise RuntimeError("fall missing SuitRig")
    for needed in ("jog_forward", "jog_back", "jump", "float", "land"):
        if bpy.data.actions.get(needed) is None:
            raise RuntimeError("fall needs the existing %s action" % needed)

    scene = bpy.context.scene
    scene.render.fps = FPS
    scene.frame_start = 1
    scene.frame_end = END

    old = bpy.data.actions.get("fall_damage")
    if old is not None:
        bpy.data.actions.remove(old)
    action = bpy.data.actions.new("fall_damage")
    action.use_fake_user = True
    arm.animation_data_create()
    arm.animation_data.action = action
    for frame, pose in fall_poses():
        key_pose(arm, frame, pose)
        say("keyed fall_damage frame %d" % frame)

    for name in KEEP:
        kept = bpy.data.actions.get(name)
        if kept is None:
            raise RuntimeError("fall lost %s" % name)
        kept.use_fake_user = True

    save_blend(BLEND)
    export_glb(GLB, arm)
    render_checks()
    say("fall done actions %s" % ",".join(sorted(a.name for a in bpy.data.actions)))


if __name__ == "__main__":
    main()
