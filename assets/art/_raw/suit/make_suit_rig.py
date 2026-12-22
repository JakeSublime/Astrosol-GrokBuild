"""Rig the finished suit with the helmet on it.

Every mesh island is locked to one bone, so a moving limb cannot leave a
plate, ring, finger, or helmet piece behind. The head bone carries the
helmet. CameraSocket is the eye point inside the helmet.
"""
import math
import os
import sys
import shutil

import bpy
import mathutils

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from quantize_maps import quantize_glb_png16

PROJECT = r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)"
KEPT_SUIT = os.path.join(PROJECT, "assets", "art", "_raw", "suit")
WORK = os.path.join(PROJECT, "temp", "_asset-dump", "suit")
RAW = os.path.join(WORK, "raw")
FIN = os.path.join(PROJECT, "assets", "art", "equipment", "suit")
SRC = os.path.join(RAW, "suit.blend")
BLEND = os.path.join(RAW, "suit_rig.blend")
GLB = os.path.join(FIN, "suit_with_helmet_rig.glb")

EYE = mathutils.Vector((0.0, 0.12, 0.65))
HELMET_MESHES = {
    "HelmetRing",
    "HelmetFloor",
    "VisorGlass",
    "VisorShade",
    "CrackLight",
    "CrackHeavy",
}
SUIT_MESHES = {"SuitHard", "SuitSoft", "SuitMetal", "SuitRubber"}
BONES = [
    "Root",
    "Hips",
    "Spine",
    "Chest",
    "Neck",
    "Head",
    "Visor",
    "Shoulder.L",
    "UpperArm.L",
    "Forearm.L",
    "Hand.L",
    "Shoulder.R",
    "UpperArm.R",
    "Forearm.R",
    "Hand.R",
    "Thigh.L",
    "Shin.L",
    "Foot.L",
    "Thigh.R",
    "Shin.R",
    "Foot.R",
]


def say(msg):
    print(msg, flush=True)


def islands(mesh):
    count = len(mesh.vertices)
    parent = list(range(count))

    def find(index):
        while parent[index] != index:
            parent[index] = parent[parent[index]]
            index = parent[index]
        return index

    def union(a, b):
        ra, rb = find(a), find(b)
        if ra != rb:
            parent[rb] = ra

    for edge in mesh.edges:
        union(edge.vertices[0], edge.vertices[1])
    groups = {}
    for index in range(count):
        groups.setdefault(find(index), []).append(index)
    return list(groups.values())


def side_name(cx):
    return "L" if cx < 0.0 else "R"


def classify(mesh_name, cx, cy, cz, x0, x1, y0, y1, z0, z1):
    if mesh_name == "VisorShade":
        return "Visor"
    if mesh_name in HELMET_MESHES:
        return "Head"

    ax = abs(cx)
    width = x1 - x0
    # Arms, gloves, fingers, and shoulder shells sit outside the torso.
    if ax > 0.24:
        side = side_name(cx)
        if cz < -0.08:
            return "Hand." + side
        if cz < 0.20:
            return "Forearm." + side
        if cz < 0.36:
            return "UpperArm." + side
        return "Shoulder." + side

    # Legs stay near x = +/-0.125 and below the hips.
    if ax > 0.06 and cz < 0.12 and width < 0.28:
        side = side_name(cx)
        if cz < -0.68:
            return "Foot." + side
        if cz < -0.32:
            return "Shin." + side
        return "Thigh." + side

    if mesh_name == "SuitMetal" and cz > 0.48:
        return "Neck"
    if cz >= 0.50 and (z1 - z0) > 0.10 and ax < 0.14 and abs(cy) < 0.12:
        return "Neck"
    if cz < 0.18:
        return "Hips"
    if cz < 0.30:
        return "Spine"
    return "Chest"


def apply_world(obj):
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)


def add_bone(arm, name, head, tail, parent, connect=False):
    bone = arm.edit_bones.new(name)
    bone.head = head
    bone.tail = tail
    bone.roll = 0.0
    if parent is not None:
        bone.parent = parent
        bone.use_connect = connect
    return bone


def build_armature():
    data = bpy.data.armatures.new("SuitRig")
    arm = bpy.data.objects.new("SuitRig", data)
    bpy.context.scene.collection.objects.link(arm)
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="EDIT")

    root = add_bone(data, "Root", (0.0, 0.01, -0.02), (0.0, 0.01, 0.08), None)
    hips = add_bone(data, "Hips", (0.0, 0.01, 0.02), (0.0, 0.012, 0.16), root)
    spine = add_bone(data, "Spine", (0.0, 0.012, 0.16), (0.0, 0.016, 0.30), hips, True)
    chest = add_bone(data, "Chest", (0.0, 0.016, 0.30), (0.0, 0.02, 0.46), spine, True)
    neck = add_bone(data, "Neck", (0.0, 0.02, 0.46), (0.0, 0.02, 0.56), chest, True)
    head = add_bone(data, "Head", (0.0, 0.02, 0.56), (0.0, 0.12, 0.78), neck, True)
    add_bone(data, "Visor", (0.0, 0.036, 0.65), (0.08, 0.036, 0.65), head)

    for side, sign in (("L", -1.0), ("R", 1.0)):
        shoulder = (sign * 0.27, 0.02, 0.40)
        elbow = (sign * 0.35, 0.045, 0.13)
        wrist = (sign * 0.33, 0.07, -0.13)
        hand_tail = (sign * 0.33, 0.085, -0.24)
        hip = (sign * 0.115, 0.01, 0.01)
        knee = (sign * 0.125, 0.025, -0.36)
        ankle = (sign * 0.125, 0.035, -0.71)
        toe = (sign * 0.125, 0.16, -0.82)
        sh = add_bone(
            data,
            "Shoulder." + side,
            (sign * 0.08, 0.02, 0.42),
            shoulder,
            chest,
        )
        upper = add_bone(data, "UpperArm." + side, shoulder, elbow, sh, True)
        fore = add_bone(data, "Forearm." + side, elbow, wrist, upper, True)
        add_bone(data, "Hand." + side, wrist, hand_tail, fore, True)
        thigh = add_bone(data, "Thigh." + side, hip, knee, hips)
        shin = add_bone(data, "Shin." + side, knee, ankle, thigh, True)
        add_bone(data, "Foot." + side, ankle, toe, shin, True)

    bpy.ops.object.mode_set(mode="OBJECT")
    for bone in data.bones:
        bone.use_deform = True
    say("armature bones %d" % len(data.bones))
    return arm


