# Le Chud : dessin au trait noir et blanc, plat, en 15 pièces du R15 plus la pile de jetons du smash avant.
# Deux têtes : « A » (trois quarts, celle qui a un sens du regard) et « B » (de face). Outils de dessin : lineart.py.
import math

from mathutils import Vector

import chud_front
import chud_objects
import chud_props
from lineart import Sheet, disc, grow, limb, ribbon, shake, smooth
from lowpoly import Atlas, flat_material

# Articulations au repos (studs, repère Blender) : y vers l'avant, z vers le haut
HIP_Z, KNEE_Z, ANKLE_Z = 1.46, 0.86, 0.26
WAIST_Z = 1.80
SHOULDER, ELBOW_Z, WRIST_Z = (-0.12, 2.35), 1.72, 1.12
NECK = (0.02, 2.54)
ROOT_Z = 3.0

# Plan de chaque membre (x) : bras devant la tête, tête devant la jambe proche, jambes de part et d'autre du buste
LEG_X, ARM_X = 0.084, 0.215

# Demi-épaisseurs des feuilles, par groupe : filet blanc, noir, clair, détail
TORSO = {"neck_ink": 0.006, "ink": 0.012, "neck": 0.018, "fill": 0.024, "line": 0.036}
LEG = {"rim": 0.012, "ink": 0.022, "fill": 0.030, "line": 0.036}
HEAD = {"rim": 0.090, "ink": 0.100, "fill": 0.110, "tear": 0.115, "line": 0.120, "over": 0.128}
ARM = {"ink": 0.010, "fill": 0.020, "sleeve_ink": 0.030, "sleeve": 0.040, "line": 0.048}
# Jetons : un étage sur deux passe devant l'autre, l'éclat de l'impact devant la tête ; aucun aplat n'en croise un autre
# dans le même plan, sinon leurs couleurs se mêlent (scintillement)
CHIPS_BACK = {"ink": 0.044, "fill": 0.052, "mark": 0.060}
CHIPS_FRONT = {"ink": 0.066, "fill": 0.074, "mark": 0.082, "core": 0.086}
CHIPS_BURST = {"ink": 0.136, "fill": 0.144, "mark": 0.152, "core": 0.160}

# Épaisseurs du trait (studs) : contour du corps, contour de la tête, filet blanc autour des masses noires
LINE, HEAD_LINE, RIM = 0.082, 0.074, 0.050

# Rayons aux articulations, trait compris : les deux pièces d'une articulation partagent le même
SHOULDER_R, ELBOW_R, WRIST_R = 0.205, 0.155, 0.135
WAIST_R = 0.365
HIP_R, KNEE_R, ANKLE_R = 0.245, 0.195, 0.150
NECK_R = 0.365

# Pièce -> (articulation, pièce parente, pivot)
JOINTS = {
    "LowerTorso": ("Root", "HumanoidRootPart", (0, 0, HIP_Z)),
    "UpperTorso": ("Waist", "LowerTorso", (0, 0, WAIST_Z)),
    "Head": ("Neck", "UpperTorso", (0, *NECK)),
    "RightUpperArm": ("RightShoulder", "UpperTorso", (ARM_X, *SHOULDER)),
    "RightLowerArm": ("RightElbow", "RightUpperArm", (ARM_X, SHOULDER[0], ELBOW_Z)),
    "RightHand": ("RightWrist", "RightLowerArm", (ARM_X, SHOULDER[0], WRIST_Z)),
    "LeftUpperArm": ("LeftShoulder", "UpperTorso", (-ARM_X, *SHOULDER)),
    "LeftLowerArm": ("LeftElbow", "LeftUpperArm", (-ARM_X, SHOULDER[0], ELBOW_Z)),
    "LeftHand": ("LeftWrist", "LeftLowerArm", (-ARM_X, SHOULDER[0], WRIST_Z)),
    "RightUpperLeg": ("RightHip", "LowerTorso", (LEG_X, 0, HIP_Z)),
    "RightLowerLeg": ("RightKnee", "RightUpperLeg", (LEG_X, 0, KNEE_Z)),
    "RightFoot": ("RightAnkle", "RightLowerLeg", (LEG_X, 0, ANKLE_Z)),
    "LeftUpperLeg": ("LeftHip", "LowerTorso", (-LEG_X, 0, HIP_Z)),
    "LeftLowerLeg": ("LeftKnee", "LeftUpperLeg", (-LEG_X, 0, KNEE_Z)),
    "LeftFoot": ("LeftAnkle", "LeftLowerLeg", (-LEG_X, 0, ANKLE_Z)),
}
BODY = tuple(JOINTS)

