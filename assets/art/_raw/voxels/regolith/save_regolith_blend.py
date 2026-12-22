"""Pack the current regolith PNG onto a 1 m face and save a paintable blend.

Does not regenerate the picture. The PNG in this folder stays the image on the face.
"""
import os

import bpy

RAW = r"C:\Users\Jacob\Desktop\GitHub Projects\Astrosol (GrokBuild)\temp\_asset-dump\voxels\regolith\raw"
PNG_PATH = os.path.join(RAW, "regolith.png")
BLEND_PATH = os.path.join(RAW, "regolith.blend")


def main():
    bpy.context.preferences.filepaths.save_version = 0
    if not os.path.isfile(PNG_PATH):
        raise FileNotFoundError(PNG_PATH)

    cube = bpy.data.objects.get("Cube")
    if cube is not None:
        bpy.data.objects.remove(cube, do_unlink=True)

    bpy.ops.mesh.primitive_plane_add(size=1.0, location=(0.0, 0.0, 0.0))
    face = bpy.context.active_object
    face.name = "RegolithFace"

    image = bpy.data.images.load(PNG_PATH, check_existing=True)
    image.name = "regolith"
    image.colorspace_settings.name = "sRGB"
    image.pack()

    material = bpy.data.materials.new("Regolith")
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

    sun = bpy.data.objects.get("Light")
    sun.data.type = "SUN"
    sun.data.energy = 3.0
    sun.location = (0.4, -0.6, 2.0)
    sun.rotation_euler = (0.6, 0.15, 0.4)

    screen = getattr(bpy.context, "screen", None)
    if screen is not None:
        for area in screen.areas:
            if area.type != "VIEW_3D":
                continue
            for space in area.spaces:
                if space.type == "VIEW_3D":
                    space.shading.type = "MATERIAL"

    if os.path.isfile(BLEND_PATH):
        old_path = BLEND_PATH + ".old"
        if os.path.isfile(old_path):
            os.remove(old_path)
        os.replace(BLEND_PATH, old_path)
        print("REGOLITH_BLEND_OLD", old_path)

    bpy.ops.wm.save_as_mainfile(filepath=BLEND_PATH)
    print("REGOLITH_BLEND", BLEND_PATH)


if __name__ == "__main__":
    main()
