# Les animations du Chud : des dessins tenus, sans rien entre deux (interpolation constante) ni pendant une tenue. Peu de
# dessins et longues tenues pour les coups ; assez de dessins pour se lire comme un mouvement dans les déplacements.
# 1 image = 1 tick (60/s). Règle complète : docs/characters.md, « Rythme du Chud ».
# Conventions des poses : en tête de rigid_rig.py. Le corps reste dans le plan de combat : ni lacet, ni bras écartés.
# Jetons : <pièce>_f, _h (avance et hauteur du bas de la pile), _r (bascule en degrés, négative vers l'avant), _on (visible).
import math

import chud_attacks as attacks
import chud_states as states
from chud_rig import CHARGE_MAX, EFFORT, FALLING, FEET, RIG, SPIN_AT, STANCE, but, engine_setting, game_stats, spun, swapped


STARTUP, ACTIVE, RECOVERY = (attacks.MOVES["SmashForward"][key] for key in ("startup", "active", "recovery"))
SMASH_FRAMES = STARTUP + ACTIVE + RECOVERY
RUN_SPEED = 24
# Charge : tick où chaque étage de la pile apparaît
LEVELS = ((0, "ChipsA"), (15, "ChipsB"), (30, "ChipsC"), (45, "ChipsD"))


# Repos : il s'affaisse (épaules, puis tête, bras qui pendent), puis se redresse d'un soupir. Une respiration, aucun geste
SINK = but(STANCE, pz=1.34, pf=-0.06, clean=25, hnod=18, ra_sw=-4, ra_el=54, la_sw=20, la_el=46)
SLUMP = but(STANCE, pz=1.26, pf=-0.12, plean=8, clean=38, hnod=36, ra_sw=4, ra_el=14, ra_wr=0, la_sw=14, la_el=12, la_wr=0)
INHALE = but(STANCE, pz=1.40, pf=-0.02, plean=0, clean=6, hnod=-6, ra_sw=-14, ra_el=74, la_sw=16, la_el=66)
IDLE = [(28, STANCE), (8, SINK), (36, SLUMP), (14, INHALE)]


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
         "ra_sw": -86, "ra_el": 24, "ra_wr": 50, "la_sw": 76, "la_el": 22, "la_wr": -70}),
    (2, {**FEET, "pf": 0.02, "pz": 1.50, "plean": 4, "clean": 12, "hnod": -8, "lf_y": -0.90, "lf_z": 1.22, "lf_p": -96, "rf_y": 0.88, "rf_z": 0.76, "rf_p": 30,
         "ra_sw": -74, "ra_el": 16, "ra_wr": 40, "la_sw": 64, "la_el": 26, "la_wr": -60}),
]
RUN = STEP + [(n, swapped(pose)) for n, pose in STEP]


# Marche : il traîne les pieds, bras morts, tête basse qui tombe à chaque pas. Le pied posé recule d'exactement l'avance du
# corps d'un dessin à l'autre ; l'autre racle le sol.
WALK_SPEED = 10
WALK_TICKS = (3, 2, 3, 2)


# Cette méthode permet de placer le pied posé lorsque `ticks` images ont passé depuis qu'il touche le sol.
def trail(ticks, front=0.62):
    return front - ticks * WALK_SPEED / 60


TRUDGE = {**FEET, "plean": 7, "ra_wr": -6, "la_wr": -6}
WALK_STEP = [
    but(TRUDGE, pf=0.0, pz=1.19, clean=30, hnod=31, lf_f=trail(0), rf_f=trail(10), rf_p=-28, ra_sw=24, ra_el=10, la_sw=-22, la_el=8),
    but(TRUDGE, pf=0.0, pz=1.24, clean=27, hnod=27, lf_f=trail(3), rf_f=-0.62, rf_h=0.04, rf_p=-32, ra_sw=18, ra_el=14, la_sw=-14, la_el=10),
    but(TRUDGE, pf=0.0, pz=1.35, clean=22, hnod=16, lf_f=trail(5), rf_f=-0.02, rf_h=0.05, rf_p=-14, ra_sw=4, ra_el=12, la_sw=2, la_el=12),
    but(TRUDGE, pf=0.02, pz=1.29, clean=24, hnod=18, lf_f=trail(8), lf_p=-14, rf_f=0.46, rf_h=0.05, rf_p=8, ra_sw=-12, ra_el=8, la_sw=14, la_el=12),
]
WALK = [(n, pose) for n, pose in zip(WALK_TICKS, WALK_STEP)] + [(n, swapped(pose)) for n, pose in zip(WALK_TICKS, WALK_STEP)]

