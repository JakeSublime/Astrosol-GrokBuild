"""Probe open-palm visor contacts the player can see. Does not save."""
import math
import os

import bpy
import mathutils

BLEND = r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)\assets\art\_dump\suit\raw\suit_rig.blend"
CHECK = r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)\assets\art\_dump\suit\raw\anim_check"
PALM_REST = mathutils.Vector((-0.953, -0.266, 0.144))
EYE = mathutils.Vector((0.0, 0.12, 0.65))

# Palm-facing seeds that already showed splayed fingers from the helmet.
SEEDS = (
    ("park_face", 0.0, (125, 48, -140), (-80, 0, 0), (-80, -80, 50)),
    ("park_hi", 0.0, (135, 55, -120), (-70, 0, 0), (-80, -80, 50)),
    ("mid_face", -28.0, (125, 48, -140), (-80, 0, 0), (-80, -80, 50)),
    ("mid_hi", -28.0, (135, 55, -120), (-70, 0, 0), (-80, -80, 50)),
    ("down_face", -58.0, (120, 40, -150), (-90, 0, 0), (-60, -70, 40)),
    ("down_hi", -58.0, (120, 40, -150), (-90, 0, 0), (-90, -90, 60)),
    ("down_midarm", -58.0, (125, 48, -140), (-80, 0, 0), (-80, -80, 50)),
)


def say(msg):
    print(msg, flush=True)


def rad(degrees):
    return math.radians(degrees)


def clear_pose(arm):
    for bone in arm.pose.bones:
        bone.rotation_mode = "XYZ"
        bone.rotation_euler = (0.0, 0.0, 0.0)
        bone.location = (0.0, 0.0, 0.0)


def apply_arm(arm, visor, upper, forearm, hand):
    clear_pose(arm)
    arm.pose.bones["Hips"].rotation_euler = (rad(-2.0), 0.0, 0.0)
    arm.pose.bones["Chest"].rotation_euler = (rad(-3.0), 0.0, 0.0)
    arm.pose.bones["Head"].rotation_euler = (rad(2.0), 0.0, 0.0)
    arm.pose.bones["Thigh.L"].rotation_euler = (rad(4.0), 0.0, 0.0)
    arm.pose.bones["Thigh.R"].rotation_euler = (rad(4.0), 0.0, 0.0)
    arm.pose.bones["Shin.L"].rotation_euler = (rad(-6.0), 0.0, 0.0)
    arm.pose.bones["Shin.R"].rotation_euler = (rad(-6.0), 0.0, 0.0)
    arm.pose.bones["UpperArm.L"].rotation_euler = (0.0, 0.0, rad(8.0))
    arm.pose.bones["UpperArm.R"].rotation_euler = tuple(rad(v) for v in upper)
    arm.pose.bones["Forearm.L"].rotation_euler = (rad(16.0), 0.0, 0.0)
    arm.pose.bones["Forearm.R"].rotation_euler = tuple(rad(v) for v in forearm)
    arm.pose.bones["Hand.R"].rotation_euler = tuple(rad(v) for v in hand)
    arm.pose.bones["Visor"].rotation_euler = (0.0, rad(visor), 0.0)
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


def measure(arm, shade):
    center, y0, y1, z0, z1 = shade_box(shade)
    wrist = arm.matrix_world @ arm.pose.bones["Hand.R"].head
    tip = arm.matrix_world @ arm.pose.bones["Hand.R"].tail
    palm = wrist.lerp(tip, 0.35)
    normal = palm_normal(arm)
    to_eye = (EYE - palm).normalized()
    facing = normal.dot(to_eye)
    return {
        "center": center,
        "y1": y1,
        "z0": z0,
        "z1": z1,
        "wrist": wrist,
        "tip": tip,
        "palm": palm,
        "normal": normal,
        "facing": facing,
    }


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


def report(arm, shade, name, visor, upper, forearm, hand):
    apply_arm(arm, visor, upper, forearm, hand)
    info = measure(arm, shade)
    say(
        "%s n %.2f %.2f %.2f face %.2f palm %.3f %.3f %.3f tip %.3f %.3f %.3f "
        "wrist %.3f %.3f %.3f shadeZ %.3f..%.3f"
        % (
            name,
            info["normal"].x, info["normal"].y, info["normal"].z, info["facing"],
            info["palm"].x, info["palm"].y, info["palm"].z,
            info["tip"].x, info["tip"].y, info["tip"].z,
            info["wrist"].x, info["wrist"].y, info["wrist"].z,
            info["z0"], info["z1"],
        )
    )
    return info


