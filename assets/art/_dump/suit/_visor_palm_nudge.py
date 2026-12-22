"""Nudge open-palm visor contacts so the glove stays outside. Does not save."""
import math
import os

import bpy
import mathutils

BLEND = r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)\assets\art\_dump\suit\raw\suit_rig.blend"
CHECK = r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)\assets\art\_dump\suit\raw\anim_check"
PALM_REST = mathutils.Vector((-0.953, -0.266, 0.144))
HELMET_CENTER = mathutils.Vector((0.0, 0.16, 0.66))

SEEDS = (
    ("park", 0.0, (110, 70, -110), (-30, 0, 0), (20, -120, -30)),
    ("mid", -28.0, (110, 60, -130), (-50, 0, 0), (60, -120, -50)),
    ("down", -58.0, (120, 50, -140), (-70, 0, 0), (80, -120, -70)),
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


def mesh_points(obj):
    deps = bpy.context.evaluated_depsgraph_get()
    ev = obj.evaluated_get(deps)
    mesh = ev.to_mesh()
    pts = [ev.matrix_world @ v.co for v in mesh.vertices]
    ev.to_mesh_clear()
    return pts


def glove_points(arm):
    deps = bpy.context.evaluated_depsgraph_get()
    pts = []
    for name in ("SuitSoft", "SuitHard"):
        obj = bpy.data.objects.get(name)
        group = obj.vertex_groups.get("Hand.R")
        ev = obj.evaluated_get(deps)
        mesh = ev.to_mesh()
        for index, vert in enumerate(mesh.vertices):
            if index % 3 != 0:
                continue
            for item in vert.groups:
                if item.group == group.index and item.weight > 0.5:
                    pts.append(ev.matrix_world @ vert.co)
                    break
        ev.to_mesh_clear()
    return pts


def shade_info(shade):
    pts = mesh_points(shade)
    xs = [p.x for p in pts]
    ys = [p.y for p in pts]
    zs = [p.z for p in pts]
    target = mathutils.Vector((
        (min(xs) + max(xs)) * 0.5,
        max(ys),
        (min(zs) + max(zs)) * 0.5,
    ))
    return target, max(ys), min(zs), max(zs)


def helmet_radius(ring):
    return max((p - HELMET_CENTER).length for p in mesh_points(ring))


def measure(arm, shade, radius):
    target, y1, z0, z1 = shade_info(shade)
    normal = palm_normal(arm)
    wrist = arm.matrix_world @ arm.pose.bones["Hand.R"].head
    tip = arm.matrix_world @ arm.pose.bones["Hand.R"].tail
    palm = wrist.lerp(tip, 0.35)
    pts = glove_points(arm)
    inside = 0
    min_r = 9.0
    for point in pts:
        dist = (point - HELMET_CENTER).length
        if dist < min_r:
            min_r = dist
        if dist < radius - 0.008 and point.y < y1 - 0.005:
            inside += 1
    return {
        "target": target,
        "normal": normal,
        "palm": palm,
        "tip": tip,
        "inside": inside,
        "min_r": min_r,
        "y1": y1,
        "z0": z0,
        "z1": z1,
    }


def score_of(info):
    palm = info["palm"]
    target = info["target"]
    return (
        (palm - target).length
        + (1.0 + info["normal"].y) * 0.2
        + info["inside"] * 0.004
        + max(0.0, target.y - 0.02 - palm.y) * 1.5
        + abs(palm.x) * 0.4
    )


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


def nudge(arm, shade, radius, label, visor, upper, forearm, hand):
    apply_arm(arm, visor, upper, forearm, hand)
    base = measure(arm, shade, radius)
    say(
        "%s seed n %.2f palm %.3f %.3f %.3f inside %d min_r %.3f"
        % (label, base["normal"].y, base["palm"].x, base["palm"].y, base["palm"].z, base["inside"], base["min_r"])
    )
    hits = []
    for dux in (-20, -10, 0, 10, 20):
        for duy in (-20, -10, 0, 10, 20):
            for duz in (-20, -10, 0, 10, 20):
                for dfx in (-20, -10, 0, 10, 20):
                    u = (upper[0] + dux, upper[1] + duy, upper[2] + duz)
                    f = (forearm[0] + dfx, 0, 0)
                    apply_arm(arm, visor, u, f, hand)
                    wrist = arm.matrix_world @ arm.pose.bones["Hand.R"].head
                    if wrist.y < 0.20:
                        continue
                    for dhx in (-20, 0, 20):
                        for dhy in (-20, 0, 20):
                            for dhz in (-20, 0, 20):
                                h = (hand[0] + dhx, hand[1] + dhy, hand[2] + dhz)
                                apply_arm(arm, visor, u, f, h)
                                info = measure(arm, shade, radius)
                                if info["normal"].y > -0.75:
                                    continue
                                if abs(info["palm"].x) > 0.09:
                                    continue
                                if abs(info["palm"].z - info["target"].z) > 0.10:
                                    continue
                                hits.append((score_of(info), u, f, h, info))
        say("%s nudge upper x %+d hits %d" % (label, dux, len(hits)))
    hits.sort(key=lambda row: row[0])
    say("%s kept %d" % (label, len(hits)))
    for row in hits[:5]:
        info = row[4]
        say(
            "%s score %.3f upper %s fore %s hand %s ny %.2f palm %.3f %.3f %.3f inside %d min_r %.3f"
            % (
                label, row[0], row[1], row[2], row[3],
                info["normal"].y, info["palm"].x, info["palm"].y, info["palm"].z,
                info["inside"], info["min_r"],
            )
        )
    return hits[:3]


def main():
    bpy.ops.wm.open_mainfile(filepath=BLEND)
    arm = bpy.data.objects["SuitRig"]
    if arm.animation_data is not None:
        arm.animation_data.action = None
    shade = bpy.data.objects["VisorShade"]
    ring = bpy.data.objects["HelmetRing"]
    radius = helmet_radius(ring)
    say("helmet radius %.3f" % radius)
    scene = setup_render()
    os.makedirs(CHECK, exist_ok=True)

    renders = []
    for label, visor, upper, forearm, hand in SEEDS:
        hits = nudge(arm, shade, radius, label, visor, upper, forearm, hand)
        apply_arm(arm, visor, (0, 0, 0), (0, 0, 0), (0, 0, 0))
        target, y1, z0, z1 = shade_info(shade)
        look_z = (z0 + z1) * 0.5
        for i, row in enumerate(hits):
            renders.append(("%s%d" % (label, i), visor, row[1], row[2], row[3], look_z))

    for name, visor, upper, forearm, hand, look_z in renders:
        apply_arm(arm, visor, upper, forearm, hand)
        render_front(scene, os.path.join(CHECK, "nudge_%s.png" % name), look_z)
        render_eye(scene, os.path.join(CHECK, "nudge_%s_eye.png" % name))


if __name__ == "__main__":
    main()
