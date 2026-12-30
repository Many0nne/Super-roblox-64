# Les coups du Chud (issue #72, lot 1) : chaque coup sort un accessoire gros et reconnaissable, en 3 ou 4 dessins tenus. La
# préparation, l'impact au premier tick actif, figé après la fenêtre active, puis le retour. Règles : docs/characters.md.
# Conventions des poses : rigid_rig.py et chud_rig.py. Les durées viennent du kit, lues dans les sources du jeu.
import json
import os
import re

from chud_rig import CHARGE_MAX, EFFORT, FALLING, FEET, STANCE, but, engine_setting, grip, hands, show, spun


# Cette méthode permet de lire le kit du premier personnage, dont le Chud se sert pour l'instant : durées et zones de frappe de
# chaque coup, sans copie à tenir à jour. Zone : forme, avance, hauteur, côtés, et ticks où elle touche (à partir de 1).
# Les coups au sol et aériens ont leurs zones dans GroundMoves.json, en unités de la référence (Shared.Characters.ReferenceMoves).
def game_moves():
    characters = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "src", "shared", "Characters")
    source = os.path.join(characters, "Novice", "Moves.luau")
    with open(os.path.join(characters, "GroundMoves.json"), encoding="utf-8") as file:
        reference = json.load(file)
    unit = engine_setting("ReferenceScale", "BODY_STUDS") / engine_setting("ReferenceScale", "BODY_UNITS")
    with open(source, encoding="utf-8") as file:
        blocks = re.split(r"^\t(\w+) = \{$", file.read(), flags=re.M)
    moves = {}
    for name, block in zip(blocks[1::2], blocks[2::2]):
        # Cette méthode permet de lire un nombre du bloc, à la racine du coup.
        def number(key):
            return int(re.search(rf"^\t\t{key} = (\d+),", block, re.M).group(1))

        startup, active = number("startup"), number("active")
        zones = []
        listed = re.search(r"^\t\thitboxes = \{(.*?)^\t\t\},", block, re.M | re.S)
        for shape, rest in re.findall(r'shape = "(\w+)",(.*?)(?=shape = |\Z)', listed.group(1) if listed else "", re.S):
            values = {key: float(value) for key, value in re.findall(r"\b(x|y|radius|halfWidth|halfHeight|from|to) = (-?[\d.]+)", rest)}
            zones.append({"shape": shape, "from": startup + 1, "to": startup + active, **values})
        followed = re.search(rf'ReferenceMoves\.(?:hitboxes|fading)\(\s*"{name}"', block) is not None
        if followed:
            zones = [{"shape": "circle", "from": zone["from"], "to": zone["to"], **{key: zone[key] * unit for key in ("x", "y", "radius")}, "body": zone.get("body", False)} for zone in reference[name]["zones"]]
        # Un coup qui frappe sans zone lue : ses contrôles passeraient à vide
        assert zones or not re.search(r"^\t\thit = ", block, re.M) or name.startswith("Throw"), f"{name} : aucune zone lue dans le kit"
        moves[name] = {"startup": startup, "active": active, "recovery": number("recovery"), "air": "\t\tair = true" in block, "zones": zones, "reference": followed}
    return moves


MOVES = game_moves()


BOTH, RIGHT = ("Right", "Left"), ("Right",)


# Cette méthode permet de monter un coup : la préparation, l'impact figé `hold` images après la fenêtre active, puis les
# retours (durée, dessin), qui remplissent exactement la récupération.
def strike(name, windup, impact, hold, *returns):
    move = MOVES[name]
    assert hold + sum(ticks for ticks, _ in returns) == move["recovery"], (name, move["recovery"])
    return [(move["startup"], windup), (move["active"] + hold, impact), *returns]


# Cette méthode permet de déplacer un dessin entier lorsque le coup porte plus loin que lui : il plonge de `forward` studs, monte de
# `up`, et bascule de `turn` degrés vers l'avant autour de ses pieds. Le dessin reste le même.
def moved(pose, forward, up=0.0, turn=0):
    return {**pose, "go_f": forward, "go_h": up, "go_r": -turn}


