# Rig the suit, attach the helmet to the Head bone, and write the clips.
# Blender +Y is forward and +Z is up. The static suit.blend stays as it is.
# CameraSocket is the eye point inside the helmet. Parent the player camera to it.

import math
import os
import shutil

import bpy
import mathutils

DUMP = r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)\assets\art\_dump\suit"
RAW = os.path.join(DUMP, "raw")
FIN = os.path.join(DUMP, "finished")
SRC = os.path.join(RAW, "suit.blend")
BLEND = os.path.join(RAW, "suit_anim.blend")
CHECK = os.path.join(RAW, "anim_check")
FPS = 24

SUIT_MESHES = ("SuitHard", "SuitSoft", "SuitMetal", "SuitRubber")
HELMET_MESHES = ("HelmetRing", "HelmetFloor", "VisorGlass", "VisorShade", "CrackLight", "CrackHeavy")
RIGID = {"SuitHard", "SuitMetal", "SuitRubber"}

BONES = (
    ("Root", (0.0, 0.01, -0.02), (0.0, 0.01, 0.08), None),
    ("Hips", (0.0, 0.01, 0.04), (0.0, 0.01, 0.16), "Root"),
    ("Spine", (0.0, 0.015, 0.16), (0.0, 0.02, 0.30), "Hips"),
    ("Chest", (0.0, 0.02, 0.30), (0.0, 0.02, 0.46), "Spine"),
    ("Neck", (0.0, 0.02, 0.46), (0.0, 0.02, 0.58), "Chest"),
    ("Head", (0.0, 0.02, 0.58), (0.0, 0.04, 0.78), "Neck"),
    ("Shoulder.L", (0.08, 0.02, 0.44), (0.27, 0.02, 0.40), "Chest"),
    ("UpperArm.L", (0.27, 0.02, 0.40), (0.35, 0.045, 0.13), "Shoulder.L"),
    ("Forearm.L", (0.35, 0.045, 0.13), (0.33, 0.07, -0.13), "UpperArm.L"),
    ("Hand.L", (0.33, 0.07, -0.13), (0.33, 0.08, -0.26), "Forearm.L"),
    ("Shoulder.R", (-0.08, 0.02, 0.44), (-0.27, 0.02, 0.40), "Chest"),
    ("UpperArm.R", (-0.27, 0.02, 0.40), (-0.35, 0.045, 0.13), "Shoulder.R"),
    ("Forearm.R", (-0.35, 0.045, 0.13), (-0.33, 0.07, -0.13), "UpperArm.R"),
    ("Hand.R", (-0.33, 0.07, -0.13), (-0.33, 0.08, -0.26), "Forearm.R"),
    ("Thigh.L", (0.115, 0.01, 0.01), (0.125, 0.025, -0.36), "Hips"),
    ("Shin.L", (0.125, 0.025, -0.36), (0.125, 0.035, -0.71), "Thigh.L"),
    ("Foot.L", (0.125, 0.035, -0.71), (0.125, 0.16, -0.82), "Shin.L"),
    ("Thigh.R", (-0.115, 0.01, 0.01), (-0.125, 0.025, -0.36), "Hips"),
    ("Shin.R", (-0.125, 0.025, -0.36), (-0.125, 0.035, -0.71), "Thigh.R"),
    ("Foot.R", (-0.125, 0.035, -0.71), (-0.125, 0.16, -0.82), "Shin.R"),
)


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


def activate(obj):
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj


def apply_rot(obj):
    activate(obj)
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)


def build_rig():
    data = bpy.data.armatures.new("SuitRig")
    arm = bpy.data.objects.new("SuitRig", data)
    bpy.context.scene.collection.objects.link(arm)
    activate(arm)
    bpy.ops.object.mode_set(mode="EDIT")
    edit = {}
    for name, head, tail, parent in BONES:
        bone = data.edit_bones.new(name)
        bone.head = head
        bone.tail = tail
        bone.use_connect = False
        edit[name] = bone
    for name, _head, _tail, parent in BONES:
        if parent:
            edit[name].parent = edit[parent]
    bpy.ops.object.mode_set(mode="OBJECT")
    for pb in arm.pose.bones:
        pb.rotation_mode = "XYZ"
    return arm


