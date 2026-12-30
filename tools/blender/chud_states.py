# Le reste des pistes du Chud (issue #72, lot 2) : spéciaux, prises, défense, coups reçus, rebord. Mêmes règles que les coups :
# des dessins tenus, un accessoire reconnaissable, aucun geste sans fonction (docs/characters.md). Une piste porte le nom de
# l'état du moteur (`Fighter.States`) ou de l'emplacement du kit ; `LEADS` donne celles qui se jouent à l'entrée d'un état.
import math

import chud_attacks as attacks
from chud_attacks import MOVES, RIGHT, moved, strike
from chud_front import EMBER, LIPS
from chud_props import BENT_TIP, FUSE, TAUT, TIP
from chud_rig import FALLING, FEET, STANCE, but, fist, grip, hands, show, spun


# Cette méthode permet de tenir une canne et d'accrocher un fil à son bout : `rod` et `line` sont les pièces, `turn` la bascule.
def fishing(pose, rod, line, turn, swing=0, which=RIGHT):
    y, z = fist(pose, which)
    tip = TIP if rod == "Rod" else BENT_TIP
    c, s = math.cos(math.radians(turn)), math.sin(math.radians(turn))
    end = (y + tip[0] * c - tip[1] * s, z + tip[0] * s + tip[1] * c)
    placed = {rod: (y, z, turn)}
    if line:
        placed[line] = (*end, swing)
    return show(pose, **placed)


# --- Spéciaux ---------------------------------------------------------------------------------------------------------------

# Cette méthode permet de poser un dessin de face : corps entier, tête (avance et hauteur du menton, bascule) et ce qui
# l'accompagne. Le profil est entièrement remplacé ; sa pose ne sert plus qu'à tenir le squelette.
def facing(body, face, chin, tilt=0, base=(0.0, 0.0, 0), **others):
    return show(STANCE, **{body: base, face: (*chin, tilt)}, **others)


# Cette méthode permet de placer un point du dessin d'une tête (braise, lèvres) quand le menton est en `chin`, basculée de `tilt`.
def on_face(point, chin, tilt=0):
    c, s = math.cos(math.radians(tilt)), math.sin(math.radians(tilt))
    return chin[0] + point[0] * c - point[1] * s, chin[1] + point[0] * s + point[1] * c


# Truth Nuke, d'après l'image choisie par l'utilisateur le 2026-12-29 : il se tourne face à la caméra, dents serrées sur le
# cigare, allume la mèche à sa braise, balance la bombe, puis souffle sa fumée
HOLD_CHIN, THROW_CHIN, PROUD_CHIN = (-0.10, 2.46), (-0.44, 2.44), (0.0, 2.48)
FLAME_AT = on_face(EMBER, HOLD_CHIN, -3)
# La bombe est tenue couchée, pointe vers l'avant : le bout de sa mèche touche la braise
BOMB_AT = (FLAME_AT[0] - FUSE[0], FLAME_AT[1] - FUSE[1])
NUKE = [
    (7, facing("NukeHold", "FaceTeeth", HOLD_CHIN, 4, BombHeld=(BOMB_AT[0], BOMB_AT[1] - 0.22, -6), Smoke=(*on_face(EMBER, HOLD_CHIN, 4), 0))),
    (7, facing("NukeHold", "FaceTeeth", HOLD_CHIN, -3, BombHeld=(*BOMB_AT, 0), Spark=(*FLAME_AT, 10))),
    (2 + 10, facing("NukeThrow", "FaceTeeth", THROW_CHIN, 5, Smoke=(*on_face(EMBER, THROW_CHIN, 5), 0))),
    (10, facing("NukeProud", "FacePuff", PROUD_CHIN, 3, Puff=(*on_face(LIPS, PROUD_CHIN, 3), 0))),
]


