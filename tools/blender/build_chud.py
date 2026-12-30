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
import chud_attacks as attacks
import chud_model as model
import chud_objects as things
import chud_states as states
import slim_fbx

args = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
VERSION = args.pop(args.index("--tete") + 1) if "--tete" in args else "A"
WRITE = "--mesures" not in args
folders = [a for a in args if not a.startswith("--")]
OUT = os.path.normpath(os.path.abspath(folders[0]) if folders else os.path.join(HERE, "..", "..", "assets", "characters", "Chud"))
if WRITE:
    os.makedirs(OUT, exist_ok=True)

# Zones du coup SmashForward : avance, hauteur, rayon, première et dernière image (à partir de 1), celles du corps à part
HITS = [(zone["x"], zone["y"], zone["radius"], zone["from"], zone["to"]) for zone in attacks.MOVES["SmashForward"]["zones"] if not zone["body"]]

STATS = anims.game_stats()

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.fps = 60
objects, materials = model.build(scene.collection, os.path.join(OUT if WRITE else bpy.app.tempdir, "Chud.png"), VERSION)
bpy.context.view_layer.update()
shape = model.report(objects)
rig = anims.RIG.armature(scene.collection, objects, "Chud")
free = model.build_objects(scene.collection, materials)
shapes = {**objects, **free}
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
    mesh = shapes[name].data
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


FACES = {(name, side): flat_faces(name, side) for name in shapes for side in (1, -1)}
# Les mêmes, en tableaux : sommets de chaque triangle, et sa nature
TRIANGLES = {key: (np.array([corners for corners, _ in faces]), [nature for _, nature in faces]) for key, faces in FACES.items()}
CORNERS = {name: np.array([[*v.co, 1] for v in obj.data.vertices]) for name, obj in shapes.items()}
STEP = 0.02
Y0, Z0, COLS, ROWS = -6.0, -2.8, 760, 600


# Cette méthode permet de dessiner la pose affichée sur une grille, vue de profil sans perspective : nature du dessus. `under` :
# grille (profondeur, nature) déjà dessinée, sur laquelle ajouter des pièces ; `layers` rend les deux grilles.
def raster(names, side, under=None, layers=False):
    shown = [(name, rig.pose.bones[name]) for name in names if rig.pose.bones[name].scale.x >= 0.5]
    places = {name: np.array(bone.matrix @ bone.bone.matrix_local.inverted() @ objects[name].matrix_basis) for name, bone in shown}
    # Un dessin déjà tracé (mêmes pièces aux mêmes places) est repris tel quel
    key = (side, under[2] if under else None, frozenset((name, place.tobytes()) for name, place in places.items()))
    if key not in DONE:
        DONE[key] = (*trace(places, side, under), key)
    return DONE[key] if layers else DONE[key][1]


DONE = {}


# Cette méthode permet de tracer des pièces placées (`places` : pièce -> matrice) lorsque le dessin n'existe pas encore.
def trace(places, side, under):
    depth = under[0].copy() if under else np.full((ROWS, COLS), -9.0)
    kind = under[1].copy() if under else np.zeros((ROWS, COLS), dtype=np.int8)
    for name, place in places.items():
        index, natures = TRIANGLES[name, side]
        # Coins en cases de la grille ; les triangles qui ne contiennent aucun centre de case sont sautés
        points = (CORNERS[name] @ place.T)[:, :3]
        y, z, x = (points[:, 1] - Y0) / STEP, (points[:, 2] - Z0) / STEP, points[:, 0] * side
        ty, tz = y[index], z[index]
        area = (ty[:, 1] - ty[:, 0]) * (tz[:, 2] - tz[:, 0]) - (ty[:, 2] - ty[:, 0]) * (tz[:, 1] - tz[:, 0])
        c0, c1 = np.maximum(np.ceil(ty.min(axis=1)), 0).astype(int), np.minimum(np.floor(ty.max(axis=1)), COLS - 1).astype(int)
        r0, r1 = np.maximum(np.ceil(tz.min(axis=1)), 0).astype(int), np.minimum(np.floor(tz.max(axis=1)), ROWS - 1).astype(int)
        kept = np.nonzero((np.abs(area) > 1e-9 / STEP**2) & (c1 >= c0) & (r1 >= r0))[0]
        for i, a, b, c, d, twice, height, (ay, by, cy), (az, bz, cz) in zip(kept.tolist(), c0[kept].tolist(), c1[kept].tolist(), r0[kept].tolist(), r1[kept].tolist(), area[kept].tolist(), x[index[kept, 0]].tolist(), ty[kept].tolist(), tz[kept].tolist()):
            across, up = GRID_Y[a : b + 1] - ay, GRID_Z[c : d + 1] - az
            u = (across * (cz - az) - (cy - ay) * up) / twice
            v = ((by - ay) * up - across * (bz - az)) / twice
            view = depth[c : d + 1, a : b + 1]
            hit = (u >= -1e-6) & (v >= -1e-6) & (u + v <= 1 + 1e-6) & (height > view)
            view[hit] = height
            kind[c : d + 1, a : b + 1][hit] = natures[i]
    return depth, kind