def nearest_bone(co, names):
    best = names[0]
    best_d = 1e9
    arm = bpy.data.objects["SuitRig"]
    for name in names:
        bone = arm.data.bones[name]
        head = bone.head_local
        tail = bone.tail_local
        span = tail - head
        length = span.length
        if length < 1e-6:
            dist = (co - head).length
        else:
            t = max(0.0, min(1.0, (co - head).dot(span) / (length * length)))
            dist = (co - (head + span * t)).length
        if dist < best_d:
            best_d = dist
            best = name
    return best, best_d


def region_bones(co):
    x, y, z = co.x, co.y, co.z
    side = "L" if x >= 0.0 else "R"
    ax = abs(x)
    if z < -0.76:
        return ["Foot." + side]
    if z < 0.02 and ax < 0.30 and y < 0.24:
        if z < -0.50:
            return ["Shin." + side, "Foot." + side]
        if z < -0.28:
            return ["Thigh." + side, "Shin." + side]
        return ["Hips", "Thigh." + side]
    if ax > 0.22 and z < 0.50:
        if z < -0.16:
            return ["Hand." + side, "Forearm." + side]
        if z < 0.10:
            return ["Forearm." + side, "Hand." + side]
        if z < 0.34:
            return ["UpperArm." + side, "Forearm." + side]
        return ["Shoulder." + side, "UpperArm." + side]
    if z > 0.54:
        return ["Neck", "Head"]
    if z > 0.32:
        return ["Chest", "Neck"]
    if z > 0.16:
        return ["Spine", "Chest"]
    return ["Hips", "Spine"]


def bind_mesh(obj, arm, rigid):
    obj.vertex_groups.clear()
    groups = {name: obj.vertex_groups.new(name=name) for name, _h, _t, _p in BONES}
    for vert in obj.data.vertices:
        world = obj.matrix_world @ vert.co
        names = region_bones(world)
        if rigid or len(names) == 1:
            bone, _dist = nearest_bone(world, names)
            groups[bone].add([vert.index], 1.0, "REPLACE")
            continue
        scored = []
        for name in names:
            _bone, dist = nearest_bone(world, [name])
            scored.append((dist, name))
        scored.sort()
        d0, n0 = scored[0]
        d1, n1 = scored[1]
        w0 = 1.0 / max(d0, 0.001)
        w1 = 1.0 / max(d1, 0.001)
        total = w0 + w1
        groups[n0].add([vert.index], w0 / total, "REPLACE")
        groups[n1].add([vert.index], w1 / total, "REPLACE")
    mod = obj.modifiers.new("SuitRig", "ARMATURE")
    mod.object = arm
    obj.parent = arm


def bone_parent(obj, arm, bone_name):
    world = obj.matrix_world.copy()
    obj.parent = arm
    obj.parent_type = "BONE"
    obj.parent_bone = bone_name
    bpy.context.view_layer.update()
    obj.matrix_world = world
    bpy.context.view_layer.update()


def make_camera_socket(arm):
    cam_data = bpy.data.cameras.new("CameraSocket")
    cam_data.sensor_fit = "VERTICAL"
    cam_data.angle = math.radians(75.0)
    cam_data.clip_start = 0.05
    cam_data.clip_end = 4000.0
    cam = bpy.data.objects.new("CameraSocket", cam_data)
    bpy.context.scene.collection.objects.link(cam)
    cam.location = (0.0, 0.12, 0.65)
    cam.rotation_mode = "XYZ"
    cam.rotation_euler = (math.radians(90.0), 0.0, 0.0)
    bone_parent(cam, arm, "Head")
    cam["camera_socket"] = 1
    return cam


