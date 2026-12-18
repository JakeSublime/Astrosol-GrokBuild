# First-person helmet interior for Astrosol.
# Eye at the origin. Blender +Y is in front of the eye; the glTF exporter
# swizzles (x, y, z) to (x, z, -y), which is Godot forward (-Z).
# The shade is posed up. Rotating it on local X by about -170 degrees
# lowers it over the glass. No skeleton, no animation, no baked lag.

import math
import os
import shutil

import bpy
import bmesh
import mathutils
import numpy as np

DUMP = r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)\art\_dump\helmet"
RAW = os.path.join(DUMP, "raw")
FIN = os.path.join(DUMP, "finished")
ASSETS = r"C:\Users\Jacob\.grok\agent-host-daemon\projects\C-Users-Jacob-Desktop-GitHub-Projects-Astrosol-GrokBuild\assets"
os.makedirs(RAW, exist_ok=True)
os.makedirs(FIN, exist_ok=True)

LOG = []


def say(msg):
    print(msg, flush=True)
    LOG.append(str(msg))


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
    scene.render.resolution_y = 720
    scene.render.resolution_percentage = 100
    scene.render.film_transparent = False
    scene.view_settings.view_transform = "Standard"
    ee = scene.eevee
    if hasattr(ee, "taa_render_samples"):
        ee.taa_render_samples = 16
    if hasattr(ee, "use_raytracing"):
        ee.use_raytracing = True
    world = bpy.data.worlds.new("HelmetWorld")
    scene.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes.get("Background")
    bg.inputs[0].default_value = (0.55, 0.04, 0.035, 1.0)
    bg.inputs[1].default_value = 1.2
    return scene


def load_rgb(path):
    img = bpy.data.images.load(path)
    w, h = img.size
    px = np.array(img.pixels[:], dtype=np.float32).reshape((h, w, 4))
    # Blender stores rows bottom-up. Return top-down RGB.
    rgb = px[::-1, :, :3].copy()
    bpy.data.images.remove(img)
    return rgb


def save_png(rgb, path, alpha=None):
    rgb = np.clip(rgb, 0.0, 1.0).astype(np.float32)
    h, w, _ = rgb.shape
    if alpha is None:
        alpha = np.ones((h, w), dtype=np.float32)
    buf = np.zeros((h, w, 4), dtype=np.float32)
    buf[:, :, :3] = rgb
    buf[:, :, 3] = np.clip(alpha, 0.0, 1.0)
    # Store bottom-up.
    flat = buf[::-1].ravel()
    img = bpy.data.images.new(os.path.basename(path), width=w, height=h, alpha=True, float_buffer=True)
    img.pixels.foreach_set(flat)
    img.filepath_raw = path
    img.file_format = "PNG"
    img.save()
    return img


def resize_nn(img, h, w):
    ys = np.linspace(0, img.shape[0] - 1, h).astype(np.int32)
    xs = np.linspace(0, img.shape[1] - 1, w).astype(np.int32)
    return img[ys][:, xs]