# Chuddha, face à la caméra (demande de l'utilisateur, 2026-12-29) : en tailleur, robe orange, yeux clos, halo derrière la tête.
# `rise` : hauteur, `nod` : bascule de la tête (degrés), `sway` : bascule du corps.
def lotus(rise, nod=0, sway=0, glow=True):
    turn = math.radians(sway)
    chin = (-2.02 * math.sin(turn), rise + 2.02 * math.cos(turn))
    halo = {"Halo": (chin[0], chin[1] + 1.56, 0)} if glow else {}
    return facing("Lotus", "FaceCalm", chin, nod, (0.0, rise, sway), **halo)


# Il est déjà en tailleur et en robe au premier dessin ; la lumière s'allume et l'emporte ; ensuite il plane, très lentement
ASCEND = strike("SpecialUp", lotus(0.0, glow=False), lotus(0.44), 8, (18, lotus(0.70, 2, 1)))
FLOAT = [(16, lotus(0.70, 2, 1)), (14, lotus(0.92, 1, 0)), (16, lotus(1.06, -1, -1)), (14, lotus(0.92, -2, -1)), (16, lotus(0.70, -1, 0)), (14, lotus(0.52, 1, 1))]

# « Nothing ever happens » : bras croisés, planté, menton haut. Durées provisoires, le moteur ne connaît pas encore ce contre
FOLDED_BODY = {**FEET, "pf": -0.08, "pz": 1.26, "plean": -4, "clean": -6, "hnod": -10, "rf_f": -0.62, "lf_f": 0.48}
FOLDED = show(but(FOLDED_BODY, ra_sw=26, ra_el=0, la_sw=8, la_el=0), Folded=(0.12, 1.98, 0))
COUNTER_STANCE = [
    (5, but(FOLDED_BODY, pz=1.18, clean=8, hnod=12, ra_sw=-34, ra_el=96, la_sw=62, la_el=66)),
    (24, FOLDED),
    (14, but(STANCE, pz=1.32, clean=22, hnod=20, ra_sw=0, ra_el=40, la_sw=22, la_el=36)),
]
# Il encaisse sans décroiser les bras plus que nécessaire : une pichenette énorme
COUNTER_HIT = [
    (4, grip(hands(FOLDED_BODY, ra=(0.86, 2.62), la=(0.40, 1.86)), FlickReady=(4, (0.30, 0.0), RIGHT))),
    (4 + 10, grip(hands(but(FOLDED_BODY, clean=2, plean=2, hnod=-14, pf=0.0), ra=(1.32, 2.84), la=(0.46, 1.90)), Flick=(0, (0.30, 0.0), RIGHT))),
    (8, FOLDED),
]

# --- Canne à pêche ------------------------------------------------------------------------------------------------------------

ANGLER = {**FEET, "pf": -0.16, "pz": 1.24, "plean": 0, "clean": 8, "hnod": 4, "rf_f": -0.62, "lf_f": 0.50}
# Pied avant à portée de la garde : seul le pied arrière fait un pas (issue #144)
CASTER = but(ANGLER, lf_f=0.42)
CAST_WIND = fishing(hands(but(CASTER, plean=-10, clean=-14, hnod=2), ra=(-0.52, 3.00), la=(-0.36, 2.84)), "Rod", "LineHang", 142, 0)
CAST_HIT = fishing(hands(but(CASTER, pf=0.06, plean=14, clean=24, hnod=-6, rf_p=-20), ra=(0.90, 2.16), la=(0.74, 2.02)), "Rod", "LineCast", 60)
CAST_MISS = fishing(hands(but(CASTER, clean=26, hnod=26), ra=(0.92, 1.66), la=(0.78, 1.58)), "Rod", "LineHang", 16)
CAST = strike("Grab", CAST_WIND, CAST_HIT, 3, (6, CAST_MISS))


# Où l'hameçon tient la proie, dans le repère du teneur : le moteur la place à 2 studs devant lui
PREY = (1.74, 2.92)