GRID_Y, GRID_Z = np.arange(COLS, dtype=float), np.arange(ROWS, dtype=float)[:, None]


# Cette méthode permet de compter les endroits où un aplat clair touche le fond sans trait entre les deux : un trou.
def open_outline(kind):
    light, empty = kind == 2, kind == 0
    touch = np.zeros_like(light)
    touch[1:] |= light[1:] & empty[:-1]
    touch[:-1] |= light[:-1] & empty[1:]
    touch[:, 1:] |= light[:, 1:] & empty[:, :-1]
    touch[:, :-1] |= light[:, :-1] & empty[:, 1:]
    return int(touch.sum())


# Cette méthode permet de mesurer la part d'une zone de frappe couverte par ce qui est dessiné : cercle (avance, hauteur,
# rayon) ou boîte (avance, hauteur, demi-largeur, demi-hauteur).
def covered(kind, zone):
    y = Y0 + np.arange(COLS) * STEP
    z = (Z0 + np.arange(ROWS) * STEP)[:, None]
    if len(zone) == 3:
        inside = (y - zone[0]) ** 2 + (z - zone[1]) ** 2 <= zone[2] ** 2
    else:
        inside = (np.abs(y - zone[0]) <= zone[2]) & (np.abs(z - zone[1]) <= zone[3])
    return round(float((kind[inside] > 0).mean()), 2)


# Cette méthode permet de donner la distance (studs) d'un point au dessin lorsqu'on vérifie qu'un coup atteint le centre de sa zone.
def nearest(kind, forward, height):
    rows, columns = np.nonzero(kind)
    return float(np.hypot(Y0 + columns * STEP - forward, Z0 + rows * STEP - height).min())


# Cette méthode permet de lister les pièces visibles après `ticks` de charge : celles d'un autre palier sont retirées.
def charged(ticks):
    hidden = {prop for prop, (start, until) in attacks.CHARGED.items() if not start <= ticks < until}
    return [part for part in model.JOINTS if part not in hidden]


# Cette méthode permet de séparer un dessin en volumes d'un seul tenant lorsqu'on juge si la masse tient au corps : surface
# de chacun (studs carrés), du plus grand au plus petit.
def volumes(kind):
    drawn, sizes, runs, parent = kind > 0, {}, [], []

    # Cette méthode permet de retrouver le premier segment du volume auquel appartient un segment.
    def root(i):
        while parent[i] != i:
            i = parent[i]
        return i

    # Segments continus de chaque ligne, réunis à ceux de la ligne du dessous qu'ils touchent
    below = []
    for row in drawn:
        edges = np.flatnonzero(np.diff(np.concatenate(([0], row.view(np.int8), [0])))).tolist()
        current = []
        for start, stop in zip(edges[::2], edges[1::2]):
            index = len(parent)
            parent.append(index)
            runs.append(stop - start)
            current.append((start, stop, index))
            for low, high, other in below:
                if low < stop and high > start:
                    parent[root(other)] = root(index)
        below = current
    for index, length in enumerate(runs):
        sizes[root(index)] = sizes.get(root(index), 0) + length
    return sorted((round(count * STEP**2, 2) for count in sizes.values()), reverse=True)


# Cette méthode permet de lire l'étendue vers l'avant et vers l'arrière d'un dessin sur la grille.
def reach_of(kind):
    columns = np.nonzero((kind > 0).any(axis=0))[0]
    return round(Y0 + columns[0] * STEP, 2), round(Y0 + columns[-1] * STEP, 2)


# Pistes jouées en l'air, et piste dont chacune suit la durée
JUMPS = {"Jump": "Jump", "JumpBack": "Jump", "AirJump": "AirJump", "AirJumpBack": "AirJump"}
AIRBORNE = (*JUMPS, "Fall", "FastFall", *(name for name in attacks.STRIKES if attacks.MOVES[name]["air"]), *states.OFF_GROUND)
# Accessoires qui cachent ou complètent le dessin du corps
EXTRAS = [part for part in model.JOINTS if part not in model.BODY and part != "Tear"]

