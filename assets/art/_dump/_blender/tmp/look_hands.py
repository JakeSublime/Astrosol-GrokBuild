"""Close rest-pose shots of the right hand, plus finger direction."""
import os

import bpy
import mathutils

BLEND = r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)\assets\art\_dump\suit\raw\suit_rig.blend"
OUT = r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)\assets\art\_dump\_blender\tmp\hand_check"
os.makedirs(OUT, exist_ok=True)
bpy.ops.wm.open_mainfile(filepath=BLEND)
arm = bpy.data.objects["SuitRig"]

for side in ("L", "R"):
    group_name = "Hand." + side
    pts = []
    for obj in bpy.data.objects:
        if obj.type != "MESH" or group_name not in obj.vertex_groups:
            continue
        group = obj.vertex_groups[group_name]
        for vert in obj.data.vertices:
            try:
                weight = group.weight(vert.index)
            except RuntimeError:
                continue
            if weight > 0.5:
                pts.append(obj.matrix_world @ vert.co)
    center = sum(pts, mathutils.Vector()) / len(pts)
    low = min(pts, key=lambda p: p.z)
    print(
        "Hand.%s n=%d center %s lowest %s"
        % (
            side,
            len(pts),
            tuple(round(c, 3) for c in center),
            tuple(round(c, 3) for c in low),
        ),
        flush=True,
    )

scene = bpy.context.scene
try:
    scene.render.engine = "BLENDER_EEVEE"
except TypeError:
    scene.render.engine = "BLENDER_EEVEE_NEXT"
scene.render.resolution_x = 800
scene.render.resolution_y = 1000
scene.render.film_transparent = False
scene.view_settings.view_transform = "Standard"
cam_data = bpy.data.cameras.new("CheckCam")
cam = bpy.data.objects.new("CheckCam", cam_data)
scene.collection.objects.link(cam)
scene.camera = cam
cam_data.lens = 85
key = bpy.data.lights.new("Key", "AREA")
key.energy = 70
key.size = 0.8
key_obj = bpy.data.objects.new("Key", key)
key_obj.location = (0.8, 0.8, 0.2)
scene.collection.objects.link(key_obj)
for name in ("CrackLight", "CrackHeavy"):
    obj = bpy.data.objects.get(name)
    if obj:
        obj.hide_render = True


def aim(location, target):
    cam.location = location
    look = mathutils.Vector(target) - mathutils.Vector(location)
    cam.rotation_mode = "QUATERNION"
    cam.rotation_quaternion = look.to_track_quat("-Z", "Y")


target = (0.33, 0.08, -0.22)
aim((0.33, 0.85, -0.18), target)
scene.render.filepath = os.path.join(OUT, "right_front.png")
bpy.ops.render.render(write_still=True)
aim((1.05, 0.08, -0.18), target)
scene.render.filepath = os.path.join(OUT, "right_out.png")
bpy.ops.render.render(write_still=True)
aim((0.33, 0.08, 0.45), target)
scene.render.filepath = os.path.join(OUT, "right_top.png")
bpy.ops.render.render(write_still=True)
print("right hand rendered", flush=True)
