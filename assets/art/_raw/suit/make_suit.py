# Standing space suit for Astrosol. The helmet is a separate mesh.
# Origin is the player body center. Blender +Y is forward and +Z is up.
# The glTF exporter turns that into Godot forward (-Z) and up (+Y).
# Feet sit at the bottom of the 1.7 m player capsule. No skeleton.
# Armor is seated into the undersuit so neighboring pieces overlap.

import math
import os
import sys
import shutil

import bpy
import mathutils
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from quantize_maps import quantize_glb_png16

PROJECT = r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)"
KEPT_SUIT = os.path.join(PROJECT, "assets", "art", "_raw", "suit")
WORK = os.path.join(PROJECT, "temp", "_asset-dump", "suit")
RAW = KEPT_SUIT
WORK_RAW = os.path.join(WORK, "raw")
FIN = os.path.join(WORK, "finished")
KEEP_FIN = os.path.join(PROJECT, "assets", "art", "equipment", "suit")
os.makedirs(RAW, exist_ok=True)
os.makedirs(WORK_RAW, exist_ok=True)
os.makedirs(FIN, exist_ok=True)
os.makedirs(KEEP_FIN, exist_ok=True)

HARD = []
SOFT = []
METAL = []
RUBBER = []


def say(msg):
    print(msg, flush=True)


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0
    try:
        scene.render.engine = "BLENDER_EEVEE"
    except TypeError:
        scene.render.engine = "BLENDER_EEVEE_NEXT"
    scene.render.resolution_x = 1280
    scene.render.resolution_y = 1600
    scene.render.resolution_percentage = 100
    scene.render.film_transparent = False
    scene.view_settings.view_transform = "Standard"
    ee = scene.eevee
    if hasattr(ee, "taa_render_samples"):
        ee.taa_render_samples = 32
    world = bpy.data.worlds.new("Studio")
    scene.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes["Background"]
    bg.inputs[0].default_value = (0.62, 0.63, 0.64, 1.0)
    bg.inputs[1].default_value = 1.0
    return scene


def activate(obj):
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    return obj


def apply_modifier(obj, name):
    activate(obj)
    with bpy.context.temp_override(object=obj, active_object=obj, selected_objects=[obj], selected_editable_objects=[obj]):
        bpy.ops.object.modifier_apply(modifier=name)


def shade(obj, angle_deg=None):
    for poly in obj.data.polygons:
        poly.use_smooth = True
    if angle_deg is None:
        return
    try:
        activate(obj)
        with bpy.context.temp_override(object=obj, active_object=obj, selected_objects=[obj], selected_editable_objects=[obj]):
            bpy.ops.object.shade_smooth_by_angle(angle=math.radians(angle_deg))
    except Exception as exc:
        say("suit shade angle skipped: %s" % exc)


def subdiv(obj, levels):
    if levels <= 0:
        return obj
    mod = obj.modifiers.new("Sub", "SUBSURF")
    mod.levels = levels
    mod.render_levels = levels
    apply_modifier(obj, "Sub")
    return obj


def box(loc, size, bevel=0.012, segments=3, sub=1):
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc)
    obj = bpy.context.active_object
    obj.scale = size
    activate(obj)
    with bpy.context.temp_override(object=obj, active_object=obj, selected_objects=[obj], selected_editable_objects=[obj]):
        bpy.ops.object.transform_apply(scale=True)
    mod = obj.modifiers.new("Bevel", "BEVEL")
    mod.width = min(bevel, min(size) * 0.45)
    mod.segments = segments
    mod.limit_method = "ANGLE"
    apply_modifier(obj, "Bevel")
    subdiv(obj, sub)
    return obj


def ball(loc, scale, segments=32, rings=16):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=segments, ring_count=rings, radius=1.0, location=loc)
    obj = bpy.context.active_object
    obj.scale = scale
    activate(obj)
    with bpy.context.temp_override(object=obj, active_object=obj, selected_objects=[obj], selected_editable_objects=[obj]):
        bpy.ops.object.transform_apply(scale=True)
    return obj


def limb(p0, p1, r0, r1, vertices=32, bury=0.03):
    start = mathutils.Vector(p0)
    end = mathutils.Vector(p1)
    span = end - start
    direction = span.normalized()
    start = start - direction * bury
    end = end + direction * bury
    span = end - start
    mid = (start + end) * 0.5
    quat = span.to_track_quat("Z", "Y")
    bpy.ops.mesh.primitive_cone_add(
        vertices=vertices,
        radius1=r0,
        radius2=r1,
        depth=span.length,
        location=mid,
        rotation=quat.to_euler(),
    )
    return bpy.context.active_object


