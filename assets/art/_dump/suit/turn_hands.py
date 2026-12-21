"""Turn both gloves 75 degrees around the wrist on the finished suit.

The palm is built facing backward. After this, it faces the thigh and the
thumb points forward. The forearm stays put. Existing pose clips stay,
because only the rest mesh moves.
"""
import math
import os
import shutil

import bpy
import mathutils

DUMP = r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)\assets\art\_dump\suit"
RAW = os.path.join(DUMP, "raw")
FIN = os.path.join(DUMP, "finished")
CHECK = os.path.join(RAW, "anim_check")
RIG = os.path.join(RAW, "suit_rig.blend")
SUIT = os.path.join(RAW, "suit.blend")
GLB = os.path.join(FIN, "suit_with_helmet_rig.glb")

TURN = math.radians(75.0)
WRISTS = {
    "L": mathutils.Vector((-0.33, 0.07, -0.13)),
    "R": mathutils.Vector((0.33, 0.07, -0.13)),
}
ELBOWS = {
    "L": mathutils.Vector((-0.35, 0.045, 0.13)),
    "R": mathutils.Vector((0.35, 0.045, 0.13)),
}
HELMET = {"HelmetRing", "HelmetFloor", "VisorGlass", "VisorShade", "CrackLight", "CrackHeavy"}
SUIT_MESHES = {"SuitHard", "SuitSoft", "SuitMetal", "SuitRubber"}


def say(msg):
    print(msg, flush=True)


def turn_angle(pivot, axis):
    # Back of the hand is +Y and should finish on the outside of the body.
    outward = 1.0 if pivot.x > 0.0 else -1.0
    angle = -TURN if pivot.x > 0.0 else TURN
    back = mathutils.Vector((0.0, 1.0, 0.0))
    spun = mathutils.Matrix.Rotation(angle, 4, axis) @ back
    if spun.x * outward < 0.0:
        angle = -angle
        spun = mathutils.Matrix.Rotation(angle, 4, axis) @ back
    say(
        "wrist x=%.3f angle=%.1f back lands at (%.3f, %.3f, %.3f)"
        % (pivot.x, math.degrees(angle), spun.x, spun.y, spun.z)
    )
    return angle


def rotate_indices(obj, indices, pivot, axis, angle):
    if not indices:
        return 0
    world = obj.matrix_world.copy()
    inverse = world.inverted()
    rot = mathutils.Matrix.Rotation(angle, 4, axis)
    for index in indices:
        vert = obj.data.vertices[index]
        co = world @ vert.co
        vert.co = inverse @ (pivot + rot @ (co - pivot))
    obj.data.update()
    return len(indices)


def hand_groups(obj):
    found = {}
    for side in ("L", "R"):
        group = obj.vertex_groups.get("Hand." + side)
        if group is None:
            continue
        indices = []
        for vert in obj.data.vertices:
            try:
                weight = group.weight(vert.index)
            except RuntimeError:
                continue
            if weight > 0.5:
                indices.append(vert.index)
        if indices:
            found[side] = indices
    return found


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


def classify_hand(world, mesh, part):
    xs, ys, zs = [], [], []
    for index in part:
        co = world @ mesh.vertices[index].co
        xs.append(co.x)
        ys.append(co.y)
        zs.append(co.z)
    cx = sum(xs) / len(xs)
    cz = sum(zs) / len(zs)
    if abs(cx) > 0.24 and cz < -0.08:
        return "L" if cx < 0.0 else "R"
    return None


def bounds(obj, indices):
    world = obj.matrix_world
    xs, ys, zs = [], [], []
    for index in indices:
        co = world @ obj.data.vertices[index].co
        xs.append(co.x)
        ys.append(co.y)
        zs.append(co.z)
    return (
        min(xs), max(xs),
        min(ys), max(ys),
        min(zs), max(zs),
    )


def turn_object(obj, grouped):
    moved = {"L": 0, "R": 0}
    if grouped:
        parts = hand_groups(obj)
    else:
        parts = {"L": [], "R": []}
        for part in islands(obj.data):
            side = classify_hand(obj.matrix_world, obj.data, part)
            if side is not None:
                parts[side].extend(part)
    for side in ("L", "R"):
        indices = parts.get(side) or []
        if not indices:
            continue
        before = bounds(obj, indices)
        pivot = WRISTS[side]
        axis = (pivot - ELBOWS[side]).normalized()
        angle = turn_angle(pivot, axis)
        count = rotate_indices(obj, indices, pivot, axis, angle)
        after = bounds(obj, indices)
        moved[side] += count
        say(
            "%s Hand.%s %d  X %.3f..%.3f -> %.3f..%.3f  Y %.3f..%.3f -> %.3f..%.3f"
            % (
                obj.name, side, count,
                before[0], before[1], after[0], after[1],
                before[2], before[3], after[2], after[3],
            )
        )
    return moved


def save_blend(path):
    if os.path.exists(path):
        old = path + ".old"
        if os.path.exists(old):
            os.remove(old)
        os.replace(path, old)
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=path)
    say("saved %s" % path)


def export_glb(path, arm):
    bpy.ops.object.select_all(action="DESELECT")
    arm.select_set(True)
    bpy.data.objects["CameraSocket"].select_set(True)
    for obj in bpy.data.objects:
        if obj.type == "MESH":
            obj.hide_set(False)
            obj.select_set(True)
    bpy.context.view_layer.objects.active = arm
    bpy.ops.export_scene.gltf(
        filepath=path,
        export_format="GLB",
        use_selection=True,
        export_apply=False,
        export_yup=True,
        export_animations=True,
        export_animation_mode="ACTIONS",
        export_skins=True,
        export_morph=False,
        export_extras=True,
        export_materials="EXPORT",
        export_texcoords=True,
        export_normals=True,
        export_cameras=False,
        export_lights=False,
        export_frame_range=False,
    )
    say("exported %s" % path)


