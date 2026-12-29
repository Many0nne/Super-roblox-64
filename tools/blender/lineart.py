# Dessin au trait en géométrie : aplats et traits découpés dans le plan de combat (y avant, z haut), très minces en x.
#
# Une pièce est une pile de feuilles centrées sur son plan : la plus épaisse est devant, des DEUX côtés. Une feuille noire
# mince sous une feuille claire un peu plus petite donne un contour ; deux pièces d'un même membre partagent les mêmes
# épaisseurs, donc leurs noirs restent sous leurs clairs et le contour ne s'interrompt pas à l'articulation.
import math

from mathutils import Vector

from lowpoly import Part


# Cette méthode permet d'obtenir un tremblé reproductible (-1 à 1) lorsqu'un trait doit avoir l'air tracé à la main.
def shake(i, seed):
    return 0.6 * math.sin(2.4 * i + seed) + 0.4 * math.sin(5.3 * i + 1.7 * seed)


# Cette méthode permet d'arrondir une suite de points (Catmull-Rom) lorsqu'une courbe est donnée par peu de points.
def smooth(points, closed=False, per=3):
    n = len(points)
    if per < 2 or n < 3:
        return list(points)
    result = []
    for i in range(n if closed else n - 1):
        if closed:
            a, b, c, d = (points[(i + k) % n] for k in (-1, 0, 1, 2))
        else:
            a, b, c, d = points[max(i - 1, 0)], points[i], points[i + 1], points[min(i + 2, n - 1)]
        for k in range(per):
            t = k / per
            result.append(tuple(0.5 * (2 * q + (r - p) * t + (2 * p - 5 * q + 4 * r - s) * t * t + (3 * q - p - 3 * r + s) * t**3) for p, q, r, s in zip(a, b, c, d)))
    return result if closed else result + [points[-1]]


# Cette méthode permet d'agrandir (positif) ou de rétrécir un contour fermé lorsqu'on passe du trait à son remplissage.
# `amount` est un nombre ou une fonction du rang du point.
def grow(points, amount):
    n = len(points)
    area = sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(points, points[1:] + points[:1]))
    turn = 1 if area > 0 else -1
    result = []
    for i in range(n):
        (ax, ay), (bx, by), (cx, cy) = points[i - 1], points[i], points[(i + 1) % n]
        u, v = Vector((bx - ax, by - ay)).normalized(), Vector((cx - bx, cy - by)).normalized()
        normal = Vector((u.y + v.y, -u.x - v.x)) * turn
        # Coin : le décalage suit la bissectrice, borné pour qu'une pointe ne parte pas au loin
        size = max(normal.length, 1.0)
        d = amount(i) if callable(amount) else amount
        normal = normal.normalized() * d * 2 / size
        result.append((bx + normal.x, by + normal.y))
    return result


# Cette méthode permet d'obtenir le contour d'un trait lorsqu'il suit une ligne : largeur par point ou unique, bouts
# arrondis, légère irrégularité.
def ribbon(line, width, seed=0, rough=0.14):
    n = len(line)
    given = width if isinstance(width, (list, tuple)) else [width, width]
    widths = []
    for i in range(n):
        t = i / (n - 1) * (len(given) - 1)
        k = min(int(t), len(given) - 2)
        widths.append(given[k] + (given[k + 1] - given[k]) * (t - k))
    left, right = [], []
    for i, p in enumerate(line):
        a, b = line[max(i - 1, 0)], line[min(i + 1, n - 1)]
        along = Vector((b[0] - a[0], b[1] - a[1])).normalized()
        half = widths[i] / 2 * (1 + rough * shake(i, seed))
        left.append((p[0] - along.y * half, p[1] + along.x * half))
        right.append((p[0] + along.y * half, p[1] - along.x * half))

    # Bout arrondi : deux points de plus au-delà du bout, du flanc gauche au droit
    def tip(p, q, w):
        along = Vector((p[0] - q[0], p[1] - q[1])).normalized() * w * 0.42
        across = Vector((-along.y, along.x)) * 0.62
        return [(p[0] + along.x * 0.75 + across.x * k, p[1] + along.y * 0.75 + across.y * k) for k in (1, -1)]

    return left + tip(line[-1], line[-2], widths[-1]) + right[::-1] + tip(line[0], line[1], widths[0])


