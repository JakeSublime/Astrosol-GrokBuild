"""256 regolith face. Edges wrap, so neighboring blocks continue the same dust."""
import math
import os

import bpy

RAW = r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)\temp\_asset-dump\voxels\regolith\raw"
SIZE = 256
PATH = os.path.join(RAW, "regolith.png")
TILED_PATH = os.path.join(RAW, "regolith_tiled.png")
BASE = (0.55, 0.52, 0.48)


def hash01(ix, iy, seed):
    n = (ix * 374761393 + iy * 668265263 + seed * 1442695041) & 0xFFFFFFFF
    n = (n ^ (n >> 13)) * 1274126177 & 0xFFFFFFFF
    return (n & 0xFFFFFF) / float(0xFFFFFF)


def smooth(t):
    return t * t * (3.0 - 2.0 * t)


def value_noise(x, y, period, seed):
    """Value noise whose period divides the tile, so it wraps."""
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


def craters():
    made = []
    # Many sizes, largest first so smaller pits can sit in the rims.
    bands = (
        (6, 14.0, 12.0, 0.92, 30),
        (12, 7.0, 5.0, 0.88, 31),
        (26, 3.6, 2.4, 0.84, 32),
        (36, 1.6, 1.2, 0.8, 33),
    )
    for count, radius, spread, depth, seed in bands:
        for index in range(count):
            made.append((
                hash01(index, 1, seed) * SIZE,
                hash01(index, 2, seed) * SIZE,
                radius + hash01(index, 3, seed) * spread,
                depth,
            ))
    made.sort(key=lambda item: item[2], reverse=True)
    return made


