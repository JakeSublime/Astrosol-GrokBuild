"""Visor up on the suit-and-helmet rig.

The shade starts down. The right arm rises with the elbow out. The palm
faces the sunshade and sets on the right of the lowered shade, as close
to the middle as the arm can reach without clipping the helmet. The hand
and shade slide up until the shade is parked above the glass. The hand
pulls away with the elbow still out, then the arm drops back to the ready
stance. The shade stays up. The earlier actions stay on the rig.
"""
import math
import os
import sys
import shutil

import bpy
import mathutils

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from quantize_maps import quantize_glb_png16

PROJECT = r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)"
KEPT_SUIT = os.path.join(PROJECT, "assets", "art", "_raw", "suit")
WORK = os.path.join(PROJECT, "temp", "_asset-dump", "suit")
RAW = os.path.join(WORK, "raw")
FIN = os.path.join(PROJECT, "assets", "art", "equipment", "suit")
BLEND = os.path.join(RAW, "suit_rig.blend")
GLB = os.path.join(FIN, "suit_with_helmet_rig.glb")
CHECK = os.path.join(RAW, "anim_check")

FPS = 24
END = 34
KEEP = ("jog_forward", "jog_back", "jump", "float", "land", "fall_damage", "visor_down")


def say(msg):
    print(msg, flush=True)


def rad(degrees):
    return math.radians(degrees)


def clear_pose(arm):
    for bone in arm.pose.bones:
        bone.rotation_mode = "XYZ"
        bone.rotation_euler = (0.0, 0.0, 0.0)
        bone.location = (0.0, 0.0, 0.0)


def key_pose(arm, frame, pose):
    clear_pose(arm)
    for name, values in pose.items():
        bone = arm.pose.bones[name]
        if "rot" in values:
            bone.rotation_euler = tuple(rad(v) for v in values["rot"])
        if "loc" in values:
            bone.location = values["loc"]
    for bone in arm.pose.bones:
        bone.keyframe_insert(data_path="rotation_euler", frame=frame)
        bone.keyframe_insert(data_path="location", frame=frame)


def ready(visor):
    return {
        "Hips": {"rot": (-2.0, 0.0, 0.0)},
        "Chest": {"rot": (-3.0, 0.0, 0.0)},
        "Head": {"rot": (2.0, 0.0, 0.0)},
        "Thigh.L": {"rot": (4.0, 0.0, 0.0)},
        "Thigh.R": {"rot": (4.0, 0.0, 0.0)},
        "Shin.L": {"rot": (-6.0, 0.0, 0.0)},
        "Shin.R": {"rot": (-6.0, 0.0, 0.0)},
        "UpperArm.L": {"rot": (0.0, 0.0, 8.0)},
        "UpperArm.R": {"rot": (0.0, 0.0, -8.0)},
        "Forearm.L": {"rot": (16.0, 0.0, 0.0)},
        "Forearm.R": {"rot": (16.0, 0.0, 0.0)},
        "Visor": {"rot": (0.0, visor, 0.0)},
    }


def with_arm(visor, shoulder, upper, forearm, hand):
    pose = ready(visor)
    pose["Shoulder.R"] = {"rot": shoulder}
    pose["UpperArm.R"] = {"rot": upper}
    pose["Forearm.R"] = {"rot": forearm}
    pose["Hand.R"] = {"rot": hand}
    return pose


