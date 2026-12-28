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

# Garde : pied gauche devant, pied droit derrière ouvert vers la caméra, poing gauche en avant, poing droit armé
STANCE = {
    "px": 0.0, "pf": -0.06, "pz": 1.45, "plean": 6, "pyaw": -16, "proll": 0,
    "clean": 12, "cyaw": -30, "croll": 0,
    "hnod": 3, "hyaw": -14, "hroll": 0,
    "ra_sw": -8, "ra_sp": 34, "ra_tw": 22, "ra_el": 108, "ra_wr": 0, "ra_ht": 0,
    "la_sw": 52, "la_sp": 14, "la_tw": 12, "la_el": 54, "la_wr": 0, "la_ht": 0,
    "follow": 0.35,
    "rf_f": -0.62, "rf_x": 0.52, "rf_h": 0, "rf_p": 0, "rf_yaw": -40, "rk": 8,
    "lf_f": 0.50, "lf_x": -0.44, "lf_h": 0, "lf_p": 0, "lf_yaw": -8, "lk": 6,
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

    pose["pz"] += 0.10 * bounce(0)
    pose["pf"] += 0.17 * sway(0)
    pose["px"] += 0.05 * sway(0)
    pose["pyaw"] += 4 * sway(0.2)
    pose["proll"] += 2.5 * sway(0)
    pose["clean"] += -3.6 * bounce(0.7) + 3 * sway(0.4)
    pose["cyaw"] += 7 * sway(0.5)
    pose["croll"] += -2.5 * sway(0.4)
    pose["hnod"] += -2.4 * bounce(1.3)
    pose["hyaw"] += 3 * sway(1.0)
    pose["hroll"] += 3 * sway(0.9)
    pose["la_sw"] += 8 * bounce(1.5) + 6 * sway(0.9)
    pose["la_el"] += -6 * bounce(1.7) + 5 * sway(1.2)
    pose["ra_sw"] += 8 * bounce(1.6) - 7 * sway(0.9)
    pose["ra_el"] += -5 * bounce(1.9)
    pose["ra_sp"] += 2.5 * bounce(1.2)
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


# Pose de charge : tassé sur la jambe arrière, buste vrillé dos au coup, poing droit loin derrière, bras gauche en visée
CHARGE = {
    **STANCE,
    "px": 0.06, "pf": -0.62, "pz": 1.20, "plean": -4, "pyaw": -46, "proll": 4,
    "clean": -2, "cyaw": -78, "croll": 7,
    "hnod": 8, "hyaw": -10, "hroll": -7,
    "ra_sw": -62, "ra_sp": 24, "ra_tw": 6, "ra_el": 70, "ra_wr": -12,
    "la_sw": 60, "la_sp": 4, "la_tw": 10, "la_el": 48,
    "follow": 0.0,
    "rf_f": -1.00, "lf_f": 0.46, "lf_p": -26, "lf_yaw": -14, "rk": 16, "lk": 4,
}

# Prises de la frappe : longue torsion (0 à 10), bascule en quatre images (11 à 15), dépassement, tenue, retour amorti.
SMASH = [
    (0, CHARGE),
    # Le poids s'enfonce encore, la jambe avant se lève, le buste se renverse
    (5, {"pf": -0.84, "pz": 1.15, "lf_f": 0.48, "lf_h": 0.36, "lf_p": 2, "la_sw": 80, "la_el": 26, "hnod": -5, "ra_sw": -82, "ra_el": 48}),
    (7, {"cyaw": -100, "clean": -26, "plean": -16, "croll": 10, "pyaw": -58, "ra_sp": 26}),
    (10, {"rf_f": -1.00, "pf": -0.66, "pz": 1.30, "pyaw": -46, "lf_f": 0.86, "lf_h": 0.62, "lf_p": 28, "lf_yaw": -6, "cyaw": -98, "clean": -25, "la_sw": 78, "la_el": 20, "ra_sw": -92, "ra_el": 52, "hnod": -3, "rf_p": 0, "rf_yaw": -40}),
    # Le bassin part le premier, le pied claque au sol, l'épaule et le poing sont encore derrière
    (13, {"pf": 0.60, "pz": 1.32, "pyaw": 10, "rf_f": -0.78, "lf_f": 1.54, "lf_h": 0.16, "lf_p": 8, "cyaw": -52, "clean": 8, "plean": 6, "ra_sw": -60, "ra_el": 108, "ra_sp": 30, "la_sw": 58, "la_el": 60, "rf_p": -34, "rf_yaw": -20}),
    (14.4, {"lf_f": 1.76, "lf_h": 0}),
    # Impact : tout est passé devant
    (15, {"rf_f": -0.67, "pf": 1.08, "pz": 1.28, "pyaw": 24, "proll": -4, "lf_p": 0, "cyaw": 40, "clean": 20, "plean": 14, "croll": -4, "ra_sw": 102, "ra_el": 8, "ra_sp": 6, "ra_tw": 0, "ra_wr": 0, "la_sw": -62, "la_el": 50, "la_sp": 34, "hnod": 7, "hyaw": 0, "hroll": 4, "rf_p": -58, "rf_yaw": -10}),
    # Dépassement, puis pose tenue qui se tasse lentement
    (17, {"rf_f": -0.60, "pf": 1.26, "pz": 1.18, "pyaw": 28, "cyaw": 52, "clean": 27, "ra_sw": 107, "ra_el": 0, "ra_sp": 4, "la_sw": -104, "la_el": 24, "hnod": 11, "rf_p": -66}),
    (21, {"pf": 1.21, "pz": 1.20, "cyaw": 47, "clean": 24, "ra_sw": 103, "ra_el": 6, "la_sw": -94, "hnod": 8}),
    (28, {"rf_f": -0.62, "pf": 1.15, "pz": 1.22, "pyaw": 24, "plean": 15, "cyaw": 42, "clean": 22, "ra_sw": 97, "ra_el": 14, "la_sw": -78, "la_el": 34, "hnod": 8, "lf_f": 1.80, "lf_h": 0, "lf_p": 0, "rf_p": -64, "rf_yaw": -10, "hyaw": 0, "la_sp": 34}),
    # Retour : le bassin recule d'abord, le pied avant suit, les poings reviennent en garde en dernier
    (34, {"rf_f": -0.70, "pf": 0.56, "pz": 1.30, "pyaw": 12, "cyaw": 20, "clean": 20, "ra_sw": 48, "ra_el": 70, "lf_f": 1.46, "lf_h": 0.08, "lf_p": 14, "rf_p": -44, "la_sw": -14}),
    (38, {"rf_f": -0.72, "rf_h": 0, "rf_p": -24, "lf_f": 0.70, "lf_h": 0.20, "lf_p": 6, "ra_sw": 4, "ra_el": 118, "la_sw": 36, "la_el": 74}),
    (41.5, {"lf_f": 0.50, "lf_h": 0, "lf_p": 0}),
    (42, {"pf": -0.18, "pz": 1.42, "pyaw": -20, "cyaw": -38, "clean": 6, "plean": 4, "hnod": 0}),
    # Dernier petit pas : le pied arrière reprend sa place dans la garde
    (43, {"rf_f": -0.68, "rf_h": 0.08, "rf_p": -10}),
    (44, {"ra_sw": -14, "la_sw": 60, "la_el": 50}),
    (46, {"rf_f": -0.62, "rf_h": 0, "rf_p": 0}),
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
    pose["ra_sw"] += -3 * slow + 2.2 * shake
    pose["ra_el"] += 2.4 * shake
    pose["la_sw"] += 1.8 * shake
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
    poses = simulate(RIG, at, frames, LOOPS[name], SECONDARY, warm=0 if LOOPS[name] else CHARGE_FRAMES * 4)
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
