import bpy
import mathutils

bpy.ops.wm.open_mainfile(filepath=r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)\assets\art\_dump\suit\raw\suit.blend")
shade = bpy.data.objects["VisorShade"]
print("mode", shade.rotation_mode)
print("loc", tuple(shade.location))
print("rot", tuple(shade.rotation_euler))
print("scale", tuple(shade.scale))
print("matrix")
print(shade.matrix_world)
shade.rotation_euler[0] = -0.994
bpy.context.view_layer.update()
print("after rot", tuple(shade.rotation_euler))
print(shade.matrix_world)
corners = [shade.matrix_world @ mathutils.Vector(c) for c in shade.bound_box]
print("Y", min(c.y for c in corners), max(c.y for c in corners), "Z", min(c.z for c in corners), max(c.z for c in corners))

# Try helmet blend slide, which previously worked.
bpy.ops.wm.open_mainfile(filepath=r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)\assets\art\_dump\helmet\raw\helmet_interior.blend")
shade = bpy.data.objects["VisorShade"]
print("helmet loc", tuple(shade.location), "rot", tuple(shade.rotation_euler))
corners = [shade.matrix_world @ mathutils.Vector(c) for c in shade.bound_box]
print("helmet rest Y", min(c.y for c in corners), max(c.y for c in corners), "Z", min(c.z for c in corners), max(c.z for c in corners))
shade.rotation_euler[0] = -float(shade["slide_down"])
bpy.context.view_layer.update()
corners = [shade.matrix_world @ mathutils.Vector(c) for c in shade.bound_box]
print("helmet down Y", min(c.y for c in corners), max(c.y for c in corners), "Z", min(c.z for c in corners), max(c.z for c in corners))