def clear_pose(arm):
    for pb in arm.pose.bones:
        pb.rotation_mode = "XYZ"
        pb.rotation_euler = (0.0, 0.0, 0.0)
        pb.location = (0.0, 0.0, 0.0)


def key_pose(arm, frame):
    for pb in arm.pose.bones:
        pb.keyframe_insert("rotation_euler", frame=frame)
        pb.keyframe_insert("location", frame=frame)


def set_rot(arm, name, xyz):
    arm.pose.bones[name].rotation_mode = "XYZ"
    arm.pose.bones[name].rotation_euler = xyz


def new_action(arm, name):
    action = bpy.data.actions.new(name)
    action.use_fake_user = True
    arm.animation_data_create()
    arm.animation_data.action = action
    clear_pose(arm)
    return action


def push_nla(arm, action, start, end):
    track = arm.animation_data.nla_tracks.new()
    track.name = action.name
    strip = track.strips.new(action.name, int(start), action)
    strip.action_frame_start = start
    strip.action_frame_end = end


def jog_pose(arm, phase, backward):
    swing = math.sin(phase * math.tau)
    other = math.sin(phase * math.tau + math.pi)
    lift_l = max(0.0, math.sin(phase * math.tau))
    lift_r = max(0.0, math.sin(phase * math.tau + math.pi))
    stride = 0.42 if not backward else 0.30
    lean = -0.08 if not backward else 0.06
    arm.pose.bones["Hips"].location = (0.0, 0.0, 0.018 * abs(swing))
    set_rot(arm, "Hips", (lean * 0.4, 0.0, 0.04 * swing))
    set_rot(arm, "Spine", (lean, 0.0, -0.03 * swing))
    set_rot(arm, "Chest", (lean * 0.5, 0.0, 0.05 * swing))
    set_rot(arm, "Head", (-lean * 0.4, 0.0, 0.0))
    direction = -1.0 if backward else 1.0
    set_rot(arm, "Thigh.L", (direction * stride * swing, 0.0, 0.0))
    set_rot(arm, "Thigh.R", (direction * stride * other, 0.0, 0.0))
    set_rot(arm, "Shin.L", (-0.12 - 0.70 * lift_l, 0.0, 0.0))
    set_rot(arm, "Shin.R", (-0.12 - 0.70 * lift_r, 0.0, 0.0))
    set_rot(arm, "Foot.L", (0.22 * lift_l, 0.0, 0.0))
    set_rot(arm, "Foot.R", (0.22 * lift_r, 0.0, 0.0))
    arm_swing = 0.46 if not backward else 0.26
    set_rot(arm, "UpperArm.L", (-direction * arm_swing * swing, 0.0, 0.10))
    set_rot(arm, "UpperArm.R", (-direction * arm_swing * other, 0.0, -0.10))
    set_rot(arm, "Forearm.L", (0.55, 0.0, 0.0))
    set_rot(arm, "Forearm.R", (0.55, 0.0, 0.0))


def write_jog(arm, name, backward):
    new_action(arm, name)
    frames = 24
    for i in range(frames + 1):
        frame = 1 + i
        clear_pose(arm)
        jog_pose(arm, i / float(frames), backward)
        key_pose(arm, frame)
    push_nla(arm, bpy.data.actions[name], 1, frames + 1)
    say("clip %s" % name)


