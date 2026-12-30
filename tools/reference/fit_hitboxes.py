# Tire les zones et l'avance du corps de nos coups au sol, smashes et prises des mesures de la référence, dans ses unités (Shared.ReferenceScale).
# uv run --no-project --python 3.13 --with numpy python -I tools/reference/fit_hitboxes.py <references/coups> [--verifier]
# Entrée, hors du dépôt : scripts/ et data/mesure.json du relevé (zones, pose et avance image par image). Sortie :
# src/shared/Characters/GroundMoves.json, lu par les deux kits et par les outils du Chud. `--verifier` n'écrit rien.
#
# Une zone de la référence bouge à chaque image et frappe dix boîtes attachées aux membres ; la nôtre est fixe et frappe un
# rectangle. On ne recopie donc pas la zone : on cherche les zones fixes qui touchent les mêmes cibles, à chaque image, à chaque
# écart des pieds et à chaque hauteur. Voir docs/combat.md, « Zones tirées de la référence ».
import json
import sys
import types
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parent.parent.parent
OUT = ROOT / "src/shared/Characters/GroundMoves.json"
SOURCE = Path(sys.argv[1]).resolve()
sys.path.insert(0, str(SOURCE / "scripts"))
import figatree as fg  # noqa: E402
from coups_def import MOTIONS, SCRIPTS  # noqa: E402

# Les fonctions du relevé, sans lancer sa mesure (elle réécrirait ses fichiers)
ms = types.ModuleType("mesure")
ms.__file__ = str(SOURCE / "scripts/mesure.py")
exec(Path(ms.__file__).read_text("utf8").rsplit("\nmain()", 1)[0], ms.__dict__)

STUD = 5.2 / 447
# Boîte touchée de nos personnages debout, en unités (Characters.Novice, hurtboxes.Standing) : demi-largeur, hauteur
HALF, HEIGHT = 95, 412
# Écarts des pieds et hauteurs de la cible essayés (unités) ; au sol compte autant que toutes les hauteurs réunies
DX = np.arange(-880, 1101, 5)
DY = np.array([0, 60, 120, 180, 240, 300, 360, 420, 480, 540, 600, 660, 720])
GROUND_WEIGHT = len(DY) - 1
# Ce que coûte, en recouvrement, une unité d'écart sur l'allonge
EDGE_WEIGHT = 0.001

# Emplacement du kit -> piste de la référence, et découpage : pour chaque zone, première image, dernière image, et numéro de la
# zone de la référence dont elle part. BODY : la zone suit le corps ou le passage du membre, pas le membre qui frappe. L'ordre est celui
# de la priorité
BODY = "corps"
MOVES = {
    "GroundNeutral": ("Jab1", [(2, 3, 0), (2, 3, 1, BODY)]),
    "TiltForward": ("FTilt", [(9, 13, 1), (14, 16, 1), (8, 9, 0, BODY), (10, 17, 0, BODY)]),
    "TiltUp": ("UTilt", [(5, 6, 1), (7, 11, 1), (12, 16, 1), (5, 16, 0, BODY)]),
    "TiltDown": ("DTilt", [(5, 6, 1), (7, 7, 1), (8, 11, 1), (5, 11, 0, BODY)]),
    "DashAttack": ("DashAttack", [(8, 11, 0), (12, 28, 0)]),
    "LedgeAttack": ("CliffAttackQuick2", [(5, 6, 0), (7, 10, 0), (5, 10, 1, BODY)]),
    "GetUpAttack": ("DownAttackD", [(20, 20, 0), (21, 21, 0), (25, 25, 0), (26, 26, 0)]),
    "SmashForward": ("FSmash", [(16, 17, 1), (18, 18, 1), (19, 19, 1), (20, 20, 1), (16, 20, 0, BODY)]),
    "SmashUp": ("USmash", [(8, 11, 0), (12, 15, 0), (7, 8, 0, BODY)]),
    # Un seul balayage : la jambe devant, elle passe près du corps, puis derrière
    "SmashDown": (
        "DSmash",
        [(8, 8, 3), (9, 11, 1), (12, 16, 1), (8, 16, 0, BODY), (17, 20, 0, BODY), (19, 23, 3), (24, 27, 1), (28, 29, 1), (21, 29, 0, BODY)],
    ),
    "Grab": ("Catch", [(6, 6, 0)]),
    # Le corps de la cible qui tourne : dans le dos, devant, dans le dos, devant, puis au-dessus
    "ThrowBack": ("ThrowB", [(18, 20, 0), (23, 28, 0), (29, 35, 0), (37, 41, 0), (42, 45, 0)]),
}
# La saisie ne prend que la tête et le tronc de sa cible
GRABS = ("Grab",)


