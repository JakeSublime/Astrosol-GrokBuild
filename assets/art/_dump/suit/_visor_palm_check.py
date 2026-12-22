"""Check open-palm visor contacts. Does not save the rig."""
import math
import os

import bpy
import mathutils

BLEND = r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)\assets\art\_dump\suit\raw\suit_rig.blend"
CHECK = r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)\assets\art\_dump\suit\raw\anim_check"
PALM_REST = mathutils.Vector((-0.953, -0.266, 0.144))

POSES = (
    ("park_a", 0.0, (110, 70, -110), (-30, 0, 0), (20, -120, -30)),
    ("park_b", 0.0, (110, 70, -110), (-30, 0, 0), (0, -120, -20)),
    ("park_c", 0.0, (120, 60, -120), (-40, 0, 0), (20, -110, -20)),
    ("park_d", 0.0, (100, 80, -100), (-20, 0, 0), (10, -130, -40)),
    ("mid_a", -28.0, (110, 60, -130), (-50, 0, 0), (60, -120, -50)),
    ("mid_b", -28.0, (120, 50, -140), (-60, 0, 0), (40, -120, -40)),
    ("mid_c", -28.0, (110, 50, -120), (-40, 0, 0), (50, -110, -40)),
    ("down_a", -58.0, (120, 50, -140), (-70, 0, 0), (80, -120, -70)),
    ("down_b", -58.0, (120, 50, -140), (-70, 0, 0), (-100, -60, 110)),
    ("down_c", -58.0, (130, 40, -140), (-80, 0, 0), (70, -110, -60)),
    ("down_d", -58.0, (110, 40, -130), (-60, 0, 0), (60, -120, -50)),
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


def mesh_box(obj):
    deps = bpy.context.evaluated_depsgraph_get()
    ev = obj.evaluated_get(deps)
    mesh = ev.to_mesh()
    pts = [ev.matrix_world @ v.co for v in mesh.vertices]
    ev.to_mesh_clear()
    xs = [p.x for p in pts]
    ys = [p.y for p in pts]
    zs = [p.z for p in pts]
    return min(xs), max(xs), min(ys), max(ys), min(zs), max(zs)


def glove_points(arm):
    deps = bpy.context.evaluated_depsgraph_get()
    pts = []
    for name in ("SuitSoft", "SuitHard"):
        obj = bpy.data.objects.get(name)
        if obj is None:
            continue
        ev = obj.evaluated_get(deps)
        mesh = ev.to_mesh()
        group = obj.vertex_groups.get("Hand.R")
        if group is None:
            ev.to_mesh_clear()
            continue
        for vert in mesh.vertices:
            for item in vert.groups:
                if item.group == group.index and item.weight > 0.5:
                    pts.append(ev.matrix_world @ vert.co)
                    break
        ev.to_mesh_clear()
    return pts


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


def main():
    bpy.ops.wm.open_mainfile(filepath=BLEND)
    arm = bpy.data.objects["SuitRig"]
    if arm.animation_data is not None:
        arm.animation_data.action = None
    shade = bpy.data.objects["VisorShade"]
    glass = bpy.data.objects["VisorGlass"]
    scene = setup_render()
    os.makedirs(CHECK, exist_ok=True)

    for name, visor, upper, forearm, hand in POSES:
        apply_arm(arm, visor, upper, forearm, hand)
        sx0, sx1, sy0, sy1, sz0, sz1 = mesh_box(shade)
        gx0, gx1, gy0, gy1, gz0, gz1 = mesh_box(glass)
        wrist = arm.matrix_world @ arm.pose.bones["Hand.R"].head
        tip = arm.matrix_world @ arm.pose.bones["Hand.R"].tail
        palm = wrist.lerp(tip, 0.35)
        normal = palm_normal(arm)
        pts = glove_points(arm)
        if pts:
            gy_min = min(p.y for p in pts)
            gy_max = max(p.y for p in pts)
            inside = sum(1 for p in pts if p.y < sy1 - 0.01 and abs(p.x) < 0.16 and sz0 - 0.02 < p.z < sz1 + 0.02)
        else:
            gy_min = gy_max = 0.0
            inside = -1
            say("visor palm check missing Hand.R glove verts")
        say(
            "%s n %.2f %.2f %.2f palm %.3f %.3f %.3f tip %.3f %.3f %.3f "
            "shadeY %.3f..%.3f shadeZ %.3f..%.3f glassY %.3f..%.3f gloveY %.3f..%.3f inside %d"
            % (
                name, normal.x, normal.y, normal.z,
                palm.x, palm.y, palm.z, tip.x, tip.y, tip.z,
                sy0, sy1, sz0, sz1, gy0, gy1, gy_min, gy_max, inside,
            )
        )
        look_z = (sz0 + sz1) * 0.5
        render_front(scene, os.path.join(CHECK, "check_%s.png" % name), look_z)
        render_eye(scene, os.path.join(CHECK, "check_%s_eye.png" % name))


if __name__ == "__main__":
    main()
