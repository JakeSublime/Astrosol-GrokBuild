"""Find an open palm on the outer face of the sun visor. Does not save."""
import math
import os

import bpy
import mathutils

BLEND = r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)\assets\art\_dump\suit\raw\suit_rig.blend"
CHECK = r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)\assets\art\_dump\suit\raw\anim_check"
PALM_REST = mathutils.Vector((-0.953, -0.266, 0.144))


def say(msg):
    print(msg, flush=True)


def rad(degrees):
    return math.radians(degrees)


def clear_pose(arm):
    for bone in arm.pose.bones:
        bone.rotation_mode = "XYZ"
        bone.rotation_euler = (0.0, 0.0, 0.0)
        bone.location = (0.0, 0.0, 0.0)


def ready(arm, visor):
    clear_pose(arm)
    arm.pose.bones["Hips"].rotation_euler = (rad(-2.0), 0.0, 0.0)
    arm.pose.bones["Chest"].rotation_euler = (rad(-3.0), 0.0, 0.0)
    arm.pose.bones["Head"].rotation_euler = (rad(2.0), 0.0, 0.0)
    arm.pose.bones["Thigh.L"].rotation_euler = (rad(4.0), 0.0, 0.0)
    arm.pose.bones["Thigh.R"].rotation_euler = (rad(4.0), 0.0, 0.0)
    arm.pose.bones["Shin.L"].rotation_euler = (rad(-6.0), 0.0, 0.0)
    arm.pose.bones["Shin.R"].rotation_euler = (rad(-6.0), 0.0, 0.0)
    arm.pose.bones["UpperArm.L"].rotation_euler = (0.0, 0.0, rad(8.0))
    arm.pose.bones["UpperArm.R"].rotation_euler = (0.0, 0.0, rad(-8.0))
    arm.pose.bones["Forearm.L"].rotation_euler = (rad(16.0), 0.0, 0.0)
    arm.pose.bones["Forearm.R"].rotation_euler = (rad(16.0), 0.0, 0.0)
    arm.pose.bones["Visor"].rotation_euler = (0.0, rad(visor), 0.0)


def apply_arm(arm, visor, upper, forearm, hand):
    ready(arm, visor)
    arm.pose.bones["UpperArm.R"].rotation_euler = tuple(rad(v) for v in upper)
    arm.pose.bones["Forearm.R"].rotation_euler = tuple(rad(v) for v in forearm)
    arm.pose.bones["Hand.R"].rotation_euler = tuple(rad(v) for v in hand)
    bpy.context.view_layer.update()


def palm_normal(arm):
    bone = arm.pose.bones["Hand.R"]
    rest = arm.data.bones["Hand.R"]
    deform = bone.matrix @ rest.matrix_local.inverted()
    return (deform.to_3x3() @ PALM_REST).normalized()


def shade_box(shade):
    deps = bpy.context.evaluated_depsgraph_get()
    ev = shade.evaluated_get(deps)
    mesh = ev.to_mesh()
    pts = [ev.matrix_world @ v.co for v in mesh.vertices]
    ev.to_mesh_clear()
    xs = [p.x for p in pts]
    ys = [p.y for p in pts]
    zs = [p.z for p in pts]
    center = mathutils.Vector((
        (min(xs) + max(xs)) * 0.5,
        (min(ys) + max(ys)) * 0.5,
        (min(zs) + max(zs)) * 0.5,
    ))
    return center, min(ys), max(ys), min(zs), max(zs)


def setup_render():
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_EEVEE"
    world = scene.world
    if world is not None and world.node_tree is not None:
        bg = world.node_tree.nodes.get("Background")
        if bg is not None:
            bg.inputs[0].default_value = (0.62, 0.66, 0.7, 1.0)
            bg.inputs[1].default_value = 1.0
    if bpy.data.objects.get("ProbeSun") is None:
        sun = bpy.data.lights.new("ProbeSun", "SUN")
        sun.energy = 3.0
        sun_obj = bpy.data.objects.new("ProbeSun", sun)
        scene.collection.objects.link(sun_obj)
        sun_obj.rotation_euler = (0.6, 0.2, 0.4)
    for name in ("CrackLight", "CrackHeavy"):
        obj = bpy.data.objects.get(name)
        if obj is not None:
            obj.hide_render = True
    scene.render.image_settings.file_format = "PNG"
    return scene


def render_front(scene, path, look_z):
    cam = bpy.data.objects.get("ProbeCam")
    if cam is None:
        cam = bpy.data.objects.new("ProbeCam", bpy.data.cameras.new("ProbeCam"))
        scene.collection.objects.link(cam)
    cam.data.lens = 42
    cam.data.clip_start = 0.02
    cam.data.clip_end = 100.0
    scene.camera = cam
    loc = mathutils.Vector((0.15, 1.55, look_z))
    look = mathutils.Vector((0.0, 0.18, look_z - 0.04))
    cam.location = loc
    cam.rotation_mode = "QUATERNION"
    cam.rotation_quaternion = (look - loc).to_track_quat("-Z", "Y")
    scene.render.resolution_x = 800
    scene.render.resolution_y = 800
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    say("rendered %s" % path)


def render_eye(scene, path):
    ring = bpy.data.objects.get("HelmetRing")
    if ring is not None:
        ring.hide_render = True
    eye = bpy.data.objects.get("ProbeEye")
    if eye is None:
        eye = bpy.data.objects.new("ProbeEye", bpy.data.cameras.new("ProbeEye"))
        scene.collection.objects.link(eye)
        eye.data.lens = 16
        eye.data.clip_start = 0.005
        eye.data.clip_end = 20.0
    scene.camera = eye
    eye.location = (0.0, 0.12, 0.65)
    eye.rotation_mode = "XYZ"
    eye.rotation_euler = (math.radians(90.0), 0.0, 0.0)
    scene.render.resolution_x = 960
    scene.render.resolution_y = 540
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    say("rendered %s" % path)
    if ring is not None:
        ring.hide_render = False