# Accessoires, tous masquables : la pile de jetons en quatre étages, l'éclat de l'impact et les jetons tombés au sol,
# attachés à la racine (les pistes donnent leur place dans le repère du personnage), et la larme, attachée à la tête.
CHIPS = ("ChipsA", "ChipsB", "ChipsC", "ChipsD", "ChipsBurst", "ChipsFloor")
# Accessoires des coups (chud_props.py), attachés eux aussi à la racine ; `HeadBig`, la tête grossie du coup de tête, remplace
# la tête le temps d'un dessin et tourne sur la même articulation
ROOTED = (*CHIPS, *chud_props.DRAWN, *chud_front.DRAWN)
PROPS = (*ROOTED, "Tear", "HeadBig")
HEAD_BIG = 1.36
# Pièce redessinée -> pièces du corps qu'elle remplace
REPLACED = {"HeadBig": ("Head",), "FlickReady": ("RightHand",), "Flick": ("RightHand",), "Folded": ("RightLowerArm", "RightHand", "LeftLowerArm", "LeftHand")}
# Un corps de face remplace tout le profil
REPLACED.update({name: BODY for name in chud_front.WHOLE})
for prop in ROOTED:
    JOINTS[prop] = (prop + "Joint", "HumanoidRootPart", (0, 0, ROOT_Z))
JOINTS["Tear"] = ("TearJoint", "Head", (0, *NECK))
JOINTS["HeadBig"] = ("HeadBigJoint", "UpperTorso", (0, *NECK))

# Semelle vue de profil, de l'arrière vers la pointe (y, z depuis le sol)
SOLE = [(-0.30, 0.05), (-0.22, 0.0), (0.42, 0.0), (0.60, 0.05), (0.68, 0.13)]
FIST_CENTER = (0, 0.02, -0.17)

PLAYER_COLORS = [(74, 144, 226), (240, 180, 60), (96, 190, 110), (170, 110, 220)]
COLORS = {
    "player": (255, 255, 255),
    "ink": (16, 16, 18),
    "paper": (255, 255, 255),
    "rim": (255, 255, 255),
    "tear": (52, 176, 244),
    "red": (208, 48, 44),
    "green": (38, 172, 84),
    "orange": (246, 140, 36),
    "screen": (62, 128, 226),
    "gold": (250, 194, 44),
    "yellow": (252, 220, 48),
    "brown": (104, 74, 44),
    "smoke": (168, 168, 172),
    "scarlet": (226, 26, 36),
}


# Cette méthode permet de préparer la texture et les deux matériaux lorsque le modèle est construit.
def make_materials(texture_path):
    atlas = Atlas(COLORS, {"player": 0.0})
    image = atlas.image("Chud", texture_path)
    return atlas, {"Palette": flat_material("Palette", image=image), "PlayerColor": flat_material("PlayerColor", PLAYER_COLORS[0], image)}


# Cette méthode permet de passer d'un croquis (points à la souris, y vers le bas) au plan du personnage : le point
# `anchor` du croquis tombe sur `origin`, puis rotation (degrés) et échelle.
def sketch(anchor, origin, scale, turn=0):
    c, s = math.cos(math.radians(turn)), math.sin(math.radians(turn))

    # Cette méthode permet de placer un point ou une liste de points du croquis.
    def place(points):
        if isinstance(points, tuple):
            u, v = points[0] - anchor[0], anchor[1] - points[1]
            return (origin[0] + (u * c - v * s) * scale, origin[1] + (u * s + v * c) * scale)
        return [place(p) for p in points]

    return place


# Croquis des deux têtes. A : le coin entre la mâchoire et le cou tombe à l'aplomb de l'avant du cou.
SIDE = sketch((163, 841), (NECK[0] + NECK_R - HEAD_LINE / 2, 2.79), 0.0050, 10)
FRONT = sketch((84, 226), (0.12, 2.60), 0.0122)


# Cette méthode permet de poser un contour fermé (feuille noire) et son remplissage lorsqu'une forme est dessinée.
def outlined(part, outline, layers, color="paper", line=LINE, seed=0.0):
    part.plate(grow(outline, line * 0.5), layers["ink"], "ink")
    part.plate(grow(outline, lambda i: -line * (0.5 + 0.16 * shake(i, seed))), layers["fill"], color)


