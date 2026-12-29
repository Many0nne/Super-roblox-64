# Fabrique le Livreur de pizza : .blend, .fbx (modèle, squelette, pistes), texture, pivots (rig.json) et mesures, plus
# ce que le jeu importe : maillages seuls (.glb) et pistes en transformations d'articulations (clips.json, non suivi).
# blender -b --factory-startup -P tools/blender/build_courier.py -- [dossier de sortie] [--mesures]
# `--mesures` : mesure sans écrire les fichiers. Échoue si une mesure sort des limites du cahier des charges.
import json
import math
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


# Cette méthode permet de passer un décalage et un quaternion de Blender dans le repère de Roblox (x droite, y haut, -z
# avant) lorsqu'on écrit une piste pour le jeu.
def roblox_transform(offset, q):
    return [round(v, 5) for v in (offset[0], offset[2], -offset[1], q.x, q.z, -q.y, q.w)]


measures = {"model": shape, "clips": {}}
actions = {}
game_clips = {}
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
    game_clips[name] = {"loop": anims.LOOPS[name], "frames": [{part: roblox_transform(*value) for part, value in anims.RIG.locals(anims.RIG.solve(pose)).items()} for pose in keyed]}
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

# Cette méthode permet de mesurer la part du buste cachée par le sac, vue de profil (côté droit), sur une grille.
def torso_hidden(step=0.05):
    # Cette méthode permet de projeter une pièce sur la grille lorsqu'on compare ce qui est le plus près de la caméra.
    def raster(name):
        depth = {}
        points = vertices(name)
        for face in objects[name].data.polygons:
            a, b, c = (points[i] for i in face.vertices)
            area = (b.y - a.y) * (c.z - a.z) - (c.y - a.y) * (b.z - a.z)
            if abs(area) < 1e-9:
                continue
            for row in range(math.floor(min(a.z, b.z, c.z) / step), math.ceil(max(a.z, b.z, c.z) / step) + 1):
                for col in range(math.floor(min(a.y, b.y, c.y) / step), math.ceil(max(a.y, b.y, c.y) / step) + 1):
                    y, z = col * step, row * step
                    u = ((y - a.y) * (c.z - a.z) - (c.y - a.y) * (z - a.z)) / area
                    v = ((b.y - a.y) * (z - a.z) - (y - a.y) * (b.z - a.z)) / area
                    if u >= 0 and v >= 0 and u + v <= 1:
                        x = a.x + u * (b.x - a.x) + v * (c.x - a.x)
                        depth[(col, row)] = max(depth.get((col, row), -99), x)
        return depth

    torso, bag = raster("UpperTorso"), raster("Bag")
    return sum(1 for cell, x in torso.items() if bag.get(cell, -99) > x) / len(torso)


# Cette méthode permet de lire le centre d'un poing lorsqu'une image est affichée.
def fist_center(side):
    return (rig.pose.bones[side + "Hand"].matrix @ Vector(model.FIST_CENTER)).copy()


# Repos : semelles immobiles, garde resserrée, rebond du bassin
show("Idle")
start, drift, guard, hips = None, 0, [], []
for frame in range(anims.IDLE_FRAMES + 1):
    scene.frame_set(frame)
    now = vertices("LeftFoot") + vertices("RightFoot")
    start = start or now
    drift = max(drift, max((a - b).length for a, b in zip(start, now)))
    left, right = fist_center("Left"), fist_center("Right")
    guard.append((left.y, left.z, right.y, right.z, max(v.y for v in vertices("LeftHand"))))
    hips.append(rig.pose.bones["LowerTorso"].matrix.translation.z)
measures["clips"]["Idle"].update(
    footDrift=round(drift, 5),
    hipBounce=round(max(hips) - min(hips), 3),
    leftFist=[[round(f(g[i] for g in guard), 2) for f in (min, max)] for i in (0, 1)],
    rightFist=[[round(f(g[i] for g in guard), 2) for f in (min, max)] for i in (2, 3)],
    leftFistFront=round(max(g[4] for g in guard), 2),
)

