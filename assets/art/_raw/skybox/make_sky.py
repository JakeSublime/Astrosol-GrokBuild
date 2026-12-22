"""Flat sun, flat gas giant, and an equirectangular star sphere.

The sun and the giant are pictures, not wrapped spheres, so a texture seam
cannot appear. Stars are still drawn by direction, then stored as an
8192 by 4096 equirectangular map, so a pole stays a point. This script does
not touch the game.
"""
import math
import os
import shutil

import bpy
import numpy as np

ROOT = r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)\temp\_asset-dump\skybox"
ASSETS = r"C:\Users\Jacob\.grok\agent-host-daemon\projects\C-Users-Jacob-Desktop-GitHub-Projects-Astrosol-GrokBuild\assets"
STAR_W = 8192
STAR_H = 4096


def folder(name):
    raw = os.path.join(ROOT, name, "raw")
    finished = os.path.join(ROOT, name, "finished")
    os.makedirs(raw, exist_ok=True)
    os.makedirs(finished, exist_ok=True)
    return raw, finished


def hash01(index, seed):
    n = (index * 374761393 + seed * 668265263) & 0xFFFFFFFF
    n = (n ^ (n >> 13)) * 1274126177 & 0xFFFFFFFF
    return (n & 0xFFFFFF) / float(0xFFFFFF)


def load_array(path):
    image = bpy.data.images.load(path, check_existing=False)
    width, height = image.size
    buf = np.empty(width * height * 4, dtype=np.float32)
    image.pixels.foreach_get(buf)
    bpy.data.images.remove(image)
    return buf.reshape((height, width, 4))


def save_png(path, arr):
    height, width, channels = arr.shape
    image = bpy.data.images.new(os.path.basename(path), width, height, alpha=(channels == 4), float_buffer=True)
    image.colorspace_settings.name = "sRGB"
    flat = np.ascontiguousarray(arr, dtype=np.float32)
    if channels == 3:
        alpha = np.ones((height, width, 1), dtype=np.float32)
        flat = np.concatenate((flat, alpha), axis=2)
    image.pixels.foreach_set(flat.ravel())
    image.filepath_raw = path
    image.file_format = "PNG"
    image.save()
    bpy.data.images.remove(image)
    print("SKY_PNG", path)


def copy_ref(src_name, dest_dir):
    src = os.path.join(ASSETS, src_name)
    if os.path.isfile(src):
        shutil.copyfile(src, os.path.join(dest_dir, src_name))
    else:
        print("SKY_MISSING", src)


def luminance(rgb):
    return rgb[:, :, 0] * 0.2126 + rgb[:, :, 1] * 0.7152 + rgb[:, :, 2] * 0.0722


def over(dst, rgb, alpha):
    alpha = np.clip(alpha, 0.0, 1.0)
    src_a = alpha[..., None]
    dst_a = dst[:, :, 3][..., None]
    out_a = src_a + dst_a * (1.0 - src_a)
    out_rgb = src_a * rgb + dst[:, :, :3] * dst_a * (1.0 - src_a)
    safe = np.maximum(out_a, 1e-6)
    dst[:, :, :3] = out_rgb / safe
    dst[:, :, 3] = out_a[:, :, 0]


def bilinear(image, x, y):
    height, width, _channels = image.shape
    x0 = np.floor(x).astype(np.int32)
    y0 = np.floor(y).astype(np.int32)
    wx = (x - x0)[..., None]
    wy = (y - y0)[..., None]
    valid = (x0 >= 0) & (y0 >= 0) & (x0 + 1 < width) & (y0 + 1 < height)
    x0c = np.clip(x0, 0, width - 1)
    x1c = np.clip(x0 + 1, 0, width - 1)
    y0c = np.clip(y0, 0, height - 1)
    y1c = np.clip(y0 + 1, 0, height - 1)
    top = image[y0c, x0c] * (1.0 - wx) + image[y0c, x1c] * wx
    bot = image[y1c, x0c] * (1.0 - wx) + image[y1c, x1c] * wx
    out = top * (1.0 - wy) + bot * wy
    return out * valid[..., None].astype(np.float32)


