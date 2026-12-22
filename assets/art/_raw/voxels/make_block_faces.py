"""Seamless 256 faces for every world block except regolith.

Regolith already has an accepted face and is only copied onto the contact sheet.
Colors are the material swatches. Looks follow the material notes: host rocks down
the column, ice as a cracked sheet, ores as veins or grains in their own colors.
Each face is written under voxels/<name>/raw with a paintable blend. Finished
stays empty until a face is accepted. Specular stays off and roughness stays high.
"""
import math
import os

import bpy

ROOT = r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)\temp\_asset-dump\voxels"
SIZE = 256
CELL = 32
CELLS = SIZE // CELL
REGOLITH_PNG = os.path.join(ROOT, "regolith", "finished", "regolith.png")
SHEET_PATH = os.path.join(ROOT, "block_faces.png")

# Fleck colors are the ones the live block painter already uses.
IRON_FLECK = (0.46, 0.24, 0.10)
COPPER_FLECK = (0.95, 0.45, 0.08)
GOLD_FLECK = (1.0, 0.82, 0.15)
BAUXITE_FLECK = (0.78, 0.26, 0.18)
NICKEL_FLECK = (0.52, 0.74, 0.26)
ILMENITE_FLECK = (0.42, 0.55, 0.78)
URANINITE_FLECK = (0.32, 0.92, 0.22)
SILICA_FLECK = (0.97, 0.98, 1.0)
ICE_CRACK = (0.94, 0.98, 1.0)
ICE_SHADOW = (0.38, 0.56, 0.74)


def hash01(ix, iy, seed):
    n = (ix * 374761393 + iy * 668265263 + seed * 1442695041) & 0xFFFFFFFF
    n = (n ^ (n >> 13)) * 1274126177 & 0xFFFFFFFF
    return (n & 0xFFFFFF) / float(0xFFFFFF)


def smooth(t):
    return t * t * (3.0 - 2.0 * t)


def value_noise(x, y, period, seed):
    x = x % period
    y = y % period
    x0 = int(math.floor(x)) % period
    y0 = int(math.floor(y)) % period
    x1 = (x0 + 1) % period
    y1 = (y0 + 1) % period
    fx = smooth(x - math.floor(x))
    fy = smooth(y - math.floor(y))
    n00 = hash01(x0, y0, seed)
    n10 = hash01(x1, y0, seed)
    n01 = hash01(x0, y1, seed)
    n11 = hash01(x1, y1, seed)
    return (n00 * (1.0 - fx) + n10 * fx) * (1.0 - fy) + (n01 * (1.0 - fx) + n11 * fx) * fy


def wrap_delta(delta):
    if delta > SIZE * 0.5:
        return delta - SIZE
    if delta < -SIZE * 0.5:
        return delta + SIZE
    return delta


def clamp01(value):
    return max(0.0, min(1.0, value))


def mix(a, b, t):
    return (
        a[0] + (b[0] - a[0]) * t,
        a[1] + (b[1] - a[1]) * t,
        a[2] + (b[2] - a[2]) * t,
    )


def shade_rgb(base, shade):
    return (base[0] * shade, base[1] * shade, base[2] * shade)


def clamp_rgb(color):
    return (clamp01(color[0]), clamp01(color[1]), clamp01(color[2]))


def cell_of(x, y):
    return (int(math.floor(x / CELL)) % CELLS, int(math.floor(y / CELL)) % CELLS)


def bin_points(items, reach_of):
    grid = {}
    for item in items:
        reach = reach_of(item)
        x0 = int(math.floor((item[0] - reach) / CELL))
        x1 = int(math.floor((item[0] + reach) / CELL))
        y0 = int(math.floor((item[1] - reach) / CELL))
        y1 = int(math.floor((item[1] + reach) / CELL))
        for gx in range(x0, x1 + 1):
            for gy in range(y0, y1 + 1):
                grid.setdefault((gx % CELLS, gy % CELLS), []).append(item)
    return grid


def ellipse(px, py, item):
    cx, cy, angle, rx, ry = item[:5]
    dx = wrap_delta(px - cx)
    dy = wrap_delta(py - cy)
    cosine = math.cos(angle)
    sine = math.sin(angle)
    local_x = (dx * cosine + dy * sine) / rx
    local_y = (-dx * sine + dy * cosine) / ry
    return math.hypot(local_x, local_y), local_x, local_y


