# Le Livreur de pizza : mesures, couleurs, texture et volumes des 17 pièces (15 du R15, casquette et sac).
import math

from mathutils import Matrix, Vector

from lowpoly import Atlas, Part, both, ellipse, flat_material, polygon, ring_z

# Pivots au repos (studs, repère Blender). Même hiérarchie que tools/animations/Rig.luau, plus la casquette et le sac.
HIP_X, HIP_Z = 0.42, 1.74
KNEE_Z, ANKLE_Z = 1.08, 0.42
SHOULDER_X, SHOULDER_Z = 0.76, 2.60
ELBOW_Z, WRIST_Z = 2.03, 1.49
ROOT_Z = 3.0

# Pièce -> (articulation, pièce parente, pivot)
JOINTS = {
    "LowerTorso": ("Root", "HumanoidRootPart", (0, 0, HIP_Z)),
    "UpperTorso": ("Waist", "LowerTorso", (0, 0, 1.96)),
    "Head": ("Neck", "UpperTorso", (0, 0, 2.88)),
    "RightUpperArm": ("RightShoulder", "UpperTorso", (SHOULDER_X, 0, SHOULDER_Z)),
    "RightLowerArm": ("RightElbow", "RightUpperArm", (SHOULDER_X, 0, ELBOW_Z)),
    "RightHand": ("RightWrist", "RightLowerArm", (SHOULDER_X, 0, WRIST_Z)),
    "LeftUpperArm": ("LeftShoulder", "UpperTorso", (-SHOULDER_X, 0, SHOULDER_Z)),
    "LeftLowerArm": ("LeftElbow", "LeftUpperArm", (-SHOULDER_X, 0, ELBOW_Z)),
    "LeftHand": ("LeftWrist", "LeftLowerArm", (-SHOULDER_X, 0, WRIST_Z)),
    "RightUpperLeg": ("RightHip", "LowerTorso", (HIP_X, 0, HIP_Z)),
    "RightLowerLeg": ("RightKnee", "RightUpperLeg", (HIP_X, 0, KNEE_Z)),
    "RightFoot": ("RightAnkle", "RightLowerLeg", (HIP_X, 0, ANKLE_Z)),
    "LeftUpperLeg": ("LeftHip", "LowerTorso", (-HIP_X, 0, HIP_Z)),
    "LeftLowerLeg": ("LeftKnee", "LeftUpperLeg", (-HIP_X, 0, KNEE_Z)),
    "LeftFoot": ("LeftAnkle", "LeftLowerLeg", (-HIP_X, 0, ANKLE_Z)),
    "Cap": ("CapJoint", "Head", (0, -0.05, 4.25)),
    "Bag": ("BagJoint", "UpperTorso", (0, -0.52, 2.56)),
}

# Semelle vue de profil, de l'arrière vers la pointe (y, z depuis le sol) : sert au volume et au déroulé du pied
SOLE = [(-0.60, 0.10), (-0.44, 0.0), (0.48, 0.0), (0.82, 0.07), (1.02, 0.20)]
# Centre du poing (depuis le poignet, bras pendant) : point mesuré pendant le smash
FIST_CENTER = (0, 0, -0.46)

PLAYER_COLORS = [(74, 144, 226), (240, 180, 60), (96, 190, 110), (170, 110, 220)]

# Deux ou trois valeurs par matière. Les cases « player_* » sont des voiles posés sur la couleur du joueur.
COLORS = {
    "player": (255, 255, 255),
    "player_dark": (24, 16, 60),
    "player_light": (255, 255, 255),
    "skin": (250, 194, 150),
    "skin_dark": (230, 152, 112),
    "skin_light": (255, 212, 172),
    "nose": (242, 160, 122),
    "nose_light": (255, 186, 148),
    "hair": (112, 54, 30),
    "hair_dark": (78, 36, 24),
    "hair_light": (150, 78, 40),
    "cream": (252, 243, 222),
    "cream_dark": (222, 204, 176),
    "red": (218, 58, 44),
    "red_dark": (164, 36, 38),
    "red_light": (238, 92, 66),
    "pants": (52, 58, 84),
    "pants_dark": (34, 37, 56),
    "pants_light": (76, 84, 116),
    "strap": (60, 52, 62),
    "gold": (248, 188, 62),
    "gum": (196, 134, 84),
}
VEILS = {"player": 0.0, "player_dark": 0.30, "player_light": 0.16}