def radial_profile(lum, cx, cy, samples=240):
    height, width = lum.shape
    yy, xx = np.mgrid[0:height, 0:width]
    radius = np.hypot(xx - cx, yy - cy)
    limit = float(min(cx, cy, width - 1 - cx, height - 1 - cy))
    edges = np.linspace(0.0, max(limit, 1.0), samples + 1)
    profile = np.zeros(samples, dtype=np.float32)
    for index in range(samples):
        mask = (radius >= edges[index]) & (radius < edges[index + 1])
        if np.any(mask):
            profile[index] = lum[mask].mean()
    centers = 0.5 * (edges[:-1] + edges[1:])
    return centers, profile


def bright_disc(rgb, threshold):
    lum = luminance(rgb)
    mask = lum > threshold
    ys, xs = np.nonzero(mask)
    if len(xs) < 16:
        height, width = lum.shape
        return width * 0.5, height * 0.5, min(width, height) * 0.35
    cx = float(xs.mean())
    cy = float(ys.mean())
    dist = np.hypot(xs - cx, ys - cy)
    return cx, cy, float(np.percentile(dist, 99.2))


def match_chroma(source, source_weight, target, target_weight, amount=0.72):
    """Keep the corona's brightness, and move its hue toward the disc."""
    def weighted(rgb, weight):
        total = float(weight.sum()) + 1e-6
        return (rgb * weight[..., None]).sum(axis=(0, 1)) / total

    source_mean = weighted(source, source_weight)
    target_mean = weighted(target, target_weight)
    source_chroma = source_mean / max(float(source_mean.sum()), 1e-6)
    target_chroma = target_mean / max(float(target_mean.sum()), 1e-6)
    chroma = (1.0 - amount) * source_chroma + amount * target_chroma
    chroma = chroma / max(float(chroma.sum()), 1e-6)
    coeff = np.array((0.2126, 0.7152, 0.0722), dtype=np.float32)
    scale = luminance(source) / max(float(np.dot(coeff, chroma)), 1e-6)
    print("SKY_HUE", "corona", source_mean, "disc", target_mean, "chroma", chroma)
    return np.clip(chroma.reshape((1, 1, 3)) * scale[..., None], 0.0, 1.0)


def direction_grid(width, height):
    x = (np.arange(width) + 0.5) / width
    y = (np.arange(height) + 0.5) / height
    lon = (x * 2.0 * math.pi - math.pi)[None, :]
    lat = (y * math.pi - math.pi / 2.0)[:, None]
    cos_lat = np.cos(lat)
    return np.stack((
        np.broadcast_to(cos_lat * np.cos(lon), (height, width)),
        np.broadcast_to(np.sin(lat), (height, width)),
        np.broadcast_to(cos_lat * np.sin(lon), (height, width)),
    ), axis=2).astype(np.float32)


def splat_star(buf, lon, lat, core, halo, color, gain):
    height, width, _channels = buf.shape
    cx = int(((lon + math.pi) / (2.0 * math.pi)) * width) % width
    cy = int(((lat + math.pi / 2.0) / math.pi) * height)
    cy = max(0, min(height - 1, cy))
    reach = int(halo * height / math.pi) + 2
    y0 = max(0, cy - reach)
    y1 = min(height, cy + reach + 1)
    x_reach = int(reach / max(0.2, math.cos(lat))) + 2
    if abs(lat) > 1.35:
        xs = range(width)
    else:
        xs = [(cx + dx) % width for dx in range(-x_reach, x_reach + 1)]
    forward = (
        math.cos(lat) * math.cos(lon),
        math.sin(lat),
        math.cos(lat) * math.sin(lon),
    )
    for y in range(y0, y1):
        plat = (y + 0.5) / height * math.pi - math.pi / 2.0
        cos_lat = math.cos(plat)
        sin_lat = math.sin(plat)
        for x in xs:
            plon = (x + 0.5) / width * 2.0 * math.pi - math.pi
            dot = (
                forward[0] * cos_lat * math.cos(plon)
                + forward[1] * sin_lat
                + forward[2] * cos_lat * math.sin(plon)
            )
            ang = math.acos(max(-1.0, min(1.0, dot)))
            if ang >= halo:
                continue
            core_t = max(0.0, 1.0 - ang / max(core, 1e-5))
            halo_t = 1.0 - ang / halo
            amount = gain * (core_t ** 2 + 0.28 * halo_t ** 2)
            buf[y, x, 0] += color[0] * amount
            buf[y, x, 1] += color[1] * amount
            buf[y, x, 2] += color[2] * amount