# Cette méthode permet de tendre le fil jusqu'à la proie : la canne bascule jusqu'à ce que son bout en soit à la longueur du fil.
def taut(pose):
    y, z = fist(pose, RIGHT)

    # Cette méthode permet de placer le bout de la canne pliée lorsqu'elle est basculée de `turn` degrés.
    def tip(turn):
        c, s = math.cos(math.radians(turn)), math.sin(math.radians(turn))
        return y + BENT_TIP[0] * c - BENT_TIP[1] * s, z + BENT_TIP[0] * s + BENT_TIP[1] * c

    turn = min((step / 4 for step in range(160, 560)), key=lambda t: abs(math.dist(tip(t), PREY) - TAUT) + (9 if tip(t)[1] < PREY[1] else 0))
    end = tip(turn)
    swing = math.degrees(math.atan2(PREY[0] - end[0], end[1] - PREY[1]))
    return show(pose, RodBent=(y, z, turn), LineTaut=(*end, swing))


# Il tient quelqu'un : la canne plie, il retient de tout son poids. `lean` : recul du corps, `dip` : genoux qui plient.
def reeling(lean, dip=0.0, reach=0.0):
    pose = but(ANGLER, pf=-0.24 - lean * 0.012, pz=1.18 - dip, plean=-lean * 0.7, clean=-lean, hnod=2 - lean * 0.3, rf_f=-0.70, lf_f=0.28, lf_p=6)
    return taut(hands(pose, ra=(0.78 - reach, 2.30 + reach * 0.6), la=(0.62 - reach, 2.14 + reach * 0.6)))


HOLD = [(12, reeling(4)), (10, reeling(18, 0.10, 0.12)), (12, reeling(32, 0.24, 0.26)), (10, reeling(20, 0.02, 0.12))]
# Coup sec de moulinet : il donne du mou, puis tire d'un coup
PUMMEL = [(4, reeling(-8)), (5, reeling(38, 0.26, 0.38)), (6, reeling(14, 0.04, 0.06))]
THROW_WIND = taut(hands(but(ANGLER, pf=-0.44, pz=0.94, plean=-22, clean=-34, hnod=-16, rf_f=-0.80, lf_f=0.36, lf_p=18), ra=(0.30, 2.40), la=(0.16, 2.26)))
THROW_FORWARD = strike("ThrowForward", THROW_WIND, fishing(hands(but(ANGLER, pf=0.34, pz=1.02, plean=28, clean=42, hnod=0, rf_f=-0.76, rf_p=-36, lf_f=1.02), ra=(1.62, 2.12), la=(1.46, 2.02)), "Rod", "LineFly", 14), 6, (7, CAST_MISS))
BACK_WIND = taut(hands(but(ANGLER, pf=-0.52, pz=0.72, plean=-10, clean=-14, hnod=2, h_in=0.10, rf_f=-0.74, lf_f=0.26, lf_p=8), ra=(0.58, 1.82), la=(0.44, 1.70)))
# Il fait tournoyer sa prise au bout du fil, devant puis dans son dos (images de MIRRORED, lues en miroir), renversé pour tenir son poids,
# et la lance derrière lui. Corps, canne et fil existants : le tour se lit d'un côté à l'autre, comme sur un vieil écran
FLY_END = (1.60, 0.70)
REINED = hands(but(ANGLER, pf=-0.44, pz=0.94, plean=-22, clean=-34, hnod=-16, rf_f=-0.80, lf_f=0.36, lf_p=18), ra=(0.30, 2.40), la=(0.16, 2.26))


# Cette méthode permet de tenir la prise au bout du fil, canne basculée de `turn` degrés : le dessin, et où l'hameçon la tient.
def swung(turn):
    y, z = fist(REINED, RIGHT)
    c, s = math.cos(math.radians(turn)), math.sin(math.radians(turn))
    end = (y + TIP[0] * c - TIP[1] * s + FLY_END[0], z + TIP[0] * s + TIP[1] * c + FLY_END[1])
    return fishing(REINED, "Rod", "LineFly", turn), end