CRATERS = craters()
CELL = 32
_GRID = {}
for _cx, _cy, _radius, _depth in CRATERS:
    _reach = _radius * 1.45
    _x0 = int(math.floor((_cx - _reach) / CELL))
    _x1 = int(math.floor((_cx + _reach) / CELL))
    _y0 = int(math.floor((_cy - _reach) / CELL))
    _y1 = int(math.floor((_cy + _reach) / CELL))
    for _gx in range(_x0, _x1 + 1):
        for _gy in range(_y0, _y1 + 1):
            _GRID.setdefault((_gx % (SIZE // CELL), _gy % (SIZE // CELL)), []).append(
                (_cx, _cy, _radius, _depth)
            )


def stones():
    made = []
    for index in range(6):
        made.append((
            hash01(index, 1, 70) * SIZE,
            hash01(index, 2, 70) * SIZE,
            hash01(index, 3, 70) * math.tau,
            7.0 + hash01(index, 4, 70) * 7.0,
            4.2 + hash01(index, 5, 70) * 4.0,
            0.70 + hash01(index, 6, 70) * 0.22,
        ))
    for index in range(40):
        made.append((
            hash01(index, 1, 71) * SIZE,
            hash01(index, 2, 71) * SIZE,
            hash01(index, 3, 71) * math.tau,
            1.5 + hash01(index, 4, 71) * 2.4,
            1.1 + hash01(index, 5, 71) * 1.6,
            0.76 + hash01(index, 6, 71) * 0.32,
        ))
    return made


STONES = stones()
_ROCKS = {}
for _sx, _sy, _angle, _rx, _ry, _tone in STONES:
    _reach = max(_rx, _ry) * 1.35
    _x0 = int(math.floor((_sx - _reach) / CELL))
    _x1 = int(math.floor((_sx + _reach) / CELL))
    _y0 = int(math.floor((_sy - _reach) / CELL))
    _y1 = int(math.floor((_sy + _reach) / CELL))
    for _gx in range(_x0, _x1 + 1):
        for _gy in range(_y0, _y1 + 1):
            _ROCKS.setdefault((_gx % (SIZE // CELL), _gy % (SIZE // CELL)), []).append(
                (_sx, _sy, _angle, _rx, _ry, _tone)
            )


def wrap_delta(delta):
    if delta > SIZE * 0.5:
        return delta - SIZE
    if delta < -SIZE * 0.5:
        return delta + SIZE
    return delta


def shade_at(x, y):
    fine = value_noise(x * (48.0 / SIZE), y * (48.0 / SIZE), 48, 5)
    grit = value_noise(x * (128.0 / SIZE), y * (128.0 / SIZE), 128, 8)
    grain = value_noise(x, y, SIZE, 11)
    shade = 0.86 + fine * 0.12 + grit * 0.1 + (grain - 0.5) * 0.16
    px = x + 0.5
    py = y + 0.5
    cell = (int(px // CELL) % (SIZE // CELL), int(py // CELL) % (SIZE // CELL))
    seen = _GRID.get(cell, ())
    for cx, cy, radius, depth in seen:
        dx = wrap_delta(px - cx)
        dy = wrap_delta(py - cy)
        dist = math.hypot(dx, dy)
        wobble = 0.86 + 0.22 * value_noise(px * (40.0 / SIZE) + cx, py * (40.0 / SIZE) + cy, 40, 17)
        outer = radius * 1.2 * wobble
        if dist >= outer:
            continue
        rough = (value_noise(px + cx, py + cy, SIZE, 44) - 0.5) * 0.16
        bowl = radius * 0.7
        if dist < bowl:
            t = dist / bowl
            floor = 0.34 + 0.36 * (t ** 1.05) + rough
            shade *= 1.0 - depth * (1.0 - floor)
        else:
            t = (dist - bowl) / max(outer - bowl, 0.001)
            rim = math.sin(min(1.0, max(0.0, t)) * math.pi)
            shade *= 1.0 + (0.28 * depth * rim) + rough * 0.35
    for cx, cy, angle, rx, ry, tone in _ROCKS.get(cell, ()):
        dx = wrap_delta(px - cx)
        dy = wrap_delta(py - cy)
        cosine = math.cos(angle)
        sine = math.sin(angle)
        local_x = (dx * cosine + dy * sine) / rx
        local_y = (-dx * sine + dy * cosine) / ry
        dist = math.hypot(local_x, local_y)
        if dist >= 1.12:
            continue
        if dist < 0.94:
            light = 0.78 + 0.34 * max(-1.0, min(1.0, (-local_x - local_y) * 0.65))
            speck = 0.9 + 0.18 * value_noise(px + cx, py + cy, SIZE, 80)
            shade = tone * light * speck * (0.62 + 0.38 * shade)
        else:
            shade *= 0.84
    warm = (value_noise(x * (8.0 / SIZE), y * (8.0 / SIZE), 8, 21) - 0.5) * 0.025
    return (
        min(1.0, max(0.0, BASE[0] * shade + warm)),
        min(1.0, max(0.0, BASE[1] * shade)),
        min(1.0, max(0.0, BASE[2] * shade - warm * 0.4)),
    )


def write_image(path, width, height, samples):
    image = bpy.data.images.new("regolith", width, height, alpha=False, float_buffer=False)
    pixels = [0.0] * (width * height * 4)
    for y in range(height):
        for x in range(width):
            red, green, blue = samples(x, y)
            index = (y * width + x) * 4
            pixels[index] = red
            pixels[index + 1] = green
            pixels[index + 2] = blue
            pixels[index + 3] = 1.0
    image.pixels.foreach_set(pixels)
    image.filepath_raw = path
    image.file_format = "PNG"
    image.save()
    return pixels


def seam_report(samples):
    edge = 0.0
    inside = 0.0
    count = 0
    for y in range(SIZE):
        left = samples(0, y)
        right = samples(SIZE - 1, y)
        edge = max(edge, abs(left[0] - right[0]) + abs(left[1] - right[1]) + abs(left[2] - right[2]))
        a = samples(40, y)
        b = samples(41, y)
        inside = max(inside, abs(a[0] - b[0]) + abs(a[1] - b[1]) + abs(a[2] - b[2]))
        count += 1
    for x in range(SIZE):
        bottom = samples(x, 0)
        top = samples(x, SIZE - 1)
        edge = max(edge, abs(bottom[0] - top[0]) + abs(bottom[1] - top[1]) + abs(bottom[2] - top[2]))
    print("SEAM_MAX", round(edge, 4), "INSIDE_STEP_MAX", round(inside, 4), "ROWS", count)


def main():
    bpy.context.preferences.filepaths.save_version = 0
    os.makedirs(RAW, exist_ok=True)
    seam_report(shade_at)
    write_image(PATH, SIZE, SIZE, shade_at)

    def tiled(x, y):
        return shade_at(x % SIZE, y % SIZE)

    write_image(TILED_PATH, SIZE * 2, SIZE * 2, tiled)
    print("REGOLITH", PATH)
    print("REGOLITH_TILED", TILED_PATH)


if __name__ == "__main__":
    main()
