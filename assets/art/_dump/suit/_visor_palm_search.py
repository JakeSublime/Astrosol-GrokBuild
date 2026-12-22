"""Search open-palm visor contacts that stay outside the helmet. Does not save."""
import math
import os

import bpy
import mathutils

BLEND = r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)\assets\art\_dump\suit\raw\suit_rig.blend"
CHECK = r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)\assets\art\_dump\suit\raw\anim_check"
PALM_REST = mathutils.Vector((-0.953, -0.266, 0.144))
HELMET_CENTER = mathutils.Vector((0.0, 0.16, 0.66))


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
        if obj is None:
            continue
        group = obj.vertex_groups.get("Hand.R")
        if group is None:
            say("visor palm search missing Hand.R on %s" % name)
            continue
        ev = obj.evaluated_get(deps)
        mesh = ev.to_mesh()
        for vert in mesh.vertices:
            for item in vert.groups:
                if item.group == group.index and item.weight > 0.5:
                    pts.append(ev.matrix_world @ vert.co)
                    break
        ev.to_mesh_clear()
    return pts


def shade_center(shade):
    pts = mesh_points(shade)
    xs = [p.x for p in pts]
    ys = [p.y for p in pts]
    zs = [p.z for p in pts]
    return mathutils.Vector((
        (min(xs) + max(xs)) * 0.5,
        max(ys),
        (min(zs) + max(zs)) * 0.5,
    )), min(ys), max(ys), min(zs), max(zs)


def helmet_radius(ring):
    pts = mesh_points(ring)
    return max((p - HELMET_CENTER).length for p in pts)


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


def search(arm, shade, visor, label, radius):
    apply_arm(arm, visor, (0, 0, 0), (0, 0, 0), (0, 0, 0))
    target, y0, y1, z0, z1 = shade_center(shade)
    say(
        "%s shade target %.3f %.3f %.3f y %.3f..%.3f z %.3f..%.3f helmet r %.3f"
        % (label, target.x, target.y, target.z, y0, y1, z0, z1, radius)
    )
    arms = []
    for ux in range(90, 161, 10):
        for uy in range(20, 91, 10):
            for uz in range(-170, -69, 10):
                for fx in range(-120, -19, 10):
                    apply_arm(arm, visor, (ux, uy, uz), (fx, 0, 0), (0, 0, 0))
                    wrist = arm.matrix_world @ arm.pose.bones["Hand.R"].head
                    if wrist.y < 0.22:
                        continue
                    if abs(wrist.x) > 0.16:
                        continue
                    if abs(wrist.z - target.z) > 0.18:
                        continue
                    score = (wrist - target).length
                    arms.append((score, ux, uy, uz, fx))
        say("%s upper x %d arms %d" % (label, ux, len(arms)))
    arms.sort()
    hits = []
    for _score, ux, uy, uz, fx in arms[:16]:
        for hx in range(-140, 141, 20):
            for hy in range(-140, 141, 20):
                for hz in range(-140, 141, 20):
                    apply_arm(arm, visor, (ux, uy, uz), (fx, 0, 0), (hx, hy, hz))
                    normal = palm_normal(arm)
                    if normal.y > -0.70:
                        continue
                    wrist = arm.matrix_world @ arm.pose.bones["Hand.R"].head
                    tip = arm.matrix_world @ arm.pose.bones["Hand.R"].tail
                    palm = wrist.lerp(tip, 0.35)
                    if abs(palm.x) > 0.08:
                        continue
                    if abs(palm.z - target.z) > 0.09:
                        continue
                    if palm.y < y1 - 0.05:
                        continue
                    pts = glove_points(arm)
                    if not pts:
                        continue
                    inside = 0
                    for point in pts:
                        if (point - HELMET_CENTER).length < radius - 0.012 and point.y < y1 - 0.01:
                            inside += 1
                    if inside > 8:
                        continue
                    gap = palm.y - y1
                    score = (
                        (palm - target).length
                        + (1.0 + normal.y) * 0.15
                        + abs(gap) * 0.8
                        + inside * 0.01
                    )
                    hits.append((
                        score, ux, uy, uz, fx, hx, hy, hz,
                        normal.y, palm.x, palm.y, palm.z, inside, gap,
                    ))
    hits.sort()
    say("%s hits %d" % (label, len(hits)))
    for row in hits[:6]:
        say(
            "%s score %.3f upper %d %d %d fore %d hand %d %d %d ny %.2f palm %.3f %.3f %.3f inside %d gap %.3f"
            % ((label,) + row)
        )
    return target.z, hits[:3]


def main():
    bpy.ops.wm.open_mainfile(filepath=BLEND)
    arm = bpy.data.objects["SuitRig"]
    if arm.animation_data is not None:
        arm.animation_data.action = None
    shade = bpy.data.objects["VisorShade"]
    ring = bpy.data.objects["HelmetRing"]
    radius = helmet_radius(ring)
    scene = setup_render()
    os.makedirs(CHECK, exist_ok=True)

    renders = []
    for visor, label in ((0.0, "keep_park"), (-28.0, "keep_mid"), (-58.0, "keep_down")):
        look_z, hits = search(arm, shade, visor, label, radius)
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
        render_front(scene, os.path.join(CHECK, "keep_%s.png" % name), look_z)
        render_eye(scene, os.path.join(CHECK, "keep_%s_eye.png" % name))


if __name__ == "__main__":
    main()