# Contour : chaque dessin de chaque piste, des deux côtés, corps seul puis avec les jetons ; planéité au passage
holes, tilt, crossed, moved, ink = {}, 0.0, 0, 0.0, {}
# Point le plus bas de chaque piste au sol, et silhouettes, piste par piste, à pleine charge ; `quick` : les mêmes sans charge, pour les smashes à courbe
quick_ink, lowest = {}, {}
for name in anims.TRACKS:
    show(name)
    seen = []
    for index, (frame, pose) in enumerate(anims.keys(name)[0]):
        # Une pose reprise plus loin dans la piste ne se contrôle qu'une fois
        if pose in seen:
            ink[name, index] = ink[name, seen.index(pose)]
            seen.append(pose)
            continue
        seen.append(pose)
        scene.frame_set(frame)
        for part in model.BODY:
            if rig.pose.bones[part].scale.x > 0.5:
                tilt = max(tilt, abs(rig.pose.bones[part].matrix.to_3x3().col[0].x - 1))
        # Rien ne s'enfonce dans le sol, sauf les pistes en l'air, où il n'y en a pas
        if name not in AIRBORNE:
            for part in (*model.BODY, *(EXTRAS if name in attacks.TRACKS or name in states.TRACKS else ())):
                bone = rig.pose.bones[part]
                if bone.scale.x < 0.5:
                    continue
                lowest[name] = min(lowest.get(name, 9.0), float((CORNERS[part] @ np.array(bone.matrix @ bone.bone.matrix_local.inverted() @ objects[part].matrix_basis).T)[:, 2].min()))
        props = any(rig.pose.bones[prop].scale.x > 0.5 for prop in EXTRAS)
        if any(rig.pose.bones[prop].scale.x > 0.5 for prop in model.CHIPS):
            for pair in (("ChipsA", "ChipsC"), ("ChipsB", "ChipsD")):
                a, b = (raster([prop], 1) == 2 for prop in pair)
                crossed = max(crossed, int((a & b).sum()))
        for side in (1, -1):
            under = raster((*model.BODY, "Tear"), side, layers=True)
            count = 0 if any(pose.get(new + "_on") for new in model.REPLACED) else open_outline(under[1])
            full = under[1]
            if props:
                full = raster([part for part in (charged(anims.CHARGE_MAX) if name in attacks.CHARGES else EXTRAS) if part in EXTRAS], side, under)
                count += open_outline(full)
                if name in attacks.CHARGES:
                    bare = raster([part for part in charged(0) if part in EXTRAS], side, under)
                    count += open_outline(bare)
                    if side > 0:
                        quick_ink[name, index] = bare > 0
            if side > 0:
                ink[name, index] = full > 0
            if count:
                holes[f"{name} {frame} {'droite' if side > 0 else 'gauche'}"] = count

ground = min(lowest.values())

# Rythme : rien ne bouge pendant une tenue, et la silhouette change nettement d'un dessin au suivant (part des pixels qui
# diffèrent dans la réunion des deux silhouettes). Le smash enchaîne sur la charge et rend la main au repos.
for name in anims.TRACKS:
    show(name)
    for index, (start, _) in enumerate(anims.keys(name)[0]):
        held = []
        for frame in (start, start + anims.TRACKS[name][index][0] - 1):
            scene.frame_set(frame)
            held.append([list(row) for part in model.JOINTS for row in rig.pose.bones[part].matrix])
        moved = max(moved, float(np.abs(np.array(held[0]) - np.array(held[1])).max()))


# Cette méthode permet de comparer deux silhouettes lorsqu'on juge un changement de dessin (0 : identiques, 1 : disjointes).
def change(a, b, among=ink):
    return round(float((among[a] ^ among[b]).sum() / (among[a] | among[b]).sum()), 2)


changes = {}
for name in anims.TRACKS:
    count = len(anims.TRACKS[name])
    pairs = [(i, (i + 1) % count) for i in range(count if anims.LOOPS[name] else count - 1)] if count > 1 else []
    starts = [frame for frame, _ in anims.keys(name)[0]]
    # Repris en miroir, un dessin passe tout entier de l'autre côté
    changes[name] = [1.0 if states.is_mirrored(name, starts[a]) != states.is_mirrored(name, starts[b]) else change((name, a), (name, b)) for a, b in pairs]
# Silhouettes en l'air : le dessin tenu de chaque piste ; pour les saltos, le pire cas parmi leurs dessins tête en bas (ceux du
# début et de la fin rejoignent forcément le saut et la chute)
HEAD_DOWN = math.cos(math.radians(110))
whirl = {name: [i for i, (_, pose) in enumerate(anims.TRACKS[name]) if "spin" in pose] for name in JUMPS}
shown = {"Jump": [1], "Fall": [0], "FastFall": [len(anims.TRACKS["FastFall"]) - 1], **{name: [i for i in at if math.cos(math.radians(anims.TRACKS[name][i][1]["hnod"] - anims.TRACKS[name][i][1]["spin"])) < HEAD_DOWN] for name, at in whirl.items() if at}}
airborne = {}
for a in shown:
    for b in list(shown)[list(shown).index(a) + 1 :]:
        airborne[f"{a} / {b}"] = min(change((a, i), (b, j)) for i in shown[a] for j in shown[b])