def make_ellipses(count, salt, rx0, rx1, ry0, ry1):
    made = []
    for index in range(count):
        made.append((
            hash01(index, 1, salt) * SIZE,
            hash01(index, 2, salt) * SIZE,
            hash01(index, 3, salt) * math.tau,
            rx0 + hash01(index, 4, salt) * (rx1 - rx0),
            ry0 + hash01(index, 5, salt) * (ry1 - ry0),
            hash01(index, 6, salt),
        ))
    return made


def point_seg(px, py, ax, ay, bx, by):
    abx = bx - ax
    aby = by - ay
    denom = abx * abx + aby * aby
    if denom < 1e-8:
        return math.hypot(px - ax, py - ay)
    t = clamp01(((px - ax) * abx + (py - ay) * aby) / denom)
    return math.hypot(px - (ax + abx * t), py - (ay + aby * t))


def wrapped_seg_dist(px, py, ax, ay, bx, by):
    best = 1e9
    for ox in (-SIZE, 0.0, SIZE):
        for oy in (-SIZE, 0.0, SIZE):
            best = min(best, point_seg(px, py, ax + ox, ay + oy, bx + ox, by + oy))
    return best


def make_polylines(count, salt, seg_len0, seg_len1, width0, width1, steps):
    made = []
    for index in range(count):
        x = hash01(index, 1, salt) * SIZE
        y = hash01(index, 2, salt) * SIZE
        angle = hash01(index, 3, salt) * math.tau
        pts = [(x, y)]
        for step in range(steps):
            angle += (hash01(index, 10 + step, salt) - 0.5) * 1.5
            length = seg_len0 + hash01(index, 20 + step, salt) * (seg_len1 - seg_len0)
            x += math.cos(angle) * length
            y += math.sin(angle) * length
            pts.append((x, y))
        width = width0 + hash01(index, 4, salt) * (width1 - width0)
        for start, end in zip(pts, pts[1:]):
            made.append((start[0], start[1], end[0], end[1], width))
    return made


def bin_segments(segments):
    grid = {}
    steps = 6
    for seg in segments:
        ax, ay, bx, by, width = seg
        rad = int(math.ceil((width + 3.0) / CELL)) + 1
        seen = set()
        for step in range(steps + 1):
            t = step / float(steps)
            x = ax + (bx - ax) * t
            y = ay + (by - ay) * t
            gx = int(math.floor(x / CELL))
            gy = int(math.floor(y / CELL))
            for ox in range(-rad, rad + 1):
                for oy in range(-rad, rad + 1):
                    key = ((gx + ox) % CELLS, (gy + oy) % CELLS)
                    if key in seen:
                        continue
                    seen.add(key)
                    grid.setdefault(key, []).append(seg)
    return grid


def nearest_edge(points, px, py):
    best_d = 1e9
    second = 1e9
    best_tone = 0.5
    for cx, cy, tone in points:
        dist = math.hypot(wrap_delta(px - cx), wrap_delta(py - cy))
        if dist < best_d:
            second = best_d
            best_d = dist
            best_tone = tone
        elif dist < second:
            second = dist
    return best_tone, best_d, second


def grain(px, py, salt):
    fine = value_noise(px * (64.0 / SIZE), py * (64.0 / SIZE), 64, salt)
    grit = value_noise(px * (128.0 / SIZE), py * (128.0 / SIZE), 128, salt + 1)
    speckle = value_noise(px, py, SIZE, salt + 2)
    return 0.9 + (fine - 0.5) * 0.12 + (grit - 0.5) * 0.1 + (speckle - 0.5) * 0.14


def lit_fleck(fleck, local_x, local_y):
    light = 0.72 + 0.4 * max(-1.0, min(1.0, (-local_x - local_y) * 0.7))
    return (fleck[0] * light, fleck[1] * light, fleck[2] * light)


def closest_blob(grid, px, py):
    best = None
    best_d = 1e9
    best_local = (0.0, 0.0)
    for item in grid.get(cell_of(px, py), ()):
        dist, local_x, local_y = ellipse(px, py, item)
        if dist < 1.05 and dist < best_d:
            best = item
            best_d = dist
            best_local = (local_x, local_y)
    return best, best_d, best_local


def closest_segment(grid, px, py):
    best = 1e9
    width = 1.0
    for ax, ay, bx, by, seg_width in grid.get(cell_of(px, py), ()):
        dist = wrapped_seg_dist(px, py, ax, ay, bx, by)
        if dist < best:
            best = dist
            width = seg_width
    return best, width