def visor_poses():
    # Reverse of visor down. The elbow stays out, the palm meets the lowered
    # shade, and the hand rides the shade back up.
    lift = with_arm(0.0, (8.0, 0.0, -8.0), (40.0, 8.0, -70.0), (-40.0, 0.0, 0.0), (0.0, -16.0, 0.0))
    out = with_arm(0.0, (16.0, 0.0, -16.0), (62.0, 12.0, -130.0), (-55.0, 0.0, 0.0), (0.0, -28.0, 0.0))
    high = with_arm(0.0, (20.0, 0.0, -20.0), (70.0, 10.0, -160.0), (-50.0, 0.0, 0.0), (0.0, -40.0, 0.0))
    park = with_arm(0.0, (20.0, 0.0, -20.0), (78.0, 18.0, -155.0), (-72.0, 0.0, 0.0), (-10.0, -50.0, 8.0))
    mid = with_arm(-28.5, (20.0, 0.0, -20.0), (92.0, 18.0, -155.0), (-88.0, 0.0, 0.0), (-10.0, -50.0, 8.0))
    down = with_arm(-57.0, (20.0, 0.0, -20.0), (108.0, 28.0, -155.0), (-88.0, 0.0, 0.0), (-10.0, -50.0, 8.0))
    away = with_arm(-57.0, (18.0, 0.0, -16.0), (78.0, 16.0, -140.0), (-60.0, 0.0, 0.0), (0.0, -24.0, 0.0))
    drop = with_arm(-57.0, (8.0, 0.0, -8.0), (42.0, 8.0, -70.0), (-36.0, 0.0, 0.0), (0.0, -8.0, 0.0))
    return (
        (1, ready(-57.0)),
        (4, with_arm(-57.0, (0.0, 0.0, 0.0), (16.0, 0.0, -20.0), (-8.0, 0.0, 0.0), (0.0, 0.0, 0.0))),
        (7, drop),
        (10, away),
        (13, down),
        (15, down),
        (18, mid),
        (21, park),
        (24, high),
        (27, out),
        (30, lift),
        (34, ready(0.0)),
    )


def save_blend(path):
    if os.path.exists(path):
        old = path + ".old"
        if os.path.exists(old):
            os.remove(old)
        os.replace(path, old)
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=path)
    say("saved %s" % path)


def export_glb(path, arm):
    bpy.ops.object.select_all(action="DESELECT")
    for obj in bpy.data.objects:
        if obj.type == "MESH":
            obj.hide_set(False)
            obj.select_set(True)
    ground = bpy.data.objects.get("FallGround")
    if ground is not None:
        ground.select_set(False)
    arm.select_set(True)
    bpy.data.objects["CameraSocket"].select_set(True)
    bpy.context.view_layer.objects.active = arm
    bpy.ops.export_scene.gltf(
        filepath=path,
        export_format="GLB",
        use_selection=True,
        export_apply=False,
        export_yup=True,
        export_animations=True,
        export_animation_mode="ACTIONS",
        export_skins=True,
        export_morph=False,
        export_extras=True,
        export_materials="EXPORT",
        export_texcoords=True,
        export_normals=True,
        export_cameras=False,
        export_lights=False,
        export_frame_range=False,
    )
    say("exported %s" % path)
    quantize_glb_png16(path)


def render_to(scene, path, loc, look, lens, clip):
    cam = bpy.data.objects.get("VisorCam")
    if cam is None:
        cam = bpy.data.objects.new("VisorCam", bpy.data.cameras.new("VisorCam"))
        scene.collection.objects.link(cam)
    cam.data.lens = lens
    cam.data.clip_start = clip
    cam.data.clip_end = 100.0
    scene.camera = cam
    cam.location = loc
    cam.rotation_mode = "QUATERNION"
    direction = mathutils.Vector(look) - mathutils.Vector(loc)
    cam.rotation_quaternion = direction.to_track_quat("-Z", "Y")
    scene.render.filepath = path
    scene.render.image_settings.file_format = "PNG"
    bpy.ops.render.render(write_still=True)
    say("rendered %s" % path)


def shade_span(shade):
    deps = bpy.context.evaluated_depsgraph_get()
    ev = shade.evaluated_get(deps)
    mesh = ev.to_mesh()
    zs = [(ev.matrix_world @ v.co).z for v in mesh.vertices]
    ev.to_mesh_clear()
    return min(zs), max(zs)