def paste_sprite(buf, dirs, image, forward, angular_width, angular_height, gain):
    forward = np.array(forward, dtype=np.float32)
    forward /= np.linalg.norm(forward)
    helper = np.array((0.0, 1.0, 0.0), dtype=np.float32)
    if abs(float(np.dot(forward, helper))) > 0.9:
        helper = np.array((1.0, 0.0, 0.0), dtype=np.float32)
    right = np.cross(helper, forward)
    right /= np.linalg.norm(right)
    up = np.cross(forward, right)
    x = dirs @ right
    y = dirs @ up
    z = dirs @ forward
    lx = np.arctan2(x, np.maximum(z, 1e-4))
    ly = np.arctan2(y, np.maximum(z, 1e-4))
    u = lx / angular_width + 0.5
    v = ly / angular_height + 0.5
    mask = (z > 0.0) & (u >= 0.0) & (u < 1.0) & (v >= 0.0) & (v < 1.0)
    ih, iw, _channels = image.shape
    ui = np.clip((u * (iw - 1)).astype(np.int32), 0, iw - 1)
    vi = np.clip((v * (ih - 1)).astype(np.int32), 0, ih - 1)
    sampled = image[vi, ui, :3]
    bright = sampled.max(axis=2)
    keep = mask & (bright > 0.025)
    buf[:, :, :3] += sampled * (keep.astype(np.float32) * gain)[:, :, None]


def build_starfield():
    raw, finished = folder("starry sky")
    for name in (
        "galaxy_band_ref.jpg",
        "galaxy_topdown_ref.jpg",
        "galaxy_inclined_ref.jpg",
        "galaxy_tiny_oval_ref.jpg",
        "galaxy_tiny_streak_ref.jpg",
    ):
        copy_ref(name, raw)
    buf = np.zeros((STAR_H, STAR_W, 4), dtype=np.float32)
    buf[:, :, 0] = 0.004
    buf[:, :, 1] = 0.005
    buf[:, :, 2] = 0.010
    buf[:, :, 3] = 1.0
    palette = (
        (0.82, 0.88, 1.0),
        (1.0, 0.97, 0.92),
        (1.0, 0.86, 0.62),
        (1.0, 0.72, 0.55),
    )
    bands = (
        (5200, 0.00055, 0.0016, 0.55, 11),
        (900, 0.0011, 0.0032, 1.1, 12),
        (90, 0.0018, 0.0065, 1.8, 13),
        (14, 0.0026, 0.011, 2.4, 14),
    )
    for count, core, halo, gain, seed in bands:
        for index in range(count):
            z = hash01(index, seed) * 2.0 - 1.0
            lon = hash01(index, seed + 20) * math.tau - math.pi
            lat = math.asin(max(-1.0, min(1.0, z)))
            color = palette[int(hash01(index, seed + 30) * len(palette)) % len(palette)]
            strength = gain * (0.45 + hash01(index, seed + 40))
            splat_star(buf, lon, lat, core, halo, color, strength)
    dirs = direction_grid(STAR_W, STAR_H)
    # Spread across the sphere. The old pair sat next to each other.
    galaxies = (
        ("galaxy_band_ref.jpg", (0.20, 0.12, 0.97), 1.15, 0.46, 0.85),
        ("galaxy_topdown_ref.jpg", (-0.88, 0.10, -0.42), 0.62, 0.62, 0.9),
        ("galaxy_inclined_ref.jpg", (0.42, -0.78, -0.36), 0.55, 0.50, 0.9),
        ("galaxy_tiny_oval_ref.jpg", (-0.28, 0.88, 0.30), 0.22, 0.22, 0.85),
        ("galaxy_tiny_streak_ref.jpg", (0.72, 0.28, -0.62), 0.20, 0.10, 0.8),
    )
    for name, forward, width, height, gain in galaxies:
        path = os.path.join(ASSETS, name)
        if not os.path.isfile(path):
            print("SKY_MISSING", path)
            continue
        paste_sprite(buf, dirs, load_array(path), forward, width, height, gain)
        print("SKY_GALAXY", name, forward)
    np.clip(buf, 0.0, 1.0, out=buf)
    path = os.path.join(finished, "starfield.png")
    save_png(path, buf)
    shutil.copyfile(path, os.path.join(raw, "starfield.png"))
    return path, galaxies[0][1]