# Saltos : sens, pas entre deux dessins, image où la rotation est finie, et rayon balayé autour du centre de la silhouette,
# comparé à celui qu'aurait la même pose tournée autour du bassin
rises = anims.rise_ticks(STATS)
spins = {}
for name, state in JUMPS.items():
    track, starts = anims.TRACKS[name], [at for at, _ in anims.keys(name)[0]]
    done = starts[-1] if track[-1][1] == anims.FALLING[0] else None
    entry = {"frames": tracks[name]["frames"], "rise": rises[state], "fallPoseFrom": done}
    if whirl[name]:
        # Angle de la tête dans le sens du salto, dessin par dessin, jusqu'à la chute
        sense = 1 if name.endswith("Back") else -1
        turns = math.ceil(max(track[i][1]["spin"] * sense for i in whirl[name]) / 360)
        angles = [sense * (track[i][1]["spin"] - track[i][1]["hnod"]) for i in whirl[name]] + [360 * turns - sense * anims.FALLING[0]["hnod"]]
        steps = [round(b - a) for a, b in zip(angles, angles[1:])]
        show(name)
        sweep = hips = 0.0
        for i in whirl[name]:
            scene.frame_set(starts[i])
            hip = np.array(rig.pose.bones["LowerTorso"].matrix.translation)[1:]
            for part in model.BODY:
                bone = rig.pose.bones[part]
                points = (CORNERS[part] @ np.array(bone.matrix @ bone.bone.matrix_local.inverted() @ objects[part].matrix_basis).T)[:, 1:3]
                sweep = max(sweep, float(np.sqrt(((points - np.array(anims.SPIN_AT)) ** 2).sum(axis=1)).max()))
                hips = max(hips, float(np.sqrt(((points - hip) ** 2).sum(axis=1)).max()))
        entry.update(turns=turns, headSteps=steps, lastSpunFrom=starts[whirl[name][-1]], degreesPerFrame=round((track[whirl[name][1]][1]["spin"] - track[whirl[name][0]][1]["spin"]) * sense / track[0][0], 1), sweep=round(sweep, 2), sweepAroundHips=round(hips, 2))
    spins[name] = entry

# Retour au repos par une piste d'entrée : changements successifs, comparés au passage direct
returns = {}
for origin, lead in anims.LEADS["Idle"].items():
    path = [(origin, len(anims.TRACKS[origin]) - 1), *((lead, i) for i in range(len(anims.TRACKS[lead]))), ("Idle", 0)]
    returns[lead] = [[change(a, b) for a, b in zip(path, path[1:])], change(path[0], path[-1])]
changes["charge -> SmashForward"] = change(("SmashForwardCharge", len(anims.TRACKS["SmashForwardCharge"]) - 1), ("SmashForward", 0))
# Coups : chaque dessin change nettement, jusqu'au retour au repos ; ceux en l'air finissent sur la chute, sans saut
for name in attacks.STRIKES:
    last = len(anims.TRACKS[name]) - 1
    if name in attacks.CHARGES:
        plain = {**ink, **quick_ink}
        changes[name + " sans charge"] = [change((name, i), (name, i + 1), plain) for i in range(last)]
        changes["charge -> " + name] = change((attacks.CHARGES[name], len(anims.TRACKS[attacks.CHARGES[name]]) - 1), (name, 0))
    if not attacks.MOVES[name]["air"]:
        changes[name + " -> Idle"] = change((name, last), ("Idle", 0))
changes["SmashForward -> Idle"] = change(("SmashForward", len(anims.TRACKS["SmashForward"]) - 1), ("Idle", 0))



# Cette méthode permet de suivre le pied posé dans le monde, dessin par dessin, lorsqu'une piste avance à `speed` studs/s.
# Tenu, il avance avec le corps (recul imprimé) ; s'il reste posé au dessin suivant, il doit retomber au même point.
def footing(name, speed, actual):
    show(name)
    slips, jumps, glides, lowest, before = [], [], [], 9, {}
    for index, (start, _) in enumerate(anims.keys(name)[0]):
        scene.frame_set(start)
        ticks, down = anims.TRACKS[name][index][0], {}
        for side in ("Left", "Right"):
            bone = rig.pose.bones[side + "Foot"]
            world = bone.matrix @ bone.bone.matrix_local.inverted()
            low = min((world @ Vector((0, y, z))).z for y, z in model.SOLE)
            lowest = min(lowest, low)
            if low < 0.02:
                # Point de contact : l'avant de la plante, sur lequel le pied roule
                down[side] = (world @ Vector((0, 0.42, 0))).y + start * speed / 60
                slips.append((ticks - 1) * speed / 60)
                if side in before:
                    jumps.append(abs(down[side] - before[side]))
                    # Vitesse du pied posé dans le monde quand le corps avance à la vitesse du jeu
                    since = start - anims.keys(name)[0][index - 1][0]
                    glides.append((down[side] - before[side]) * 60 / since + actual - speed)
        before = down
    steps = 2 * 60 / tracks[name]["frames"]
    tracks[name].update(groundSpeed=speed, gameSpeed=actual, stepsPerSecond=round(steps, 1), footGlide=round(sum(glides) / len(glides), 1), slipWhileHeld=round(max(slips), 3), slipBetweenPoses=round(max(jumps, default=0), 4), lowestFoot=round(lowest, 3))


for name, speed in anims.GROUND_SPEEDS.items():
    footing(name, speed, STATS[name.lower() + "Speed"])

# Smash : étendue de la silhouette et zone couverte, pose par pose, à pleine charge et sans charge
show("SmashForward")
rows = []
full, quick = list(model.JOINTS), [p for p in model.JOINTS if p not in ("ChipsB", "ChipsC", "ChipsD")]
for frame, _ in anims.keys("SmashForward")[0]:
    scene.frame_set(frame)
    row = {"frame": frame, "body": reach_of(raster(model.BODY, 1))}
    for label, names in (("full", full), ("quick", quick)):
        kind = raster(names, 1)
        row[label] = {"extent": reach_of(kind), "zones": [covered(kind, h[:3]) for h in HITS], "away": [round(nearest(kind > 0, h[0], h[1]), 2) for h in HITS], "volumes": volumes(kind)}
    rows.append(row)
