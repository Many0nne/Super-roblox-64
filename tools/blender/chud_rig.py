# Le socle des pistes du Chud : squelette plat, prise d'un accessoire en main, poses communes aux déplacements et aux coups.
# Conventions des poses : en tête de rigid_rig.py. Le corps reste dans le plan de combat : ni lacet, ni bras écartés.
# Accessoires : <pièce>_f, _h (avance et hauteur de son origine), _r (bascule en degrés, négative vers l'avant), _on (visible), _sc
# (allongement dans sa longueur, depuis son origine : 1 par défaut).
import math
import os
import re

from mathutils import Matrix, Vector

import chud_model as model
from rigid_rig import Rig, rot


# Centre d'un salto (avance, hauteur) : celui de la silhouette de la chute, où chaque saut se termine
SPIN_AT = (0.20, 2.75)


class FlatRig(Rig):
    """Le squelette commun, avec ses accessoires masquables et la larme au lieu du sac et de la casquette."""

    # Larme quand la pose n'en dit rien : masquée. Seul l'effondrement du smash la montre (Tear_on)
    tear = False
    sliding = ("LowerTorso", "Head", "RightLowerArm", "RightHand", "LeftLowerArm", "LeftHand", *model.PROPS)

    # Cette méthode permet de garder le genou du même côté de la jambe, même quand le pied passe au-dessus du bassin : dans le
    # plan, la viser « vers l'avant » retournerait la jambe en miroir.
    def knee_axis(self, pole, down):
        return Vector((0, -down.z, down.y))

    # Cette méthode permet de placer les accessoires dans le repère du personnage et la larme sur le visage lorsque le corps est
    # posé. `h_in` rentre la tête dans les épaules (studs), le long du cou : son contour y glisse sans s'ouvrir.
    def accessories(self, world, attach, g):
        for prop in model.ROOTED:
            attach(prop, rot("X", g(prop + "_r")), Vector((0, g(prop + "_f"), g(prop + "_h", model.ROOT_Z) - model.ROOT_Z)))
        world["Head"] = Matrix.Translation(world["UpperTorso"].to_3x3() @ Vector((0, 0, -g("h_in")))) @ world["Head"]
        attach("Tear", world["Head"].to_3x3())
        world["HeadBig"] = world["Head"].copy()
        # Salto (`spin`, degrés, positif vers l'arrière) : tout le corps tourne autour du centre de sa silhouette (`spin_cy`,
        # `spin_cz` dans la pose non tournée), qui reste au point SPIN_AT (ou `spin_ty`,
        # `spin_tz`) pendant toute la rotation
        if g("spin_cz"):
            turn = Matrix.Translation(Vector((0, g("spin_ty", SPIN_AT[0]), g("spin_tz", SPIN_AT[1])))) @ rot("X", g("spin")).to_4x4() @ Matrix.Translation(Vector((0, -g("spin_cy"), -g("spin_cz"))))
            for part in (*model.BODY, "Tear", "HeadBig", "Chair", "LineUp"):
                world[part] = turn @ world[part]
        # Dessin entier déplacé (`go_f`, `go_h` : avance et montée) et basculé autour de ses pieds (`go_r`, degrés, positif vers
        # l'arrière), accessoires compris : un coup qui porte plus loin que lui
        if g("go_f") or g("go_h") or g("go_r"):
            go = Matrix.Translation(Vector((0, g("go_f"), g("go_h")))) @ rot("X", g("go_r")).to_4x4()
            for part in {*model.BODY, "Tear", "HeadBig", *model.PROPS}:
                world[part] = go @ world[part]

    # Cette méthode permet de poser l'armature et de cacher les accessoires absents (os réduit à rien) lorsqu'on rend ou
    # enregistre une image. Dans le jeu, cette visibilité se pilotera par la transparence (rig.json, « props »).
    def apply(self, rig, pose, frame=None):
        super().apply(rig, pose, frame)
        for prop in model.PROPS:
            bone = rig.pose.bones[prop]
            bone.scale = (1, pose.get(prop + "_sc", 1), 1) if pose.get(prop + "_on", prop == "Tear" and self.tear) else (0.0001,) * 3
            if frame is not None:
                bone.keyframe_insert("scale", frame=frame)
        # Une pièce redessinée (tête grossie, bras croisés) prend la place de celles du corps
        hidden = {part for new, parts in model.REPLACED.items() if pose.get(new + "_on") for part in parts}
        for part in sorted({part for parts in model.REPLACED.values() for part in parts}):
            bone = rig.pose.bones[part]
            bone.scale = (0.0001,) * 3 if part in hidden else (1, 1, 1)
            if frame is not None:
                bone.keyframe_insert("scale", frame=frame)


