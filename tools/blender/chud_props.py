# Les accessoires des coups du Chud, au trait, chacun d'une seule pièce attachée à la racine. Noir et blanc, plus une seule
# couleur quand elle sert à les reconnaître. Chaque dessin a sa propre origine (la prise en main, le plus souvent) ; les pistes
# la placent (chud_rig.py, « grip »). Règles : docs/characters.md, « Accessoires des coups ».
import math

from lineart import disc, grow, limb, ribbon, smooth

# Demi-épaisseurs des feuilles : devant le buste, derrière la tête (le visage reste dégagé), la jambe proche et les bras (les
# mains tiennent l'objet)
LAYERS = {"rim": 0.040, "ink": 0.045, "fill": 0.052, "mark": 0.059, "core": 0.066, "over": 0.073, "top": 0.080, "peak": 0.087}

# Devant les deux bras : ce qui remplace les avant-bras (bras croisés)
FRONT = {"rim": 0.268, "ink": 0.272, "fill": 0.279, "mark": 0.286, "core": 0.293, "over": 0.300, "top": 0.307, "peak": 0.314}

LINE, RIM = 0.095, 0.050


class Canvas:
    """Une pièce dessinée autour de son origine : u vers l'avant, v vers le haut."""

    # Cette méthode permet de dessiner autour de l'origine lorsque la pièce est accrochée ailleurs (`base` : son pivot).
    def __init__(self, part, base, layers=LAYERS):
        self.part, self.base, self.layers = part, base, layers

    # Cette méthode permet de continuer la même pièce sur d'autres feuilles (tête, mains par-dessus le corps).
    def over(self, layers):
        return Canvas(self.part, self.base, layers)

    # Cette méthode permet de placer des points du dessin dans le repère de la pièce.
    def at(self, points):
        return [(self.base[0] + u, self.base[1] + v) for u, v in points]

    # Cette méthode permet de poser une feuille ; `side` (1 droite, -1 gauche) ne la montre que d'un côté.
    def plate(self, points, layer, color, side=0):
        half = self.layers[layer]
        x = self.part.pivot.x
        span = tuple(sorted((x + side * half, x + side * (half - 0.006)))) if side else None
        self.part.plate(self.at(points), half, color, span=span)

    # Cette méthode permet de poser une forme cernée de noir : contour, puis remplissage.
    def shape(self, points, color="paper", ink="ink", fill="fill", line=LINE):
        self.plate(grow(points, line * 0.5), ink, "ink")
        self.plate(grow(points, -line * 0.5), fill, color)

    # Cette méthode permet de poser une masse noire cernée d'un filet blanc, qui la détache d'un fond sombre.
    def mass(self, points, ink="ink"):
        self.plate(grow(points, RIM), "rim", "rim")
        self.plate(points, ink, "ink")

    # Cette méthode permet de tracer un trait arrondi le long d'une ligne.
    def stroke(self, line, width, layer="mark", color="ink", seed=0.0, per=4, side=0):
        self.plate(ribbon(smooth(line, per=per), width, seed), layer, color, side)


# Cette méthode permet d'obtenir un rectangle aux coins arrondis, donné par son centre et ses côtés.
def rounded(u, v, width, height, radius, steps=3):
    points = []
    for cu, cv, start in ((1, 1, 0), (-1, 1, 90), (-1, -1, 180), (1, -1, 270)):
        for i in range(steps + 1):
            a = math.radians(start + 90 * i / steps)
            points.append((u + cu * (width / 2 - radius) + radius * math.cos(a), v + cv * (height / 2 - radius) + radius * math.sin(a)))
    return points


# Cette méthode permet de faire tourner et glisser des points lorsqu'un détail est penché dans son dessin.
def moved(points, u, v, turn=0):
    c, s = math.cos(math.radians(turn)), math.sin(math.radians(turn))
    return [(u + x * c - y * s, v + x * s + y * c) for x, y in points]