# Cette fonction permet de rejouer un coup de la référence : ses images, avec le trajet de chaque zone depuis l'image d'avant.
def played(key):
    file, flags, start = MOTIONS[key]
    frames, trans, end = fg.play(fg.DECOMP / f"{file}.c", flags)
    ticks, _ = ms.run(SCRIPTS.get(key, key), start, end)
    moved = (trans - trans[0])[:, 2]
    rows, previous = [], {}
    for image, tick in enumerate(ticks, 1):
        world, zones = frames[tick["piste"]], []
        for zone in tick["zones"]:
            center = (world[zone["articulation"]] @ np.array([zone["ox"], zone["oy"], zone["oz"], 1.0]))[:3]
            before = previous.get((zone["id"], zone["coup"]))
            path = [center] if before is None else [before + (center - before) * k / 4 for k in range(5)]
            zones.append({**zone, "chemin": path, "rayon": zone["taille"] / 2})
        previous = {(zone["id"], zone["coup"]): zone["chemin"][-1] for zone in zones}
        rows.append({"image": image, "avance": float(moved[tick["piste"]]), "zones": zones})
    return rows


# Cette fonction permet de dire quelles cibles une zone de chez nous touche : tableau (hauteurs, écarts).
def ours(x, y, radius):
    dx = np.maximum(np.abs(DX - x) - HALF, 0)[None, :]
    dy = np.maximum(np.maximum(DY - y, y - DY - HEIGHT), 0)[:, None]
    return dx * dx + dy * dy <= radius * radius


# Cette fonction permet de donner le recouvrement de nos zones et de la référence : cibles touchées par les deux, sur cibles touchées par
# l'une ou l'autre, toutes images, tous écarts et toutes hauteurs confondus.
def overlap(zones, images, truth):
    common = union = 0
    for image, want in zip(images, truth):
        have = np.zeros_like(want)
        for zone in zones:
            if zone["from"] <= image <= zone["to"]:
                have |= ours(zone["x"], zone["y"], zone["radius"])
        common += (have & want).sum()
        union += (have | want).sum()
    return common / union


# Cette fonction permet de noter des zones pendant la recherche : recouvrement où le sol compte autant que toutes les hauteurs réunies,
# moins ce que coûtent les écarts d'allonge.
def score(zones, images, truth, weight, advance):
    common = union = 0.0
    edges = [[], []]
    for image, want in zip(images, truth):
        have = np.zeros_like(want)
        for first, last, x, y, radius in zones:
            if first <= image <= last:
                have |= ours(x, y, radius)
        common += (weight * (have & want)).sum()
        union += (weight * (have | want)).sum()
        for edge, hit in zip(edges, (DX[want[0]], DX[have[0]])):
            edge.append((hit.min(), hit.max()) if len(hit) else (0, 0))
    want, have = np.array(edges[0]), np.array(edges[1])
    # Ce qu'un joueur apprend d'un coup : jusqu'où il touche devant (avance du corps comprise) et derrière, et ce qu'il en reste
    # à la dernière image
    far = lambda hits: (hits[:, 1] + advance).max()  # noqa: E731
    gaps = [far(want) - far(have), np.abs(want[:, 0] - have[:, 0]).mean(), want[-1, 1] - have[-1, 1]]
    return common / union - EDGE_WEIGHT * sum(abs(gap) for gap in gaps)


