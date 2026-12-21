"""Render the turned gloves. Does not move any vertices."""
import os

import bpy
import mathutils

RAW = r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)\assets\art\_dump\suit\raw"
CHECK = os.path.join(RAW, "anim_check")
RIG = os.path.join(RAW, "suit_rig.blend")


def say(msg):
    print(msg, flush=True)


def rest_pose(arm):
    if arm.animation_data is not None:
        arm.animation_data.action = None
    for bone in arm.pose.bones:
        bone.rotation_mode = "XYZ"
        bone.rotation_euler = (0.0, 0.0, 0.0)
        bone.location = (0.0, 0.0, 0.0)


def render_to(scene, path, loc, look, size):
    cam = bpy.data.objects.get("HandTurnCam")
    if cam is None:
        cam = bpy.data.objects.new("HandTurnCam", bpy.data.cameras.new("HandTurnCam"))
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


def main():
    bpy.ops.wm.open_mainfile(filepath=RIG)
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
        if obj.type == "MESH" and obj.name not in {"CrackLight", "CrackHeavy"}:
            obj.hide_render = False
            obj.hide_set(False)
    arm = bpy.data.objects["SuitRig"]
    rest_pose(arm)
    bpy.context.view_layer.update()
    os.makedirs(CHECK, exist_ok=True)
    render_to(scene, os.path.join(CHECK, "hands_front.png"), (0.0, -2.5, 0.2), (0.0, 0.02, 0.1), (900, 1200))
    render_to(scene, os.path.join(CHECK, "hands_side.png"), (2.4, 0.2, 0.15), (0.0, 0.02, 0.1), (900, 1200))
    render_to(scene, os.path.join(CHECK, "hands_close.png"), (0.72, -0.42, -0.02), (0.33, 0.06, -0.2), (900, 900))
    shots = (
        ("jog_forward", 7, "hands_jog_forward.png"),
        ("jog_back", 7, "hands_jog_back.png"),
        ("jump", 6, "hands_jump.png"),
        ("float", 12, "hands_float.png"),
    )
    for name, frame, filename in shots:
        arm.animation_data.action = bpy.data.actions[name]
        scene.frame_set(frame)
        bpy.context.view_layer.update()
        render_to(
            scene,
            os.path.join(CHECK, filename),
            (1.7, -2.3, 0.4),
            (0.0, 0.0, 0.1),
            (900, 1100),
        )
    say("hand renders done")


if __name__ == "__main__":
    main()
