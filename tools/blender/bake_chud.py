# Cuit le Chud pour le jeu, depuis assets/characters/Chud/Chud.blend et rig.json (build_chud.py). Voir docs/characters.md,
# « Du modèle au jeu ».
# "$B" -b --factory-startup --python-exit-code 1 -P tools/blender/bake_chud.py [-- <dossier des maillages>]
# Écrit deux choses :
# - les dessins, lus par le jeu et commités : src/shared/Drawings/Chud/ (Tracks : pistes, image par image ; Poses : place de
#   chaque pièce dans chaque dessin ; Pieces : liste des pièces). Retoucher une pose ne change que ces fichiers, rien à publier ;
# - les maillages, à publier, non commités : out/drawings/Chud/ (un fichier par pièce, avec son empreinte).
import hashlib
import json
import math
import os
import sys

import bpy

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
sys.path.insert(0, HERE)
sys.dont_write_bytecode = True
import chud_anims as anims  # noqa: E402
import chud_attacks as attacks  # noqa: E402
import chud_front as front  # noqa: E402
import chud_model as model  # noqa: E402
import chud_objects as things  # noqa: E402
import chud_states as states  # noqa: E402

args = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
ASSETS = os.path.join(ROOT, "assets", "characters", "Chud")
DATA = os.path.join(ROOT, "src", "shared", "Drawings", "Chud")
MESHES = os.path.abspath(args[0]) if args else os.path.join(ROOT, "out", "drawings", "Chud")
KINDS = list(model.COLORS)
# Couleur remplacée dans le jeu par celle du joueur : sa partie de chaque pièce est une pièce à elle
PLAYER = "player"
# Partie du corps que montre chaque pièce : tronc et tête (vus de face aussi), ou un membre. Le reste est un accessoire
CORE = {"LowerTorso", "UpperTorso", "Head", "HeadBig", *(name for name, (_, sheets, _) in front.DRAWN.items() if sheets in (front.BODY, front.HEAD))}
LIMBS = {
    side + part: side + limb
    for side in ("Left", "Right")
    for limb, parts in {"Arm": ("UpperArm", "LowerArm", "Hand"), "Leg": ("UpperLeg", "LowerLeg", "Foot")}.items()
    for part in parts
}
# Studio refuse un script de plus de 200 000 caractères
LIMIT = 199000
# Centre de la bulle du bouclier au-dessus des pieds : ShieldConfig.BUBBLE_CENTER × hauteur du corps (bodyHeight)
BUBBLE_CENTER = 2.6

bpy.ops.wm.open_mainfile(filepath=os.path.join(ASSETS, "Chud.blend"))
scene = bpy.context.scene
rig = next(o for o in bpy.data.objects if o.type == "ARMATURE")
os.makedirs(DATA, exist_ok=True)
os.makedirs(MESHES, exist_ok=True)
for old in os.listdir(MESHES):
    if old.endswith(".json"):
        os.remove(os.path.join(MESHES, old))


# Cette fonction permet d'écrire un fichier de données compact lorsqu'il tient dans la limite de Studio. `rows` : une entrée par
# ligne, pour des différences lisibles dans git.
def write(folder, name, data, rows=False):
    if rows:
        dump = lambda value: json.dumps(value, ensure_ascii=False, separators=(",", ":"))  # noqa: E731
        text = "[\n" + ",\n".join(dump(row) for row in data) + "\n]\n"
    else:
        text = json.dumps(data, ensure_ascii=False, separators=(",", ":")) + "\n"
    assert len(text) < LIMIT, (name, len(text))
    with open(os.path.join(folder, name + ".json"), "w", encoding="utf-8", newline="\n") as file:
        file.write(text)


