# Les animations du Livreur de pizza, en fonctions du temps (1 image = 1 tick du jeu, 60 par seconde).
# Conventions des poses : en tête de rigid_rig.py.
import math

import courier_model as model
from rigid_rig import Rig, curve, simulate, track

RIG = Rig(model.JOINTS, model.SOLE, model.ROOT_Z)

IDLE_FRAMES = 84
RUN_FRAMES = 22
CHARGE_FRAMES = 16
STARTUP, ACTIVE, RECOVERY = 15, 3, 30
SMASH_FRAMES = STARTUP + ACTIVE + RECOVERY

# Course : vitesse au sol sans glissement (studs/s), et durée de l'appui (images)
RUN_SPEED = 24
RUN_STANCE = 5

# Ressorts du sac et de la casquette. `period` en images, `limits` en degrés (x : le sac s'écarte du dos en négatif)
SECONDARY = {
    "Bag": {
        "tag": "bag",
        "period": 19,
        "damping": 0.22,
        "arm": (0, -0.55, -0.55),
        "swing": 0.55,
        "inertia": 0.55,
        "bounce": 0.75,
        "limits": ((-34, 3), (-16, 16), (-26, 26)),
        "lift": (-0.10, 0.13),
    },
    "Cap": {
        "tag": "cap",
        "period": 11,
        "damping": 0.30,
        "arm": (0, 0.1, 0.5),
        "swing": 0.22,
        "inertia": 0.22,
        "bounce": 0.35,
        "limits": ((-9, 9), (-7, 7), (-9, 9)),
        "lift": (-0.01, 0.10),
    },
}

# Ressorts du repos : plus souples, pour que le retard du sac se voie sur un mouvement lent
IDLE_SECONDARY = {
    "Bag": {**SECONDARY["Bag"], "period": 29, "swing": 0.8, "lift": (-0.10, 0.14)},
    "Cap": {**SECONDARY["Cap"], "period": 16},
}

# Ressorts du smash : lacet du sac bridé, pour qu'il traîne puis cogne le dos sans venir masquer le buste
SMASH_SECONDARY = {**SECONDARY, "Bag": {**SECONDARY["Bag"], "limits": ((-34, 3), (-14, 14), (-14, 3))}}

# Garde : pied gauche devant, pied droit derrière ouvert vers la caméra, poing gauche au menton, poing droit bas et en
# retrait pour laisser voir le polo, menton relevé. Les bras se donnent dans le repère du buste (follow = 1).
STANCE = {
    "px": 0.0, "pf": -0.10, "pz": 1.32, "plean": 8, "pyaw": -18, "proll": 0,
    "clean": 15, "cyaw": -34, "croll": 0,
    "hnod": -4, "hyaw": -16, "hroll": 0,
    "ra_sw": -78, "ra_sp": 24, "ra_tw": 0, "ra_el": 110, "ra_wr": 0, "ra_ht": 0, "ra_st": 0,
    "la_sw": 13, "la_sp": 8, "la_tw": 8, "la_el": 106, "la_wr": 0, "la_ht": 0,
    "follow": 1,
    "rf_f": -0.70, "rf_x": 0.52, "rf_h": 0, "rf_p": 0, "rf_yaw": -40, "rk": 10,
    "lf_f": 0.52, "lf_x": -0.44, "lf_h": 0, "lf_p": 0, "lf_yaw": -8, "lk": 8,
}


# Cette méthode permet de jouer la garde au repos : deux rebonds par boucle, le poids passe d'une jambe à l'autre, le
# buste puis la tête puis les poings suivent chacun avec un peu plus de retard.
def idle(t):
    turn = 2 * math.pi * t / IDLE_FRAMES
    pose = dict(STANCE)

    # Rebond : descente souple, remontée plus vive (deuxième harmonique)
    def bounce(delay):
        a = 2 * turn - delay
        return math.cos(a) + 0.22 * math.sin(2 * a)

    # Cette méthode permet de suivre le transfert du poids (un aller-retour par boucle) lorsqu'une partie traîne.
    def sway(delay):
        return math.sin(turn - delay)

    pose["pz"] += 0.142 * bounce(0)
    pose["pf"] += 0.20 * sway(0)
    pose["px"] += 0.08 * sway(0)
    pose["pyaw"] += 5 * sway(0.2)
    pose["proll"] += 4 * sway(0)
    pose["clean"] += -4 * bounce(0.7) + 4 * sway(0.4)
    pose["cyaw"] += 8 * sway(0.5)
    pose["croll"] += -4 * sway(0.4)
    pose["hnod"] += -3 * bounce(1.3)
    pose["hyaw"] += 4 * sway(1.0)
    pose["hroll"] += 4 * sway(0.9)
    pose["la_sw"] += 7 * bounce(1.5) - 5 * sway(0.9)
    # Fin de boucle : le buste ramène le poing gauche devant la bouche, l'avant-bras s'ouvre pour laisser voir le sourire
    pose["la_el"] += -8 * bounce(1.7) - 16 * ((1 - sway(0.9)) / 2) ** 2
    pose["ra_sw"] += 8 * bounce(1.6) - 6 * sway(0.9)
    pose["ra_el"] += -7 * bounce(1.9)
    pose["ra_sp"] += 4 * bounce(1.2)
    return pose


