# Les objets du Chud qui vivent sans lui : la bombe de la Truth Nuke en vol et son explosion, dessin par dessin, avec son
# lettrage. Aucun os du corps : chaque dessin est une pièce entière, autour de son centre (u vers l'avant, v vers le haut).
import math

from chud_props import Canvas, rounded
from lineart import Sheet, disc, smooth

# Rayon de l'explosion du kit (studs) : le champignon le remplit
BLAST_R = 3.5
# Hauteur où leur centre est rendu dans le cadre des planches (chud_sprites.py)
LIFT = 2.0
GOLD, FIRE = "gold", "orange"


# Cette méthode permet de dessiner la bombe, pointe vers l'avant : ogive, bande, quatre ailettes et leur anneau.
def bomb(c):
    c.shape([(-0.62, 0.20), (-1.04, 0.46), (-1.16, 0.46), (-1.00, 0.0), (-1.16, -0.46), (-1.04, -0.46), (-0.62, -0.20)], line=0.09)
    c.mass(rounded(-1.08, 0, 0.16, 1.00, 0.05, 1), ink="mark")
    c.shape(smooth([(-0.74, 0.16), (-0.40, 0.34), (0.10, 0.41), (0.56, 0.35), (0.90, 0.16), (1.00, 0.0), (0.90, -0.16), (0.56, -0.35), (0.10, -0.41), (-0.40, -0.34), (-0.74, -0.16)], closed=True, per=3), ink="core", fill="over", line=0.10)
    c.plate(smooth([(0.60, 0.29), (0.84, 0.17), (0.94, 0.0), (0.84, -0.17), (0.60, -0.29), (0.66, 0.0)], closed=True, per=2), "top", "ink")
    c.plate([(-0.24, 0.33), (-0.10, 0.35), (-0.10, -0.35), (-0.24, -0.33)], "top", "ink")
    c.stroke([(0.06, 0.20), (0.36, 0.20)], 0.06, "top", per=1)


# Cette méthode permet de dessiner un nuage d'un seul contour : les bulles (u, v, rayon) se fondent, le noir ne reste qu'autour.
def cloud(c, bubbles, color="paper", ink="ink", fill="fill", line=0.13):
    for u, v, r in bubbles:
        c.plate(disc((u, v), r, 18), ink, "ink")
    for u, v, r in bubbles:
        c.plate(disc((u, v), r - line, 18), fill, color)


# Éclair : une étoile qui remplit d'un coup le centre
def blast1(c):
    star = [(r * math.cos(math.pi * k / 11), r * math.sin(math.pi * k / 11)) for k in range(22) for r in ((2.5 if k % 4 == 0 else 2.0) if k % 2 == 0 else 1.25,)]
    c.shape(star, "paper", line=0.13)
    c.plate([(u * 0.58, v * 0.58) for u, v in star], "mark", FIRE)


# Boule de feu qui gonfle, déjà un souffle au sol
def blast2(c):
    cloud(c, [(-1.9, -2.5, 0.75), (1.9, -2.5, 0.75), (-0.9, -2.6, 0.7), (0.9, -2.6, 0.7), (0, -2.6, 0.7)])
    cloud(c, [(0, 0, 1.9), (-1.2, -0.6, 1.25), (1.2, -0.6, 1.25), (-0.8, 1.1, 1.2), (0.9, 1.0, 1.25)], ink="mark", fill="core")
    c.plate(smooth([(-1.5, -0.7), (-1.0, 0.7), (0.0, 1.4), (1.1, 0.7), (1.5, -0.7), (0.6, -0.2), (0.0, -1.1), (-0.6, -0.2)], closed=True, per=3), "over", FIRE)


# Cette méthode permet de dessiner le champignon : `up` hauteur du chapeau, `wide` son demi-diamètre, `foot` la largeur du souffle.
def mushroom(c, up, wide, foot):
    count = 5
    cloud(c, [(-foot + 2 * foot * k / count, -2.72 + 0.10 * (k % 2), 0.72 - 0.05 * (k % 2)) for k in range(count + 1)])
    # Pied : évasé en bas et sous le chapeau, avec sa colonne de feu
    c.shape(smooth([(-1.25, -2.7), (-0.62, -1.6), (-0.60, up - 1.3), (-1.10, up - 0.5), (1.10, up - 0.5), (0.60, up - 1.3), (0.62, -1.6), (1.25, -2.7)], closed=True, per=3), ink="mark", fill="core", line=0.13)
    c.plate(smooth([(-0.30, -2.4), (-0.22, up - 1.0), (0.22, up - 1.0), (0.30, -2.4)], closed=True, per=2), "over", FIRE)
    # Chapeau
    r = wide * 0.46
    cap = [(-wide + r, up, r), (wide - r, up, r), (-wide * 0.42, up + 0.55, r * 1.16), (wide * 0.42, up + 0.55, r * 1.16), (0, up + 0.86, r * 1.10), (0, up, r * 0.95)]
    cloud(c, cap, ink="over", fill="top")
    for u, v, turn in ((-wide * 0.46, up + 0.42, 0.5), (wide * 0.30, up + 0.66, 0.1), (wide * 0.66, up + 0.02, -0.4), (-wide * 0.10, up - 0.12, 0.2)):
        curl = [(u + 0.42 * math.cos(turn + math.pi * k / 5), v + 0.34 * math.sin(turn + math.pi * k / 5)) for k in range(6)]
        c.stroke(curl, 0.10, "peak", per=2)