# Freinage (6 à 8 images dans le jeu) : les pieds se plantent, la tête continue vers l'avant, puis part en arrière et
# l'entraîne ; tenu sur ce dernier dessin
BRACE = {**FEET, "pf": -0.38, "pz": 1.02, "lf_f": 0.62, "lf_p": 20, "rf_f": -0.14, "rf_p": 12}
SKID = [
    (3, but(BRACE, plean=-14, clean=-4, hnod=40, ra_sw=58, ra_el=16, la_sw=74, la_el=12)),
    (9, but(BRACE, pf=-0.40, plean=-24, clean=-36, hnod=-34, ra_sw=-84, ra_el=10, la_sw=104, la_el=14, ra_wr=30, la_wr=-30)),
]

# Préparation du saut (3 images) : tassé, tête rentrée dans les épaules, bras loin derrière
SQUAT = {
    **FEET,
    "pf": -0.22, "pz": 0.70, "plean": 34, "clean": 58, "hnod": 14, "h_in": 0.16,
    "ra_sw": -78, "ra_el": 0, "la_sw": -66, "la_el": 0, "rf_f": -0.26, "lf_f": 0.26,
}
JUMP_SQUAT = [(3, SQUAT)]

FALL = [(5, FALLING[0]), (4, FALLING[1]), (5, swapped(FALLING[0])), (4, swapped(FALLING[1]))]



# Cette méthode permet de connaître la durée des montées (images, au moins et au plus) lorsqu'une rotation doit tenir dedans :
# relâcher la touche écourte un saut du sol, jamais un saut en l'air. Mêmes règles que `Movement.airControls`.
def rise_ticks(stats):
    # Cette méthode permet de compter les images de montée lorsque la touche est relâchée après `held` images.
    def count(speed, held):
        y = ticks = 0
        while True:
            if ticks == held:
                kept = math.sqrt(max(stats["shortHopSpeed"] ** 2 - 2 * stats["gravity"] * y, 0))
                speed = min(speed, max(kept, stats["jumpReleaseSpeed"]))
            speed -= stats["gravity"] / 60
            if speed <= 0:
                return ticks
            y, ticks = y + speed / 60, ticks + 1

    ground = [count(stats["jumpSpeed"], held) for held in range(1, 40)] + [count(stats["shortHopSpeed"], None)]
    air = count(stats["airJumpSpeed"], None)
    return {"Jump": (min(ground), max(ground)), "AirJump": (air, air)}