# Longueur d'arc du visage par radian : rayon moyen de la tête à hauteur des yeux
HEAD_ARC = 1.08
FACE = (-1.44, 1.44, 2.80, 4.40)


# Cette méthode permet de dessiner la part de pizza (croûte, fromage, trois rondelles) lorsqu'un emblème en porte une.
def slice_shapes(scale=1.0, tilt=0):
    c, s = math.cos(math.radians(tilt)), math.sin(math.radians(tilt))

    # Cette méthode permet de tourner et de mettre à l'échelle les points d'un aplat lorsque l'emblème est penché.
    def put(points):
        return [((x * c - y * s) * scale, (x * s + y * c) * scale) for x, y in points]

    outline = put([(0, -0.95), (0.80, 0.40), (0.72, 0.74), (0.32, 0.92), (-0.32, 0.92), (-0.72, 0.74), (-0.80, 0.40)])
    crust = put([(0.65, 0.40), (0.61, 0.65), (0.27, 0.79), (-0.27, 0.79), (-0.61, 0.65), (-0.65, 0.40)])
    cheese = put([(0, -0.72), (0.57, 0.36), (0.27, 0.48), (-0.27, 0.48), (-0.57, 0.36)])
    shapes = [((92, 40, 26), polygon(outline)), ((222, 138, 60), polygon(crust)), ((255, 208, 76), polygon(cheese))]
    for x, y, r in ((-0.25, 0.22, 0.165), (0.24, 0.15, 0.165), (0.0, -0.25, 0.14)):
        ((px, py),) = put([(x, y)])
        shapes.append(((208, 48, 36), ellipse(px, py, r * scale, r * scale)))
        shapes.append(((236, 96, 66), ellipse(px - 0.03 * scale, py + 0.04 * scale, r * 0.45 * scale, r * 0.4 * scale)))
    return shapes


# Cette méthode permet de dessiner le visage lorsque la texture est créée : grands yeux, sourcils épais, sourire en coin.
# u = longueur d'arc autour de la tête (0 = nez, positif vers la droite du personnage), v = hauteur (studs).
def face_shapes():
    ink, white = (40, 24, 30), (255, 255, 255)
    shapes = []
    for side in (-1, 1):
        # Pommette rosée
        shapes.append(((250, 168, 130), ellipse(side * 0.72, 3.27, 0.20, 0.12)))
        cx, cz = side * 0.53, 3.70
        shapes.append((ink, ellipse(cx, cz, 0.285, 0.375)))
        eye = ellipse(cx, cz - 0.02, 0.245, 0.33)
        shapes.append((white, eye))
        shapes.append(((214, 222, 236), both(eye, polygon([(cx - 0.3, cz + 0.12), (cx + 0.3, cz + 0.12), (cx + 0.3, cz + 0.4), (cx - 0.3, cz + 0.4)]))))
        ix = cx - side * 0.05
        shapes.append(((58, 116, 78), both(eye, ellipse(ix, cz - 0.03, 0.16, 0.245))))
        shapes.append(((104, 172, 104), both(eye, ellipse(ix, cz - 0.13, 0.115, 0.12))))
        shapes.append((ink, both(eye, ellipse(ix, cz - 0.02, 0.095, 0.165))))
        shapes.append((white, ellipse(ix + 0.055, cz + 0.085, 0.056, 0.072)))
        shapes.append((white, ellipse(ix - 0.05, cz - 0.15, 0.026, 0.032)))
        # Paupière basse vers le nez : l'air sûr de lui
        lid = [(cx - side * 0.32, cz + 0.16), (cx + side * 0.32, cz + 0.27), (cx + side * 0.32, cz + 0.5), (cx - side * 0.32, cz + 0.5)]
        line = [(cx - side * 0.33, cz + 0.13), (cx + side * 0.36, cz + 0.245), (cx + side * 0.36, cz + 0.315), (cx - side * 0.33, cz + 0.20)]
        shapes.append((COLORS["skin"], both(ellipse(cx, cz, 0.30, 0.39), polygon(lid))))
        shapes.append((ink, both(ellipse(cx, cz, 0.32, 0.42), polygon(line))))
        # Sourcil épais ; le gauche monte plus haut que le droit
        lift = 0.06 if side < 0 else 0.0
        brow = [(0.17, 3.93), (0.20, 4.09), (0.58, 4.22), (0.90, 4.12), (0.88, 4.04), (0.58, 4.075)]
        shapes.append((COLORS["hair_dark"], polygon([(side * x, z + lift) for x, z in brow])))
    # Sourire en coin, plus haut du côté droit (celui que voit la caméra quand il regarde vers la droite)
    smile = [(-0.31, 3.215), (0.0, 3.175), (0.30, 3.215), (0.50, 3.325), (0.57, 3.30), (0.51, 3.17), (0.36, 3.05), (0.10, 3.0), (-0.14, 3.04)]
    teeth = [(-0.18, 3.17), (0.0, 3.145), (0.30, 3.185), (0.475, 3.27), (0.44, 3.19), (0.33, 3.105), (0.10, 3.075)]
    shapes += [(ink, polygon(smile)), (white, polygon(teeth))]
    return shapes