def torus(loc, axis, major, minor, major_seg=48, minor_seg=14):
    direction = mathutils.Vector(axis)
    quat = direction.to_track_quat("Z", "Y")
    bpy.ops.mesh.primitive_torus_add(
        major_radius=major,
        minor_radius=minor,
        major_segments=major_seg,
        minor_segments=minor_seg,
        location=loc,
        rotation=quat.to_euler(),
    )
    return bpy.context.active_object


def keep(bucket, obj):
    bucket.append(obj)
    return obj


def shell_between(p0, p1, radius, thick, angle_center, angle_span, segs=22, steps=5):
    """Curved armor plate along p0 to p1. Angle 0 faces the suit front."""
    import bmesh

    start = mathutils.Vector(p0)
    end = mathutils.Vector(p1)
    axis = end - start
    if axis.length < 1e-5:
        axis = mathutils.Vector((0.0, 0.0, 1.0))
    axis.normalize()
    front = mathutils.Vector((0.0, 1.0, 0.0))
    front = front - axis * front.dot(axis)
    if front.length < 0.15:
        front = mathutils.Vector((1.0, 0.0, 0.0))
        front = front - axis * front.dot(axis)
    front.normalize()
    side = axis.cross(front).normalized()

    mesh = bpy.data.meshes.new("shell")
    obj = bpy.data.objects.new("shell", mesh)
    bpy.context.scene.collection.objects.link(obj)
    bm = bmesh.new()
    outer = []
    inner = []
    a0 = angle_center - angle_span * 0.5
    for step in range(steps + 1):
        t = step / float(steps)
        center = start.lerp(end, t)
        outer_row = []
        inner_row = []
        for seg in range(segs + 1):
            ang = a0 + angle_span * (seg / float(segs))
            radial = front * math.cos(ang) + side * math.sin(ang)
            outer_row.append(bm.verts.new(center + radial * (radius + thick)))
            inner_row.append(bm.verts.new(center + radial * radius))
        outer.append(outer_row)
        inner.append(inner_row)
    bm.verts.ensure_lookup_table()

    def quad(a, b, c, d):
        bm.faces.new((a, b, c, d))

    for step in range(steps):
        for seg in range(segs):
            quad(outer[step][seg], outer[step][seg + 1], outer[step + 1][seg + 1], outer[step + 1][seg])
            quad(inner[step][seg], inner[step + 1][seg], inner[step + 1][seg + 1], inner[step][seg + 1])
        quad(outer[step][0], outer[step + 1][0], inner[step + 1][0], inner[step][0])
        quad(outer[step][segs], inner[step][segs], inner[step + 1][segs], outer[step + 1][segs])
    for seg in range(segs):
        quad(outer[0][seg], inner[0][seg], inner[0][seg + 1], outer[0][seg + 1])
        quad(outer[steps][seg], outer[steps][seg + 1], inner[steps][seg + 1], inner[steps][seg])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()
    mesh.update()
    return obj


# Palms are built facing backward. Turn each glove around the forearm
# axis at the wrist so the palm faces the thigh and the thumb points forward.
WRIST_TURN = math.radians(75.0)


def turn_hand(parts, wrist, elbow):
    pivot = mathutils.Vector(wrist)
    axis = pivot - mathutils.Vector(elbow)
    if axis.length < 0.001:
        raise RuntimeError("suit hand turn missing forearm axis")
    axis.normalize()
    # Back of the hand is +Y. It should land on the outside of the thigh.
    outward = 1.0 if pivot.x > 0.0 else -1.0
    angle = -WRIST_TURN if pivot.x > 0.0 else WRIST_TURN
    back = mathutils.Vector((0.0, 1.0, 0.0))
    spun = mathutils.Matrix.Rotation(angle, 4, axis) @ back
    if spun.x * outward < 0.0:
        angle = -angle
    rot = mathutils.Matrix.Rotation(angle, 4, axis)
    for obj in parts:
        world = obj.matrix_world
        inverse = world.inverted()
        for vert in obj.data.vertices:
            co = world @ vert.co
            vert.co = inverse @ (pivot + rot @ (co - pivot))
        obj.data.update()
    say("turned glove at x=%.3f by %.1f deg" % (pivot.x, math.degrees(angle)))


