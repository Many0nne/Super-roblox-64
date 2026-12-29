# Dessins du Chud sur fond transparent, pour les planches et les vidéos montées sur un décor peint. Chaque pose est rendue une
# seule fois et gardée dans le dossier temporaire du système tant que ni le modèle ni le squelette ne changent.
import hashlib
import os
import tempfile

import bpy
import numpy as np

import chud_model as model
import chud_objects
import stage
from chud_rig import RIG

HERE = os.path.dirname(os.path.abspath(__file__))
# Fichiers dont dépend un dessin, en plus de sa pose
SOURCES = ("chud_model.py", "chud_props.py", "chud_front.py", "chud_objects.py", "chud_rig.py", "lineart.py", "rigid_rig.py", "lowpoly.py", "stage.py")


# Cette méthode permet de rendre les aplats sans éclairage, comme la matière Neon du jeu, et bien plus vite : la couleur de chaque
# face, lue dans sa case de texture, devient une couleur de sommet pour le moteur Workbench.
def flat(scene, objects):
    colors = list({**model.COLORS, "player": model.PLAYER_COLORS[0]}.values())
    for obj in objects.values():
        mesh = obj.data
        uv = np.empty(len(mesh.loops) * 2, np.float32)
        mesh.uv_layers[0].data.foreach_get("uv", uv)
        cells = (uv.reshape(-1, 2) * 16).astype(int)
        rgba = np.ones((len(mesh.loops), 4), np.float32)
        rgba[:, :3] = np.array(colors, np.float32)[cells[:, 0] + 16 * cells[:, 1]] / 255
        layer = mesh.color_attributes.new("Aplat", "BYTE_COLOR", "CORNER")
        layer.data.foreach_set("color_srgb", rgba.ravel())
        mesh.color_attributes.active_color = layer
    scene.render.engine = "BLENDER_WORKBENCH"
    scene.display.shading.light = "FLAT"
    scene.display.shading.color_type = "VERTEX"
    scene.display.render_aa = "16"


class Frame:
    """Cadre d'un dessin : pixels par stud, finesse du rendu, côtés (studs), place de la racine depuis le bas à gauche."""

    # Cette méthode permet de fixer le cadre commun à tous les dessins d'une planche ou d'une vidéo.
    def __init__(self, scale, width, height, root_x, root_y, fine=2):
        self.scale, self.width, self.height, self.root_x, self.root_y, self.fine = scale, width, height, root_x, root_y, fine

    # Cette méthode permet de rendre les poses, ou de relire celles déjà rendues : images (hauteur, largeur, RVB prémultiplié
    # et opacité), origine en bas.
    def sprites(self, poses):
        digest = hashlib.sha256(repr(sorted(vars(self).items())).encode())
        for name in SOURCES:
            with open(os.path.join(HERE, name), "rb") as file:
                digest.update(file.read())
        folder = os.path.join(tempfile.gettempdir(), "chud_dessins", digest.hexdigest()[:16])
        os.makedirs(folder, exist_ok=True)
        paths = [os.path.join(folder, hashlib.sha256(repr(sorted(pose.items())).encode()).hexdigest()[:20] + ".png") for pose in poses]
        missing = [(path, pose) for path, pose in zip(paths, poses) if not os.path.exists(path)]
        if missing:
            scene = stage.reset(self.width * self.scale * self.fine, self.height * self.scale * self.fine)
            scene.render.film_transparent = True
            scene.render.image_settings.color_mode = "RGBA"
            objects, materials = model.build(scene.collection, os.path.join(folder, "atlas.png"))
            free = model.build_objects(scene.collection, materials)
            flat(scene, {**objects, **free})
            for obj in free.values():
                obj.location.z = chud_objects.LIFT
            rig = RIG.armature(scene.collection, objects, "Chud")
            stage.camera(scene, 90, (0, self.width / 2 - self.root_x, self.height / 2 - self.root_y), self.height, elevation=0)
            for path, pose in missing:
                # Un objet sans corps ({"object": nom}) se rend seul, son centre à LIFT au-dessus de l'origine
                alone = pose.get("object")
                for name, obj in {**objects, **free}.items():
                    obj.hide_render = name != alone if alone else name in free
                if not alone:
                    RIG.apply(rig, pose)
                stage.shoot(scene, path)
        return [self.read(path) for path in paths]

    # Cette méthode permet de relire un dessin et de le ramener à la taille voulue.
    def read(self, path):
        image = bpy.data.images.load(path)
        image.alpha_mode = "CHANNEL_PACKED"
        pixels = np.empty(len(image.pixels), np.float32)
        image.pixels.foreach_get(pixels)
        pixels = pixels.reshape(image.size[1], image.size[0], 4)
        pixels[..., :3] *= 255 * pixels[..., 3:]
        bpy.data.images.remove(image)
        return pixels.reshape(self.height * self.scale, self.fine, self.width * self.scale, self.fine, 4).mean(axis=(1, 3))
