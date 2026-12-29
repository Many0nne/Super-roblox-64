# Les objets du Chud qui vivent sans lui : la bombe de la Truth Nuke en vol et son explosion, dessin par dessin, avec son
# lettrage. Aucun os du corps : chaque dessin est une pièce entière, autour de son centre (u vers l'avant, v vers le haut).
import math

from chud_props import Canvas, bomb
from lineart import Sheet, disc, ribbon, smooth

# Feuilles des objets : deux de plus que les accessoires, pour les volutes du chapeau
LAYERS = {name: 0.040 + 0.006 * i for i, name in enumerate(("rim", "ink", "fill", "mark", "core", "over", "top", "peak", "crest", "summit"))}
# Rayon de l'explosion du kit (studs) : le champignon le remplit
BLAST_R = 3.5
# Hauteur où leur centre est rendu dans le cadre des planches (chud_sprites.py)
LIFT = 2.0
FIRE, FLAME = "orange", "yellow"


# Cette méthode permet de dessiner un nuage d'un seul contour : les bulles (u, v, rayon) se fondent, le noir ne reste qu'autour.
def cloud(c, bubbles, color="paper", ink="ink", fill="fill", line=0.13):
    for u, v, r in bubbles:
        c.plate(disc((u, v), r, 18), ink, "ink")
    for u, v, r in bubbles:
        c.plate(disc((u, v), r - line, 18), fill, color)


# Éclair : une étoile qui remplit d'un coup le centre
def blast1(c):
    star = [(r * math.cos(math.pi * k / 11), r * math.sin(math.pi * k / 11)) for k in range(22) for r in ((2.6 if k % 4 == 0 else 2.1) if k % 2 == 0 else 1.30,)]
    c.shape(star, FIRE, line=0.13)
    c.plate([(u * 0.60, v * 0.60) for u, v in star], "mark", FLAME)


# Boule de feu qui gonfle, déjà un souffle au sol
def blast2(c):
    cloud(c, [(-1.62, -2.28, 0.66), (1.62, -2.28, 0.66), (-0.84, -2.50, 0.70), (0.84, -2.50, 0.70), (0, -2.60, 0.72)], FIRE)
    cloud(c, [(0, 0, 1.9), (-1.2, -0.6, 1.25), (1.2, -0.6, 1.25), (-0.8, 1.1, 1.2), (0.9, 1.0, 1.25)], FIRE, ink="mark", fill="core")
    for u, v, r in ((0.0, -0.3, 1.05), (-0.75, -0.75, 0.62), (0.80, -0.70, 0.64), (0.10, 0.62, 0.66)):
        c.plate(disc((u, v), r, 18), "over", FLAME)
    for curl in ([(-1.6, 0.5), (-1.2, 1.2), (-0.5, 1.5)], [(1.7, 0.4), (1.4, 1.2), (0.7, 1.6)]):
        c.stroke(curl, 0.09, "over")


# Cette méthode permet de tracer un anneau de choc autour du pied : une ellipse fine, dont l'avant passe devant le pied et
# l'arrière derrière.
def ring(c, v, wide, tall, back, front):
    for start, layers in ((0, back), (math.pi, front)):
        arc = [(wide * math.cos(start + math.pi * k / 12), v + tall * math.sin(start + math.pi * k / 12)) for k in range(13)]
        c.plate(ribbon(arc, 0.30, 0, 0), layers[0], "ink")
        # Le jaune s'arrête avant les bouts : le noir les ferme
        c.plate(ribbon(arc[1:-1], 0.13, 0, 0), layers[1], FLAME)