# Les coups au sol et aériens portent aussi loin que ceux de la référence (issue #128) : bien au-delà des accessoires. Le dessin de l'impact plonge
# donc vers sa zone, et recule d'un cran quand elle recule.
# --- Au sol ---------------------------------------------------------------------------------------------------------------

# Souris : petit coup sec, bras tendu ; la tête recule pour laisser passer
JAB_WIND = grip(hands({
    **FEET, "pf": -0.16, "pz": 1.24, "plean": -4, "clean": -8, "hnod": 2, "rf_f": -0.56, "lf_f": 0.40, "la_sw": 40, "la_el": 50,
}, ra=(-1.24, 2.70), back=("ra",)), Mouse=(142, (0.10, 0.0), RIGHT), MouseCord=(-24, (0, 0), RIGHT))
JAB_HIT = grip(hands({
    **FEET, "pf": 0.30, "pz": 0.94, "plean": 18, "clean": 26, "hnod": -14, "rf_f": -0.80, "rf_p": -34, "lf_f": 0.92, "la_sw": -58, "la_el": 30,
}, ra=(1.72, 1.86)), Mouse=(4, (0.10, 0.0), RIGHT), MouseCord=(6, (0, 0), RIGHT))
JAB_BACK = grip(hands(but(STANCE, pz=1.34, clean=20, hnod=14, rf_f=-0.44, lf_f=0.46), ra=(1.04, 1.94)), Mouse=(-46, (0.10, 0.0), RIGHT), MouseCord=(-38, (0, 0), RIGHT))
JAB = strike("GroundNeutral", JAB_WIND, moved(JAB_HIT, 2.1, 0.05), 8, (6, moved(JAB_BACK, 0.7)))

# Clavier : armé derrière l'épaule comme une batte, frappé à deux mains, puis trop lourd pour lui
BAT_WIND = grip(hands({
    **FEET, "pf": -0.34, "pz": 1.18, "plean": -16, "clean": -22, "hnod": -14, "rf_f": -0.80, "lf_y": 0.52, "lf_z": 0.66, "lf_p": 26,
}, ra=(-1.34, 2.92), la=(-1.20, 3.02), back=("ra", "la")), Keyboard=(128, (0.22, 0.0), BOTH))
BAT_HIT = hands({
    **FEET, "pf": 0.46, "pz": 0.98, "plean": 26, "clean": 34, "hnod": -30, "rf_f": -0.80, "rf_p": -38, "lf_f": 1.30,
}, ra=(1.84, 2.10), la=(1.66, 2.12))
BAT_HIT = grip(BAT_HIT, Keyboard=(2, (0.22, -0.20), BOTH), Keys=(2, (0.22, -0.20), BOTH))
BAT_REST = grip(hands({
    **FEET, "pf": 0.10, "pz": 0.98, "plean": 26, "clean": 50, "hnod": 34, "rf_f": -0.56, "rf_p": -16, "lf_f": 0.76,
}, ra=(1.52, 1.20), la=(1.38, 1.22)), Keyboard=(-6, (0.22, 0.0), BOTH))
BAT = [(7, BAT_WIND), (6, moved(BAT_HIT, 2.9)), (4 + 8, moved(BAT_HIT, 1.9)), (17, moved(BAT_REST, 0.8))]