# Cette méthode permet de dessiner une flèche de courbe boursière, d'un seul contour à angles vifs : `path` va du départ à la
# base de la pointe, `width` est l'épaisseur du trait, `head` la largeur et la longueur de la pointe.
def curve_arrow(path, width, head):
    n = len(path)
    ways = []
    for a, b in zip(path, path[1:]):
        length = math.hypot(b[0] - a[0], b[1] - a[1])
        ways.append(((b[0] - a[0]) / length, (b[1] - a[1]) / length))
    left, right = [], []
    for i, (u, v) in enumerate(path):
        before, after = ways[max(i - 1, 0)], ways[min(i, n - 2)]
        nu, nv = -(before[1] + after[1]), before[0] + after[0]
        size = math.hypot(nu, nv)
        nu, nv = nu / size, nv / size
        # Angle vif : le décalage s'allonge avec la cassure, borné pour qu'une pointe ne parte pas au loin
        reach = width / 2 / max(nu * -after[1] + nv * after[0], 0.55)
        left.append((u + nu * reach, v + nv * reach))
        right.append((u - nu * reach, v - nv * reach))
    (u, v), (du, dv) = path[-1], ways[-1]
    wide, long = head
    return left + [(u - dv * wide / 2, v + du * wide / 2), (u + du * long, v + dv * long), (u + dv * wide / 2, v - du * wide / 2)] + right[::-1]


# Cette méthode permet de tracer un fil épais : noir, cerné de blanc.
def cord(c, line, width=0.19):
    line = smooth(line, per=5)
    c.plate(ribbon(line, width + 2 * RIM, 0, 0), "rim", "rim")
    c.plate(ribbon(line, width, 0, 0.05), "ink", "ink")


# Souris vue de dessus : les boutons vers la main (origine), le dos en avant ; le fil part de la main et pend.
def mouse(c):
    body = smooth([(0.10, 0.0), (0.18, 0.54), (0.64, 0.78), (1.24, 0.82), (1.80, 0.58), (2.04, 0.0), (1.80, -0.58), (1.24, -0.82), (0.64, -0.78), (0.18, -0.54)], closed=True, per=3)
    c.shape(body, line=0.115)
    c.stroke([(0.88, 0.78), (0.98, 0.0), (0.88, -0.78)], 0.085)
    c.stroke([(0.18, 0.0), (0.54, 0.0), (0.94, 0.0)], 0.085)
    c.plate(rounded(0.56, 0.0, 0.42, 0.26, 0.11, 2), "core", "ink")


# Le fil de cette souris et sa prise, pièce à part : il pend de la main (origine) quelle que soit la bascule de la souris.
def mouse_cord(c):
    cord(c, [(0.10, 0.0), (-0.02, -0.40), (0.40, -0.74), (0.84, -0.80), (1.00, -1.14), (0.76, -1.40)], 0.15)
    c.shape(moved(rounded(0, 0, 0.36, 0.44, 0.05, 1), 0.66, -1.56, -34), line=0.09)
    c.shape(moved(rounded(0, 0, 0.22, 0.20, 0.03, 1), 0.48, -1.82, -34), line=0.08)


# Clavier vu de dessus, tenu par un petit côté (origine) : quatre rangées de touches décalées, une barre d'espace.
KEYBOARD_W, KEYBOARD_H = 3.55, 1.72