def build_body():
    # Dark undersuit is one overlapping body. Armor wraps it and overlaps the next piece.
    keep(SOFT, ball((0.0, 0.01, 0.28), (0.22, 0.145, 0.22), 36, 18))
    keep(SOFT, ball((0.0, 0.01, 0.05), (0.195, 0.135, 0.12), 32, 16))
    keep(SOFT, limb((0.0, 0.02, 0.46), (0.0, 0.02, 0.575), 0.112, 0.100, vertices=36, bury=0.025))
    keep(SOFT, ball((0.0, 0.02, 0.47), (0.125, 0.115, 0.07), 28, 14))

    # Chest is three overlapping plates, with the dark suit showing in the seams.
    keep(HARD, shell_between((0.0, 0.02, 0.395), (0.0, 0.02, 0.505), 0.205, 0.030, 0.0, math.radians(175), 24, 3))
    keep(HARD, shell_between((0.0, 0.02, 0.275), (0.0, 0.02, 0.410), 0.218, 0.032, 0.0, math.radians(180), 24, 4))
    keep(HARD, shell_between((0.0, 0.02, 0.175), (0.0, 0.02, 0.290), 0.205, 0.028, 0.0, math.radians(165), 22, 3))
    keep(HARD, box((0.0, 0.195, 0.345), (0.22, 0.04, 0.16), 0.01, 3, 1))
    keep(HARD, shell_between((0.0, 0.00, 0.22), (0.0, 0.00, 0.48), 0.198, 0.024, math.pi, math.radians(140), 18, 5))

    # Collar rings sit on the yoke. The helmet floor lands on the upper ring.
    keep(METAL, torus((0.0, 0.02, 0.512), (0.0, 0.0, 1.0), 0.168, 0.026, 56, 16))
    keep(METAL, torus((0.0, 0.02, 0.542), (0.0, 0.0, 1.0), 0.148, 0.014, 48, 12))

    keep(METAL, torus((0.0, 0.01, 0.158), (0.0, 0.0, 1.0), 0.200, 0.016, 48, 12))
    keep(HARD, box((0.0, 0.175, 0.158), (0.09, 0.035, 0.045), 0.006, 2, 1))

    keep(HARD, box((0.0, -0.195, 0.34), (0.28, 0.13, 0.44), 0.02, 4, 2))
    keep(HARD, box((0.0, -0.25, 0.50), (0.18, 0.07, 0.07), 0.01, 3, 1))
    keep(SOFT, box((0.09, -0.01, 0.495), (0.045, 0.24, 0.035), 0.006, 2, 1))
    keep(SOFT, box((-0.09, -0.01, 0.495), (0.045, 0.24, 0.035), 0.006, 2, 1))
    keep(SOFT, box((0.11, 0.12, 0.39), (0.04, 0.035, 0.18), 0.005, 2, 1))
    keep(SOFT, box((-0.11, 0.12, 0.39), (0.04, 0.035, 0.18), 0.005, 2, 1))

    for side in (1.0, -1.0):
        shoulder = (side * 0.27, 0.02, 0.40)
        elbow = (side * 0.35, 0.045, 0.13)
        wrist = (side * 0.33, 0.07, -0.13)
        hip = (side * 0.115, 0.01, 0.01)
        knee = (side * 0.125, 0.025, -0.36)
        ankle = (side * 0.125, 0.035, -0.71)

        keep(SOFT, ball(shoulder, (0.088, 0.082, 0.088), 28, 14))
        keep(SOFT, limb(shoulder, elbow, 0.074, 0.064, vertices=32))
        keep(SOFT, ball(elbow, (0.068, 0.068, 0.068), 24, 12))
        keep(SOFT, limb(elbow, wrist, 0.060, 0.052, vertices=32))
        hand_parts = [keep(SOFT, ball(wrist, (0.050, 0.054, 0.046), 22, 12))]

        # Pauldron overlaps the chest, the shoulder, and the top of the arm shell.
        keep(HARD, ball((side * 0.295, 0.02, 0.430), (0.128, 0.108, 0.095), 32, 16))
        keep(HARD, shell_between(
            (side * 0.280, 0.025, 0.395),
            (side * 0.345, 0.045, 0.155),
            0.076, 0.015, 0.0, math.radians(165), 18, 4,
        ))
        keep(METAL, torus(elbow, (elbow[0] - shoulder[0], elbow[1] - shoulder[1], elbow[2] - shoulder[2]), 0.070, 0.011, 28, 10))
        keep(HARD, shell_between(
            (side * 0.348, 0.05, 0.12),
            (side * 0.330, 0.070, -0.125),
            0.062, 0.014, 0.0, math.radians(165), 18, 4,
        ))
        hand_parts.append(keep(METAL, torus(wrist, (wrist[0] - elbow[0], wrist[1] - elbow[1], wrist[2] - elbow[2]), 0.054, 0.009, 24, 10)))

        # Glove overlaps the wrist ring. A short cuff fills the join into the palm.
        hand_parts.append(keep(SOFT, ball(wrist, (0.056, 0.058, 0.048), 22, 12)))
        hand_parts.append(keep(SOFT, limb(
            (wrist[0], wrist[1] + 0.004, wrist[2] + 0.006),
            (wrist[0], wrist[1] + 0.010, wrist[2] - 0.052),
            0.050, 0.046, vertices=20, bury=0.0,
        )))
        palm = (wrist[0], wrist[1] + 0.010, wrist[2] - 0.032)
        hand_parts.append(keep(SOFT, box(palm, (0.092, 0.054, 0.086), 0.016, 3, 1)))
        hand_parts.append(keep(HARD, box((palm[0], palm[1] + 0.028, palm[2] - 0.004), (0.060, 0.014, 0.036), 0.005, 2, 1)))
        finger_len = (0.050, 0.062, 0.060, 0.048)
        for xoff, length in zip((-0.032, -0.011, 0.011, 0.032), finger_len):
            knuckle = (palm[0] + xoff, palm[1] + 0.004, palm[2] - 0.034)
            mid = (palm[0] + xoff, palm[1] + 0.012, palm[2] - 0.034 - length * 0.55)
            tip = (palm[0] + xoff, palm[1] + 0.016, palm[2] - 0.034 - length)
            hand_parts.append(keep(SOFT, limb(knuckle, mid, 0.015, 0.014, vertices=14, bury=0.014)))
            hand_parts.append(keep(SOFT, ball(mid, (0.0145, 0.0145, 0.0145), 12, 8)))
            hand_parts.append(keep(SOFT, limb(mid, tip, 0.014, 0.0115, vertices=14, bury=0.010)))
            hand_parts.append(keep(SOFT, ball(tip, (0.012, 0.012, 0.013), 12, 8)))
        # Thumb bends backward (-Y) before the wrist turn brings it forward.
        thumb_base = (palm[0] - side * 0.034, palm[1] - 0.004, palm[2] + 0.008)
        thumb_tip = (palm[0] - side * 0.062, palm[1] - 0.030, palm[2] - 0.034)
        hand_parts.append(keep(SOFT, limb(thumb_base, thumb_tip, 0.016, 0.013, vertices=14, bury=0.014)))
        hand_parts.append(keep(SOFT, ball(thumb_tip, (0.014, 0.014, 0.014), 12, 8)))
        turn_hand(hand_parts, wrist, elbow)

        keep(SOFT, ball(hip, (0.108, 0.098, 0.10), 28, 14))
        keep(SOFT, limb(hip, knee, 0.100, 0.088, vertices=32))
        keep(SOFT, ball(knee, (0.094, 0.090, 0.092), 28, 14))
        keep(SOFT, limb(knee, ankle, 0.084, 0.070, vertices=32))
        keep(SOFT, ball(ankle, (0.072, 0.072, 0.066), 24, 12))

        keep(HARD, shell_between(
            (side * 0.118, 0.015, -0.02),
            (side * 0.124, 0.025, -0.345),
            0.102, 0.016, 0.0, math.radians(135), 20, 5,
        ))
        keep(HARD, shell_between(
            (side * 0.125, 0.03, -0.275),
            (side * 0.125, 0.03, -0.445),
            0.112, 0.022, 0.0, math.radians(160), 18, 3,
        ))
        keep(HARD, shell_between(
            (side * 0.125, 0.03, -0.42),
            (side * 0.125, 0.035, -0.73),
            0.086, 0.015, 0.0, math.radians(135), 20, 5,
        ))
        keep(HARD, shell_between(
            (side * 0.118, 0.015, -0.03),
            (side * 0.124, 0.02, -0.385),
            0.100, 0.014, math.pi, math.radians(100), 16, 4,
        ))
        keep(HARD, shell_between(
            (side * 0.125, 0.03, -0.355),
            (side * 0.125, 0.03, -0.72),
            0.084, 0.013, math.pi, math.radians(100), 16, 4,
        ))
        keep(METAL, torus(ankle, (0.0, 0.0, 1.0), 0.076, 0.011, 28, 10))

        # Boot shaft rises into the shin shell. Sole sits on the capsule floor.
        keep(HARD, limb((side * 0.125, 0.04, -0.66), (side * 0.125, 0.045, -0.78), 0.078, 0.074, vertices=28, bury=0.01))
        keep(HARD, box((side * 0.125, 0.07, -0.79), (0.145, 0.24, 0.09), 0.016, 3, 1))
        keep(HARD, box((side * 0.125, 0.15, -0.805), (0.12, 0.09, 0.07), 0.012, 3, 1))
        keep(RUBBER, box((side * 0.125, 0.07, -0.835), (0.15, 0.27, 0.03), 0.005, 2, 1))