# Écran plat : ramassé, hissé d'un coup, tête renversée pour le regarder monter ; puis il l'emporte vers l'avant
LIFT_WIND = grip(hands({
    **FEET, "pf": -0.52, "pz": 0.70, "plean": 30, "clean": 46, "hnod": 10, "h_in": 0.10, "rf_f": -0.66, "lf_f": 0.0,
}, ra=(1.06, 0.74), la=(0.92, 0.72)), Screen=(-20, (-0.60, 0.06), BOTH))
LIFT_HIT = grip(hands({
    **FEET, "pf": 0.0, "pz": 1.55, "plean": -4, "clean": -12, "hnod": -58, "rf_f": -0.24, "rf_p": -34, "lf_f": 0.26, "lf_p": -26,
}, ra=(0.40, 4.10), la=(0.28, 4.10)), Screen=(0, (0, 0.10), BOTH))
LIFT_DROP = grip(hands({
    **FEET, "pf": -0.10, "pz": 1.22, "plean": 12, "clean": 24, "hnod": -6, "rf_f": -0.44, "lf_f": 0.42,
}, ra=(1.62, 2.52), la=(1.48, 2.46)), Screen=(-52, (0, 0.10), BOTH))
# Devant lui deux images, puis au-dessus de la tête
LIFT = [(4, LIFT_WIND), (2, moved(LIFT_HIT, 0.1, 0.35, 25)), (10 + 8, moved(LIFT_HIT, -0.3)), (17, LIFT_DROP)]

# Fil de souris : fouetté au ras du sol, accroupi
LASH_WIND = grip(hands({
    **FEET, "pf": -0.30, "pz": 0.88, "plean": 2, "clean": 6, "hnod": 2, "rf_f": -0.66, "lf_f": 0.50, "la_sw": 62, "la_el": 24,
}, ra=(-1.34, 2.44), back=("ra",)), WhipBack=(-14, (0, 0), RIGHT))
LASH_HIT = grip(hands({
    **FEET, "pf": -0.16, "pz": 0.80, "plean": 24, "clean": 44, "hnod": 8, "rf_f": -0.62, "rf_p": -26, "lf_f": 0.62, "la_sw": -70, "la_el": 20,
}, ra=(1.24, 0.92)), Whip=(0, (0, 0), RIGHT))
LASH_END = grip(hands({
    **FEET, "pf": -0.20, "pz": 1.12, "plean": 14, "clean": 46, "hnod": 36, "rf_f": -0.46, "lf_f": 0.42, "la_sw": 0, "la_el": 14,
}, ra=(0.98, 0.92)), WhipSlack=(0, (0, 0), RIGHT))
LASH = [(4, LASH_WIND), (3, moved(LASH_HIT, 2.5)), (4 + 10, moved(LASH_HIT, 0.4)), (18, LASH_END)]

# Chaise à roulettes : il la lance, s'y jette à plat ventre, la tête en bélier, puis elle le verse par terre et il glisse sur le visage
# jusqu'à la fin de la frappe, plus faible
RAM_WIND = show(hands({
    **FEET, "pf": -0.56, "pz": 1.20, "plean": 34, "clean": 40, "hnod": 2, "lf_f": -1.26, "lf_p": -46, "rf_y": 0.14, "rf_z": 0.90, "rf_p": -20,
}, ra=(1.22, 2.30), la=(1.24, 2.06)), Chair=(2.62, 1.76, 0))
RAM_HIT = show({
    **FEET, "pf": -0.40, "pz": 2.46, "plean": 64, "clean": 60, "hnod": 66, "ra_sw": -112, "ra_el": 0, "la_sw": -98, "la_el": 0,
    "rf_y": -1.54, "rf_z": 2.20, "rf_p": -124, "lf_y": -1.44, "lf_z": 1.90, "lf_p": -116,
}, Chair=(-0.06, 2.06, 20), Speed=(-2.30, 2.40, 0))
RAM_FALL = show({
    **FEET, "pf": 0.44, "pz": 1.76, "plean": 104, "clean": 116, "hnod": 88, "ra_sw": -92, "ra_el": 0, "la_sw": -76, "la_el": 0,
    "rf_y": -0.62, "rf_z": 2.22, "rf_p": -130, "lf_y": -0.72, "lf_z": 1.86, "lf_p": -116,
}, Chair=(-1.50, 1.76, 0))
RAM_RISE = {
    **FEET, "pf": -0.24, "pz": 0.88, "plean": 32, "clean": 60, "hnod": 60, "ra_sw": 20, "ra_el": 0, "la_sw": 30, "la_el": 0, "rf_f": -0.50, "rf_p": -20, "lf_f": 0.34,
}
RAM = [(7, RAM_WIND), (4, moved(RAM_HIT, -0.8)), (17 + 8, moved(RAM_FALL, -2.4)), (4, RAM_RISE)]

