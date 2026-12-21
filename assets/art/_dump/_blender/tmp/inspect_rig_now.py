import bpy

def dump_blend(path, label):
    bpy.ops.wm.open_mainfile(filepath=path)
    print("====", label)
    for obj in bpy.data.objects:
        parent = obj.parent.name if obj.parent else "-"
        print(
            obj.name,
            obj.type,
            "parent",
            parent,
            "loc",
            tuple(round(v, 4) for v in obj.location),
            "rot",
            tuple(round(v, 4) for v in obj.rotation_euler),
            "dim",
            tuple(round(v, 4) for v in obj.dimensions),
        )
        if obj.type == "MESH":
            xs = [v.co.x for v in obj.data.vertices]
            ys = [v.co.y for v in obj.data.vertices]
            zs = [v.co.z for v in obj.data.vertices]
            if xs:
                print(
                    "  local",
                    round(min(xs), 3),
                    round(max(xs), 3),
                    round(min(ys), 3),
                    round(max(ys), 3),
                    round(min(zs), 3),
                    round(max(zs), 3),
                    "verts",
                    len(obj.data.vertices),
                )
            if obj.vertex_groups:
                print("  groups", [g.name for g in obj.vertex_groups])
        if obj.type == "ARMATURE":
            for bone in obj.data.bones:
                print(
                    "  bone",
                    bone.name,
                    "head",
                    tuple(round(v, 3) for v in bone.head_local),
                    "tail",
                    tuple(round(v, 3) for v in bone.tail_local),
                    "parent",
                    bone.parent.name if bone.parent else "-",
                )
        if obj.keys():
            print("  props", {k: obj[k] for k in obj.keys() if not str(k).startswith("_")})
    print("actions", [(a.name, tuple(a.frame_range)) for a in bpy.data.actions])
    if bpy.data.objects.get("SuitRig"):
        arm = bpy.data.objects["SuitRig"]
        if arm.animation_data:
            print("nla", [t.name for t in arm.animation_data.nla_tracks])

dump_blend(r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)\assets\art\_dump\suit\raw\suit.blend", "suit")
dump_blend(r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)\assets\art\_dump\helmet\raw\helmet_interior.blend", "helmet")
dump_blend(r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)\assets\art\_dump\suit\raw\suit_anim.blend", "suit_anim")
dump_blend(r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)\assets\art\_dump\helmet\raw\helmet_anim.blend", "helmet_anim")