# Cette méthode permet de préparer la texture et les deux matériaux lorsque le modèle est construit.
def make_materials(texture_path):
    atlas = Atlas(COLORS, VEILS)
    atlas.paint("face", 0, 256, 384, 212, FACE, COLORS["skin"], face_shapes())
    atlas.paint("cap", 384, 384, 128, 128, (-1, 1, -1, 1), COLORS["cream"], slice_shapes(0.92))
    badge = [(COLORS["red_dark"], ellipse(0.02, -0.04, 0.92, 0.92)), (COLORS["cream"], ellipse(0, 0, 0.88, 0.88))] + slice_shapes(0.70, 14)
    atlas.paint("bag", 384, 256, 128, 128, (-1, 1, -1, 1), COLORS["red"], badge)
    image = atlas.image("PizzaCourier", texture_path)
    return atlas, {"Palette": flat_material("Palette", image=image), "PlayerColor": flat_material("PlayerColor", PLAYER_COLORS[0], image)}


# Cette méthode permet de modeler la tête : crâne à 12 pans, un pan entier par œil, nez, oreilles, cheveux et mèches.
def head(atlas):
    part = Part(atlas, "Head", JOINTS["Head"][2])
    # z, demi-largeur, avant, arrière
    levels = [
        (2.80, 0.42, 0.58, 0.30),
        (2.97, 0.80, 0.94, 0.66),
        (3.36, 1.04, 1.07, 0.94),
        (3.98, 1.06, 1.02, 1.04),
        (4.34, 0.98, 0.94, 0.98),
        (4.70, 0.60, 0.58, 0.62),
    ]
    rings = [ring_z(0, 0, z, w, f, b, n=12, phase=-15, power=0.94) for z, w, f, b in levels]

    # Cette méthode permet de placer le dessin sur les pans qui le portent lorsque le volume est habillé.
    def drawing(band, side, corner):
        level, k = corner
        angle = -15 + 30 * k
        angle = angle - 360 if angle > 180 else angle
        middle = 30 * side
        middle = middle - 360 if middle > 180 else middle
        if abs(middle) > 65 or band == 0 or band > 3:
            return None
        return ("face", math.radians(angle) * HEAD_ARC, levels[level][0])

    # Cette méthode permet de choisir la couleur d'un pan lorsque le volume a plusieurs valeurs.
    def tone(band, side):
        return "hair" if band > 2 else "skin_dark" if band == 0 else "skin"

    part.loft(rings, tone, caps=("skin_dark", "hair"), drawing=drawing)
    # Cou, enfoncé dans le col
    part.loft([ring_z(0, -0.02, 2.58, 0.26, 0.26), ring_z(0, -0.02, 3.0, 0.30, 0.30)], "skin_dark")
    # Nez retroussé : arête claire, dessous foncé
    nose = [(-0.17, 0.98, 3.30), (0.17, 0.98, 3.30), (0.10, 0.96, 3.66), (-0.10, 0.96, 3.66)]
    nose += [(-0.15, 1.26, 3.36), (0.15, 1.26, 3.36), (0.12, 1.30, 3.50), (-0.12, 1.30, 3.50)]
    part.shell(
        nose,
        [([0, 1, 5, 4], "skin_dark", None), ([1, 2, 6, 5], "nose", None), ([2, 3, 7, 6], "nose_light", None), ([3, 0, 4, 7], "nose", None), ([4, 5, 6, 7], "nose_light", None), ([0, 3, 2, 1], "skin", None)],
    )
    # Cheveux : coque à pans plus large que le crâne, derrière les oreilles, deux tons en alternance
    hair = [(3.12, 0.74, 0.0, 0.84), (3.42, 1.04, 0.10, 1.10), (3.94, 1.10, 0.16, 1.11), (4.36, 0.92, 0.12, 0.92)]
    tones = ("hair", "hair_dark")
    part.loft([ring_z(0, -0.10, z, w, f, b, n=10, phase=18, power=0.92) for z, w, f, b in hair], lambda band, side: tones[side % 2])
    for side in (-1, 1):
        # Oreille décollée, creux plus foncé
        part.tube([(side * 0.98, 0.10, 3.56), (side * 1.20, 0.02, 3.60)], [(0.15, 0.21), (0.19, 0.27)], "skin", across=(0, 1, 0), n=6, turn=0, caps=("skin", "skin_dark"))
        # Patte devant l'oreille
        part.tube([(side * 0.94, 0.34, 4.16), (side * 1.06, 0.38, 3.86), (side * 1.02, 0.44, 3.50)], [(0.18, 0.08), (0.12, 0.07), (0, 0)], "hair", across=(0, 1, 0))
        # Mèches de nuque qui rebiquent
        part.tube(
            [(side * 0.74, -0.72, 3.42), (side * 0.96, -1.02, 3.10), (side * 1.12, -1.36, 3.12)], [(0.24, 0.16), (0.17, 0.12), (0, 0)], ["hair_light", "hair"]
        )
    part.tube([(0.30, -0.98, 3.40), (0.34, -1.26, 3.08), (0.46, -1.62, 3.14)], [(0.25, 0.17), (0.18, 0.13), (0, 0)], ["hair", "hair_light"])
    part.tube([(-0.26, -0.98, 3.44), (-0.26, -1.22, 3.14), (-0.28, -1.50, 3.20)], [(0.25, 0.17), (0.18, 0.13), (0, 0)], ["hair_dark", "hair"])
    # La mèche : sort sous la visière, balaie le front vers la droite et se redresse au bout
    part.tube([(-0.22, 0.80, 4.16), (0.16, 1.13, 4.06), (0.52, 1.22, 3.96), (0.86, 1.20, 4.06)], [(0.17, 0.09), (0.16, 0.10), (0.11, 0.07), (0, 0)], ["hair", "hair_light", "hair_light"], across=(0, 0, 1))
    part.tube([(0.44, 0.76, 4.16), (0.78, 0.94, 4.03), (1.04, 0.86, 3.92)], [(0.16, 0.08), (0.12, 0.08), (0, 0)], ["hair_dark", "hair"], across=(0, 0, 1))
    part.tube([(-0.34, 0.82, 4.16), (-0.60, 1.01, 4.06), (-0.84, 0.96, 4.02)], [(0.14, 0.08), (0.10, 0.07), (0, 0)], ["hair", "hair_light"], across=(0, 0, 1))
    return part