# Il se défait : des bouffées qui s'écartent, puis quelques restes
def blast5(c):
    cloud(c, [(-2.4, -2.7, 0.56), (-1.5, -2.8, 0.48), (1.6, -2.8, 0.50), (2.5, -2.7, 0.56)])
    cloud(c, [(-0.2, -1.4, 0.50), (0.2, -0.6, 0.56)], ink="mark", fill="core")
    cloud(c, [(-2.3, 1.5, 0.92), (-1.5, 2.2, 0.80), (2.2, 1.4, 0.96), (1.5, 2.2, 0.84), (0.0, 2.6, 0.72), (-0.4, 1.1, 0.62), (0.5, 1.2, 0.58)], ink="over", fill="top")


# Les derniers restes
def blast6(c):
    cloud(c, [(-2.6, 2.0, 0.50), (-2.1, 2.3, 0.40), (2.5, 1.9, 0.52), (2.0, 2.4, 0.42), (0.1, 3.0, 0.40), (-2.9, -2.7, 0.36), (2.9, -2.7, 0.36), (0.0, -0.2, 0.34)])


# Lettres du titre, en traits, dans un cadre de 1 de haut et de la largeur donnée
LETTERS = {
    "T": (0.62, [[(0.0, 0.92), (0.62, 0.92)], [(0.31, 0.92), (0.31, 0.0)]]),
    "R": (0.62, [[(0.09, 0.0), (0.09, 0.92), (0.40, 0.92), (0.54, 0.80), (0.54, 0.62), (0.40, 0.50), (0.09, 0.50)], [(0.32, 0.50), (0.58, 0.0)]]),
    "U": (0.64, [[(0.09, 1.0), (0.09, 0.26), (0.20, 0.09), (0.44, 0.09), (0.55, 0.26), (0.55, 1.0)]]),
    "H": (0.64, [[(0.09, 1.0), (0.09, 0.0)], [(0.55, 1.0), (0.55, 0.0)], [(0.09, 0.50), (0.55, 0.50)]]),
    "N": (0.70, [[(0.09, 0.0), (0.09, 1.0)], [(0.12, 0.92), (0.58, 0.08)], [(0.61, 0.0), (0.61, 1.0)]]),
    "K": (0.64, [[(0.09, 1.0), (0.09, 0.0)], [(0.56, 1.0), (0.12, 0.46)], [(0.24, 0.58), (0.60, 0.0)]]),
    "E": (0.56, [[(0.54, 0.92), (0.09, 0.92), (0.09, 0.08), (0.54, 0.08)], [(0.09, 0.50), (0.46, 0.50)]]),
    " ": (0.40, []),
}
TITLE, TITLE_H, TITLE_GAP = "TRUTH NUKE", 1.05, 0.16


# Titre doré sur un bandeau noir, peint face par face : il se lit à l'endroit des deux côtés, comme les bougies « 29 ».
def title(c):
    total = sum(LETTERS[letter][0] for letter in TITLE) * TITLE_H + TITLE_GAP * (len(TITLE) - 1)
    c.mass(rounded(0, 0, total + 0.60, TITLE_H + 0.56, 0.22))
    for side in (1, -1):
        u = -total / 2
        for letter in TITLE:
            width, strokes = LETTERS[letter]
            for points in strokes:
                c.stroke([(side * (u + x * TITLE_H), (y - 0.5) * TITLE_H) for x, y in points], 0.24, "mark", GOLD, per=1, side=side)
            u += width * TITLE_H + TITLE_GAP


DRAWN = {
    "NukeBomb": bomb, "Blast1": blast1, "Blast2": blast2, "Blast3": lambda c: mushroom(c, 0.5, 2.3, 2.0), "Blast4": lambda c: mushroom(c, 1.55, 3.0, 2.75),
    "Blast5": blast5, "Blast6": blast6, "NukeTitle": title,
}
# Titre : son milieu au-dessus du centre de l'explosion, et les images où il se montre (première, dernière)
TITLE_AT, TITLE_SHOWN = 4.75, (7, 44)
# Explosion : (images, dessin). Seul le rendu dure : le coup, lui, touche au premier tick
BLAST = ((3, "Blast1"), (4, "Blast2"), (6, "Blast3"), (16, "Blast4"), (9, "Blast5"), (7, "Blast6"))


# Cette méthode permet de construire les objets lorsqu'on fabrique le modèle ou qu'on les rend : une pièce par dessin.
def build(collection, atlas, materials):
    objects = {}
    for name, drawing in DRAWN.items():
        part = Sheet(atlas, name, (0, 0, 0))
        drawing(Canvas(part, (0, 0)))
        objects[name] = part.build(materials, collection)
        objects[name].visible_shadow = False
    return objects