def look_at(camera, target):
    direction = target - camera.location
    camera.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()


def mathutils_vector(values):
    from mathutils import Vector
    return Vector(values)


def render_still(path, width, height, transparent=True):
    scene = bpy.context.scene
    scene.render.resolution_x = width
    scene.render.resolution_y = height
    scene.render.filepath = path
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.film_transparent = transparent
    scene.view_settings.view_transform = "Standard"
    bpy.ops.render.render(write_still=True)
    print("SKY_RENDER", path)


def save_blend(path):
    if os.path.isfile(path):
        old = path + ".old"
        if os.path.isfile(old):
            os.remove(old)
        os.replace(path, old)
    bpy.ops.wm.save_as_mainfile(filepath=path)
    print("SKY_BLEND", path)


def kill_lamp():
    lamp = bpy.data.objects.get("Light")
    if lamp is not None:
        bpy.data.objects.remove(lamp, do_unlink=True)


def use_eevee():
    scene = bpy.context.scene
    for engine in ("BLENDER_EEVEE_NEXT", "BLENDER_EEVEE"):
        try:
            scene.render.engine = engine
            return engine
        except TypeError:
            continue
    return scene.render.engine


def add_image(path, name):
    image = bpy.data.images.load(path, check_existing=False)
    image.name = name
    image.colorspace_settings.name = "sRGB"
    image.pack()
    return image


def project_sky(buf, forward, fov_degrees, out_w, out_h):
    """A perspective view of the equirectangular map. Poles stay round."""
    forward = np.array(forward, dtype=np.float32)
    forward /= np.linalg.norm(forward)
    hint = np.array((0.0, 1.0, 0.0), dtype=np.float32)
    if abs(float(np.dot(forward, hint))) > 0.9:
        hint = np.array((1.0, 0.0, 0.0), dtype=np.float32)
    right = np.cross(hint, forward)
    right /= np.linalg.norm(right)
    up = np.cross(forward, right)
    span = math.tan(math.radians(fov_degrees) * 0.5)
    xs = np.linspace(-span, span, out_w, dtype=np.float32) * (out_w / float(out_h))
    ys = np.linspace(-span, span, out_h, dtype=np.float32)
    xx, yy = np.meshgrid(xs, ys)
    rays = forward.reshape((1, 1, 3)) + right.reshape((1, 1, 3)) * xx[:, :, None]
    rays = rays + up.reshape((1, 1, 3)) * yy[:, :, None]
    rays /= np.linalg.norm(rays, axis=2, keepdims=True)
    lon = np.arctan2(rays[:, :, 2], rays[:, :, 0])
    lat = np.arcsin(np.clip(rays[:, :, 1], -1.0, 1.0))
    height, width, _channels = buf.shape
    sample_x = (lon + math.pi) / (2.0 * math.pi) * (width - 1)
    sample_y = (lat + math.pi / 2.0) / math.pi * (height - 1)
    color = bilinear(buf[:, :, :3], sample_x, sample_y)
    out = np.zeros((out_h, out_w, 4), dtype=np.float32)
    out[:, :, :3] = color
    out[:, :, 3] = 1.0
    return out


def preview_starfield(image_path, raw, sky_direction):
    # Drawn from the map itself. A world-texture render was sampling black.
    view = project_sky(load_array(image_path), sky_direction, 70.0, 1600, 900)
    preview = os.path.join(raw, "starfield_preview.png")
    save_png(preview, view)
    shutil.copyfile(preview, os.path.join(os.path.dirname(raw), "finished", "starfield_preview.png"))