# Cette méthode permet de placer une cheville pendant la course : appui qui recule à vitesse constante en déroulant
# la semelle, puis talon aux fesses, genou haut, jambe jetée devant. `t` compte depuis le contact de ce pied.
def run_leg(t):
    speed = RUN_SPEED / 60
    contact = 0.88

    # Inclinaison pendant l'appui : talon d'abord, à plat, puis poussée sur la pointe
    def stance_pitch(at):
        return curve([(0, 16), (1, 0), (2.2, 0), (RUN_STANCE, -62)], at, (-18, -30))

    # Cette méthode permet de placer la cheville du pied posé lorsque l'appui en est à l'image `at`.
    def planted(at):
        pitch = stance_pitch(at)
        ahead, height = RIG.roll(pitch)
        return contact - speed * at + ahead, height, pitch

    t = t % RUN_FRAMES
    if t <= RUN_STANCE:
        return planted(t)
    y0, z0, p0 = planted(RUN_STANCE)
    y1, z1, p1 = planted(0)
    # Pente de départ de la cheville : celle du déroulé, pour quitter le sol sans à-coup
    yb, zb, _ = planted(RUN_STANCE - 0.05)
    leave = ((y0 - yb) / 0.05, (z0 - zb) / 0.05)
    end = RUN_FRAMES
    ys = [(RUN_STANCE, y0), (7.5, -1.12), (10.5, -0.86), (14, 0.22), (17.5, 0.90), (19.8, 1.00), (end, y1)]
    zs = [(RUN_STANCE, z0), (7.5, 1.42), (10.5, 1.62), (14, 1.24), (17.5, 1.12), (19.8, 0.92), (end, z1)]
    ps = [(RUN_STANCE, p0), (7.5, -104), (10.5, -112), (14, -46), (17.5, 14), (19.8, 28), (end, p1)]
    return curve(ys, t, (leave[0], -speed)), curve(zs, t, (leave[1], -0.10)), curve(ps, t, (-20, -4))


# Cette méthode permet de jouer la course calée sur RUN_SPEED : buste très penché, bassin et épaules en opposition,
# bras amples coudes pliés, corps bas à l'appui et haut en vol. Pied gauche posé à l'image 0, droit à la moitié.
def run(t):
    turn = 2 * math.pi * t / RUN_FRAMES
    pose = {"follow": 0.45}
    for tag, x, delay in (("lf", -0.30, 0), ("rf", 0.30, RUN_FRAMES / 2)):
        y, z, pitch = run_leg(t - delay)
        pose.update({f"{tag}_x": x, f"{tag}_y": y, f"{tag}_z": z, f"{tag}_p": pitch, f"{tag}_yaw": 0})
    low = 2 * turn - 2 * math.pi * 2 * 2.0 / RUN_FRAMES
    pose["pz"] = 1.60 - 0.17 * math.cos(low)
    pose["pf"] = -0.10
    pose["pyaw"] = -20 * math.cos(turn - 0.15)
    pose["proll"] = 5 * math.sin(turn - 0.4)
    pose["plean"] = 20 + 3 * math.cos(low)
    pose["clean"] = 38 + 4.5 * math.cos(low - 0.5)
    pose["cyaw"] = 30 * math.cos(turn - 0.35)
    pose["croll"] = -5 * math.sin(turn - 0.6)
    pose["hnod"] = 12 + 4.5 * math.cos(low - 1.1)
    pose["hyaw"] = -7 + 5 * math.cos(turn - 0.6)
    pose["hroll"] = 3 * math.sin(turn - 0.6)
    for tag, phase in (("ra", 0.0), ("la", math.pi)):
        swing = math.cos(turn - 0.30 - phase)
        fold = math.cos(turn - 0.75 - phase)
        pose[tag + "_sw"] = -18 + 70 * swing
        pose[tag + "_el"] = 62 + 22 * fold
        pose[tag + "_sp"] = 30
        # Devant, l'avant-bras s'ouvre vers l'extérieur : le poing passe à côté de la tête, plus large que les épaules
        pose[tag + "_tw"] = -8 - 20 * swing
        pose[tag + "_wr"] = -10 * math.cos(turn - 1.1 - phase)
    return pose


