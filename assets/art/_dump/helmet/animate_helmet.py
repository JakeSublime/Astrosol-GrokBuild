# Visor down and up on the helmet, plus a Head bone and CameraSocket at the eye.
# The static helmet_interior.blend stays as it is.

import math
import os
import shutil

import bpy
import mathutils

DUMP = r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)\assets\art\_dump\helmet"
RAW = os.path.join(DUMP, "raw")
FIN = os.path.join(DUMP, "finished")
SRC = os.path.join(RAW, "helmet_interior.blend")
BLEND = os.path.join(RAW, "helmet_anim.blend")
GLB = os.path.join(FIN, "helmet_anim.glb")
FPS = 24
MESHES = ("HelmetRing", "HelmetFloor", "VisorGlass", "VisorShade", "CrackLight", "CrackHeavy")


def say(text):
    print(text, flush=True)


def save_blend(path):
    if os.path.exists(path):
        old = path + ".old"
        if os.path.exists(old):
            os.remove(old)
        os.replace(path, old)
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=path)
    say("saved %s" % path)


def bone_parent(obj, arm, bone_name):
    world = obj.matrix_world.copy()
    obj.parent = arm
    obj.parent_type = "BONE"
    obj.parent_bone = bone_name
    bpy.context.view_layer.update()
    obj.matrix_world = world
    bpy.context.view_layer.update()


def build_rig():
    data = bpy.data.armatures.new("HelmetRig")
    arm = bpy.data.objects.new("HelmetRig", data)
    bpy.context.scene.collection.objects.link(arm)
    bpy.context.view_layer.objects.active = arm
    arm.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    head = data.edit_bones.new("Head")
    head.head = (0.0, -0.02, -0.08)
    head.tail = (0.0, 0.02, 0.16)
    bpy.ops.object.mode_set(mode="OBJECT")
    return arm


def make_camera_socket(arm):
    cam_data = bpy.data.cameras.new("CameraSocket")
    cam_data.sensor_fit = "VERTICAL"
    cam_data.angle = math.radians(75.0)
    cam_data.clip_start = 0.05
    cam_data.clip_end = 4000.0
    cam = bpy.data.objects.new("CameraSocket", cam_data)
    bpy.context.scene.collection.objects.link(cam)
    cam.location = (0.0, 0.0, 0.0)
    cam.rotation_mode = "XYZ"
    cam.rotation_euler = (math.radians(90.0), 0.0, 0.0)
    bone_parent(cam, arm, "Head")
    cam["camera_socket"] = 1
    return cam


def key_shade(shade, name, lowering):
    shade.animation_data_create()
    action = bpy.data.actions.new(name)
    action.use_fake_user = True
    shade.animation_data.action = action
    shade.rotation_mode = "XYZ"
    shade.rotation_euler = (0.0, 0.0, 0.0)
    slide = float(shade.get("slide_down", 0.9944))
    frames = 36
    for frame in range(1, frames + 1):
        if lowering:
            amount = 0.0 if frame < 12 else (1.0 if frame > 26 else (frame - 12) / 14.0)
        else:
            amount = 1.0 if frame < 12 else (0.0 if frame > 26 else 1.0 - (frame - 12) / 14.0)
        shade.rotation_euler = (-slide * amount, 0.0, 0.0)
        shade.keyframe_insert("rotation_euler", frame=frame)
    track = shade.animation_data.nla_tracks.new()
    track.name = name
    strip = track.strips.new(name, 1, action)
    strip.action_frame_start = 1
    strip.action_frame_end = frames
    say("clip %s" % name)


def main():
    bpy.ops.wm.open_mainfile(filepath=SRC)
    for obj in list(bpy.data.objects):
        if obj.type in {"LIGHT", "CAMERA"}:
            bpy.data.objects.remove(obj, do_unlink=True)
    arm = build_rig()
    for name in MESHES:
        obj = bpy.data.objects.get(name)
        if obj is None:
            say("helmet mesh missing %s" % name)
            continue
        bone_parent(obj, arm, "Head")
    make_camera_socket(arm)
    shade = bpy.data.objects["VisorShade"]
    shade.rotation_mode = "XYZ"
    key_shade(shade, "visor_down", True)
    key_shade(shade, "visor_up", False)
    shade.rotation_euler = (0.0, 0.0, 0.0)
    for name in ("CrackLight", "CrackHeavy"):
        crack = bpy.data.objects[name]
        crack.hide_set(True)
        crack.hide_render = True
    bpy.ops.object.select_all(action="DESELECT")
    for name in MESHES + ("HelmetRig", "CameraSocket"):
        obj = bpy.data.objects[name]
        obj.hide_set(False)
        obj.select_set(True)
    bpy.context.view_layer.objects.active = arm
    bpy.ops.export_scene.gltf(
        filepath=GLB,
        export_format="GLB",
        use_selection=True,
        export_apply=False,
        export_yup=True,
        export_animations=True,
        export_animation_mode="ACTIONS",
        export_nla_strips=False,
        export_skins=False,
        export_extras=True,
        export_materials="EXPORT",
        export_texcoords=True,
        export_normals=True,
        export_cameras=True,
        export_lights=False,
    )
    shutil.copy2(GLB, os.path.join(RAW, "helmet_anim.glb"))
    say("exported %s" % GLB)
    save_blend(BLEND)


if __name__ == "__main__":
    main()