# Cette méthode permet de dessiner le clavier : boîtier, fond noir, touches blanches.
def keyboard(c):
    c.stroke([(0.10, 0.0), (-0.34, 0.10), (-0.52, -0.30), (-0.88, -0.24)], 0.12, "ink")
    c.shape(rounded(KEYBOARD_W / 2, 0, KEYBOARD_W, KEYBOARD_H, 0.16), line=0.11)
    c.plate(rounded(KEYBOARD_W / 2, 0, KEYBOARD_W - 0.30, KEYBOARD_H - 0.30, 0.08, 1), "mark", "ink")
    left, right, gap = 0.21, KEYBOARD_W - 0.21, 0.07
    rows = ((1, 1, 1, 1, 1, 1, 1, 1.4), (1.4, 1, 1, 1, 1, 1, 1, 1), (1.7, 1, 1, 1, 1, 1, 1.7), (1.2, 1, 4.2, 1, 1.2))
    height = (KEYBOARD_H - 0.42 - 3 * gap) / 4
    for r, row in enumerate(rows):
        unit = (right - left - gap * (len(row) - 1)) / sum(row)
        u, top = left, KEYBOARD_H / 2 - 0.21 - r * (height + gap)
        for width in row:
            c.plate([(u, top - height), (u + unit * width, top - height), (u + unit * width, top), (u, top)], "core", "paper")
            u += unit * width + gap


# Touches arrachées, dans le repère du clavier : chacune avec son dessus en relief.
def keys(c):
    for u, v, size, turn in ((3.30, 1.24, 0.46, 24), (2.36, 1.30, 0.40, -16), (3.98, 0.62, 0.40, 40), (3.92, -0.52, 0.44, -28), (2.90, -1.22, 0.42, 12)):
        c.shape(moved(rounded(0, 0, size, size, 0.07, 1), u, v, turn), line=0.09)
        c.plate(moved(rounded(0, 0.03, size * 0.42, size * 0.42, 0.04, 1), u, v, turn), "mark", "ink")


# Écran plat sur son pied, tenu par le pied (origine : milieu du socle).
def screen(c):
    c.mass([(-0.13, 0.06), (0.13, 0.06), (0.13, 1.30), (-0.13, 1.30)])
    c.shape(rounded(0, 0.06, 1.30, 0.22, 0.09, 2))
    c.mass(rounded(0, 2.32, 3.36, 2.20, 0.14))
    c.plate(rounded(0, 2.40, 3.02, 1.74, 0.06, 1), "fill", "screen")
    c.plate([(-1.20, 1.78), (-0.74, 1.78), (0.10, 3.02), (-0.36, 3.02)], "mark", "paper")
    c.plate([(-0.50, 1.78), (-0.32, 1.78), (0.52, 3.02), (0.34, 3.02)], "mark", "paper")


# Fil de souris fouetté : de la main (origine) à la souris vue de profil, qui rase le sol à `FLOOR` sous la main.
FLOOR = -0.86


# Cette méthode permet de dessiner une souris de profil, posée à plat : dos rond, bouton, molette.
def side_mouse(c, u, v, size=1.0, turn=0):
    outline = smooth([(-0.92, 0.02), (-0.90, 0.40), (-0.52, 0.84), (0.06, 0.98), (0.62, 0.72), (0.98, 0.26), (1.00, 0.02)], per=3)
    place = lambda points: moved([(x * size, y * size) for x, y in points], u, v, turn)
    c.shape(place(outline), line=0.115)
    c.stroke(place([(-0.88, 0.22), (0.0, 0.26), (0.94, 0.20)]), 0.07)
    c.stroke(place([(-0.12, 0.94), (-0.02, 0.60), (-0.10, 0.28)]), 0.075)
    c.plate(place(rounded(-0.44, 0.86, 0.34, 0.26, 0.11, 2)), "core", "ink")


# Cette méthode permet de dessiner le fouet à l'impact : le fil ondule jusqu'à la souris.
def whip(c):
    cord(c, [(-0.10, 0.0), (0.12, 0.46), (0.44, 0.44), (0.48, -0.30), (0.66, -0.62), (0.88, -0.34), (0.94, 0.36), (1.20, 0.48), (1.40, 0.10), (1.38, -0.50), (1.70, -0.60)])
    side_mouse(c, 2.24, FLOOR + 0.06, 1.06)


# Le même fil, armé : il part derrière lui, la souris au bout.
def whip_back(c):
    cord(c, [(0.10, 0.0), (-0.30, 0.46), (-0.86, 0.60), (-1.30, 0.20), (-1.66, -0.26), (-2.06, -0.14)])
    side_mouse(c, -2.72, -0.36, 0.86, 14)