class Face:
    def __init__(self, name, base, painter):
        self.name = name
        self.base = base
        self.painter = painter

    def sample(self, x, y):
        return clamp_rgb(self.painter(x, y, self.base))


def paint_basalt(px, py, base):
    """Shallow host rock. Fine dark grain and stretched gas bubbles."""
    color = shade_rgb(base, grain(px, py, 5) * 0.98)
    item, dist, _local = closest_blob(BASALT_BLOBS, px, py)
    if item is None or dist >= 0.96:
        return color
    rough = (value_noise(px + item[0], py + item[1], SIZE, 44) - 0.5) * 0.1
    depth = 0.46 + 0.16 * item[5]
    return shade_rgb(base, depth + dist * 0.42 + rough)


def paint_gabbro(px, py, base):
    """Middle host rock. Coarse crystals with rough faces, not hard outlines."""
    tone, _dist, second = nearest_edge(GABBRO_POINTS, px, py)
    edge = second - _dist
    speck = value_noise(px + tone * 19.0, py, SIZE, 13)
    shade = 0.84 + tone * 0.24 + (speck - 0.5) * 0.2
    if edge < 2.8:
        shade *= 0.9 + 0.1 * (edge / 2.8)
    mineral = mix((0.88, 1.04, 1.08), (1.1, 0.96, 0.9), tone)
    return (
        base[0] * shade * mineral[0],
        base[1] * shade * mineral[1],
        base[2] * shade * mineral[2],
    )


def paint_peridotite(px, py, base):
    """Deep host rock. Packed olive grains with soft contacts."""
    speck = value_noise(px, py, SIZE, 14)
    item, dist, local = closest_blob(PERIDOTITE_GRAINS, px, py)
    if item is None:
        return shade_rgb(base, 0.9 + speck * 0.16)
    light = 0.8 + 0.26 * max(-1.0, min(1.0, (-local[0] - local[1]) * 0.5))
    shade = (0.74 + item[5] * 0.38) * light * (0.9 + speck * 0.18)
    if item[5] > 0.93 and dist < 0.4:
        shade *= 0.62
    if dist > 0.82:
        fade = (dist - 0.82) / 0.23
        shade = shade * (1.0 - fade) + (0.9 + speck * 0.12) * fade
    return shade_rgb(base, shade)


def paint_bedrock(px, py, base):
    """Unmineable floor. Tight grain and a few sealed fractures."""
    color = shade_rgb(base, 0.94 + (grain(px, py, 15) - 0.9) * 0.45)
    dist, _width = closest_segment(BEDROCK_BREAKS, px, py)
    if dist < 1.4:
        return mix(color, shade_rgb(base, 1.55), 0.35 * (1.0 - dist / 1.4))
    return color


def paint_ice(px, py, base):
    """Frozen sheet. Pale body, bright cracks, blue crack edges."""
    cloud = value_noise(px * (32.0 / SIZE), py * (32.0 / SIZE), 32, 8)
    color = shade_rgb(base, 0.94 + cloud * 0.1)
    dist, _width = closest_segment(ICE_CRACKS, px, py)
    if dist < 2.6:
        chip = value_noise(px * (96.0 / SIZE), py * (96.0 / SIZE), 96, 27)
        if dist < 0.55 and chip > 0.18:
            return mix(color, ICE_CRACK, 0.55 + chip * 0.3)
        if dist >= 0.55:
            return mix(color, ICE_SHADOW, 0.5 * (1.0 - (dist - 0.55) / 2.05) * (0.55 + chip * 0.45))
    return color


def paint_ore(px, py, base, salt, fleck, blobs, veins, vein_strength):
    color = shade_rgb(base, grain(px, py, salt))
    item, dist, local = closest_blob(blobs, px, py)
    if item is not None and dist < 1.0:
        light = 0.78 + 0.34 * max(-1.0, min(1.0, (-local[0] - local[1]) * 0.65))
        lit = tuple(min(1.0, (channel * 1.2 + 0.05) * light) for channel in fleck)
        amount = 0.5 + 0.4 * (1.0 - dist)
        if dist > 0.8:
            amount *= (1.0 - dist) / 0.2
        color = mix(color, lit, clamp01(amount))
    dist, width = closest_segment(veins, px, py)
    if dist < width:
        along = 1.0 - dist / max(width, 0.001)
        core = tuple(min(1.0, channel * 1.3 + 0.07) for channel in fleck)
        mineral = mix(fleck, core, along)
        color = mix(color, mineral, clamp01(vein_strength * (0.4 + 0.6 * along)))
    return color


