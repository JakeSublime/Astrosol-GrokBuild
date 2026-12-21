import math
import os
import bpy
import mathutils

OUT = r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)\assets\art\_dump\_blender\tmp\anim_now"
os.makedirs(OUT, exist_ok=True)

bpy.ops.wm.open_mainfile(filepath=r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)\assets\art\_dump\suit\raw\suit_anim.blend")
arm = bpy.data.objects["SuitRig"]
arm.animation_data.action = None
for track in arm.animation_data.nla_tracks:
    track.mute = True
for pb in arm.pose.bones:
    pb.rotation_euler = (0, 0, 0)
    pb.location = (0, 0, 0)
shade = bpy.data.objects["VisorShade"]
if shade.animation_data:
    shade.animation_data.action = None
    for track in shade.animation_data.nla_tracks:
        track.mute = True
shade.rotation_euler = (0, 0, 0)
for name in ("CrackLight", "CrackHeavy"):
    bpy.data.objects[name].hide_render = True

scene = bpy.context.scene
try:
    scene.render.engine = "BLENDER_EEVEE"
except TypeError:
    scene.render.engine = "BLENDER_EEVEE_NEXT"
scene.render.resolution_x = 640
scene.render.resolution_y = 900
scene.view_settings.view_transform = "Standard"
cam = bpy.data.objects["View"]
scene.camera = cam

def aim(loc, target):
    cam.location = loc
    look = mathutils.Vector(target) - mathutils.Vector(loc)
    cam.rotation_mode = "QUATERNION"
    cam.rotation_quaternion = look.to_track_quat("-Z", "Y")

for label, loc in (("plus_y", (0.2, 2.8, 0.2)), ("minus_y", (0.2, -2.8, 0.2))):
    aim(loc, (0, 0, 0.05))
    scene.render.filepath = os.path.join(OUT, "rest_%s.png" % label)
    bpy.ops.render.render(write_still=True)
    print("wrote", label)

# Pose search for the right hand reaching the visor.
targets = []
for ux in (-1.8, -1.2, -0.6, 0.6, 1.2, 1.8):
    for uz in (-1.2, -0.4, 0.4, 1.2):
        for fx in (-1.2, -0.4, 0.4, 1.0):
            for pb in arm.pose.bones:
                pb.rotation_euler = (0, 0, 0)
            arm.pose.bones["UpperArm.R"].rotation_euler = (ux, 0, uz)
            arm.pose.bones["Forearm.R"].rotation_euler = (fx, 0, 0)
            bpy.context.view_layer.update()
            hand = arm.matrix_world @ arm.pose.bones["Hand.R"].tail
            # Visor front is around y 0.28, z 0.72
            err = (hand - mathutils.Vector((-0.05, 0.30, 0.74))).length
            targets.append((err, ux, uz, fx, tuple(round(v, 3) for v in hand)))
targets.sort()
for row in targets[:8]:
    print("reach", row)

bpy.ops.wm.open_mainfile(filepath=r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)\assets\art\_dump\helmet\raw\helmet_anim.blend")
cam = bpy.data.objects.get("CameraSocket")
print("helmet socket world", tuple(round(v, 4) for v in cam.matrix_world.translation) if cam else None)
print("helmet socket -Z", tuple(round(v, 3) for v in (cam.matrix_world.to_3x3() @ mathutils.Vector((0, 0, -1)))) if cam else None)
shade = bpy.data.objects["VisorShade"]
print("helmet shade parent", shade.parent_type, shade.parent_bone, "world", tuple(round(v, 3) for v in shade.matrix_world.translation))
