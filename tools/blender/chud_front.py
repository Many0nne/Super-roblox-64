# Le Chud de face, pour les deux moments où il se tourne vers la caméra : la Truth Nuke et Chuddha. Chaque corps et chaque tête est
# une pièce entière, redessinée, qui remplace les quinze pièces du profil (`REPLACED`, chud_model.py). u vers l'avant (le côté où
# il regardait), v vers le haut. Origine des corps : le sol, entre les pieds ; origine des têtes : le menton.
import math

from chud_props import bomb, moved, rounded, spark
from lineart import disc, grow, limb, ribbon, smooth

NAMES = ("rim", "ink", "fill", "mark", "core", "over", "top", "peak")


# Cette méthode permet d'obtenir huit feuilles qui se suivent à partir d'une demi-épaisseur.
def stack(start):
    return {name: round(start + 0.0058 * i, 4) for i, name in enumerate(NAMES)}


# Du fond vers l'avant, tout devant le halo (chud_props.py, LAYERS) : corps, tête, ce qu'il tient, puis ses mains
BODY, HEAD, HELD, HANDS = stack(0.092), stack(0.140), stack(0.188), stack(0.228)
LINE = 0.085

# Croquis de la tête (points à la souris, y vers le bas) : milieu du menton, et studs par point
CHIN, SCALE = (670, 872), 0.0038


# Cette méthode permet de placer des points du croquis de la tête autour du menton.
def at(points):
    return [((x - CHIN[0]) * SCALE, (CHIN[1] - y) * SCALE) for x, y in points]


# Cette méthode permet de dessiner la tête de face. `mood` : « dents » (dents serrées sur le cigare), « souffle » (lèvres en rond,
# satisfait), « calme » (yeux clos, sourcils détendus, à peine un sourire).
def head(c, mood):
    calm = mood == "calme"
    for ear in ([(934, 372), (1000, 356), (972, 440), (912, 494)], [(400, 352), (340, 340), (366, 430), (424, 494)]):
        c.shape(smooth(at(ear), closed=True, per=2), line=LINE)
    face = [(392, 300), (396, 420), (424, 530), (452, 640), (482, 746), (530, 832), (604, 868), (680, 874), (764, 862), (826, 806), (858, 716), (892, 600), (922, 480), (940, 380), (934, 260), (880, 172), (670, 118), (458, 174)]
    c.shape(smooth(at(face), closed=True, per=3), line=LINE)
    # Calotte noire, frange droite, tempes qui descendent jusqu'aux branches des lunettes
    hair = [(364, 344), (366, 250), (414, 166), (520, 114), (670, 94), (806, 108), (906, 158), (954, 250), (956, 366), (928, 372), (914, 268), (872, 206), (780, 184), (670, 178), (556, 184), (462, 212), (424, 266), (408, 336)]
    c.mass(smooth(at(hair), closed=True, per=2), "mark")
    # Lunettes : deux verres épais sous une barre
    for corners in ([(470, 302), (614, 298), (592, 390), (484, 396)], [(722, 312), (888, 336), (856, 410), (744, 398)]):
        for a, b in zip(corners, corners[1:] + corners[:1]):
            c.stroke(at([a, b]), 0.092, "core", seed=a[0], per=1)
    c.stroke(at([(364, 346), (420, 316), (476, 302), (612, 296), (668, 304), (722, 312), (884, 336), (946, 376)]), 0.096, "core", seed=3, per=2)
    if calm:
        # Sourcils hauts et arqués, paupières closes, front lisse
        c.stroke(at([(462, 268), (536, 238), (606, 262)]), [0.05, 0.085, 0.05], "over")
        c.stroke(at([(734, 274), (806, 250), (884, 288)]), [0.05, 0.085, 0.05], "over")
        c.stroke(at([(498, 340), (540, 362), (584, 340)]), 0.066, "over")
        c.stroke(at([(756, 354), (802, 376), (852, 358)]), 0.066, "over")
    else:
        c.stroke(at([(434, 234), (520, 238), (616, 290)]), [0.06, 0.115, 0.10], "over", seed=1)
        c.stroke(at([(728, 298), (826, 258), (934, 258)]), [0.10, 0.115, 0.06], "over", seed=2)
        if mood == "souffle":
            c.stroke(at([(500, 352), (544, 336), (588, 352)]), 0.066, "over")
            c.stroke(at([(756, 366), (804, 350), (852, 370)]), 0.066, "over")
        else:
            for x0, x1, y in ((500, 594, 344), (752, 858, 358)):
                c.stroke(at([(x0, y + 4), ((x0 + x1) / 2, y - 14), (x1, y + 6)]), 0.056, "over")
                c.stroke(at([(x0 + 6, y + 16), ((x0 + x1) / 2, y + 24), (x1 - 8, y + 16)]), 0.034, "over")
                c.plate(at(disc(((x0 + x1) / 2 + 4, y + 4), 15, 10)), "over", "ink")
        for line in ([(604, 238), (624, 276)], [(646, 230), (660, 280)], [(716, 258), (700, 286)], [(530, 418), (560, 420), (590, 406)], [(758, 414), (790, 430), (822, 432)]):
            c.stroke(at(line), 0.040, "core", per=2)
    # Long nez au bout en losange, plis des joues
    for line in ([(652, 334), (650, 440)], [(692, 334), (690, 440)], [(640, 432), (616, 462), (650, 474), (676, 512), (706, 474), (740, 460), (716, 440)]):
        c.stroke(at(line), 0.046, "core", per=1)
    if not calm:
        c.stroke(at([(576, 456), (520, 476), (486, 532)]), 0.046, "core")
        c.stroke(at([(766, 470), (812, 500), (838, 540)]), 0.046, "core")
    {"dents": teeth, "souffle": blowing, "calme": smiling}[mood](c)


