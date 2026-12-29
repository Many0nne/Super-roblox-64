# Rend les images exportées par tools/preview-animations.luau : le R15 en blocs du Novice, de profil, fond transparent.
# blender -b --factory-startup -P tools/blender/preview_novice.py -- <dossier des images> <export.json> [export2.json...]
# Chaque pose donne une image nommée par son empreinte (`digest`) : une pose déjà rendue ne l'est pas deux fois, et
# tools/preview-montage.py la retrouve pour monter vidéos et planches. `NOVICE_PARTS=clips,poses` limite le rendu.
# Exports de tools/preview-moves.luau : `NOVICE_PARTS=keys` (images des planches), `moves` (coups entiers), `duel`
# (enchaînement), avant et après, avec un cadre plus large, `NOVICE_VIEW=480,13,3.3` (pixels, studs couverts, hauteur du centre).
# Exports de tools/preview-states.luau : `scenes` (toutes les images), `scenekeys` (celles des planches), même cadre.
# Après les 15 pièces du corps, une pose peut porter d'autres pièces (accessoire, objet lancé) : [forme, couleur, taille et place].
import hashlib
import json
import math
import os
import struct
import sys
import time
import zlib

import bmesh
import bpy
import numpy as np
from mathutils import Matrix

# Pixels, studs couverts, hauteur du centre de l'image
SIZE, SPAN, CENTER_Y = (float(v) for v in os.environ.get("NOVICE_VIEW", "440,8.8,2.8").split(","))
SIZE = int(SIZE)
GRID = int(os.environ.get("NOVICE_GRID", "5"))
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


# Cette méthode permet de créer une pièce hors du corps (forme de Roblox : cylindre couché sur x, boule, bloc) lorsqu'une pose
# en porte une ; elle est à taille 1, l'appelant l'étire.
def solid(shape, color):
    mesh = bpy.data.meshes.new("Accessoire")
    shape_mesh = bmesh.new()
    if shape == "Cylinder":
        bmesh.ops.create_cone(shape_mesh, cap_ends=True, segments=20, radius1=0.5, radius2=0.5, depth=1, matrix=Matrix.Rotation(math.pi / 2, 4, "Y"))
    elif shape == "Ball":
        bmesh.ops.create_uvsphere(shape_mesh, u_segments=16, v_segments=10, radius=0.5)
    else:
        bmesh.ops.create_cube(shape_mesh, size=1)
    shape_mesh.to_mesh(mesh)
    shape_mesh.free()
    obj = bpy.data.objects.new("Accessoire", mesh)
    obj.color = (*((c / 255) ** 2.2 for c in color), 1)
    bpy.context.scene.collection.objects.link(obj)
    return obj


# Cette méthode permet de savoir si une pièce de demi-taille `half` tient dans sa case lorsqu'on la rend : au-delà, elle
# déborderait sur la case voisine de la grille.
def inside(x, y, half):
    return abs(x) + half <= SPAN / 2 and abs(y - CENTER_Y) + half <= SPAN / 2


# Cette méthode permet de dessiner un second combattant (haut de couleur `color`) lorsqu'une scène en a deux ; rend ses pièces.
def second(values, color, shift):
    pieces = []
    for number, (size, own) in enumerate(PARTS):
        x, y, z, *r = values[number * 12 : number * 12 + 12]
        obj = box(size, (0, 0, 0), color if own == SHIRT else own)
        obj.matrix_world = shift @ TO_BLENDER @ Matrix(((*r[0:3], x), (*r[3:6], y), (*r[6:9], z), (0, 0, 0, 1)))
        pieces.append(obj)
    for size, center, own in HEAD:
        obj = box(size, center, own, 0)
        obj.matrix_world = pieces[2].matrix_world
        pieces.append(obj)
    return pieces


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


# Cette méthode permet de découper une grille de poses en images séparées lorsqu'elle vient d'être rendue ; les valeurs sont
# recopiées telles quelles, sans conversion de couleur.
def cut(sheet, paths):
    image = bpy.data.images.load(sheet, check_existing=False)
    image.colorspace_settings.name = "Non-Color"
    pixels = np.empty(len(image.pixels), dtype=np.float32)
    image.pixels.foreach_get(pixels)
    bpy.data.images.remove(image)
    pixels = np.rint(pixels.reshape(SIZE * GRID, SIZE * GRID, 4)[::-1] * 255).astype(np.uint8)
    for index, path in enumerate(paths):
        column, row = index % GRID, index // GRID
        write_png(path, pixels[row * SIZE : (row + 1) * SIZE, column * SIZE : (column + 1) * SIZE])