def hairline_from_heavy(heavy_l):
    """The light crack is the long fracture through the bash, same pixels."""
    mask = heavy_l > 0.15
    grown = mask.copy()
    for _ in range(2):
        nxt = grown.copy()
        nxt[1:] |= grown[:-1]
        nxt[:-1] |= grown[1:]
        nxt[:, 1:] |= grown[:, :-1]
        nxt[:, :-1] |= grown[:, 1:]
        grown = nxt
    h, w = grown.shape
    seen = np.zeros_like(grown, dtype=bool)
    best = []
    coords = np.argwhere(grown)
    for seed_y, seed_x in coords:
        seed = (int(seed_y), int(seed_x))
        if seen[seed]:
            continue
        comp = [seed]
        seen[seed] = True
        head = 0
        while head < len(comp):
            y, x = comp[head]
            head += 1
            for dy in (-1, 0, 1):
                for dx in (-1, 0, 1):
                    if dy == 0 and dx == 0:
                        continue
                    ny = y + dy
                    nx = x + dx
                    if ny < 0 or nx < 0 or ny >= h or nx >= w or seen[ny, nx] or not grown[ny, nx]:
                        continue
                    seen[ny, nx] = True
                    comp.append((ny, nx))
        if len(comp) > len(best):
            best = comp
    grown = np.zeros_like(grown)
    for y, x in best:
        grown[y, x] = True
    say("bash component pixels %d" % len(best))
    step = max(1, len(best) // 4000)
    sample = best[::step]
    sy = np.array([p[0] for p in sample])
    sx = np.array([p[1] for p in sample])
    i0 = int(np.argmin(sx + sy))
    d1 = (sx - sx[i0]) ** 2 + (sy - sy[i0]) ** 2
    i1 = int(np.argmax(d1))
    d2 = (sx - sx[i1]) ** 2 + (sy - sy[i1]) ** 2
    i2 = int(np.argmax(d2))
    start = (int(sy[i1]), int(sx[i1]))
    goal = (int(sy[i2]), int(sx[i2]))
    prev = {start: None}
    queue = [start]
    head = 0
    found = False
    while head < len(queue):
        y, x = queue[head]
        head += 1
        if (y, x) == goal:
            found = True
            break
        for dy in (-1, 0, 1):
            for dx in (-1, 0, 1):
                if dy == 0 and dx == 0:
                    continue
                ny = y + dy
                nx = x + dx
                if ny < 0 or nx < 0 or ny >= h or nx >= w or not grown[ny, nx]:
                    continue
                nxtp = (ny, nx)
                if nxtp in prev:
                    continue
                prev[nxtp] = (y, x)
                queue.append(nxtp)
    out = np.zeros_like(heavy_l)
    if not found:
        say("hairline path missed the bash")
        return out
    cur = goal
    while cur is not None:
        out[cur] = 1.0
        cur = prev[cur]
    band = out.copy()
    for _ in range(4):
        nxt = band.copy()
        nxt[1:] = np.maximum(nxt[1:], band[:-1])
        nxt[:-1] = np.maximum(nxt[:-1], band[1:])
        nxt[:, 1:] = np.maximum(nxt[:, 1:], band[:, :-1])
        nxt[:, :-1] = np.maximum(nxt[:, :-1], band[:, 1:])
        band = nxt
    result = heavy_l * (band > 0)
    say(
        "hairline ends (%d,%d)-(%d,%d) pixels %d"
        % (start[1], start[0], goal[1], goal[0], int((result > 0.05).sum()))
    )
    return result


def normal_from_height(height, strength):
    h = height.astype(np.float32)
    gx = np.zeros_like(h)
    gy = np.zeros_like(h)
    gx[:, 1:-1] = h[:, 2:] - h[:, :-2]
    gy[1:-1, :] = h[:-2, :] - h[2:, :]
    nx = -gx * strength
    ny = -gy * strength
    nz = np.ones_like(h)
    length = np.sqrt(nx * nx + ny * ny + nz * nz)
    n = np.stack((nx / length, ny / length, nz / length), axis=2)
    return n * 0.5 + 0.5


def prepare_textures():
    shell = load_rgb(os.path.join(ASSETS, "helmet_interior_dark.jpg"))
    brow = load_rgb(os.path.join(ASSETS, "helmet_brow_dark.jpg"))
    scratches = load_rgb(os.path.join(ASSETS, "visor_scratches.jpg"))
    shade = load_rgb(os.path.join(ASSETS, "visor_shade.jpg"))
    heavy = load_rgb(os.path.join(ASSETS, "visor_crack_heavy-3.jpg"))

    tex = os.path.join(RAW, "textures")
    os.makedirs(tex, exist_ok=True)

    # Dark composite and charcoal weave, kept dark and used as small repeats.
    shell = np.clip(shell * 0.82, 0.0, 1.0)
    brow = np.clip(brow * 0.78, 0.0, 1.0)
    shell_l = shell.mean(axis=2)
    shell_rough = np.clip(0.62 + (shell_l - shell_l.mean()) * 2.0, 0.45, 0.85)
    shell_normal = normal_from_height(shell_l - shell_l.mean(), 2.2)
    brow_l = brow.mean(axis=2)
    brow_rough = np.clip(0.88 + (brow_l - brow_l.mean()) * 1.2, 0.75, 0.98)

    # Glass stays mostly clear. Scratches stay in the albedo; smudges raise roughness.
    field = np.median(scratches.mean(axis=2))
    scratch_l = scratches.mean(axis=2)
    smudge = np.clip((field - scratch_l) / 0.07, 0.0, 1.0)
    glass_albedo = scratches * 0.45 + 0.55
    glass_rough = np.clip(0.045 + smudge * 0.62, 0.03, 0.75)
    glass_height = (scratch_l - field) * 1.4 - smudge * 0.15
    glass_normal = normal_from_height(glass_height, 2.4)

    heavy_l = np.clip(heavy.max(axis=2) * 1.25, 0.0, 1.0)
    light_emit = hairline_from_heavy(heavy_l)

    paths = {
        "ring_albedo": os.path.join(tex, "ring_albedo.png"),
        "ring_rough": os.path.join(tex, "ring_rough.png"),
        "ring_normal": os.path.join(tex, "ring_normal.png"),
        "brow_albedo": os.path.join(tex, "brow_albedo.png"),
        "brow_rough": os.path.join(tex, "brow_rough.png"),
        "glass_albedo": os.path.join(tex, "glass_albedo.png"),
        "glass_rough": os.path.join(tex, "glass_rough.png"),
        "glass_normal": os.path.join(tex, "glass_normal.png"),
        "shade_albedo": os.path.join(tex, "shade_albedo.png"),
        "crack_light": os.path.join(tex, "crack_light.png"),
        "crack_heavy": os.path.join(tex, "crack_heavy.png"),
    }
    imgs = {}
    imgs["ring_albedo"] = save_png(shell, paths["ring_albedo"])
    imgs["ring_rough"] = save_png(np.repeat(shell_rough[:, :, None], 3, axis=2), paths["ring_rough"])
    imgs["ring_normal"] = save_png(shell_normal, paths["ring_normal"])
    imgs["brow_albedo"] = save_png(brow, paths["brow_albedo"])
    imgs["brow_rough"] = save_png(np.repeat(brow_rough[:, :, None], 3, axis=2), paths["brow_rough"])
    imgs["glass_albedo"] = save_png(glass_albedo, paths["glass_albedo"])
    imgs["glass_rough"] = save_png(np.repeat(glass_rough[:, :, None], 3, axis=2), paths["glass_rough"])
    imgs["glass_normal"] = save_png(glass_normal, paths["glass_normal"])
    imgs["shade_albedo"] = save_png(shade, paths["shade_albedo"])
    imgs["crack_light"] = save_png(np.repeat(light_emit[:, :, None], 3, axis=2), paths["crack_light"])
    imgs["crack_heavy"] = save_png(np.repeat(heavy_l[:, :, None], 3, axis=2), paths["crack_heavy"])
    for key in ("ring_rough", "ring_normal", "brow_rough", "glass_rough", "glass_normal", "crack_light", "crack_heavy"):
        imgs[key].colorspace_settings.name = "Non-Color"
    return imgs


def rounded_loop(x0, x1, z0, z1, rad, segs, y):
    rad = min(rad, (x1 - x0) * 0.5 - 1e-4, (z1 - z0) * 0.5 - 1e-4)
    parts = []

    def arc(cx, cz, a0, a1):
        pts = []
        for i in range(segs + 1):
            a = a0 + (a1 - a0) * (i / segs)
            pts.append((cx + rad * math.cos(a), y, cz + rad * math.sin(a)))
        return pts

    parts.append(arc(x1 - rad, z0 + rad, -math.pi / 2, 0))
    parts.append(arc(x1 - rad, z1 - rad, 0, math.pi / 2))
    parts.append(arc(x0 + rad, z1 - rad, math.pi / 2, math.pi))
    parts.append(arc(x0 + rad, z0 + rad, math.pi, math.pi * 1.5))
    pts = []
    for part in parts:
        pts.extend(part[:-1])
    return pts


def new_object(name, mesh):
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def build_ring(y_near, depth, outer, inner):
    bm = bmesh.new()
    outer_pts = rounded_loop(*outer, segs=10, y=y_near)
    inner_pts = rounded_loop(*inner, segs=10, y=y_near)
    ov = [bm.verts.new(p) for p in outer_pts]
    iv = [bm.verts.new(p) for p in inner_pts]
    bm.verts.ensure_lookup_table()
    n = len(ov)
    m = len(iv)
    if n != m:
        raise RuntimeError("ring loops differ %d %d" % (n, m))
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new((ov[i], ov[j], iv[j], iv[i]))
    bm.normal_update()
    for face in bm.faces:
        if face.normal.y < 0:
            face.normal_flip()
    mesh = bpy.data.meshes.new("HelmetRing")
    bm.to_mesh(mesh)
    bm.free()
    obj = new_object("HelmetRing", mesh)
    mod = obj.modifiers.new("Shell", "SOLIDIFY")
    mod.thickness = depth
    mod.offset = 1.0
    mod.use_rim = True
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    with bpy.context.temp_override(object=obj, active_object=obj, selected_objects=[obj], selected_editable_objects=[obj]):
        bpy.ops.object.modifier_apply(modifier="Shell")
    obj.select_set(False)
    ys = [v.co.y for v in obj.data.vertices]
    if min(ys) < y_near - 0.001:
        for v in obj.data.vertices:
            v.co.y = (2.0 * y_near) - v.co.y
        say("ring solidify grew toward the eye; flipped it forward")
    say("ring Y %.4f .. %.4f" % (min(v.co.y for v in obj.data.vertices), max(v.co.y for v in obj.data.vertices)))
    return obj


def assign_tiled_uv(obj, meters_per_tile):
    mesh = obj.data
    uv = mesh.uv_layers.new(name="UVMap") if not mesh.uv_layers else mesh.uv_layers[0]
    scale = 1.0 / meters_per_tile
    for poly in mesh.polygons:
        n = poly.normal
        ax, ay, az = abs(float(n.x)), abs(float(n.y)), abs(float(n.z))
        for li in poly.loop_indices:
            v = mesh.vertices[mesh.loops[li].vertex_index].co
            if ax >= ay and ax >= az:
                uv.data[li].uv = (v.z * scale, v.y * scale)
            elif az >= ay:
                uv.data[li].uv = (v.x * scale, v.y * scale)
            else:
                uv.data[li].uv = (v.x * scale, v.z * scale)


def sd_round_rect(x, z, inner):
    x0, x1, z0, z1, rad = inner
    cx = (x0 + x1) * 0.5
    cz = (z0 + z1) * 0.5
    hx = (x1 - x0) * 0.5 - rad
    hz = (z1 - z0) * 0.5 - rad
    px = abs(x - cx) - hx
    pz = abs(z - cz) - hz
    outside = math.hypot(max(px, 0.0), max(pz, 0.0))
    inside = min(max(px, pz), 0.0)
    return outside + inside - rad


def warp_ring_to_glass(obj, inner, y_near, depth, glass_bounds, curve_r, y_center):
    """Bend the inner lip out onto the glass so the bezel and the pane meet."""
    band = 0.005
    for v in obj.data.vertices:
        sd = sd_round_rect(v.co.x, v.co.z, inner)
        if sd > band:
            continue
        t = max(sd, 0.0) / band
        gy = glass_y(v.co.x, v.co.z, y_center, glass_bounds, curve_r)
        was_back = v.co.y > y_near + depth * 0.45
        front_y = (1.0 - t) * (gy - 0.0006) + t * y_near
        back_extra = (1.0 - t) * 0.0016 + t * depth
        v.co.y = front_y + (back_extra if was_back else 0.0)
    say("ring lip sealed to glass, Y %.4f .. %.4f" % (min(v.co.y for v in obj.data.vertices), max(v.co.y for v in obj.data.vertices)))


def build_brow(inner, glass_bounds, curve_r, y_center):
    """A slim charcoal lip lying on the glass, following its curve."""
    x0 = inner[0] + inner[4]
    x1 = inner[1] - inner[4]
    z_outer = inner[3] + 0.0015
    z_inner = inner[3] - 0.0055
    nu, nv = 64, 6
    bm = bmesh.new()
    grid = []
    for j in range(nv):
        z = z_outer + (z_inner - z_outer) * (j / (nv - 1))
        row = []
        for i in range(nu):
            x = x0 + (x1 - x0) * (i / (nu - 1))
            y = glass_y(x, z, y_center, glass_bounds, curve_r) - 0.0011
            row.append(bm.verts.new((x, y, z)))
        grid.append(row)
    for j in range(nv - 1):
        for i in range(nu - 1):
            bm.faces.new((grid[j][i], grid[j][i + 1], grid[j + 1][i + 1], grid[j + 1][i]))
    bm.normal_update()
    mesh = bpy.data.meshes.new("BrowPad")
    bm.to_mesh(mesh)
    bm.free()
    obj = new_object("BrowPad", mesh)
    assign_tiled_uv(obj, 0.012)
    return obj


def project_round(x, z, cx, cz, hx, hz, rad):
    lx, lz = x - cx, z - cz
    bx = max(hx - rad, 0.001)
    bz = max(hz - rad, 0.001)
    ax, az = abs(lx), abs(lz)
    sx = 1.0 if lx >= 0 else -1.0
    sz = 1.0 if lz >= 0 else -1.0
    qx, qz = ax - bx, az - bz
    if qx <= 0 and qz <= 0:
        return x, z
    if qx > 0 and qz > 0:
        length = math.hypot(qx, qz)
        if length > rad:
            ax = bx + qx / length * rad
            az = bz + qz / length * rad
    elif qx > 0:
        ax = bx + rad
    else:
        az = bz + rad
    return cx + sx * ax, cz + sz * az


def glass_y(x, z, y_center, bounds, radius):
    cx = (bounds[0] + bounds[1]) * 0.5
    cz = (bounds[2] + bounds[3]) * 0.5
    dx = x - cx
    dz = z - cz
    r2 = min(dx * dx + dz * dz, radius * radius * 0.9)
    return y_center - radius + math.sqrt(radius * radius - r2)


def build_pane(name, bounds, rad, y_center, curve_r, y_push):
    x0, x1, z0, z1 = bounds
    cx = (x0 + x1) * 0.5
    cz = (z0 + z1) * 0.5
    hx = (x1 - x0) * 0.5
    hz = (z1 - z0) * 0.5
    nu, nv = 40, 24
    bm = bmesh.new()
    grid = []
    for j in range(nv):
        row = []
        z = z0 + (z1 - z0) * (j / (nv - 1))
        for i in range(nu):
            x = x0 + (x1 - x0) * (i / (nu - 1))
            px, pz = project_round(x, z, cx, cz, hx, hz, rad)
            py = glass_y(px, pz, y_center, bounds, curve_r) + y_push
            row.append(bm.verts.new((px, py, pz)))
        grid.append(row)
    for j in range(nv - 1):
        for i in range(nu - 1):
            bm.faces.new((grid[j][i], grid[j][i + 1], grid[j + 1][i + 1], grid[j + 1][i]))
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.00035)
    bm.normal_update()
    for face in bm.faces:
        if face.normal.y < 0:
            face.normal_flip()
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    obj = new_object(name, mesh)
    uv = mesh.uv_layers.new(name="UVMap")
    for poly in mesh.polygons:
        for li in poly.loop_indices:
            v = mesh.vertices[mesh.loops[li].vertex_index].co
            u = (v.x - x0) / (x1 - x0)
            vcoord = (v.z - z0) / (z1 - z0)
            uv.data[li].uv = (max(0.0, min(1.0, u)), max(0.0, min(1.0, vcoord)))
    return obj