def rest_pose(arm):
    if arm.animation_data is not None:
        arm.animation_data.action = None
    for bone in arm.pose.bones:
        bone.rotation_mode = "XYZ"
        bone.rotation_euler = (0.0, 0.0, 0.0)
        bone.location = (0.0, 0.0, 0.0)


def render_to(scene, path, loc, look, size):
    cam = bpy.data.objects.get("HandTurnCam")
    if cam is None:
        cam_data = bpy.data.cameras.new("HandTurnCam")
        cam = bpy.data.objects.new("HandTurnCam", cam_data)
        scene.collection.objects.link(cam)
        cam.data.lens = 50
    scene.camera = cam
    cam.location = loc
    direction = mathutils.Vector(look) - mathutils.Vector(loc)
    cam.rotation_quaternion = direction.to_track_quat("-Z", "Y")
    scene.render.resolution_x = size[0]
    scene.render.resolution_y = size[1]
    scene.render.resolution_percentage = 100
    scene.render.filepath = path
    scene.render.image_settings.file_format = "PNG"
    scene.render.film_transparent = False
    bpy.ops.render.render(write_still=True)
    say("rendered %s" % path)


def prepare_scene():
    scene = bpy.context.scene
    try:
        scene.render.engine = "BLENDER_EEVEE"
    except TypeError:
        scene.render.engine = "BLENDER_EEVEE_NEXT"
    scene.view_settings.view_transform = "Standard"
    if scene.world is None:
        world = bpy.data.worlds.new("HandTurn")
        scene.world = world
    scene.world.use_nodes = True
    bg = scene.world.node_tree.nodes.get("Background")
    if bg is not None:
        bg.inputs[0].default_value = (0.62, 0.63, 0.64, 1.0)
        bg.inputs[1].default_value = 1.0
    for name in ("CrackLight", "CrackHeavy"):
        obj = bpy.data.objects.get(name)
        if obj is not None:
            obj.hide_render = True
    return scene


def already_turned():
    for obj in bpy.data.objects:
        if obj.type == "MESH" and obj.get("wrist_turn_deg") == 75:
            return True
    return False


def mark_turned():
    for obj in bpy.data.objects:
        if obj.type == "MESH" and obj.name in SUIT_MESHES:
            obj["wrist_turn_deg"] = 75


def turn_rig():
    bpy.ops.wm.open_mainfile(filepath=RIG)
    if already_turned():
        raise RuntimeError("gloves are already turned 75 degrees; refusing a second turn")
    totals = {"L": 0, "R": 0}
    for obj in bpy.data.objects:
        if obj.type != "MESH" or obj.name not in SUIT_MESHES:
            continue
        moved = turn_object(obj, True)
        totals["L"] += moved["L"]
        totals["R"] += moved["R"]
    if totals["L"] < 50 or totals["R"] < 50:
        raise RuntimeError("hand turn found too few glove verts %s" % totals)
    names = sorted(action.name for action in bpy.data.actions)
    say("actions %s" % ", ".join(names))
    for needed in ("jog_forward", "jog_back", "jump", "float"):
        if needed not in names:
            raise RuntimeError("hand turn missing action %s" % needed)

    arm = bpy.data.objects["SuitRig"]
    rest_pose(arm)
    mark_turned()
    save_blend(RIG)
    export_glb(GLB, arm)
    shutil.copy2(GLB, os.path.join(RAW, "suit_with_helmet_rig.glb"))

    scene = prepare_scene()
    os.makedirs(CHECK, exist_ok=True)
    rest_pose(arm)
    bpy.context.view_layer.update()
    render_to(scene, os.path.join(CHECK, "hands_front.png"), (0.0, -2.4, 0.15), (0.0, 0.0, 0.05), (900, 1200))
    render_to(scene, os.path.join(CHECK, "hands_side.png"), (2.3, 0.15, 0.1), (0.0, 0.0, 0.05), (900, 1200))
    render_to(scene, os.path.join(CHECK, "hands_close.png"), (0.85, -0.55, -0.05), (0.33, 0.04, -0.18), (800, 800))

    shots = (
        ("jog_forward", 7, "hands_jog_forward.png"),
        ("jog_back", 7, "hands_jog_back.png"),
        ("jump", 6, "hands_jump.png"),
        ("float", 12, "hands_float.png"),
    )
    for name, frame, filename in shots:
        arm.animation_data.action = bpy.data.actions[name]
        scene.frame_set(frame)
        bpy.context.view_layer.update()
        render_to(scene, os.path.join(CHECK, filename), (1.6, -2.2, 0.35), (0.0, 0.0, 0.05), (900, 1100))
    say("rig hands turned %s" % totals)


def turn_source():
    bpy.ops.wm.open_mainfile(filepath=SUIT)
    if already_turned():
        raise RuntimeError("source gloves are already turned 75 degrees; refusing a second turn")
    totals = {"L": 0, "R": 0}
    for obj in bpy.data.objects:
        if obj.type != "MESH" or obj.name not in SUIT_MESHES:
            continue
        moved = turn_object(obj, False)
        totals["L"] += moved["L"]
        totals["R"] += moved["R"]
    if totals["L"] < 50 or totals["R"] < 50:
        raise RuntimeError("source hand turn found too few glove verts %s" % totals)
    mark_turned()
    save_blend(SUIT)
    say("source hands turned %s" % totals)


if __name__ == "__main__":
    turn_rig()
    turn_source()
    say("hand turn done")