# Smash : poing droit, silhouette vers l'avant, écart des pieds, torsion et sac, image par image
show("SmashForward")
rows, path, lowest, hidden, overlap = [], [], 0, {}, {"RightLowerArm": 9, "RightHand": 9}
for frame in range(anims.SMASH_FRAMES + 1):
    scene.frame_set(frame)
    fist = fist_center("Right")
    path.append(fist)
    front = {name: max(v.y for v in vertices(name)) for name in objects}
    lowest = min(lowest, min(v.z for part in ("LeftFoot", "RightFoot") for v in vertices(part)))
    ankles = [rig.pose.bones[part].matrix.translation.copy() for part in ("LeftFoot", "RightFoot")]
    turns = [math.degrees(math.atan2(-m[0][1], m[1][1])) for m in (rig.pose.bones[p].matrix.to_3x3() for p in ("LowerTorso", "UpperTorso"))]
    rows.append({
        "frame": frame,
        "fist": [round(fist.y, 2), round(fist.z, 2)],
        "front": round(max(v for name, v in front.items() if name != "Cap"), 2),
        "frontPart": max((n for n in front if n != "Cap"), key=front.get),
        "beyondVisor": round(front["RightHand"] - front["Cap"], 2),
        "ankles": [round(ankles[0].y - ankles[1].y, 2), round((ankles[0] - ankles[1]).length, 2)],
        "yaw": [round(t) for t in turns],
    })
    # Chevauchement au coude et au poignet, le long de la pièce qui porte l'autre (négatif : trou)
    for parent, part in (("RightUpperArm", "RightLowerArm"), ("RightLowerArm", "RightHand")):
        inverse = rig.pose.bones[parent].matrix.inverted()
        gap = max((inverse @ v).z for v in vertices(part)) - min((inverse @ v).z for v in vertices(parent))
        overlap[part] = min(overlap[part], gap)
    if frame in (15, 16, 17, 20, 23):
        hidden[frame] = round(torso_hidden(), 2)
hit = [rows[f] for f in range(anims.STARTUP, anims.STARTUP + anims.ACTIVE)]
for row in hit:
    row["distanceToCenter"] = round(math.hypot(row["fist"][0] - HIT[0], row["fist"][1] - HIT[1]), 2)