def rx_about(co, hinge, angle):
    x, y, z = co
    y -= hinge.y
    z -= hinge.z
    c = math.cos(angle)
    s = math.sin(angle)
    y2 = y * c - z * s
    z2 = y * s + z * c
    return (x, y2 + hinge.y, z2 + hinge.z)


def build_shade(glass_bounds, rad, y_center, curve_r, hinge):
    pane = build_pane("VisorShade", glass_bounds, rad, y_center, curve_r, 0.008)
    angle = math.radians(170.0)
    for v in pane.data.vertices:
        v.co = rx_about(v.co, hinge, angle)
    bpy.ops.mesh.primitive_cylinder_add(
        vertices=16,
        radius=0.0026,
        depth=0.018,
        location=hinge,
        rotation=(0.0, math.radians(90.0), 0.0),
    )
    barrel = bpy.context.active_object
    barrel.name = "HingeBarrel"
    bpy.context.view_layer.objects.active = pane
    barrel.select_set(True)
    pane.select_set(True)
    with bpy.context.temp_override(object=pane, active_object=pane, selected_objects=[pane, barrel], selected_editable_objects=[pane, barrel]):
        bpy.ops.object.join()
    pane.select_set(False)
    bpy.context.scene.cursor.location = hinge
    pane.select_set(True)
    bpy.context.view_layer.objects.active = pane
    with bpy.context.temp_override(object=pane, active_object=pane, selected_objects=[pane], selected_editable_objects=[pane]):
        bpy.ops.object.origin_set(type="ORIGIN_CURSOR")
    pane.select_set(False)
    pane.rotation_euler = (0.0, 0.0, 0.0)
    say("shade origin %s" % (tuple(round(c, 4) for c in pane.location),))
    return pane