def paint_crystal(px, py, base):
    """Deep mineral. Lit facets, chipped edges, not flat stained glass."""
    best_d = 1e9
    second = 1e9
    dx = dy = 0.0
    tone = 0.5
    for cx, cy, point_tone in CRYSTAL_POINTS:
        ox = wrap_delta(px - cx)
        oy = wrap_delta(py - cy)
        dist = math.hypot(ox, oy)
        if dist < best_d:
            second = best_d
            best_d = dist
            dx = ox
            dy = oy
            tone = point_tone
        elif dist < second:
            second = dist
    light = 0.68 + 0.48 * max(-1.0, min(1.0, (-dx - dy) / (best_d + 6.0)))
    chip = value_noise(px, py, SIZE, 23)
    shade = (0.74 + tone * 0.18) * light * (0.9 + chip * 0.18)
    color = shade_rgb(base, shade)
    edge = second - best_d
    if edge < 1.5:
        color = mix(color, (0.75, 0.92, 1.0), 0.4 * (1.0 - edge / 1.5) * (0.5 + chip * 0.5))
    return color


def ore_painter(salt, fleck, blobs, veins, vein_strength):
    def painter(px, py, base):
        return paint_ore(px, py, base, salt, fleck, blobs, veins, vein_strength)

    return painter


def build_faces():
    return (
        Face("basalt", (0.25, 0.25, 0.28), paint_basalt),
        Face("gabbro", (0.18, 0.24, 0.26), paint_gabbro),
        Face("peridotite", (0.34, 0.36, 0.16), paint_peridotite),
        Face("bedrock", (0.07, 0.07, 0.08), paint_bedrock),
        Face("ice", (0.70, 0.85, 0.95), paint_ice),
        Face("iron_ore", (0.55, 0.32, 0.22), ore_painter(4, IRON_FLECK, IRON_BLOBS, IRON_VEINS, 0.9)),
        Face("copper_ore", (0.72, 0.45, 0.20), ore_painter(5, COPPER_FLECK, COPPER_BLOBS, COPPER_VEINS, 0.92)),
        Face("bauxite", (0.62, 0.55, 0.35), ore_painter(6, BAUXITE_FLECK, BAUXITE_BLOBS, {}, 0.0)),
        Face("gold_ore", (0.85, 0.70, 0.20), ore_painter(7, GOLD_FLECK, GOLD_BLOBS, GOLD_VEINS, 0.95)),
        Face("uraninite", (0.35, 0.55, 0.25), ore_painter(8, URANINITE_FLECK, URANINITE_BLOBS, {}, 0.0)),
        Face("ilmenite", (0.35, 0.30, 0.32), ore_painter(9, ILMENITE_FLECK, ILMENITE_BLOBS, {}, 0.0)),
        Face("silica", (0.75, 0.75, 0.78), ore_painter(10, SILICA_FLECK, SILICA_BLOBS, {}, 0.0)),
        Face("nickel_ore", (0.65, 0.68, 0.55), ore_painter(11, NICKEL_FLECK, NICKEL_BLOBS, NICKEL_VEINS, 0.75)),
        Face("crystal", (0.40, 0.75, 0.85), paint_crystal),
    )


