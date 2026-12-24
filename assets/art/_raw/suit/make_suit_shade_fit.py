"""Center the lowered sunshade on the visor and grow it 1 percent.

The suit clips turned the shade 58 degrees. The helmet lands the shade
on the glass at 57 degrees, so 58 left a larger gap at the top. The
lowered pose now uses that 57 degree seat, and the pane is 1 percent
larger so the rim stays covered.
"""
import math
import os
import sys

import bpy

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from quantize_maps import quantize_glb_png16

PROJECT = r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)"
WORK = os.path.join(PROJECT, "temp", "_asset-dump", "suit")
RAW = os.path.join(WORK, "raw")
HELMET_RAW = os.path.join(PROJECT, "temp", "_asset-dump", "helmet", "raw")
HELMET_FIN = os.path.join(PROJECT, "temp", "_asset-dump", "helmet", "finished")
BLEND = os.path.join(RAW, "suit_rig.blend")
GLB = os.path.join(PROJECT, "assets", "art", "equipment", "suit", "suit_with_helmet_rig.glb")
HELMET_BLEND = os.path.join(HELMET_RAW, "helmet_interior.blend")
HELMET_GLB = os.path.join(HELMET_FIN, "helmet_interior.glb")
CHECK = os.path.join(RAW, "anim_check")
SHADE_SCALE = 1.01
DOWN_RAD = math.radians(-57.0)
MID_RAD = math.radians(-28.5)
OLD_DOWN = -1.0123
OLD_MID = -0.5061
KEEP = (
    "jog_forward",
    "jog_back",
    "jump",
    "float",
    "land",
    "fall_damage",
    "visor_down",
    "visor_up",
    "hold_item",
    "hold_tool",
    "oxygen_leak",
)


def say(msg):
    print(msg, flush=True)


def save_blend(path):
    if os.path.exists(path):
        old = path + ".old"
        if os.path.exists(old):
            os.remove(old)
        os.replace(path, old)
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=path)
    say("saved %s" % path)


def action_fcurves(action):
    if hasattr(action, "fcurves") and action.fcurves:
        return list(action.fcurves)
    curves = []
    for layer in getattr(action, "layers", []):
        for strip in layer.strips:
            for bag in getattr(strip, "channelbags", []):
                curves.extend(list(bag.fcurves))
    return curves


def retarget_visor(action):
    changed = 0
    for fc in action_fcurves(action):
        if 'pose.bones["Visor"].rotation_euler' not in fc.data_path:
            continue
        if fc.array_index != 1:
            continue
        for kp in fc.keyframe_points:
            y = kp.co.y
            if abs(y - OLD_DOWN) < 0.0002:
                kp.co.y = DOWN_RAD
                changed += 1
            elif abs(y - OLD_MID) < 0.0002:
                kp.co.y = MID_RAD
                changed += 1
        fc.update()
    say("%s visor keys retargeted %d" % (action.name, changed))
    if changed < 1:
        raise RuntimeError("shade fit found no Visor down keys on %s" % action.name)
    return changed


def scale_shade(obj, scale):
    mesh = obj.data
    xs = [v.co.x for v in mesh.vertices]
    ys = [v.co.y for v in mesh.vertices]
    zs = [v.co.z for v in mesh.vertices]
    cx = (min(xs) + max(xs)) * 0.5
    cy = (min(ys) + max(ys)) * 0.5
    cz = (min(zs) + max(zs)) * 0.5
    for vert in mesh.vertices:
        vert.co.x = cx + (vert.co.x - cx) * scale
        vert.co.y = cy + (vert.co.y - cy) * scale
        vert.co.z = cz + (vert.co.z - cz) * scale
    mesh.update()
    say("%s scaled %.2f about (%.4f, %.4f, %.4f)" % (obj.name, scale, cx, cy, cz))


def eval_bounds(obj):
    deps = bpy.context.evaluated_depsgraph_get()
    ev = obj.evaluated_get(deps)
    mesh = ev.to_mesh()
    pts = [ev.matrix_world @ v.co for v in mesh.vertices]
    ev.to_mesh_clear()
    return (
        min(p.x for p in pts),
        max(p.x for p in pts),
        min(p.z for p in pts),
        max(p.z for p in pts),
    )


def hide_play_meshes():
    for name in ("CrackLight", "CrackHeavy"):
        obj = bpy.data.objects.get(name)
        if obj is not None:
            obj.hide_render = True
            obj.hide_set(True)
    for obj in bpy.data.objects:
        if obj.type == "MESH" and obj.name.startswith("Leak"):
            obj.hide_render = True
            obj.hide_set(True)


def export_suit(path, arm):
    bpy.ops.object.select_all(action="DESELECT")
    for obj in bpy.data.objects:
        if obj.type == "MESH":
            obj.hide_set(False)
            obj.select_set(True)
    ground = bpy.data.objects.get("FallGround")
    if ground is not None:
        ground.select_set(False)
    arm.select_set(True)
    for sock_name in ("CameraSocket", "HandSocket.R", "ToolSocket.R"):
        sock = bpy.data.objects.get(sock_name)
        if sock is not None:
            sock.select_set(True)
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


