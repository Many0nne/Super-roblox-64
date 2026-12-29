# Les animations du Chud : des poses tenues, sans rien entre deux (interpolation constante). 1 image = 1 tick (60/s).
# Conventions des poses : en tête de rigid_rig.py. Le corps reste dans le plan de combat : ni lacet, ni bras écartés.
# Jetons : <pièce>_f, _h (avance et hauteur du bas de la pile), _r (bascule en degrés, négative vers l'avant), _on (visible).
import math

from mathutils import Vector

import chud_model as model
from rigid_rig import Rig, rot


class FlatRig(Rig):
    """Le squelette commun, avec la pile de jetons pour accessoires au lieu du sac et de la casquette."""

    sliding = ("LowerTorso", "RightLowerArm", "RightHand", "LeftLowerArm", "LeftHand", *model.PROPS)

    # Cette méthode permet de placer chaque étage de la pile dans le repère du personnage lorsque le corps est posé.
    def accessories(self, world, attach, g):
        for prop in model.PROPS:
            attach(prop, rot("X", g(prop + "_r")), Vector((0, g(prop + "_f"), g(prop + "_h", model.ROOT_Z) - model.ROOT_Z)))

    # Cette méthode permet de poser l'armature et de cacher les jetons absents (os réduit à rien) lorsqu'on rend ou
    # enregistre une image. Dans le jeu, cette visibilité se pilotera par la transparence (rig.json, « props »).
    def apply(self, rig, pose, frame=None):
        super().apply(rig, pose, frame)
        for prop in model.PROPS:
            bone = rig.pose.bones[prop]
            bone.scale = (1, 1, 1) if pose.get(prop + "_on") else (0.0001,) * 3
            if frame is not None:
                bone.keyframe_insert("scale", frame=frame)


RIG = FlatRig(model.JOINTS, model.SOLE, model.ROOT_Z)

STARTUP, ACTIVE, RECOVERY = 15, 3, 30
SMASH_FRAMES = STARTUP + ACTIVE + RECOVERY
RUN_SPEED = 24
# Charge : tick où chaque étage de la pile apparaît (60 au plus dans le jeu)
CHARGE_MAX = 60
LEVELS = ((0, "ChipsA"), (15, "ChipsB"), (30, "ChipsC"), (45, "ChipsD"))


# Cette méthode permet de décrire une pose par ses différences avec une autre lorsqu'elles se ressemblent.
def but(base, **changes):
    return {**base, **changes}


FEET = {"rf_x": model.LEG_X, "lf_x": -model.LEG_X}

# Garde au repos : dos voûté, menton rentré, genoux mous, deux poings trop bas
STANCE = {
    **FEET,
    "pf": -0.04, "pz": 1.38, "plean": 4, "clean": 16, "hnod": 4,
    "ra_sw": -8, "ra_el": 92, "ra_wr": 8, "la_sw": 26, "la_el": 78, "la_wr": 6,
    "rf_f": -0.34, "lf_f": 0.30,
}
SLUMP = but(STANCE, pz=1.27, pf=-0.10, clean=30, hnod=20, ra_sw=-20, ra_el=58, la_sw=12, la_el=44)
PERK = but(STANCE, pz=1.40, pf=0.0, clean=4, hnod=-8, ra_sw=4, ra_el=112, la_sw=42, la_el=94)
# Il remonte ses lunettes d'un doigt
GLASSES = but(STANCE, clean=18, hnod=12, la_sw=16, la_el=60, ra_sw=82, ra_el=78, ra_wr=16)
PUSH = but(GLASSES, clean=14, hnod=0, ra_sw=90, ra_el=80)
IDLE = [
    (12, STANCE), (12, SLUMP), (9, STANCE), (7, PERK), (12, STANCE), (12, SLUMP),
    (4, but(STANCE, ra_sw=40, ra_el=96)), (6, GLASSES), (5, PUSH), (5, GLASSES), (4, PUSH), (6, STANCE),
]


# Cette méthode permet d'échanger la gauche et la droite d'une pose lorsque la seconde foulée reprend la première.
def swapped(pose):
    pairs = {"ra_": "la_", "la_": "ra_", "rf_": "lf_", "lf_": "rf_"}
    return {**{pairs.get(k[:3], k[:3]) + k[3:]: v for k, v in pose.items()}, **FEET}