# Cette méthode permet de tracer un membre (deux disques reliés) lorsqu'une pièce va d'une articulation à l'autre. Les
# disques restent exacts, pour que le trait se raccorde ; seuls les flancs portent le `bulge` (avant, arrière) et le tremblé.
def limb(p0, r0, p1, r1, inset=0.0, bulge=(0, 0), seed=0.0, rough=0.012, arc=7):
    a, b = Vector(p0), Vector(p1)
    down = (b - a).normalized()
    side = Vector((-down.y, down.x))
    points = []

    # Demi-disque autour d'une articulation, du flanc `start` vers l'autre
    def cap(center, radius, axis, start):
        for i in range(arc):
            angle = math.pi * i / (arc - 1)
            points.append(tuple(center + (start * math.cos(angle) + axis * math.sin(angle)) * (radius - inset)))

    # Flanc : deux points entre les articulations
    def flank(first, second, r_first, r_second, direction, extra, phase):
        for i, t in enumerate((0.34, 0.66)):
            radius = r_first + (r_second - r_first) * t + extra - inset
            # Le tremblé ne touche que le remplissage : c'est l'épaisseur du trait qui varie
            radius += rough * shake(i, seed + phase) if inset else 0
            points.append(tuple(first.lerp(second, t) + direction * radius))

    cap(a, r0, -down, side)
    flank(a, b, r0, r1, -side, bulge[1], 1)
    cap(b, r1, down, -side)
    flank(b, a, r1, r0, side, bulge[0], 4)
    return points


# Cette méthode permet d'obtenir un disque lorsqu'une articulation ou un jeton en a besoin.
def disc(center, radius, n=14, turn=0.0):
    return [(center[0] + radius * math.cos(turn + 2 * math.pi * i / n), center[1] + radius * math.sin(turn + 2 * math.pi * i / n)) for i in range(n)]


# Cette méthode permet de retirer les points d'un contour fermé qui s'écartent de moins de `slack` de leurs voisins
# lorsqu'une feuille est découpée : moins de triangles, même dessin.
def simplify(points, slack=0.005):
    # Cette méthode permet de garder le point le plus éloigné de la corde, puis de recommencer de part et d'autre.
    def keep(first, last):
        a, b = Vector(ring[first]), Vector(ring[last])
        chord = b - a
        far, best = 0.0, None
        for i in range(first + 1, last):
            offset = Vector(ring[i]) - a
            gap = abs(chord.x * offset.y - chord.y * offset.x) / chord.length if chord.length > 1e-9 else offset.length
            if gap > far:
                far, best = gap, i
        return keep(first, best) + keep(best, last) if far > slack else [ring[first]]

    ring = list(points) + [points[0]]
    half = len(points) // 2
    return keep(0, half) + keep(half, len(points))


class Sheet(Part):
    """Une pièce plate : des feuilles fermées, empilées de part et d'autre de son plan (x du pivot)."""

    # Cette méthode permet d'ajouter une feuille lorsque son contour (y, z) est prêt. `half` : demi-épaisseur ;
    # `span` donne sinon les deux bords en x, pour un raccord qui rejoint une autre pièce.
    def plate(self, outline, half, color, span=None):
        outline = simplify(outline)
        low, high = span or (self.pivot.x - half, self.pivot.x + half)
        return self.loft([[Vector((x, y, z)) for y, z in outline] for x in (low, high)], color)

    # Cette méthode permet d'ajouter un trait noir lorsqu'une ligne est posée sur un aplat.
    def stroke(self, line, width, half, color="ink", seed=0.0, per=4):
        return self.plate(ribbon(smooth(line, per=per), width, seed), half, color)

    # Cette méthode permet d'obtenir la même pièce dans le plan de l'autre membre : le dessin ne change pas, il glisse en x.
    def twin(self, name):
        other = Sheet(self.atlas, name, (-self.pivot.x, self.pivot.y, self.pivot.z))
        for verts, faces in self.shells:
            other.shells.append(([Vector((-v.x, v.y, v.z)) for v in verts], faces))
        return other