def render_checks(arm):
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_EEVEE"
    world = scene.world
    if world is not None and world.node_tree is not None:
        bg = world.node_tree.nodes.get("Background")
        if bg is not None:
            bg.inputs[0].default_value = (0.62, 0.66, 0.7, 1.0)
            bg.inputs[1].default_value = 1.0
    if bpy.data.objects.get("VisorSun") is None:
        sun = bpy.data.lights.new("VisorSun", "SUN")
        sun.energy = 3.0
        sun_obj = bpy.data.objects.new("VisorSun", sun)
        scene.collection.objects.link(sun_obj)
        sun_obj.rotation_euler = (0.6, 0.2, 0.4)
    for name in ("CrackLight", "CrackHeavy"):
        obj = bpy.data.objects.get(name)
        if obj is not None:
            obj.hide_render = True
    for obj in bpy.data.objects:
        if obj.type == "MESH" and obj.name.startswith("Leak"):
            obj.hide_render = True
            obj.hide_set(True)
    os.makedirs(CHECK, exist_ok=True)
    shade = bpy.data.objects["VisorShade"]
    ring = bpy.data.objects.get("HelmetRing")
    widest = 0.0
    for frame in range(1, END + 1):
        scene.frame_set(frame)
        bpy.context.view_layer.update()
        hand = arm.matrix_world @ arm.pose.bones["Hand.R"].tail
        if hand.x > widest:
            widest = hand.x
    say("visor_up widest hand x %.3f" % widest)
    for frame in (1, 7, 10, 13, 18, 21, 27, 34):
        scene.frame_set(frame)
        bpy.context.view_layer.update()
        low, high = shade_span(shade)
        hand = arm.matrix_world @ arm.pose.bones["Hand.R"].tail
        say(
            "visor_up frame %d shade Z %.3f..%.3f hand %.3f %.3f %.3f"
            % (frame, low, high, hand.x, hand.y, hand.z)
        )
        scene.render.resolution_x = 800
        scene.render.resolution_y = 800
        render_to(
            scene,
            os.path.join(CHECK, "visor_up_%02d.png" % frame),
            (1.15, 1.45, 0.7),
            (0.04, 0.16, 0.52),
            42,
            0.02,
        )
        if ring is not None:
            ring.hide_render = True
        scene.render.resolution_x = 960
        scene.render.resolution_y = 540
        eye = bpy.data.objects.get("VisorEye")
        if eye is None:
            eye = bpy.data.objects.new("VisorEye", bpy.data.cameras.new("VisorEye"))
            scene.collection.objects.link(eye)
            eye.data.lens = 16
            eye.data.clip_start = 0.005
            eye.data.clip_end = 20.0
        scene.camera = eye
        eye.location = (0.0, 0.12, 0.65)
        eye.rotation_mode = "XYZ"
        eye.rotation_euler = (math.radians(90.0), 0.0, 0.0)
        scene.render.filepath = os.path.join(CHECK, "visor_up_%02d_eye.png" % frame)
        bpy.ops.render.render(write_still=True)
        say("rendered visor_up_%02d_eye.png" % frame)
        if ring is not None:
            ring.hide_render = False


def main():
    if not os.path.isfile(BLEND):
        raise RuntimeError("visor up missing rig %s" % BLEND)
    bpy.ops.wm.open_mainfile(filepath=BLEND)
    arm = bpy.data.objects.get("SuitRig")
    if arm is None:
        raise RuntimeError("visor up missing SuitRig")
    for needed in KEEP:
        if bpy.data.actions.get(needed) is None:
            raise RuntimeError("visor up needs the existing %s action" % needed)

    scene = bpy.context.scene
    scene.render.fps = FPS
    scene.frame_start = 1
    scene.frame_end = END
    bpy.context.preferences.edit.keyframe_new_interpolation_type = "LINEAR"

    old = bpy.data.actions.get("visor_up")
    if old is not None:
        bpy.data.actions.remove(old)
    action = bpy.data.actions.new("visor_up")
    action.use_fake_user = True
    arm.animation_data_create()
    arm.animation_data.action = action
    for frame, pose in visor_poses():
        key_pose(arm, frame, pose)
        say("keyed visor_up frame %d" % frame)

    for name in KEEP:
        kept = bpy.data.actions.get(name)
        if kept is None:
            raise RuntimeError("visor up lost %s" % name)
        kept.use_fake_user = True

    save_blend(BLEND)
    export_glb(GLB, arm)
    render_checks(arm)
    say("visor up done actions %s" % ",".join(sorted(a.name for a in bpy.data.actions)))


if __name__ == "__main__":
    main()