def crop_square(image, cx, cy, radius, pad):
    height, width, _channels = image.shape
    half = int(math.ceil(radius + pad))
    x0 = max(0, int(cx) - half)
    y0 = max(0, int(cy) - half)
    x1 = min(width, int(cx) + half)
    y1 = min(height, int(cy) + half)
    side = min(x1 - x0, y1 - y0)
    return image[y0:y0 + side, x0:x0 + side].copy(), side * 0.5, side * 0.5


def build_sun():
    raw, finished = folder("sun")
    copy_ref("sun_disc_ref.jpg", raw)
    copy_ref("sun_corona_gold_ref.jpg", raw)
    for name in ("sun_frame_030.png", "sun_frame_070.png", "sun_frame_110.png"):
        path = os.path.join(raw, name)
        if os.path.isfile(path):
            os.remove(path)
    disc = load_array(os.path.join(ASSETS, "sun_disc_ref.jpg"))
    corona = load_array(os.path.join(ASSETS, "sun_corona_gold_ref.jpg"))
    disc_rgb = disc[:, :, :3]
    corona_rgb = corona[:, :, :3]
    dx, dy, disc_radius = bright_disc(disc_rgb, 0.18)
    disc_crop, disc_cx, disc_cy = crop_square(disc, dx, dy, disc_radius, 4.0)
    disc_alpha = circular_mask(disc_crop.shape[0], disc_crop.shape[1], disc_cx, disc_cy, disc_radius * 0.985, 2.0)
    corona_lum = luminance(corona_rgb)
    hole = corona_rim_radius(corona_lum)
    corona_alpha = np.clip((corona_lum - 0.008) / 0.04, 0.0, 1.0)
    corona_alpha = soften(corona_alpha, 2)
    height, width = corona_lum.shape
    yy, xx = np.mgrid[0:height, 0:width]
    outer = np.hypot(xx - (width - 1) * 0.5, yy - (height - 1) * 0.5)
    limit = min(width, height) * 0.48
    corona_alpha *= np.clip((limit - outer) / (limit * 0.18), 0.0, 1.0)
    # Pull the corona's gold onto the disc's gold. Brightness stays its own.
    matched = match_chroma(corona_rgb, corona_alpha, disc_crop[:, :, :3], disc_alpha)
    canvas_side = corona.shape[0]
    canvas = np.zeros((canvas_side, canvas_side, 4), dtype=np.float32)
    # Corona may not be square. Fit it centered.
    corona_fit = fit_center(np.dstack((matched, corona_alpha)), canvas_side)
    over(canvas, corona_fit[:, :, :3], corona_fit[:, :, 3])
    # Cover the hole with the disc, a hair larger than the hole so no gap shows.
    # Past the bright rim, so the black hole is covered and no gap remains.
    disc_side = int(round(hole * 2.12))
    disc_side = max(8, min(disc_side, canvas_side - 2))
    disc_resized = resize_image(np.dstack((disc_crop[:, :, :3], disc_alpha)), disc_side, disc_side)
    place_center(canvas, disc_resized)
    surface_path = os.path.join(finished, "sun_surface.png")
    corona_path = os.path.join(finished, "sun_corona.png")
    preview_path = os.path.join(finished, "sun_preview.png")
    save_png(surface_path, np.dstack((disc_crop[:, :, :3], disc_alpha)))
    save_png(corona_path, np.dstack((matched, corona_alpha)))
    save_png(preview_path, canvas)
    for path in (surface_path, corona_path, preview_path):
        shutil.copyfile(path, os.path.join(raw, os.path.basename(path)))
    pack_images(os.path.join(raw, "sun.blend"), (
        (surface_path, "sun_surface"),
        (corona_path, "sun_corona"),
        (preview_path, "sun_preview"),
    ))