def write_jump(arm):
    new_action(arm, "jump")
    keys = (
        (1, 0.0, 0.0, 0.0),
        (5, 0.72, -1.05, -0.05),
        (9, 0.18, -0.22, 0.02),
        (14, 0.42, -0.62, 0.05),
        (18, 0.28, -0.40, 0.03),
    )
    for frame, thigh, shin, hip_z in keys:
        clear_pose(arm)
        arm.pose.bones["Hips"].location = (0.0, 0.0, hip_z)
        set_rot(arm, "Spine", (-0.12 if thigh < 0.0 else 0.06, 0.0, 0.0))
        set_rot(arm, "Thigh.L", (thigh, 0.0, 0.04))
        set_rot(arm, "Thigh.R", (thigh, 0.0, -0.04))
        set_rot(arm, "Shin.L", (shin, 0.0, 0.0))
        set_rot(arm, "Shin.R", (shin, 0.0, 0.0))
        set_rot(arm, "Foot.L", (-shin * 0.25, 0.0, 0.0))
        set_rot(arm, "Foot.R", (-shin * 0.25, 0.0, 0.0))
        arm_up = -0.7 if thigh > 0.1 else 0.25
        set_rot(arm, "UpperArm.L", (arm_up, 0.0, 0.18))
        set_rot(arm, "UpperArm.R", (arm_up, 0.0, -0.18))
        set_rot(arm, "Forearm.L", (-0.35, 0.0, 0.0))
        set_rot(arm, "Forearm.R", (-0.35, 0.0, 0.0))
        key_pose(arm, frame)
    push_nla(arm, bpy.data.actions["jump"], 1, 18)
    say("clip jump")


def write_float(arm):
    new_action(arm, "float")
    frames = 32
    for i in range(frames + 1):
        frame = 1 + i
        phase = i / float(frames)
        wave = math.sin(phase * math.tau)
        clear_pose(arm)
        arm.pose.bones["Hips"].location = (0.0, 0.0, 0.012 * wave)
        set_rot(arm, "Spine", (0.04, 0.0, 0.03 * wave))
        set_rot(arm, "Thigh.L", (0.28 + 0.04 * wave, 0.0, 0.06))
        set_rot(arm, "Thigh.R", (0.22 - 0.04 * wave, 0.0, -0.06))
        set_rot(arm, "Shin.L", (-0.42, 0.0, 0.0))
        set_rot(arm, "Shin.R", (-0.36, 0.0, 0.0))
        set_rot(arm, "UpperArm.L", (0.25, 0.0, 0.55 + 0.05 * wave))
        set_rot(arm, "UpperArm.R", (0.25, 0.0, -0.55 - 0.05 * wave))
        set_rot(arm, "Forearm.L", (-0.25, 0.0, 0.0))
        set_rot(arm, "Forearm.R", (-0.25, 0.0, 0.0))
        key_pose(arm, frame)
    push_nla(arm, bpy.data.actions["float"], 1, frames + 1)
    say("clip float")


def write_land(arm):
    new_action(arm, "land")
    keys = (
        (1, 0.28, -0.40, 0.02),
        (5, 0.78, -1.12, -0.06),
        (10, 0.22, -0.34, -0.01),
        (16, 0.0, 0.0, 0.0),
    )
    for frame, thigh, shin, hip_z in keys:
        clear_pose(arm)
        arm.pose.bones["Hips"].location = (0.0, 0.0, hip_z)
        set_rot(arm, "Spine", (0.10 if thigh < -0.3 else 0.0, 0.0, 0.0))
        set_rot(arm, "Thigh.L", (thigh, 0.0, 0.03))
        set_rot(arm, "Thigh.R", (thigh, 0.0, -0.03))
        set_rot(arm, "Shin.L", (shin, 0.0, 0.0))
        set_rot(arm, "Shin.R", (shin, 0.0, 0.0))
        set_rot(arm, "UpperArm.L", (0.15, 0.0, 0.22))
        set_rot(arm, "UpperArm.R", (0.15, 0.0, -0.22))
        set_rot(arm, "Forearm.L", (-0.30, 0.0, 0.0))
        set_rot(arm, "Forearm.R", (-0.30, 0.0, 0.0))
        key_pose(arm, frame)
    push_nla(arm, bpy.data.actions["land"], 1, 16)
    say("clip land")