def link_image(nt, bsdf, img, input_name, non_color=False, location=(-500, 0)):
    node = nt.nodes.new("ShaderNodeTexImage")
    node.image = img
    node.location = location
    node.extension = "REPEAT"
    if non_color:
        node.image.colorspace_settings.name = "Non-Color"
    nt.links.new(node.outputs["Color"], bsdf.inputs[input_name])
    return node


def principled(mat):
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    try:
        mat.use_backface_culling = False
    except Exception:
        pass
    return nt, bsdf


def set_input(bsdf, name, value):
    if name in bsdf.inputs:
        bsdf.inputs[name].default_value = value
        return True
    say("missing shader input %s" % name)
    return False


def make_materials(imgs):
    ring = bpy.data.materials.new("HelmetRing")
    nt, bsdf = principled(ring)
    link_image(nt, bsdf, imgs["ring_albedo"], "Base Color", location=(-640, 240))
    link_image(nt, bsdf, imgs["ring_rough"], "Roughness", True, (-640, 0))
    nmap = nt.nodes.new("ShaderNodeNormalMap")
    nmap.location = (-280, -220)
    nmap.inputs["Strength"].default_value = 0.45
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = imgs["ring_normal"]
    tex.image.colorspace_settings.name = "Non-Color"
    tex.extension = "REPEAT"
    tex.location = (-640, -220)
    nt.links.new(tex.outputs["Color"], nmap.inputs["Color"])
    nt.links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])
    set_input(bsdf, "Metallic", 0.18)
    set_input(bsdf, "IOR", 1.45)

    brow = bpy.data.materials.new("BrowPad")
    nt, bsdf = principled(brow)
    link_image(nt, bsdf, imgs["brow_albedo"], "Base Color", location=(-520, 160))
    link_image(nt, bsdf, imgs["brow_rough"], "Roughness", True, (-520, -80))
    set_input(bsdf, "Metallic", 0.0)
    set_input(bsdf, "IOR", 1.4)

    glass = bpy.data.materials.new("VisorGlass")
    nt, bsdf = principled(glass)
    link_image(nt, bsdf, imgs["glass_albedo"], "Base Color", location=(-640, 280))
    link_image(nt, bsdf, imgs["glass_rough"], "Roughness", True, (-640, 40))
    nmap = nt.nodes.new("ShaderNodeNormalMap")
    nmap.location = (-300, -220)
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = imgs["glass_normal"]
    tex.image.colorspace_settings.name = "Non-Color"
    tex.location = (-640, -220)
    nt.links.new(tex.outputs["Color"], nmap.inputs["Color"])
    nt.links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])
    set_input(bsdf, "Transmission Weight", 0.94)
    set_input(bsdf, "IOR", 1.45)
    set_input(bsdf, "Specular IOR Level", 0.5)

    shade = bpy.data.materials.new("VisorShade")
    nt, bsdf = principled(shade)
    link_image(nt, bsdf, imgs["shade_albedo"], "Base Color", location=(-480, 160))
    set_input(bsdf, "Roughness", 0.22)
    set_input(bsdf, "Metallic", 0.65)
    set_input(bsdf, "Transmission Weight", 0.35)
    set_input(bsdf, "IOR", 1.5)
    set_input(bsdf, "Alpha", 0.92)

    def crack_mat(name, emit_img):
        mat = bpy.data.materials.new(name)
        nt, bsdf = principled(mat)
        link_image(nt, bsdf, imgs["glass_albedo"], "Base Color", location=(-640, 300))
        link_image(nt, bsdf, imgs["glass_rough"], "Roughness", True, (-640, 60))
        nmap = nt.nodes.new("ShaderNodeNormalMap")
        nmap.location = (-280, -180)
        tex = nt.nodes.new("ShaderNodeTexImage")
        tex.image = imgs["glass_normal"]
        tex.image.colorspace_settings.name = "Non-Color"
        tex.location = (-640, -180)
        nt.links.new(tex.outputs["Color"], nmap.inputs["Color"])
        nt.links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])
        emit = nt.nodes.new("ShaderNodeTexImage")
        emit.image = emit_img
        emit.image.colorspace_settings.name = "Non-Color"
        emit.location = (-640, -420)
        nt.links.new(emit.outputs["Color"], bsdf.inputs["Emission Color"])
        set_input(bsdf, "Emission Strength", 1.6)
        set_input(bsdf, "Transmission Weight", 0.9)
        set_input(bsdf, "IOR", 1.45)
        return mat

    light = crack_mat("CrackLight", imgs["crack_light"])
    heavy = crack_mat("CrackHeavy", imgs["crack_heavy"])
    return ring, brow, glass, shade, light, heavy


