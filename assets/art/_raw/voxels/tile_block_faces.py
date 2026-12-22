"""Turn the reference photos into 256 seamless block faces.

Broad light is flattened first, then the picture is scaled to 256, then the
seam is closed. Scaling after the seam fix was reopening the edge. Regolith is
graded back to the game gray-tan. The older painted regolith is kept beside it.
"""
import os
import shutil

import bpy
import numpy as np

ROOT = r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)\temp\_asset-dump\voxels"
ASSETS = r"C:\Users\Jacob\.grok\agent-host-daemon\projects\C-Users-Jacob-Desktop-GitHub-Projects-Astrosol-GrokBuild\assets"
REGOLITH_PNG = os.path.join(ROOT, "regolith", "finished", "regolith.png")
SHEET_PATH = os.path.join(ROOT, "block_faces.png")
SIZE = 256
WORK = 512

REGOLITH_MEAN = (0.55, 0.52, 0.48)

SOURCES = (
    ("regolith", "regolith_face_ref.jpg"),
    ("basalt", "basalt_face_ref.jpg"),
    ("gabbro", "gabbro_face_ref.jpg"),
    ("peridotite", "peridotite_face_ref.jpg"),
    ("bedrock", "bedrock_even_ref.jpg"),
    ("ice", "ice_face_ref.jpg"),
    ("iron_ore", "iron_ore_face_ref-2.jpg"),
    ("copper_ore", "copper_ore_face_ref-2.jpg"),
    ("bauxite", "bauxite_face_ref.jpg"),
    ("gold_ore", "gold_even_ref.jpg"),
    ("uraninite", "uraninite_face_ref.jpg"),
    ("ilmenite", "ilmenite_even_ref.jpg"),
    ("silica", "silica_face_ref.jpg"),
    ("nickel_ore", "nickel_ore_face_ref.jpg"),
    ("crystal", "crystal_face_ref.jpg"),
)


def load_array(path):
    image = bpy.data.images.load(path, check_existing=False)
    width, height = image.size
    buf = np.empty(width * height * 4, dtype=np.float32)
    image.pixels.foreach_get(buf)
    bpy.data.images.remove(image)
    return buf.reshape((height, width, 4))


def center_square(arr):
    height, width, _channels = arr.shape
    side = min(height, width)
    y0 = (height - side) // 2
    x0 = (width - side) // 2
    return np.ascontiguousarray(arr[y0:y0 + side, x0:x0 + side])


def resize(arr, side):
    image = bpy.data.images.new("resize", arr.shape[1], arr.shape[0], alpha=True, float_buffer=True)
    image.pixels.foreach_set(np.ascontiguousarray(arr, dtype=np.float32).ravel())
    image.scale(side, side)
    buf = np.empty(side * side * 4, dtype=np.float32)
    image.pixels.foreach_get(buf)
    bpy.data.images.remove(image)
    return buf.reshape((side, side, 4))