RIG = FlatRig(model.JOINTS, model.SOLE, model.ROOT_Z)


# Cette méthode permet de lire les valeurs de mouvement du jeu lorsqu'on contrôle une durée ou qu'on simule une trajectoire :
# pas de copie à tenir à jour. Le Chud n'a pas encore ses stats : ce sont celles du premier personnage. Celles de la référence y
# sont écrites dans ses unités, `speed(44)` : converties comme le fait Shared.ReferenceScale, par image à 60 par seconde.
def game_stats():
    shared = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "src", "shared")
    with open(os.path.join(shared, "Characters", "Novice", "init.luau"), encoding="utf-8") as file:
        block = file.read().split("movement = {")[1].split("\n\t},")[0]
    body, units, size = (engine_setting("ReferenceScale", name) for name in ("BODY_STUDS", "BODY_UNITS", "MODEL_SIZE"))
    scale = body / units
    factors = {"": 1, "speed": scale * 60, "acceleration": scale * 3600, "animated": scale * size}
    found = re.findall(r"^\s*(\w+) = (?:(\w+)\()?([\d.]+)\)?,", block, re.M)
    stats = {name: float(value) * factors[unit] for name, unit, value in found}
    with open(os.path.join(shared, "MovementConfig.luau"), encoding="utf-8") as file:
        stats["turnTime"] = float(re.search(r"TURN_TIME = ([\d.]+)", file.read()).group(1))
    return stats


# Cette méthode permet de lire un réglage du moteur (nombre) dans son fichier de `src/shared` : pas de copie à tenir à jour.
def engine_setting(module, name):
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "src", "shared", module + ".luau")
    with open(path, encoding="utf-8") as file:
        return float(re.search(rf"^\s*(?:local )?{name} = ([\d.]+),?$", file.read(), re.M).group(1))


# Prise en main. Longueurs du bras : épaule - coude, coude - milieu du poing (main dans le prolongement de l'avant-bras)
UPPER = model.SHOULDER[1] - model.ELBOW_Z
FORE = model.ELBOW_Z - model.WRIST_Z - model.FIST_CENTER[2]
# Étirement du bras au plus (studs) : au-delà, le trait s'ouvre au coude
STRETCH_MAX = 0.28


# Cette méthode permet de poser les poings sur des points visés (avance, hauteur) : `ra`, `la`. Le coude plie vers l'avant du
# bras ; `back` le plie de l'autre côté. Hors de portée, le bras s'étire un peu, puis reste tendu vers le point.
def hands(pose, ra=None, la=None, back=()):
    pose = dict(pose)
    world = RIG.solve(pose)
    for tag, side, target in (("ra", "Right", ra), ("la", "Left", la)):
        if target is None:
            continue
        shoulder = world[side + "UpperArm"].translation
        dy, dz = target[0] - shoulder.y, target[1] - shoulder.z
        reach = math.hypot(dy, dz)
        pose[tag + "_st"] = min(max(reach - UPPER - FORE, 0), STRETCH_MAX)
        near = min(max(reach, 0.25), (UPPER + FORE) * 0.9999)
        elbow = math.pi - math.acos((UPPER**2 + FORE**2 - near**2) / (2 * UPPER * FORE))
        elbow *= -1 if tag in back else 1
        swing = math.atan2(dy, -dz) - math.atan2(FORE * math.sin(elbow), UPPER + FORE * math.cos(elbow))
        pose.update({tag + "_sw": math.degrees(swing), tag + "_el": math.degrees(elbow), tag + "_wr": 0})
    return pose