# Cette méthode permet de dessiner la tête de trois quarts, d'après le croquis penché du mème : front haut, calotte noire,
# lunettes à branche, œil fermé, bouche tombante, menton minuscule. Le contour reste OUVERT entre la nuque et la mâchoire :
# il se prolonge dans un cou large, qui tourne sur le même disque que celui du buste.
def head_side(part):
    at = SIDE
    y, z = NECK
    r = NECK_R - HEAD_LINE / 2
    nape = [(y - r - 0.045, 2.84), (y - r - 0.12, 3.06), (y - r - 0.165, 3.34), (y - r - 0.175, 3.62)]
    profile = [
        (36, 592), (62, 514), (92, 452), (140, 372), (240, 356), (340, 402), (404, 452),
        (421, 512), (417, 556), (403, 596), (393, 636), (380, 668), (378, 694), (384, 726), (384, 752), (371, 776), (345, 788), (318, 783), (302, 780),
        (298, 796), (296, 812), (286, 826), (264, 833), (246, 828), (231, 827), (214, 838), (198, 841), (163, 841),
    ]
    line = smooth(nape + at(profile), per=3)
    part.plate(line, HEAD["ink"], "paper")
    part.plate(ribbon(line, HEAD_LINE, 2.0), HEAD["fill"], "ink")
    # Cou : flancs dans l'alignement de la nuque et de la mâchoire, bas arrondi autour de l'articulation
    arc = [(y - r * math.cos(a), z - r * math.sin(a)) for a in (math.pi * k / 10 for k in range(11))]
    neck = [nape[2], nape[1], nape[0]] + arc + [(y + r, 2.79), (y + r, 3.05)]
    part.plate(grow(neck, HEAD_LINE / 2), TORSO["neck_ink"], "ink")
    part.plate(grow(neck, -HEAD_LINE / 2), TORSO["neck"], "paper")
    # Mâchoire : le trait passe la ligne du cou et finit en crochet à l'intérieur du visage
    part.stroke(at([(196, 841), (163, 841), (142, 848), (124, 848), (109, 838)]), [0.074, 0.074, 0.07, 0.065, 0.055], HEAD["line"], seed=12)
    hair = [
        (91, 462), (101, 425), (118, 392), (121, 372), (140, 356), (166, 349), (204, 346), (250, 344), (280, 352), (306, 364), (334, 381), (358, 393),
        (384, 411), (402, 432), (418, 450), (432, 464), (432, 494), (421, 522), (411, 504), (404, 484), (396, 486), (378, 475), (369, 461), (354, 460),
        (328, 446), (292, 443), (266, 432), (240, 422), (212, 420), (192, 430), (176, 442), (160, 463), (144, 484), (128, 499), (108, 508), (96, 497),
    ]
    outer = smooth(at(hair), closed=True, per=3)
    part.plate(outer, HEAD["line"], "ink")
    part.plate(grow(outer, RIM), HEAD["rim"], "rim")

    # Lunettes : quatre traits épais, branche terminée en crochet, bord du verre lointain au ras du nez
    for a, b in (((254, 580), (347, 636)), ((347, 636), (323, 692)), ((323, 692), (230, 637)), ((230, 637), (254, 580))):
        part.stroke(at([a, ((a[0] + b[0]) / 2 + 1, (a[1] + b[1]) / 2 + 2), b]), 0.080, HEAD["line"], seed=a[0])
    part.stroke(at([(254, 582), (222, 573), (198, 556), (178, 549), (166, 558), (171, 580)]), 0.072, HEAD["line"], seed=1)
    part.stroke(at([(346, 642), (366, 648), (388, 656)]), 0.072, HEAD["line"], seed=3)
    part.stroke(at([(393, 638), (389, 660), (380, 686)]), 0.085, HEAD["line"], seed=5)
    # Sourcil : masse noire oblique, collée au verre
    part.plate(smooth(at([(263, 549), (274, 547), (296, 561), (318, 585), (342, 612), (351, 634), (338, 632), (314, 610), (292, 588), (268, 566)]), closed=True, per=2), HEAD["over"], "ink")
    # Œil fermé : un seul trait épais, presque horizontal
    part.stroke(at([(264, 628), (290, 635), (317, 645)]), 0.076, HEAD["over"], seed=4)
    # Nez : aile et narine ; pli de la joue ; bouche tombante, qui s'amincit vers l'avant
    part.stroke(at([(272, 738), (274, 754), (283, 764)]), 0.052, HEAD["line"], seed=6)
    part.plate(at([(306 + 12 * math.cos(a), 764 + 7 * math.sin(a)) for a in (math.pi * k / 5 for k in range(10))]), HEAD["line"], "ink")
    part.stroke(at([(303, 694), (290, 718), (272, 744), (244, 756), (224, 770), (216, 790)]), [0.04, 0.045, 0.05, 0.045, 0.045, 0.04], HEAD["line"], seed=7)
    part.stroke(at([(236, 801), (258, 802), (288, 816)]), [0.065, 0.078, 0.045], HEAD["line"], seed=8)
    # Rides : front, entre les sourcils, nuque
    part.stroke(at([(370, 528), (374, 556), (367, 588)]), 0.038, HEAD["line"], seed=9)
    part.stroke(at([(346, 612), (356, 607)]), 0.036, HEAD["line"], seed=10)
    part.stroke(at([(52, 678), (46, 704), (27, 722)]), 0.040, HEAD["line"], seed=11)


