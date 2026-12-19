"""64x64 inventory picture of the tool. Transparent background. Does not save the blend."""
import os

import bpy
from mathutils import Vector

RAW = os.path.abspath(os.path.dirname(__file__))
FINISHED = os.path.join(os.path.dirname(RAW), "finished")
ITEM_PATH = os.path.join(FINISHED, "matter_converter_item.png")
LARGE_PATH = os.path.join(RAW, "_item_large.png")
LARGE = 256

SKIP = {"Beam", "BeamCore", "BeamTaper", "BeamCoreTaper", "MuzzleGlow", "Bolt4"}


def hidden(obj) -> bool:
    return (
        obj.name in SKIP
        or obj.name.startswith("Mine")
        or obj.name.startswith("Place")
        or obj.name.startswith("Regolith")
    )


def look_at(obj, target):
    direction = Vector(target) - obj.location
    obj.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()


def bounds(objects):
    low = Vector((1.0e9, 1.0e9, 1.0e9))
    high = Vector((-1.0e9, -1.0e9, -1.0e9))
    for obj in objects:
        for corner in obj.bound_box:
            point = obj.matrix_world @ Vector(corner)
            for axis in range(3):
                low[axis] = min(low[axis], point[axis])
                high[axis] = max(high[axis], point[axis])
    return low, high


def main() -> None:
    bpy.context.preferences.filepaths.save_version = 0
    parts = []
    for obj in bpy.data.objects:
        if hidden(obj):
            obj.hide_render = True
        elif obj.type in {"MESH", "CURVE"} and obj.name != "MatterConverter":
            parts.append(obj)
    low, high = bounds(parts)
    center = (low + high) * 0.5
    span = max((high - low).x, (high - low).y, (high - low).z)
    print("ITEM_PARTS", ", ".join(sorted(obj.name for obj in parts)))
    print("ITEM_BOUNDS", tuple(round(v, 3) for v in low), tuple(round(v, 3) for v in high), "span", round(span, 3))

    camera = bpy.data.objects["HeroCam"]
    camera.data.type = "ORTHO"
    camera.data.ortho_scale = span * 0.70
    camera.location = center + Vector((span * 0.85, -span * 1.15, span * 0.72))
    look_at(camera, center)
    bpy.context.scene.camera = camera

    fill_data = bpy.data.lights.new("IconFill", "SUN")
    fill_data.energy = 1.4
    fill_data.angle = 0.2
    fill_data.color = (0.82, 0.88, 1.0)
    fill = bpy.data.objects.new("IconFill", fill_data)
    bpy.context.scene.collection.objects.link(fill)
    fill.location = camera.location
    look_at(fill, center)

    scene = bpy.context.scene
    scene.render.film_transparent = True
    scene.render.resolution_x = LARGE
    scene.render.resolution_y = LARGE
    scene.render.filepath = LARGE_PATH
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.cycles.samples = 48
    bpy.ops.render.render(write_still=True)

    image = bpy.data.images.load(LARGE_PATH)
    image.scale(64, 64)
    image.filepath_raw = ITEM_PATH
    image.file_format = "PNG"
    image.save()
    os.remove(LARGE_PATH)
    print("ITEM_PNG", ITEM_PATH, os.path.getsize(ITEM_PATH))


if __name__ == "__main__":
    main()