def report(arm, shade, visor, name, upper, forearm, hand):
    apply_arm(arm, visor, upper, forearm, hand)
    center, y0, y1, z0, z1 = shade_box(shade)
    normal = palm_normal(arm)
    wrist = arm.matrix_world @ arm.pose.bones["Hand.R"].head
    tip = arm.matrix_world @ arm.pose.bones["Hand.R"].tail
    palm = wrist.lerp(tip, 0.35)
    say(
        "%s n %.2f %.2f %.2f wrist %.3f %.3f %.3f palm %.3f %.3f %.3f tip %.3f %.3f %.3f shadeY %.3f..%.3f"
        % (
            name, normal.x, normal.y, normal.z,
            wrist.x, wrist.y, wrist.z, palm.x, palm.y, palm.z, tip.x, tip.y, tip.z,
            y0, y1,
        )
    )


def search(arm, shade, visor, label):
    ready(arm, visor)
    bpy.context.view_layer.update()
    center, y0, y1, z0, z1 = shade_box(shade)
    say(
        "%s shade center %.3f %.3f %.3f y %.3f..%.3f z %.3f..%.3f"
        % (label, center.x, center.y, center.z, y0, y1, z0, z1)
    )
    arms = []
    for ux in range(110, 161, 10):
        for uy in range(30, 81, 10):
            for uz in range(-160, -69, 10):
                for fx in range(-110, -29, 10):
                    apply_arm(arm, visor, (ux, uy, uz), (fx, 0, 0), (0, 0, 0))
                    wrist = arm.matrix_world @ arm.pose.bones["Hand.R"].head
                    tip = arm.matrix_world @ arm.pose.bones["Hand.R"].tail
                    if wrist.y < y1 - 0.04:
                        continue
                    if abs(wrist.x) > 0.14:
                        continue
                    if abs(wrist.z - center.z) > 0.16:
                        continue
                    score = (wrist - mathutils.Vector((0.0, y1, center.z))).length
                    score += 0.4 * abs(tip.z - center.z)
                    arms.append((score, ux, uy, uz, fx))
        say("%s searched upper x %d arms %d" % (label, ux, len(arms)))
    arms.sort()
    hits = []
    for _score, ux, uy, uz, fx in arms[:10]:
        for hx in range(-120, 121, 20):
            for hy in range(-120, 121, 20):
                for hz in range(-90, 121, 20):
                    apply_arm(arm, visor, (ux, uy, uz), (fx, 0, 0), (hx, hy, hz))
                    normal = palm_normal(arm)
                    if normal.y > -0.55:
                        continue
                    wrist = arm.matrix_world @ arm.pose.bones["Hand.R"].head
                    tip = arm.matrix_world @ arm.pose.bones["Hand.R"].tail
                    palm = wrist.lerp(tip, 0.35)
                    if palm.y < y1 - 0.04:
                        continue
                    if abs(palm.x) > 0.09:
                        continue
                    if abs(palm.z - center.z) > 0.10:
                        continue
                    if tip.y < y1 - 0.05:
                        continue
                    score = (
                        (palm - mathutils.Vector((0.0, y1, center.z))).length
                        + (1.0 + normal.y) * 0.2
                        + abs(tip.x) * 0.3
                    )
                    hits.append((
                        score, ux, uy, uz, fx, hx, hy, hz,
                        normal.y, palm.x, palm.y, palm.z, tip.x, tip.y, tip.z,
                    ))
    hits.sort()
    say("%s hits %d" % (label, len(hits)))
    for row in hits[:8]:
        say(
            "%s score %.3f upper %d %d %d fore %d hand %d %d %d ny %.2f palm %.3f %.3f %.3f tip %.3f %.3f %.3f"
            % ((label,) + row)
        )
    return center.z, hits[:4]


def main():
    bpy.ops.wm.open_mainfile(filepath=BLEND)
    arm = bpy.data.objects["SuitRig"]
    if arm.animation_data is not None:
        arm.animation_data.action = None
    shade = bpy.data.objects["VisorShade"]
    scene = setup_render()
    os.makedirs(CHECK, exist_ok=True)

    report(arm, shade, -58.0, "d0", (120, 40, -150), (-90, 0, 0), (-90, -90, 60))
    report(arm, shade, -58.0, "d4", (120, 40, -150), (-90, 0, 0), (-60, -70, 40))
    report(arm, shade, -28.0, "d7", (125, 48, -140), (-80, 0, 0), (-80, -80, 50))
    report(arm, shade, -28.0, "d8", (135, 55, -120), (-70, 0, 0), (-80, -80, 50))

    renders = []
    for visor, label in ((-58.0, "out_down"), (-28.0, "out_mid"), (0.0, "out_park")):
        look_z, hits = search(arm, shade, visor, label)
        for i, row in enumerate(hits):
            renders.append((
                "%s%d" % (label, i),
                visor,
                (row[1], row[2], row[3]),
                (row[4], 0, 0),
                (row[5], row[6], row[7]),
                look_z,
            ))

    for name, visor, upper, forearm, hand, look_z in renders:
        apply_arm(arm, visor, upper, forearm, hand)
        render_front(scene, os.path.join(CHECK, "probe_%s.png" % name), look_z)
        render_eye(scene, os.path.join(CHECK, "probe_%s_eye.png" % name))


if __name__ == "__main__":
    main()