# Cette méthode permet de dessiner la tête de face : la plus connue du mème. Oreilles pointues, sourcils collés aux
# lunettes, front ridé, lèvres épaisses, larmes.
def head_front(part):
    at = FRONT
    for side in (((27, 104), (17, 94), (8, 88), (9, 102), (16, 120), (29, 130)), ((160, 102), (170, 92), (179, 85), (178, 100), (172, 118), (160, 130))):
        outlined(part, smooth(at(list(side)), closed=True, per=3), HEAD, line=HEAD_LINE, seed=side[0][0])
    face = [
        (26, 84), (25, 112), (27, 142), (30, 168), (36, 192), (50, 212), (72, 223), (96, 226), (120, 223), (142, 210), (155, 190), (160, 166), (163, 138),
        (163, 110), (161, 80), (150, 44), (122, 22), (90, 18), (58, 24), (34, 48),
    ]
    outlined(part, smooth(at(face), closed=True, per=3), HEAD, line=HEAD_LINE, seed=5)
    hair = [
        (20, 104), (17, 82), (20, 58), (28, 40), (40, 24), (58, 14), (76, 9), (94, 10), (112, 7), (130, 13), (146, 22), (158, 36), (166, 56), (169, 80),
        (167, 104), (160, 98), (158, 80), (150, 66), (142, 58), (130, 60), (118, 55), (104, 57), (92, 52), (78, 54), (64, 52), (52, 58), (42, 62), (35, 74), (31, 92), (28, 108),
    ]
    outer = smooth(at(hair), closed=True, per=3)
    part.plate(outer, HEAD["line"], "ink")
    part.plate(grow(outer, RIM), HEAD["rim"], "rim")
    # Lunettes et branches
    for x0, x1 in ((37, 86), (104, 153)):
        corners = [(x0, 114), (x1, 116), (x1 - 2, 141), (x0 + 3, 140)]
        for a, b in zip(corners, corners[1:] + corners[:1]):
            part.stroke(at([a, ((a[0] + b[0]) / 2, (a[1] + b[1]) / 2 + 0.6), b]), 0.078, HEAD["line"], seed=a[0])
    part.stroke(at([(86, 121), (95, 117), (104, 121)]), 0.07, HEAD["line"], seed=3)
    part.stroke(at([(37, 116), (26, 110)]), 0.07, HEAD["line"], seed=3)
    part.stroke(at([(153, 116), (163, 110)]), 0.07, HEAD["line"], seed=3)
    # Sourcils : deux masses qui plongent vers le nez
    part.plate(smooth(at([(34, 100), (48, 98), (68, 106), (88, 116), (87, 124), (66, 118), (46, 114), (33, 112)]), closed=True, per=2), HEAD["over"], "ink")
    part.plate(smooth(at([(156, 98), (142, 97), (122, 105), (102, 115), (103, 124), (124, 117), (144, 113), (157, 110)]), closed=True, per=2), HEAD["over"], "ink")
    # Yeux mi-clos
    for x0, x1, px in ((46, 78, 68), (112, 144, 120)):
        part.stroke(at([(x0, 126), ((x0 + x1) / 2, 125), (x1, 128)]), 0.055, HEAD["over"], seed=x0)
        part.plate(at(disc((px, 129), 3.6, 8)), HEAD["over"], "ink")
        part.stroke(at([(x0 + 4, 135), (x1 - 6, 135)]), 0.034, HEAD["line"], seed=x1)
    # Rides du front et du nez
    for line in ([(68, 70), (76, 80), (80, 96)], [(92, 78), (91, 92), (92, 104)], [(99, 80), (99, 98)], [(122, 72), (112, 84), (108, 98)], [(84, 66), (96, 70), (110, 66)]):
        part.stroke(at(line), 0.042, HEAD["line"], seed=line[0][0])
    # Nez et plis
    part.stroke(at([(84, 142), (80, 156), (74, 166), (79, 173)]), 0.05, HEAD["line"], seed=4)
    part.stroke(at([(107, 142), (109, 156), (115, 166), (110, 173)]), 0.05, HEAD["line"], seed=5)
    part.plate(at(disc((87, 170), 4.5, 8)), HEAD["line"], "ink")
    part.plate(at(disc((103, 170), 4.5, 8)), HEAD["line"], "ink")
    part.stroke(at([(66, 164), (58, 176), (54, 190)]), 0.042, HEAD["line"], seed=6)
    part.stroke(at([(123, 164), (131, 176), (135, 190)]), 0.042, HEAD["line"], seed=7)
    # Lèvres épaisses
    lips = [(62, 194), (74, 187), (86, 184), (95, 187), (104, 184), (116, 187), (128, 194), (118, 204), (104, 209), (88, 209), (73, 204)]
    outlined(part, smooth(at(lips), closed=True, per=2), {"ink": HEAD["line"], "fill": (HEAD["line"] + HEAD["over"]) / 2}, line=0.062, seed=3)
    part.stroke(at([(64, 194), (80, 196), (95, 194), (110, 196), (126, 194)]), 0.052, HEAD["over"], seed=8)