# Le même fil, mou : il retombe en tas devant lui.
def whip_slack(c):
    cord(c, [(-0.06, 0.06), (0.10, -0.42), (0.40, FLOOR + 0.30), (0.84, FLOOR + 0.12), (1.10, FLOOR + 0.40), (0.82, FLOOR + 0.54), (0.74, FLOOR + 0.16), (1.40, FLOOR + 0.12), (1.80, FLOOR + 0.20)])
    side_mouse(c, 2.36, FLOOR + 0.06, 0.86)


# Chaise de bureau à roulettes (origine : milieu du dessus de l'assise) : dossier, accoudoir, vérin, étoile, roulettes.
def chair(c):
    c.shape([(-0.10, -0.24), (0.14, -0.24), (0.14, -1.02), (-0.10, -1.02)])
    c.mass(smooth([(-1.22, -1.36), (-1.18, -1.20), (-0.16, -0.94), (0.20, -0.94), (1.22, -1.20), (1.26, -1.36), (0.24, -1.16), (-0.20, -1.16)], closed=True, per=1))
    for u in (-1.14, 0.02, 1.18):
        c.shape(disc((u, -1.52), 0.19, 12), ink="mark", fill="core", line=0.10)
    # Dossier : montant et coussin, un peu incliné
    c.stroke([(-0.70, -0.20), (-1.14, -0.12), (-1.22, 0.40)], 0.16, "ink")
    c.shape(smooth([(-1.12, 0.26), (-0.98, 0.34), (-1.08, 1.30), (-1.22, 2.10), (-1.40, 2.20), (-1.56, 2.06), (-1.48, 1.20), (-1.32, 0.34)], closed=True, per=2))
    c.shape(rounded(0, -0.16, 2.30, 0.34, 0.14))
    c.stroke([(0.36, -0.10), (0.40, 0.42)], 0.13, "ink", per=1)
    c.mass(rounded(0.10, 0.50, 1.10, 0.17, 0.07, 2))


# Courbe verte portée pendant la charge, un dessin par palier (origine : la prise, en bas).
RISES = (
    ([(0.0, 0.0), (0.42, 0.50), (0.20, 0.72), (0.52, 1.06)], 0.30, (0.84, 0.56)),
    ([(0.0, 0.0), (0.52, 0.72), (0.16, 0.98), (0.70, 1.66)], 0.38, (1.06, 0.70)),
    ([(0.0, 0.0), (0.60, 0.84), (0.14, 1.12), (0.80, 1.96), (0.36, 2.22), (0.72, 2.70)], 0.44, (1.26, 0.82)),
    ([(0.0, 0.0), (0.70, 0.98), (0.12, 1.28), (0.94, 2.26), (0.38, 2.56), (0.88, 3.24)], 0.54, (1.54, 1.00)),
)
# À l'impact (origine : la prise), sans charge puis à partir du palier 3
SURGE = ([(0.0, 0.0), (0.88, 1.86), (-0.72, 1.72), (0.12, 3.36)], 1.34, (3.10, 1.72))
SURGE_FULL = ([(0.0, 0.0), (0.96, 2.02), (-0.80, 1.86), (0.16, 3.70)], 1.48, (3.50, 1.94))


# Courbe rouge portée sur le dos pendant la charge (origine : la prise, au départ de la courbe, qui tombe derrière lui).
FALLS = tuple(([(-u, -v) for u, v in path], width, head) for path, width, head in RISES)
# À l'impact (origine : la prise) : elle plonge, rebondit et s'écrase au ras du sol, devant ; en miroir, derrière
CRASH = ([(-0.10, 0.06), (0.42, 0.42), (0.82, -0.78), (1.42, -0.40), (1.98, -0.78)], 0.92, (1.70, 1.00))
CRASH_FULL = ([(-0.16, 0.14), (0.42, 0.86), (0.90, -0.58), (1.50, -0.12), (2.08, -0.52)], 1.00, (1.96, 1.12))


