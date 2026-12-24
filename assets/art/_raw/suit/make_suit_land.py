"""Landing on the suit-and-helmet rig.

A short one-shot from the airborne knee bend, through the absorb, back to
the jump's ready stance. The jump, the float, and both jogs stay.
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
END = 14
KEEP = ("jog_forward", "jog_back", "jump", "float", "land")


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


def land_poses():
    # Frame 1 is the float, both knees bent. Frame 14 matches the jump ready pose.
    incoming = {
        "Hips": {"loc": (0.0, -0.012, 0.0), "rot": (-2.0, 0.0, 0.0)},
        "Chest": {"rot": (-4.0, 0.0, 0.0)},
        "Head": {"rot": (4.0, 0.0, 0.0)},
        "Thigh.L": {"rot": (14.0, 0.0, 0.0)},
        "Thigh.R": {"rot": (14.0, 0.0, 0.0)},
        "Shin.L": {"rot": (-42.0, 0.0, 0.0)},
        "Shin.R": {"rot": (-42.0, 0.0, 0.0)},
        "Foot.L": {"rot": (6.0, 0.0, 0.0)},
        "Foot.R": {"rot": (6.0, 0.0, 0.0)},
        "UpperArm.L": {"rot": (4.0, 0.0, 14.0)},
        "UpperArm.R": {"rot": (4.0, 0.0, -14.0)},
        "Forearm.L": {"rot": (18.0, 0.0, 0.0)},
        "Forearm.R": {"rot": (18.0, 0.0, 0.0)},
        "Hand.L": {"rot": (4.0, 0.0, 0.0)},
        "Hand.R": {"rot": (4.0, 0.0, 0.0)},
    }
    plant = {
        "Hips": {"loc": (0.0, -0.032, 0.0), "rot": (-4.0, 0.0, 0.0)},
        "Chest": {"rot": (-8.0, 0.0, 0.0)},
        "Head": {"rot": (6.0, 0.0, 0.0)},
        "Thigh.L": {"rot": (24.0, 0.0, 0.0)},
        "Thigh.R": {"rot": (24.0, 0.0, 0.0)},
        "Shin.L": {"rot": (-54.0, 0.0, 0.0)},
        "Shin.R": {"rot": (-54.0, 0.0, 0.0)},
        "Foot.L": {"rot": (8.0, 0.0, 0.0)},
        "Foot.R": {"rot": (8.0, 0.0, 0.0)},
        "UpperArm.L": {"rot": (-8.0, 0.0, 12.0)},
        "UpperArm.R": {"rot": (-8.0, 0.0, -12.0)},
        "Forearm.L": {"rot": (22.0, 0.0, 0.0)},
        "Forearm.R": {"rot": (22.0, 0.0, 0.0)},
        "Hand.L": {"rot": (4.0, 0.0, 0.0)},
        "Hand.R": {"rot": (4.0, 0.0, 0.0)},
    }
    absorb = {
        "Hips": {"loc": (0.0, -0.055, 0.0), "rot": (-8.0, 0.0, 0.0)},
        "Chest": {"rot": (-12.0, 0.0, 0.0)},
        "Head": {"rot": (10.0, 0.0, 0.0)},
        "Thigh.L": {"rot": (34.0, 0.0, 0.0)},
        "Thigh.R": {"rot": (34.0, 0.0, 0.0)},
        "Shin.L": {"rot": (-68.0, 0.0, 0.0)},
        "Shin.R": {"rot": (-68.0, 0.0, 0.0)},
        "Foot.L": {"rot": (10.0, 0.0, 0.0)},
        "Foot.R": {"rot": (10.0, 0.0, 0.0)},
        "UpperArm.L": {"rot": (-16.0, 0.0, 10.0)},
        "UpperArm.R": {"rot": (-16.0, 0.0, -10.0)},
        "Forearm.L": {"rot": (24.0, 0.0, 0.0)},
        "Forearm.R": {"rot": (24.0, 0.0, 0.0)},
        "Hand.L": {"rot": (4.0, 0.0, 0.0)},
        "Hand.R": {"rot": (4.0, 0.0, 0.0)},
    }
    rise = {
        "Hips": {"loc": (0.0, -0.02, 0.0), "rot": (-3.0, 0.0, 0.0)},
        "Chest": {"rot": (-5.0, 0.0, 0.0)},
        "Head": {"rot": (4.0, 0.0, 0.0)},
        "Thigh.L": {"rot": (12.0, 0.0, 0.0)},
        "Thigh.R": {"rot": (12.0, 0.0, 0.0)},
        "Shin.L": {"rot": (-24.0, 0.0, 0.0)},
        "Shin.R": {"rot": (-24.0, 0.0, 0.0)},
        "Foot.L": {"rot": (2.0, 0.0, 0.0)},
        "Foot.R": {"rot": (2.0, 0.0, 0.0)},
        "UpperArm.L": {"rot": (-4.0, 0.0, 10.0)},
        "UpperArm.R": {"rot": (-4.0, 0.0, -10.0)},
        "Forearm.L": {"rot": (18.0, 0.0, 0.0)},
        "Forearm.R": {"rot": (18.0, 0.0, 0.0)},
        "Hand.L": {"rot": (4.0, 0.0, 0.0)},
        "Hand.R": {"rot": (4.0, 0.0, 0.0)},
    }
    ready = {
        "Hips": {"loc": (0.0, 0.0, 0.0), "rot": (-2.0, 0.0, 0.0)},
        "Chest": {"rot": (-3.0, 0.0, 0.0)},
        "Head": {"rot": (2.0, 0.0, 0.0)},
        "Thigh.L": {"rot": (4.0, 0.0, 0.0)},
        "Thigh.R": {"rot": (4.0, 0.0, 0.0)},
        "Shin.L": {"rot": (-6.0, 0.0, 0.0)},
        "Shin.R": {"rot": (-6.0, 0.0, 0.0)},
        "Forearm.L": {"rot": (16.0, 0.0, 0.0)},
        "Forearm.R": {"rot": (16.0, 0.0, 0.0)},
        "UpperArm.L": {"rot": (0.0, 0.0, 8.0)},
        "UpperArm.R": {"rot": (0.0, 0.0, -8.0)},
        "Hand.L": {"rot": (4.0, 0.0, 0.0)},
        "Hand.R": {"rot": (4.0, 0.0, 0.0)},
    }
    return (
        (1, incoming),
        (4, plant),
        (7, absorb),
        (10, rise),
        (14, ready),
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


def render_to(scene, path, loc, look, size):
    cam = bpy.data.objects.get("LandCam")
    if cam is None:
        cam = bpy.data.objects.new("LandCam", bpy.data.cameras.new("LandCam"))
        scene.collection.objects.link(cam)
        cam.data.lens = 50
        cam.data.clip_start = 0.01
        cam.data.clip_end = 100.0
    scene.camera = cam
    cam.location = loc
    cam.rotation_mode = "QUATERNION"
    direction = mathutils.Vector(look) - mathutils.Vector(loc)
    cam.rotation_quaternion = direction.to_track_quat("-Z", "Y")
    scene.render.resolution_x = size[0]
    scene.render.resolution_y = size[1]
    scene.render.filepath = path
    scene.render.image_settings.file_format = "PNG"
    scene.render.film_transparent = False
    bpy.ops.render.render(write_still=True)
    say("rendered %s" % path)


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
    for obj in bpy.data.objects:
        if obj.type == "MESH" and obj.name.startswith("Leak"):
            obj.hide_render = True
            obj.hide_set(True)
    os.makedirs(CHECK, exist_ok=True)
    shots = (
        (1, "land_01.png", (1.8, -2.2, 0.35)),
        (4, "land_04.png", (1.8, -2.2, 0.35)),
        (7, "land_07.png", (1.8, -2.2, 0.35)),
        (7, "land_07_side.png", (2.5, 0.15, 0.2)),
        (14, "land_14.png", (1.8, -2.2, 0.35)),
    )
    for frame, filename, loc in shots:
        scene.frame_set(frame)
        bpy.context.view_layer.update()
        render_to(scene, os.path.join(CHECK, filename), loc, (0.0, 0.0, 0.05), (900, 1100))


def main():
    if not os.path.isfile(BLEND):
        raise RuntimeError("land missing rig %s" % BLEND)
    bpy.ops.wm.open_mainfile(filepath=BLEND)
    arm = bpy.data.objects.get("SuitRig")
    if arm is None:
        raise RuntimeError("land missing SuitRig")
    for needed in ("jog_forward", "jog_back", "jump", "float"):
        if bpy.data.actions.get(needed) is None:
            raise RuntimeError("land needs the existing %s action" % needed)
    if bpy.data.objects["SuitSoft"].get("wrist_turn_deg") != 75:
        raise RuntimeError("land expected the gloves already turned at the wrist")

    scene = bpy.context.scene
    scene.render.fps = FPS
    scene.frame_start = 1
    scene.frame_end = END

    old = bpy.data.actions.get("land")
    if old is not None:
        bpy.data.actions.remove(old)
    action = bpy.data.actions.new("land")
    action.use_fake_user = True
    arm.animation_data_create()
    arm.animation_data.action = action
    for frame, pose in land_poses():
        key_pose(arm, frame, pose)
        say("keyed land frame %d" % frame)

    for name in KEEP:
        kept = bpy.data.actions.get(name)
        if kept is None:
            raise RuntimeError("land lost %s" % name)
        kept.use_fake_user = True

    save_blend(BLEND)
    export_glb(GLB, arm)
    render_checks(arm)
    say("land done actions %s" % ",".join(sorted(a.name for a in bpy.data.actions)))


if __name__ == "__main__":
    main()
