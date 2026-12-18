"""Print object names from the open blend. Does not save."""
import bpy

bpy.context.preferences.filepaths.save_version = 0
for obj in bpy.data.objects:
    parent = obj.parent.name if obj.parent else ""
    print(f"OBJ\t{obj.type}\t{obj.name}\tparent={parent}\thide_render={obj.hide_render}")
