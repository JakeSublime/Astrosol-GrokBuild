"""Coarse search for a centered visor grab. Temporary."""
import math
import os

import bpy
import mathutils

BLEND = r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)\assets\art\_dump\suit\raw\suit_rig.blend"
CHECK = r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)\assets\art\_dump\suit\raw\anim_check"


def say(msg):
    print(msg, flush=True)


def rad(degrees):
    return math.radians(degrees)


def clear_pose(arm):
    for bone in arm.pose.bones:
        bone.rotation_mode = "XYZ"
        bone.rotation_euler = (0.0, 0.0, 0.0)
        bone.location = (0.0, 0.0, 0.0)


def main():
    bpy.ops.wm.open_mainfile(filepath=BLEND)
    arm = bpy.data.objects["SuitRig"]
    if arm.animation_data is not None:
        arm.animation_data.action = None

    # Wrist near the visor center, fingertips continuing across the glass.
    wrist_target = mathutils.Vector((0.02, 0.27, 0.60))
    tip_target = mathutils.Vector((0.00, 0.30, 0.72))
    best = []
    checked = 0
    for ux in range(90, 181, 15):
        for uy in range(-30, 76, 15):
            for uz in range(-150, 16, 15):
                for fx in range(-150, -29, 15):
                    clear_pose(arm)
                    arm.pose.bones["UpperArm.R"].rotation_euler = (rad(ux), rad(uy), rad(uz))
                    arm.pose.bones["Forearm.R"].rotation_euler = (rad(fx), 0.0, 0.0)
                    bpy.context.view_layer.update()
                    checked += 1
                    wrist = arm.matrix_world @ arm.pose.bones["Hand.R"].head
                    tip = arm.matrix_world @ arm.pose.bones["Hand.R"].tail
                    if wrist.y < 0.18 or tip.y < 0.18:
                        continue
                    score = (wrist - wrist_target).length + (tip - tip_target).length
                    best.append((score, ux, uy, uz, fx, wrist.x, wrist.y, wrist.z, tip.x, tip.y, tip.z))
        say("searched upper x %d kept %d" % (ux, len(best)))
    best.sort()
    say("checked %d" % checked)
    for row in best[:10]:
        say(
            "grab score %.3f upper %d %d %d fore %d wrist %.3f %.3f %.3f tip %.3f %.3f %.3f"
            % row
        )

    scene = bpy.context.scene
    scene.render.engine = "BLENDER_EEVEE"
    for name in ("CrackLight", "CrackHeavy", "HelmetRing"):
        obj = bpy.data.objects.get(name)
        if obj is not None:
            obj.hide_render = True
    if bpy.data.objects.get("ProbeSun") is None:
        sun = bpy.data.lights.new("ProbeSun", "SUN")
        sun.energy = 3.0
        sun_obj = bpy.data.objects.new("ProbeSun", sun)
        scene.collection.objects.link(sun_obj)
        sun_obj.rotation_euler = (0.6, 0.2, 0.4)
    cam_data = bpy.data.cameras.new("EyeCam")
    cam = bpy.data.objects.new("EyeCam", cam_data)
    scene.collection.objects.link(cam)
    scene.camera = cam
    cam_data.lens = 16
    cam_data.clip_start = 0.005
    cam_data.clip_end = 20.0
    cam.location = (0.0, 0.12, 0.65)
    cam.rotation_mode = "XYZ"
    cam.rotation_euler = (math.radians(90.0), 0.0, 0.0)
    scene.render.resolution_x = 800
    scene.render.resolution_y = 450
    scene.render.image_settings.file_format = "PNG"

    # Try a few wrist turns on the best arm pose so the palm lies across the glass.
    if best:
        _score, ux, uy, uz, fx = best[0][:5]
        wrists = (
            (0, 0, 0),
            (40, 0, 0),
            (80, 0, 0),
            (0, 0, 70),
            (0, 0, -70),
            (60, 20, 40),
            (70, -30, -20),
            (90, 0, 90),
        )
        for index, (hx, hy, hz) in enumerate(wrists):
            clear_pose(arm)
            arm.pose.bones["UpperArm.R"].rotation_euler = (rad(ux), rad(uy), rad(uz))
            arm.pose.bones["Forearm.R"].rotation_euler = (rad(fx), 0.0, 0.0)
            arm.pose.bones["Hand.R"].rotation_euler = (rad(hx), rad(hy), rad(hz))
            bpy.context.view_layer.update()
            scene.render.filepath = os.path.join(CHECK, "probe_palm%d.png" % index)
            bpy.ops.render.render(write_still=True)
            say("rendered palm %d" % index)


if __name__ == "__main__":
    main()