# Clavier rasant après la remontée, à genoux
SCYTHE_WIND = grip(hands({
    **FEET, "pf": -0.34, "pz": 0.72, "plean": 14, "clean": 26, "hnod": 4, "rf_f": -0.62, "rf_p": -30, "lf_f": 0.36,
}, ra=(-0.98, 1.60), la=(-0.86, 1.72), back=("ra", "la")), Keyboard=(158, (0.22, 0.0), BOTH))
SCYTHE_HIT = grip(hands({
    **FEET, "pf": -0.40, "pz": 0.84, "plean": 40, "clean": 80, "hnod": 22, "rf_y": -0.99, "rf_z": 0.25, "rf_p": -172, "lf_f": 0.20,
}, ra=(0.98, 0.96), la=(0.82, 0.90)), Keyboard=(0, (0.18, 0.0), BOTH))
SCYTHE_END = grip(hands({
    **FEET, "pf": -0.20, "pz": 1.06, "plean": 20, "clean": 40, "hnod": 30, "rf_f": -0.46, "lf_f": 0.38,
}, ra=(1.12, 1.56), la=(0.98, 1.52)), Keyboard=(-10, (0.22, 0.0), BOTH))
# Puis il le relève devant lui, plus haut que sa tête : le dessin du coup de batte, renversé en arrière
SCYTHE = [(4, SCYTHE_WIND), (2, SCYTHE_HIT), (4 + 10, moved(BAT_HIT, -0.2, 0.7, -30)), (18, SCYTHE_END)]
# Attaque de relevé, sans dessin à elle : à genoux, clavier armé, puis le coup de batte derrière lui et devant lui. Aux images données par
# MIRRORED (de, à, à partir de 1), la piste se lit en miroir (Shared.Drawn.Choice)
RISE = [(19, SCYTHE_WIND), (5, moved(BAT_HIT, 1.0, 0.15, -9)), (2 + 8, moved(BAT_HIT, 0.4, 0.15, -9)), (15, SCYTHE_END)]
MIRRORED = {"GetUpAttack": ((1, 24),)}


# --- Smashes haut et bas --------------------------------------------------------------------------------------------------

# Pièces selon la charge : visible de `from` à `until` (exclu) ticks. Pendant la charge la courbe grandit à chaque palier ; à
# l'impact elle a deux tailles, la grande à partir du troisième
STEPS = (0, 15, 30, 45, CHARGE_MAX + 1)
CHARGED = {}
for tag in ("Rise", "Drop"):
    CHARGED.update({tag + letter: span for letter, span in zip("ABCD", zip(STEPS, STEPS[1:]))})
for tag in ("Surge", "Crash", "CrashBack"):
    CHARGED.update({tag: (0, STEPS[2]), tag + "Full": (STEPS[2], STEPS[4])})


# Cette méthode permet de ne garder que les pièces du palier atteint lorsqu'un smash part après `ticks` de charge.
def at_charge(pose, ticks):
    return {**pose, **{prop + "_on": 0 for prop, (start, until) in CHARGED.items() if prop + "_on" in pose and not start <= ticks < until}}


# Cette méthode permet de tenir la même prise sur toutes les tailles d'une courbe : la charge décide laquelle se voit.
def curves(pose, tags, held):
    return grip(pose, **{prop: held for prop in CHARGED if any(prop in (tag, tag + "Full") or prop[:-1] == tag for tag in tags)})