# Cette méthode permet de dessiner une courbe boursière en flèche, cernée de noir.
def arrow(c, shape, color, flip=1):
    path, width, head = shape
    points = curve_arrow(path, width, head)
    c.shape([(u * flip, v) for u, v in points], color, line=0.13)


# Écran cathodique vu de trois quarts, l'écran tourné vers l'arrière (origine : le fond du tube, contre ses mains).
def tube_screen(c):
    c.shape([(-0.98, 1.16), (-0.10, 0.70), (0.0, 0.56), (0.0, -0.46), (-0.10, -0.62), (-0.98, -1.10)], line=0.11)
    for v in (0.34, 0.08, -0.18):
        c.stroke([(-0.66, v * 1.5 + 0.02), (-0.20, v)], 0.07, per=1)
    c.shape(rounded(-1.98, 0.02, 2.36, 2.62, 0.20), ink="mark", fill="core", line=0.12)
    c.plate(rounded(-1.98, 0.22, 1.88, 1.72, 0.34), "over", "ink")
    c.stroke([(-2.62, 0.44), (-2.56, 0.74), (-2.28, 0.84)], 0.12, "top", "paper")
    for u in (-1.32, -1.02):
        c.plate(disc((u, -1.02), 0.10, 10), "over", "ink")
    c.plate(rounded(-2.44, -1.02, 0.80, 0.11, 0.05, 1), "over", "ink")


# Tracé des chiffres des bougies, dans un cadre de 1 de haut (origine : milieu du bas).
DIGITS = {
    "2": [(-0.22, 0.70), (-0.12, 0.90), (0.10, 0.92), (0.24, 0.72), (0.12, 0.48), (-0.20, 0.12), (-0.20, 0.10), (0.26, 0.10)],
    "9": [(0.22, 0.66), (0.10, 0.46), (-0.12, 0.48), (-0.22, 0.70), (-0.10, 0.90), (0.12, 0.90), (0.23, 0.68), (0.20, 0.34), (0.02, 0.08)],
}


# Gâteau d'anniversaire (origine : milieu du dessous du plat) et ses deux bougies en plaques, chacune avec sa flamme. Les
# chiffres sont peints par face : « 29 » se lit de gauche à droite dans les deux sens du regard.
def cake(c):
    c.shape(rounded(0, 0.12, 3.50, 0.24, 0.10, 2))
    for width, low, high in ((2.90, 0.24, 1.18), (1.96, 1.18, 1.86)):
        c.shape(rounded(0, (low + high) / 2, width, high - low, 0.10, 2), line=0.11)
        # Glaçage : une masse noire dont le bas coule
        half, drips = width / 2 - 0.05, round(width / 0.42)
        edge = [(-half + 2 * half * i / (2 * drips), high - (0.20 if i % 2 else 0.40)) for i in range(2 * drips + 1)]
        c.plate(smooth(edge, per=2) + [(half, high - 0.05), (-half, high - 0.05)], "mark", "ink")
    for place, digits in ((-0.44, "29"), (0.44, "92")):
        c.shape(rounded(place, 2.36, 0.78, 1.04, 0.12, 2), line=0.09)
        for side, digit in zip((1, -1), digits):
            # Vue de la gauche, la feuille est en miroir : le tracé l'est aussi, et le chiffre change de bougie
            c.stroke([(place + side * u * 0.92, 1.92 + v * 0.88) for u, v in DIGITS[digit]], 0.135, "mark", side=side)
        c.stroke([(place, 2.86), (place, 3.02)], 0.08, "ink", per=1)
        flame = [(place, 2.96), (place - 0.20, 3.12), (place - 0.15, 3.34), (place + 0.02, 3.62), (place + 0.17, 3.32), (place + 0.19, 3.12)]
        c.shape(smooth(flame, closed=True, per=2), "orange", line=0.08)


