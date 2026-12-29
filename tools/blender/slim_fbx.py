# Export .fbx du Chud sans clés inutiles, et contrôle par réimport. L'exporteur de Blender échantillonne chaque os à chaque image :
# avec une cinquantaine d'accessoires, presque tous cachés à un instant donné, les pistes pesaient quatre fois le modèle.
# Contrôle seul : blender -b --factory-startup -P tools/blender/slim_fbx.py -- assets/characters/Chud/Chud
import os
import sys
from contextlib import contextmanager

import bpy
import numpy as np

OPTIONS = {
    "use_selection": True, "object_types": {"ARMATURE", "MESH"}, "mesh_smooth_type": "FACE", "add_leaf_bones": False,
    "bake_anim_use_nla_strips": False, "bake_anim_use_all_actions": True, "path_mode": "COPY", "embed_textures": True,
}


# Échelle sous laquelle une pièce est cachée (chud_rig.py, « apply »)
HIDDEN = 0.01


# Cette méthode permet de mettre le squelette au repos : la valeur d'un canal qu'une piste n'écrit pas.
def rest(rig):
    rig.animation_data.action = None
    for bone in rig.pose.bones:
        bone.matrix_basis.identity()
    bpy.context.view_layer.update()


# Cette méthode permet de n'écrire que les clés utiles pendant un export : une courbe garde ses changements, son début et sa fin ;
# une courbe toujours égale au repos n'est pas écrite.
@contextmanager
def only_useful_keys():
    from io_scene_fbx import fbx_utils

    wrapper = fbx_utils.AnimationCurveNodeWrapper
    original = wrapper.simplify

    # Cette méthode remplace celle de l'exporteur : mêmes seuils, puis le choix des courbes à garder.
    def simplify(self, factor, step, force_keep=False):
        original(self, factor, step, False)
        values, mask = self._frame_values_array, self._frame_write_mask_array
        if values is not None and (mask.any() or (np.abs(values[:, 0] - np.array(self.default_values)) > 1e-5).any()):
            mask[:, 0] = mask[:, -1] = True

    wrapper.simplify = simplify
    try:
        yield
    finally:
        wrapper.simplify = original


# Cette méthode permet d'écrire le personnage et ses pistes, squelette au repos : c'est à lui que les courbes sont comparées.
def export(path, rig, objects):
    for obj in bpy.context.scene.objects:
        obj.select_set(obj == rig or obj in objects)
    rest(rig)
    with only_useful_keys():
        bpy.ops.export_scene.fbx(filepath=path, bake_anim_simplify_factor=0.05, bake_anim_force_startend_keying=False, **OPTIONS)


# Cette méthode permet de lire la place de chaque os à chaque image de chaque piste du fichier ouvert.
def places(bones=None):
    rig = next(obj for obj in bpy.data.objects if obj.type == "ARMATURE")
    bones = bones or [bone.name for bone in rig.data.bones]
    result = {}
    rig.animation_data_create()
    for action in bpy.data.actions:
        rest(rig)
        rig.animation_data.action = action
        rig.animation_data.action_slot = action.slots[0]
        first, last = (int(round(value)) for value in action.frame_range)
        frames = []
        for frame in range(first, last):
            bpy.context.scene.frame_set(frame)
            frames.append([np.array(rig.matrix_world @ rig.pose.bones[name].matrix @ rig.pose.bones[name].bone.matrix_local.inverted()) for name in bones])
        result[action.name.split("|")[-1]] = np.array(frames)
    return result, bones


# Cette méthode permet de comparer le .fbx au .blend : plus grand écart (studs), et pistes absentes ou de durée différente.
def compare(stem):
    bpy.ops.wm.open_mainfile(filepath=stem + ".blend")
    truth, bones = places()
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.render.fps = 60
    bpy.ops.import_scene.fbx(filepath=stem + ".fbx")
    read, _ = places(bones)
    wrong = [name for name in truth if name not in read or len(read[name]) != len(truth[name])]
    gap = 0.0
    for name in truth:
        if name not in wrong:
            # La place d'une pièce cachée des deux côtés ne compte pas
            gone = [np.linalg.norm(one[name][..., :3, 0], axis=-1) < HIDDEN for one in (truth, read)]
            gap = max(gap, float((np.abs(truth[name] - read[name]).max(axis=(2, 3)) * ~(gone[0] & gone[1])).max()))
    return gap, wrong


if __name__ == "__main__":
    target = os.path.abspath(sys.argv[sys.argv.index("--") + 1])
    found, missing = compare(target)
    print("FBX", round(os.path.getsize(target + ".fbx") / 1e6, 2), "Mo ; écart avec le .blend", round(found, 6), "; pistes fausses", missing)
    sys.exit(1 if found > 1e-3 or missing else 0)
