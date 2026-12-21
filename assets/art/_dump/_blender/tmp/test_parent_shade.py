import bpy
import mathutils

def shade_span(label):
    shade = bpy.data.objects["VisorShade"]
    corners = [shade.matrix_world @ mathutils.Vector(c) for c in shade.bound_box]
    print(
        label,
        "Y",
        round(min(c.y for c in corners), 3),
        round(max(c.y for c in corners), 3),
        "Z",
        round(min(c.z for c in corners), 3),
        round(max(c.z for c in corners), 3),
        "rot",
        tuple(round(v, 3) for v in shade.rotation_euler),
    )

bpy.ops.wm.open_mainfile(filepath=r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)\assets\art\_dump\suit\raw\suit.blend")
shade_span("static rest")
shade = bpy.data.objects["VisorShade"]
shade.rotation_euler = (-float(shade["slide_down"]), 0, 0)
bpy.context.view_layer.update()
shade_span("static down")

# Parent test on a fresh helmet camera.
bpy.ops.wm.open_mainfile(filepath=r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)\assets\art\_dump\helmet\raw\helmet_interior.blend")
data = bpy.data.armatures.new("HelmetRig")
arm = bpy.data.objects.new("HelmetRig", data)
bpy.context.scene.collection.objects.link(arm)
bpy.context.view_layer.objects.active = arm
arm.select_set(True)
bpy.ops.object.mode_set(mode="EDIT")
bone = data.edit_bones.new("Head")
bone.head = (0.0, -0.02, -0.08)
bone.tail = (0.0, 0.02, 0.16)
bpy.ops.object.mode_set(mode="OBJECT")
cam = bpy.data.objects["Eye"]
world = cam.matrix_world.copy()
cam.parent = arm
cam.parent_type = "BONE"
cam.parent_bone = "Head"
bpy.context.view_layer.update()
cam.matrix_world = world
bpy.context.view_layer.update()
print("parented now", tuple(round(v, 4) for v in cam.matrix_world.translation))
path = r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)\assets\art\_dump\_blender\tmp\parent_test.blend"
bpy.context.preferences.filepaths.save_version = 0
bpy.ops.wm.save_as_mainfile(filepath=path)
bpy.ops.wm.open_mainfile(filepath=path)
cam = bpy.data.objects["Eye"]
print("parented reload", tuple(round(v, 4) for v in cam.matrix_world.translation), cam.parent_type, cam.parent_bone)
print("socket -Z", tuple(round(v, 3) for v in (cam.matrix_world.to_3x3() @ mathutils.Vector((0, 0, -1)))))
