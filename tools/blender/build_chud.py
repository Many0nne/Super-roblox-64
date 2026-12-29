# Fabrique le Chud : .blend, .fbx (modèle, squelette, pistes), texture, pivots et accessoires (rig.json), mesures.
# blender -b --factory-startup -P tools/blender/build_chud.py -- [dossier de sortie] [--mesures] [--tete B]
# `--mesures` : mesure sans écrire les fichiers. Code de sortie 1 si une mesure sort des limites.
import json
import math
import os
import sys

import bpy
import numpy as np
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import chud_anims as anims
import chud_model as model

args = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
VERSION = args.pop(args.index("--tete") + 1) if "--tete" in args else "A"
WRITE = "--mesures" not in args
folders = [a for a in args if not a.startswith("--")]
OUT = os.path.normpath(os.path.abspath(folders[0]) if folders else os.path.join(HERE, "..", "..", "assets", "characters", "Chud"))
if WRITE:
    os.makedirs(OUT, exist_ok=True)

# Zones du coup SmashForward (src/shared/Characters/Novice/Moves.luau) : avance, hauteur, rayon
HITS = ((3.2, 3.0, 1.7), (1.4, 3.0, 1.3))

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.fps = 60
objects, _ = model.build(scene.collection, os.path.join(OUT if WRITE else bpy.app.tempdir, "Chud.png"), VERSION)
bpy.context.view_layer.update()
shape = model.report(objects)
rig = anims.RIG.armature(scene.collection, objects, "Chud")
rig.animation_data_create()

# Une image clé par changement de pose, sans interpolation ; une boucle finit sur une copie de sa première image
actions, tracks = {}, {}
for name in anims.TRACKS:
    action = bpy.data.actions.new(name)
    action.use_fake_user = True
    rig.animation_data.action = action
    keys, length = anims.keys(name)
    last = keys[0][1] if anims.LOOPS[name] else keys[-1][1]
    stretched, longest = [], 0
    for frame, pose in keys + [(length, last)]:
        anims.RIG.reach = 0
        anims.RIG.apply(rig, pose, frame)
        longest = max(longest, anims.RIG.reach)
        stretched += [frame] if anims.RIG.reach > 0.999 else []
    for layer in action.layers:
        for strip in layer.strips:
            for bag in strip.channelbags:
                for fcurve in bag.fcurves:
                    for key in fcurve.keyframe_points:
                        key.interpolation = "CONSTANT"
    actions[name] = action
    tracks[name] = {"frames": length, "loop": anims.LOOPS[name], "drawings": len(anims.drawings(name)), "holds": [ticks for ticks, _ in anims.TRACKS[name]], "reach": round(longest, 3), "overReach": stretched}


# Cette méthode permet d'afficher une piste enregistrée lorsqu'on la mesure (les mesures lisent le fichier final).
def show(name):
    rig.animation_data.action = actions[name]
    rig.animation_data.action_slot = actions[name].slots[0]