# Dosage de l'effort, palier par palier : (bassin, dos, tête rentrée, bascule) quand il porte, puis quand il plie. Les valeurs
# du smash avant, choisies par l'utilisateur le 2026-12-29
DOSAGE = (
    ((0.0, 0, 0.0, 0), (0.15, 2.5, 0.03, -0.5)),
    ((0.05, 0, 0.02, 1), (0.32, 10, 0.08, -2.5)),
    ((0.08, -2, 0.03, 2.5), (0.41, 18, 0.16, -4.5)),
    ((0.08, -5, 0.04, 4), (0.41, 27, 0.24, -7)),
)


# Cette méthode permet de monter une charge de 60 images : pieds plantés, il alterne « il porte » et « il plie », et la
# courbe `tag` change de taille à chaque palier. `turn` : inclinaison de la courbe dans ses mains.
def charge(base, tag, turn, lean=1):
    at, bodies = 0, []
    for index, (ticks, step) in enumerate(EFFORT):
        sink, hunch, duck, tilt = DOSAGE[step][index % 2]
        pose = but(base, pz=base["pz"] - sink, pf=base["pf"] - 0.25 * sink, clean=base["clean"] + hunch, hnod=base["hnod"] + 0.7 * hunch, h_in=duck)
        bodies.append((at, curves(pose, (tag,), (turn + lean * tilt, (0, 0), BOTH))))
        at += ticks
    # La courbe grandit à son tick, même au milieu d'une tenue du corps
    edges = sorted({start for start, _ in bodies} | {*STEPS[:-1], CHARGE_MAX})
    return [(b - a, at_charge([pose for start, pose in bodies if start <= a][-1], a)) for a, b in zip(edges, edges[1:])]


# « We're so back » : la courbe verte grandit dans ses bras, puis jaillit vers le ciel et tout le corps s'étire derrière elle
SOAR_HOLD = hands({
    **FEET, "pf": -0.30, "pz": 1.20, "plean": 6, "clean": 10, "hnod": -8, "rf_f": -0.62, "lf_f": 0.36,
}, ra=(1.24, 1.66), la=(1.10, 1.56))
SOAR_CHARGE = charge(SOAR_HOLD, "Rise", 0)
SOAR_WIND = curves(hands({
    **FEET, "pf": -0.44, "pz": 0.64, "plean": 40, "clean": 66, "hnod": 34, "h_in": 0.20, "rf_f": -0.62, "rf_p": -14, "lf_f": 0.30,
}, ra=(1.06, 0.62), la=(0.92, 0.56)), ("Rise",), (-30, (0, 0), BOTH))
SOAR_HIT = curves(hands({
    **FEET, "pf": -0.46, "pz": 1.12, "plean": 2, "clean": 2, "hnod": -22, "rf_f": -0.90, "rf_p": -14, "lf_f": 0.32,
}, ra=(0.54, 3.62), la=(0.38, 3.66)), ("Surge",), (2, (0.0, 0.04), BOTH))
# Elle est partie : il la suit des yeux, puis tout retombe
SOAR_GONE = {
    **FEET, "pf": -0.16, "pz": 1.10, "plean": -6, "clean": -10, "hnod": -52, "ra_sw": -34, "ra_el": 6, "la_sw": -14, "la_el": 6, "rf_f": -0.40, "lf_f": 0.36,
}
SOAR_SAG = but(STANCE, pz=1.24, pf=-0.12, plean=8, clean=36, hnod=38, ra_sw=4, ra_el=12, ra_wr=0, la_sw=16, la_el=12, la_wr=0)
# Comme le coup de tête de la référence (issue #128), la courbe part au-dessus de lui, puis se penche devant et y reste ; il retombe longtemps
SOAR = [
    (6, SOAR_WIND), (1, moved(SOAR_HIT, -0.5, 0.1, -12)), (4, moved(SOAR_HIT, 0.2, 0.34, 14)), (4 + 10, moved(SOAR_HIT, 0.4, 0.38, 26)),
    (16, SOAR_GONE), (18, SOAR_SAG),
]