# Une foulée, pied gauche au sol : réception, poussée, envol, retombée. Entre les deux premières, le point d'appui recule
# d'exactement deux ticks de course.
CONTACT_TICKS = 2
STEP = [
    # Réception : tout le corps s'écrase, la tête plonge
    (CONTACT_TICKS, {**FEET, "pf": 0.0, "pz": 1.22, "plean": 12, "clean": 34, "hnod": 20, "lf_f": 0.54, "lf_p": 0, "rf_y": -0.74, "rf_z": 0.92, "rf_p": -80,
         "ra_sw": 70, "ra_el": 30, "ra_wr": -60, "la_sw": -62, "la_el": 14, "la_wr": 40}),
    (2, {**FEET, "pf": 0.02, "pz": 1.38, "plean": 10, "clean": 24, "hnod": 4, "lf_f": 0.54 - CONTACT_TICKS * RUN_SPEED / 60, "lf_p": -28, "rf_y": 0.40, "rf_z": 0.94, "rf_p": -14,
         "ra_sw": 20, "ra_el": 70, "ra_wr": -30, "la_sw": 20, "la_el": 74, "la_wr": -30}),
    # Envol : jambes en grand écart, tête en arrière, un bras au ciel et l'autre loin derrière, poignets mous
    (3, {**FEET, "pf": 0.04, "pz": 1.66, "plean": 0, "clean": 2, "hnod": -20, "lf_y": -0.90, "lf_z": 1.06, "lf_p": -84, "rf_y": 0.92, "rf_z": 1.30, "rf_p": 34,
         "ra_sw": -86, "ra_el": 24, "ra_wr": 50, "la_sw": 124, "la_el": 34, "la_wr": -70}),
    (2, {**FEET, "pf": 0.02, "pz": 1.50, "plean": 4, "clean": 12, "hnod": -8, "lf_y": -0.90, "lf_z": 1.22, "lf_p": -96, "rf_y": 0.88, "rf_z": 0.76, "rf_p": 30,
         "ra_sw": -74, "ra_el": 16, "ra_wr": 40, "la_sw": 100, "la_el": 30, "la_wr": -60}),
]
RUN = STEP + [(n, swapped(pose)) for n, pose in STEP]


# Cette méthode permet de placer toute la pile d'un coup lorsqu'elle tient encore debout dans les bras.
def pile(f, h, r=0.0, sway=0.0):
    pose = {}
    for level, (_, prop) in enumerate(LEVELS):
        # Les étages du plan de devant penchent un peu plus que ceux de derrière
        pose.update({prop + "_f": f, prop + "_h": h, prop + "_r": r + sway * (level % 2), prop + "_on": 1})
    return pose


# Cette méthode permet de placer les jetons qui volent : (avance, hauteur, bascule) des étages 1 et 3, des étages 2 et 4,
# puis de l'éclat. Deux étages d'un même plan bougent ensemble : s'ils se croisaient, leurs couleurs se mêleraient.
def scatter(back, front, burst):
    pose = {}
    for prop, place in zip(model.PROPS, (back, front, back, front, burst)):
        pose.update({prop + "_f": place[0], prop + "_h": place[1], prop + "_r": place[2], prop + "_on": 1})
    return pose


# Charge : la pile dans les bras, posée sur les avant-bras, le corps déjà sur la jambe arrière. Deux poses qui tremblent.
HUG = {
    **FEET,
    "pf": -0.34, "pz": 1.26, "plean": -6, "clean": -4, "hnod": -4,
    "ra_sw": 12, "ra_el": 74, "ra_wr": 8, "la_sw": 20, "la_el": 68, "la_wr": 8,
    "rf_f": -0.76, "lf_f": 0.32, **pile(1.18, 1.46, 0, -1.2),
}
HUG_LOW = but(HUG, pz=1.19, clean=0, hnod=3, ra_sw=8, ra_el=78, la_sw=16, la_el=72, **pile(1.15, 1.38, 2, 0.6))
CHARGE = [(5, HUG), (5, HUG_LOW)]