# Cette méthode permet de construire la tête voulue lorsqu'on compare les deux versions.
def head(atlas, version):
    part = Sheet(atlas, "Head", JOINTS["Head"][2])
    (head_side if version == "A" else head_front)(part)
    return part


# Cette méthode permet d'obtenir la tête grossie du coup de tête : le même dessin, agrandi autour de l'articulation du cou.
def head_big(atlas, version):
    small, part = head(atlas, version), Sheet(atlas, "HeadBig", JOINTS["HeadBig"][2])
    for verts, faces in small.shells:
        part.shells.append(([Vector((v.x, NECK[0] + (v.y - NECK[0]) * HEAD_BIG, NECK[1] + (v.z - NECK[1]) * HEAD_BIG)) for v in verts], faces))
    return part


# Cette méthode permet de dessiner un accessoire de coup, pièce à part pour pouvoir la masquer.
def drawn(atlas, name):
    part = Sheet(atlas, name, JOINTS[name][2])
    if name in chud_front.DRAWN:
        drawing, layers, _ = chud_front.DRAWN[name]
        drawing(chud_props.Canvas(part, (0, ROOT_Z), layers))
    else:
        chud_props.draw(part, name, (0, ROOT_Z))
    return part


# Cette méthode permet de dessiner la larme, pièce à part pour pouvoir la masquer. Elle coule sous le verre : gardée
# dedans, elle passe pour un iris bleu à la taille du jeu.
def tear(atlas, version):
    part = Sheet(atlas, "Tear", JOINTS["Tear"][2])
    if version == "A":
        part.stroke(SIDE([(291, 640), (284, 670), (270, 700), (264, 720), (252, 742)]), [0.12, 0.085, 0.075, 0.09, 0.05], HEAD["tear"], "tear", seed=1)
    else:
        part.stroke(FRONT([(48, 138), (45, 156), (52, 174), (49, 194)]), [0.09, 0.075, 0.085, 0.05], HEAD["tear"], "tear", seed=1)
        part.stroke(FRONT([(142, 138), (146, 158), (140, 176), (143, 198)]), [0.09, 0.075, 0.085, 0.05], HEAD["tear"], "tear", seed=2)
    return part


# Cette méthode permet de dessiner le buste voûté : cou, t-shirt à la couleur du joueur, encolure et plis. Sous la tête A,
# le cou est large et son disque est celui de la tête ; sous la tête B, il reste mince et caché.
def upper_torso(atlas, version):
    part = Sheet(atlas, "UpperTorso", JOINTS["UpperTorso"][2])
    if version == "A":
        neck, line = ((-0.05, 2.28), 0.27, NECK, NECK_R), HEAD_LINE
        top = [(-0.47, 2.20), (-0.455, 2.40), (-0.36, 2.55), (-0.12, 2.545), (0.12, 2.48), (0.33, 2.37), (0.37, 2.20)]
        # Le trait de l'encolure couvre le bord du t-shirt, que le blanc du cou cache
        collar, thick = [(-0.36, 2.515), (-0.12, 2.50), (0.12, 2.435), (0.32, 2.33)], 0.105
    else:
        neck, line = ((-0.02, 2.44), 0.21, (0.14, 2.72), 0.20), LINE
        top = [(-0.45, 2.20), (-0.39, 2.40), (-0.24, 2.54), (-0.06, 2.60), (0.12, 2.55), (0.27, 2.41), (0.34, 2.22)]
        collar, thick = [(-0.16, 2.55), (-0.02, 2.44), (0.14, 2.47)], 0.07
    part.plate(limb(*neck), TORSO["neck_ink"], "ink")
    part.plate(limb(*neck, inset=line, rough=0), TORSO["neck"], "paper")
    # Dos rond, poitrine creuse ; le bas reprend exactement le disque de la taille
    side = [(-WAIST_R, WAIST_Z), (-0.42, 2.00), *top, (0.34, 2.02), (WAIST_R, WAIST_Z)]
    shape = smooth(side, per=2)
    waist = [(WAIST_R * math.cos(a), WAIST_Z - WAIST_R * math.sin(a)) for a in (math.pi * k / 8 for k in range(1, 8))]
    part.plate(shape + waist, TORSO["ink"], "ink")
    inner = grow(shape + waist, lambda i: -LINE * (1 + (0.16 * shake(i, 3) if 2 < i < len(shape) - 3 else 0)))
    part.plate(inner, TORSO["fill"], "player")
    part.stroke(collar, thick, TORSO["line"], seed=2)
    part.stroke([(0.25, 2.08), (0.14, 2.02), (0.06, 1.93)], 0.045, TORSO["line"], seed=5)
    return part