def aim_bone(arm, name, target_world):
    pb = arm.pose.bones[name]
    head = arm.matrix_world @ pb.head
    direction = mathutils.Vector(target_world) - head
    if direction.length < 1e-6:
        return
    direction.normalize()
    rot = direction.to_track_quat("Y", "Z")
    parent_mat = arm.matrix_world @ pb.parent.matrix if pb.parent else arm.matrix_world
    local = parent_mat.inverted() @ rot.to_matrix().to_4x4()
    pb.rotation_mode = "XYZ"
    pb.rotation_euler = local.to_quaternion().to_euler("XYZ")


def arm_ik(arm, wrist, pole):
    upper = arm.pose.bones["UpperArm.R"]
    fore = arm.pose.bones["Forearm.R"]
    hand = arm.pose.bones["Hand.R"]
    shoulder = arm.matrix_world @ upper.head
    target = mathutils.Vector(wrist)
    pole_p = mathutils.Vector(pole)
    len_u = upper.length
    len_f = fore.length
    to_target = target - shoulder
    dist = max(0.05, min(to_target.length, len_u + len_f - 0.01))
    direction = to_target.normalized()
    cos_elbow = (len_u * len_u + dist * dist - len_f * len_f) / (2.0 * len_u * dist)
    cos_elbow = max(-1.0, min(1.0, cos_elbow))
    along = math.cos(math.acos(cos_elbow)) * len_u
    height = math.sqrt(max(0.0, len_u * len_u - along * along))
    pole_dir = pole_p - shoulder
    pole_dir = pole_dir - direction * pole_dir.dot(direction)
    if pole_dir.length < 1e-5:
        pole_dir = mathutils.Vector((-1.0, 0.0, 0.0))
    pole_dir.normalize()
    elbow = shoulder + direction * along + pole_dir * height
    aim_bone(arm, "UpperArm.R", elbow)
    bpy.context.view_layer.update()
    aim_bone(arm, "Forearm.R", target)
    bpy.context.view_layer.update()
    hand.rotation_mode = "XYZ"
    hand.rotation_euler = (0.2, 0.0, 0.0)


def shade_contact(shade, down_amount):
    slide = float(shade.get("slide_down", 0.9944))
    shade.rotation_euler = (-slide * down_amount, 0.0, 0.0)
    bpy.context.view_layer.update()
    corners = [shade.matrix_world @ mathutils.Vector(corner) for corner in shade.bound_box]
    ys = [c.y for c in corners]
    zs = [c.z for c in corners]
    return mathutils.Vector((-0.04, max(ys) + 0.03, (min(zs) + max(zs)) * 0.5))