# Bouche ouverte sur deux rangées de dents serrées, lèvre retroussée, cigare bagué au coin, sa braise au bout.
def teeth(c):
    c.stroke(at([(520, 584), (588, 556), (640, 530), (674, 548), (746, 526), (812, 578)]), 0.050, "core", per=2)
    mouth = [(500, 640), (528, 598), (600, 570), (690, 562), (784, 570), (846, 604), (806, 658), (740, 702), (650, 718), (560, 698), (518, 670)]
    c.plate(smooth(at(mouth), closed=True, per=3), "core", "ink")
    top, bottom = ((530, 606), (572, 588), (618, 580), (666, 576), (714, 576), (762, 582), (806, 594)), ((540, 680), (578, 694), (622, 702), (668, 706), (714, 700), (758, 684))
    # Aucune n'a la même longueur, et un vide noir sépare les deux rangées
    for (x0, y0), (x1, y1), low, slant in zip(top, top[1:], (622, 634, 626, 636, 624, 616), (3, -4, 2, 5, -3, 4)):
        c.plate(at([(x0 + 4, y0), (x1 - 4, y1), (x1 - 6, low + slant), (x0 + 7, low - slant)]), "over", "paper")
    for (x0, y0), (x1, y1), high, slant in zip(bottom, bottom[1:], (654, 646, 655, 648, 656), (-3, 4, -2, 3, 5)):
        c.plate(at([(x0 + 6, high - slant), (x1 - 5, high + slant), (x1 - 4, y1), (x0 + 5, y0)]), "over", "paper")
    c.stroke(at([(566, 734), (622, 748), (700, 748), (764, 732)]), 0.046, "core")
    c.stroke(at([(604, 800), (668, 786), (724, 808)]), 0.046, "core")
    cigar(c.over(HELD), *at([(776, 644), (1130, 742)]), "rim", "ink", "fill", "mark")


# Lèvres arrondies qui soufflent, coins relevés : il est content de lui.
def blowing(c):
    c.shape(smooth(at([(716, 612), (762, 590), (814, 606), (828, 646), (784, 678), (726, 664)]), closed=True, per=3), "paper", ink="core", fill="over", line=0.06)
    c.plate(at(disc((784, 636), 17, 12)), "top", "ink")
    c.stroke(at([(702, 654), (620, 678), (544, 640), (528, 612)]), [0.05, 0.066, 0.06, 0.04], "core")
    c.stroke(at([(604, 780), (668, 766), (724, 788)]), 0.046, "core")


# Bouche close, un sourire à peine marqué.
def smiling(c):
    c.stroke(at([(560, 632), (612, 658), (676, 664), (742, 656), (796, 630)]), [0.045, 0.066, 0.072, 0.066, 0.045], "core")
    c.stroke(at([(628, 716), (676, 724), (724, 714)]), 0.044, "core")
    c.stroke(at([(616, 800), (672, 788), (726, 804)]), 0.040, "core")