# Tout le poids part en arrière, la pile vient sur la poitrine, le pied avant décolle
WIND = but(HUG, pf=-0.54, pz=1.24, plean=-16, clean=-18, hnod=-8, ra_sw=-14, ra_el=92, la_sw=-6, la_el=86, lf_f=0.24, lf_h=0.12, lf_p=14, **pile(0.66, 1.52, 9, 0.6))
WIND_MAX = but(WIND, pf=-0.72, pz=1.20, plean=-26, clean=-32, hnod=-16, ra_sw=-38, ra_el=104, la_sw=-28, la_el=98, lf_f=0.28, lf_h=0.46, lf_p=30, **pile(0.34, 1.50, 19, 1))
THROW = {
    **FEET,
    "pf": 0.50, "pz": 1.20, "plean": 14, "clean": 14, "hnod": 0,
    "ra_sw": 48, "ra_el": 50, "la_sw": 56, "la_el": 44, "ra_wr": 20, "la_wr": 20,
    "rf_f": -0.30, "rf_p": -30, "lf_y": 1.45, "lf_z": 0.52, "lf_p": 16, **pile(2.15, 1.72, -4, -2),
}
SHOVE = {
    **FEET,
    "pf": 1.14, "pz": 1.10, "plean": 24, "clean": 26, "hnod": -20,
    "ra_sw": 92, "ra_el": 0, "la_sw": 101, "la_el": 0, "ra_wr": 40, "la_wr": 40, "ra_st": 0.16, "la_st": 0.16,
    "rf_f": 0.28, "rf_p": -46, "lf_f": 1.96, "lf_p": 0,
    **scatter((3.36, 1.70, -8), (3.46, 1.80, -14), (3.25, 3.0, 0)),
}
SMASH = [
    (3, HUG_LOW), (4, WIND), (6, WIND_MAX), (2, THROW),
    (3, SHOVE),
    # Tenue : les bras restent tendus, les jetons retombent en deux temps
    (6, but(SHOVE, pf=1.12, pz=1.09, hnod=-14, ra_sw=90, la_sw=98, **scatter((3.05, 1.40, -20), (2.66, 1.45, -27), (3.02, 2.50, -20)))),
    (5, but(SHOVE, pf=1.10, pz=1.07, clean=32, hnod=0, ra_sw=80, la_sw=88, ra_st=0, la_st=0, **scatter((2.30, 1.62, -90), (1.16, 1.26, -90), (2.95, 1.72, -46)))),
    # Tout est parti : les bras tombent, puis il recule en garde
    (6, {**FEET, "pf": 0.80, "pz": 1.12, "plean": 12, "clean": 40, "hnod": 26, "ra_sw": 10, "ra_el": 8, "la_sw": 22, "la_el": 6, "rf_f": 0.10, "rf_p": -20, "lf_f": 1.50}),
    (6, {**FEET, "pf": 0.34, "pz": 1.22, "plean": 8, "clean": 26, "hnod": 14, "ra_sw": 0, "ra_el": 40, "la_sw": 20, "la_el": 36, "rf_f": -0.30, "lf_f": 0.80, "lf_h": 0.12, "lf_p": 10}),
    (7, but(STANCE, pz=1.34, clean=20, hnod=9)),
]

TRACKS = {"Idle": IDLE, "Run": RUN, "SmashForwardCharge": CHARGE, "SmashForward": SMASH}
LOOPS = {"Idle": True, "Run": True, "SmashForwardCharge": True, "SmashForward": False}


# Cette méthode permet d'obtenir les instants où une piste change de pose lorsqu'on n'enregistre que ceux-là.
def keys(name):
    at, result = 0, []
    for ticks, pose in TRACKS[name]:
        result.append((at, pose))
        at += ticks
    return result, at


# Cette méthode permet d'obtenir les poses d'une piste, une par image, lorsqu'on la mesure ou la rend.
def clip(name):
    return [pose for ticks, pose in TRACKS[name] for _ in range(ticks)]


# Cette méthode permet de retirer les étages que la charge n'a pas atteints lorsqu'un smash part après `ticks` de charge.
def at_level(pose, ticks):
    missing = {prop + "_on": 0 for start, prop in LEVELS if ticks < start}
    return {**pose, **missing}