def bind_mesh(obj, arm):
    obj.vertex_groups.clear()
    for name in BONES:
        obj.vertex_groups.new(name=name)

    parts = islands(obj.data)
    assigned = {}
    for part in parts:
        xs, ys, zs = [], [], []
        for index in part:
            co = obj.data.vertices[index].co
            xs.append(co.x)
            ys.append(co.y)
            zs.append(co.z)
        cx = sum(xs) / len(xs)
        cy = sum(ys) / len(ys)
        cz = sum(zs) / len(zs)
        bone = classify(
            obj.name, cx, cy, cz, min(xs), max(xs), min(ys), max(ys), min(zs), max(zs)
        )
        if bone not in BONES:
            raise RuntimeError("suit rig unknown bone %s on %s" % (bone, obj.name))
        group = obj.vertex_groups[bone]
        group.add(part, 1.0, "REPLACE")
        assigned[bone] = assigned.get(bone, 0) + 1
        say(
            "bind %s island %d -> %s c=(%.3f,%.3f,%.3f)"
            % (obj.name, len(part), bone, cx, cy, cz)
        )

    # Every vertex must belong to exactly one bone at full weight.
    missing = 0
    for vert in obj.data.vertices:
        total = 0.0
        hits = 0
        for group in obj.vertex_groups:
            try:
                weight = group.weight(vert.index)
            except RuntimeError:
                continue
            if weight > 0.0:
                total += weight
                hits += 1
        if hits != 1 or abs(total - 1.0) > 0.0001:
            missing += 1
    if missing:
        raise RuntimeError("suit rig unbound verts %s %d" % (obj.name, missing))

    obj.parent = arm
    obj.parent_type = "OBJECT"
    mod = obj.modifiers.new("Armature", "ARMATURE")
    mod.object = arm
    mod.use_vertex_groups = True
    say("bound %s islands %d %s" % (obj.name, len(parts), assigned))


def add_camera_socket(arm):
    empty = bpy.data.objects.new("CameraSocket", None)
    empty.empty_display_type = "PLAIN_AXES"
    empty.empty_display_size = 0.06
    bpy.context.scene.collection.objects.link(empty)
    empty.parent = arm
    empty.parent_type = "BONE"
    empty.parent_bone = "Head"
    bpy.context.view_layer.update()
    # Eye point. Blender forward is +Y. Godot forward is -Z after export.
    empty.matrix_world = mathutils.Matrix.Translation(EYE)
    empty["attach"] = "player_camera"
    empty["forward_blender"] = "+Y"
    empty["forward_godot"] = "-Z"
    world = empty.matrix_world.translation
    say("CameraSocket world %.4f %.4f %.4f" % (world.x, world.y, world.z))
    return empty


def save_blend(path):
    if os.path.exists(path):
        old = path + ".old"
        if os.path.exists(old):
            os.remove(old)
        os.replace(path, old)
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=path)
    say("saved %s" % path)


def export_glb(path, objects):
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        obj.hide_set(False)
        obj.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    bpy.ops.export_scene.gltf(
        filepath=path,
        export_format="GLB",
        use_selection=True,
        export_apply=False,
        export_yup=True,
        export_animations=False,
        export_skins=True,
        export_morph=False,
        export_extras=True,
        export_materials="EXPORT",
        export_texcoords=True,
        export_normals=True,
        export_cameras=False,
        export_lights=False,
    )
    say("exported %s" % path)
    quantize_glb_png16(path)


def main():
    if not os.path.isfile(SRC):
        raise RuntimeError("suit rig missing source %s" % SRC)
    bpy.ops.wm.open_mainfile(filepath=SRC)

    meshes = []
    for obj in list(bpy.data.objects):
        if obj.type == "MESH" and (obj.name in SUIT_MESHES or obj.name in HELMET_MESHES):
            obj.hide_set(False)
            obj.hide_viewport = False
            apply_world(obj)
            meshes.append(obj)
        elif obj.type in {"LIGHT", "CAMERA"}:
            bpy.data.objects.remove(obj, do_unlink=True)

    missing = (SUIT_MESHES | HELMET_MESHES) - {obj.name for obj in meshes}
    if missing:
        raise RuntimeError("suit rig missing meshes %s" % ",".join(sorted(missing)))

    arm = build_armature()
    for obj in meshes:
        bind_mesh(obj, arm)

    for crack_name in ("CrackLight", "CrackHeavy"):
        crack = bpy.data.objects[crack_name]
        crack.hide_render = True
        crack.hide_set(True)

    socket = add_camera_socket(arm)
    save_blend(BLEND)

    export_objects = [arm, socket] + meshes
    export_glb(GLB, export_objects)
    say("suit rig done")


if __name__ == "__main__":
    main()