# Bloc de charbon (origine : son centre) : masse noire à facettes, arêtes blanches.
def coal(c):
    rim = [(-1.42, -0.30), (-1.18, 0.56), (-0.62, 1.12), (0.20, 1.24), (0.92, 0.98), (1.40, 0.34), (1.34, -0.52), (0.86, -1.18), (0.06, -1.36), (-0.82, -1.16)]
    c.mass(rim)
    middle, low = (0.10, 0.30), (-0.18, -0.62)
    for a, b in ((rim[2], middle), (rim[4], middle), (middle, low), (rim[0], low), (low, rim[7]), (middle, rim[6])):
        far = 0.90
        c.stroke([(b[0] + (a[0] - b[0]) * far, b[1] + (a[1] - b[1]) * far), (a[0] + (b[0] - a[0]) * 0.96, a[1] + (b[1] - a[1]) * 0.96)] if b in (middle, low) else [a, (a[0] + (b[0] - a[0]) * far, a[1] + (b[1] - a[1]) * far)], 0.065, "fill", "paper", per=1)
    c.plate([(-0.86, 0.42), (-0.52, 0.78), (-0.44, 0.44)], "mark", "paper")
    c.plate([(0.62, -0.62), (0.94, -0.44), (0.80, -0.84)], "mark", "paper")


# Traits de vitesse, derrière la chaise lancée (origine : au niveau de ses pieds, vers l'arrière).
def speed(c):
    for u, v, length in ((-0.30, 0.62, 1.30), (0.0, 0.10, 1.90), (-0.20, -0.44, 1.10), (-0.10, -1.10, 1.50)):
        cord(c, [(u, v), (u - length / 2, v), (u - length, v)], 0.10)


# --- Spéciaux ---------------------------------------------------------------------------------------------------------------

# Bout de la mèche de la bombe, dans son dessin
FUSE = (-0.14, 1.00)


# Cette méthode permet de dessiner la bombe, pointe vers l'avant : ogive, bande, ailettes, et sa mèche, allumée si `lit`.
def bomb(c, lit=False):
    c.stroke([(0.06, 0.30), (0.10, 0.60), (-0.12, 0.76), FUSE], 0.13, "ink")
    c.shape([(-0.62, 0.20), (-1.04, 0.46), (-1.16, 0.46), (-1.00, 0.0), (-1.16, -0.46), (-1.04, -0.46), (-0.62, -0.20)], line=0.09)
    c.mass(rounded(-1.08, 0, 0.16, 1.00, 0.05, 1), ink="mark")
    c.shape(smooth([(-0.74, 0.16), (-0.40, 0.34), (0.10, 0.41), (0.56, 0.35), (0.90, 0.16), (1.00, 0.0), (0.90, -0.16), (0.56, -0.35), (0.10, -0.41), (-0.40, -0.34), (-0.74, -0.16)], closed=True, per=3), ink="core", fill="over", line=0.10)
    c.plate(smooth([(0.60, 0.29), (0.84, 0.17), (0.94, 0.0), (0.84, -0.17), (0.60, -0.29), (0.66, 0.0)], closed=True, per=2), "top", "ink")
    c.plate([(-0.24, 0.33), (-0.10, 0.35), (-0.10, -0.35), (-0.24, -0.33)], "top", "ink")
    c.stroke([(0.06, 0.20), (0.36, 0.20)], 0.06, "top", per=1)
    if lit:
        spark(c, *FUSE)


# Cette méthode permet de dessiner l'étincelle de la mèche, une étoile jaune et orange.
def spark(c, u=0.0, v=0.0):
    star = [(u + r * math.cos(math.pi * k / 7), v + r * math.sin(math.pi * k / 7)) for k in range(14) for r in (0.38 if k % 2 == 0 else 0.17,)]
    c.shape(star, "orange", ink="mark", fill="core", line=0.08)
    c.plate(disc((u, v), 0.13, 8), "over", "yellow")