# Cette méthode permet de modeler la casquette : calotte bouffante, panneau clair à l'emblème, coutures, grande visière.
def cap(atlas):
    part = Part(atlas, "Cap", JOINTS["Cap"][2])
    # Coutures : facettes étroites entre deux panneaux
    seam = 3.5
    angles = [-19, 19, 46, 46 + seam, 78, 108, 108 + seam, 142, 180 - seam / 2, 180 + seam / 2, 218, 252 - seam, 252, 282, 314 - seam, 314]
    seams = (2, 5, 8, 11, 14 - 1)
    levels = [(4.12, 1.12, 1.07, 1.15), (4.30, 1.17, 1.13, 1.19), (4.80, 1.24, 1.21, 1.26), (5.14, 1.02, 1.02, 1.00), (5.34, 0.58, 0.60, 0.54), (5.40, 0.16, 0.16, 0.16)]
    # Le sommet avance vers le front : la calotte monte droit devant et fuit vers l'arrière
    shift = [0.0, 0.0, -0.01, 0.06, 0.12, 0.14]
    rings = [ring_z(0, s - 0.03, z, w, f, b, power=0.94, angles=angles) for (z, w, f, b), s in zip(levels, shift)]
    front = {15: -1, 0: 0, 1: 1}
    unwrapped = {0: -19, 1: 19, 2: 46, 15: -46}

    # Cette méthode permet de placer le dessin sur les pans qui le portent lorsque le volume est habillé.
    def drawing(band, side, corner):
        level, k = corner
        if side not in front or band not in (1, 2):
            return None
        return ("cap", unwrapped[0 if k == 16 else k] / 21, (levels[level][0] - 4.71) / 0.40)

    # Cette méthode permet de choisir la couleur d'un pan lorsque le volume a plusieurs valeurs.
    def tone(band, side):
        if band == 0:
            return "player_dark"
        if side in front and band in (1, 2):
            return "cream"
        # Ouverture arrière au-dessus de la patte de réglage
        if band == 1 and side in (7, 8, 9):
            return "hair_dark"
        if side in seams:
            return "player_dark"
        return "player_light" if band >= 3 else "player"

    part.loft(rings, tone, caps=("pants_dark", "cream"), drawing=drawing)
    part.box((0, 0.11, 5.42), (0.24, 0.24, 0.09), "cream", taper=(0.6, 0.6))
    # Patte de réglage en travers de l'ouverture arrière
    part.ribbon([(-0.62, -1.04, 4.36), (0, -1.26, 4.36), (0.62, -1.04, 4.36)], [(-0.4, -1, 0), (0, -1, 0), (0.4, -1, 0)], 0.13, 0.05, "cream", across=(0, 0, 1))
    # Visière : stations d'un bord à l'autre ; chaque section va de la calotte au bord et revient par-dessous
    stations = []
    for degrees in (-62, -44, -22, 22, 44, 62):
        a = math.radians(degrees)
        s, c = math.sin(a), math.cos(a)
        root = Vector((s * 1.10, 1.02 * c, 4.18 + 0.12 * c))
        edge = Vector((s * 1.22, 0.62 + 1.42 * c**0.75, 3.98 + 0.24 * c))
        rim = root.lerp(edge, 0.88) + Vector((0, 0, 0.03))
        stations.append([root + Vector((0, 0, 0.07)), rim + Vector((0, 0, 0.06)), edge + Vector((0, 0, 0.03)), edge - Vector((0, 0, 0.06)), root - Vector((0, 0, 0.06))])
    part.loft(stations, lambda band, side: ("player", "player_dark", "player_dark", "pants_dark", "pants_dark")[side], caps=("player_dark", "player_dark"))
    return part