# « It's over » : la courbe rouge pèse sur son dos, il la hisse et l'écrase devant, puis derrière, et reste assis par terre
SLAM_HOLD = hands({
    **FEET, "pf": -0.10, "pz": 1.18, "plean": 16, "clean": 38, "hnod": 18, "rf_f": -0.50, "lf_f": 0.44,
}, ra=(-0.52, 2.86), la=(-0.40, 2.98))
SLAM_CHARGE = charge(SLAM_HOLD, "Drop", -56, -1)
SLAM_WIND = curves(hands({
    **FEET, "pf": -0.12, "pz": 1.36, "plean": -10, "clean": -20, "hnod": 14, "rf_f": -0.44, "rf_p": -20, "lf_f": 0.30, "lf_p": -10,
}, ra=(-1.12, 3.44), la=(-0.98, 3.54)), ("Drop",), (-124, (0, 0), BOTH))
SLAM_FRONT = curves(hands({
    **FEET, "pf": -0.24, "pz": 1.08, "plean": 24, "clean": 36, "hnod": -12, "rf_f": -0.76, "rf_p": -24, "lf_f": 0.48,
}, ra=(1.30, 1.58), la=(1.14, 1.62)), ("Crash",), (0, (0, 0.04), BOTH))
SLAM_BACK = curves(hands({
    **FEET, "pf": 0.10, "pz": 0.86, "plean": -30, "clean": -38, "hnod": -18, "rf_f": 0.10, "lf_f": 0.90, "lf_p": 24,
}, ra=(-1.26, 1.58), la=(-1.12, 1.70), back=("ra", "la")), ("CrashBack",), (0, (0, 0.04), BOTH))
SLAM_SIT = {
    **FEET, "pf": -0.50, "pz": 0.32, "plean": -10, "clean": 22, "hnod": 50, "ra_sw": 40, "ra_el": 24, "la_sw": 56, "la_el": 20,
    "rf_f": 0.50, "lf_f": 0.76, "lf_p": 14,
}
# Un seul balayage, loin devant puis loin derrière (issue #128) : la courbe plonge, revient près de lui, et repart de l'autre côté
SLAM = [
    (7, SLAM_WIND), (4, moved(SLAM_FRONT, 2.9, 0.55, -21)), (7, moved(SLAM_FRONT, 0.6, 0.4, -12)), (5, moved(SLAM_BACK, -0.2)),
    (6 + 8, moved(SLAM_BACK, -1.6, 0.1, 8)), (7, SLAM_SIT),
]


# --- En l'air : chaque coup finit sur le premier dessin de la chute ---------------------------------------------------------

# Chaise : assis en tailleur, il fait un tour complet avec elle pendant toute la fenêtre active, puis elle lui échappe
SEATED = show(hands({
    **FEET, "pf": -0.24, "pz": 1.96, "plean": -4, "clean": 4, "hnod": -2,
    "rf_y": 0.46, "rf_z": 2.04, "rf_p": 0, "lf_y": 0.20, "lf_z": 2.06, "lf_p": 0,
}, ra=(0.40, 2.26), la=(0.26, 2.26)), Chair=(0.0, 1.70, 0))
# Centre de la silhouette assise, où il reste pendant le tour, et degrés d'un dessin au suivant
WHIRL_CENTER, WHIRL_AT, WHIRL_STEP = (0.0, 2.62), (0.0, 2.10), 60


# Cette méthode permet d'obtenir la chaise et lui, tournés de `angle` degrés vers l'avant.
def whirl(angle):
    return spun(SEATED, WHIRL_CENTER, -angle, WHIRL_AT)


UNSEATED = show(but(FALLING[1], pz=2.10, hnod=30, lf_y=0.70, lf_z=1.66, rf_y=0.10, rf_z=1.40, ra_sw=-120, la_sw=110, la_el=10), Chair=(-0.50, 0.30, -28))
# Deux tours : vite tant que le coup est fort (deux images par dessin), puis la chaise ralentit avec lui
WHIRL_TICKS = (2, 2, 2, 2, 3, 3, 3, 3, 3, 3, 4, 4)
WHIRL = [(2, whirl(0)), *((ticks, moved(whirl(WHIRL_STEP * (k + 1)), 0.5, -0.35)) for k, ticks in enumerate(WHIRL_TICKS)), (6, UNSEATED), (7, FALLING[0])]

