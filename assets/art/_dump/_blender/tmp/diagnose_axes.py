import math
import bpy
import mathutils

bpy.ops.wm.open_mainfile(filepath=r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)\assets\art\_dump\suit\raw\suit_anim.blend")
arm = bpy.data.objects["SuitRig"]
print("camera", bpy.data.objects.get("View"))
for name in ("Thigh.L", "Shin.L", "UpperArm.R", "Forearm.R", "Head"):
    bone = arm.data.bones[name]
    print(name, "matrix")
    print(bone.matrix_local)
shade = bpy.data.objects["VisorShade"]
print("shade parent", shade.parent, shade.parent_type, shade.parent_bone)
print("shade loc", tuple(round(v, 4) for v in shade.location), "rot", tuple(round(v, 4) for v in shade.rotation_euler))
print("shade world", shade.matrix_world.translation)
cam = bpy.data.objects.get("CameraSocket")
print("socket", cam.location if cam else None, "parent", cam.parent_bone if cam else None)
if cam:
    print("socket world", tuple(round(v, 4) for v in cam.matrix_world.translation))
    print("socket -Z", tuple(round(v, 3) for v in (cam.matrix_world.to_3x3() @ mathutils.Vector((0, 0, -1)))))

# Apply a known thigh rotation and see where the foot goes.
arm.animation_data.action = None
for pb in arm.pose.bones:
    pb.rotation_mode = "XYZ"
    pb.rotation_euler = (0, 0, 0)
bpy.context.view_layer.update()
foot = arm.pose.bones["Foot.L"]
print("rest foot", tuple(round(v, 3) for v in (arm.matrix_world @ foot.head)))
for axis, label in enumerate("XYZ"):
    for pb in arm.pose.bones:
        pb.rotation_euler = (0, 0, 0)
    e = [0, 0, 0]
    e[axis] = 0.6
    arm.pose.bones["Thigh.L"].rotation_euler = e
    bpy.context.view_layer.update()
    print("thigh L", label, tuple(round(v, 3) for v in (arm.matrix_world @ foot.head)))

for pb in arm.pose.bones:
    pb.rotation_euler = (0, 0, 0)
arm.pose.bones["UpperArm.R"].rotation_euler = (0.8, 0, 0)
bpy.context.view_layer.update()
hand = arm.pose.bones["Hand.R"]
print("upper R X hand", tuple(round(v, 3) for v in (arm.matrix_world @ hand.head)))
for pb in arm.pose.bones:
    pb.rotation_euler = (0, 0, 0)
arm.pose.bones["UpperArm.R"].rotation_euler = (0, 0, -1.2)
bpy.context.view_layer.update()
print("upper R Z hand", tuple(round(v, 3) for v in (arm.matrix_world @ hand.head)))

# shade down in current parent space
shade.rotation_euler = (-float(shade.get("slide_down", 0.99)), 0, 0)
bpy.context.view_layer.update()
corners = [shade.matrix_world @ mathutils.Vector(c) for c in shade.bound_box]
print("shade down Z", round(min(c.z for c in corners), 3), round(max(c.z for c in corners), 3), "Y", round(min(c.y for c in corners), 3), round(max(c.y for c in corners), 3))
shade.rotation_euler = (0, 0, 0)
bpy.context.view_layer.update()
corners = [shade.matrix_world @ mathutils.Vector(c) for c in shade.bound_box]
print("shade up Z", round(min(c.z for c in corners), 3), round(max(c.z for c in corners), 3), "Y", round(min(c.y for c in corners), 3), round(max(c.y for c in corners), 3))