# Cette méthode permet de modeler le haut du corps : polo à taille serrée, flancs foncés, col, boutons, bretelles.
def upper_torso(atlas):
    part = Part(atlas, "UpperTorso", JOINTS["UpperTorso"][2])
    levels = [(1.60, 0.24, 0.22), (1.78, 0.48, 0.42), (1.98, 0.53, 0.46), (2.34, 0.70, 0.60), (2.66, 0.66, 0.52), (2.88, 0.40, 0.34)]
    # Pans 1, 2 et 5, 6 : les flancs, plus foncés
    part.loft([ring_z(0, 0, z, w, d, n=8, phase=22.5, power=0.92) for z, w, d in levels], lambda band, side: "player_dark" if side in (1, 5) else "player")
    # Col : une bande qui s'évase, puis deux pointes rabattues
    part.loft([ring_z(0, 0.0, 2.68, 0.46, 0.42, n=8, phase=22.5), ring_z(0, 0.0, 2.94, 0.54, 0.52, 0.46, n=8, phase=22.5)], "cream", caps=("cream", "cream_dark"))
    for side in (-1, 1):
        part.shell(
            [(side * 0.06, 0.50, 2.88), (side * 0.42, 0.42, 2.86), (side * 0.36, 0.62, 2.58), (side * 0.06, 0.40, 2.80), (side * 0.40, 0.30, 2.80), (side * 0.34, 0.50, 2.56)],
            [([0, 1, 2], "cream", None), ([3, 5, 4], "cream_dark", None), ([0, 2, 5, 3], "cream_dark", None), ([1, 4, 5, 2], "cream", None), ([0, 3, 4, 1], "cream", None)],
        )
        x = side * 0.44
        points = [(x * 1.12, 0.36, 2.06), (x, 0.55, 2.32), (x * 0.96, 0.50, 2.58), (x * 0.96, 0.20, 2.80), (x * 0.96, -0.22, 2.80), (x, -0.54, 2.56)]
        normals = [(0, 1, -0.3), (0, 1, 0), (0, 1, 0.4), (0, 0.4, 1), (0, -0.4, 1), (0, -1, 0.4)]
        part.ribbon(points, normals, 0.20, 0.06, "strap")
        part.box((x, 0.625, 2.30), (0.25, 0.05, 0.12), "gold")
    # Patte de boutonnage et deux boutons
    part.box((0, 0.555, 2.50), (0.17, 0.10, 0.44), "player_light", rotation=Matrix.Rotation(math.radians(8), 3, "X"))
    part.box((0, 0.625, 2.40), (0.07, 0.05, 0.07), "cream")
    part.box((0, 0.595, 2.56), (0.07, 0.05, 0.07), "cream")
    return part