LOW_SWING, WIDE_SWING, HIGH_SWING = swung(-14), swung(6), swung(58)
RELEASED = THROW_FORWARD[1][1]
THROW_BACK = [
    (10, BACK_WIND), (7, reeling(20, 0.02, 0.12)), (4, LOW_SWING[0]), (7, WIDE_SWING[0]), (7, WIDE_SWING[0]), (6, WIDE_SWING[0]), (4, HIGH_SWING[0]),
    # Lâchée, il lui fait face : le même lancer que devant
    (1 + 9, RELEASED), (11, but(STANCE, pz=1.22, pf=-0.18, plean=4, clean=14, hnod=10, ra_sw=-20, ra_el=30, la_sw=30, la_el=30, rf_f=-0.52, lf_f=0.40)),
]
# Images (de, à, à partir de 1) lues en miroir, et place de l'hameçon quand il ne tient pas sa proie à l'endroit habituel. Retourné à la 46e, il
# l'a devant lui : elle y reste jusqu'à ce que le serveur la fasse partir
MIRRORED = attacks.MIRRORED | {"ThrowBack": ((18, 21), (29, 35), (42, 45))}
HOOKS = {"ThrowBack": ((18, 21, *LOW_SWING[1]), (22, 41, *WIDE_SWING[1]), (42, 66, *HIGH_SWING[1]))}


# Cette méthode permet de savoir si le jeu montre une piste en miroir à l'image `frame` (à partir de 0).
def is_mirrored(name, frame):
    return any(first <= frame + 1 <= last for first, last in MIRRORED.get(name, ()))

# Pris à l'hameçon : pendu par le devant du t-shirt, la tête trop lourde part en arrière, loin du teneur ; membres morts. Il se
# balance autour de l'hameçon, qui ne bouge pas
CAUGHT = {
    **FEET, "pf": 0.02, "pz": 1.56, "plean": -16, "clean": -34, "hnod": -52, "ra_sw": -16, "ra_el": 8, "ra_wr": 0, "la_sw": -4, "la_el": 6, "la_wr": 0,
    "rf_y": 0.10, "rf_z": 0.44, "rf_p": -46, "lf_y": 0.44, "lf_z": 0.50, "lf_p": -36,
}
HOOKED_AT = (0.26, 2.40)


# Cette méthode permet de balancer le corps accroché de `angle` degrés ; les jambes traînent de `drag` studs.
def dangling(angle, drag):
    pose = show(but(CAUGHT, rf_y=CAUGHT["rf_y"] + drag, lf_y=CAUGHT["lf_y"] + drag, ra_sw=-16 + 40 * drag, la_sw=-4 + 40 * drag), LineUp=(*HOOKED_AT, 0))
    return spun(pose, HOOKED_AT, angle, HOOKED_AT)


HELD = [(9, dangling(-9, -0.14)), (8, dangling(0, 0.06)), (9, dangling(9, 0.10)), (8, dangling(1, -0.06))]
# Lâché : il part à reculons, bras qui moulinent, puis se rattrape
GRAB_RELEASE = [
    (6, but(STANCE, pf=-0.36, pz=1.14, plean=-16, clean=-26, hnod=-22, ra_sw=-120, ra_el=14, la_sw=74, la_el=14, rf_f=-0.70, lf_y=0.44, lf_z=0.62, lf_p=26)),
    (8, but(STANCE, pf=-0.14, pz=1.20, plean=12, clean=28, hnod=20, ra_sw=-46, ra_el=20, la_sw=44, la_el=26, rf_f=-0.62, lf_f=0.44)),
]

# --- Défense ------------------------------------------------------------------------------------------------------------------

# Bouclier : accroupi sur ses talons, tête baissée, les deux bras refermés dessus, comme sous une alerte ; il tient dans la bulle
COWER = {**FEET, "pf": -0.86, "pz": 0.60, "plean": 14, "clean": 20, "hnod": 52, "h_in": 0.18, "rf_f": -0.86, "lf_f": -0.14}
COWER = hands(COWER, ra=(0.50, 2.50), la=(0.24, 2.60))
SHIELD = [(3, hands(but(COWER, pz=0.92, pf=-0.70, clean=16, hnod=30), ra=(0.56, 2.70), la=(0.36, 2.84))), (21, COWER)]
# Coup bloqué : il s'écrase encore, tête rentrée, talons qui raclent
SHIELD_STUN = [(5, hands(but(COWER, pf=-1.06, pz=0.48, plean=-6, clean=-6, hnod=34, h_in=0.24, lf_f=-0.06, lf_p=18), ra=(0.04, 2.52), la=(-0.22, 2.58))), (5, COWER)]
SHIELD_DROP = [(4, but(COWER, pz=0.98, pf=-0.56, plean=14, clean=26, hnod=24, h_in=0.06, ra_sw=30, ra_el=70, la_sw=44, la_el=60)), (4, but(STANCE, pz=1.24, clean=22, hnod=12, ra_sw=4, ra_el=64, la_sw=26, la_el=56))]