# Pose de charge : tassé sur la jambe arrière, buste vrillé dos au coup, poing droit haut et loin derrière, poing gauche
# replié contre le buste. Rien ne dépasse vers l'avant : tout le volume est derrière.
CHARGE = {
    **STANCE,
    "px": 0.06, "pf": -0.36, "pz": 1.16, "plean": -4, "pyaw": -48, "proll": 4,
    "clean": -4, "cyaw": -92, "croll": 5,
    "hnod": 6, "hyaw": -12, "hroll": -6,
    "ra_sw": 0, "ra_sp": 98, "ra_tw": -90, "ra_el": 62,
    "la_sw": 14, "la_sp": 6, "la_tw": 10, "la_el": 92,
    "rf_f": -0.78, "lf_f": 0.36, "lf_p": -26, "lf_yaw": -14, "rk": 16, "lk": 4,
}

# Prises de la frappe : longue torsion (0 à 11), bascule en quatre images (12 à 15), dépassement, tenue jusqu'à 23,
# retour amorti. Le bras part en crochet à hauteur d'épaule : le coude passe devant, puis l'avant-bras se déplie.
SMASH = [
    (0, CHARGE),
    # Le poids s'enfonce encore, le genou avant monte, le buste se renverse
    (5, {"pf": -0.50, "pz": 1.12, "lf_f": 0.38, "lf_h": 0.30, "lf_p": 0, "hnod": 0, "ra_sp": 119, "ra_el": 20}),
    (7, {"cyaw": -101, "clean": -15, "plean": -14, "croll": 8, "pyaw": -58}),
    (10, {"rf_f": -0.78, "pf": -0.50, "pz": 1.40, "pyaw": -50, "lf_f": 0.44, "lf_h": 0.62, "lf_p": 14, "lf_yaw": -6, "cyaw": -100, "clean": -15, "ra_sw": 0, "ra_sp": 126, "ra_tw": -90, "ra_el": 4, "hnod": 0, "rf_p": 0, "rf_h": 0, "rf_yaw": -40, "la_sw": 14, "la_el": 94, "la_sp": 6, "ra_st": 0}),
    (11, {"lf_f": 0.46}),
    # Le corps se jette : le bassin part le premier, les deux pieds quittent le sol, le poing est encore derrière la tête
    (13, {"pf": 0.62, "pz": 1.32, "pyaw": -12, "rf_f": -0.44, "rf_h": 0.05, "rf_p": -34, "rf_yaw": -20, "lf_f": 1.62, "lf_h": 0.34, "lf_p": 16, "cyaw": -48, "clean": 4, "plean": 6, "ra_sw": 92, "ra_sp": 88, "ra_tw": 2, "ra_el": 78, "la_sw": 10, "la_sp": 34, "la_el": 90, "ra_st": 0}),
    # Impact : tout est passé devant, la tête reste en retrait
    (15, {"pf": 1.48, "pz": 1.16, "pyaw": 6, "proll": -4, "rf_f": 0.03, "rf_h": 0, "rf_p": -32, "rf_yaw": -12, "lf_f": 2.52, "lf_h": 0, "lf_p": 0, "cyaw": 30, "clean": 13, "plean": 14, "croll": -17, "ra_sw": 113, "ra_sp": 30, "ra_tw": 0, "ra_el": 4, "ra_st": 0.30, "la_sw": -58, "la_sp": 40, "la_el": 40, "hnod": -7, "hyaw": -36, "hroll": 3}),
    # Dépassement, puis pose tenue qui se tasse lentement
    (17, {"pf": 1.57, "pz": 1.12, "pyaw": 8, "cyaw": 26, "clean": 13, "ra_sw": 115, "ra_sp": 26, "ra_el": 0, "ra_st": 0.30, "la_sw": -100, "la_el": 24, "hnod": -10, "hyaw": -41, "rf_f": 0.09}),
    (19, {"ra_st": 0}),
    (23, {"pf": 1.50, "pz": 1.10, "pyaw": 8, "plean": 14, "cyaw": 22, "clean": 14, "croll": -16, "ra_sw": 111, "ra_sp": 24, "ra_tw": 0, "ra_el": 4, "la_sw": -92, "la_sp": 40, "la_el": 28, "hnod": -3, "hyaw": -28, "hroll": 3, "proll": -4, "rf_f": 0.09, "rf_h": 0, "rf_p": -32, "rf_yaw": -12, "lf_f": 2.52, "lf_h": 0, "lf_p": 0, "lf_yaw": -6}),
    # Retour : le bassin recule d'abord, le pied avant suit, puis le pied arrière ; les poings en dernier
    (30, {"pf": 0.86, "pz": 1.20, "cyaw": 14, "ra_sw": 66, "ra_sp": 26, "ra_el": 62, "la_sw": -40, "la_el": 60}),
    (31, {"lf_f": 1.40, "lf_h": 0.20, "lf_p": 10}),
    (36, {"lf_f": 0.52, "lf_h": 0, "lf_p": 0, "pf": 0.16, "pz": 1.30, "rf_f": 0.03, "rf_h": 0, "rf_p": -16, "cyaw": -24, "clean": 10, "pyaw": -10, "ra_sw": -20, "ra_el": 116, "la_sw": 16, "la_el": 96}),
    (39, {"rf_f": -0.38, "rf_h": 0.14, "rf_p": -10}),
    (42, {"rf_f": -0.70, "rf_h": 0, "rf_p": 0, "pf": -0.16, "pz": 1.36, "cyaw": -38, "clean": 12, "ra_sw": -72, "la_sw": 40}),
]


