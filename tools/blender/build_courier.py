# Fabrique le Livreur de pizza : .blend, .fbx (modèle, squelette, pistes), texture, pivots (rig.json) et mesures.
# blender -b --factory-startup -P tools/blender/build_courier.py -- [dossier de sortie] [--mesures]
# `--mesures` : mesure sans écrire les fichiers. Échoue si une mesure sort des limites du cahier des charges.
import json
import os
import sys

import bpy
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import courier_anims as anims
import courier_model as model

args = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
WRITE = "--mesures" not in args
folders = [a for a in args if not a.startswith("--")]
OUT = os.path.abspath(folders[0]) if folders else os.path.join(HERE, "..", "..", "assets", "characters", "PizzaCourier")
OUT = os.path.normpath(OUT)
os.makedirs(OUT, exist_ok=True)

# Zone du coup SmashForward (src/shared/Characters/Novice/Moves.luau) : avance, hauteur, rayon
HIT = (3.2, 3.0, 1.7)

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.fps = 60
texture = os.path.join(OUT if WRITE else bpy.app.tempdir, "PizzaCourier.png")
objects, _ = model.build(scene.collection, texture)
bpy.context.view_layer.update()
shape = model.report(objects)
rig = anims.RIG.armature(scene.collection, objects, "PizzaCourier")
rig.animation_data_create()


# Cette méthode permet de lire la position de tous les sommets d'une pièce lorsqu'une image de l'action est affichée.
def vertices(name):
    evaluated = objects[name].evaluated_get(bpy.context.evaluated_depsgraph_get())
    matrix = evaluated.matrix_world
    return [matrix @ v.co for v in evaluated.data.vertices]


# Cette méthode permet de donner une position (repère Blender) dans le repère de Roblox lorsqu'on écrit les pivots.
def roblox(v):
    return [round(v[0], 4), round(v[2], 4), round(-v[1], 4)]


measures = {"model": shape, "clips": {}}
actions = {}
for name in anims.LOOPS:
    poses = anims.clip(name)
    action = bpy.data.actions.new(name)
    action.use_fake_user = True
    rig.animation_data.action = action
    # Une boucle finit sur une copie de sa première image
    keyed = poses + [poses[0]] if anims.LOOPS[name] else poses
    stretch = []
    for frame, pose in enumerate(keyed):
        anims.RIG.reach = 0
        anims.RIG.apply(rig, pose, frame)
        stretch.append(round(anims.RIG.reach, 3))
    # Images clés linéaires : une par tick, le jeu n'interpole qu'entre deux ticks
    for layer in action.layers:
        for strip in layer.strips:
            for bag in strip.channelbags:
                for fcurve in bag.fcurves:
                    for key in fcurve.keyframe_points:
                        key.interpolation = "LINEAR"
    actions[name] = action
    measures["clips"][name] = {"frames": len(keyed) - 1, "loop": anims.LOOPS[name], "reach": max(stretch), "overReach": [i for i, r in enumerate(stretch) if r > 0.999]}


# Cette méthode permet d'afficher une piste enregistrée lorsqu'on la mesure (les mesures lisent le fichier final).
def show(name):
    rig.animation_data.action = actions[name]
    rig.animation_data.action_slot = actions[name].slots[0]