# Bouclier cassé : sonné, la tête tourne en rond et le corps suit, une larme. `lean` et `nod` : buste et tête.
def dazed(lean, nod, sag=0.0, arms=0):
    return but(STANCE, pz=1.18 - sag, pf=-0.06 - 0.004 * lean, plean=lean * 0.3, clean=lean, hnod=nod, ra_sw=arms, ra_el=10, ra_wr=0, la_sw=arms + 14, la_el=8, la_wr=0, rf_f=-0.48, lf_f=0.46, Tear_on=1)


SHIELD_BREAK = [(9, dazed(26, 34, 0.04, 18)), (9, dazed(6, 4, 0.0, 4)), (9, dazed(-16, -30, 0.06, -16)), (9, dazed(4, -6, 0.10, 0))]

# Roulade : le moteur le retourne dès la première image, il roule donc en arrière ; il se tasse, un tour en boule, se déplie
ROLL_BALL = {
    **FEET, "pf": -0.10, "pz": 1.70, "plean": 40, "clean": 74, "hnod": 84, "h_in": 0.20, "ra_sw": -46, "ra_el": 84, "la_sw": -34, "la_el": 78,
    "lf_y": 0.52, "lf_z": 1.36, "lf_p": -34, "rf_y": 0.36, "rf_z": 1.30, "rf_p": -40,
}
ROLL_CENTER, ROLL_AT = (1.54, 1.84), (0.0, 1.97)
ROLL_TICKS = (3, 2, 2, 2, 2, 3)


# Cette méthode permet d'obtenir la boule de la roulade, tournée de `angle` degrés (positif : en arrière), au ras du sol.
def rolling(angle):
    return spun(ROLL_BALL, ROLL_CENTER, angle, ROLL_AT)


TIPPED = but(STANCE, pf=-0.42, pz=0.70, plean=-10, clean=-4, hnod=16, h_in=0.14, ra_sw=30, ra_el=60, la_sw=50, la_el=50, rf_f=-0.20, lf_f=0.36, lf_p=20)
KNEEL_UP = but(STANCE, pf=-0.20, pz=0.96, plean=20, clean=40, hnod=30, ra_sw=-40, ra_el=10, la_sw=40, la_el=20, rf_f=-0.44, rf_p=-16, lf_f=0.34)
ROLL = [(4, TIPPED), *((ticks, rolling(120 + 60 * k)) for k, ticks in enumerate(ROLL_TICKS)), (6, KNEEL_UP), (6, but(STANCE, pz=1.24, clean=24, hnod=16, ra_sw=-10, ra_el=50, la_sw=24, la_el=44))]

# Esquive aérienne : il se plie en arrière pour laisser passer le coup, bras écartés du passage, puis se rétablit
LIMBO = {
    **FEET, "pf": 0.34, "pz": 1.66, "plean": -46, "clean": -78, "hnod": -84, "ra_sw": -120, "ra_el": 6, "la_sw": -140, "la_el": 6,
    "rf_y": 0.50, "rf_z": 0.66, "rf_p": -10, "lf_y": 0.92, "lf_z": 0.82, "lf_p": 8,
}
AIR_DODGE = [(3, but(FALLING[1], clean=14, hnod=26, h_in=0.16, ra_sw=30, ra_el=60, la_sw=50, la_el=50)), (24, LIMBO), (8, but(LIMBO, pf=0.10, plean=-18, clean=-34, hnod=-30, ra_sw=-60, la_sw=60, rf_y=0.10, rf_z=0.72)), (7, FALLING[0])]
# Réception d'une esquive : les pieds glissent, il finit sur les fesses, appuyé sur ses mains
DODGE_LAND = [
    (3, but(STANCE, pf=-0.30, pz=0.72, plean=-14, clean=-16, hnod=-6, ra_sw=-70, ra_el=6, la_sw=-50, la_el=6, rf_f=0.10, lf_f=0.60, lf_p=20)),
    (7, hands(but(STANCE, pf=-0.46, pz=0.32, plean=-22, clean=-30, hnod=-2, rf_f=0.44, lf_f=0.72, lf_p=22), ra=(-1.36, 0.25), la=(-1.14, 0.25), back=("ra", "la"))),
]