def give_material(obj, mat):
    obj.data.materials.clear()
    obj.data.materials.append(mat)
    try:
        obj.data.shade_smooth()
    except Exception:
        for poly in obj.data.polygons:
            poly.use_smooth = True


def duplicate_shifted(src, name, dy):
    mesh = src.data.copy()
    obj = new_object(name, mesh)
    for v in obj.data.vertices:
        v.co.y += dy
    return obj


def aim_camera(cam, location, yaw_deg):
    cam.location = location
    yaw = math.radians(yaw_deg)
    direction = mathutils.Vector((-math.sin(yaw), math.cos(yaw), 0.0))
    cam.rotation_mode = "QUATERNION"
    cam.rotation_quaternion = direction.to_track_quat("-Z", "Z")


def render_to(scene, path):
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    say("rendered %s" % path)


def godot_of(x, y, z):
    return (x, z, -y)


def main():
    scene = clear_scene()
    imgs = prepare_textures()

    # 75° vertical, 16:9. Ring sits past the 0.05 m near plane, with room
    # for about 2 cm and 8° of lag before the shell reaches the clip.
    fov = math.radians(75.0)
    aspect = 1600.0 / 900.0
    y_near = 0.110
    depth = 0.009
    half_h = y_near * math.tan(fov * 0.5)
    half_w = half_h * aspect
    margin = 0.16
    outer = (-(half_w + margin), half_w + margin, -(half_h + margin), half_h + margin + 0.012, 0.04)
    # A few millimetres of bezel inside the frame. The rest of the shell is outside the view.
    inner = (-(half_w - 0.006), half_w - 0.006, -half_h + 0.004, half_h - 0.005, 0.010)
    say("view half m: w=%.4f h=%.4f" % (half_w, half_h))
    say("opening X %.4f..%.4f Z %.4f..%.4f" % (inner[0], inner[1], inner[2], inner[3]))

    # Gentle pane. It tucks behind the opening, and the rim bends out to meet it.
    curve_r = 0.95
    overlap = 0.005
    glass_bounds = (inner[0] - overlap, inner[1] + overlap, inner[2] - overlap, inner[3] + overlap)
    cz = (glass_bounds[2] + glass_bounds[3]) * 0.5
    edge_dz = inner[3] - cz
    edge_sag = curve_r - math.sqrt(max(curve_r * curve_r - edge_dz * edge_dz, 0.0))
    y_edge = 0.112
    y_glass = y_edge + edge_sag
    say("glass curve radius %.3f  edge sag %.4f  center Y %.4f" % (curve_r, edge_sag, y_glass))

    ring = build_ring(y_near, depth, outer, inner)
    warp_ring_to_glass(ring, inner, y_near, depth, glass_bounds, curve_r, y_glass)
    assign_tiled_uv(ring, 0.018)
    brow_obj = build_brow(inner, glass_bounds, curve_r, y_glass)

    glass = build_pane("VisorGlass", glass_bounds, 0.014, y_glass, curve_r, 0.0)
    hinge = mathutils.Vector((0.0, y_edge - 0.001, inner[3] + 0.001))
    shade = build_shade(glass_bounds, 0.014, y_glass, curve_r, hinge)
    crack_l = duplicate_shifted(glass, "CrackLight", 0.0014)
    crack_h = duplicate_shifted(glass, "CrackHeavy", 0.0024)
    crack_l.data.name = "CrackLight"
    crack_h.data.name = "CrackHeavy"

    mat_ring, mat_brow, mat_glass, mat_shade, mat_light, mat_heavy = make_materials(imgs)
    give_material(ring, mat_ring)
    give_material(brow_obj, mat_brow)
    bpy.context.view_layer.objects.active = ring
    ring.select_set(True)
    brow_obj.select_set(True)
    with bpy.context.temp_override(object=ring, active_object=ring, selected_objects=[ring, brow_obj], selected_editable_objects=[ring, brow_obj]):
        bpy.ops.object.join()
    ring.select_set(False)
    give_material(glass, mat_glass)
    give_material(shade, mat_shade)
    give_material(crack_l, mat_light)
    give_material(crack_h, mat_heavy)
    for crack in (crack_l, crack_h):
        crack["hidden_by_default"] = 1
        crack.hide_render = True
        crack.hide_set(True)

    # A check point: the bottom of the shade, stowed, should sit above the view.
    shade_world = [shade.matrix_world @ v.co for v in shade.data.vertices]
    say(
        "shade world Z %.4f..%.4f Y %.4f..%.4f"
        % (
            min(v.z for v in shade_world),
            max(v.z for v in shade_world),
            min(v.y for v in shade_world),
            max(v.y for v in shade_world),
        )
    )

    cam_data = bpy.data.cameras.new("Eye")
    cam = bpy.data.objects.new("Eye", cam_data)
    scene.collection.objects.link(cam)
    scene.camera = cam
    cam_data.sensor_fit = "VERTICAL"
    cam_data.angle = fov
    cam_data.clip_start = 0.05
    cam_data.clip_end = 4.0

    fill = bpy.data.lights.new("Fill", "POINT")
    fill.energy = 0.35
    fill_obj = bpy.data.objects.new("Fill", fill)
    fill_obj.location = (0.0, -0.04, 0.02)
    scene.collection.objects.link(fill_obj)
    front = bpy.data.lights.new("Front", "POINT")
    front.energy = 1.6
    front_obj = bpy.data.objects.new("Front", front)
    front_obj.location = (0.02, 0.55, 0.03)
    scene.collection.objects.link(front_obj)

    aim_camera(cam, (0.0, 0.0, 0.0), 0.0)
    render_to(scene, os.path.join(FIN, "helmet_preview.png"))
    render_to(scene, os.path.join(RAW, "helmet_preview.png"))

    # Helmet left behind: camera ahead by 2 cm and yawed 6°.
    aim_camera(cam, (0.02, -0.0, 0.0), 6.0)
    cam.location = (0.02, 0.0, 0.0)
    render_to(scene, os.path.join(RAW, "helmet_preview_lag.png"))

    # 2 cm toward the near plane, on top of an 8° yaw.
    aim_camera(cam, (0.0, -0.02, 0.0), 8.0)
    render_to(scene, os.path.join(RAW, "helmet_preview_clip.png"))

    aim_camera(cam, (0.0, 0.0, 0.0), 0.0)
    shade.rotation_euler = (math.radians(-170.0), 0.0, 0.0)
    glass.hide_render = True
    render_to(scene, os.path.join(RAW, "helmet_preview_shade.png"))
    glass.hide_render = False
    shade.rotation_euler = (0.0, 0.0, 0.0)

    glass.hide_render = True
    crack_h.hide_render = False
    crack_h.hide_set(False)
    render_to(scene, os.path.join(RAW, "helmet_preview_heavy.png"))
    crack_l.hide_render = False
    crack_l.hide_set(False)
    crack_h.hide_render = True
    render_to(scene, os.path.join(RAW, "helmet_preview_light.png"))
    crack_l.hide_render = True
    crack_l.hide_set(True)
    crack_h.hide_set(True)
    glass.hide_render = False

    parts = [ring, glass, shade, crack_l, crack_h]
    for obj in bpy.context.scene.objects:
        obj.select_set(False)
    for obj in parts:
        obj.hide_set(False)
        obj.select_set(True)
    bpy.context.view_layer.objects.active = ring

    glb = os.path.join(FIN, "helmet_interior.glb")
    bpy.ops.export_scene.gltf(
        filepath=glb,
        export_format="GLB",
        use_selection=True,
        use_visible=False,
        export_apply=True,
        export_yup=True,
        export_animations=False,
        export_skins=False,
        export_morph=False,
        export_extras=True,
        export_materials="EXPORT",
        export_texcoords=True,
        export_normals=True,
        export_cameras=False,
        export_lights=False,
    )
    shutil.copy2(glb, os.path.join(RAW, "helmet_interior.glb"))
    say("exported %s" % glb)

    for crack in (crack_l, crack_h):
        crack.hide_render = True
        crack.hide_set(True)

    # Bounds in Godot meters: forward is -Z, up is +Y.
    for obj in parts:
        world = [obj.matrix_world @ v.co for v in obj.data.vertices]
        gs = [godot_of(v.x, v.y, v.z) for v in world]
        say(
            "%s godot X %.4f..%.4f Y %.4f..%.4f Z %.4f..%.4f"
            % (
                obj.name,
                min(p[0] for p in gs),
                max(p[0] for p in gs),
                min(p[1] for p in gs),
                max(p[1] for p in gs),
                min(p[2] for p in gs),
                max(p[2] for p in gs),
            )
        )

    blend = os.path.join(RAW, "helmet_interior.blend")
    if os.path.exists(blend):
        old = blend + ".old"
        if os.path.exists(old):
            os.remove(old)
        os.replace(blend, old)
    bpy.context.preferences.filepaths.save_version = 0
    bpy.data.use_autopack = False
    for img in bpy.data.images:
        if img.packed_file:
            img.unpack(method="USE_ORIGINAL")
    scene_path = blend
    bpy.ops.wm.save_as_mainfile(filepath=scene_path, compress=True)
    # save_version is a blend flag; force the current file to stay .blend
    say("saved %s" % scene_path)
    with open(os.path.join(RAW, "build_log.txt"), "w", encoding="utf-8") as handle:
        handle.write("\n".join(LOG))


if __name__ == "__main__":
    main()