# Sauts. Le moteur tient l'état `Jump` 34 images au plus, 16 au moins (touche relâchée pendant la montée), et `AirJump` 30 :
# le dernier dessin tourné doit être atteint avant, sinon la chute couperait la rotation. Chacun finit sur le premier dessin de
# la chute. Les angles sont choisis pour la TÊTE, qu'on suit des yeux : 60 degrés au plus d'un dessin au suivant.
# Vers l'avant ou sur place : le corps s'étire d'un coup, la tête trop lourde reste enfoncée dans les épaules ; un genou
# monte, tenu ; puis il se déplie
STRETCH = {
    **FEET, "pf": 0.0, "pz": 1.86, "plean": -8, "clean": -14, "hnod": 20, "h_in": 0.18,
    "ra_sw": -166, "ra_el": 0, "la_sw": -150, "la_el": 0,
    "lf_y": -0.04, "lf_z": 0.70, "lf_p": -72, "rf_y": -0.28, "rf_z": 0.72, "rf_p": -78,
}
JUMP = [
    (4, STRETCH),
    (19, {
        **FEET, "pf": 0.0, "pz": 1.66, "plean": 2, "clean": 6, "hnod": -14,
        "ra_sw": -58, "ra_el": 20, "la_sw": 90, "la_el": 6, "la_wr": -20,
        "lf_y": 0.46, "lf_z": 1.16, "lf_p": -16, "rf_y": -0.42, "rf_z": 0.62, "rf_p": -66,
    }),
    (5, {
        **FEET, "pf": 0.0, "pz": 1.64, "plean": -2, "clean": -2, "hnod": 8,
        "ra_sw": -104, "ra_el": 14, "la_sw": -58, "la_el": 14, "ra_wr": 10, "la_wr": 20,
        "lf_y": 0.56, "lf_z": 1.04, "lf_p": 0, "rf_y": -0.54, "rf_z": 0.84, "rf_p": -76,
    }),
    (6, FALLING[0]),
]

# Vers l'arrière : la tête part la première et entraîne le corps, presque allongé, dans un salto arrière d'un tour
LAYOUT = {
    **FEET, "pf": 0.0, "pz": 1.70, "plean": -8, "clean": -22, "hnod": -48,
    "ra_sw": 58, "ra_el": 10, "la_sw": 82, "la_el": 8, "ra_wr": -20, "la_wr": -20,
    "lf_y": 0.44, "lf_z": 0.88, "lf_p": -44, "rf_y": 0.26, "rf_z": 0.80, "rf_p": -56,
}
LAYOUT_CENTER = (-0.46, 2.76)
JUMP_BACK = [(3, spun(LAYOUT, LAYOUT_CENTER, angle)) for angle in (-5, 52, 109, 166, 223, 280)] + [(16, FALLING[0])]

# En l'air, vers l'avant : il se jette tête la première, à demi groupé, fait un tour et se déplie
PIKE = {
    **FEET, "pf": -0.10, "pz": 1.70, "plean": 30, "clean": 48, "hnod": 58, "h_in": 0.10,
    "ra_sw": -14, "ra_el": 24, "la_sw": 2, "la_el": 20, "ra_wr": 0, "la_wr": 0,
    "lf_y": 0.06, "lf_z": 0.74, "lf_p": -40, "rf_y": -0.12, "rf_z": 0.70, "rf_p": -48,
}
PIKE_CENTER = (1.39, 2.07)
OPEN = but(FALLING[0], ra_sw=-96, la_sw=60, lf_y=0.78, lf_z=1.16, rf_y=-0.80, rf_z=1.20, hnod=4)
OPEN_CENTER = (-0.15, 2.98)
AIR_JUMP = [(4, spun(PIKE, PIKE_CENTER, 13 - 55 * k)) for k in range(6)] + [(3, spun(OPEN, OPEN_CENTER, -350)), (3, FALLING[0])]

# En l'air, vers l'arrière : une boule serrée, genoux contre le visage, qui roule deux tours en arrière
BALL = {
    **FEET, "pf": -0.10, "pz": 1.70, "plean": 40, "clean": 74, "hnod": 84, "h_in": 0.20,
    "ra_sw": -46, "ra_el": 84, "la_sw": -34, "la_el": 78,
    "lf_y": 0.52, "lf_z": 1.36, "lf_p": -34, "rf_y": 0.36, "rf_z": 1.30, "rf_p": -40,
}
BALL_CENTER = (1.54, 1.84)
AIR_JUMP_BACK = [(2, spun(BALL, BALL_CENTER, 120 + 60 * k)) for k in range(11)] + [(3, spun(OPEN, OPEN_CENTER, 680)), (5, FALLING[0])]

