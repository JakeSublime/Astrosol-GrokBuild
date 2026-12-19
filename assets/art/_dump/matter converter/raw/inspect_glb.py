"""Import the finished GLB and print each mesh center. Does not save."""
import math
import os

import bpy
from mathutils import Vector

DUMP = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "finished"))
GLB = os.path.join(DUMP, "matter_converter.glb")

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=GLB)

body = None
for obj in bpy.data.objects:
    if obj.type != "MESH":
        parent = obj.parent.name if obj.parent else ""
        print(f"NODE\t{obj.name}\ttype={obj.type}\tparent={parent}")
        continue
    if obj.name.startswith("Body"):
        body = obj

def center_of(obj):
    total = Vector((0.0, 0.0, 0.0))
    count = len(obj.data.vertices)
    if count == 0:
        return obj.matrix_world.translation
    for vertex in obj.data.vertices:
        total += obj.matrix_world @ vertex.co
    return total / count

body_center = center_of(body) if body is not None else Vector()
print("BODY_CENTER", tuple(round(v, 4) for v in body_center))
rows = []
for obj in bpy.data.objects:
    if obj.type != "MESH":
        continue
    center = center_of(obj)
    rows.append((center.x, obj.name, center))
for _, name, center in sorted(rows):
    obj = bpy.data.objects[name]
    gap = (center - body_center).length
    rot = tuple(round(math.degrees(a), 1) for a in obj.rotation_euler)
    scale = tuple(round(v, 4) for v in obj.scale)
    print(
        f"MESH\t{name}\tcenter=({center.x:.4f},{center.y:.4f},{center.z:.4f})\t"
        f"from_body={gap:.4f}\trot={rot}\tscale={scale}"
    )