def load_rgba(path):
    img = bpy.data.images.load(path)
    width, height = img.size
    buf = np.empty(width * height * 4, dtype=np.float32)
    img.pixels.foreach_get(buf)
    pixels = buf.reshape(height, width, 4)[::-1].copy()
    bpy.data.images.remove(img)
    return pixels


def box_blur(channel, radius):
    radius = int(radius)
    if radius < 1:
        return channel
    padded = np.pad(channel, radius, mode="edge")
    integral = np.pad(padded, ((1, 0), (1, 0)), mode="constant").cumsum(0).cumsum(1)
    height, width = channel.shape
    y0 = np.arange(height)
    x0 = np.arange(width)
    y1 = y0 + 2 * radius + 1
    x1 = x0 + 2 * radius + 1
    total = (
        integral[y1[:, None], x1[None, :]]
        - integral[y0[:, None], x1[None, :]]
        - integral[y1[:, None], x0[None, :]]
        + integral[y0[:, None], x0[None, :]]
    )
    return total / float((2 * radius + 1) ** 2)


def flatten_light(rgb):
    lum = rgb.mean(axis=2)
    blur = box_blur(lum, 48)
    scale = float(lum.mean()) / np.clip(blur, 0.04, None)
    return np.clip(rgb * scale[:, :, None], 0.0, 1.0)