def export_helmet(path):
    names = ("HelmetRing", "HelmetFloor", "VisorGlass", "VisorShade", "CrackLight", "CrackHeavy")
    bpy.ops.object.select_all(action="DESELECT")
    ring = bpy.data.objects["HelmetRing"]
    for name in names:
        obj = bpy.data.objects.get(name)
        if obj is None:
            raise RuntimeError("shade fit missing helmet mesh %s" % name)
        obj.hide_set(False)
        obj.select_set(True)
    bpy.context.view_layer.objects.active = ring
    bpy.ops.export_scene.gltf(
        filepath=path,
        export_format="GLB",
        use_selection=True,
        export_apply=True,
        export_yup=True,
        export_animations=False,
        export_skins=False,
        export_morph=False,
        export_extras=True,
        export_materials="EXPORT",
        export_texcoords=True,
        export_normals=True,
        export_cameras=False,
        export_lights=False,
    )
    say("exported %s" % path)
    quantize_glb_png16(path)


def render_front(path):
    scene = bpy.context.scene
    try:
        scene.render.engine = "BLENDER_EEVEE"
    except TypeError:
        scene.render.engine = "BLENDER_EEVEE_NEXT"
    scene.render.resolution_x = 800
    scene.render.resolution_y = 800
    cam = bpy.data.objects.get("ShadeFitCam")
    if cam is None:
        cam = bpy.data.objects.new("ShadeFitCam", bpy.data.cameras.new("ShadeFitCam"))
        scene.collection.objects.link(cam)
    scene.camera = cam
    cam.location = (0.0, 0.72, 0.66)
    look = bpy.data.objects["VisorGlass"].matrix_world.translation - cam.location
    cam.rotation_mode = "QUATERNION"
    cam.rotation_quaternion = look.to_track_quat("-Z", "Y")
    cam.data.lens = 50
    cam.data.clip_start = 0.01
    hide_play_meshes()
    os.makedirs(os.path.dirname(path), exist_ok=True)
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    say("rendered %s" % path)


def fit_helmet():
    if not os.path.isfile(HELMET_BLEND):
        raise RuntimeError("shade fit missing helmet blend %s" % HELMET_BLEND)
    bpy.ops.wm.open_mainfile(filepath=HELMET_BLEND)
    shade = bpy.data.objects.get("VisorShade")
    if shade is None:
        raise RuntimeError("shade fit helmet blend is missing VisorShade")
    scale_shade(shade, SHADE_SCALE)
    hide_play_meshes()
    save_blend(HELMET_BLEND)
    export_helmet(HELMET_GLB)
    raw_copy = os.path.join(HELMET_RAW, "helmet_interior.glb")
    with open(HELMET_GLB, "rb") as src, open(raw_copy, "wb") as dst:
        dst.write(src.read())
    say("copied %s" % raw_copy)


def fit_suit():
    if not os.path.isfile(BLEND):
        raise RuntimeError("shade fit missing rig %s" % BLEND)
    bpy.ops.wm.open_mainfile(filepath=BLEND)
    arm = bpy.data.objects.get("SuitRig")
    shade = bpy.data.objects.get("VisorShade")
    glass = bpy.data.objects.get("VisorGlass")
    if arm is None or shade is None or glass is None:
        raise RuntimeError("shade fit rig is missing SuitRig, VisorShade, or VisorGlass")
    for needed in KEEP:
        if bpy.data.actions.get(needed) is None:
            raise RuntimeError("shade fit needs the existing %s action" % needed)
    retarget_visor(bpy.data.actions["visor_down"])
    retarget_visor(bpy.data.actions["visor_up"])
    scale_shade(shade, SHADE_SCALE)
    arm.animation_data_create()
    arm.animation_data.action = bpy.data.actions["visor_down"]
    bpy.context.scene.frame_set(34)
    bpy.context.view_layer.update()
    sb = eval_bounds(shade)
    gb = eval_bounds(glass)
    say(
        "down shade X %.4f..%.4f Z %.4f..%.4f  glass X %.4f..%.4f Z %.4f..%.4f"
        % (sb[0], sb[1], sb[2], sb[3], gb[0], gb[1], gb[2], gb[3])
    )
    if sb[0] > gb[0] - 0.0005 or sb[1] < gb[1] + 0.0005 or sb[2] > gb[2] - 0.0005 or sb[3] < gb[3] + 0.0005:
        raise RuntimeError("shade fit lowered shade does not cover the glass")
    center_dz = ((sb[2] + sb[3]) * 0.5) - ((gb[2] + gb[3]) * 0.5)
    if abs(center_dz) > 0.0015:
        raise RuntimeError("shade fit lowered shade center is off by %.4f m" % center_dz)
    render_front(os.path.join(CHECK, "shade_fit_down_front.png"))
    for name in KEEP:
        bpy.data.actions[name].use_fake_user = True
    hide_play_meshes()
    item = bpy.data.actions.get("hold_item")
    arm.animation_data.action = item
    bpy.context.scene.frame_set(1)
    save_blend(BLEND)
    export_suit(GLB, arm)
    say("shade fit done actions %s" % ",".join(sorted(a.name for a in bpy.data.actions)))


def main():
    fit_helmet()
    fit_suit()


if __name__ == "__main__":
    main()