def write_visor(arm, shade, name, lowering):
    new_action(arm, name)
    shade.animation_data_create()
    shade_action = bpy.data.actions.new(name + "_shade")
    shade_action.use_fake_user = True
    shade.animation_data.action = shade_action
    shade.rotation_mode = "XYZ"
    shade.rotation_quaternion = (1.0, 0.0, 0.0, 0.0)
    slide = float(shade.get("slide_down", 0.9944))
    frames = 36
    pole = (-0.62, 0.18, 0.42)
    rest = mathutils.Vector((-0.33, 0.10, -0.18))
    for frame in range(1, frames + 1):
        clear_pose(arm)
        if lowering:
            amount = 0.0 if frame < 12 else (1.0 if frame > 26 else (frame - 12) / 14.0)
        else:
            amount = 1.0 if frame < 12 else (0.0 if frame > 26 else 1.0 - (frame - 12) / 14.0)
        shade.rotation_euler = (-slide * amount, 0.0, 0.0)
        shade.keyframe_insert("rotation_euler", frame=frame)
        contact = shade_contact(shade, amount)
        use_ik = True
        if frame <= 4 or frame >= 34:
            wrist = rest
            use_ik = False
        elif frame < 12:
            t = (frame - 4) / 8.0
            mid = mathutils.Vector((-0.48, 0.22, 0.38))
            wrist = rest.lerp(mid, min(1.0, t * 1.2)).lerp(contact, max(0.0, t - 0.35) / 0.65)
        elif frame <= 26:
            wrist = contact
        else:
            t = (frame - 26) / 8.0
            mid = mathutils.Vector((-0.48, 0.22, 0.38))
            wrist = contact.lerp(mid, min(1.0, t / 0.55)).lerp(rest, max(0.0, t - 0.45) / 0.55)
        set_rot(arm, "Chest", (0.0, 0.0, -0.04 if use_ik else 0.0))
        set_rot(arm, "Head", (0.03 if use_ik else 0.0, 0.0, 0.0))
        if use_ik:
            # Right hand rises outside the chest and meets the gold shade.
            reach = 0.0 if frame <= 4 or frame >= 34 else 1.0
            if frame < 12:
                reach = (frame - 4) / 8.0
            elif frame > 26:
                reach = 1.0 - (frame - 26) / 8.0
            reach = max(0.0, min(1.0, reach))
            set_rot(arm, "Shoulder.R", (0.15 * reach, 0.0, -0.25 * reach))
            set_rot(arm, "UpperArm.R", (1.55 * reach, 0.0, -0.55 * reach))
            set_rot(arm, "Forearm.R", (0.95 * reach, 0.0, 0.15 * reach))
            set_rot(arm, "Hand.R", (0.25 * reach, 0.0, 0.0))
        key_pose(arm, frame)
    track = shade.animation_data.nla_tracks.new()
    track.name = name
    strip = track.strips.new(name, 1, shade_action)
    strip.action_frame_start = 1
    strip.action_frame_end = frames
    push_nla(arm, bpy.data.actions[name], 1, frames)
    shade.rotation_euler = (0.0, 0.0, 0.0)
    say("clip %s" % name)


def setup_view():
    scene = bpy.context.scene
    scene.render.fps = FPS
    try:
        scene.render.engine = "BLENDER_EEVEE"
    except TypeError:
        scene.render.engine = "BLENDER_EEVEE_NEXT"
    scene.render.resolution_x = 720
    scene.render.resolution_y = 1100
    scene.render.film_transparent = False
    scene.view_settings.view_transform = "Standard"
    cam = bpy.data.objects.get("View")
    if cam is None:
        cam_data = bpy.data.cameras.new("View")
        cam = bpy.data.objects.new("View", cam_data)
        scene.collection.objects.link(cam)
    scene.camera = cam
    return scene, cam


def aim(cam, location, target):
    cam.location = location
    look = mathutils.Vector(target) - mathutils.Vector(location)
    cam.rotation_mode = "QUATERNION"
    cam.rotation_quaternion = look.to_track_quat("-Z", "Y")


def render_checks(arm, shade):
    os.makedirs(CHECK, exist_ok=True)
    scene, cam = setup_view()
    shots = (
        ("jog_forward", 7, False),
        ("jog_back", 7, False),
        ("jump", 5, False),
        ("jump", 14, False),
        ("float", 8, False),
        ("land", 5, False),
        ("visor_down", 12, True),
        ("visor_down", 20, True),
        ("visor_down", 26, True),
        ("visor_up", 12, True),
        ("visor_up", 20, True),
        ("visor_up", 26, True),
    )
    for action_name, frame, helmet_on in shots:
        for mesh_name in HELMET_MESHES:
            obj = bpy.data.objects.get(mesh_name)
            if obj is None:
                continue
            hide = (not helmet_on) or mesh_name.startswith("Crack")
            obj.hide_render = hide
            obj.hide_set(hide)
        for track in arm.animation_data.nla_tracks:
            track.mute = True
        arm.animation_data.action = bpy.data.actions[action_name]
        shade_action = bpy.data.actions.get(action_name + "_shade")
        if shade.animation_data:
            for track in shade.animation_data.nla_tracks:
                track.mute = True
        if shade.animation_data and shade_action:
            shade.rotation_mode = "XYZ"
            shade.animation_data.action = shade_action
        elif shade.animation_data:
            shade.animation_data.action = None
            shade.rotation_euler = (0.0, 0.0, 0.0)
        scene.frame_set(frame)
        bpy.context.view_layer.update()
        aim(cam, (0.35, 2.85, 0.15), (0.0, 0.04, -0.05))
        scene.render.filepath = os.path.join(CHECK, "%s_%02d.png" % (action_name, frame))
        bpy.ops.render.render(write_still=True)
        say("check %s %d" % (action_name, frame))
    for mesh_name in HELMET_MESHES:
        obj = bpy.data.objects.get(mesh_name)
        if obj:
            hide = mesh_name.startswith("Crack")
            obj.hide_render = hide
            obj.hide_set(hide)


