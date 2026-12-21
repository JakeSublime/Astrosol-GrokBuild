import bpy
import mathutils

bpy.ops.wm.open_mainfile(filepath=r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)\assets\art\_dump\suit\raw\suit_anim.blend")
arm = bpy.data.objects["SuitRig"]
print("constraints:")
for pb in arm.pose.bones:
    if pb.constraints:
        for c in pb.constraints:
            print(" ", pb.name, c.type, c.name, "mute", c.mute, "influence", c.influence)

for action_name, frames in (("visor_down", (1, 8, 14, 20, 29)), ("visor_up", (1, 8, 14, 20, 26)), ("jog_forward", (1, 6, 11))):
    action = bpy.data.actions[action_name]
    arm.animation_data_create()
    arm.animation_data.action = action
    print("====", action_name, "slots", list(getattr(action, "slots", [])))
    for frame in frames:
        bpy.context.scene.frame_set(frame)
        bpy.context.view_layer.update()
        hand = arm.pose.bones["Hand.R"]
        world = arm.matrix_world @ hand.matrix @ mathutils.Vector((0.0, hand.length, 0.0))
        head = arm.matrix_world @ arm.pose.bones["Head"].matrix @ mathutils.Vector((0.0, 0.0, 0.0))
        shade = bpy.data.objects["VisorShade"]
        print(
            " frame",
            frame,
            "handR",
            tuple(round(v, 3) for v in world),
            "head",
            tuple(round(v, 3) for v in head),
            "shade_rot",
            tuple(round(v, 3) for v in shade.rotation_euler),
            "upperR",
            tuple(round(v, 3) for v in arm.pose.bones["UpperArm.R"].rotation_euler),
            "foreR",
            tuple(round(v, 3) for v in arm.pose.bones["Forearm.R"].rotation_euler),
        )

print("action fcurves visor_down:")
action = bpy.data.actions["visor_down"]
# Blender 5 layered actions
if hasattr(action, "layers"):
    print(" layers", len(action.layers))
    for layer in action.layers:
        for strip in layer.strips:
            print("  strip", strip.type)
            if hasattr(strip, "channelbags"):
                for bag in strip.channelbags:
                    print("   bag curves", len(bag.fcurves))
                    for fc in bag.fcurves[:12]:
                        print("    ", fc.data_path, fc.array_index, "keys", len(fc.keyframe_points))
if hasattr(action, "fcurves"):
    print(" legacy fcurves", len(action.fcurves))
    for fc in action.fcurves[:20]:
        print("  ", fc.data_path, fc.array_index, "keys", len(fc.keyframe_points))