# Coup de tête : la tête armée loin derrière, puis énorme, projetée vers l'avant et vers le bas
BUTT_WIND = {
    **FEET, "pf": 0.20, "pz": 1.70, "plean": -22, "clean": -44, "hnod": -74, "ra_sw": 70, "ra_el": 24, "la_sw": 88, "la_el": 20,
    "lf_y": 0.90, "lf_z": 1.30, "lf_p": 10, "rf_y": 0.56, "rf_z": 0.96, "rf_p": -20,
}
BUTT_HIT = {
    **FEET, "pf": -0.86, "pz": 2.30, "plean": 58, "clean": 88, "hnod": 112, "ra_sw": -120, "ra_el": 10, "la_sw": -98, "la_el": 10,
    "rf_y": -1.66, "rf_z": 2.74, "rf_p": -96, "lf_y": -1.46, "lf_z": 2.10, "lf_p": -80, "HeadBig_on": 1,
}
BUTT_BACK = {
    **FEET, "pf": -0.30, "pz": 1.86, "plean": 30, "clean": 52, "hnod": 72, "ra_sw": -90, "ra_el": 10, "la_sw": -60, "la_el": 10,
    "rf_y": -0.90, "rf_z": 1.60, "rf_p": -90, "lf_y": 0.10, "lf_z": 1.00, "lf_p": -40,
}
# Il plonge loin devant tant que le coup est fort, puis recule d'un cran
BUTT = [(10, BUTT_WIND), (4, moved(BUTT_HIT, 1.6, 1.1)), (12 + 8, moved(BUTT_HIT, 0.9, 0.7)), (3, moved(BUTT_BACK, 0.4, 0.3)), (2, FALLING[0])]

# Écran cathodique : hissé au-dessus de lui, puis envoyé dans son dos, regard devant ; il finit par le lâcher
TUBE_WIND = grip(hands({
    **FEET, "pf": 0.0, "pz": 1.62, "plean": 8, "clean": 12, "hnod": 24, "h_in": 0.12,
    "lf_y": 0.40, "lf_z": 0.98, "lf_p": -20, "rf_y": -0.20, "rf_z": 0.86, "rf_p": -60,
}, ra=(0.02, 4.14), la=(-0.16, 4.14)), Tube=(-86, (-0.10, 0.04), BOTH))
TUBE_HIT = grip(hands({
    **FEET, "pf": 0.10, "pz": 1.70, "plean": 16, "clean": 24, "hnod": -4,
    "lf_y": 0.80, "lf_z": 1.20, "lf_p": 10, "rf_y": 0.44, "rf_z": 0.86, "rf_p": -20,
}, ra=(-1.02, 1.52), la=(-1.02, 1.26), back=("ra", "la")), Tube=(4, (-0.08, 0.04), BOTH))
TUBE_GONE = {
    **FEET, "pf": 0.0, "pz": 1.66, "plean": 0, "clean": 0, "hnod": 14, "ra_sw": -96, "ra_el": 0, "la_sw": -76, "la_el": 0,
    "lf_y": 0.62, "lf_z": 1.02, "lf_p": 0, "rf_y": -0.10, "rf_z": 0.80, "rf_p": -50,
}
TUBE = [(9, TUBE_WIND), (2, moved(TUBE_HIT, 0.3, 1.5)), (8 + 9, moved(TUBE_HIT, -1.3, 1.6)), (6, moved(TUBE_GONE, -0.5, 0.6)), (5, FALLING[0])]