# Chute rapide : il tombe comme un clou. Jambes jointes, pointes tendues, bras plaqués, tête enfoncée dans les épaules par la
# vitesse ; les pieds arrivent les premiers, sur la réception
FAST_FALL = [
    (2, {
        **FEET, "pf": 0.0, "pz": 1.74, "plean": 0, "clean": 2, "hnod": 14, "h_in": 0.12,
        "ra_sw": -64, "ra_el": 10, "la_sw": -48, "la_el": 10,
        "lf_y": 0.16, "lf_z": 0.74, "lf_p": -48, "rf_y": -0.18, "rf_z": 0.76, "rf_p": -60,
    }),
    (13, {
        **FEET, "pf": 0.0, "pz": 1.88, "plean": 0, "clean": 0, "hnod": 8, "h_in": 0.24,
        "ra_sw": -10, "ra_el": 0, "la_sw": 6, "la_el": 0, "ra_wr": 0, "la_wr": 0,
        "lf_y": 0.06, "lf_z": 0.70, "lf_p": -76, "rf_y": -0.06, "rf_z": 0.71, "rf_p": -80,
    }),
]

# Réception (4 images) : les jambes encaissent, puis la tête continue sa chute et l'emporte vers l'avant
LAND = [
    (2, {
        **FEET, "pf": -0.24, "pz": 0.74, "plean": 24, "clean": 34, "hnod": 6, "h_in": 0.18,
        "ra_sw": -118, "ra_el": 10, "la_sw": 108, "la_el": 14, "rf_f": -0.40, "lf_f": 0.34,
    }),
    (2, {
        **FEET, "pf": -0.40, "pz": 0.66, "plean": 40, "clean": 74, "hnod": 74, "h_in": 0.06,
        "ra_sw": -100, "ra_el": 0, "la_sw": -84, "la_el": 0, "rf_f": -0.40, "lf_f": 0.34,
    }),
]


# Pistes d'entrée, jouées au début d'un état selon celui d'où il vient (LEADS), comme les `leads` de docs/animations.md.
# Après la réception : le corps remonte d'abord, la tête pend encore, puis elle suit et dépasse un peu la garde
LAND_RECOVER = [
    (4, but(STANCE, pf=-0.28, pz=0.94, plean=22, clean=46, hnod=52, ra_sw=-30, ra_el=6, la_sw=-14, la_el=6, ra_wr=0, la_wr=0, rf_f=-0.38, lf_f=0.33)),
    (5, but(STANCE, pf=-0.14, pz=1.22, plean=9, clean=25, hnod=26, ra_sw=2, ra_el=22, la_sw=16, la_el=18, rf_f=-0.36, lf_f=0.32)),
    (5, but(STANCE, pz=1.40, plean=2, clean=11, hnod=1, ra_sw=-12, ra_el=78, la_sw=20, la_el=68)),
]
# Après le freinage : rejetée en arrière, la tête retombe vers l'avant et l'entraîne, puis il se cale
SKID_RECOVER = [
    (5, but(STANCE, pf=-0.14, pz=1.22, plean=6, clean=27, hnod=27, ra_sw=30, ra_el=20, la_sw=46, la_el=16, rf_f=-0.20, lf_f=0.50)),
    (5, but(STANCE, pf=-0.06, pz=1.36, plean=2, clean=10, hnod=-2, ra_sw=-14, ra_el=70, la_sw=14, la_el=62, rf_f=-0.30, lf_f=0.36)),
]
# Départ de course (14 images, plus vite que la course) : le corps part, la tête reste en arrière, puis elle le rattrape et
# l'entraîne ; le dernier dessin tombe sur le premier pied de la course
RUN_START = [
    (5, {
        **FEET, "pf": 0.30, "pz": 1.08, "plean": 34, "clean": 28, "hnod": -26,
        "ra_sw": -104, "ra_el": 6, "la_sw": -84, "la_el": 8, "ra_wr": 30, "la_wr": 30,
        "lf_f": -0.80, "lf_p": -40, "rf_y": 1.18, "rf_z": 0.98, "rf_p": 22,
    }),
    (5, {
        **FEET, "pf": 0.10, "pz": 1.28, "plean": 22, "clean": 44, "hnod": 24,
        "ra_sw": -40, "ra_el": 20, "la_sw": 66, "la_el": 16, "ra_wr": 20, "la_wr": -50,
        "rf_f": 0.30, "rf_p": 0, "lf_y": -0.86, "lf_z": 1.00, "lf_p": -86,
    }),
    (4, {
        **FEET, "pf": 0.06, "pz": 1.44, "plean": 14, "clean": 30, "hnod": 8,
        "ra_sw": 54, "ra_el": 40, "la_sw": -46, "la_el": 24, "ra_wr": -40, "la_wr": 30,
        "rf_f": -0.62, "rf_p": -46, "lf_y": 0.66, "lf_z": 0.94, "lf_p": 4,
    }),
]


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