# Cette méthode permet de lire les triangles d'une pièce vus d'un côté : sommets et nature (1 noir, 2 clair, 3 filet).
def flat_faces(name, side):
    mesh = objects[name].data
    uv = mesh.uv_layers[0].data
    # Nature lue dans la case de texture de chaque face, qui suit l'ordre de COLORS
    order = list(model.COLORS)
    result = []
    for face in mesh.polygons:
        if face.normal.x * side < 0.5:
            continue
        u, v = uv[face.loop_start].uv
        color = order[int(u * 512 // 32) + 16 * int(v * 512 // 32)]
        result.append((tuple(face.vertices), {"ink": 1, "rim": 3}.get(color, 2)))
    return result


FACES = {(name, side): flat_faces(name, side) for name in objects for side in (1, -1)}
CORNERS = {name: np.array([[*v.co, 1] for v in obj.data.vertices]) for name, obj in objects.items()}
STEP = 0.02
Y0, Z0, COLS, ROWS = -4.6, -0.2, 520, 350


# Cette méthode permet de dessiner la pose affichée sur une grille, vue de profil sans perspective : nature du dessus.
def raster(names, side):
    depth = np.full((ROWS, COLS), -9.0)
    kind = np.zeros((ROWS, COLS), dtype=np.int8)
    for name in names:
        bone = rig.pose.bones[name]
        if bone.scale.x < 0.5:
            continue
        matrix = bone.matrix @ bone.bone.matrix_local.inverted() @ objects[name].matrix_basis
        points = (CORNERS[name] @ np.array(matrix).T).tolist()
        for corners, nature in FACES[name, side]:
            (ax, ay, az, _), (_, by, bz, _), (_, cy, cz, _) = (points[i] for i in corners)
            area = (by - ay) * (cz - az) - (cy - ay) * (bz - az)
            if abs(area) < 1e-9:
                continue
            c0 = max(math.ceil((min(ay, by, cy) - Y0) / STEP), 0)
            c1 = min(math.floor((max(ay, by, cy) - Y0) / STEP), COLS - 1)
            r0 = max(math.ceil((min(az, bz, cz) - Z0) / STEP), 0)
            r1 = min(math.floor((max(az, bz, cz) - Z0) / STEP), ROWS - 1)
            if c1 < c0 or r1 < r0:
                continue
            y = Y0 + np.arange(c0, c1 + 1) * STEP - ay
            z = (Z0 + np.arange(r0, r1 + 1) * STEP - az)[:, None]
            u = (y * (cz - az) - (cy - ay) * z) / area
            v = ((by - ay) * z - y * (bz - az)) / area
            x = side * ax
            view = depth[r0 : r1 + 1, c0 : c1 + 1]
            hit = (u >= -1e-6) & (v >= -1e-6) & (u + v <= 1 + 1e-6) & (x > view)
            view[hit] = x
            kind[r0 : r1 + 1, c0 : c1 + 1][hit] = nature
    return kind


# Cette méthode permet de compter les endroits où un aplat clair touche le fond sans trait entre les deux : un trou.
def open_outline(kind):
    light, empty = kind == 2, kind == 0
    touch = np.zeros_like(light)
    touch[1:] |= light[1:] & empty[:-1]
    touch[:-1] |= light[:-1] & empty[1:]
    touch[:, 1:] |= light[:, 1:] & empty[:, :-1]
    touch[:, :-1] |= light[:, :-1] & empty[:, 1:]
    return int(touch.sum())


# Cette méthode permet de mesurer la part d'un cercle couverte par ce qui est dessiné lorsqu'on juge la zone de frappe.
def covered(kind, circle):
    y = Y0 + np.arange(COLS) * STEP
    z = (Z0 + np.arange(ROWS) * STEP)[:, None]
    inside = (y - circle[0]) ** 2 + (z - circle[1]) ** 2 <= circle[2] ** 2
    return round(float((kind[inside] > 0).mean()), 2)


# Cette méthode permet de séparer un dessin en volumes d'un seul tenant lorsqu'on juge si la masse tient au corps : surface
# de chacun (studs carrés), du plus grand au plus petit.
def volumes(kind):
    left = {(int(r), int(c)) for r, c in np.argwhere(kind > 0)}
    sizes = []
    while left:
        stack, count = [left.pop()], 0
        while stack:
            r, c = stack.pop()
            count += 1
            for near in ((r + 1, c), (r - 1, c), (r, c + 1), (r, c - 1)):
                if near in left:
                    left.remove(near)
                    stack.append(near)
        sizes.append(round(count * STEP**2, 2))
    return sorted(sizes, reverse=True)


# Cette méthode permet de lire l'étendue vers l'avant et vers l'arrière d'un dessin sur la grille.
def reach_of(kind):
    columns = np.nonzero((kind > 0).any(axis=0))[0]
    return round(Y0 + columns[0] * STEP, 2), round(Y0 + columns[-1] * STEP, 2)


# Contour : chaque pose des quatre pistes, des deux côtés, corps seul puis avec les jetons ; planéité au passage
holes, tilt, crossed, moved = {}, 0.0, 0, 0.0
for name in anims.TRACKS:
    show(name)
    seen = []
    for frame, pose in anims.keys(name)[0]:
        # Une pose reprise plus loin dans la piste ne se contrôle qu'une fois
        if pose in seen:
            continue
        seen.append(pose)
        scene.frame_set(frame)
        for part in model.BODY:
            tilt = max(tilt, abs(rig.pose.bones[part].matrix.to_3x3().col[0].x - 1))
        props = any(rig.pose.bones[prop].scale.x > 0.5 for prop in model.CHIPS)
        if props:
            for pair in (("ChipsA", "ChipsC"), ("ChipsB", "ChipsD")):
                a, b = (raster([prop], 1) == 2 for prop in pair)
                crossed = max(crossed, int((a & b).sum()))
        for side in (1, -1):
            count = open_outline(raster((*model.BODY, "Tear"), side)) + (open_outline(raster(model.JOINTS, side)) if props else 0)
            if count:
                holes[f"{name} {frame} {'droite' if side > 0 else 'gauche'}"] = count

# Rythme : rien ne bouge pendant une tenue, et la silhouette change beaucoup d'un dessin au suivant (part des pixels qui
# diffèrent dans la réunion des deux silhouettes). Le smash enchaîne sur la charge et rend la main au repos.
ink = {}
for name in anims.TRACKS:
    show(name)
    for index, (start, _) in enumerate(anims.keys(name)[0]):
        held = []
        for frame in (start, start + anims.TRACKS[name][index][0] - 1):
            scene.frame_set(frame)
            held.append([list(row) for part in model.JOINTS for row in rig.pose.bones[part].matrix])
        moved = max(moved, float(np.abs(np.array(held[0]) - np.array(held[1])).max()))
        ink[name, index] = raster(model.JOINTS, 1) > 0


# Cette méthode permet de comparer deux silhouettes lorsqu'on juge un changement de dessin (0 : identiques, 1 : disjointes).
def change(a, b):
    return round(float((ink[a] ^ ink[b]).sum() / (ink[a] | ink[b]).sum()), 2)


changes = {}
for name in anims.TRACKS:
    count = len(anims.TRACKS[name])
    pairs = [(i, (i + 1) % count) for i in range(count if anims.LOOPS[name] else count - 1)] if count > 1 else []
    changes[name] = [change((name, a), (name, b)) for a, b in pairs]
changes["charge -> SmashForward"] = change(("SmashForwardCharge", 0), ("SmashForward", 0))
changes["SmashForward -> Idle"] = change(("SmashForward", len(anims.TRACKS["SmashForward"]) - 1), ("Idle", 0))

# Course : place du pied posé dans le monde, dessin par dessin. Tenu, il avance avec le corps (recul admis, imprimé) ; si le
# même pied reste posé au dessin suivant, il doit retomber au même point
show("Run")
slips, jumps, lowest, before = [], [], 9, {}
for index, (start, _) in enumerate(anims.keys("Run")[0]):
    scene.frame_set(start)
    ticks, down = anims.TRACKS["Run"][index][0], {}
    for side in ("Left", "Right"):
        bone = rig.pose.bones[side + "Foot"]
        world = bone.matrix @ bone.bone.matrix_local.inverted()
        low = min((world @ Vector((0, y, z))).z for y, z in model.SOLE)
        lowest = min(lowest, low)
        if low < 0.02:
            # Point de contact : l'avant de la plante, sur lequel le pied roule
            down[side] = (world @ Vector((0, 0.42, 0))).y + start * anims.RUN_SPEED / 60
            slips.append(((ticks - 1) * anims.RUN_SPEED / 60, ticks))
            if side in before:
                jumps.append(abs(down[side] - before[side]))
    before = down
tracks["Run"].update(groundSpeed=anims.RUN_SPEED, contactTicks=max(t for _, t in slips), slipWhileHeld=round(max(s for s, _ in slips), 3), slipBetweenPoses=round(max(jumps, default=0), 4), lowestFoot=round(lowest, 3))

# Smash : étendue de la silhouette et zone couverte, pose par pose, à pleine charge et sans charge
show("SmashForward")
rows = []
full, quick = list(model.JOINTS), [p for p in model.JOINTS if p not in ("ChipsB", "ChipsC", "ChipsD")]
for frame, _ in anims.keys("SmashForward")[0]:
    scene.frame_set(frame)
    row = {"frame": frame, "body": reach_of(raster(model.BODY, 1))}
    for label, names in (("full", full), ("quick", quick)):
        kind = raster(names, 1)
        row[label] = {"extent": reach_of(kind), "zones": [covered(kind, h) for h in HITS], "volumes": volumes(kind)}
    rows.append(row)
impact = next(r for r in rows if r["frame"] == anims.STARTUP)
wind = min((r for r in rows if r["frame"] < anims.STARTUP), key=lambda r: r["body"][0])
after = next(f for f, _ in anims.keys("SmashForward")[0] if f > anims.STARTUP)
tracks["SmashForward"].update(rows=rows)

# Charge : surface de la pile à chaque palier
show("SmashForwardCharge")
scene.frame_set(0)
levels = []
for count in range(1, len(anims.LEVELS) + 1):
    kind = raster([prop for _, prop in anims.LEVELS[:count]], 1)
    top = np.nonzero((kind > 0).any(axis=1))[0][-1]
    levels.append({"from": anims.LEVELS[count - 1][0], "area": round(float((kind > 0).sum()) * STEP**2, 2), "top": round(Z0 + top * STEP, 2), "extent": reach_of(kind)})
tracks["SmashForwardCharge"]["levels"] = levels

joints = {name: list(model.JOINTS[name][2]) for name in model.BODY}
CHECKS = {
    "hauteur entre 5 et 5,5 studs": 5.0 <= shape["height"] <= 5.5,
    "épaisseur de 0,55 stud au plus": shape["thickness"] <= 0.55,
    "6 000 triangles au plus pour le corps": shape["bodyTriangles"] <= 6000,
    "maillages fermés": not any(p["openEdges"] for p in shape["parts"].values()),
    "15 pièces du R15": len(joints) == 15,
    "corps toujours dans le plan": tilt < 1e-5,
    "contour sans trou": not holes,
    "durées 15 / 3 / 30, impact figé pendant toute la fenêtre active": tracks["SmashForward"]["frames"] == 48 and rows[1]["frame"] == anims.STARTUP and after >= anims.STARTUP + anims.ACTIVE,
    "nombre de dessins par piste": all(tracks[name]["drawings"] <= most for name, most in anims.DRAWINGS.items()) and set(anims.DRAWINGS) == set(anims.TRACKS),
    "repos : dessins tenus 24 à 30 images": all(anims.IDLE_HOLD[0] <= ticks <= anims.IDLE_HOLD[1] for ticks in tracks["Idle"]["holds"]),
    "rien ne bouge pendant une tenue": moved < 1e-6,
    "silhouette : 25 % de changement au moins à chaque dessin": all(c >= 0.25 for value in changes.values() for c in (value if isinstance(value, list) else [value])),
    "larme : seulement dans l'effondrement": [i for i, (_, pose) in enumerate(anims.TRACKS["SmashForward"]) if pose.get("Tear_on")] == [len(anims.TRACKS["SmashForward"]) - 1] and not anims.RIG.tear and not any(pose.get("Tear_on") for name in ("Idle", "Run", "SmashForwardCharge") for _, pose in anims.TRACKS[name]),
    "impact : plus grande extension de la piste": all(impact[k]["extent"][1] >= max(r[k]["extent"][1] for r in rows) for k in ("full", "quick")),
    "impact : silhouette jusqu'à 4,7 studs devant": min(impact[k]["extent"][1] for k in ("full", "quick")) >= 4.7,
    "armement : corps 0,9 stud plus en arrière qu'à l'impact": impact["body"][0] - wind["body"][0] >= 0.9,
    "zone avancée couverte (pleine charge 64 %, sans charge 40 %)": impact["full"]["zones"][0] >= 0.64 and impact["quick"]["zones"][0] >= 0.40,
    # La masse poussée est d'un seul tenant avec le corps ; trois jetons détachés au plus
    "masse d'un seul volume avec le corps": len(impact["quick"]["volumes"]) <= 4 and all(v < 0.5 for v in impact["quick"]["volumes"][1:]),
    "zone proche couverte à 60 %": impact["quick"]["zones"][1] >= 0.60,
    "au moins trois paliers, 20 % de surface en plus à chacun": len(levels) >= 3 and all(b["area"] >= a["area"] * 1.2 for a, b in zip(levels, levels[1:])),
    "pied posé : revient au même point d'une pose à l'autre": tracks["Run"]["slipBetweenPoses"] <= 0.02,
    # Le pied glisse avec le dessin tenu : c'est le style. La limite empêche d'allonger la tenue au sol
    "pied posé : tenue de 5 ticks au plus, 1,6 stud de recul": tracks["Run"]["contactTicks"] <= 5 and tracks["Run"]["slipWhileHeld"] <= 1.62,
    "pieds au-dessus du sol": lowest >= -0.01,
    "jambes à portée": not any(t["overReach"] for t in tracks.values()),
    "jetons d'un même plan sans recouvrement": crossed <= 3,
}
print("MESURES " + json.dumps({"head": VERSION, "model": shape, "flatness": tilt, "holes": holes, "chipsCrossed": crossed, "movedWhileHeld": moved, "changes": changes, "clips": tracks}, ensure_ascii=False))

if WRITE:
    # Cette méthode permet de donner une position (repère Blender) dans le repère de Roblox lorsqu'on écrit les pivots.
    def roblox(v):
        return [round(v[0], 4), round(v[2], 4), round(-v[1], 4)]

    data = {
        "comment": "Fabriqué par tools/blender/build_chud.py. Studs, repère du HumanoidRootPart de Roblox (x droite, y haut, -z avant), pose au repos, bras le long du corps. Pistes en interpolation constante.",
        "head": VERSION,
        "groundY": -model.ROOT_Z,
        "thigh": round(anims.RIG.thigh, 4),
        "shin": round(anims.RIG.shin, 4),
        "ankleToSole": model.ANKLE_Z,
        "sole": [{"forward": y, "height": z} for y, z in model.SOLE],
        "fistCenterFromWrist": roblox(model.FIST_CENTER),
        "joints": {},
        "props": {
            "comment": "Pièces masquables, cachées par défaut. chargeLevels : étage visible dès que la charge atteint ce tick, gardé jusqu'à la fin de la frappe. visible : images de SmashForward où la pièce existe (un étage non chargé reste caché). La larme (Tear) ne se montre que dans l'effondrement du smash.",
            "chargeLevels": [{"fromTick": tick, "part": prop} for tick, prop in anims.LEVELS],
            "visible": {},
        },
    }
    smash = anims.clip("SmashForward")
    for prop in model.PROPS:
        shown = [i for i, pose in enumerate(smash) if pose.get(prop + "_on")]
        data["props"]["visible"][prop] = [shown[0], shown[-1]]
    root = Vector((0, 0, model.ROOT_Z))
    for part, (joint, parent, pivot) in model.JOINTS.items():
        corners = [v.co for v in objects[part].data.vertices]
        size = Vector([max(c[i] for c in corners) - min(c[i] for c in corners) for i in range(3)])
        data["joints"][joint] = {"part": part, "parent": parent, "pivot": roblox(Vector(pivot) - root), "fromParentPivot": roblox(Vector(pivot) - anims.RIG.pivot[parent]), "size": [round(size.x, 3), round(size.z, 3), round(size.y, 3)]}
    with open(os.path.join(OUT, "rig.json"), "w", encoding="utf-8", newline="\n") as file:
        json.dump(data, file, ensure_ascii=False, indent="\t")
        file.write("\n")
    show("Idle")
    scene.frame_start, scene.frame_end = 0, tracks["Idle"]["frames"]
    scene.frame_set(0)
    for material in bpy.data.materials:
        material.use_fake_user = True
    bpy.data.images["Chud"].filepath = "//Chud.png"
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, "Chud.blend"), compress=True)
    for obj in scene.objects:
        obj.select_set(True)
    bpy.ops.export_scene.fbx(
        filepath=os.path.join(OUT, "Chud.fbx"),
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

problems = [name for name, passed in CHECKS.items() if not passed]
print("CONTROLE " + ("; ".join(problems) or "tout est dans les limites"))
sys.exit(1 if problems else 0)