impact = next(r for r in rows if r["frame"] == anims.STARTUP)
wind = min((r for r in rows if r["frame"] < anims.STARTUP), key=lambda r: r["body"][0])
# Dernier dessin de la frappe, puis l'effondrement ; dessin montré pendant chaque zone (elles reculent pendant la frappe)
collapse = anims.keys("SmashForward")[0][-1][0]
struck = [[max((r for r in rows if r["frame"] <= tick - 1), key=lambda r: r["frame"])[label]["away"][index] for tick in (h[3], h[4]) for label in ("full", "quick")] for index, h in enumerate(HITS)]
tracks["SmashForward"].update(rows=rows)

# Cette méthode permet de mesurer une charge, palier par palier : surface de l'accessoire, cadence, et trajet du milieu de la
# tête d'un dessin au suivant, qui monte avec la charge sans devenir un tremblement, y compris d'un palier à l'autre. Pieds
# plantés, accessoire tenu. Rend les valeurs et les écarts aux limites.
def charge_report(name, steps):
    show(name)
    begins = [sum(ticks for ticks, _ in anims.EFFORT[:i]) for i in range(len(anims.EFFORT) + 1)]
    levels, feet, loose, skull = [], [], 0, []
    for at in begins[:-1]:
        scene.frame_set(at)
        skull.append(rig.pose.bones["Head"].matrix @ rig.data.bones["Head"].matrix_local.inverted() @ Vector((0, model.NECK[0] + 0.4, model.NECK[1] + 1.4)))
    moves = [(a - b).length for a, b in zip(skull, skull[1:])]
    of = [step for _, step in anims.EFFORT]
    for step, tick in enumerate(steps):
        inside = [i for i, level in enumerate(of) if level == step]
        travel = [moves[i] for i in inside[:-1]]
        scene.frame_set(tick)
        levels.append({"from": tick, "area": round(float((raster(EXTRAS, 1) > 0).sum()) * STEP**2, 2), "ticksPerDrawing": round(sum(begins[i + 1] - begins[i] for i in inside) / len(inside), 1), "headTravel": round(sum(travel) / len(travel), 2)})
    between = [(moves[i], of[i + 1]) for i in range(len(moves)) if of[i] != of[i + 1]]
    drawn = [frame for frame, _ in anims.keys(name)[0]]
    for frame in drawn:
        scene.frame_set(frame)
        feet.append([list(row) for part in ("LeftFoot", "RightFoot") for row in rig.pose.bones[part].matrix])
        # Un éclat de deux cases n'est pas une pièce détachée
        loose = max(loose, sum(1 for size in volumes(raster(model.JOINTS, 1)) if size > 2 * STEP**2) - 1)
    planted = float(np.abs(np.array(feet) - np.array(feet[0])).max())
    tracks[name].update(levels=levels, travelBetweenLevels=[round(m, 2) for m, _ in between], bodyDrawings=len(of), feetMove=round(planted, 5), loose=loose)
    return {
        "60 images, un changement de dessin à chaque palier": tracks[name]["frames"] == anims.CHARGE_MAX and set(steps) <= set(drawn),
        "1,2 stud de tête au plus entre deux dessins, 4 images au moins par dessin": max(moves) <= 1.2 and levels[-1]["ticksPerDrawing"] >= 4,
        "pas d'à-coup d'un palier à l'autre": all(move <= levels[step]["headTravel"] * 1.1 for move, step in between),
        "cadence et amplitude croissantes": all(b["ticksPerDrawing"] < a["ticksPerDrawing"] and b["headTravel"] > a["headTravel"] * 1.2 for a, b in zip(levels, levels[1:])),
        "pieds plantés, accessoire tenu": planted < 1e-4 and loose == 0,
        "20 % de surface en plus à chaque palier": len(levels) >= 3 and all(b["area"] >= a["area"] * 1.2 for a, b in zip(levels, levels[1:])),
    }


charge_checks = {"SmashForwardCharge": charge_report("SmashForwardCharge", [tick for tick, _ in anims.LEVELS])}
charge_checks |= {name: charge_report(name, attacks.STEPS[:-1]) for name in attacks.CHARGES.values()}