# Cette méthode permet de dessiner le bassin : bas du t-shirt, ourlet, et le noir du pantalon qui porte les hanches.
def lower_torso(atlas):
    part = Sheet(atlas, "LowerTorso", JOINTS["LowerTorso"][2])
    seat = limb((0, HIP_Z + 0.10), 0.29, (0, HIP_Z), HIP_R + 0.02)
    part.plate(grow(seat, RIM), TORSO["neck_ink"], "rim")
    part.plate(seat, TORSO["ink"], "ink")
    top = [(WAIST_R * math.cos(a), WAIST_Z + WAIST_R * math.sin(a)) for a in (math.pi * k / 8 for k in range(9))]
    hem = [(-0.368, 1.68), (-0.375, 1.52), (-0.16, 1.47), (0.12, 1.46), (0.375, 1.50), (0.37, 1.68)]
    part.plate(top + hem, TORSO["ink"], "ink")
    part.plate(grow(top + hem, lambda i: -LINE), TORSO["fill"], "player")
    return part


# Cette méthode permet de dessiner le haut du bras droit : manche courte. Le haut de la manche se fond dans le buste ; son
# trait passe SOUS la couleur du buste et ne reparaît que là où l'épaule en dépasse.
def upper_arm(atlas):
    part = Sheet(atlas, "RightUpperArm", JOINTS["RightUpperArm"][2])
    y, z = SHOULDER
    # Le bras nu commence sous la manche : plus haut, son trait dépasserait de la couleur de l'épaule
    arm = ((y, z - 0.18), 0.11, (y, ELBOW_Z), ELBOW_R)
    part.plate(limb(*arm), ARM["ink"], "ink")
    part.plate(limb(*arm, inset=LINE * 0.9, seed=1), ARM["fill"], "paper")
    part.plate(disc((y, z), SHOULDER_R, 16), 0, "ink", span=(-TORSO["ink"], TORSO["ink"]))
    part.plate(disc((y, z), SHOULDER_R - LINE, 14), 0, "player", span=(-TORSO["fill"], TORSO["fill"]))
    for side in (-1, 1):
        edges = sorted((ARM_X + side * ARM["sleeve"], ARM_X + side * (ARM["sleeve"] - 0.008)))
        part.plate(disc((y, z), SHOULDER_R - LINE, 14), 0, "player", span=edges)
    r, low = SHOULDER_R, z - 0.32
    part.plate([(y - r, z - 0.07), (y - r - 0.02, low + 0.03), (y - r * 0.4, low - 0.03), (y + r * 0.5, low - 0.01), (y + r + 0.03, low + 0.02), (y + r, z - 0.07), (y + r - LINE, z + 0.05), (y - r + LINE, z + 0.05)], ARM["sleeve_ink"], "ink")
    s = r - LINE
    part.plate([(y - s, z + 0.03), (y - s - 0.01, low + 0.085), (y, low + 0.035), (y + s + 0.02, low + 0.075), (y + s, z + 0.03)], ARM["sleeve"], "player")
    return part


# Cette méthode permet de dessiner l'avant-bras droit, maigre.
def lower_arm(atlas):
    part = Sheet(atlas, "RightLowerArm", JOINTS["RightLowerArm"][2])
    y = SHOULDER[0]
    part.plate(limb((y, ELBOW_Z), ELBOW_R, (y, WRIST_Z), WRIST_R), ARM["ink"], "ink")
    part.plate(limb((y, ELBOW_Z), ELBOW_R, (y, WRIST_Z), WRIST_R, inset=LINE * 0.9, seed=6), ARM["fill"], "paper")
    return part


# Cette méthode permet de dessiner la main droite : une moufle, un pouce et deux traits pour les doigts.
def hand(atlas):
    part = Sheet(atlas, "RightHand", JOINTS["RightHand"][2])
    y, z = SHOULDER[0], WRIST_Z
    palm = smooth([(y - 0.10, z + 0.06), (y - 0.17, z - 0.10), (y - 0.18, z - 0.26), (y - 0.08, z - 0.38), (y + 0.08, z - 0.39), (y + 0.17, z - 0.28), (y + 0.19, z - 0.12), (y + 0.10, z + 0.06)], closed=True, per=2)
    thumb = limb((y + 0.10, z - 0.06), 0.085, (y + 0.15, z - 0.23), 0.080)
    part.plate(grow(palm, 0.02), ARM["ink"], "ink")
    part.plate(thumb, ARM["ink"], "ink")
    part.plate(grow(palm, -0.055), ARM["fill"], "paper")
    part.plate(limb((y + 0.10, z - 0.06), 0.085, (y + 0.15, z - 0.23), 0.080, inset=0.055), ARM["fill"], "paper")
    part.stroke([(y - 0.05, z - 0.36), (y - 0.04, z - 0.22)], 0.05, ARM["line"], seed=1)
    part.stroke([(y + 0.05, z - 0.37), (y + 0.05, z - 0.24)], 0.05, ARM["line"], seed=2)
    return part