# Cette méthode permet de retirer les étages que la charge n'a pas atteints lorsqu'un smash part après `ticks` de charge.
def at_level(pose, ticks):
    missing = {prop + "_on": 0 for start, prop in LEVELS if ticks < start}
    return {**pose, **missing}


# Cette méthode permet de poser la pile sur les mains lorsqu'il la porte : le coin arrière du bas suit les poignets, la pile
# bascule de `r` degrés (positif : vers lui).
def carried(pose, r):
    world = RIG.solve(pose)
    hands = (world["RightHand"].translation + world["LeftHand"].translation) / 2
    c, s = math.cos(math.radians(r)), math.sin(math.radians(r))
    return {**pose, **pile(hands.y + 0.94 * c, hands.z - 0.04 + 0.94 * s, r)}


# Charge : une piste de 60 images, la durée maximale dans le jeu. Pieds plantés, il alterne entre « il porte » et « il
# plie » ; à chaque palier la pile grandit, il plie davantage et change de dessin un peu plus vite.
HUG = {
    **FEET,
    "pf": -0.28, "pz": 1.27, "plean": -4, "clean": -2, "hnod": -2,
    "ra_sw": 12, "ra_el": 74, "ra_wr": 8, "la_sw": 20, "la_el": 68, "la_wr": 8,
    "rf_f": -0.76, "lf_f": 0.32,
}


# Cette méthode permet de plier le corps sous la pile : bassin qui descend (`sink`, studs) et recule, dos qui s'arrondit
# (`hunch`, degrés), tête rentrée dans les épaules (`duck`, studs), pile qui penche (`tilt`, degrés, positif : vers lui).
def strain(sink, hunch, duck, tilt):
    return carried(but(HUG, pz=1.27 - sink, pf=-0.28 - 0.25 * sink, clean=-2 + hunch, hnod=-2 + 0.7 * hunch, h_in=duck), tilt)


# Dessins du corps, palier par palier : il porte, puis il plie. Dosage choisi par l'utilisateur le 2026-12-29
BODIES = (
    (strain(0.0, 0, 0.0, 0), strain(0.15, 2.5, 0.03, -0.5)),
    (strain(0.05, 0, 0.02, 1), strain(0.32, 10, 0.08, -2.5)),
    (strain(0.08, -2, 0.03, 2.5), strain(0.41, 18, 0.16, -4.5)),
    (strain(0.08, -5, 0.04, 4), strain(0.41, 27, 0.24, -7)),
)


# Cette méthode permet de lister les dessins du corps pendant la charge : (premier tick, palier, pose), un sur deux plié.
def charge_drawings():
    at, result = 0, []
    for index, (ticks, step) in enumerate(EFFORT):
        result.append((at, step, BODIES[step][index % 2]))
        at += ticks
    return result


