"""Print bolt positions in the open file. Does not save."""
import bpy
from mathutils import Vector

bpy.context.preferences.filepaths.save_version = 0
print("FILE", bpy.data.filepath)
for obj in bpy.data.objects:
    if "Bolt" not in obj.name and obj.name not in {"Body", "SidePlate", "MatterConverter"}:
        continue
    world = obj.matrix_world.translation
    parent = obj.parent.name if obj.parent else ""
    print(
        f"POS\t{obj.name}\ttype={obj.type}\tparent={parent}\t"
        f"world=({world.x:.4f},{world.y:.4f},{world.z:.4f})\t"
        f"local=({obj.location.x:.4f},{obj.location.y:.4f},{obj.location.z:.4f})"
    )