# Cette méthode permet de dessiner une moitié de jambe droite : pantalon noir, cerné d'un filet blanc qui la détache de
# l'autre jambe. Près de la hanche le filet s'arrête, pour que la cuisse se fonde dans le bassin.
def leg(atlas, name, top, r_top, bottom, r_bottom, bulge):
    part = Sheet(atlas, name, JOINTS[name][2])
    if name == "RightUpperLeg":
        part.plate(disc((0, top), r_top, 16), 0, "ink", span=(-TORSO["ink"], TORSO["ink"]))
        top, r_top = top - 0.13, r_top - 0.03
    part.plate(limb((0, top), r_top, (0, bottom), r_bottom, bulge=bulge), LEG["ink"], "ink")
    if name == "RightUpperLeg":
        top -= 0.13
    part.plate(limb((0, top), r_top + RIM, (0, bottom), r_bottom + RIM, bulge=bulge), LEG["rim"], "rim")
    return part


# Cette méthode permet de dessiner la chaussure droite : basket blanche, semelle marquée d'un trait.
def foot(atlas):
    part = Sheet(atlas, "RightFoot", JOINTS["RightFoot"][2])
    part.plate(disc((0, ANKLE_Z), ANKLE_R, 14), LEG["ink"], "ink")
    part.plate(disc((0, ANKLE_Z), ANKLE_R + RIM, 14), LEG["rim"], "rim")
    shoe = smooth([(-0.17, 0.33), (-0.25, 0.22), *SOLE, (0.64, 0.24), (0.48, 0.30), (0.30, 0.34), (0.16, 0.40)], closed=True, per=1)
    part.plate(shoe, LEG["ink"], "ink")
    part.plate(grow(shoe, -LINE * 0.85), LEG["fill"], "paper")
    part.stroke([(-0.24, 0.13), (0.10, 0.12), (0.60, 0.15)], 0.035, LEG["line"], seed=3)
    part.stroke([(0.20, 0.33), (0.28, 0.24)], 0.04, LEG["line"], seed=4)
    return part


CHIP_W, CHIP_H = 0.74, 0.205


# Cette méthode permet d'empiler des jetons vus par la tranche lorsqu'une tour part du point (u, v) : décalés un à un, un
# sur trois rouge, un sur trois noir.
def tower(part, layers, u, v, count, seed):
    for i in range(count):
        dy, tilt = 0.035 * shake(i, seed), 0.018 * shake(i, seed + 2)
        kind = (i + int(seed)) % 3
        fill, mark = (("paper", "ink"), ("red", "paper"), ("paper", "red"))[kind]

        # Cette méthode permet de placer un rectangle du jeton : bornes en largeur, marge en hauteur.
        def box(a, b, pad):
            low, high = v + i * CHIP_H + pad, v + (i + 1) * CHIP_H - pad
            return [(u + dy + a, ROOT_Z + low + tilt * a), (u + dy + b, ROOT_Z + low + tilt * b), (u + dy + b, ROOT_Z + high + tilt * b), (u + dy + a, ROOT_Z + high + tilt * a)]

        half = CHIP_W / 2
        part.plate(box(-half, half, -0.022), layers["ink"], "ink")
        part.plate(box(-half + 0.055, half - 0.055, 0.026), layers["fill"], fill)
        for a, b in ((-0.22, -0.11), (0.09, 0.20)):
            part.plate(box(a, b, 0.026), layers["mark"], mark)


# Cette méthode permet de dessiner un jeton vu de face lorsqu'il vole : disque, encoches et cercle intérieur.
def coin(part, layers, u, v, radius, turn, color="paper"):
    center = (u, ROOT_Z + v)
    mark = "red" if color == "paper" else "paper"
    part.plate(disc(center, radius, 14, turn), layers["ink"], "ink")
    part.plate(disc(center, radius - 0.06, 14, turn), layers["fill"], color)
    for k in range(5):
        a = turn + 2 * math.pi * k / 5
        c, s = math.cos(a), math.sin(a)
        ring = [(radius - 0.05, -0.07), (radius - 0.05, 0.07), (radius * 0.62, 0.055), (radius * 0.62, -0.055)]
        part.plate([(center[0] + r * c - w * s, center[1] + r * s + w * c) for r, w in ring], layers["mark"], mark)
    part.plate(disc(center, radius * 0.50, 10, turn), layers["mark"], "ink")
    part.plate(disc(center, radius * 0.50 - 0.05, 10, turn), layers["core"], color)


# Jetons vus de face dans l'éclat : avance et hauteur depuis le bas de la pile, rayon, rotation, couleur. Le premier est
# calé contre la pile, les deux autres partent devant.
BURST = ((1.10, 0.30, 0.40, 0.5, "paper"), (1.42, 1.08, 0.34, 0.1, "red"), (0.98, 1.72, 0.32, 0.7, "paper"))