# --- Coups reçus --------------------------------------------------------------------------------------------------------------

# Petit coup : la tête part d'abord, le corps suit, puis il se reprend
HIT_LIGHT = [
    (3, but(STANCE, clean=8, hnod=-44, ra_sw=4, ra_el=70, la_sw=36, la_el=60)),
    (5, but(STANCE, pf=-0.26, pz=1.26, plean=-10, clean=-24, hnod=-30, ra_sw=44, ra_el=20, la_sw=64, la_el=16, rf_f=-0.62)),
    (4, but(STANCE, pf=-0.14, pz=1.30, clean=24, hnod=24, ra_sw=-10, ra_el=60, la_sw=24, la_el=50, rf_f=-0.48)),
]
# Gros coup : la tête est arrachée en arrière, le corps se plie après elle, une larme ; en l'air il tournoie ensuite
HIT_HEAVY = [
    (4, but(STANCE, pf=-0.10, pz=1.30, plean=0, clean=2, hnod=-76, ra_sw=30, ra_el=30, la_sw=54, la_el=30, Tear_on=1)),
    (12, but(STANCE, pf=-0.50, pz=1.14, plean=-30, clean=-60, hnod=-88, ra_sw=66, ra_el=8, la_sw=88, la_el=8, rf_f=-0.78, lf_y=0.44, lf_z=0.62, lf_p=30, Tear_on=1)),
    (8, but(STANCE, pf=-0.30, pz=0.98, plean=16, clean=40, hnod=54, ra_sw=10, ra_el=6, la_sw=24, la_el=6, rf_f=-0.56, lf_f=0.30, Tear_on=1)),
]
# Éjecté : il tournoie en arrière, membres écartés par la vitesse
SPREAD = {
    **FEET, "pf": 0.0, "pz": 1.70, "plean": -6, "clean": -16, "hnod": -30, "ra_sw": 128, "ra_el": 14, "la_sw": -98, "la_el": 14, "ra_wr": 20, "la_wr": -20,
    "lf_y": 0.92, "lf_z": 1.16, "lf_p": 10, "rf_y": -0.70, "rf_z": 1.10, "rf_p": -80,
}
SPREAD_CENTER = (-0.10, 2.90)
TUMBLE = [(4, spun(SPREAD, SPREAD_CENTER, 60 * k)) for k in range(6)]


# Étourdi au sol : plié en deux, il hoquette, une larme. `sob` : 0 à 1, l'ampleur du hoquet.
def sobbing(sob, sway=0):
    return but(STANCE, pf=-0.18, pz=1.02 - 0.12 * sob, plean=22, clean=54 - 14 * sob + sway, hnod=66 - 34 * sob, h_in=0.14 * sob, ra_sw=16 + sway, ra_el=6 + 20 * sob, ra_wr=0, la_sw=28 + sway, la_el=6 + 20 * sob, la_wr=0, rf_f=-0.44, lf_f=0.36, Tear_on=1)


STUNNED = [(10, sobbing(0.0)), (5, sobbing(1.0)), (9, sobbing(0.25, 5)), (6, sobbing(0.85, 3))]
# Coup aérien interrompu par le sol : il se reçoit à quatre pattes, puis se relève (le moteur coupe selon le coup)
ATTACK_LAND = [
    (5, hands(but(STANCE, pf=-0.40, pz=0.76, plean=48, clean=84, hnod=40, rf_f=-0.62, rf_p=-30, lf_f=-0.10), ra=(0.72, 0.27), la=(0.52, 0.27), back=("ra", "la"))),
    (9, but(STANCE, pf=-0.24, pz=0.92, plean=30, clean=56, hnod=42, ra_sw=-14, ra_el=6, ra_wr=0, la_sw=34, la_el=30, la_wr=0, rf_f=-0.50, rf_p=-14, lf_f=0.24)),
]