def seam_tile(rgb, band=64):
    out = rgb.copy()
    height, width, _ = out.shape
    band = min(band, width // 4, height // 4)
    for i in range(band):
        t = 0.5 * (1.0 - i / float(band)) ** 2
        left = out[:, i].copy()
        right = out[:, width - 1 - i].copy()
        out[:, i] = left * (1.0 - t) + right * t
        out[:, width - 1 - i] = right * (1.0 - t) + left * t
        top = out[i, :].copy()
        bottom = out[height - 1 - i, :].copy()
        out[i, :] = top * (1.0 - t) + bottom * t
        out[height - 1 - i, :] = bottom * (1.0 - t) + top * t
    return out


def save_rgba(path, rgba, non_color):
    height, width, _ = rgba.shape
    img = bpy.data.images.new(os.path.basename(path), width=width, height=height, alpha=True, float_buffer=False)
    img.pixels.foreach_set(np.clip(rgba[::-1], 0.0, 1.0).astype(np.float32).ravel())
    img.filepath_raw = path
    img.file_format = "PNG"
    img.save()
    if non_color:
        img.colorspace_settings.name = "Non-Color"
    return img


def normal_from(rgb, strength):
    height = rgb.mean(axis=2)
    dx = (np.roll(height, -1, axis=1) - np.roll(height, 1, axis=1)) * strength
    dy = (np.roll(height, -1, axis=0) - np.roll(height, 1, axis=0)) * strength
    nx = -dx
    ny = -dy
    nz = np.ones_like(height)
    length = np.sqrt(nx * nx + ny * ny + nz * nz)
    normal = np.stack((nx / length, ny / length, nz / length), axis=2)
    rgba = np.ones((height.shape[0], height.shape[1], 4), dtype=np.float32)
    rgba[:, :, :3] = normal * 0.5 + 0.5
    return rgba


def rough_from(rgb, base, spread):
    lum = rgb.mean(axis=2)
    value = np.clip(base + (lum - lum.mean()) * spread, 0.04, 1.0)
    rgba = np.ones((lum.shape[0], lum.shape[1], 4), dtype=np.float32)
    rgba[:, :, 0] = value
    rgba[:, :, 1] = value
    rgba[:, :, 2] = value
    return rgba


def prepare_maps(src_name, stem, tint, rough_base, rough_spread, bump, grain=0.0):
    src = os.path.join(RAW, src_name)
    pixels = load_rgba(src)
    rgb = flatten_light(pixels[:, :, :3])
    if stem == "suit_shell":
        wear = flatten_light(load_rgba(os.path.join(RAW, "suit_shell_wear.jpg"))[:, :, :3])
        wear = seam_tile(wear)
        detail = wear - box_blur(wear.mean(axis=2), 6)[:, :, None]
        rgb = np.clip(rgb * 0.40 + wear * 0.60 + detail * 1.15, 0.0, 1.0)
    rgb = seam_tile(rgb)
    # Dark suit cloth and boot rubber take the helmet shell gray.
    if stem in ("suit_fabric", "suit_rubber"):
        target = np.array((0.384, 0.381, 0.378), dtype=np.float32)
        if stem == "suit_rubber":
            target = target * 0.82
        rgb = np.clip(rgb - rgb.mean(axis=(0, 1)) + target, 0.0, 1.0)
    if grain > 0.0:
        rng = np.random.default_rng(11)
        noise = rng.random(rgb.shape[:2]).astype(np.float32)
        noise = box_blur(noise, 1)
        rgb = np.clip(rgb + (noise[:, :, None] - 0.5) * grain, 0.0, 1.0)
    rgb = np.clip(rgb * np.array(tint, dtype=np.float32), 0.0, 1.0)
    albedo = np.ones((rgb.shape[0], rgb.shape[1], 4), dtype=np.float32)
    albedo[:, :, :3] = rgb
    albedo_img = save_rgba(os.path.join(RAW, stem + "_albedo.png"), albedo, False)
    normal_img = save_rgba(os.path.join(RAW, stem + "_normal.png"), normal_from(rgb, bump), True)
    rough_img = save_rgba(os.path.join(RAW, stem + "_rough.png"), rough_from(rgb, rough_base, rough_spread), True)
    say("suit maps %s %dx%d" % (stem, rgb.shape[1], rgb.shape[0]))
    return albedo_img, normal_img, rough_img


def principled(name):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = next(node for node in mat.node_tree.nodes if node.type == "BSDF_PRINCIPLED")
    return mat, bsdf


def link_maps(mat, bsdf, maps, meters, metallic):
    albedo, normal, rough = maps
    nt = mat.node_tree
    coord = nt.nodes.new("ShaderNodeTexCoord")
    mapping = nt.nodes.new("ShaderNodeMapping")
    mapping.inputs["Scale"].default_value = (1.0, 1.0, 1.0)
    nt.links.new(coord.outputs["UV"], mapping.inputs["Vector"])

    def image_node(image, non_color):
        node = nt.nodes.new("ShaderNodeTexImage")
        node.image = image
        node.interpolation = "Smart"
        node.extension = "REPEAT"
        if non_color:
            image.colorspace_settings.name = "Non-Color"
        nt.links.new(mapping.outputs["Vector"], node.inputs["Vector"])
        return node

    albedo_node = image_node(albedo, False)
    rough_node = image_node(rough, True)
    normal_node = image_node(normal, True)
    nmap = nt.nodes.new("ShaderNodeNormalMap")
    nmap.inputs["Strength"].default_value = 0.9
    nt.links.new(albedo_node.outputs["Color"], bsdf.inputs["Base Color"])
    nt.links.new(rough_node.outputs["Color"], bsdf.inputs["Roughness"])
    nt.links.new(normal_node.outputs["Color"], nmap.inputs["Color"])
    nt.links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])
    bsdf.inputs["Metallic"].default_value = metallic


