import math
import os

import bpy
import mathutils

OUT = r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)\assets\art\_dump\_blender\tmp\anim_now"
os.makedirs(OUT, exist_ok=True)

bpy.ops.wm.open_mainfile(filepath=r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)\assets\art\_dump\suit\raw\suit_anim.blend")
scene = bpy.context.scene
try:
    scene.render.engine = "BLENDER_EEVEE"
except TypeError:
    scene.render.engine = "BLENDER_EEVEE_NEXT"
scene.render.resolution_x = 720
scene.render.resolution_y = 960
scene.render.film_transparent = False
scene.view_settings.view_transform = "Standard"

for name in ("HelmetRing", "HelmetFloor", "VisorGlass", "VisorShade", "CrackLight", "CrackHeavy"):
    obj = bpy.data.objects.get(name)
    if obj:
        obj.hide_render = False
        obj.hide_set(False)

cam = bpy.data.objects["View"]
scene.camera = cam

def aim(location, target):
    cam.location = location
    look = mathutils.Vector(target) - mathutils.Vector(location)
    cam.rotation_mode = "QUATERNION"
    cam.rotation_quaternion = look.to_track_quat("-Z", "Y")

arm = bpy.data.objects["SuitRig"]
arm.animation_data_create()

shots = [
    ("jog_forward", 6, "front"),
    ("jog_back", 6, "front"),
    ("jump", 6, "front"),
    ("jump", 11, "side"),
    ("float", 8, "front"),
    ("land", 5, "front"),
    ("visor_down", 14, "front"),
    ("visor_down", 20, "front"),
    ("visor_up", 8, "front"),
    ("visor_up", 14, "front"),
]
for action_name, frame, view in shots:
    arm.animation_data.action = bpy.data.actions[action_name]
    scene.frame_set(frame)
    bpy.context.view_layer.update()
    if view == "front":
        aim((0.15, 2.6, 0.25), (0.0, 0.05, 0.15))
    else:
        aim((2.4, 0.4, 0.25), (0.0, 0.05, 0.15))
    path = os.path.join(OUT, "%s_%02d_%s.png" % (action_name, frame, view))
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    print("wrote", path)

# helmet shade action check
bpy.ops.wm.open_mainfile(filepath=r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)\assets\art\_dump\helmet\raw\helmet_anim.blend")
shade = bpy.data.objects["VisorShade"]
print("helmet shade action", shade.animation_data.action.name if shade.animation_data and shade.animation_data.action else None)
for action_name in ("visor_down", "visor_up"):
    action = bpy.data.actions[action_name]
    shade.animation_data_create()
    shade.animation_data.action = action
    for frame in action.frame_range:
        bpy.context.scene.frame_set(int(frame))
        bpy.context.view_layer.update()
        if int(frame) in (1, int(action.frame_range[1])):
            print(action_name, int(frame), "shade rot", tuple(round(v, 4) for v in shade.rotation_euler))
