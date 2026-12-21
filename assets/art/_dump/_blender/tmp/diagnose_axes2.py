import bpy
import mathutils

bpy.ops.wm.open_mainfile(filepath=r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)\assets\art\_dump\suit\raw\suit_anim.blend")
arm = bpy.data.objects["SuitRig"]
arm.animation_data.action = None
for track in arm.animation_data.nla_tracks:
    track.mute = True
for pb in arm.pose.bones:
    pb.rotation_mode = "XYZ"
    pb.rotation_euler = (0, 0, 0)
    pb.location = (0, 0, 0)
shade = bpy.data.objects["VisorShade"]
if shade.animation_data:
    shade.animation_data.action = None
    for track in shade.animation_data.nla_tracks:
        track.mute = True
shade.rotation_euler = (0, 0, 0)
bpy.context.view_layer.update()
print("shade world", tuple(round(v, 3) for v in shade.matrix_world.translation))
corners = [shade.matrix_world @ mathutils.Vector(c) for c in shade.bound_box]
print("shade rest Y", round(min(c.y for c in corners), 3), round(max(c.y for c in corners), 3), "Z", round(min(c.z for c in corners), 3), round(max(c.z for c in corners), 3))
ring = bpy.data.objects["HelmetRing"]
print("ring world", tuple(round(v, 3) for v in ring.matrix_world.translation))
cam = bpy.data.objects["CameraSocket"]
print("socket world", tuple(round(v, 3) for v in cam.matrix_world.translation))
print("socket -Z", tuple(round(v, 3) for v in (cam.matrix_world.to_3x3() @ mathutils.Vector((0, 0, -1)))))

foot = arm.pose.bones["Foot.L"]
for axis, label in enumerate("XYZ"):
    for pb in arm.pose.bones:
        pb.rotation_euler = (0, 0, 0)
    e = [0, 0, 0]
    e[axis] = -0.8
    arm.pose.bones["Shin.L"].rotation_euler = e
    bpy.context.view_layer.update()
    print("shin L", label, "-0.8 foot", tuple(round(v, 3) for v in (arm.matrix_world @ foot.head)))

for pb in arm.pose.bones:
    pb.rotation_euler = (0, 0, 0)
arm.pose.bones["UpperArm.R"].rotation_euler = (-1.4, 0, 0)
arm.pose.bones["Forearm.R"].rotation_euler = (-0.8, 0, 0)
bpy.context.view_layer.update()
hand = arm.pose.bones["Hand.R"]
print("raise arm hand", tuple(round(v, 3) for v in (arm.matrix_world @ hand.head)))

view = bpy.data.objects.get("View")
print("view loc", tuple(round(v, 3) for v in view.location) if view else None)
