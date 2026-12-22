"""Find a centered visor grab that fills the helmet view. Temporary."""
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


def hand_bounds():
    deps = bpy.context.evaluated_depsgraph_get()
    xs, ys, zs = [], [], []
    for obj in bpy.data.objects:
        if obj.type != "MESH" or obj.name not in ("SuitHard", "SuitSoft", "SuitMetal", "SuitRubber"):
            continue
        group = obj.vertex_groups.get("Hand.R")
        if group is None:
            continue
        ev = obj.evaluated_get(deps)
        mesh = ev.to_mesh()
        for vert in mesh.vertices:
            try:
                weight = group.weight(vert.index)
            except RuntimeError:
                continue
            if weight < 0.5:
                continue
            co = ev.matrix_world @ vert.co
            xs.append(co.x)
            ys.append(co.y)
            zs.append(co.z)
        ev.to_mesh_clear()
    if not xs:
        return None
    return (min(xs), max(xs), min(ys), max(ys), min(zs), max(zs))


def main():
    bpy.ops.wm.open_mainfile(filepath=BLEND)
    arm = bpy.data.objects["SuitRig"]
    if arm.animation_data is not None:
        arm.animation_data.action = None

    target = mathutils.Vector((0.0, 0.26, 0.64))
    best = []
    for ux in range(80, 181, 20):
        for uy in range(-40, 81, 20):
            for uz in range(-160, 21, 20):
                for fx in range(-150, -20, 20):
                    for hx in (-40, 0, 40, 80):
                        for hy in (-40, 0, 40):
                            for hz in (-80, -40, 0, 40, 80):
                                clear_pose(arm)
                                arm.pose.bones["UpperArm.R"].rotation_euler = (rad(ux), rad(uy), rad(uz))
                                arm.pose.bones["Forearm.R"].rotation_euler = (rad(fx), 0.0, 0.0)
                                arm.pose.bones["Hand.R"].rotation_euler = (rad(hx), rad(hy), rad(hz))
                                bpy.context.view_layer.update()
                                tip = arm.matrix_world @ arm.pose.bones["Hand.R"].tail
                                wrist = arm.matrix_world @ arm.pose.bones["Hand.R"].head
                                if tip.y < 0.16 and wrist.y < 0.16:
                                    continue
                                if abs(0.5 * (tip.x + wrist.x)) > 0.16:
                                    continue
                                bounds = hand_bounds()
                                if bounds is None:
                                    continue
                                cx = 0.5 * (bounds[0] + bounds[1])
                                cy = 0.5 * (bounds[2] + bounds[3])
                                cz = 0.5 * (bounds[4] + bounds[5])
                                width = bounds[1] - bounds[0]
                                height = bounds[5] - bounds[4]
                                if cy < 0.18 or abs(cx) > 0.08:
                                    continue
                                center = mathutils.Vector((cx, cy, cz))
                                score = (center - target).length - 0.15 * width - 0.08 * height
                                best.append((score, ux, uy, uz, fx, hx, hy, hz, cx, cy, cz, width, height))
    best.sort()
    say("centered grabs %d" % len(best))
    for row in best[:8]:
        say(
            "grab score %.3f upper %d %d %d fore %d hand %d %d %d center %.3f %.3f %.3f span %.3f %.3f"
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

    for index, row in enumerate(best[:4]):
        vals = row[1:8]
        clear_pose(arm)
        arm.pose.bones["UpperArm.R"].rotation_euler = (rad(vals[0]), rad(vals[1]), rad(vals[2]))
        arm.pose.bones["Forearm.R"].rotation_euler = (rad(vals[3]), 0.0, 0.0)
        arm.pose.bones["Hand.R"].rotation_euler = (rad(vals[4]), rad(vals[5]), rad(vals[6]))
        bpy.context.view_layer.update()
        scene.render.filepath = os.path.join(CHECK, "probe_center%d.png" % index)
        bpy.ops.render.render(write_still=True)
        say("rendered center %d" % index)


if __name__ == "__main__":
    main()