travel = [(b - a).length for a, b in zip(path, path[1:])]
smash = measures["clips"]["SmashForward"]
smash.update(
    frontBeforeStrike=max(r["front"] for r in rows[:12]),
    frontBeforeStrikeAt=max((r["front"], r["frontPart"], r["frame"]) for r in rows[:12]),
    cocked=rows[10]["fist"],
    impact=hit,
    hold=[rows[f] for f in (20, 23)],
    torsoHidden=hidden,
    armOverlap={part: round(value, 3) for part, value in overlap.items()},
    stretch=round(max(p.get("ra_st", 0) for p in anims.clip("SmashForward")), 2),
    lowestFoot=round(lowest, 4),
    fistTravelLast5=round(sum(travel[anims.STARTUP - 5 : anims.STARTUP]) / sum(travel[: anims.STARTUP]), 3),
)
hold = rows[anims.STARTUP : 24]
CHECKS = {
    "rien devant 1,6 stud avant l'image 12": smash["frontBeforeStrike"] <= 1.6,
    "poing armé haut et loin derrière": rows[10]["fist"][0] <= -1.8 and rows[10]["fist"][1] >= 3.0,
    "poing entre 3,8 et 4,4 devant à l'impact": all(3.8 <= r["fist"][0] <= 4.4 for r in hit),
    "poing entre 2,7 et 3,3 de haut à l'impact": all(2.7 <= r["fist"][1] <= 3.3 for r in hit),
    "poing dans la zone du coup": all(r["distanceToCenter"] <= HIT[2] for r in hit),
    "poing 1 stud devant la visière": all(r["beyondVisor"] >= 1 for r in hit),
    "bras sans trou à l'étirement": min(overlap.values()) >= 0.03,
    "étirement de 0,45 au plus": smash["stretch"] <= 0.45,
    # 2,9 studs visés, hors d'atteinte : deux jambes de 1,32 stud, bassin assez haut pour frapper à 2,7 studs
    "2,35 studs entre les chevilles à l'impact": all(r["ankles"][1] >= 2.35 for r in hit),
    "lacet buste + bassin de 50 degrés au plus": all(sum(r["yaw"]) <= 50 for r in hold),
    "sac sur un tiers du buste au plus": max(hidden.values()) <= 0.34,
    "garde : poing gauche à 1,6 au plus": measures["clips"]["Idle"]["leftFist"][0][1] <= 1.6,
}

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
        # Taille au repos, lue sur le maillage : les dimensions de l'objet suivent la pose affichée
        corners = [v.co for v in objects[part].data.vertices]
        low, high = (Vector([pick(c[i] for c in corners) for i in range(3)]) for pick in (min, max))
        size = high - low
        pivots["joints"][joint] = {"part": part, "parent": parent, "pivot": roblox(Vector(pivot) - root), "fromParentPivot": roblox(Vector(pivot) - base), "size": [round(size.x, 4), round(size.z, 4), round(size.y, 4)], "center": roblox((low + high) / 2)}
    with open(os.path.join(OUT, "rig.json"), "w", encoding="utf-8", newline="\n") as file:
        json.dump(pivots, file, ensure_ascii=False, indent="\t")
        file.write("\n")
    # Le même squelette en module Luau, lu par le jeu (Server.CharacterModel)
    lines = ["-- Squelette du Livreur de pizza, fabriqué par tools/blender/build_courier.py : ne pas modifier à la main. Studs,", "-- repère de Roblox (x droite, y haut, -z avant), pose au repos. `offset` : articulation depuis celle de la pièce", "-- parente ; `center` : centre de la pièce depuis son articulation ; `sole` : profil de la semelle depuis la cheville", "-- (avance, hauteur). Un parent vient toujours avant ses enfants.", "return {", f"\trootHeight = {model.ROOT_Z:g},", "\tparts = {"]
    for joint, data in pivots["joints"].items():
        lines += ["\t\t{", f'\t\t\tname = "{data["part"]}",', f'\t\t\tjoint = "{joint}",', f'\t\t\tparent = "{data["parent"]}",']
        for key, source in (("offset", "fromParentPivot"), ("center", "center"), ("size", "size")):
            lines.append(f"\t\t\t{key} = {{ " + ", ".join(f"{v + 0.0:g}" if abs(v) > 1e-6 else "0" for v in data[source]) + " },")
        lines.append("\t\t},")
    lines += ["\t},", "\tsole = {"]
    lines += [f"\t\t{{ {y:g}, {round(z - model.ANKLE_Z, 4):g} }}," for y, z in model.SOLE]
    lines += ["\t},", "}", ""]
    # Un essai dans un autre dossier ne touche pas au squelette du jeu
    module = os.path.join(OUT if folders else os.path.join(HERE, "..", "..", "src", "shared", "Characters", "PizzaCourier"), "Rig.luau")
    with open(module, "w", encoding="utf-8", newline="\r\n") as file:
        file.write("\n".join(lines))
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
    with open(os.path.join(OUT, "clips.json"), "w", encoding="utf-8", newline="\n") as file:
        json.dump({"fps": 60, "clips": game_clips}, file, separators=(",", ":"))
    # Maillages pour le jeu, après le .blend et le .fbx : pose au repos, un seul matériau par pièce (avec deux, l'import
    # de Roblox couperait la pièce en deux MeshPart) et sans texture (publiée à part, pour garder sa transparence)
    plain = bpy.data.materials.new("Mesh")
    meshes = []
    for part, obj in objects.items():
        copy = bpy.data.objects.new("Mesh_" + part, obj.data.copy())
        copy.data.name = part
        copy.data.materials.clear()
        copy.data.materials.append(plain)
        for face in copy.data.polygons:
            face.material_index = 0
        copy.location = model.JOINTS[part][2]
        scene.collection.objects.link(copy)
        meshes.append(copy)
    for obj in scene.objects:
        obj.select_set(obj in meshes)
    bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, "PizzaCourier.glb"), export_format="GLB", use_selection=True, export_animations=False, export_yup=True, export_materials="EXPORT")

problems = []
if shape["triangles"] > 2700:
    problems.append("trop de triangles")
if any(p["openEdges"] for p in shape["parts"].values()):
    problems.append("maillage ouvert")
if measures["clips"]["Run"]["slipMiddle"] > 0.02 or measures["clips"]["Run"]["slipWorst"] > 0.05:
    problems.append("le pied glisse en course")
problems += [name for name, passed in CHECKS.items() if not passed]
for name, clip in measures["clips"].items():
    if clip["overReach"]:
        problems.append(f"{name} : jambe hors d'atteinte aux images {clip['overReach']}")
print("CONTROLE " + ("; ".join(problems) or "tout est dans les limites"))
sys.exit(1 if problems else 0)
