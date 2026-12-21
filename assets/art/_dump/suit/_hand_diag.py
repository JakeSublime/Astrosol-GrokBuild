import bpy
bpy.ops.wm.open_mainfile(filepath=r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)\assets\art\_dump\suit\raw\suit_rig.blend")
scene = bpy.context.scene
print("ENGINE", scene.render.engine)
print("CAM", scene.camera.name if scene.camera else None)
print("WORLD", scene.world.name if scene.world else None)
for obj in bpy.data.objects:
    if obj.type not in {"MESH", "ARMATURE", "EMPTY", "CAMERA", "LIGHT"}:
        continue
    print("OBJ", obj.name, obj.type, "hide_r", obj.hide_render, "hide", obj.hide_get(), "loc", tuple(round(v, 3) for v in obj.matrix_world.translation), "dim", tuple(round(v, 3) for v in obj.dimensions), "users", obj.users_scene)
print("SCENE_OBJS", len(scene.objects))
print("LIGHTS", [o.name for o in bpy.data.objects if o.type == "LIGHT"])