def materials():
    shell = prepare_maps("suit_shell_src.jpg", "suit_shell", (0.96, 0.97, 0.98), 0.42, -0.4, 7.0, grain=0.045)
    fabric = prepare_maps("suit_fabric_src.jpg", "suit_fabric", (1.0, 1.0, 1.0), 0.84, 0.2, 8.0)
    metal = prepare_maps("suit_metal_src.jpg", "suit_metal", (1.05, 1.05, 1.02), 0.34, -0.25, 3.0)
    rubber = prepare_maps("suit_rubber_src.jpg", "suit_rubber", (1.0, 1.0, 1.0), 0.72, 0.2, 5.0)
    hard, hard_bsdf = principled("SuitHard")
    link_maps(hard, hard_bsdf, shell, 0.22, 0.04)
    soft, soft_bsdf = principled("SuitSoft")
    link_maps(soft, soft_bsdf, fabric, 0.045, 0.0)
    metal_mat, metal_bsdf = principled("SuitMetal")
    link_maps(metal_mat, metal_bsdf, metal, 0.10, 0.85)
    rubber_mat, rubber_bsdf = principled("SuitRubber")
    link_maps(rubber_mat, rubber_bsdf, rubber, 0.04, 0.0)
    return hard, soft, metal_mat, rubber_mat


def box_uv(obj, meters):
    mesh = obj.data
    if mesh.uv_layers:
        mesh.uv_layers.remove(mesh.uv_layers[0])
    uv = mesh.uv_layers.new(name="UVMap")
    scale = 1.0 / meters
    for poly in mesh.polygons:
        normal = poly.normal
        ax, ay, az = abs(float(normal.x)), abs(float(normal.y)), abs(float(normal.z))
        for li in poly.loop_indices:
            co = mesh.vertices[mesh.loops[li].vertex_index].co
            if ax >= ay and ax >= az:
                uv.data[li].uv = (co.y * scale, co.z * scale)
            elif ay >= az:
                uv.data[li].uv = (co.x * scale, co.z * scale)
            else:
                uv.data[li].uv = (co.x * scale, co.y * scale)