# Cette méthode permet de dessiner le cigare entre deux points : cape brune, bague jaune, braise. Les quatre derniers
# paramètres nomment ses feuilles, du fond vers l'avant.
def cigar(c, start, end, ink, fill, mark, last):
    c.plate(limb(start, 0.19, end, 0.205), ink, "ink")
    c.plate(limb(start, 0.19, end, 0.205, inset=0.05), fill, "brown")
    du, dv = end[0] - start[0], end[1] - start[1]
    length = math.hypot(du, dv)
    du, dv = du / length, dv / length
    # Cette méthode permet de placer un point le long du cigare (`t` studs) et en travers (`w`).
    along = lambda t, w: (start[0] + du * t - dv * w, start[1] + dv * t + du * w)
    middle = length * 0.52
    c.plate([along(middle - 0.055, 0.145), along(middle + 0.055, 0.145), along(middle + 0.055, -0.145), along(middle - 0.055, -0.145)], mark, "yellow")
    c.plate(disc(end, 0.165, 12), mark, "yellow")
    # Nervures de la cape, cendres dans la braise
    for t in (0.20, 0.36, 0.72, 0.84):
        c.plate(ribbon([along(length * t - 0.05, -0.10), along(length * t + 0.05, 0.10)], 0.035, 0, 0), mark, "ink")
    for t, w in ((-0.06, 0.05), (0.05, 0.08), (0.03, -0.06), (-0.05, -0.09)):
        c.plate(disc(along(length + t, w), 0.026, 6), last, "ink")


# --- Corps de face -------------------------------------------------------------------------------------------------------------


# Cette méthode permet de dessiner les jambes et les chaussures : `feet` avances des deux pieds, `hip` avance du bassin.
def legs(c, feet, hip=0.0):
    for side, foot in zip((-1, 1), feet):
        thigh = [(hip + side * 0.02, 1.52), (hip + side * 0.46, 1.52), (foot + side * 0.17, 0.30), (foot - side * 0.17, 0.30)]
        c.mass(thigh)
        shoe = smooth([(foot - 0.30, 0.09), (foot - 0.30, 0.27), (foot, 0.42), (foot + 0.30, 0.27), (foot + 0.30, 0.09), (foot, 0.05)], closed=True, per=2)
        c.shape(shoe, line=0.075)


# Cette méthode permet de dessiner le buste chétif et le cou large, à la couleur du joueur ; `lean` décale les épaules.
def torso(c, hip=0.0, lean=0.0):
    c.shape([(lean - 1.02, 2.20), (lean - 0.92, 2.50), (lean - 0.78, 3.20), (lean + 0.78, 3.20), (lean + 0.92, 2.50), (lean + 1.02, 2.20)], ink="ink", fill="fill", line=0.075)
    for side in (-1, 1):
        c.stroke([(lean + side * 0.72, 2.72), (lean + side * 0.52, 2.44)], 0.045, "mark", per=1)
    shirt = smooth([(lean - 0.94, 2.16), (lean - 0.60, 2.42), (lean, 2.30), (lean + 0.60, 2.42), (lean + 0.94, 2.16), (hip + 0.56, 1.80), (hip + 0.54, 1.38), (hip, 1.32), (hip - 0.54, 1.38), (hip - 0.56, 1.80)], closed=True, per=2)
    c.shape(shirt, "player", ink="mark", fill="core", line=LINE)
    c.stroke([(lean - 0.52, 2.38), (lean, 2.24), (lean + 0.52, 2.38)], 0.085, "over")