def export_glb(path, include_helmet):
    bpy.ops.object.select_all(action="DESELECT")
    names = list(SUIT_MESHES) + ["SuitRig"]
    if include_helmet:
        names.extend(HELMET_MESHES)
        names.append("CameraSocket")
    for name in names:
        obj = bpy.data.objects.get(name)
        if obj is None:
            say("export missing %s" % name)
            continue
        obj.hide_set(False)
        obj.select_set(True)
    bpy.context.view_layer.objects.active = bpy.data.objects["SuitRig"]
    bpy.ops.export_scene.gltf(
        filepath=path,
        export_format="GLB",
        use_selection=True,
        export_apply=False,
        export_yup=True,
        export_animations=True,
        export_animation_mode="ACTIONS",
        export_nla_strips=False,
        export_skins=True,
        export_morph=False,
        export_extras=True,
        export_materials="EXPORT",
        export_texcoords=True,
        export_normals=True,
        export_cameras=include_helmet,
        export_lights=False,
    )
    say("exported %s" % path)


def hide_helmet(hide):
    for name in HELMET_MESHES:
        obj = bpy.data.objects.get(name)
        if obj is None:
            continue
        crack = name.startswith("Crack")
        obj.hide_set(hide or crack)
        obj.hide_render = hide or crack


def main():
    bpy.ops.wm.open_mainfile(filepath=SRC)
    for obj in list(bpy.data.objects):
        if obj.type in {"LIGHT", "CAMERA"}:
            bpy.data.objects.remove(obj, do_unlink=True)
    for name in SUIT_MESHES:
        apply_rot(bpy.data.objects[name])
    arm = build_rig()
    for name in SUIT_MESHES:
        bind_mesh(bpy.data.objects[name], arm, name in RIGID)
    for name in HELMET_MESHES:
        obj = bpy.data.objects.get(name)
        if obj is None:
            say("helmet mesh missing %s" % name)
            continue
        bone_parent(obj, arm, "Head")
    make_camera_socket(arm)
    shade = bpy.data.objects["VisorShade"]
    shade.rotation_mode = "XYZ"
    write_jog(arm, "jog_forward", False)
    write_jog(arm, "jog_back", True)
    write_jump(arm)
    write_float(arm)
    write_land(arm)
    write_visor(arm, shade, "visor_down", True)
    write_visor(arm, shade, "visor_up", False)
    clear_pose(arm)
    shade.rotation_euler = (0.0, 0.0, 0.0)
    render_checks(arm, shade)
    hide_helmet(False)
    export_glb(os.path.join(FIN, "suit_with_helmet_anim.glb"), True)
    shutil.copy2(
        os.path.join(FIN, "suit_with_helmet_anim.glb"),
        os.path.join(RAW, "suit_with_helmet_anim.glb"),
    )
    hide_helmet(True)
    export_glb(os.path.join(FIN, "suit_anim.glb"), False)
    shutil.copy2(os.path.join(FIN, "suit_anim.glb"), os.path.join(RAW, "suit_anim.glb"))
    hide_helmet(False)
    save_blend(BLEND)


if __name__ == "__main__":
    main()