BASALT_BLOBS = bin_points(
    make_ellipses(22, 201, 7.0, 16.0, 2.4, 5.0)
    + make_ellipses(14, 202, 6.0, 12.0, 5.0, 10.0)
    + make_ellipses(18, 203, 2.5, 5.5, 1.6, 3.2),
    lambda item: max(item[3], item[4]) * 1.25,
)
GABBRO_POINTS = [
    (
        hash01(index, 1, 301) * SIZE,
        hash01(index, 2, 301) * SIZE,
        hash01(index, 3, 301),
    )
    for index in range(120)
]
PERIDOTITE_GRAINS = bin_points(
    make_ellipses(140, 401, 9.0, 20.0, 8.0, 18.0),
    lambda item: max(item[3], item[4]) * 1.2,
)
BEDROCK_BREAKS = bin_segments(make_polylines(4, 501, 40.0, 80.0, 1.2, 1.6, 4))
ICE_CRACKS = bin_segments(make_polylines(26, 601, 10.0, 28.0, 1.0, 1.2, 2))
IRON_BLOBS = bin_points(make_ellipses(14, 701, 6.0, 14.0, 4.0, 9.0), lambda item: max(item[3], item[4]) * 1.2)
IRON_VEINS = bin_segments(make_polylines(4, 702, 28.0, 60.0, 4.0, 9.0, 3))
COPPER_BLOBS = bin_points(make_ellipses(10, 801, 5.0, 12.0, 4.0, 8.0), lambda item: max(item[3], item[4]) * 1.2)
COPPER_VEINS = bin_segments(make_polylines(5, 802, 24.0, 55.0, 3.5, 7.0, 3))
BAUXITE_BLOBS = bin_points(make_ellipses(48, 901, 5.0, 12.0, 5.0, 12.0), lambda item: max(item[3], item[4]) * 1.2)
GOLD_BLOBS = bin_points(make_ellipses(6, 1001, 4.0, 8.0, 3.0, 6.0), lambda item: max(item[3], item[4]) * 1.2)
GOLD_VEINS = bin_segments(make_polylines(6, 1002, 36.0, 70.0, 2.2, 4.2, 3))
URANINITE_BLOBS = bin_points(make_ellipses(36, 1101, 2.5, 6.5, 2.2, 5.5), lambda item: max(item[3], item[4]) * 1.3)
ILMENITE_BLOBS = bin_points(make_ellipses(22, 1201, 7.0, 16.0, 2.0, 4.5), lambda item: max(item[3], item[4]) * 1.3)
SILICA_BLOBS = bin_points(make_ellipses(28, 1301, 4.0, 11.0, 3.0, 8.0), lambda item: max(item[3], item[4]) * 1.2)
NICKEL_BLOBS = bin_points(make_ellipses(20, 1401, 4.0, 10.0, 3.5, 8.0), lambda item: max(item[3], item[4]) * 1.2)
NICKEL_VEINS = bin_segments(make_polylines(3, 1402, 22.0, 48.0, 2.5, 5.0, 3))
CRYSTAL_POINTS = [
    (
        hash01(index, 1, 1501) * SIZE,
        hash01(index, 2, 1501) * SIZE,
        hash01(index, 3, 1501),
    )
    for index in range(28)
]


def paint_buffer(face):
    buf = [0.0] * (SIZE * SIZE * 4)
    for y in range(SIZE):
        for x in range(SIZE):
            red, green, blue = face.sample(x + 0.5, y + 0.5)
            index = (y * SIZE + x) * 4
            buf[index] = red
            buf[index + 1] = green
            buf[index + 2] = blue
            buf[index + 3] = 1.0
    return buf


def seam_report(name, buf):
    edge = 0.0
    inside = 0.0
    for y in range(SIZE):
        left = y * SIZE * 4
        right = (y * SIZE + SIZE - 1) * 4
        edge = max(edge, abs(buf[left] - buf[right]) + abs(buf[left + 1] - buf[right + 1]) + abs(buf[left + 2] - buf[right + 2]))
        a = (y * SIZE + 40) * 4
        b = a + 4
        inside = max(inside, abs(buf[a] - buf[b]) + abs(buf[a + 1] - buf[b + 1]) + abs(buf[a + 2] - buf[b + 2]))
    for x in range(SIZE):
        bottom = x * 4
        top = ((SIZE - 1) * SIZE + x) * 4
        edge = max(edge, abs(buf[bottom] - buf[top]) + abs(buf[bottom + 1] - buf[top + 1]) + abs(buf[bottom + 2] - buf[top + 2]))
    print("BLOCK_FACE_SEAM", name, "EDGE", round(edge, 4), "INSIDE_STEP", round(inside, 4))
    if edge > max(0.45, inside * 1.35):
        print("BLOCK_FACE_SEAM_WARN", name, "edge step is harsher than the interior")


def save_png(path, width, height, buf):
    image = bpy.data.images.new(os.path.basename(path), width, height, alpha=False, float_buffer=False)
    image.pixels.foreach_set(buf)
    image.filepath_raw = path
    image.file_format = "PNG"
    image.save()
    bpy.data.images.remove(image)