def join_named(name, objects, mat, meters, angle_deg):
    for obj in objects:
        obj.select_set(False)
    for obj in objects:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    with bpy.context.temp_override(
        object=objects[0],
        active_object=objects[0],
        selected_objects=objects,
        selected_editable_objects=objects,
    ):
        bpy.ops.object.join()
    obj = bpy.context.view_layer.objects.active
    obj.name = name
    obj.data.name = name
    bpy.context.scene.cursor.location = (0.0, 0.0, 0.0)
    activate(obj)
    with bpy.context.temp_override(object=obj, active_object=obj, selected_objects=[obj], selected_editable_objects=[obj]):
        bpy.ops.object.origin_set(type="ORIGIN_CURSOR")
    obj.data.materials.clear()
    obj.data.materials.append(mat)
    shade(obj, angle_deg)
    box_uv(obj, meters)
    say("%s verts %d" % (name, len(obj.data.vertices)))
    obj.select_set(False)
    return obj


def place_helmet():
    """Drop the finished helmet on the collar. Eye height matches the player head."""
    helmet = os.path.join(
        PROJECT, "temp", "_asset-dump", "helmet", "raw", "helmet_interior.glb"
    )
    if not os.path.isfile(helmet):
        raise RuntimeError("suit build missing helmet %s" % helmet)
    before = {obj.name for obj in bpy.data.objects}
    bpy.ops.import_scene.gltf(filepath=helmet)
    imported = [obj for obj in bpy.data.objects if obj.name not in before]
    for obj in imported:
        if obj.parent is None:
            obj.location.z += 0.65
            # The helmet sphere sits behind the eye. Shift it forward onto the chest.
            obj.location.y += 0.12
    bpy.context.view_layer.update()
    for obj in imported:
        if obj.name.startswith("Crack"):
            obj.hide_render = True
            obj.hide_set(True)
    meshes = [obj for obj in imported if obj.type == "MESH" and not obj.name.startswith("Crack")]
    zs = []
    xs = []
    ys = []
    for obj in meshes:
        for vert in obj.data.vertices:
            world = obj.matrix_world @ vert.co
            xs.append(world.x)
            ys.append(world.y)
            zs.append(world.z)
    if xs:
        say(
            "helmet on suit X %.3f..%.3f  Y %.3f..%.3f  Z %.3f..%.3f"
            % (min(xs), max(xs), min(ys), max(ys), min(zs), max(zs))
        )
    return meshes


def frame_camera(scene, location, target):
    cam_data = bpy.data.cameras.new("View")
    cam = bpy.data.objects.new("View", cam_data)
    scene.collection.objects.link(cam)
    scene.camera = cam
    cam_data.lens = 50
    cam.location = location
    look = mathutils.Vector(target) - mathutils.Vector(location)
    cam.rotation_mode = "QUATERNION"
    cam.rotation_quaternion = look.to_track_quat("-Z", "Y")
    return cam


def add_lights(scene):
    # Camera stands on +Y, so the key comes from that side.
    key = bpy.data.lights.new("Key", "AREA")
    key.energy = 80
    key.size = 1.6
    key_obj = bpy.data.objects.new("Key", key)
    key_obj.location = (1.6, 2.2, 1.6)
    key_obj.rotation_euler = mathutils.Euler((0.9, 0.0, 2.4))
    scene.collection.objects.link(key_obj)
    fill = bpy.data.lights.new("Fill", "AREA")
    fill.energy = 28
    fill.size = 2.2
    fill_obj = bpy.data.objects.new("Fill", fill)
    fill_obj.location = (-1.8, 1.4, 0.9)
    scene.collection.objects.link(fill_obj)
    rim = bpy.data.lights.new("Rim", "AREA")
    rim.energy = 40
    rim.size = 1.0
    rim_obj = bpy.data.objects.new("Rim", rim)
    rim_obj.location = (-0.3, -2.0, 1.3)
    scene.collection.objects.link(rim_obj)


def render_to(scene, path, size):
    scene.render.filepath = path
    scene.render.resolution_x = size[0]
    scene.render.resolution_y = size[1]
    bpy.ops.render.render(write_still=True)
    say("rendered %s" % path)


def save_blend(path):
    if os.path.exists(path):
        old = path + ".old"
        if os.path.exists(old):
            os.remove(old)
        os.replace(path, old)
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=path)
    say("saved %s" % path)