def make_seamless(arr):
    """Move the photo's outer edge to the middle and cover it with the center."""
    height, width, _channels = arr.shape
    rolled = np.roll(np.roll(arr, height // 2, axis=0), width // 2, axis=1)
    band = int(min(height, width) * 0.22)
    ys = np.abs(np.arange(height) - height // 2)[:, None]
    xs = np.abs(np.arange(width) - width // 2)[None, :]
    ax = np.clip(1.0 - xs / float(band), 0.0, 1.0)
    ay = np.clip(1.0 - ys / float(band), 0.0, 1.0)
    ax = ax * ax * (3.0 - 2.0 * ax)
    ay = ay * ay * (3.0 - 2.0 * ay)
    cover = np.maximum(ax, ay)[..., None]
    return rolled * (1.0 - cover) + arr * cover


def flatten_light(arr):
    """Remove a broad shadow so a repeated tile does not show a dark square."""
    rgb = arr[:, :, :3]
    low = resize(arr, 24)
    low = resize(low, arr.shape[0])
    mean = rgb.mean(axis=(0, 1), keepdims=True)
    out = arr.copy()
    out[:, :, :3] = np.clip(rgb - low[:, :, :3] + mean, 0.0, 1.0)
    return out


def equalize_edges(arr, margin):
    """Pull opposite edges together so the join is the same texel family."""
    out = arr.copy()
    height, width, _channels = out.shape
    for i in range(margin):
        t = 0.5 * (1.0 - i / float(margin)) ** 2
        left = out[:, i].copy()
        right = out[:, width - 1 - i].copy()
        out[:, i] = left * (1.0 - t) + right * t
        out[:, width - 1 - i] = right * (1.0 - t) + left * t
    for i in range(margin):
        t = 0.5 * (1.0 - i / float(margin)) ** 2
        top = out[i, :].copy()
        bottom = out[height - 1 - i, :].copy()
        out[i, :] = top * (1.0 - t) + bottom * t
        out[height - 1 - i, :] = bottom * (1.0 - t) + top * t
    return out


def match_mean(arr, target):
    rgb = arr[:, :, :3]
    mean = np.maximum(rgb.mean(axis=(0, 1)), 1e-4)
    scale = np.array(target, dtype=np.float32) / mean
    out = arr.copy()
    out[:, :, :3] = np.clip(rgb * scale, 0.0, 1.0)
    return out


def save_png(path, arr):
    height, width, _channels = arr.shape
    image = bpy.data.images.new(os.path.basename(path), width, height, alpha=False, float_buffer=True)
    image.colorspace_settings.name = "sRGB"
    image.pixels.foreach_set(np.ascontiguousarray(arr, dtype=np.float32).ravel())
    image.filepath_raw = path
    image.file_format = "PNG"
    image.save()
    bpy.data.images.remove(image)


def tile_buffer(arr):
    tiled = np.empty((SIZE * 2, SIZE * 2, 4), dtype=np.float32)
    tiled[:SIZE, :SIZE] = arr
    tiled[:SIZE, SIZE:] = arr
    tiled[SIZE:, :SIZE] = arr
    tiled[SIZE:, SIZE:] = arr
    return tiled


def seam_report(name, arr):
    rgb = arr[:, :, :3]
    inside_h = np.percentile(np.abs(rgb[:, 1:] - rgb[:, :-1]).sum(axis=2), 95)
    inside_v = np.percentile(np.abs(rgb[1:, :] - rgb[:-1, :]).sum(axis=2), 95)
    seam_h = np.percentile(np.abs(rgb[:, 0] - rgb[:, -1]).sum(axis=1), 95)
    seam_v = np.percentile(np.abs(rgb[0, :] - rgb[-1, :]).sum(axis=1), 95)
    inside = max(float(inside_h), float(inside_v))
    edge = max(float(seam_h), float(seam_v))
    print("BLOCK_FACE_SEAM", name, "EDGE", round(edge, 4), "INSIDE_P95", round(inside, 4))
    if edge > inside * 1.25:
        print("BLOCK_FACE_SEAM_WARN", name, "join is harsher than the rock itself")


def wipe_art():
    for obj in list(bpy.data.objects):
        if obj.type in {"CAMERA", "LIGHT"}:
            continue
        mesh = obj.data
        bpy.data.objects.remove(obj, do_unlink=True)
        if mesh is not None and getattr(mesh, "users", 0) == 0:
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


def write_sheet(order):
    cols = 5
    rows = 3
    gap = 6
    width = cols * SIZE + (cols - 1) * gap
    height = rows * SIZE + (rows - 1) * gap
    sheet = np.zeros((height, width, 4), dtype=np.float32)
    sheet[:, :, :3] = 0.08
    sheet[:, :, 3] = 1.0
    for index, arr in enumerate(order):
        col = index % cols
        row = index // cols
        x0 = col * (SIZE + gap)
        y0 = row * (SIZE + gap)
        sheet[y0:y0 + SIZE, x0:x0 + SIZE] = arr
    save_png(SHEET_PATH, sheet)
    print("BLOCK_SHEET", SHEET_PATH)


def build_face(name, source_name):
    source = os.path.join(ASSETS, source_name)
    if not os.path.isfile(source):
        raise FileNotFoundError(source)
    folder = os.path.join(ROOT, name, "raw")
    os.makedirs(folder, exist_ok=True)
    shutil.copyfile(source, os.path.join(folder, "reference" + os.path.splitext(source_name)[1]))
    square = flatten_light(resize(center_square(load_array(source)), WORK))
    face = equalize_edges(make_seamless(resize(square, SIZE)), 8)
    if name == "regolith":
        face = match_mean(face, REGOLITH_MEAN)
    seam_report(name, face)
    png_path = os.path.join(folder, name + ".png")
    save_png(png_path, face)
    save_png(os.path.join(folder, name + "_tiled.png"), tile_buffer(face))
    save_blend(folder, name, png_path)
    print("BLOCK_FACE", png_path)
    return face


def keep_procedural_regolith():
    raw = os.path.join(ROOT, "regolith", "raw")
    pairs = (
        ("regolith.png", "regolith_procedural.png"),
        ("regolith_tiled.png", "regolith_procedural_tiled.png"),
    )
    for src_name, dst_name in pairs:
        src = os.path.join(raw, src_name)
        dst = os.path.join(raw, dst_name)
        if os.path.isfile(src) and not os.path.isfile(dst):
            shutil.copyfile(src, dst)
            print("BLOCK_KEEP_PROCEDURAL", dst)


def main():
    bpy.context.preferences.filepaths.save_version = 0
    keep_procedural_regolith()
    sheet = []
    for name, source_name in SOURCES:
        sheet.append(build_face(name, source_name))
    write_sheet(sheet)


if __name__ == "__main__":
    main()