# --- Rebord -------------------------------------------------------------------------------------------------------------------

# Le bord est à 0,5 stud devant les pieds, son dessus à EDGE au-dessus d'eux. Pendu, la tête en arrière dépasse à peine
EDGE_Y, EDGE = 0.5, 4.6


# Cette méthode permet de pendre au bord par les deux mains : `sag` affaisse le corps, `kick` écarte les jambes.
def hanging(sag, kick, nod=-54):
    pose = {
        **FEET, "pf": -0.30, "pz": 2.24 - sag, "plean": 0, "clean": 2, "hnod": nod,
        "rf_y": -0.44 - kick, "rf_z": 1.14 - sag + abs(kick) * 0.3, "rf_p": -60 - 40 * kick, "lf_y": -0.22 + kick, "lf_z": 1.12 - sag + abs(kick) * 0.3, "lf_p": -50 + 40 * kick,
    }
    return hands(pose, ra=(EDGE_Y + 0.10, EDGE - 0.02), la=(EDGE_Y - 0.02, EDGE - 0.02))


LEDGE_CATCH = [(6, hanging(0.20, 0.44, -26))]
LEDGE_HANG = [(14, hanging(0.0, 0.04)), (10, hanging(0.06, 0.36, -46)), (14, hanging(0.14, 0.0, -38)), (10, hanging(0.05, -0.34, -47))]


# Cette méthode permet de garder les mains sur le bord pendant la montée : au tick `tick`, les pieds en sont plus près.
def climbing(pose, tick, rise, reach=0.16):
    top = EDGE * (1 - min(tick / rise, 1))
    return hands(pose, ra=(EDGE_Y + reach, top), la=(EDGE_Y + reach - 0.12, top))


HAUL = {**FEET, "pf": -0.42, "pz": 1.80, "plean": 8, "clean": 14, "hnod": 2, "rf_y": -0.50, "rf_z": 0.92, "rf_p": -50, "lf_y": -0.10, "lf_z": 1.16, "lf_p": -20}
BELLY = {**FEET, "pf": -0.50, "pz": 1.54, "plean": 56, "clean": 78, "hnod": 46, "rf_y": -1.20, "rf_z": 0.86, "rf_p": -110, "lf_y": -1.00, "lf_z": 0.62, "lf_p": -96}
CRAWL = hands(but(STANCE, pf=-0.40, pz=0.84, plean=48, clean=80, hnod=36, rf_y=-0.99, rf_z=0.25, rf_p=-172, lf_f=0.06), ra=(0.78, 0.20), la=(0.54, 0.20), back=("ra", "la"))
LEDGE_CLIMB = [(7, climbing(HAUL, 4, 18)), (11, climbing(BELLY, 14, 18, 0.60)), (7, CRAWL), (5, but(STANCE, pf=-0.16, pz=1.12, plean=18, clean=38, hnod=30, ra_sw=-10, ra_el=20, la_sw=30, la_el=24, rf_f=-0.42, lf_f=0.34))]
LEDGE_ROLL = [(7, climbing(HAUL, 4, 14)), (7, climbing(BELLY, 11, 14, 0.60)), *((4, rolling(-20 - 60 * k)) for k in range(6)), (4, KNEEL_UP), (4, but(STANCE, pz=1.22, clean=26, hnod=18, ra_sw=-10, ra_el=50, la_sw=24, la_el=44))]
# Saut depuis le rebord : il se hisse d'un coup sur les mains, le saut enchaîne
LEDGE_JUMP = [(3, climbing(HAUL, 1, 6)), (3, climbing(but(HAUL, pz=1.86, clean=26, plean=20, hnod=0, rf_y=-0.50, rf_z=0.78, lf_y=-0.30, lf_z=0.90), 5, 6))]

