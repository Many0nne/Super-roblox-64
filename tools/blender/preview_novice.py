# Rend les images exportées par tools/preview-animations.luau : le R15 en blocs du Novice, de profil, fond transparent.
# blender -b --factory-startup -P tools/blender/preview_novice.py -- <dossier des images> <export.json> [export2.json...]
# Chaque pose donne une image nommée par son empreinte (`digest`) : une pose déjà rendue ne l'est pas deux fois, et
# tools/preview-montage.py la retrouve pour monter vidéos et planches. `NOVICE_PARTS=clips,poses` limite le rendu.
import hashlib
import json
import math
import os
import sys

import bpy
from mathutils import Matrix

SIZE, SPAN, CENTER_Y = 440, 8.8, 2.8  # pixels, studs couverts, hauteur du centre de l'image
SKIN, SHIRT, LEGS, HAIR, DARK = (234, 184, 146), (74, 144, 226), (60, 62, 70), (112, 68, 42), (20, 20, 24)
# Pièces dans l'ordre de JOINTS (tools/preview-animations.luau) : taille et couleur
PARTS = [
    ((2, 0.4, 1), LEGS), ((2, 1.6, 1), SHIRT), ((1.2, 1.2, 1.2), SKIN),
    ((1, 1.169, 1), SHIRT), ((1, 1.052, 1), SHIRT), ((1, 0.3, 1), SKIN),
    ((1, 1.169, 1), SHIRT), ((1, 1.052, 1), SHIRT), ((1, 0.3, 1), SKIN),
    ((1, 1.217, 1), LEGS), ((1, 1.193, 1), LEGS), ((1, 0.3, 1), LEGS),
    ((1, 1.217, 1), LEGS), ((1, 1.193, 1), LEGS), ((1, 0.3, 1), LEGS),
]
# Décor de la tête (taille, centre, couleur), avant = -Z : cheveux en mèches, yeux, sourire
HEAD = [
    ((1.36, 0.4, 1.36), (0, 0.5, 0.03), HAIR), ((1.36, 0.9, 0.35), (0, 0.15, 0.55), HAIR),
    ((0.12, 0.5, 0.5), (-0.64, 0.25, 0.2), HAIR), ((0.12, 0.5, 0.5), (0.64, 0.25, 0.2), HAIR),
    ((0.35, 0.22, 0.2), (0.3, 0.36, -0.62), HAIR), ((0.35, 0.3, 0.2), (-0.35, 0.32, -0.62), HAIR),
    ((0.12, 0.24, 0.04), (-0.22, 0.08, -0.6), DARK), ((0.12, 0.24, 0.04), (0.22, 0.08, -0.6), DARK),
    ((0.5, 0.08, 0.04), (0, -0.25, -0.6), DARK),
]
# Repère de Roblox (y vers le haut, caméra du côté +Z) vers celui de Blender (z vers le haut, caméra du côté -Y)
TO_BLENDER = Matrix(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))


# Cette méthode permet de nommer une pose par son contenu lorsqu'on la rend ou qu'on la cherche.
def digest(parts):
    return hashlib.md5(json.dumps(parts, separators=(",", ":")).encode()).hexdigest()


# Cette méthode permet de créer une boîte colorée lorsqu'on construit une pièce du corps.
def box(size, center, color, bevel=0.03):
    x, y, z = (s / 2 for s in size)
    cx, cy, cz = center
    verts = [(cx + sx * x, cy + sy * y, cz + sz * z) for sz in (-1, 1) for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
    mesh = bpy.data.meshes.new("Piece")
    mesh.from_pydata(verts, [], [(3, 2, 1, 0), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)])
    obj = bpy.data.objects.new("Piece", mesh)
    # Couleur d'objet en linéaire : la sortie « Standard » la rend telle quelle
    obj.color = (*((c / 255) ** 2.2 for c in color), 1)
    if bevel:
        obj.modifiers.new("Bord", "BEVEL").width = bevel
    bpy.context.scene.collection.objects.link(obj)
    return obj


# Cette méthode permet de préparer la caméra de profil et le moteur de rendu lorsqu'un rendu commence.
def studio():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    camera = bpy.data.cameras.new("Profil")
    camera.type, camera.ortho_scale = "ORTHO", SPAN
    holder = bpy.data.objects.new("Profil", camera)
    holder.location, holder.rotation_euler = (0, -30, CENTER_Y), (math.pi / 2, 0, 0)
    scene.collection.objects.link(holder)
    scene.camera = holder
    render = scene.render
    render.engine, render.film_transparent = "BLENDER_WORKBENCH", True
    render.resolution_x = render.resolution_y = SIZE
    render.image_settings.file_format, render.image_settings.color_mode = "PNG", "RGBA"
    render.image_settings.compression = 15
    scene.view_settings.view_transform = "Standard"
    shading = scene.display.shading
    shading.light, shading.color_type, shading.show_object_outline = "STUDIO", "OBJECT", True
    shading.object_outline_color = (0.05, 0.05, 0.08)
    scene.display.render_aa = "8"
    return scene


if __name__ == "__main__":
    out, *exports = sys.argv[sys.argv.index("--") + 1 :]
    # Blender résout un chemin relatif depuis la racine du disque, pas depuis le dossier courant
    out = os.path.abspath(out)
    wanted = os.environ.get("NOVICE_PARTS", "clips,poses,reel").split(",")
    os.makedirs(out, exist_ok=True)
    poses = {}
    for path in exports:
        with open(path, encoding="utf8") as file:
            data = json.load(file)
        groups = {
            "clips": [frame for clip in data["clips"].values() for frame in clip["frames"]],
            "poses": [pose["parts"] for pose in data["poses"]],
            "reel": [entry["parts"] for entry in data["reel"]],
        }
        for group in wanted:
            for parts in groups[group]:
                poses[digest(parts)] = parts
    missing = {key: parts for key, parts in poses.items() if not os.path.exists(os.path.join(out, key + ".png"))}
    scene = studio()
    body = [box(size, (0, 0, 0), color) for size, color in PARTS]
    head = [box(size, center, color, 0) for size, center, color in HEAD]
    for key, parts in missing.items():
        for index, obj in enumerate(body):
            x, y, z, *r = parts[index * 12 : index * 12 + 12]
            obj.matrix_world = TO_BLENDER @ Matrix(((*r[0:3], x), (*r[3:6], y), (*r[6:9], z), (0, 0, 0, 1)))
        for obj in head:
            obj.matrix_world = body[2].matrix_world
        scene.render.filepath = os.path.join(out, key + ".png")
        bpy.ops.render.render(write_still=True)
    print("RENDU", len(missing), "nouvelles images sur", len(poses))
