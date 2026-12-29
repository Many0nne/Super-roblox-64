# Les animations du Chud : très peu de dessins, tenus longtemps, sans rien entre deux (interpolation constante) ni pendant
# une tenue. 1 image = 1 tick (60/s). Nombre de dessins et tenues : docs/characters.md, « Rythme du Chud ».
# Conventions des poses : en tête de rigid_rig.py. Le corps reste dans le plan de combat : ni lacet, ni bras écartés.
# Jetons : <pièce>_f, _h (avance et hauteur du bas de la pile), _r (bascule en degrés, négative vers l'avant), _on (visible).
import math

from mathutils import Matrix, Vector

import chud_model as model
from rigid_rig import Rig, rot


class FlatRig(Rig):
    """Le squelette commun, avec les jetons et la larme pour accessoires au lieu du sac et de la casquette."""

    # Larme quand la pose n'en dit rien : masquée. Seul l'effondrement du smash la montre (Tear_on)
    tear = False
    sliding = ("LowerTorso", "Head", "RightLowerArm", "RightHand", "LeftLowerArm", "LeftHand", *model.PROPS)

    # Cette méthode permet de placer les jetons dans le repère du personnage et la larme sur le visage lorsque le corps est
    # posé. `h_in` rentre la tête dans les épaules (studs), le long du cou : son contour y glisse sans s'ouvrir.
    def accessories(self, world, attach, g):
        for prop in model.CHIPS:
            attach(prop, rot("X", g(prop + "_r")), Vector((0, g(prop + "_f"), g(prop + "_h", model.ROOT_Z) - model.ROOT_Z)))
        world["Head"] = Matrix.Translation(world["UpperTorso"].to_3x3() @ Vector((0, 0, -g("h_in")))) @ world["Head"]
        attach("Tear", world["Head"].to_3x3())

    # Cette méthode permet de lever la main droite jusqu'à la branche des lunettes lorsqu'une pose les remonte. `short` :
    # ce qui manque au bout des doigts pour atteindre la charnière (studs).
    def touch_glasses(self, pose, version="A", short=0.0):
        world = self.solve(pose)
        target = world["Head"].translation + world["Head"].to_3x3() @ (Vector((0, *model.HINGE[version])) - self.pivot["Head"])
        away = target - world["RightUpperArm"].translation
        upper = model.SHOULDER[1] - model.ELBOW_Z + 0.58 * pose["ra_st"]
        lower = model.ELBOW_Z - model.WRIST_Z + 0.42 * pose["ra_st"] + model.FINGERS
        length = min(away.length - short, upper + lower - 0.002)
        bend = math.pi - math.acos((upper**2 + lower**2 - length**2) / (2 * upper * lower))
        inside = math.acos((upper**2 + length**2 - lower**2) / (2 * upper * length))
        aim = math.atan2(away.y, -away.z)
        return {**pose, "ra_sw": math.degrees(aim - inside), "ra_el": math.degrees(bend)}

    # Cette méthode permet de poser l'armature et de cacher les accessoires absents (os réduit à rien) lorsqu'on rend ou
    # enregistre une image. Dans le jeu, cette visibilité se pilotera par la transparence (rig.json, « props »).
    def apply(self, rig, pose, frame=None):
        super().apply(rig, pose, frame)
        for prop in model.PROPS:
            bone = rig.pose.bones[prop]
            bone.scale = (1, 1, 1) if pose.get(prop + "_on", prop == "Tear" and self.tear) else (0.0001,) * 3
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
# Contraste : il n'en peut plus. Cambré, bras jetés au ciel, tête renversée, jambes écartées
FED_UP = {
    **FEET,
    "pf": 0.06, "pz": 1.14, "plean": -10, "clean": -26, "hnod": -34,
    "ra_sw": -116, "ra_el": -8, "ra_wr": 30, "la_sw": 118, "la_el": 22, "la_wr": -20,
    "rf_f": -0.62, "lf_f": 0.72, "lf_p": 0,
}
# Il remonte ses lunettes : tête rentrée, bout des doigts sur la branche, l'autre main sur la hanche (coude dans le dos)
GLASSES = RIG.touch_glasses(but(STANCE, pz=1.20, pf=-0.10, clean=20, hnod=14, la_sw=-68, la_el=104, ra_wr=0, ra_st=0.15, h_in=0.12), short=0.06)
IDLE = [(28, STANCE), (26, FED_UP), (28, STANCE), (26, GLASSES)]


# Cette méthode permet d'échanger la gauche et la droite d'une pose lorsque la seconde foulée reprend la première.
def swapped(pose):
    pairs = {"ra_": "la_", "la_": "ra_", "rf_": "lf_", "lf_": "rf_"}
    return {**{pairs.get(k[:3], k[:3]) + k[3:]: v for k, v in pose.items()}, **FEET}


# Une foulée en deux dessins opposés : grand écart en l'air, puis ramassé sur le pied qui reçoit. Pendant la tenue au sol, le
# pied avance avec le corps : à cette vitesse, un dessin tenu glisse forcément (mesuré par build_chud.py).
LEAP = {
    **FEET,
    "pf": 0.0, "pz": 1.86, "plean": 2, "clean": -8, "hnod": -20,
    "lf_y": 1.10, "lf_z": 1.72, "lf_p": 30, "rf_y": -1.10, "rf_z": 1.60, "rf_p": -96,
    "ra_sw": 88, "ra_el": 10, "ra_wr": -50, "la_sw": -96, "la_el": 14, "la_wr": 50,
}
LAND = {
    **FEET,
    "pf": -0.10, "pz": 0.84, "plean": 24, "clean": 56, "hnod": 30,
    "lf_f": 0.16, "lf_p": 0, "rf_y": -0.52, "rf_z": 0.70, "rf_p": -70,
    "ra_sw": -34, "ra_el": 100, "ra_wr": 0, "la_sw": -10, "la_el": 96, "la_wr": 0,
}
STEP = [(5, LEAP), (4, LAND)]
RUN = STEP + [(n, swapped(pose)) for n, pose in STEP]