# Cette fonction permet de lire les faces d'une pièce vues de côté (les tranches ne se voient pas de profil) lorsqu'on la
# cuit : un maillage pour ses couleurs fixes, un autre pour ce qui prend la couleur du joueur. Repère de Roblox (x : empilement,
# y : hauteur, z : vers l'arrière), pieds à y = 0. Chaque face a ses sommets : devant et derrière ne les partagent pas.
def meshes_of(obj, matrix):
    mesh = obj.data
    mesh.calc_loop_triangles()
    uv = mesh.uv_layers[0].data
    result = {}
    for tri in mesh.loop_triangles:
        if abs(tri.normal.x) < 0.5:
            continue
        u, v = uv[tri.loops[0]].uv
        kind = KINDS[int(u * 512 // 32) + 16 * int(v * 512 // 32)]
        side = 1 if tri.normal.x > 0 else -1
        target = result.setdefault(PLAYER if kind == PLAYER else "", {"index": {}, "points": [], "colors": [], "triangles": []})
        for i in tri.vertices:
            key = (i, side, kind)
            if key not in target["index"]:
                p = matrix @ mesh.vertices[i].co
                target["index"][key] = len(target["points"]) + 1
                target["points"].append((p.x, p.z, -p.y))
                target["colors"].append(kind)
            target["triangles"].append(target["index"][key])
    return result


# Cette fonction permet d'écrire le maillage d'une pièce, centré, avec son empreinte lorsqu'il est prêt : deux cuissons du même
# dessin donnent la même empreinte, l'outil de publication ne renvoie donc que ce qui a changé.
def bake(owner, tint, data, free):
    name = owner + ("_" + tint if tint else "")
    axes = list(zip(*data["points"]))
    center = [round((min(axis) + max(axis)) / 2, 4) for axis in axes]
    used = sorted(set(data["colors"]))
    content = {
        "vertices": [round(value - middle, 4) + 0.0 for point in data["points"] for value, middle in zip(point, center)],
        "colors": [used.index(kind) + 1 for kind in data["colors"]],
        "palette": [list(model.COLORS[kind]) for kind in used],
        "triangles": data["triangles"],
    }
    digest = hashlib.sha1(json.dumps(content, separators=(",", ":")).encode()).hexdigest()[:12]
    write(MESHES, name, {"name": name, "hash": digest, **content})
    # `half` : demi-étendue de la pièce autour de son centre, dont le jeu tire la boîte touchée pendant un coup (Combat.Hurtbox)
    half = [round((max(axis) - min(axis)) / 2, 4) for axis in axes]
    piece = {"name": name, "owner": owner, "center": center, "half": half}
    if owner in CORE:
        piece["body"] = "Core"
    elif owner in LIMBS:
        piece["body"] = LIMBS[owner]
        if owner.endswith(("Hand", "Foot")):
            piece["tip"] = True
    if tint:
        piece["tint"] = tint
    if free:
        piece["free"] = True
    return piece, len(data["triangles"]) // 3


pieces, triangles = [], 0
for owner in model.JOINTS:
    obj = bpy.data.objects[owner]
    for tint, data in sorted(meshes_of(obj, obj.matrix_basis).items()):
        piece, count = bake(owner, tint, data, False)
        pieces.append(piece)
        triangles += count
# Pièces sans corps, centrées sur l'origine : la bombe, les dessins de l'explosion et le titre
for owner in things.DRAWN:
    obj = bpy.data.objects[owner]
    for tint, data in sorted(meshes_of(obj, obj.matrix_world.to_3x3().to_4x4()).items()):
        piece, count = bake(owner, tint, data, True)
        pieces.append(piece)
        triangles += count

# Dessins : place de chaque pièce montrée (hauteur, recul, angle autour de l'axe latéral, et allongement s'il y en a un)
poses, tracks, worst = [], {}, 0.0
bubble = 0.0
for name in anims.TRACKS:
    action = bpy.data.actions[name]
    rig.animation_data.action = action
    rig.animation_data.action_slot = action.slots[0]
    length = sum(ticks for ticks, _ in anims.TRACKS[name])
    assert round(action.frame_range[1]) == length, name
    frames = []
    for frame in range(length):
        scene.frame_set(frame)
        pose = {}
        for owner in model.JOINTS:
            bone = rig.pose.bones[owner]
            if bone.scale.x < 0.5:
                continue
            m = bone.matrix @ bone.bone.matrix_local.inverted()
            worst = max(worst, abs(m[0][3]), abs(m[0][0] - 1))
            pose[owner] = [round(m[2][3], 4) + 0.0, round(-m[1][3], 4) + 0.0, round(math.atan2(m[2][1], m[1][1]), 5) + 0.0]
            # Accessoire allongé : son facteur, en plus
            stretch = round(math.hypot(m[2][1], m[1][1]), 4)
            if abs(stretch - 1) > 1e-3:
                pose[owner].append(stretch)
            if name in ("Shield", "ShieldStun"):
                obj = bpy.data.objects[owner]
                for vertex in obj.data.vertices:
                    p = m @ obj.matrix_basis @ vertex.co
                    bubble = max(bubble, math.hypot(p.y, p.z - BUBBLE_CENTER))
        if pose not in poses:
            poses.append(pose)
        frames.append(poses.index(pose) + 1)
    tracks[name] = {"loop": anims.LOOPS[name], "frames": frames}
    if name in states.MIRRORED:
        # Images (de, à) que le jeu montre en miroir : le coup frappe derrière lui
        tracks[name]["mirrored"] = [list(span) for span in states.MIRRORED[name]]
    if name in states.HOOKS:
        # Images (de, à) où sa prise pend ailleurs qu'au point habituel, et où
        tracks[name]["hooks"] = [[first, last, round(y, 3), round(z, 3)] for first, last, y, z in states.HOOKS[name]]
assert worst < 1e-4, worst

with open(os.path.join(ASSETS, "rig.json"), encoding="utf-8") as file:
    source = json.load(file)
objects = {key: value for key, value in source["objects"].items() if key != "comment"}
write(DATA, "Pieces", pieces, rows=True)
write(DATA, "Poses", poses, rows=True)
write(
    DATA,
    "Tracks",
    {
        "tracks": tracks,
        "leads": anims.LEADS,
        "chargeLevels": source["props"]["chargeLevels"],
        "objects": objects,
        # Point où il tient sa proie, dans son repère (avance, hauteur), et rayon de la bulle qui le contient accroupi
        "hook": list(states.PREY),
        "bubbleRadius": round(bubble, 2),
    },
)
print("CUISSON", json.dumps({"pieces": len(pieces), "triangles": triangles, "drawings": len(poses), "tracks": len(tracks), "bubble": round(bubble, 3), "offPlane": worst}))