# Cette méthode permet de modeler le bassin : haut arrondi autour du pivot de taille, ceinture, fond de short.
def lower_torso(atlas):
    part = Part(atlas, "LowerTorso", JOINTS["LowerTorso"][2])
    levels = [(1.28, 0.34, 0.32), (1.50, 0.66, 0.54), (1.78, 0.66, 0.55)]
    part.loft([ring_z(0, 0, z, w, d, n=8, phase=22.5, power=0.92) for z, w, d in levels], "pants", caps=("pants_dark", "pants"))
    belt = [(1.76, 0.69, 0.58), (1.94, 0.62, 0.53), (2.02, 0.44, 0.40)]
    part.loft([ring_z(0, 0, z, w, d, n=8, phase=22.5, power=0.92) for z, w, d in belt], ["red_dark", "red_dark"])
    part.box((0, 0.56, 1.85), (0.30, 0.12, 0.22), "gold")
    return part


# Cette méthode permet de modeler le bras droit : épaule tombante, manche évasée à liseré clair, biceps fin.
def upper_arm(atlas):
    part = Part(atlas, "RightUpperArm", JOINTS["RightUpperArm"][2])
    x, s = SHOULDER_X, SHOULDER_Z
    levels = [(s + 0.24, -0.06, 0.12), (s + 0.13, -0.02, 0.26), (s - 0.06, 0.0, 0.29), (s - 0.27, 0.03, 0.33), (s - 0.36, 0.03, 0.35)]
    part.loft([ring_z(x + dx, 0, z, r, r) for z, dx, r in levels], ["player", "player", "player", "cream"], caps=("player", "skin_dark"))
    part.loft([ring_z(x, 0, s - 0.26, 0.18, 0.18), ring_z(x, 0, ELBOW_Z - 0.06, 0.18, 0.18)], "skin")
    return part


# Cette méthode permet de modeler l'avant-bras droit : boule de coude, avant-bras fin, poignet éponge très évasé.
def lower_arm(atlas):
    part = Part(atlas, "RightLowerArm", JOINTS["RightLowerArm"][2])
    x = SHOULDER_X
    levels = [(ELBOW_Z + 0.16, 0.10), (ELBOW_Z + 0.02, 0.20), (ELBOW_Z - 0.18, 0.22), (WRIST_Z + 0.10, 0.20)]
    part.loft([ring_z(x, 0, z, r, r) for z, r in levels], "skin")
    band = [(WRIST_Z + 0.20, 0.25), (WRIST_Z + 0.05, 0.33), (WRIST_Z - 0.10, 0.31)]
    part.loft([ring_z(x, 0, z, r, r) for z, r in band], ["cream", "red"], caps=("red", "red_dark"))
    return part


# Cette méthode permet de modeler le poing droit : dos de la main à pans, quatre doigts repliés, pouce par-dessus.
# Bras pendant : le dos est vers l'extérieur (+x), les jointures en bas, l'index et le pouce devant (+y).
def hand(atlas):
    part = Part(atlas, "RightHand", JOINTS["RightHand"][2])
    x, w = SHOULDER_X, WRIST_Z
    levels = [(w + 0.10, 0.0, 0.18, 0.18), (w - 0.12, 0.03, 0.33, 0.40), (w - 0.48, 0.06, 0.40, 0.50), (w - 0.70, 0.04, 0.32, 0.46)]
    part.loft([ring_z(x + dx, 0, z, a, b, n=8, phase=22.5, power=0.85) for z, dx, a, b in levels], "skin")
    for i in range(4):
        y = 0.375 - 0.25 * i
        size = (1.0, 1.06, 1.0, 0.88)[i]
        path = [(0.33, -0.54), (0.20, -0.83), (-0.24, -0.84), (-0.41, -0.46)]
        points = [(x + px, y, w + pz * (0.94 + 0.06 * size)) for px, pz in path]
        sizes = [(0.115, 0.10), (0.125, 0.14), (0.122, 0.14), (0.105, 0.09)]
        tones = ["skin_light", "skin", "skin_dark"] if i % 2 == 0 else ["skin", "skin", "skin_dark"]
        part.tube(points, [(a * size, b * size) for a, b in sizes], tones, across=(0, 1, 0))
    # Pouce : part de l'avant du poignet, passe devant les doigts et s'y couche
    part.tube(
        [(x + 0.02, 0.30, w - 0.16), (x - 0.10, 0.56, w - 0.36), (x - 0.36, 0.52, w - 0.56), (x - 0.52, 0.28, w - 0.62)],
        [(0.14, 0.14), (0.16, 0.15), (0.145, 0.13), (0.10, 0.09)],
        ["skin", "skin_light", "skin"],
        across=(0, 0, 1),
    )
    return part