def tile_buffer(buf):
    tiled = [0.0] * (SIZE * 2 * SIZE * 2 * 4)
    span = SIZE * 2
    for y in range(SIZE * 2):
        sy = y % SIZE
        for x in range(SIZE * 2):
            sx = x % SIZE
            src = (sy * SIZE + sx) * 4
            dst = (y * span + x) * 4
            tiled[dst:dst + 4] = buf[src:src + 4]
    return tiled


def wipe_art():
    for obj in list(bpy.data.objects):
        if obj.type in {"CAMERA", "LIGHT"}:
            continue
        mesh = obj.data
        bpy.data.objects.remove(obj, do_unlink=True)
        if mesh is not None and mesh.users == 0:
            bpy.data.meshes.remove(mesh)
    for material in list(bpy.data.materials):
        bpy.data.materials.remove(material)
    for image in list(bpy.data.images):
        if image.name == "Render Result":
            continue
        bpy.data.images.remove(image)


def save_blend(folder, name, png_path):
    wipe_art()
    bpy.ops.mesh.primitive_plane_add(size=1.0, location=(0.0, 0.0, 0.0))
    face = bpy.context.active_object
    face.name = name + "_face"
    image = bpy.data.images.load(png_path, check_existing=False)
    image.name = name
    image.colorspace_settings.name = "sRGB"
    image.pack()
    material = bpy.data.materials.new(name)
    material.use_nodes = True
    nodes = material.node_tree.nodes
    links = material.node_tree.links
    surface = nodes.get("Principled BSDF")
    surface.inputs["Roughness"].default_value = 1.0
    if "Specular IOR Level" in surface.inputs:
        surface.inputs["Specular IOR Level"].default_value = 0.0
    texture = nodes.new("ShaderNodeTexImage")
    texture.image = image
    texture.location = (-320, 300)
    links.new(texture.outputs["Color"], surface.inputs["Base Color"])
    nodes.active = texture
    face.data.materials.append(material)
    camera = bpy.data.objects.get("Camera")
    camera.location = (0.0, 0.0, 2.0)
    camera.rotation_euler = (0.0, 0.0, 0.0)
    camera.data.type = "ORTHO"
    camera.data.ortho_scale = 1.15
    blend_path = os.path.join(folder, name + ".blend")
    if os.path.isfile(blend_path):
        old_path = blend_path + ".old"
        if os.path.isfile(old_path):
            os.remove(old_path)
        os.replace(blend_path, old_path)
    bpy.ops.wm.save_as_mainfile(filepath=blend_path)
    print("BLOCK_BLEND", blend_path)


def load_png(path):
    image = bpy.data.images.load(path, check_existing=False)
    buf = [0.0] * (image.size[0] * image.size[1] * 4)
    image.pixels.foreach_get(buf)
    bpy.data.images.remove(image)
    return buf


def write_sheet(order):
    cols = 5
    rows = 3
    gap = 6
    width = cols * SIZE + (cols - 1) * gap
    height = rows * SIZE + (rows - 1) * gap
    sheet = [0.08, 0.08, 0.09, 1.0] * (width * height)
    for index, buf in enumerate(order):
        col = index % cols
        row = index // cols
        origin_x = col * (SIZE + gap)
        origin_y = row * (SIZE + gap)
        for y in range(SIZE):
            src = y * SIZE * 4
            dst = ((origin_y + y) * width + origin_x) * 4
            sheet[dst:dst + SIZE * 4] = buf[src:src + SIZE * 4]
    save_png(SHEET_PATH, width, height, sheet)
    print("BLOCK_SHEET", SHEET_PATH)


def main():
    bpy.context.preferences.filepaths.save_version = 0
    sheet = []
    if os.path.isfile(REGOLITH_PNG):
        sheet.append(load_png(REGOLITH_PNG))
        print("BLOCK_KEEP", "regolith")
    else:
        print("BLOCK_FACE_MISSING", REGOLITH_PNG)
    for face in build_faces():
        folder = os.path.join(ROOT, face.name, "raw")
        os.makedirs(folder, exist_ok=True)
        buf = paint_buffer(face)
        seam_report(face.name, buf)
        png_path = os.path.join(folder, face.name + ".png")
        save_png(png_path, SIZE, SIZE, buf)
        save_png(os.path.join(folder, face.name + "_tiled.png"), SIZE * 2, SIZE * 2, tile_buffer(buf))
        save_blend(folder, face.name, png_path)
        sheet.append(buf)
        print("BLOCK_FACE", png_path)
    write_sheet(sheet)


if __name__ == "__main__":
    main()
