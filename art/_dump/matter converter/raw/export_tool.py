"""Export the edited matter converter without the beam. Does not save the blend."""
import math
import os

import bpy
from mathutils import Matrix, Vector

RAW = os.path.abspath(os.path.dirname(__file__))
FINISHED = os.path.join(os.path.dirname(RAW), "finished")
GLB_PATH = os.path.join(FINISHED, "matter_converter.glb")
PNG_PATH = os.path.join(FINISHED, "matter_converter_preview.png")

EFFECT_NAMES = {"Beam", "BeamCore", "BeamTaper", "BeamCoreTaper", "MuzzleGlow"}


def is_effect(obj) -> bool:
    return obj.name in EFFECT_NAMES or obj.name.startswith("Mine") or obj.name.startswith("Place")


def look_at(obj, target):
    direction = Vector(target) - obj.location
    obj.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()


def world_bounds(objects):
    low = Vector((1.0e9, 1.0e9, 1.0e9))
    high = Vector((-1.0e9, -1.0e9, -1.0e9))
    for obj in objects:
        for corner in obj.bound_box:
            point = obj.matrix_world @ Vector(corner)
            low.x = min(low.x, point.x)
            low.y = min(low.y, point.y)
            low.z = min(low.z, point.z)
            high.x = max(high.x, point.x)
            high.y = max(high.y, point.y)
            high.z = max(high.z, point.z)
    return low, high


def main() -> None:
    bpy.context.preferences.filepaths.save_version = 0
    os.makedirs(FINISHED, exist_ok=True)
    root = bpy.data.objects["MatterConverter"]
    tool_parts = [obj for obj in root.children_recursive if not is_effect(obj)]
    for obj in bpy.data.objects:
        if is_effect(obj):
            obj.hide_render = True
            obj.hide_set(True)

    # Export in tool space: +X out of the nozzle, +Z up. The scene rotation stays in the blend.
    root.matrix_world = Matrix.Identity(4)
    for obj in list(root.children_recursive):
        if is_effect(obj):
            world = obj.matrix_world.copy()
            obj.parent = None
            obj.matrix_world = world

    # Bolt4 is the forward bolt on the +Y side. It sits past the side plate.
    parts = [
        obj
        for obj in list(root.children_recursive)
        if obj.type in {"MESH", "CURVE"} and obj.name != "Bolt4"
    ]
    bpy.ops.object.select_all(action="DESELECT")
    for obj in parts:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = parts[0]
    bpy.ops.object.parent_clear(type="CLEAR_KEEP_TRANSFORM")
    bpy.ops.object.convert(target="MESH")
    meshes = [obj for obj in bpy.context.selected_objects if obj.type == "MESH"]
    for obj in meshes:
        bpy.context.view_layer.objects.active = obj
        for modifier in list(obj.modifiers):
            bpy.ops.object.modifier_apply(modifier=modifier.name)
    bpy.ops.object.select_all(action="DESELECT")
    for obj in meshes:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = meshes[0]
    bpy.ops.object.join()
    tool = bpy.context.active_object
    tool.name = "MatterConverter"
    bpy.context.scene.cursor.location = (0.0, 0.0, 0.0)
    bpy.ops.object.origin_set(type="ORIGIN_CURSOR")
    bpy.ops.object.select_all(action="DESELECT")
    tool.select_set(True)
    bpy.context.view_layer.objects.active = tool
    bpy.ops.export_scene.gltf(
        filepath=GLB_PATH,
        export_format="GLB",
        use_selection=True,
        export_apply=True,
        export_yup=True,
        export_animations=False,
        export_lights=False,
        export_cameras=False,
        export_skins=False,
    )
    print("TOOL_GLB", GLB_PATH, os.path.getsize(GLB_PATH))
    print("TOOL_JOINED", tool.name, "verts", len(tool.data.vertices), "slots", len(tool.material_slots))


if __name__ == "__main__":
    main()