# Cette méthode permet de modeler la cuisse droite : boule de hanche dans le bassin, jambe de short évasée à revers.
def upper_leg(atlas):
    part = Part(atlas, "RightUpperLeg", JOINTS["RightUpperLeg"][2])
    x = HIP_X
    levels = [(HIP_Z + 0.22, 0.14), (HIP_Z + 0.08, 0.32), (HIP_Z - 0.18, 0.37), (KNEE_Z + 0.15, 0.40), (KNEE_Z + 0.03, 0.43)]
    # Pan 1 : la bande rouge du short, côté extérieur
    part.loft([ring_z(x, 0, z, r, r * 1.04) for z, r in levels], lambda band, side: "red" if side == 1 and band in (1, 2) else "pants_light" if band == 3 else "pants", caps=("pants", "pants_dark"))
    part.loft([ring_z(x, 0, KNEE_Z + 0.20, 0.20, 0.20), ring_z(x, 0, KNEE_Z - 0.08, 0.20, 0.20)], "skin")
    return part


# Cette méthode permet de modeler le mollet droit : boule de genou, chaussette montante à deux bandes rouges.
def lower_leg(atlas):
    part = Part(atlas, "RightLowerLeg", JOINTS["RightLowerLeg"][2])
    x = HIP_X
    part.loft([ring_z(x, 0, KNEE_Z + 0.17, 0.12, 0.12), ring_z(x, 0, KNEE_Z + 0.02, 0.235, 0.235), ring_z(x, 0, KNEE_Z - 0.20, 0.23, 0.23)], "skin")
    sock = [(KNEE_Z - 0.12, 0.28), (KNEE_Z - 0.20, 0.29), (ANKLE_Z + 0.10, 0.265), (ANKLE_Z - 0.14, 0.16)]
    part.loft([ring_z(x, 0, z, r, r) for z, r in sock], ["red", "cream", "cream_dark"])
    return part


# Cette méthode permet de modeler la basket droite : semelle épaisse à deux tons, tige rouge, bout clair, langue, lacets.
def foot(atlas):
    part = Part(atlas, "RightFoot", JOINTS["RightFoot"][2])
    x = HIP_X
    widths = [0.22, 0.34, 0.43, 0.40, 0.22]
    middles = [0.18, 0.10, 0.10, 0.17, 0.28]
    tops = [0.31, 0.27, 0.25, 0.31, 0.40]
    rings = []
    for (y, z), w, mid, top in zip(SOLE, widths, middles, tops):
        back = -0.04 if y < -0.5 else 0.04 if y > 0.9 else 0
        rings.append([Vector((x + a, y + shift, h)) for a, h, shift in ((-w * 0.92, z, 0), (w * 0.92, z, 0), (w, mid, back), (w, top, back), (-w, top, back), (-w, mid, back))])
    part.loft(rings, lambda band, side: "gum" if side in (0, 1, 5) else "cream", caps=("cream", "cream"))
    # Tige : sections de l'arrière vers le bout ; bande claire sur le côté, contrefort foncé au talon
    upper = [(-0.52, 0.22, 0.60), (-0.36, 0.31, 0.72), (0.06, 0.32, 0.72), (0.40, 0.37, 0.58), (0.70, 0.36, 0.52), (0.95, 0.20, 0.42)]
    rings = []
    for y, w, top in upper:
        low = 0.22 if y < 0.7 else 0.28
        mid = low + (top - low) * 0.60
        rings.append([Vector((x + a, y, z)) for a, z in ((-w, low), (w, low), (w * 0.97, mid), (w * 0.52, top), (-w * 0.52, top), (-w * 0.97, mid))])
    part.loft(rings, lambda band, side: "red_dark" if band == 0 else "cream" if band == 4 else "red_light" if side == 3 else "cream" if band == 1 and side in (1, 5) else "red", caps=("red_dark", "cream"))
    # Languette qui dépasse devant la cheville, puis trois lacets
    part.tube([(x, 0.30, 0.60), (x, 0.22, 0.76), (x, 0.26, 0.86)], [(0.18, 0.06), (0.20, 0.06), (0.15, 0.04)], ["cream", "cream_dark"])
    for y, z in ((0.17, 0.745), (0.31, 0.675), (0.45, 0.605)):
        part.box((x, y, z), (0.44, 0.075, 0.075), "cream", rotation=Matrix.Rotation(math.radians(-24), 3, "X"))
    return part