TRACKS = {
    "SpecialNeutral": NUKE, "SpecialUp": ASCEND, "Helpless": FLOAT, "CounterStance": COUNTER_STANCE, "CounterHit": COUNTER_HIT,
    "Grab": CAST, "Hold": HOLD, "Pummel": PUMMEL, "ThrowForward": THROW_FORWARD, "ThrowBack": THROW_BACK, "Held": HELD, "GrabRelease": GRAB_RELEASE,
    "Shield": SHIELD, "ShieldStun": SHIELD_STUN, "ShieldDrop": SHIELD_DROP, "ShieldBreak": SHIELD_BREAK, "Roll": ROLL, "AirDodge": AIR_DODGE, "DodgeLand": DODGE_LAND,
    "HitLight": HIT_LIGHT, "HitHeavy": HIT_HEAVY, "Tumble": TUMBLE, "Stunned": STUNNED, "AttackLand": ATTACK_LAND,
    "LedgeCatch": LEDGE_CATCH, "LedgeHang": LEDGE_HANG, "LedgeClimb": LEDGE_CLIMB, "LedgeRoll": LEDGE_ROLL, "LedgeJump": LEDGE_JUMP,
}
LOOPING = ("Helpless", "Hold", "Held", "ShieldBreak", "Tumble", "Stunned", "LedgeHang")
# Pistes jouées en l'air ou accrochées : pas de sol sous les pieds
OFF_GROUND = ("SpecialUp", "Helpless", "Held", "AirDodge", "Tumble", "LedgeCatch", "LedgeHang", "LedgeClimb", "LedgeRoll", "LedgeJump")
# Accroche : jouée à l'entrée de l'état, quel que soit l'état d'avant (`*`)
LEADS = {"LedgeHang": {"*": "LedgeCatch"}}
DRAWINGS = {
    "SpecialNeutral": (3, 4), "SpecialUp": (3, 4), "Helpless": (4, 8), "CounterStance": (3, 4), "CounterHit": (3, 4),
    "Grab": (3, 4), "Hold": (4, 8), "Pummel": (3, 4), "ThrowForward": (3, 4), "ThrowBack": (6, 9), "Held": (4, 8), "GrabRelease": (2, 3),
    "Shield": (1, 3), "ShieldStun": (1, 3), "ShieldDrop": (1, 3), "ShieldBreak": (4, 8), "Roll": (8, 10), "AirDodge": (3, 4), "DodgeLand": (1, 3),
    "HitLight": (3, 4), "HitHeavy": (3, 4), "Tumble": (4, 8), "Stunned": (4, 8), "AttackLand": (2, 3),
    "LedgeCatch": (1, 1), "LedgeHang": (4, 8), "LedgeClimb": (3, 5), "LedgeRoll": (8, 12), "LedgeJump": (1, 3),
}
# Pistes où il pleure, avec l'effondrement du smash avant
TEARS = ("ShieldBreak", "HitHeavy", "Stunned")
# Durées tirées des réglages du moteur : piste -> (fichier, nom du réglage)
FROM_ENGINE = {
    "GrabRelease": ("DefenseConfig", "releaseLag"), "AirDodge": ("DefenseConfig", "airDuration"), "DodgeLand": ("DefenseConfig", "airLandingLag"),
    "ShieldDrop": ("ShieldConfig", "dropLag"), "LedgeClimb": ("LedgeConfig", "climbTicks"), "LedgeRoll": ("LedgeConfig", "rollTicks"),
    "LedgeJump": ("LedgeConfig", "JUMP_TICKS"), "LedgeCatch": ("LedgeConfig", "CATCH_TICKS"),
}
# Durées tirées du kit : piste -> emplacement
FROM_KIT = {"SpecialNeutral": "SpecialNeutral", "SpecialUp": "SpecialUp", "Grab": "Grab", "ThrowForward": "ThrowForward", "ThrowBack": "ThrowBack", "Roll": "DodgeRoll"}


# Cette méthode permet de vérifier la durée d'une piste tirée du kit : préparation, fenêtre active et récupération.
def kit_length(name):
    return sum(MOVES[FROM_KIT[name]][key] for key in ("startup", "active", "recovery"))