def corona_rim_radius(lum):
    """Radius of the bright inner rim, so the disc can cover the black hole."""
    height, width = lum.shape
    cx = (width - 1) * 0.5
    cy = (height - 1) * 0.5
    centers, profile = radial_profile(lum, cx, cy, samples=360)
    inner = profile[: len(profile) // 2]
    if inner.max() <= 0.0:
        return min(width, height) * 0.22
    return float(centers[int(np.argmax(inner))])


def soften(alpha, radius=2):
    total = np.zeros_like(alpha)
    for dy in range(-radius, radius + 1):
        for dx in range(-radius, radius + 1):
            total += np.roll(np.roll(alpha, dy, axis=0), dx, axis=1)
    return total / float((radius * 2 + 1) ** 2)


def circular_mask(height, width, cx, cy, radius, feather):
    yy, xx = np.mgrid[0:height, 0:width]
    dist = np.hypot(xx - cx, yy - cy)
    return np.clip((radius - dist) / max(feather, 0.5), 0.0, 1.0).astype(np.float32)


def fit_center(image, side):
    out = np.zeros((side, side, image.shape[2]), dtype=np.float32)
    height, width, _channels = image.shape
    scale = side / max(height, width)
    new_w = max(1, int(round(width * scale)))
    new_h = max(1, int(round(height * scale)))
    resized = resize_image(image, new_w, new_h)
    x0 = (side - new_w) // 2
    y0 = (side - new_h) // 2
    out[y0:y0 + new_h, x0:x0 + new_w] = resized
    return out


def place_center(canvas, image):
    height, width, _channels = image.shape
    y0 = (canvas.shape[0] - height) // 2
    x0 = (canvas.shape[1] - width) // 2
    patch = canvas[y0:y0 + height, x0:x0 + width]
    over(patch, image[:, :, :3], image[:, :, 3])
    canvas[y0:y0 + height, x0:x0 + width] = patch


def resize_image(arr, width, height):
    image = bpy.data.images.new("resize", arr.shape[1], arr.shape[0], alpha=True, float_buffer=True)
    flat = arr
    if arr.shape[2] == 3:
        flat = np.concatenate((arr, np.ones(arr.shape[:2] + (1,), dtype=np.float32)), axis=2)
    image.pixels.foreach_set(np.ascontiguousarray(flat, dtype=np.float32).ravel())
    image.scale(width, height)
    buf = np.empty(width * height * 4, dtype=np.float32)
    image.pixels.foreach_get(buf)
    bpy.data.images.remove(image)
    return buf.reshape((height, width, 4))


def ring_radii(lum, cx, cy):
    centers, profile = radial_profile(lum, cx, cy)
    lit = profile > 0.045
    if not np.any(lit):
        return min(lum.shape) * 0.2, min(lum.shape) * 0.4
    indexes = np.nonzero(lit)[0]
    return float(centers[indexes[0]]), float(centers[indexes[-1]])


def build_giant():
    raw, finished = folder("gas giant")
    copy_ref("giant_disc_ref.jpg", raw)
    copy_ref("rings_tan_ref.jpg", raw)
    planet = load_array(os.path.join(ASSETS, "giant_disc_ref.jpg"))
    rings = load_array(os.path.join(ASSETS, "rings_tan_ref.jpg"))
    px, py, planet_radius = bright_disc(planet[:, :, :3], 0.05)
    planet_crop, planet_cx, planet_cy = crop_square(planet, px, py, planet_radius, 3.0)
    planet_alpha = circular_mask(
        planet_crop.shape[0], planet_crop.shape[1], planet_cx, planet_cy, planet_radius * 0.992, 1.6,
    )
    ring_lum = luminance(rings[:, :, :3])
    rx, ry, _outer_guess = bright_disc(rings[:, :, :3], 0.04)
    inner, outer = ring_radii(ring_lum, rx, ry)
    ring_alpha = np.clip((ring_lum - 0.03) / 0.09, 0.0, 1.0)
    ring_alpha = soften(ring_alpha, 2)
    # Dusty tan ice. The preview stays faint; the layer file keeps the photo.
    ring_rgb = np.clip(rings[:, :, :3] * 0.72, 0.0, 1.0)
    faint = ring_alpha * 0.34
    # The planet sits in the hole. Squash the rings so they read as a tilted disc.
    planet_draw = int(round(planet_radius * 2.0))
    hole_draw = planet_draw / 0.70
    sx = hole_draw / max(inner * 2.0, 1.0)
    sy = sx * 0.40
    outer_draw = outer * 2.0 * sx
    canvas_w = int(math.ceil(outer_draw * 1.15))
    canvas_h = int(math.ceil(max(outer * 2.0 * sy, planet_draw) * 1.35))
    canvas_w += canvas_w % 2
    canvas_h += canvas_h % 2
    canvas = np.zeros((canvas_h, canvas_w, 4), dtype=np.float32)
    angle = math.radians(16.0)
    warped, _front = warp_rings(ring_rgb, faint, canvas_h, canvas_w, sx, sy, angle)
    over(canvas, warped[:, :, :3], warped[:, :, 3])
    planet_rgba = resize_image(
        np.dstack((planet_crop[:, :, :3], planet_alpha)), planet_draw, planet_draw,
    )
    place_center(canvas, planet_rgba)
    # Only the near arc, and only where it crosses the disc. A full lower-half
    # redraw left a hard horizontal cut through the rings.
    yy, xx = np.mgrid[0:canvas_h, 0:canvas_w]
    cx = (canvas_w - 1) * 0.5
    cy = (canvas_h - 1) * 0.5
    planet_cover = np.clip((planet_draw * 0.5 - np.hypot(xx - cx, yy - cy)) / 2.0, 0.0, 1.0)
    # Buffer y grows upward, so the bottom of the picture is the near side.
    near = np.clip((cy - yy) / max(planet_draw * 0.5, 1.0), 0.0, 1.0)
    over(canvas, warped[:, :, :3], warped[:, :, 3] * planet_cover * near)
    disc_path = os.path.join(finished, "gas_giant_map.png")
    ring_path = os.path.join(finished, "gas_giant_rings.png")
    preview_path = os.path.join(finished, "gas_giant_preview.png")
    save_png(disc_path, np.dstack((planet_crop[:, :, :3], planet_alpha)))
    save_png(ring_path, np.dstack((rings[:, :, :3], np.clip(ring_alpha / 0.34, 0.0, 1.0))))
    save_png(preview_path, canvas)
    for path in (disc_path, ring_path, preview_path):
        shutil.copyfile(path, os.path.join(raw, os.path.basename(path)))
    pack_images(os.path.join(raw, "gas_giant.blend"), (
        (disc_path, "giant_disc"),
        (ring_path, "giant_rings"),
        (preview_path, "giant_preview"),
    ))


def warp_rings(rgb, alpha, out_h, out_w, sx, sy, angle):
    yy, xx = np.mgrid[0:out_h, 0:out_w]
    dx = xx - (out_w - 1) * 0.5
    dy = yy - (out_h - 1) * 0.5
    ca = math.cos(angle)
    sa = math.sin(angle)
    ux = dx * ca + dy * sa
    uy = -dx * sa + dy * ca
    sample_x = ux / max(sx, 1e-4) + (rgb.shape[1] - 1) * 0.5
    sample_y = uy / max(sy, 1e-4) + (rgb.shape[0] - 1) * 0.5
    color = bilinear(rgb, sample_x, sample_y)
    cover = bilinear(alpha[:, :, None], sample_x, sample_y)[:, :, 0]
    out = np.zeros((out_h, out_w, 4), dtype=np.float32)
    out[:, :, :3] = color
    out[:, :, 3] = cover
    return out, cover > 0.02


def pack_images(path, items):
    for obj in list(bpy.data.objects):
        if obj.type in {"CAMERA", "LIGHT"}:
            continue
        mesh = obj.data
        bpy.data.objects.remove(obj, do_unlink=True)
        if mesh is not None and getattr(mesh, "users", 0) == 0:
            bpy.data.meshes.remove(mesh)
    for image in list(bpy.data.images):
        if image.name == "Render Result":
            continue
        bpy.data.images.remove(image)
    for image_path, name in items:
        add_image(image_path, name)
    save_blend(path)


def main():
    bpy.context.preferences.filepaths.save_version = 0
    star_path, big_galaxy = build_starfield()
    preview_starfield(star_path, os.path.join(ROOT, "starry sky", "raw"), big_galaxy)
    build_sun()
    build_giant()
    print("SKY_DONE")


if __name__ == "__main__":
    main()