def search(arm, shade, visor, label, seed_upper, seed_fore, seed_hand):
    apply_arm(arm, visor, seed_upper, seed_fore, seed_hand)
    center, y0, y1, z0, z1 = shade_box(shade)
    say("%s shade %.3f %.3f %.3f z %.3f..%.3f" % (label, center.x, center.y, center.z, z0, z1))
    hits = []
    for dux in (-15, 0, 15):
        for duy in (-15, 0, 15):
            for duz in (-15, 0, 15):
                for dfx in (-15, 0, 15):
                    upper = (seed_upper[0] + dux, seed_upper[1] + duy, seed_upper[2] + duz)
                    forearm = (seed_fore[0] + dfx, 0, 0)
                    apply_arm(arm, visor, upper, forearm, seed_hand)
                    wrist = arm.matrix_world @ arm.pose.bones["Hand.R"].head
                    if wrist.y < 0.16:
                        continue
                    for dhx in (-20, 0, 20):
                        for dhy in (-20, 0, 20):
                            for dhz in (-20, 0, 20):
                                hand = (seed_hand[0] + dhx, seed_hand[1] + dhy, seed_hand[2] + dhz)
                                apply_arm(arm, visor, upper, forearm, hand)
                                info = measure(arm, shade)
                                if info["facing"] < 0.45:
                                    continue
                                if abs(info["palm"].x) > 0.10:
                                    continue
                                if abs(info["palm"].z - center.z) > 0.12:
                                    continue
                                if info["palm"].y < y1 - 0.06:
                                    continue
                                score = (
                                    (info["palm"] - mathutils.Vector((0.0, y1, center.z))).length
                                    + (1.0 - info["facing"]) * 0.25
                                    + abs(info["tip"].x) * 0.2
                                )
                                hits.append((score, upper, forearm, hand, info))
        say("%s searched upper x %+d hits %d" % (label, dux, len(hits)))
    hits.sort(key=lambda row: row[0])
    say("%s kept %d" % (label, len(hits)))
    for row in hits[:4]:
        info = row[4]
        say(
            "%s score %.3f upper %s fore %s hand %s face %.2f palm %.3f %.3f %.3f"
            % (label, row[0], row[1], row[2], row[3], info["facing"], info["palm"].x, info["palm"].y, info["palm"].z)
        )
    return hits[:3], (z0 + z1) * 0.5


def main():
    bpy.ops.wm.open_mainfile(filepath=BLEND)
    arm = bpy.data.objects["SuitRig"]
    if arm.animation_data is not None:
        arm.animation_data.action = None
    shade = bpy.data.objects["VisorShade"]
    scene = setup_render()
    os.makedirs(CHECK, exist_ok=True)

    renders = []
    for name, visor, upper, forearm, hand in SEEDS:
        info = report(arm, shade, name, visor, upper, forearm, hand)
        look_z = (info["z0"] + info["z1"]) * 0.5
        renders.append((name, visor, upper, forearm, hand, look_z))

    for label, visor, upper, forearm, hand in (
        ("park", 0.0, (125, 48, -140), (-80, 0, 0), (-80, -80, 50)),
        ("mid", -28.0, (125, 48, -140), (-80, 0, 0), (-80, -80, 50)),
        ("down", -58.0, (120, 40, -150), (-90, 0, 0), (-60, -70, 40)),
    ):
        hits, look_z = search(arm, shade, visor, label, upper, forearm, hand)
        for i, row in enumerate(hits):
            renders.append(("%s%d" % (label, i), visor, row[1], row[2], row[3], look_z))

    for name, visor, upper, forearm, hand, look_z in renders:
        apply_arm(arm, visor, upper, forearm, hand)
        render_front(scene, os.path.join(CHECK, "open_%s.png" % name), look_z)
        render_eye(scene, os.path.join(CHECK, "open_%s_eye.png" % name))


if __name__ == "__main__":
    main()