# Cette méthode permet de dessiner le champignon : `up` hauteur du chapeau, `wide` son demi-diamètre, `foot` la largeur du souffle.
def mushroom(c, up, wide, foot):
    neck = up - 0.55
    # Anneau, sa moitié arrière d'abord
    ring(c, -1.42 + up * 0.10, wide * 0.60, 0.24, ("rim", "ink"), ("top", "peak"))
    # Pied évasé, nervuré de jaune et de noir
    side = [(0.62, neck), (0.50, neck - 0.7), (0.56, -1.3), (0.92, -2.2), (1.64, -2.94)]
    stem = [(-u, v) for u, v in side] + [(u, v) for u, v in reversed(side)]
    c.shape(smooth(stem, per=2), FIRE, ink="mark", fill="core", line=0.13)
    # Les nervures s'arrêtent avant le bas du pied : le noir le ferme
    ribs = [*side[:-1], (1.44, -2.74)]
    for share in (-0.62, -0.20, 0.24, 0.66):
        c.stroke([(u * share, v - 0.06) for u, v in ribs], [0.16, 0.13, 0.15, 0.20, 0.10], "over", FLAME)
    for share in (-0.40, 0.02, 0.46):
        c.stroke([(u * share, v - 0.04) for u, v in ribs], 0.055, "over")
    # Souffle au sol
    count = 5
    cloud(c, [(-foot + 2 * foot * k / count, -2.50 - 0.10 * (k % 2), 0.54 - 0.05 * (k % 2)) for k in range(count + 1) if k not in (2, 3)], FIRE)
    # Chapeau : dessous jaune qui déborde, puis la masse orange
    r = wide * 0.46
    cloud(c, [(-wide + r * 1.10, up - 0.50, r * 0.70), (wide - r * 1.10, up - 0.50, r * 0.70), (-wide * 0.32, up - 0.72, r * 0.60), (wide * 0.32, up - 0.72, r * 0.60), (0, up - 0.66, r * 0.56)], FLAME, ink="over", fill="top", line=0.12)
    cap = [(-wide + r, up + 0.12, r * 0.94), (wide - r, up + 0.12, r * 0.94), (-wide * 0.42, up + 0.62, r * 1.10), (wide * 0.42, up + 0.62, r * 1.10), (0, up + 0.88, r * 1.08), (0, up + 0.16, r * 0.90)]
    cloud(c, cap, FIRE, ink="peak", fill="crest")
    for u, v, turn in ((-wide * 0.46, up + 0.56, 0.5), (wide * 0.30, up + 0.78, 0.1), (wide * 0.66, up + 0.16, -0.4), (-wide * 0.10, up + 0.06, 0.2)):
        curl = [(u + 0.42 * math.cos(turn + math.pi * k / 5), v + 0.34 * math.sin(turn + math.pi * k / 5)) for k in range(6)]
        c.stroke(curl, 0.09, "summit", per=2)
        c.stroke([(x * 0.98, y - 0.13) for x, y in curl[1:5]], 0.10, "summit", FLAME, per=2)


# Il se défait : des bouffées qui s'écartent, puis quelques restes
def blast5(c):
    cloud(c, [(-2.0, -2.2, 0.50), (-1.2, -2.6, 0.46), (1.3, -2.6, 0.48), (2.1, -2.1, 0.50)], FIRE)
    cloud(c, [(-0.2, -1.4, 0.50), (0.2, -0.6, 0.56)], FLAME, ink="mark", fill="core")
    cloud(c, [(-2.2, 1.3, 0.90), (-1.4, 2.1, 0.80), (2.1, 1.3, 0.94), (1.4, 2.1, 0.82), (0.0, 2.6, 0.72)], FIRE, ink="over", fill="top")
    cloud(c, [(-0.6, 1.1, 0.62), (0.7, 1.2, 0.58)], FLAME, ink="over", fill="top")


# Les derniers restes
def blast6(c):
    cloud(c, [(-2.4, 1.8, 0.50), (-1.9, 2.2, 0.40), (2.35, 1.7, 0.52), (1.85, 2.25, 0.42)], FIRE)
    cloud(c, [(0.1, 3.0, 0.40), (-2.2, -2.2, 0.36), (2.2, -2.2, 0.36), (0.0, -0.2, 0.34)], FLAME)