# Halo doré, un simple disque derrière la tête (origine : son centre).
def halo(c):
    c.shape(disc((0, 0), 1.72, 44), "gold", line=0.10)
    c.plate(disc((0, 0), 1.44, 44), "mark", "ink")
    c.plate(disc((0, 0), 1.38, 44), "core", "gold")


# Bras croisés, vus de profil : deux avant-bras l'un sur l'autre en travers de la poitrine, une main qui dépasse de chaque côté
# (origine : le milieu du croisement).
def folded(c):
    c.shape(limb((0.50, 0.20), 0.17, (0.36, 0.34), 0.15), line=0.085)
    c.shape(limb((-0.46, -0.16), 0.20, (0.44, 0.16), 0.17), ink="mark", fill="core", line=0.085)
    c.shape(limb((0.52, -0.18), 0.20, (-0.36, 0.14), 0.17), ink="over", fill="top", line=0.085)
    hand = smooth([(-0.24, 0.30), (-0.44, 0.36), (-0.62, 0.28), (-0.62, 0.10), (-0.44, 0.0), (-0.26, 0.02)], closed=True, per=2)
    c.shape(hand, ink="over", fill="top", line=0.085)
    c.stroke([(-0.60, 0.18), (-0.44, 0.18)], 0.05, "peak", per=1)


# Main géante (origine : le poignet). `out` : l'index est parti ; sinon il est retenu par le pouce, prêt à claquer.
def giant_hand(c, out):
    if out:
        c.shape(limb((0.80, 0.24), 0.29, (2.20, 0.42), 0.25), line=0.11)
    palm = smooth([(-0.10, -0.24), (0.10, -0.66), (0.66, -0.80), (1.12, -0.56), (1.24, 0.0), (1.10, 0.52), (0.60, 0.70), (0.12, 0.54), (-0.10, 0.22)], closed=True, per=3)
    c.shape(palm, ink="ink" if not out else "mark", fill="fill" if not out else "core", line=0.11)
    layer = "over" if out else "mark"
    for v in (-0.36, -0.06):
        c.stroke([(1.16, v), (0.86, v - 0.02), (0.66, v + 0.02)], 0.075, layer)
    if out:
        c.stroke([(0.30, 0.40), (0.62, 0.22), (0.70, -0.06)], 0.075, layer)
        for a in (-24, 6, 36):
            s = [(2.62 * math.cos(math.radians(a * 0.5 + 10)), 0.42 + 2.62 * math.sin(math.radians(a * 0.5 + 2)) * 0.8)]
            c.stroke([s[0], (s[0][0] + 0.44 * math.cos(math.radians(a)), s[0][1] + 0.44 * math.sin(math.radians(a)))], 0.09, "ink", per=1)
    else:
        # Index replié en arc, le bout coincé sous le pouce
        c.shape(limb((0.92, 0.50), 0.27, (1.56, 0.62), 0.25), ink="mark", fill="core", line=0.10)
        c.shape(limb((1.56, 0.62), 0.25, (1.40, 0.10), 0.22), ink="mark", fill="core", line=0.10)
        c.shape(limb((0.52, -0.06), 0.24, (1.22, 0.02), 0.22), ink="over", fill="top", line=0.10)


# --- Canne à pêche ----------------------------------------------------------------------------------------------------------

# Cette méthode permet de dessiner une canne le long d'une courbe (origine : la poignée) : liège, moulinet, scion effilé.
def rod(c, line):
    line = smooth(line, per=5)
    c.plate(ribbon(line, [0.30, 0.24, 0.18, 0.15], 0, 0), "rim", "rim")
    c.plate(ribbon(line, [0.19, 0.14, 0.09, 0.06], 0, 0.03), "ink", "ink")
    c.shape(rounded(-0.02, 0.0, 0.86, 0.26, 0.10, 2), line=0.08)
    c.shape(disc((0.56, -0.24), 0.25, 14), ink="mark", fill="core", line=0.09)
    c.plate(disc((0.56, -0.24), 0.07, 8), "over", "ink")
    c.stroke([(0.56, -0.24), (0.74, -0.44)], 0.08, "over", per=1)