# Cette méthode permet d'obtenir le milieu des poings (avance, hauteur) lorsqu'un accessoire doit y tenir. `which` : les mains.
def fist(pose, which=("Right", "Left")):
    world = RIG.solve(pose)
    points = [world[side + "Hand"] @ Vector(model.FIST_CENTER) for side in which]
    return sum(p.y for p in points) / len(points), sum(p.z for p in points) / len(points)


# Cette méthode permet de montrer des accessoires posés à un endroit : pièce -> (avance, hauteur, bascule).
def show(pose, **props):
    pose = dict(pose)
    for prop, (f, h, r) in props.items():
        pose.update({prop + "_f": f, prop + "_h": h, prop + "_r": r, prop + "_on": 1})
    return pose


# Cette méthode permet de mettre des accessoires en main : pièce -> bascule, ou (bascule, point du dessin tenu, mains).
def grip(pose, **props):
    placed = {}
    for prop, held in props.items():
        r, (u, v), which = held if isinstance(held, tuple) else (held, (0, 0), ("Right", "Left"))
        y, z = fist(pose, which)
        c, s = math.cos(math.radians(r)), math.sin(math.radians(r))
        placed[prop] = (y - u * c + v * s, z - u * s - v * c, r)
    return show(pose, **placed)


# Cette méthode permet d'allonger des accessoires tenus par leur origine lorsque le coup porte plus loin que lui : pièce -> facteur. Lui ne
# bouge pas (issue #144).
def longer(pose, **factors):
    return {**pose, **{prop + "_sc": factor for prop, factor in factors.items()}}


# Cette méthode permet de décrire une pose par ses différences avec une autre lorsqu'elles se ressemblent.
def but(base, **changes):
    return {**base, **changes}


# Charge d'un smash : durée la plus longue dans le jeu, et (durée, palier) de chaque dessin du corps
CHARGE_MAX = 60
EFFORT = ((8, 0), (7, 0), (7, 1), (7, 1), (5, 2), (5, 2), (5, 2), (4, 3), (4, 3), (4, 3), (4, 3))

FEET = {"rf_x": model.LEG_X, "lf_x": -model.LEG_X}

# Garde au repos : dos voûté, menton rentré, genoux mous, deux poings trop bas
STANCE = {
    **FEET,
    "pf": -0.04, "pz": 1.38, "plean": 4, "clean": 16, "hnod": 4,
    "ra_sw": -8, "ra_el": 92, "ra_wr": 8, "la_sw": 26, "la_el": 78, "la_wr": 6,
    "rf_f": -0.34, "lf_f": 0.30,
}


# Cette méthode permet de faire tourner une pose autour du centre de sa silhouette lorsqu'elle entre dans un salto. `at` : où
# reste ce centre, si ce n'est pas celui de la chute.
def spun(pose, center, angle, at=None):
    placed = {"spin_ty": at[0], "spin_tz": at[1]} if at else {}
    return {**pose, "spin": angle, "spin_cy": center[0], "spin_cz": center[1], **placed}


# Cette méthode permet d'échanger la gauche et la droite d'une pose lorsque la seconde foulée reprend la première.
def swapped(pose):
    pairs = {"ra_": "la_", "la_": "ra_", "rf_": "lf_", "lf_": "rf_"}
    return {**{pairs.get(k[:3], k[:3]) + k[3:]: v for k, v in pose.items()}, **FEET}


# Chute : bras aspirés vers le haut, derrière la tête (visage dégagé), jambes qui pédalent dans le vide, regard vers le sol
FALLING = [
    {
        **FEET, "pf": 0.0, "pz": 1.62, "plean": -6, "clean": -10, "hnod": 24,
        "ra_sw": -150, "ra_el": 8, "la_sw": -112, "la_el": 8, "ra_wr": 20, "la_wr": 20,
        "lf_y": 0.62, "lf_z": 1.00, "lf_p": 16, "rf_y": -0.62, "rf_z": 1.10, "rf_p": -86,
    },
    {
        **FEET, "pf": 0.0, "pz": 1.68, "plean": -4, "clean": -6, "hnod": 16,
        "ra_sw": -124, "ra_el": 14, "la_sw": -140, "la_el": 4, "ra_wr": -20, "la_wr": 0,
        "lf_y": 0.30, "lf_z": 0.62, "lf_p": -20, "rf_y": -0.10, "rf_z": 1.24, "rf_p": -50,
    },
]