# Lettres du titre, en traits, dans un cadre de 1 de haut et de la largeur donnée
LETTERS = {
    "T": (0.62, [[(0.0, 0.92), (0.62, 0.92)], [(0.31, 0.92), (0.31, 0.0)]]),
    "R": (0.62, [[(0.09, 0.0), (0.09, 0.92), (0.40, 0.92), (0.54, 0.80), (0.54, 0.62), (0.40, 0.50), (0.09, 0.50)], [(0.32, 0.50), (0.58, 0.0)]]),
    "U": (0.64, [[(0.09, 1.0), (0.09, 0.26), (0.20, 0.09), (0.44, 0.09), (0.55, 0.26), (0.55, 1.0)]]),
    "H": (0.64, [[(0.09, 1.0), (0.09, 0.0)], [(0.55, 1.0), (0.55, 0.0)], [(0.09, 0.50), (0.55, 0.50)]]),
    "N": (0.70, [[(0.09, 0.0), (0.09, 1.0)], [(0.12, 0.92), (0.58, 0.08)], [(0.61, 0.0), (0.61, 1.0)]]),
    "K": (0.64, [[(0.09, 1.0), (0.09, 0.0)], [(0.56, 1.0), (0.12, 0.46)], [(0.24, 0.58), (0.60, 0.0)]]),
    "E": (0.56, [[(0.54, 0.92), (0.09, 0.92), (0.09, 0.08), (0.54, 0.08)], [(0.09, 0.50), (0.46, 0.50)]]),
    "!": (0.26, [[(0.13, 1.0), (0.13, 0.32)], [(0.13, 0.06), (0.13, 0.04)]]),
}
# Titre à la main, sur deux lignes : (lettre, hauteur, inclinaison en degrés, décalage vertical), pour que rien ne soit aligné
TITLE = (
    (("T", 1.30, 3, 0.04), ("R", 1.22, -5, -0.10), ("U", 1.16, 4, 0.02), ("T", 1.26, -4, 0.10), ("H", 1.18, 6, -0.04)),
    (("N", 1.24, -4, 0.06), ("U", 1.12, 5, -0.06), ("K", 1.24, -3, 0.04), ("E", 1.20, 4, -0.04), ("!", 1.32, -7, 0.10), ("!", 1.18, 5, 0.02)),
)
TITLE_GAP, TITLE_LINE = 0.22, 1.60


# Titre rouge au pinceau, sans fond, cerné d'un fin contour clair. Il est posé face à la caméra et ne se retourne jamais avec le
# lanceur : il se lit donc à l'endroit des deux côtés.
def title(c):
    for row, letters in enumerate(TITLE):
        total = sum(LETTERS[letter][0] * tall for letter, tall, _, _ in letters) + TITLE_GAP * (len(letters) - 1)
        u, base = -total / 2, (0.5 - row) * TITLE_LINE
        for k, (letter, tall, tilt, drop) in enumerate(letters):
            width, strokes = LETTERS[letter]
            cos, sin = math.cos(math.radians(tilt)), math.sin(math.radians(tilt))
            for points in strokes:
                line = []
                for x, y in points:
                    x, y = (x - width / 2) * tall, (y - 0.5) * tall
                    line.append((u + width * tall / 2 + x * cos - y * sin, base + drop + x * sin + y * cos))
                # Pinceau : la largeur varie le long du trait, le tremblé vient de `ribbon`
                brush = [0.24, 0.31, 0.25]
                c.plate(ribbon(smooth(line, per=2), [w + 0.17 for w in brush], k + row), "ink", "rim")
                c.plate(ribbon(smooth(line, per=2), brush, k + row, 0.20), "fill", "scarlet")
            u += width * tall + TITLE_GAP


DRAWN = {
    "NukeBomb": lambda c: bomb(c, True), "Blast1": blast1, "Blast2": blast2, "Blast3": lambda c: mushroom(c, 0.45, 2.3, 1.66), "Blast4": lambda c: mushroom(c, 1.05, 2.80, 1.74),
    "Blast5": blast5, "Blast6": blast6, "NukeTitle": title,
}
# Titre : son milieu au-dessus du centre de l'explosion, et les images où il se montre (première, dernière)
TITLE_AT, TITLE_SHOWN = 5.20, (7, 44)
# Explosion : (images, dessin). Seul le rendu dure : le coup, lui, touche au premier tick
BLAST = ((3, "Blast1"), (4, "Blast2"), (6, "Blast3"), (16, "Blast4"), (9, "Blast5"), (7, "Blast6"))


# Cette méthode permet de construire les objets lorsqu'on fabrique le modèle ou qu'on les rend : une pièce par dessin.
def build(collection, atlas, materials):
    objects = {}
    for name, drawing in DRAWN.items():
        part = Sheet(atlas, name, (0, 0, 0))
        drawing(Canvas(part, (0, 0), LAYERS))
        objects[name] = part.build(materials, collection)
        objects[name].visible_shadow = False
    return objects