# Cette fonction permet de caler les zones d'un coup : départ sur la zone relevée, puis recherche pas à pas de la position qui touche
# les mêmes cibles. Le rayon relevé est gardé à 15 % près, le centre à 120 unités de côté et 60 de haut.
def fit(rows, layout, grab):
    active = [row for row in rows if row["zones"]]
    stand = ms.target(fg.play(fg.DECOMP / f"{MOTIONS['Wait'][0]}.c", 0)[0][0], grab)
    images = [row["image"] for row in active]
    # Attaquant sous la cible de `h` : la cible est à la hauteur h de ses pieds
    truth = [ms.reach(row["zones"], stand, DX, -DY) for row in active]
    weight = np.ones((len(DY), 1))
    weight[0] = GROUND_WEIGHT
    zones, sizes = [], []
    for first, last, index, *_ in layout:
        seen = [z["chemin"][-1] for row in active if first <= row["image"] <= last for z in row["zones"] if z["id"] == index]
        size = next(z["rayon"] for row in active for z in row["zones"] if z["id"] == index)
        middle = np.mean(seen, axis=0)
        zones.append([first, last, middle[2], middle[1], size])
        sizes.append(size)
    start = [list(zone) for zone in zones]
    advance = np.array([row["avance"] for row in active])
    best = score(zones, images, truth, weight, advance)
    for step in (40, 20, 10, 5, 2):
        moved = True
        while moved:
            moved = False
            for number in range(len(zones)):
                for channel, delta in ((2, step), (2, -step), (3, step), (3, -step), (4, step / 2), (4, -step / 2)):
                    trial = [list(zone) for zone in zones]
                    trial[number][channel] += delta
                    zone, origin = trial[number], start[number]
                    if abs(zone[4] / sizes[number] - 1) > 0.15 or abs(zone[2] - origin[2]) > 120 or abs(zone[3] - origin[3]) > 60:
                        continue
                    value = score(trial, images, truth, weight, advance)
                    if value > best + 1e-6:
                        best, zones, moved = value, trial, True
    return zones, images, truth


# Cette fonction permet de donner les écarts extrêmes où un coup touche une cible debout au sol, à une image.
def span(row):
    hit = DX[row[0]]
    return (int(hit.min()), int(hit.max())) if len(hit) else None


# Cette fonction permet de caler tous les coups de MOVES, de dire image par image ce qu'ils touchent, et d'écrire le fichier du jeu.
def main():
    sys.stdout.reconfigure(encoding="utf-8")
    data = {}
    for slot, (key, layout) in MOVES.items():
        rows = played(key)
        zones, images, truth = fit(rows, layout, slot in GRABS)
        entry = {
            "zones": [{"from": a, "to": b, "x": round(x), "y": round(y), "radius": round(r)} for a, b, x, y, r in zones],
        }
        for zone, spec in zip(entry["zones"], layout):
            if BODY in spec:
                zone["body"] = True
        # Avance du corps depuis l'appui, une valeur par image (déplacement donné par la piste, taille du modèle comprise)
        advance = [round(row["avance"], 1) for row in rows]
        if any(advance):
            entry["advance"] = advance
        data[slot] = entry
        print(f"{slot} ({key}) : recouvrement {overlap(entry['zones'], images, truth):.0%}")
        for image, want in zip(images, truth):
            have = np.zeros_like(want)
            for z in entry["zones"]:
                if z["from"] <= image <= z["to"]:
                    have |= ours(z["x"], z["y"], z["radius"])
            say = lambda s: "rien" if s is None else f"{s[0] * STUD:6.2f} à {s[1] * STUD:5.2f}"  # noqa: E731
            top = lambda m: DY[m.any(axis=1)].max() * STUD if m.any() else 0  # noqa: E731
            print(f"  image {image:2d} : référence {say(span(want))}, nous {say(span(have))} ; cible au plus haut {top(want):.1f} / {top(have):.1f}")
    if "--verifier" not in sys.argv:
        lines = ",\n".join(f'"{slot}":{json.dumps(entry, separators=(",", ":"))}' for slot, entry in data.items())
        OUT.write_text("{\n" + lines + "\n}\n", encoding="utf-8", newline="\n")


main()