# Cette méthode permet d'écrire une image PNG (RVBA, 8 bits) lorsqu'on l'a en mémoire : plus rapide que Blender.
def write_png(path, pixels):
    height, width = pixels.shape[:2]
    lines = np.zeros((height, 1 + width * 4), dtype=np.uint8)
    lines[:, 1:] = pixels.reshape(height, -1)
    chunk = lambda name, data: struct.pack(">I", len(data)) + name + data + struct.pack(">I", zlib.crc32(name + data))
    header = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    with open(path, "wb") as file:
        file.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(lines.tobytes(), 1)) + chunk(b"IEND", b""))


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
        both = lambda frames: [frame[side] for frame in frames for side in ("before", "after")]
        groups = {
            "clips": lambda: [frame for clip in data["clips"].values() for frame in clip["frames"]],
            "poses": lambda: [pose["parts"] for pose in data["poses"]],
            "reel": lambda: [entry["parts"] for entry in data["reel"]],
            "moves": lambda: [parts for move in data["moves"] for parts in both(move["frames"])],
            "keys": lambda: [parts for move in data["moves"] for parts in both([f for f in move["frames"] if f["key"]])],
            "duel": lambda: both(data["reel"]),
            "scenes": lambda: [frame["parts"] for scene in data["scenes"] for frame in scene["frames"]],
            "scenekeys": lambda: [scene["frames"][tick - 1]["parts"] for scene in data["scenes"] for tick in scene["keys"]],
        }
        for group in wanted:
            for parts in groups[group]():
                poses[digest(parts)] = parts
    missing = {key: parts for key, parts in poses.items() if not os.path.exists(os.path.join(out, key + ".png"))}
    scene = studio()
    # Une grille de GRID x GRID poses par rendu, découpée ensuite : le coût d'un rendu est surtout fixe
    count = min(GRID * GRID, max(len(missing), 1))
    render = scene.render
    render.resolution_x = render.resolution_y = SIZE * GRID
    render.image_settings.file_format = "TARGA_RAW"
    scene.camera.data.ortho_scale = SPAN * GRID
    figures = []
    for _ in range(count):
        body = [box(size, (0, 0, 0), color) for size, color in PARTS]
        figures.append((body, [box(size, center, color, 0) for size, center, color in HEAD]))
    todo = list(missing.items())
    sheet = os.path.join(out, "_grille.tga")
    spent = [0.0, 0.0]
    for start in range(0, len(todo), GRID * GRID):
        batch = todo[start : start + GRID * GRID]
        extras = []
        for index, (body, head) in enumerate(figures):
            parts = batch[index][1] if index < len(batch) else None
            column, row = index % GRID, index // GRID
            shift = Matrix.Translation(((column - (GRID - 1) / 2) * SPAN, 0, ((GRID - 1) / 2 - row) * SPAN))
            for obj in body + head:
                obj.hide_render = parts is None or not inside(parts[12], parts[13], 2.6)
            if parts is None:
                continue
            for number, obj in enumerate(body):
                x, y, z, *r = parts[number * 12 : number * 12 + 12]
                obj.matrix_world = shift @ TO_BLENDER @ Matrix(((*r[0:3], x), (*r[3:6], y), (*r[6:9], z), (0, 0, 0, 1)))
            for obj in head:
                obj.matrix_world = body[2].matrix_world
            for shape, color, values in parts[len(PARTS) * 12 :]:
                if shape == "Body":
                    if inside(values[12], values[13], 2.6):
                        extras += second(values, color, shift)
                    continue
                sx, sy, sz, x, y, z, *r = values
                # Hors de sa case, elle déborderait sur la voisine
                if not (abs(x) + sx / 2 <= SPAN / 2 if shape == "Block" else inside(x, y, max(sx, sy, sz) / 2)):
                    continue
                piece = solid(shape, color)
                piece.matrix_world = shift @ TO_BLENDER @ Matrix(((*r[0:3], x), (*r[3:6], y), (*r[6:9], z), (0, 0, 0, 1))) @ Matrix.Diagonal((sx, sy, sz, 1))
                extras.append(piece)
        render.filepath = sheet
        begin = time.time()
        bpy.ops.render.render(write_still=True)
        middle = time.time()
        cut(sheet, [os.path.join(out, key + ".png") for key, _ in batch])
        spent[0] += middle - begin
        spent[1] += time.time() - middle
        for piece in extras:
            bpy.data.meshes.remove(piece.data)
    if todo:
        os.remove(sheet)
    print("RENDU", len(missing), "nouvelles images sur", len(poses), "rendu %.1f s, découpe %.1f s" % tuple(spent))