def main():
    scene = clear_scene()
    build_body()
    hard_mat, soft_mat, metal_mat, rubber_mat = materials()
    hard = join_named("SuitHard", HARD, hard_mat, 0.22, 42)
    soft = join_named("SuitSoft", SOFT, soft_mat, 0.08, None)
    metal = join_named("SuitMetal", METAL, metal_mat, 0.10, 50)
    rubber = join_named("SuitRubber", RUBBER, rubber_mat, 0.04, 40)
    parts = [hard, soft, metal, rubber]

    zs = []
    xs = []
    for obj in parts:
        for vert in obj.data.vertices:
            world = obj.matrix_world @ vert.co
            xs.append(world.x)
            zs.append(world.z)
    say("suit X %.3f..%.3f  Z %.3f..%.3f" % (min(xs), max(xs), min(zs), max(zs)))
    place_helmet()

    add_lights(scene)
    cam = frame_camera(scene, (1.30, 2.75, 0.14), (0.0, 0.0, 0.04))
    cam.data.sensor_fit = "VERTICAL"
    cam.data.lens = 38
    render_to(scene, os.path.join(FIN, "suit_with_helmet.png"), (1280, 1600))
    render_to(scene, os.path.join(WORK_RAW, "suit_with_helmet.png"), (1280, 1600))
    render_to(scene, os.path.join(FIN, "suit_preview.png"), (1280, 1600))
    render_to(scene, os.path.join(WORK_RAW, "suit_preview.png"), (1280, 1600))

    cam.location = (-1.2, -2.9, 0.25)
    look = mathutils.Vector((0.0, 0.0, 0.06)) - cam.location
    cam.rotation_quaternion = look.to_track_quat("-Z", "Y")
    render_to(scene, os.path.join(WORK_RAW, "suit_back.png"), (1280, 1600))

    cam.location = (2.7, 0.12, 0.18)
    look = mathutils.Vector((0.0, 0.06, 0.12)) - cam.location
    cam.rotation_quaternion = look.to_track_quat("-Z", "Y")
    render_to(scene, os.path.join(FIN, "suit_with_helmet_side.png"), (1280, 1600))
    render_to(scene, os.path.join(WORK_RAW, "suit_with_helmet_side.png"), (1280, 1600))

    cam.location = (1.30, 2.75, 0.14)
    look = mathutils.Vector((0.0, 0.0, 0.06)) - cam.location
    cam.rotation_quaternion = look.to_track_quat("-Z", "Y")
    scene.render.film_transparent = True
    render_to(scene, os.path.join(WORK_RAW, "suit_item_large.png"), (256, 256))
    large = bpy.data.images.load(os.path.join(WORK_RAW, "suit_item_large.png"))
    large.scale(64, 64)
    item_path = os.path.join(KEEP_FIN, "suit_item.png")
    large.filepath_raw = item_path
    large.file_format = "PNG"
    large.save()
    say("item %s" % item_path)

    for obj in bpy.context.scene.objects:
        obj.select_set(False)
    for obj in parts:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = hard
    glb = os.path.join(FIN, "suit.glb")
    bpy.ops.export_scene.gltf(
        filepath=glb,
        export_format="GLB",
        use_selection=True,
        export_apply=True,
        export_yup=True,
        export_animations=False,
        export_skins=False,
        export_morph=False,
        export_materials="EXPORT",
        export_texcoords=True,
        export_normals=True,
        export_cameras=False,
        export_lights=False,
    )
    say("exported %s" % glb)
    quantize_glb_png16(glb)

    helmet_names = {"HelmetRing", "VisorGlass", "VisorShade", "HelmetFloor"}
    for obj in bpy.context.scene.objects:
        obj.select_set(False)
    combined = []
    for obj in bpy.context.scene.objects:
        if obj in parts or obj.name in helmet_names:
            obj.select_set(True)
            combined.append(obj)
    if combined:
        bpy.context.view_layer.objects.active = hard
    combo = os.path.join(FIN, "suit_with_helmet.glb")
    bpy.ops.export_scene.gltf(
        filepath=combo,
        export_format="GLB",
        use_selection=True,
        export_apply=True,
        export_yup=True,
        export_animations=False,
        export_skins=False,
        export_morph=False,
        export_materials="EXPORT",
        export_texcoords=True,
        export_normals=True,
        export_cameras=False,
        export_lights=False,
    )
    say("exported %s" % combo)
    quantize_glb_png16(combo)
    save_blend(os.path.join(WORK_RAW, "suit.blend"))


if __name__ == "__main__":
    main()
