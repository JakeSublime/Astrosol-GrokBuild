"""Give VisorShade a stronger gold tint that cuts light.

The shade stays the gold sun shield. The pane is a richer gold lens, more
opaque than the visor, so looking through it darkens the view and adds a
clear gold cast.
"""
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
SHADE_ALPHA = 0.58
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


def tint_shade(mat):
    if mat is None or not mat.use_nodes:
        raise RuntimeError("shade tint missing VisorShade material")
    bsdf = next((n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
    if bsdf is None:
        raise RuntimeError("shade tint VisorShade has no Principled BSDF")
    bsdf.inputs["Metallic"].default_value = 0.04
    bsdf.inputs["Roughness"].default_value = 0.42
    if "Transmission Weight" in bsdf.inputs:
        bsdf.inputs["Transmission Weight"].default_value = 0.0
    alpha = bsdf.inputs["Alpha"]
    if alpha.links:
        src = alpha.links[0].from_node
        if src.type == "MATH" and src.operation == "MULTIPLY":
            src.inputs[1].default_value = SHADE_ALPHA
        else:
            raise RuntimeError("shade tint alpha is linked from %s" % src.type)
    else:
        alpha.default_value = SHADE_ALPHA
    try:
        mat.blend_method = "BLEND"
    except Exception:
        pass
    if hasattr(mat, "surface_render_method"):
        mat.surface_render_method = "BLENDED"
    mat.use_backface_culling = False
    if hasattr(mat, "show_transparent_back"):
        mat.show_transparent_back = True
    say("VisorShade tint alpha %.2f metallic 0.04" % SHADE_ALPHA)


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
            raise RuntimeError("shade tint missing helmet mesh %s" % name)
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


def render_eye(path, frame):
    scene = bpy.context.scene
    arm = bpy.data.objects["SuitRig"]
    arm.animation_data_create()
    arm.animation_data.action = bpy.data.actions["visor_down"]
    scene.frame_set(frame)
    try:
        scene.render.engine = "BLENDER_EEVEE"
    except TypeError:
        scene.render.engine = "BLENDER_EEVEE_NEXT"
    world = scene.world
    if world is None:
        world = bpy.data.worlds.new("ShadeWorld")
        scene.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes.get("Background")
    if bg is not None:
        bg.inputs[0].default_value = (0.55, 0.62, 0.70, 1.0)
        bg.inputs[1].default_value = 1.0
    sock = bpy.data.objects["CameraSocket"]
    cam = bpy.data.objects.get("ShadeTintCam")
    if cam is None:
        cam = bpy.data.objects.new("ShadeTintCam", bpy.data.cameras.new("ShadeTintCam"))
        scene.collection.objects.link(cam)
    scene.camera = cam
    cam.location = sock.matrix_world.translation.copy()
    cam.rotation_mode = "XYZ"
    cam.rotation_euler = (1.57079632679, 0.0, 0.0)
    cam.data.sensor_fit = "VERTICAL"
    cam.data.angle = 1.308996939
    cam.data.clip_start = 0.005
    scene.render.resolution_x = 960
    scene.render.resolution_y = 540
    glass = bpy.data.objects.get("VisorGlass")
    if glass is not None:
        glass.hide_render = True
    hide_play_meshes()
    os.makedirs(os.path.dirname(path), exist_ok=True)
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    say("rendered %s" % path)
    if glass is not None:
        glass.hide_render = False


def tint_helmet():
    if not os.path.isfile(HELMET_BLEND):
        raise RuntimeError("shade tint missing helmet blend %s" % HELMET_BLEND)
    bpy.ops.wm.open_mainfile(filepath=HELMET_BLEND)
    shade = bpy.data.objects.get("VisorShade")
    if shade is None or not shade.data.materials:
        raise RuntimeError("shade tint helmet blend is missing VisorShade")
    tint_shade(shade.data.materials[0])
    hide_play_meshes()
    save_blend(HELMET_BLEND)
    export_helmet(HELMET_GLB)
    raw_copy = os.path.join(HELMET_RAW, "helmet_interior.glb")
    with open(HELMET_GLB, "rb") as src, open(raw_copy, "wb") as dst:
        dst.write(src.read())
    say("copied %s" % raw_copy)


def tint_suit():
    if not os.path.isfile(BLEND):
        raise RuntimeError("shade tint missing rig %s" % BLEND)
    bpy.ops.wm.open_mainfile(filepath=BLEND)
    arm = bpy.data.objects.get("SuitRig")
    shade = bpy.data.objects.get("VisorShade")
    if arm is None or shade is None or not shade.data.materials:
        raise RuntimeError("shade tint rig is missing SuitRig or VisorShade")
    for needed in KEEP:
        if bpy.data.actions.get(needed) is None:
            raise RuntimeError("shade tint needs the existing %s action" % needed)
    tint_shade(shade.data.materials[0])
    render_eye(os.path.join(CHECK, "shade_tint_up_eye.png"), 1)
    render_eye(os.path.join(CHECK, "shade_tint_down_eye.png"), 34)
    for name in KEEP:
        bpy.data.actions[name].use_fake_user = True
    hide_play_meshes()
    item = bpy.data.actions.get("hold_item")
    arm.animation_data_create()
    arm.animation_data.action = item
    bpy.context.scene.frame_set(1)
    save_blend(BLEND)
    export_suit(GLB, arm)
    say("shade tint done actions %s" % ",".join(sorted(a.name for a in bpy.data.actions)))


def main():
    tint_helmet()
    tint_suit()


if __name__ == "__main__":
    main()