# Gâteau : porté devant lui, puis brandi au-dessus, tête basse
PARTY_WIND = grip(hands({
    **FEET, "pf": -0.20, "pz": 1.56, "plean": 14, "clean": 24, "hnod": -14,
    "lf_y": 0.50, "lf_z": 1.06, "lf_p": -10, "rf_y": 0.10, "rf_z": 0.88, "rf_p": -40,
}, ra=(1.26, 1.40), la=(1.12, 1.34)), Cake=(-10, (-1.20, 0.0), BOTH))
PARTY_HIT = grip(hands({
    **FEET, "pf": -0.06, "pz": 1.66, "plean": 4, "clean": 8, "hnod": 52, "h_in": 0.16,
    "lf_y": 0.34, "lf_z": 0.86, "lf_p": -30, "rf_y": -0.40, "rf_z": 0.96, "rf_p": -74,
}, ra=(0.10, 4.16), la=(-0.16, 4.16)), Cake=(0, (-0.30, 0.0), BOTH))
# Le gâteau part de devant lui (deux images), passe en biais (trois), puis finit au-dessus de sa tête
PARTY = [(1, PARTY_WIND), (2, moved(PARTY_WIND, 2.6, 0.5)), (3, moved(PARTY_HIT, 0.6, 0.6, 38)), (5 + 12, moved(PARTY_HIT, 0.1, 0.5)), (16, FALLING[0])]

# Charbon : serré contre lui, puis sous lui, et il tombe avec ; il finit par le lâcher
COAL_WIND = show(hands({
    **FEET, "pf": -0.40, "pz": 1.86, "plean": 10, "clean": 6, "hnod": -20,
    "rf_y": 0.10, "rf_z": 1.10, "rf_p": -30, "lf_y": 0.50, "lf_z": 1.34, "lf_p": -10,
}, ra=(1.40, 2.10), la=(1.20, 2.60)), Coal=(1.62, 1.60, 24))
COAL_HIT = show(hands({
    **FEET, "pf": -0.36, "pz": 1.30, "plean": 20, "clean": 36, "hnod": 26,
    "rf_y": 0.10, "rf_z": 0.32, "rf_p": -50, "lf_y": 0.54, "lf_z": 0.60, "lf_p": -40,
}, ra=(1.12, 0.60), la=(0.98, 0.84)), Coal=(0.30, -0.36, 0))
COAL_GONE = show(but(FALLING[1], pz=1.90, hnod=36, clean=8, ra_sw=-70, la_sw=96, lf_y=0.56, lf_z=1.24, rf_y=-0.30, rf_z=1.36), Coal=(0.36, -1.40, -20))
# Huit coups : le bloc s'abat devant lui et sous ses pieds, tenu deux images, et remonte d'un cran sur la troisième
COAL_DOWN, COAL_UP = moved(COAL_HIT, 3.1, -0.6), moved(COAL_HIT, 2.8, 0.5)
COAL = [(9, COAL_WIND), *((2, COAL_DOWN), (1, COAL_UP)) * 7, (2 + 2, COAL_DOWN), (2, moved(COAL_GONE, 1.8, -0.2)), (2, FALLING[0])]


TRACKS = {
    "GroundNeutral": JAB, "TiltForward": BAT, "TiltUp": LIFT, "TiltDown": LASH, "DashAttack": RAM,
    "SmashUpCharge": SOAR_CHARGE, "SmashUp": SOAR, "SmashDownCharge": SLAM_CHARGE, "SmashDown": SLAM,
    "AirNeutral": WHIRL, "AirForward": BUTT, "AirBack": TUBE, "AirUp": PARTY, "AirDown": COAL, "LedgeAttack": SCYTHE,
    "GetUpAttack": RISE,
}
CHARGES = {"SmashUp": "SmashUpCharge", "SmashDown": "SmashDownCharge"}
STRIKES = tuple(name for name in TRACKS if name in MOVES)
DRAWINGS = {name: (3, 4) for name in STRIKES} | {"SmashUp": (3, 6), "SmashDown": (3, 6), "AirNeutral": (7, 9)} | dict.fromkeys(("AirForward", "AirBack", "AirUp", "AirDown"), (4, 5)) | {name: (8, 12) for name in CHARGES.values()}