# Cette méthode permet de placer toute la pile d'un coup lorsqu'elle tient encore debout dans les bras.
def pile(f, h, r=0.0, sway=0.0):
    pose = {}
    for level, (_, prop) in enumerate(LEVELS):
        # Les étages du plan de devant penchent un peu plus que ceux de derrière
        pose.update({prop + "_f": f, prop + "_h": h, prop + "_r": r + sway * (level % 2), prop + "_on": 1})
    return pose


# Cette méthode permet de placer des jetons un par un : pièce -> (avance, hauteur, bascule). Deux étages d'un même plan (1 et
# 3, 2 et 4) ne doivent pas se croiser : leurs couleurs se mêleraient.
def place(**props):
    pose = {}
    for prop, (f, h, r) in props.items():
        pose.update({prop + "_f": f, prop + "_h": h, prop + "_r": r, prop + "_on": 1})
    return pose


# Charge : la pile dans les bras, posée sur les avant-bras. Un seul dessin : la pile qui grandit fait toute l'animation
HUG = {
    **FEET,
    "pf": -0.34, "pz": 1.26, "plean": -6, "clean": -4, "hnod": -4,
    "ra_sw": 12, "ra_el": 74, "ra_wr": 8, "la_sw": 20, "la_el": 68, "la_wr": 8,
    "rf_f": -0.76, "lf_f": 0.32, **pile(1.18, 1.46, 0, -1.2),
}
CHARGE = [(LEVELS[1][0], HUG)]

# Préparation : la pile hissée loin derrière la tête, corps cambré, jambe avant lancée
HOIST = {
    **FEET,
    "pf": -0.42, "pz": 1.12, "plean": -24, "clean": -36, "hnod": -26,
    "ra_sw": -142, "ra_el": 10, "ra_wr": 0, "la_sw": -132, "la_el": 10, "la_wr": 0,
    "rf_f": -0.86, "rf_p": 0, "lf_y": 0.62, "lf_z": 0.86, "lf_p": 40,
    **pile(-2.10, 2.98, 34, 0),
}
# Impact : la plus grande fente possible, bras tendus, toute la pile devant. Figé jusqu'à la fin de la tenue
SHOVE = {
    **FEET,
    "pf": 0.98, "pz": 0.86, "plean": 46, "clean": 64, "hnod": -20,
    "ra_sw": 101, "ra_el": 0, "la_sw": 110, "la_el": 0, "ra_wr": 40, "la_wr": 40, "ra_st": 0.16, "la_st": 0.16,
    "rf_f": -0.36, "rf_p": -38, "lf_f": 1.98, "lf_p": 0,
    **pile(3.64, 1.72, -8), **place(ChipsBurst=(3.64, 1.72, -8)),
}
# Effondrement : à genoux devant ses jetons, dos rond, tête pendante, mains au sol ; le seul dessin qui pleure
BROKE = {
    **FEET,
    "pf": 0.62, "pz": 0.84, "plean": 30, "clean": 52, "hnod": 50, "Tear_on": 1,
    "ra_sw": 14, "ra_el": 0, "la_sw": 26, "la_el": 0, "ra_wr": 30, "la_wr": 30,
    "rf_y": 0.03, "rf_z": 0.25, "rf_p": -172, "lf_y": 0.13, "lf_z": 0.25, "lf_p": -172,
    **place(ChipsB=(1.20, 0.80, -90), ChipsD=(1.42, 1.25, -90), ChipsFloor=(3.80, 0.0, 0)),
}
SMASH = [(STARTUP, HOIST), (ACTIVE + 15, SHOVE), (RECOVERY - 15, BROKE)]

TRACKS = {"Idle": IDLE, "Run": RUN, "SmashForwardCharge": CHARGE, "SmashForward": SMASH}
# Nombre de dessins différents au plus par piste, et tenue la plus courte admise au repos : le rythme du personnage
DRAWINGS = {"Idle": 3, "Run": 4, "SmashForwardCharge": 1, "SmashForward": 4}
IDLE_HOLD = (24, 30)
LOOPS = {"Idle": True, "Run": True, "SmashForwardCharge": True, "SmashForward": False}


# Cette méthode permet d'obtenir les instants où une piste change de dessin lorsqu'on n'enregistre que ceux-là.
def keys(name):
    at, result = 0, []
    for ticks, pose in TRACKS[name]:
        result.append((at, pose))
        at += ticks
    return result, at


# Cette méthode permet de lister les dessins différents d'une piste lorsqu'on contrôle son rythme.
def drawings(name):
    result = []
    for _, pose in TRACKS[name]:
        if pose not in result:
            result.append(pose)
    return result


# Cette méthode permet d'obtenir les poses d'une piste, une par image, lorsqu'on la mesure ou la rend.
def clip(name):
    return [pose for ticks, pose in TRACKS[name] for _ in range(ticks)]


# Cette méthode permet de retirer les étages que la charge n'a pas atteints lorsqu'un smash part après `ticks` de charge.
def at_level(pose, ticks):
    missing = {prop + "_on": 0 for start, prop in LEVELS if ticks < start}
    return {**pose, **missing}