# Course : huit relevés par image ; tant qu'un sommet de la semelle touche le sol, son recul est comparé à RUN_SPEED
show("Run")
SUB, TOUCH = 8, 0.02
frames = []
for step in range(anims.RUN_FRAMES * SUB + 1):
    scene.frame_set(step // SUB, subframe=(step % SUB) / SUB)
    frames.append({side: vertices(side + "Foot") for side in ("Left", "Right")})
stance = []
for side in ("Left", "Right"):
    moves = {}
    for step in range(anims.RUN_FRAMES * SUB):
        a, b = frames[step][side], frames[step + 1][side]
        best = min(range(len(a)), key=lambda k: max(a[k].z, b[k].z))
        if max(a[best].z, b[best].z) < TOUCH:
            moves.setdefault(step // SUB, []).append(a[best].y - b[best].y)
    for frame, values in sorted(moves.items()):
        speed = sum(values) / len(values) * SUB * 60
        stance.append({"foot": side, "frame": frame, "contact": len(values) / SUB, "speed": round(speed, 2), "slip": round(abs(speed / anims.RUN_SPEED - 1), 4)})
half = anims.RUN_FRAMES // 2
measures["clips"]["Run"].update(
    lowestFoot=round(min(v.z for f in frames for vs in f.values() for v in vs), 4),
    groundSpeed=anims.RUN_SPEED,
    playbackRateAt24=round(24 / anims.RUN_SPEED, 3),
    stance=stance,
    slipMiddle=max(s["slip"] for s in stance if s["frame"] % half in (1, 2)),
    slipWorst=max(s["slip"] for s in stance if s["contact"] >= 0.5),
)

# Repos : les semelles ne bougent pas
show("Idle")
start, drift = None, 0
for frame in range(anims.IDLE_FRAMES + 1):
    scene.frame_set(frame)
    now = vertices("LeftFoot") + vertices("RightFoot")
    start = start or now
    drift = max(drift, max((a - b).length for a, b in zip(start, now)))
measures["clips"]["Idle"]["footDrift"] = round(drift, 5)

# Smash : centre du poing droit pendant les images actives, et trajet du poing image par image
show("SmashForward")
path = []
lowest = 0
for frame in range(anims.SMASH_FRAMES + 1):
    scene.frame_set(frame)
    bone = rig.pose.bones["RightHand"]
    fist = bone.matrix @ Vector(model.FIST_CENTER)
    path.append(fist.copy())
    lowest = min(lowest, min(v.z for part in ("LeftFoot", "RightFoot") for v in vertices(part)))
fists = []
for frame in range(anims.STARTUP, anims.STARTUP + anims.ACTIVE):
    p = path[frame]
    distance = ((p.y - HIT[0]) ** 2 + (p.z - HIT[1]) ** 2) ** 0.5
    fists.append({"frame": frame, "forward": round(p.y, 2), "height": round(p.z, 2), "lateral": round(p.x, 2), "distanceToCenter": round(distance, 2), "inside": distance <= HIT[2]})
travel = [(b - a).length for a, b in zip(path, path[1:])]
before = sum(travel[: anims.STARTUP])
measures["clips"]["SmashForward"].update(
    fist=fists,
    lowestFoot=round(lowest, 4),
    fistTravelLast5=round(sum(travel[anims.STARTUP - 5 : anims.STARTUP]) / before, 3),
    fistTravelPerFrame=[round(d, 2) for d in travel[:22]],
)

print("MESURES " + json.dumps(measures))

if WRITE:
    pivots = {
        "comment": "Fabriqué par tools/blender/build_courier.py. Studs, repère du HumanoidRootPart de Roblox (x droite, y haut, -z avant), pose au repos, bras le long du corps.",
        "groundY": -model.ROOT_Z,
        "thigh": round(anims.RIG.thigh, 4),
        "shin": round(anims.RIG.shin, 4),
        "ankleToSole": model.ANKLE_Z,
        "sole": [{"forward": y, "height": z} for y, z in model.SOLE],
        "fistCenterFromWrist": roblox(model.FIST_CENTER),
        "joints": {},
    }
    root = Vector((0, 0, model.ROOT_Z))
    for part, (joint, parent, pivot) in model.JOINTS.items():
        base = anims.RIG.pivot[parent]
        size = objects[part].dimensions
        pivots["joints"][joint] = {"part": part, "parent": parent, "pivot": roblox(Vector(pivot) - root), "fromParentPivot": roblox(Vector(pivot) - base), "size": [round(size.x, 3), round(size.z, 3), round(size.y, 3)]}
    with open(os.path.join(OUT, "rig.json"), "w", encoding="utf-8", newline="\n") as file:
        json.dump(pivots, file, ensure_ascii=False, indent="\t")
        file.write("\n")
    # Fichiers rendus dans la pose de garde, piste de repos active
    show("Idle")
    scene.frame_start, scene.frame_end = 0, anims.IDLE_FRAMES
    scene.frame_set(0)
    for material in bpy.data.materials:
        material.use_fake_user = True
    bpy.data.images["PizzaCourier"].filepath = "//PizzaCourier.png"
    blend = os.path.join(OUT, "PizzaCourier.blend")
    bpy.ops.wm.save_as_mainfile(filepath=blend, compress=True)
    for obj in scene.objects:
        obj.select_set(True)
    bpy.ops.export_scene.fbx(
        filepath=os.path.join(OUT, "PizzaCourier.fbx"),
        use_selection=True,
        object_types={"ARMATURE", "MESH"},
        mesh_smooth_type="FACE",
        add_leaf_bones=False,
        bake_anim_use_nla_strips=False,
        bake_anim_use_all_actions=True,
        bake_anim_simplify_factor=0,
        path_mode="COPY",
        embed_textures=True,
    )

problems = []
if shape["triangles"] > 2700:
    problems.append("trop de triangles")
if any(p["openEdges"] for p in shape["parts"].values()):
    problems.append("maillage ouvert")
if measures["clips"]["Run"]["slipMiddle"] > 0.02 or measures["clips"]["Run"]["slipWorst"] > 0.05:
    problems.append("le pied glisse en course")
if not all(f["inside"] for f in fists):
    problems.append("le poing sort de la zone du coup")
for name, clip in measures["clips"].items():
    if clip["overReach"]:
        problems.append(f"{name} : jambe hors d'atteinte aux images {clip['overReach']}")
print("CONTROLE " + ("; ".join(problems) or "tout est dans les limites"))
sys.exit(1 if problems else 0)