# Cette méthode permet de tenir la charge en boucle : tremblement rapide des poings et de la tête, corps qui se tasse.
def charge(t):
    pose = dict(CHARGE)
    turn = 2 * math.pi * t / CHARGE_FRAMES
    shake, slow = math.sin(4 * turn), math.sin(turn)
    pose["pz"] += -0.025 * slow + 0.008 * shake
    pose["pf"] += -0.02 * slow
    pose["cyaw"] += -2.5 * slow + 0.9 * shake
    pose["clean"] += 1.5 * slow
    pose["hnod"] += 1.2 * math.sin(4 * turn + 0.8) - 1.2 * math.sin(0.8) * math.cos(4 * turn)
    pose["ra_sp"] += 3 * slow + 2.2 * shake
    pose["ra_el"] += 2.4 * shake
    pose["la_el"] += 1.8 * shake
    pose["croll"] += 0.8 * shake
    return pose


# Cette méthode permet de jouer la frappe relâchée : de la charge au retour en garde (première image du repos).
# Avant l'image 0, la charge tourne encore : le sac et la casquette arrivent avec leur élan.
def smash(t):
    if t < 0:
        return charge(t % CHARGE_FRAMES)
    return track(SMASH + [(SMASH_FRAMES, idle(0))], t)


# Cette méthode permet de passer d'une pose à l'autre lorsque le jeu ferait un fondu (entrée en charge dans la vidéo).
def blend(a, b, alpha):
    alpha = alpha * alpha * (3 - 2 * alpha)
    return {key: a.get(key, 0) + (b.get(key, 0) - a.get(key, 0)) * alpha for key in {**a, **b}}


LOOPS = {"Idle": True, "Run": True, "SmashForwardCharge": True, "SmashForward": False}


# Cette méthode permet d'obtenir les poses d'une piste, une par image, lorsqu'on la fabrique, la mesure ou la rend.
def clip(name):
    source = {"Idle": (idle, IDLE_FRAMES), "Run": (run, RUN_FRAMES), "SmashForwardCharge": (charge, CHARGE_FRAMES), "SmashForward": (smash, SMASH_FRAMES)}
    at, frames = source[name]
    poses = simulate(RIG, at, frames, LOOPS[name], {"Idle": IDLE_SECONDARY, "Run": SECONDARY}.get(name, SMASH_SECONDARY), warm=0 if LOOPS[name] else CHARGE_FRAMES * 4)
    if not LOOPS[name]:
        # Fin de piste : le sac et la casquette rejoignent leur place dans la première image du repos
        rest = clip("Idle")[0]
        for i in range(12):
            a = (i + 1) / 12
            pose = poses[frames - 11 + i]
            for key in rest:
                if key.startswith(("bag_", "cap_")):
                    pose[key] += (rest[key] - pose[key]) * a * a * (3 - 2 * a)
    return poses