# Coups : l'impact apparaît au premier tick actif, reste figé après la fenêtre active, et couvre la zone de frappe. Une zone est
# jugée sur le dessin montré à son premier tick ; `early` : zone secondaire de début de fenêtre, relevée sans limite
strikes = {}
for name in attacks.STRIKES:
    move, starts = attacks.MOVES[name], [frame for frame, _ in anims.keys(name)[0]]
    show(name)
    held = tracks[name]["frames"] - move["startup"]
    rest = [frame for frame in starts if frame >= move["startup"] + move["active"]]
    entry = {"drawings": tracks[name]["drawings"], "startup": move["startup"], "impactFrom": next(f for f in starts if f > 0), "heldAfterActive": rest[0] - move["startup"] - move["active"], "zones": []}
    for number, zone in enumerate(move["zones"]):
        area = (zone["x"], zone["y"], zone["radius"]) if zone["shape"] == "circle" else (zone["x"], zone["y"], zone["halfWidth"], zone["halfHeight"])
        first, last = int(zone["from"]) - 1, int(zone["to"]) - 1
        shares, away = {}, []
        for ticks in (0, anims.CHARGE_MAX) if name in attacks.CHARGES else (0,):
            kinds = []
            for frame in [f for f in starts if first < f <= last] + [max(f for f in starts if f <= first)]:
                scene.frame_set(frame)
                kinds.append(raster(charged(ticks), 1) > 0)
                if states.is_mirrored(name, frame):
                    # Lu en miroir dans le jeu : c'est la zone qu'on retourne
                    area = (abs(area[0]), *area[1:])
                away.append(nearest(kinds[-1], area[0], area[1]))
            shares[ticks] = {"least": min(covered(kind, area) for kind in kinds), "swept": covered(np.any(kinds, axis=0), area)}
        entry["zones"].append({"ticks": [first + 1, last + 1], "body": zone.get("body", False), "early": number > 0 and last < move["startup"] + move["active"] - 1, "shares": shares, "away": round(max(away), 2)})
    strikes[name] = entry


# Cette méthode permet de juger la couverture d'un coup : 60 % à chaque dessin actif, ou sur toute la rotation s'il tourne. Un coup aux
# zones de la référence en change pendant sa frappe, parfois sous le sol : le dessin doit toucher le centre des zones du membre qui frappe
# à un demi-stud près (même règle que le Novice, MoveAnimation.spec), pas de celles du corps
# ni du passage qui les précède (`body` dans GroundMoves.json).
def covers(name):
    if attacks.MOVES[name]["reference"] and name != "AirNeutral":
        return all(zone["away"] <= 0.55 for zone in strikes[name]["zones"] if not zone["body"])
    key = "swept" if name == "AirNeutral" else "least"
    return all(share[key] >= 0.60 for zone in strikes[name]["zones"] if not zone["early"] for share in zone["shares"].values())


# Rotations : la tête tourne de 60 degrés au plus d'un dessin au suivant, toujours dans le même sens
whirls = {}
for name in ("AirNeutral", "Roll", "LedgeRoll", "Tumble"):
    angles = [pose["spin"] for _, pose in anims.TRACKS[name] if "spin" in pose]
    whirls[name] = [b - a for a, b in zip(angles, angles[1:])]
# Accroupis : bouclier, boule de la roulade et réceptions, comparés deux à deux dans leurs pires dessins
CROUCHES = {"Shield": [1], "Roll": [i for i, (_, pose) in enumerate(anims.TRACKS["Roll"]) if "spin" in pose], "Land": [0, 1], "DodgeLand": [0, 1], "AttackLand": [0, 1]}
crouches = {f"{a} / {b}": min(change((a, i), (b, j)) for i in CROUCHES[a] for j in CROUCHES[b]) for k, a in enumerate(CROUCHES) for b in list(CROUCHES)[k + 1 :]}
# Bouclier : distance du dessin au centre de la bulle, comparée à son plus grand rayon
rows_in, cols_in = np.nonzero(ink["Shield", 1])
bubble = round(float(np.sqrt((Y0 + cols_in * STEP) ** 2 + (Z0 + rows_in * STEP - 2.6) ** 2).max()), 2)

# Objets sans corps : contour fermé des deux côtés, maillages fermés, et part du rayon de l'explosion remplie dessin par dessin
lifted = np.eye(4)
lifted[2, 3] = things.LIFT
bodiless = {}
for name in free:
    kinds = [trace({name: lifted}, side, None)[1] for side in (1, -1)]
    edges = {}
    for face in free[name].data.polygons:
        for edge in face.edge_keys:
            edges[edge] = edges.get(edge, 0) + 1
    bodiless[name] = {"triangles": len(free[name].data.polygons), "holes": sum(open_outline(kind) for kind in kinds), "openEdges": sum(1 for n in edges.values() if n != 2), "filled": covered(kinds[0], (0, things.LIFT, things.BLAST_R)), "radius": round(max(math.hypot(v.co.y, v.co.z) for v in free[name].data.vertices), 2)}

# Impacts deux à deux : la part de silhouette qui diffère dit si deux coups se confondent
IMPACT_AT = {name: 1 for name in (*attacks.STRIKES, "SmashForward")}
alike = {f"{a} / {b}": change((a, 1), (b, 1)) for i, a in enumerate(IMPACT_AT) for b in list(IMPACT_AT)[i + 1 :]}
closest = sorted(alike.items(), key=lambda item: item[1])[:5]