# Cette méthode permet de dessiner un étage de la pile, l'éclat de l'impact (origine : milieu du bas de la pile) ou les
# jetons tombés.
def chips(atlas, name):
    part = Sheet(atlas, name, JOINTS[name][2])
    if name == "ChipsA":
        tower(part, CHIPS_BACK, -0.35, 0, 4, 0)
        tower(part, CHIPS_BACK, 0.35, 0, 3, 1)
    elif name == "ChipsB":
        tower(part, CHIPS_FRONT, -0.38, 4 * CHIP_H, 4, 2)
        tower(part, CHIPS_FRONT, 0.42, 3 * CHIP_H, 5, 4)
    elif name == "ChipsC":
        tower(part, CHIPS_BACK, 1.20, 0, 7, 3)
        tower(part, CHIPS_BACK, 0.02, 8 * CHIP_H, 3, 5)
    elif name == "ChipsD":
        tower(part, CHIPS_FRONT, 0.84, 8 * CHIP_H, 4, 1)
        tower(part, CHIPS_FRONT, 0.40, 12 * CHIP_H, 3, 2)
        coin(part, CHIPS_FRONT, 0.44, 15 * CHIP_H + 0.40, 0.42, 0.3)
    elif name == "ChipsFloor":
        # Jetons éparpillés, posés sur le sol (origine : le sol, au milieu du tas)
        for u, v, count, seed in ((-1.06, 0, 1, 2), (-0.34, 0, 1, 0), (0.38, 0, 1, 1), (1.10, 0, 1, 0), (-0.62, CHIP_H, 1, 3), (0.20, CHIP_H, 1, 5), (-0.44, 2 * CHIP_H, 1, 1)):
            tower(part, CHIPS_BURST, u, v + 0.02, count, seed)
        coin(part, CHIPS_BURST, 1.02, 0.62, 0.38, 0.9, "red")
    else:
        # Complète le premier étage en un bloc plein, puis les jetons isolés
        tower(part, CHIPS_BURST, -0.35, 4 * CHIP_H, 2, 3)
        tower(part, CHIPS_BURST, 0.35, 3 * CHIP_H, 3, 5)
        for u, v, r, turn, color in BURST:
            coin(part, CHIPS_BURST, u, v, r, turn, color)
    return part


# Cette méthode permet de construire toutes les pièces du Chud lorsque la scène est vide. `version` : tête « A » ou « B ».
def build(collection, texture_path, version="A"):
    atlas, materials = make_materials(texture_path)
    parts = [head(atlas, version), tear(atlas, version), upper_torso(atlas, version), lower_torso(atlas)]
    thigh = leg(atlas, "RightUpperLeg", HIP_Z, HIP_R, KNEE_Z, KNEE_R, (0.01, 0.0))
    shin = leg(atlas, "RightLowerLeg", KNEE_Z, KNEE_R, ANKLE_Z, ANKLE_R, (0.0, 0.02))
    for right in (upper_arm(atlas), lower_arm(atlas), hand(atlas), thigh, shin, foot(atlas)):
        parts += [right, right.twin(right.name.replace("Right", "Left"))]
    parts += [chips(atlas, name) for name in CHIPS]
    parts += [drawn(atlas, name) for name in (*chud_props.DRAWN, *chud_front.DRAWN)] + [head_big(atlas, version)]
    objects = {part.name: part.build(materials, collection) for part in parts}
    for obj in objects.values():
        # Des feuilles à un dixième de stud l'une de l'autre se font de l'ombre : à couper aussi dans le jeu (CastShadow)
        obj.visible_shadow = False
    return objects, materials


# Cette méthode permet de construire les objets sans corps (bombe, explosion) avec les matériaux du personnage.
def build_objects(collection, materials):
    return chud_objects.build(collection, Atlas(COLORS, {"player": 0.0}), materials)


# Cette méthode permet de compter les triangles, les arêtes ouvertes, la hauteur et l'épaisseur lorsqu'on contrôle le modèle.
def report(objects):
    lines, body, props = {}, 0, 0
    for name, obj in objects.items():
        edges = {}
        for face in obj.data.polygons:
            for key in face.edge_keys:
                edges[key] = edges.get(key, 0) + 1
        lines[name] = {"triangles": len(obj.data.polygons), "openEdges": sum(1 for n in edges.values() if n != 2)}
        if name in PROPS:
            props += len(obj.data.polygons)
        else:
            body += len(obj.data.polygons)
    points = [objects[name].matrix_world @ v.co for name in BODY for v in objects[name].data.vertices]
    return {
        "bodyTriangles": body,
        "propTriangles": props,
        "height": round(max(p.z for p in points), 3),
        "lowest": round(min(p.z for p in points), 3),
        "thickness": round(max(p.x for p in points) - min(p.x for p in points), 3),
        "headWidth": round(max(v.co.y for v in objects["Head"].data.vertices) - min(v.co.y for v in objects["Head"].data.vertices), 3),
        "parts": lines,
    }