# Cette méthode permet de dessiner un bras de face, de l'épaule à la main : manche courte, bras nu, main ; `fist` ferme la main.
def arm(c, shoulder, elbow, hand, fist=True):
    c.plate(limb(shoulder, 0.17, elbow, 0.155), "ink", "ink")
    c.plate(limb(elbow, 0.155, hand, 0.14), "ink", "ink")
    c.plate(limb(shoulder, 0.17, elbow, 0.155, inset=0.07), "fill", "paper")
    c.plate(limb(elbow, 0.155, hand, 0.14, inset=0.07), "fill", "paper")
    sleeve = (shoulder[0] + (elbow[0] - shoulder[0]) * 0.46, shoulder[1] + (elbow[1] - shoulder[1]) * 0.46)
    c.plate(limb(shoulder, 0.24, sleeve, 0.23), "mark", "ink")
    c.plate(limb(shoulder, 0.24, sleeve, 0.23, inset=0.075), "core", "player")
    du, dv = hand[0] - elbow[0], hand[1] - elbow[1]
    turn = math.degrees(math.atan2(dv, du))
    palm = rounded(0.12, 0.0, 0.46, 0.44, 0.17, 2)
    c.shape(moved(palm, *hand, turn), ink="over", fill="top", line=0.075)
    if fist:
        for w in (-0.07, 0.07):
            c.stroke(moved([(0.16, w), (0.33, w)], *hand, turn), 0.045, "peak", per=1)
    else:
        for angle, reach in ((46, 0.44), (16, 0.56), (-12, 0.56), (-40, 0.46)):
            tip = moved([(reach * math.cos(math.radians(angle)), reach * math.sin(math.radians(angle)))], hand[0], hand[1], turn)[0]
            root = moved([(0.16, 0.10 * math.sin(math.radians(angle)))], hand[0], hand[1], turn)[0]
            c.plate(limb(root, 0.085, tip, 0.08), "over", "ink")
            c.plate(limb(root, 0.085, tip, 0.08, inset=0.035), "top", "paper")


# Il tient la bombe à deux mains, couchée du côté où il va la lancer, la mèche sous le cigare.
def body_hold(c):
    legs(c, (-0.52, 0.44))
    torso(c)
    hands = c.over(HANDS)
    arm(hands, (-0.80, 2.10), (-0.42, 1.36), (0.90, 1.24))
    arm(hands, (0.82, 2.10), (1.22, 1.46), (1.86, 1.12))


# Il la balance : bras tendu vers l'avant, l'autre rejeté derrière, grande fente, buste penché à l'opposé.
def body_throw(c):
    legs(c, (-0.98, 0.96), -0.12)
    torso(c, -0.12, -0.30)
    hands = c.over(HANDS)
    arm(hands, (0.44, 2.18), (1.18, 2.36), (1.86, 2.62), False)
    arm(hands, (-1.10, 2.10), (-1.62, 1.66), (-2.08, 1.96))


# Satisfait : une main sur la hanche, le cigare dans l'autre.
def body_proud(c):
    legs(c, (-0.40, 0.42))
    torso(c)
    hands = c.over(HANDS)
    arm(hands, (-0.84, 2.12), (-1.44, 1.70), (-0.72, 1.46))
    arm(hands, (0.84, 2.12), (1.42, 1.60), (1.72, 2.22))
    cigar(c.over(HELD), (1.36, 2.42), (2.30, 2.66), "ink", "fill", "mark", "core")


# Volute de fumée qui monte de la braise (origine : la braise).
def smoke(c):
    curl = smooth([(0.02, 0.10), (0.14, 0.34), (0.06, 0.58), (0.36, 0.76), (0.32, 1.02), (0.66, 1.20)], per=4)
    c.plate(ribbon(curl, [0.10, 0.22, 0.24, 0.20, 0.08], 0, 0), "ink", "ink")
    c.plate(ribbon(curl, [0.03, 0.12, 0.14, 0.10, 0.02], 0, 0), "fill", "smoke")


# Bouffée soufflée vers l'avant (origine : la bouche) : trois nuages qui grossissent.
def puff(c):
    for u, v, r in ((0.36, 0.04, 0.17), (0.80, 0.16, 0.27), (1.34, 0.44, 0.36), (1.70, 0.62, 0.30), (1.44, 0.80, 0.28)):
        c.plate(disc((u, v), r, 16), "ink", "ink")
        c.plate(disc((u, v), r - 0.075, 16), "fill", "smoke")


# --- Chuddha ------------------------------------------------------------------------------------------------------------------