joints = {name: list(model.JOINTS[name][2]) for name in model.BODY}
CHECKS = {
    **{f"{name} : {label}": passed for name, checks in charge_checks.items() for label, passed in checks.items()},
    **{f"{name} : durées du kit": tracks[name]["frames"] == sum(attacks.MOVES[name][key] for key in ("startup", "active", "recovery")) for name in attacks.STRIKES},
    **{f"{name} : impact au premier tick actif": strikes[name]["impactFrom"] == strikes[name]["startup"] for name in attacks.STRIKES},
    **{f"{name} : impact figé 8 à 15 images après la fenêtre active": min(8, attacks.MOVES[name]["recovery"] - 4) <= strikes[name]["heldAfterActive"] <= 15 for name in attacks.STRIKES if name != "AirNeutral"},
    **{f"{name} : zone de frappe couverte": covers(name) for name in attacks.STRIKES},
    **{f"{name} : 25 % de silhouette changée à chaque dessin": min(c for key, value in changes.items() if name in key.replace(" sans charge", "").split(" -> ") for c in (value if isinstance(value, list) else [value])) >= 0.25 for name in attacks.STRIKES},
    "coups en l'air : finis sur le premier dessin de la chute": all(anims.TRACKS[name][-1][1] == anims.FALLING[0] for name in attacks.STRIKES if attacks.MOVES[name]["air"]),
    **{f"{name} : durée du kit": tracks[name]["frames"] == states.kit_length(name) for name in states.FROM_KIT},
    **{f"{name} : durée du moteur": tracks[name]["frames"] == anims.engine_setting(*setting) for name, setting in states.FROM_ENGINE.items()},
    "rotations : 60 degrés au plus, toujours dans le même sens": all(0 < step <= 60 for steps in whirls.values() for step in steps) or all(abs(step) <= 60 and step * steps[0] > 0 for steps in whirls.values() for step in steps),
    "bouclier, roulade et réceptions : 40 % de silhouette différente au moins": min(crouches.values()) >= 0.40,
    "explosion : dessins dans le rayon du kit, à 0,15 stud près": all(bodiless[drawing]["radius"] <= things.BLAST_R + 0.15 for _, drawing in things.BLAST),
    "objets : contours et maillages fermés": not any(one["holes"] or one["openEdges"] for one in bodiless.values()),
    "bouclier : il tient dans la bulle pleine (3,3 studs)": bubble <= 3.3,
    "impacts : deux coups diffèrent d'au moins 40 % de silhouette": closest[0][1] >= 0.40,
    "hauteur entre 5 et 5,5 studs": 5.0 <= shape["height"] <= 5.5,
    "épaisseur de 0,55 stud au plus": shape["thickness"] <= 0.55,
    "6 000 triangles au plus pour le corps": shape["bodyTriangles"] <= 6000,
    "maillages fermés": not any(p["openEdges"] for p in shape["parts"].values()),
    "15 pièces du R15": len(joints) == 15,
    "corps toujours dans le plan": tilt < 1e-5,
    "contour sans trou": not holes,
    "SmashForward : durées du kit, impact au premier tick actif, figé 8 images au moins après la frappe": tracks["SmashForward"]["frames"] == anims.SMASH_FRAMES and rows[1]["frame"] == anims.STARTUP and collapse >= anims.STARTUP + anims.ACTIVE + 8,
    "nombre de dessins par piste": set(anims.DRAWINGS) == set(anims.TRACKS) and all(least <= tracks[name]["drawings"] <= most for name, (least, most) in anims.DRAWINGS.items()),
    "repos : boucle de 1,2 à 1,6 s": anims.IDLE_LENGTH[0] <= tracks["Idle"]["frames"] <= anims.IDLE_LENGTH[1],
    "rien ne bouge pendant une tenue": moved < 1e-6,
    "coup : 25 % de silhouette changée au moins à chaque dessin": min(*changes["SmashForward"], changes["charge -> SmashForward"], changes["SmashForward -> Idle"]) >= 0.25,
    "autres pistes : 10 % au moins": all(c >= 0.10 for name in anims.TRACKS for c in changes[name]),
    "états courts : durée lue dans les stats du jeu": all(tracks[name]["frames"] == STATS[stat] for name, stat in anims.STATE_TICKS.items()),
    "en l'air : silhouettes distinctes (40 % au moins)": min(airborne.values()) >= 0.40,
    "sauts : durée de la montée, finis sur le premier dessin de la chute": all(e["frames"] == e["rise"][1] and e["fallPoseFrom"] is not None for e in spins.values()),
    "saltos : dernier dessin tourné atteint avant la fin de la montée la plus courte": all(e["lastSpunFrom"] < e["rise"][0] for e in spins.values() if "turns" in e),
    "saltos : la tête tourne de 60 degrés au plus entre deux dessins, toujours dans le même sens": all(0 < step <= 60 for e in spins.values() for step in e.get("headSteps", [])),
    "saltos : 2,8 studs balayés au plus": all(e["sweep"] <= 2.8 for e in spins.values() if "turns" in e),
    # Retour au repos : chaque dessin de la transition mène au suivant, sans saut plus grand que celui qu'on évite
    "réception et freinage : retour au repos progressif": all(max(path) < direct for path, direct in returns.values()),
    "larme : seulement dans l'effondrement et les états prévus": [i for i, (_, pose) in enumerate(anims.TRACKS["SmashForward"]) if pose.get("Tear_on")] == [len(anims.TRACKS["SmashForward"]) - 1] and not anims.RIG.tear and not any(pose.get("Tear_on") for name in anims.TRACKS if name != "SmashForward" and name not in states.TEARS for _, pose in anims.TRACKS[name]),
    "impact : plus grande extension de la piste": all(impact[k]["extent"][1] >= max(r[k]["extent"][1] for r in rows) for k in ("full", "quick")),
    "impact : silhouette jusqu'à 4,7 studs devant": min(impact[k]["extent"][1] for k in ("full", "quick")) >= 4.7,
    "armement : corps 0,9 stud plus en arrière qu'à l'impact": impact["body"][0] - wind["body"][0] >= 0.9,
    # Même règle que les coups tirés de la référence (`covers`), à pleine charge et sans
    "SmashForward : zone de frappe couverte": max(max(one) for one in struck) <= 0.55,
    # La masse poussée est d'un seul tenant avec le corps ; trois jetons détachés au plus
    "masse d'un seul volume avec le corps": len(impact["quick"]["volumes"]) <= 4 and all(v < 0.5 for v in impact["quick"]["volumes"][1:]),
    "pied posé : revient au même point d'une pose à l'autre": all(tracks[name]["slipBetweenPoses"] <= 0.02 for name in anims.GROUND_SPEEDS),
    "pied posé : 0,42 stud de recul au plus pendant une tenue": all(tracks[name]["slipWhileHeld"] <= 0.42 for name in anims.GROUND_SPEEDS),
    "pieds au-dessus du sol": all(tracks[name]["lowestFoot"] >= -0.01 for name in anims.GROUND_SPEEDS) and ground >= -0.03,
    "jambes à portée": not any(t["overReach"] for t in tracks.values()),
    "jetons d'un même plan sans recouvrement": crossed <= 3,
}
print("MESURES " + json.dumps({"head": VERSION, "model": shape, "flatness": tilt, "holes": holes, "chipsCrossed": crossed, "movedWhileHeld": moved, "lowest": round(ground, 3), "lowestByTrack": {name: round(low, 3) for name, low in lowest.items()}, "changes": changes, "airborne": airborne, "spins": spins, "returns": returns, "strikes": strikes, "closestImpacts": closest, "crouches": crouches, "whirls": whirls, "shieldReach": bubble, "objects": bodiless, "clips": tracks}, ensure_ascii=False))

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
            "comment": "Pièces masquables, cachées par défaut. visible : pour chaque pièce, les pistes où elle existe et ses intervalles d'images (première, dernière). chargeLevels : pièce visible à partir de fromTick ticks de charge (et avant untilTick, s'il est donné), pendant la charge et jusqu'à la fin de la frappe. replaces : pièces du corps cachées quand la pièce redessinée se montre. leads : piste jouée à l'entrée d'un état, selon celui d'avant (* : n'importe lequel).",
            "chargeLevels": [{"fromTick": tick, "part": prop} for tick, prop in anims.LEVELS] + [{"fromTick": start, "untilTick": until, "part": prop} for prop, (start, until) in attacks.CHARGED.items()],
            "visible": {prop: {} for prop in model.PROPS},
        },
        "objects": {
            "comment": "Pièces sans corps (ChudNuke.fbx), centrées sur l'origine : la bombe en vol (NukeBomb), puis son explosion, un dessin après l'autre (images), et le titre au-dessus de son centre pendant les images données.",
            "bomb": "NukeBomb",
            "blast": [{"part": drawing, "frames": ticks} for ticks, drawing in things.BLAST],
            "title": {"part": "NukeTitle", "above": things.TITLE_AT, "frames": list(things.TITLE_SHOWN)},
        },
        "leads": anims.LEADS,
        "replaces": {new: list(parts) for new, parts in model.REPLACED.items()},
    }
    for name in anims.TRACKS:
        clip = anims.clip(name)
        for prop in model.PROPS:
            shown = [i for i, pose in enumerate(clip) if pose.get(prop + "_on")]
            # Débuts et fins de chaque suite d'images où la pièce se montre
            starts, ends = [i for i in shown if i - 1 not in shown], [i for i in shown if i + 1 not in shown]
            if shown:
                data["props"]["visible"][prop][name] = [list(span) for span in zip(starts, ends)]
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
    slim_fbx.export(os.path.join(OUT, "Chud.fbx"), rig, objects.values())
    # Objets sans corps : leur propre fichier, chaque dessin centré sur l'origine
    for obj in scene.objects:
        obj.select_set(obj in free.values())
    bpy.ops.export_scene.fbx(filepath=os.path.join(OUT, "ChudNuke.fbx"), bake_anim=False, **slim_fbx.OPTIONS)

problems = [name for name, passed in CHECKS.items() if not passed]
print("CONTROLE " + ("; ".join(problems) or "tout est dans les limites"))
sys.exit(1 if problems else 0)