# Cette méthode permet de modeler le sac isotherme : caisse aux arêtes cassées, rabat débordant, emblème sur trois faces.
def bag(atlas):
    part = Part(atlas, "Bag", JOINTS["Bag"][2])
    y0, y1, half, low, high = -1.64, -0.54, 0.70, 1.36, 2.56
    cut = 0.10

    # Cette méthode permet de tracer le contour de la caisse, élargi de `grow`, lorsqu'on monte en hauteur.
    def outline(z, grow=0.0):
        a, b0, b1 = half + grow, y0 - grow, y1 + grow * 0.3
        points = [(-a + cut, b0), (a - cut, b0), (a, b0 + cut), (a, b1 - cut), (a - cut, b1), (-a + cut, b1), (-a, b1 - cut), (-a, b0 + cut)]
        return [Vector((px, py, z)) for px, py in points]

    # Pans 0 (dos), 2 (droite) et 6 (gauche) : l'emblème, rond quelle que soit la largeur du pan
    def drawing(band, side, corner):
        level, k = corner
        if band != 1 or side not in (0, 2, 6):
            return None
        width = 2 * half - 2 * cut if side == 0 else y1 - y0 - 2 * cut
        size = 0.52
        return ("bag", (-1 if k == side else 1) * width / 2 / size, (-1 if level == 1 else 1) * (high - low - 0.14) / 2 / size + 0.14)

    part.loft([outline(low), outline(low + 0.14), outline(high)], lambda band, side: "red_dark" if band == 0 or side % 2 else "red", caps=("red_dark", "red"), drawing=drawing)
    # Rabat : liseré clair, pan coupé, dessus rouge clair
    lid = [outline(high - 0.14, 0.05), outline(high - 0.02, 0.06), outline(high + 0.05, 0.06), outline(high + 0.13, -0.08)]
    part.loft(lid, ["cream", "red_dark", "red"], caps=("cream", "red_light"))
    # Languette de fermeture à l'arrière et anse
    part.box((0, y0 - 0.075, high - 0.12), (0.24, 0.05, 0.22), "strap")
    part.box((0, y0 - 0.105, high - 0.17), (0.13, 0.05, 0.08), "gold")
    part.ribbon([(-0.30, -1.1, high + 0.10), (-0.22, -1.1, high + 0.27), (0.22, -1.1, high + 0.27), (0.30, -1.1, high + 0.10)], [(-1, 0, 0.2), (-0.7, 0, 0.7), (0.7, 0, 0.7), (1, 0, 0.2)], 0.17, 0.05, "strap", across=(0, 1, 0))
    return part


# Cette méthode permet de construire toutes les pièces du Livreur lorsque la scène est vide.
def build(collection, texture_path):
    atlas, materials = make_materials(texture_path)
    parts = [head(atlas), cap(atlas), upper_torso(atlas), lower_torso(atlas), bag(atlas)]
    for make in (upper_arm, lower_arm, hand, upper_leg, lower_leg, foot):
        right = make(atlas)
        parts += [right, right.mirrored(right.name.replace("Right", "Left"))]
    return {part.name: part.build(materials, collection) for part in parts}, materials


# Cette méthode permet de compter les triangles, les arêtes ouvertes et la hauteur lorsqu'on contrôle le modèle.
def report(objects):
    lines, total = {}, 0
    for name, obj in objects.items():
        edges = {}
        for face in obj.data.polygons:
            for key in face.edge_keys:
                edges[key] = edges.get(key, 0) + 1
        lines[name] = {"triangles": len(obj.data.polygons), "openEdges": sum(1 for n in edges.values() if n != 2)}
        total += len(obj.data.polygons)

    # Cette méthode permet de lire le point le plus haut d'une pièce lorsqu'on contrôle la hauteur.
    def top(name):
        return round(max((objects[name].matrix_world @ v.co).z for v in objects[name].data.vertices), 3)

    return {"triangles": total, "skullTop": top("Head"), "capTop": top("Cap"), "parts": lines}