# Bout de la canne droite et de la canne pliée, dans leur repère : le fil part de là
TIP, BENT_TIP = (2.62, 0.0), (2.02, -0.98)
# Longueur du fil tendu vers la proie
TAUT = 1.30


# Cette méthode permet de tracer le fil et son hameçon (origine : le bout de la canne) ; `hook` : la courbure de l'hameçon.
def line_to(c, line, size=0.34, hook=True):
    c.stroke(line, 0.075, "ink", per=5)
    if hook:
        u, v = line[-1]
        bend = [(u, v), (u, v - size), (u - size * 0.32, v - size * 1.45), (u - size * 0.90, v - size * 1.30), (u - size * 1.0, v - size * 0.72)]
        c.plate(ribbon(smooth(bend, per=4), 0.22, 0, 0), "rim", "rim")
        c.stroke(bend, 0.12, "ink")
        c.plate([(u - size * 1.0 - 0.13, v - size * 0.80), (u - size * 1.0 + 0.13, v - size * 0.80), (u - size * 1.0 + 0.02, v - size * 0.36)], "ink", "ink")


# Pièce -> dessin. Toutes attachées à la racine.
DRAWN = {
    "Mouse": mouse,
    "MouseCord": mouse_cord,
    "Keyboard": keyboard,
    "Keys": keys,
    "Screen": screen,
    "Whip": whip,
    "WhipBack": whip_back,
    "WhipSlack": whip_slack,
    "Chair": chair,
    **{f"Rise{level}": (lambda c, shape=shape: arrow(c, shape, "green")) for level, shape in zip("ABCD", RISES)},
    "Surge": lambda c: arrow(c, SURGE, "green"),
    "SurgeFull": lambda c: arrow(c, SURGE_FULL, "green"),
    **{f"Drop{level}": (lambda c, shape=shape: arrow(c, shape, "red")) for level, shape in zip("ABCD", FALLS)},
    "Crash": lambda c: arrow(c, CRASH, "red"),
    "CrashFull": lambda c: arrow(c, CRASH_FULL, "red"),
    "CrashBack": lambda c: arrow(c, CRASH, "red", -1),
    "CrashBackFull": lambda c: arrow(c, CRASH_FULL, "red", -1),
    "Tube": tube_screen,
    "Cake": cake,
    "Coal": coal,
    "Speed": speed,
    "Halo": halo,
    "Folded": folded,
    "FlickReady": lambda c: giant_hand(c, False),
    "Flick": lambda c: giant_hand(c, True),
    "Rod": lambda c: rod(c, [(-0.40, 0.0), (0.60, 0.0), (1.60, 0.0), TIP]),
    "RodBent": lambda c: rod(c, [(-0.40, 0.0), (0.60, 0.02), (1.44, -0.22), (1.90, -0.62), BENT_TIP]),
    # Le fil : pendant, lancé, tendu vers la proie, envolé après une projection ; et le bout de fil qui tient la proie
    "LineHang": lambda c: line_to(c, [(0.0, 0.0), (0.05, -0.45), (0.0, -0.90)]),
    "LineCast": lambda c: line_to(c, [(0.0, 0.0), (0.46, -0.30), (0.62, -0.92), (0.56, -1.60)], 0.46),
    "LineTaut": lambda c: line_to(c, [(0.0, 0.0), (0.0, -TAUT / 2), (0.0, -TAUT)], 0.40),
    "LineFly": lambda c: line_to(c, [(0.0, 0.0), (0.50, 0.40), (1.10, 0.30), (1.60, 0.70)], 0.40),
    "LineUp": lambda c: line_to(c, [(0.0, 1.00), (0.02, 0.50), (0.0, 0.0)], 0.40),
}


# Cette méthode permet de dessiner un accessoire lorsque le modèle est construit. `base` : pivot de la pièce (avance, hauteur).
def draw(part, name, base):
    DRAWN[name](Canvas(part, base, FRONT if name == "Folded" else LAYERS))