# Le corps entier en tailleur, de face et symétrique : robe orange drapée, une épaule nue, liseré à la couleur du joueur, mains
# l'une dans l'autre. Origine : le milieu du dessous des jambes.
def lotus(c):
    # Cou et buste nu, puis le bras nu du côté découvert
    c.shape([(-0.84, 1.86), (-0.46, 2.46), (0.46, 2.46), (0.84, 1.86), (0.62, 0.70), (-0.62, 0.70)], line=0.08)
    # Jambes croisées sous la robe : genoux écartés, bas arrondi
    lap = [(0.0, 0.98), (0.70, 0.96), (1.36, 0.74), (1.86, 0.40), (1.78, 0.10), (1.20, 0.0), (0.0, 0.02), (-1.20, 0.0), (-1.78, 0.10), (-1.86, 0.40), (-1.36, 0.74), (-0.70, 0.96)]
    c.shape(smooth(lap, closed=True, per=3), "orange", ink="mark", fill="core", line=LINE)
    # Étoffe qui monte en biais jusqu'à l'épaule couverte
    drape = [(-0.70, 0.86), (-0.62, 1.16), (-0.12, 1.72), (0.36, 2.34), (0.62, 2.34), (0.98, 2.04), (1.04, 1.50), (0.98, 0.92), (0.40, 0.80)]
    c.shape(smooth(drape, closed=True, per=3), "orange", ink="mark", fill="core", line=LINE)
    # Liseré du joueur au bord de l'étoffe
    c.stroke([(-0.62, 1.04), (-0.46, 1.34), (-0.04, 1.80), (0.40, 2.30)], 0.20, "over", per=3)
    c.stroke([(-0.61, 1.06), (-0.45, 1.34), (-0.03, 1.80), (0.39, 2.28)], 0.10, "top", "player", per=3)
    # Plis
    for fold in ([(0.62, 2.10), (0.50, 1.60), (0.10, 1.20)], [(0.86, 1.86), (0.78, 1.40), (0.46, 1.06)], [(1.50, 0.52), (1.00, 0.44), (0.50, 0.26)], [(-1.50, 0.52), (-1.00, 0.44), (-0.50, 0.26)]):
        c.stroke(fold, [0.03, 0.055, 0.03], "over")
    hands = c.over(HANDS)
    # Pieds nus croisés, plantes vers le haut
    for side in (-1, 1):
        c.shape(moved(rounded(0, 0, 0.72, 0.30, 0.14, 3), side * 0.44, 0.24, -side * 14), ink="over", fill="top", line=0.07)
    # Bras nu d'un côté, manche de robe de l'autre
    hands.plate(limb((-0.82, 1.84), 0.20, (-1.10, 1.14), 0.17), "ink", "ink")
    hands.plate(limb((-1.10, 1.14), 0.17, (-0.28, 0.70), 0.14), "ink", "ink")
    hands.plate(limb((-0.82, 1.84), 0.20, (-1.10, 1.14), 0.17, inset=0.07), "fill", "paper")
    hands.plate(limb((-1.10, 1.14), 0.17, (-0.28, 0.70), 0.14, inset=0.07), "fill", "paper")
    hands.plate(limb((1.10, 1.14), 0.17, (0.28, 0.70), 0.14), "ink", "ink")
    hands.plate(limb((1.10, 1.14), 0.17, (0.28, 0.70), 0.14, inset=0.07), "fill", "paper")
    hands.plate(limb((0.82, 1.84), 0.24, (1.12, 1.16), 0.26), "mark", "ink")
    hands.plate(limb((0.82, 1.84), 0.24, (1.12, 1.16), 0.26, inset=0.075), "core", "orange")
    # Mains l'une dans l'autre, pouces joints
    hands.shape(smooth([(-0.42, 0.74), (0.0, 0.84), (0.42, 0.74), (0.34, 0.50), (0.0, 0.42), (-0.34, 0.50)], closed=True, per=3), ink="over", fill="top", line=0.07)
    hands.stroke([(-0.30, 0.66), (0.0, 0.56), (0.30, 0.66)], 0.05, "peak")


# Pièce -> (dessin, feuilles, corps de face : il cache tout le profil)
DRAWN = {
    "NukeHold": (body_hold, BODY, True), "NukeThrow": (body_throw, BODY, True), "NukeProud": (body_proud, BODY, True), "Lotus": (lotus, BODY, True),
    "FaceTeeth": (lambda c: head(c, "dents"), HEAD, False), "FacePuff": (lambda c: head(c, "souffle"), HEAD, False), "FaceCalm": (lambda c: head(c, "calme"), HEAD, False),
    "BombHeld": (bomb, HELD, False), "Spark": (spark, HANDS, False), "Smoke": (smoke, HANDS, False), "Puff": (puff, HANDS, False),
}
WHOLE = tuple(name for name, (_, _, whole) in DRAWN.items() if whole)
# Braise et bouche des têtes, depuis le menton
EMBER, LIPS = at([(1130, 742)])[0], at([(806, 640)])[0]