# Cette méthode permet de monter la piste de charge : un étage de jetons apparaît à son tick, même au milieu d'une tenue.
def charge_track():
    drawn = charge_drawings()
    edges = sorted({at for at, _, _ in drawn} | {tick for tick, _ in LEVELS} | {CHARGE_MAX})
    return [(b - a, at_level([pose for at, _, pose in drawn if at <= a][-1], a)) for a, b in zip(edges, edges[1:])]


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
# La pile va aussi loin que les poings de la référence (issue #128) : tout le dessin plonge, puis recule d'un cran à la 4e image de frappe
SMASH = [(STARTUP, HOIST), (3, attacks.moved(SHOVE, 2.9)), (ACTIVE - 3 + 13, attacks.moved(SHOVE, 1.4)), (RECOVERY - 13, attacks.moved(BROKE, 0.7))]

TRACKS = {
    "Idle": IDLE, "Walk": WALK, "Run": RUN, "Skid": SKID, "JumpSquat": JUMP_SQUAT, "Jump": JUMP, "JumpBack": JUMP_BACK, "AirJump": AIR_JUMP, "AirJumpBack": AIR_JUMP_BACK, "Fall": FALL, "FastFall": FAST_FALL, "Land": LAND,
    "RunStart": RUN_START, "SkidRecover": SKID_RECOVER, "LandRecover": LAND_RECOVER,
    "SmashForwardCharge": charge_track(), "SmashForward": SMASH,
    **attacks.TRACKS, **states.TRACKS,
}
# Nombre de dessins différents par piste (au moins, au plus) : peu pour un coup, assez pour un déplacement
DRAWINGS = {
    "Idle": (3, 4), "Walk": (8, 8), "Run": (8, 8), "Skid": (1, 2), "JumpSquat": (1, 1), "Jump": (3, 4), "JumpBack": (6, 8), "AirJump": (6, 8), "AirJumpBack": (6, 8), "Fall": (4, 8), "FastFall": (1, 3), "Land": (1, 3),
    "RunStart": (1, 3), "SkidRecover": (1, 3), "LandRecover": (1, 3),
    "SmashForwardCharge": (8, 12), "SmashForward": (3, 4),
    **attacks.DRAWINGS, **states.DRAWINGS,
}
# Pistes dont le jeu fixe la durée : nom de la stat (ticks)
STATE_TICKS = {"JumpSquat": "jumpSquatTicks", "Land": "landingTicks", "RunStart": "dashTicks"}
# État -> état d'origine -> piste d'entrée
LEADS = {"Run": {name: "RunStart" for name in ("Idle", "Walk", "Land", "Skid")}, "Idle": {"Skid": "SkidRecover", "Land": "LandRecover"}, **states.LEADS}
# Pistes qui avancent : vitesse au sol (studs/s) pour laquelle elles sont dessinées, sans glisse. Le jeu va plus vite : la
# lecture garde quand même cette cadence, validée par l'utilisateur, et le pied glisse (docs/characters.md)
GROUND_SPEEDS = {"Walk": WALK_SPEED, "Run": RUN_SPEED}
# Durée d'une boucle de repos (images)
IDLE_LENGTH = (72, 96)
LOOPS = {name: name in ("Idle", "Walk", "Run", "Fall", *states.LOOPING) for name in TRACKS}


# Cette méthode permet d'obtenir les instants où une piste change de dessin lorsqu'on n'enregistre que ceux-là.
def keys(name):
    at, result = 0, []
    for ticks, pose in TRACKS[name]:
        result.append((at, pose))
        at += ticks
    return result, at


# Cette méthode permet de reconnaître un même dessin d'un tour de salto à l'autre : l'angle se compte à un tour près.
def drawing(pose):
    return {**pose, "spin": pose["spin"] % 360} if "spin" in pose else pose


# Cette méthode permet de lister les dessins différents d'une piste lorsqu'on contrôle son rythme.
def drawings(name):
    result = []
    for _, pose in TRACKS[name]:
        if drawing(pose) not in result:
            result.append(drawing(pose))
    return result


# Cette méthode permet d'obtenir les poses d'une piste, une par image, lorsqu'on la mesure ou la rend.
def clip(name):
    return [pose for ticks, pose in TRACKS[name] for _ in range(ticks)]
