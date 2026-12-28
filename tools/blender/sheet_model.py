# Planches du modèle : faces, silhouettes en noir à côté du Novice, couleurs de joueur, comparaison N64, taille en jeu.
# blender -b --factory-startup -P tools/blender/sheet_model.py -- <dossier de sortie> [faces|silhouette|couleurs|n64|taille ...]
# `n64` attend l'image de référence (non versionnée) dans la variable d'environnement COURIER_N64_REF.
import json
import math
import os
import subprocess
import sys
import tempfile

import bpy

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import courier_anims as anims
import courier_model as model
import stage
from lowpoly import flat_material, set_color

args = sys.argv[sys.argv.index("--") + 1 :]
OUT = os.path.abspath(args[0])
WANTED = args[1:] or ["faces", "silhouette", "couleurs", "taille"]
HOLDER = tempfile.TemporaryDirectory()
TMP = HOLDER.name
NEUTRAL = (0.52, 0.53, 0.55)

# Présentation : debout, bras écartés du corps pour qu'ils se lisent de face
STAND = {"pz": model.HIP_Z - 0.01, "follow": 0}
for tag in ("ra", "la"):
    STAND.update({tag + "_sp": 24, tag + "_el": 12, tag + "_sw": -2})
for tag, x in (("rf", 0.44), ("lf", -0.44)):
    STAND.update({tag + "_x": x, tag + "_yaw": -9 if x > 0 else 9})


# Cette méthode permet d'assembler des images lorsque les vues d'une planche sont rendues (`stack` : hstack ou vstack).
def join(paths, out, stack="hstack"):
    inputs = [part for p in paths for part in ("-i", p)]
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", *inputs, "-filter_complex", f"{stack}=inputs={len(paths)}", "-frames:v", "1", out], check=True)


# Cette méthode permet de rendre une vue dans un fichier temporaire lorsqu'une planche a besoin de plusieurs angles.
def view(name, angle, target=(0, -0.1, 2.7), frame=6.4, elevation=6, **more):
    stage.camera(scene, angle, target, frame, elevation=elevation, **more)
    path = os.path.join(TMP, name + ".png")
    stage.shoot(scene, path)
    return path


scene = stage.reset(720, 900)
scene.eevee.taa_render_samples = 32
stage.light(scene, NEUTRAL)
objects, materials = model.build(scene.collection, os.path.join(TMP, "atlas.png"))
bpy.context.view_layer.update()
print("MODELE", json.dumps(model.report(objects)))
rig = anims.RIG.armature(scene.collection, objects, "PizzaCourier")
anims.RIG.apply(rig, STAND)

if "faces" in WANTED:
    join([view(f"face{a}", a) for a in (0, 90, 180, 45, 140)], os.path.join(OUT, "modele_faces.png"))

if "couleurs" in WANTED:
    anims.RIG.apply(rig, anims.clip("Idle")[0])
    shots = []
    for i, rgb in enumerate(model.PLAYER_COLORS):
        set_color(materials["PlayerColor"], rgb)
        shots.append(view(f"couleur{i}", 58))
    set_color(materials["PlayerColor"], model.PLAYER_COLORS[0])
    join(shots, os.path.join(OUT, "couleurs.png"))

if "n64" in WANTED:
    # Mêmes angles que la planche de référence (face, trois-quarts, profil, dos), hauteur du personnage identique
    anims.RIG.apply(rig, STAND)
    scene.render.resolution_x = scene.render.resolution_y = 600
    background = scene.world.node_tree.nodes
    for node in background:
        if node.type == "BACKGROUND" and not node.inputs["Strength"].is_linked and node.inputs["Strength"].default_value == 1:
            node.inputs["Color"].default_value = (0.546, 0.604, 0.651, 1)
    angles = (0, -45, -90, 180)
    settings = {"target": (0, 0, 2.72), "frame": 6.04, "elevation": 0}
    textured = [view(f"n64_{a}", a, **settings) for a in angles]
    grey, black = flat_material("Gris", (170, 170, 170)), flat_material("Trait", (16, 16, 16))
    kept = {}
    for obj in objects.values():
        kept[obj.name] = list(obj.data.materials)
        for i in range(len(obj.data.materials)):
            obj.data.materials[i] = grey
        copy = obj.copy()
        copy.data = obj.data.copy()
        for i in range(len(copy.data.materials)):
            copy.data.materials[i] = black
        copy.name = "Filaire"
        wire = copy.modifiers.new("Filaire", "WIREFRAME")
        wire.thickness, wire.offset = 0.018, 0
        scene.collection.objects.link(copy)
    wired = [view(f"fil_{a}", a, **settings) for a in angles]
    for obj in list(scene.objects):
        if obj.name.startswith("Filaire"):
            bpy.data.objects.remove(obj)
    for name, slots in kept.items():
        for i, material in enumerate(slots):
            objects[name].data.materials[i] = material
    join(textured, os.path.join(TMP, "haut.png"))
    join(wired, os.path.join(TMP, "bas.png"))
    join([os.environ["COURIER_N64_REF"], os.path.join(TMP, "haut.png"), os.path.join(TMP, "bas.png")], os.path.join(OUT, "comparaison_n64.png"), "vstack")

if "silhouette" in WANTED or "taille" in WANTED:
    blocks = stage.novice(scene.collection)
    base = {obj: obj.location.copy() for obj in blocks}

# Cadre le plus serré de la caméra du jeu, en 1920 x 1080 : les deux combattants à leur taille réelle
if "taille" in WANTED:
    anims.RIG.apply(rig, anims.clip("Idle")[0])
    scene.render.resolution_x, scene.render.resolution_y = 1920, 1080
    mover = stage.floor(scene, 4, half_width=4, length=40)
    rig.location.y = -5
    for obj in blocks:
        obj.location.y = base[obj].y + 5
    path = view("taille", 90, target=(0, 0, 7), frame=stage.GAME_FRAME, elevation=0)
    os.replace(path, os.path.join(OUT, "taille_jeu.png"))
    rig.location.y = 0
    for obj in list(mover.children):
        bpy.data.objects.remove(obj)

if "silhouette" in WANTED:
    black = flat_material("Noir", (0, 0, 0))
    anims.RIG.apply(rig, STAND)
    scene.render.resolution_x, scene.render.resolution_y = 1200, 900
    scene.view_layers[0].material_override = black
    shots = []
    for angle in (90, 45):
        # Le Livreur à gauche, le Novice à droite, écartés dans le plan de l'image
        a = math.radians(angle)
        right = (-math.cos(a), math.sin(a))
        rig.location = (-right[0] * 1.5, -right[1] * 1.5, 0)
        for obj in blocks:
            obj.location = (base[obj].x + right[0] * 2.0, base[obj].y + right[1] * 2.0, base[obj].z)
        shots.append(view(f"noir{angle}", angle, target=(0, 0, 2.7), elevation=2))
    join(shots, os.path.join(OUT, "silhouette.png"))
