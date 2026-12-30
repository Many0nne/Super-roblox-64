# Tire les zones et l'avance du corps de nos coups au sol et en l'air, smashes et prises des mesures de la référence, dans ses unités (Shared.ReferenceScale).
# uv run --no-project --python 3.13 --with numpy python -I tools/reference/fit_hitboxes.py <references/coups> [--verifier]
# Entrée, hors du dépôt : scripts/ et data/mesure.json du relevé (zones, pose et avance image par image). Sortie :
# src/shared/Characters/GroundMoves.json, lu par les deux kits et par les outils du Chud. `--verifier` n'écrit rien.
# Coup pris chez un autre que le personnage moyen (issue #144) : persos/scripts/persos.py du même relevé, distances ramenées à notre taille.
#
# Une zone de la référence bouge à chaque image et frappe dix boîtes attachées aux membres ; la nôtre est fixe et frappe un
# rectangle. On ne recopie donc pas la zone : on cherche les zones fixes qui touchent les mêmes cibles, à chaque image, à chaque
# écart des pieds et à chaque hauteur. Voir docs/combat.md, « Zones tirées de la référence ».
import json
import sys
import types
from concurrent.futures import ProcessPoolExecutor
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

sys.path.append(str(SOURCE / "persos/scripts"))
import persos  # noqa: E402

STUD = 5.2 / 447
# Boîte touchée de nos personnages debout, en unités (Characters.Novice, hurtboxes.Standing) : demi-largeur, hauteur
HALF, HEIGHT = 95, 412
# Écarts des pieds et hauteurs de la cible essayés (unités) ; au sol compte autant que toutes les hauteurs réunies
DX = np.arange(-880, 1101, 5)
DY = np.array([0, 60, 120, 180, 240, 300, 360, 420, 480, 540, 600, 660, 720])
GROUND_WEIGHT = len(DY) - 1
# Coups aériens : la cible est aussi plus bas que l'attaquant, et aucune hauteur ne compte plus qu'une autre. L'allonge y est celle de la
# meilleure hauteur, l'attaquant de 0 à 600 unités (7 studs) au-dessus de la cible, comme dans le relevé
DY_AIR = np.arange(-720, 721, 40)
AIR_EDGE = (DY_AIR <= 0) & (DY_AIR >= -600)
# Ce que coûte, en recouvrement, une unité d'écart sur l'allonge
EDGE_WEIGHT = 0.001

# Emplacement du kit -> piste de la référence, et découpage : pour chaque zone, première image, dernière image, et numéro de la
# zone de la référence dont elle part. BODY : la zone suit le corps ou le passage du membre, pas le membre qui frappe. L'ordre est celui
# de la priorité ; la première n'est jamais BODY (le vérificateur de types prend les champs de la première zone pour modèle)
BODY = "corps"
MOVES = {
    "Novice.GroundNeutral": ("Jab1", [(2, 3, 0), (2, 3, 1, BODY)]),
    "Novice.TiltUp": ("UTilt", [(5, 6, 1), (7, 11, 1), (12, 16, 1), (5, 16, 0, BODY)]),
    "Novice.DashAttack": ("DashAttack", [(8, 11, 0), (12, 28, 0)]),
    "LedgeAttack": ("CliffAttackQuick2", [(5, 6, 0), (7, 10, 0), (5, 10, 1, BODY)]),
    "GetUpAttack": ("DownAttackD", [(20, 20, 0), (21, 21, 0), (25, 25, 0), (26, 26, 0)]),
    "Novice.SmashForward": ("FSmash", [(16, 17, 1), (18, 18, 1), (19, 19, 1), (20, 20, 1), (16, 20, 0, BODY)]),
    "Novice.SmashUp": ("USmash", [(8, 11, 0), (12, 15, 0), (7, 7, 0, BODY)]),
    "Grab": ("Catch", [(6, 6, 0)]),
    # Le corps de la cible qui tourne : dans le dos, devant, dans le dos, devant, puis au-dessus
    "ThrowBack": ("ThrowB", [(18, 20, 0), (23, 28, 0), (29, 35, 0), (37, 41, 0), (42, 45, 0)]),
}
# Coups aériens (lot 3) : une zone ne chevauche pas les deux forces d'un coup, la partie forte puis la faible
MOVES |= {
    "AirNeutral": ("AttackAirN", [(3, 10, 1), (3, 10, 0), (11, 36, 1), (11, 36, 0)]),
    # La jambe vrille : elle porte moins loin quand elle passe vers la caméra
    "AirForward": (
        "AttackAirF",
        [(11, 11, 1), (12, 14, 1), (11, 14, 0, BODY), (15, 16, 1), (17, 18, 1), (19, 23, 1), (24, 26, 1), (15, 26, 0, BODY)],
    ),
    "AirBack": (
        "AttackAirB",
        [(11, 11, 1), (10, 10, 1, BODY), (12, 13, 1), (10, 10, 0, BODY), (12, 13, 0, BODY), (14, 19, 1), (14, 19, 0, BODY)],
    ),
    "AirUp": (
        "AttackAirU",
        [(2, 2, 1), (3, 3, 1), (4, 4, 1), (2, 4, 0, BODY), (5, 5, 1), (6, 6, 1), (7, 8, 1), (9, 9, 1), (10, 11, 1), (5, 6, 0, BODY), (7, 11, 0, BODY)],
    ),
    # Huit coups : un groupe chacun, le pied et la jambe
    "AirDown": ("AttackAirD", [(first, first + 1, *part) for first in range(10, 32, 3) for part in ((1,), (0, BODY))]),
}
# Coups propres à un personnage (issue #144), nommés « personnage.emplacement » : chacun vient de celui de la référence dont le geste lui
# ressemble. Pourquoi lui : docs/combat.md, « Chacun son modèle »
MOVES |= {
    "Novice.TiltForward": ("Captain.FTilt", [(9, 15, 0), (9, 15, 1, BODY)]),
    "Novice.TiltDown": ("Captain.DTilt", [(9, 15, 1), (8, 8, 1, BODY), (9, 15, 0, BODY)]),
    # Deux coups de pied, devant puis derrière : la même cible peut prendre les deux
    "Novice.SmashDown": ("Captain.DSmash", [(10, 12, 1), (8, 12, 0, BODY), (8, 9, 1, BODY), (19, 22, 1), (19, 22, 0, BODY)]),
    "Chud.GroundNeutral": ("Link.Jab1", [(6, 7, 0), (8, 8, 0), (9, 9, 0), (6, 9, 1, BODY)]),
    "Chud.TiltForward": ("Link.FTilt", [(16, 16, 0), (15, 15, 0, BODY), (17, 17, 0), (18, 20, 0), (17, 20, 1, BODY)]),
    "Chud.TiltUp": ("Ness.UTilt", [(5, 7, 0), (8, 16, 0), (17, 19, 0)]),
    "Chud.TiltDown": ("Link.DTilt", [(12, 13, 0), (14, 16, 0), (17, 17, 0), (18, 19, 0), (12, 19, 1, BODY)]),
    "Chud.DashAttack": ("Pikachu.DashAttack", [(5, 9, 0), (10, 14, 0), (15, 18, 0), (19, 19, 0), (5, 18, 1, BODY)]),
    "Chud.SmashForward": ("Samus.FSmash", [(12, 15, 1), (12, 15, 0, BODY)]),
    "Chud.SmashUp": ("Donkey.USmash", [(16, 18, 0)]),
    "Chud.SmashDown": ("Link.DSmash", [(9, 9, 0), (10, 13, 0), (9, 13, 1, BODY), (21, 22, 0), (23, 23, 0), (21, 23, 1, BODY)]),
}
# Portée retirée devant lui (issue #144) : là-bas le corps se jette de plusieurs studs vers la cible, chez nous il reste sur sa trajectoire.
# Part gardée de l'avance des zones de devant, et distance retirée à toutes (unités)
PULLED = {"AirUp": lambda x: x * 0.62 if x > 0 else x, "AirDown": lambda x: x - 142}
# Zones du corps ou du passage remises sur ce que notre geste montre (issue #144) : emplacement -> numéro de la zone (à partir de 1) -> place
# (unités). Calées sur le corps de la référence, elles touchaient là où rien n'est dessiné. Contrôle : Footing.spec
SEATED = {
    "Novice.SmashForward": {5: (225, 150)},
    "Novice.SmashDown": {3: (105, 75)},
    "Chud.DashAttack": {5: (15, 240)},
    "AirUp": {10: (159, 404)},
    "AirDown": {2: (41, 88), 6: (48, -10), 8: (72, 0), 10: (65, -12), 12: (79, -19), 14: (131, 22), 16: (69, 80)},
    "LedgeAttack": {3: (48, 263)},
}
# Avance du corps que rien ne montre dans nos gestes : elle n'est pas reprise, la portée baisse d'autant
PLANTED = ("Novice.TiltUp",)
# Coup -> image où ses pieds retrouvent le sol : le corps est alors à sa place d'arrivée et n'avance plus
SETTLED = {"LedgeAttack": 24}
# Le corps de la référence recule d'un rien en se relevant : le nôtre, à genoux, reste où il s'est arrêté
STOPPED = ("Chud.DashAttack",)
# Coups multiples : chaque zone y touche de nouveau la même cible (`group`)
MULTIPLE = ("AirDown", "Novice.SmashDown", "Chud.SmashDown")
# La saisie ne prend que la tête et le tronc de sa cible
GRABS = ("Grab",)


# Cette fonction permet de donner la hauteur d'un personnage debout (tronc et tête, unités) lorsqu'on ramène ses distances à notre taille.
def tall(fighter):
    world = fighter.play(persos.find(fighter.idle), 1 if fighter.key == "Yoshi" else 0, 2)[0][0]
    top = 0
    for joint, solid, offset, size in fighter.boxes:
        if solid:
            corners = np.array([[a, b, c] for a in (-1, 1) for b in (-1, 1) for c in (-1, 1)]) * np.array(size) / 2 + offset
            top = max(top, (world[joint] @ np.c_[corners, np.ones(8)].T)[1].max())
    return top


# Cette fonction permet de rejouer un coup de la référence : ses images, avec le trajet de chaque zone depuis l'image d'avant.
def played(key):
    scale = 1.0
    if "." in key:
        name, move = key.split(".")
        fighter = persos.Fighter(name)
        file, script, flags = fighter.moves[move]
        frames, trans, end = fighter.play(file, flags)
        ticks = fighter.run(script, 0 if move == "DashAttack" else 1, end)
        scale = tall(persos.Fighter("Mario")) / tall(fighter)
    else:
        file, flags, start = MOTIONS[key]
        frames, trans, end = fg.play(fg.DECOMP / f"{file}.c", flags)
        ticks, _ = ms.run(SCRIPTS.get(key, key), start, end)
    moved = (trans - trans[0])[:, 2]
    rows, previous = [], {}
    for image, tick in enumerate(ticks, 1):
        world, zones = frames[tick["piste"]], []
        for zone in tick["zones"]:
            center = (world[zone["articulation"]] @ np.array([zone["ox"], zone["oy"], zone["oz"], 1.0]))[:3] * scale
            before = previous.get((zone["id"], zone["coup"]))
            path = [center] if before is None else [before + (center - before) * k / 4 for k in range(5)]
            zones.append({**zone, "chemin": path, "rayon": zone["taille"] / 2 * scale})
        previous = {(zone["id"], zone["coup"]): zone["chemin"][-1] for zone in zones}
        rows.append({"image": image, "avance": float(moved[tick["piste"]]) * scale, "zones": zones})
    return rows


# Cette fonction permet de donner les hauteurs de cible essayées pour un coup, le poids de chacune, et celles qui font son allonge.
def grid(key):
    if key.startswith("AttackAir"):
        return DY_AIR, np.ones((len(DY_AIR), 1)), AIR_EDGE
    weight = np.ones((len(DY), 1))
    weight[0] = GROUND_WEIGHT
    return DY, weight, DY == 0


# Cette fonction permet de dire quelles cibles une zone de chez nous touche : tableau (hauteurs, écarts).
def ours(x, y, radius, heights):
    dx = np.maximum(np.abs(DX - x) - HALF, 0)[None, :]
    dy = np.maximum(np.maximum(heights - y, y - heights - HEIGHT), 0)[:, None]
    return dx * dx + dy * dy <= radius * radius


# Cette fonction permet de donner le recouvrement de nos zones et de la référence : cibles touchées par les deux, sur cibles touchées par
# l'une ou l'autre, toutes images, tous écarts et toutes hauteurs confondus.
def overlap(zones, images, truth, heights):
    common = union = 0
    for image, want in zip(images, truth):
        have = np.zeros_like(want)
        for zone in zones:
            if zone["from"] <= image <= zone["to"]:
                have |= ours(zone["x"], zone["y"], zone["radius"], heights)
        common += (have & want).sum()
        union += (have | want).sum()
    return common / union


# Cette fonction permet de noter des zones pendant la recherche : recouvrement où le sol compte autant que toutes les hauteurs réunies,
# moins ce que coûtent les écarts d'allonge.
def score(zones, images, truth, weight, advance, heights, edged):
    common = union = 0.0
    edges = [[], []]
    for image, want in zip(images, truth):
        have = np.zeros_like(want)
        for first, last, x, y, radius in zones:
            if first <= image <= last:
                have |= ours(x, y, radius, heights)
        common += (weight * (have & want)).sum()
        union += (weight * (have | want)).sum()
        for edge, hit in zip(edges, (DX[want[edged].any(axis=0)], DX[have[edged].any(axis=0)])):
            edge.append((hit.min(), hit.max()) if len(hit) else (0, 0))
    want, have = np.array(edges[0]), np.array(edges[1])
    # Ce qu'un joueur apprend d'un coup : jusqu'où il touche devant (avance du corps comprise) et derrière, et ce qu'il en reste
    # à la dernière image
    far = lambda hits: (hits[:, 1] + advance).max()  # noqa: E731
    gaps = [far(want) - far(have), np.abs(want[:, 0] - have[:, 0]).mean(), want[-1, 1] - have[-1, 1]]
    if len(heights) == len(DY_AIR):
        # En l'air, la jambe balaie : l'allonge compte à chaque image, devant comme derrière
        gaps[2] = np.abs(want[:, 1] - have[:, 1]).mean()
    return common / union - EDGE_WEIGHT * sum(abs(gap) for gap in gaps)


# Cette fonction permet de caler les zones d'un coup : départ sur la zone relevée, puis recherche pas à pas de la position qui touche
# les mêmes cibles. Le rayon relevé est gardé à 15 % près, le centre à 120 unités de côté et 60 de haut.
def fit(rows, layout, key, grab):
    active = [row for row in rows if row["zones"]]
    stand = ms.target(fg.play(fg.DECOMP / f"{MOTIONS['Wait'][0]}.c", 0)[0][0], grab)
    images = [row["image"] for row in active]
    # Attaquant sous la cible de `h` : la cible est à la hauteur h de ses pieds
    heights, weight, edged = grid(key)
    truth = [ms.reach(row["zones"], stand, DX, -heights) for row in active]
    zones, sizes = [], []
    for first, last, index, *_ in layout:
        seen = [z["chemin"][-1] for row in active if first <= row["image"] <= last for z in row["zones"] if z["id"] == index]
        size = next(z["rayon"] for row in active for z in row["zones"] if z["id"] == index)
        middle = np.mean(seen, axis=0)
        zones.append([first, last, middle[2], middle[1], size])
        sizes.append(size)
    start = [list(zone) for zone in zones]
    advance = np.array([row["avance"] for row in active])
    best = score(zones, images, truth, weight, advance, heights, edged)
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
                    value = score(trial, images, truth, weight, advance, heights, edged)
                    if value > best + 1e-6:
                        best, zones, moved = value, trial, True
    return zones, images, truth


# Cette fonction permet de donner les écarts extrêmes où un coup touche une cible debout, à une image (en l'air : à la meilleure hauteur).
def span(row, edged):
    hit = DX[row[edged].any(axis=0)]
    return (int(hit.min()), int(hit.max())) if len(hit) else None


# Cette fonction permet de caler un coup de MOVES et de dire image par image ce qu'il touche : son entrée du fichier, et le compte rendu.
def settle(slot):
    key, layout = MOVES[slot]
    rows = played(key)
    heights, _, edged = grid(key)
    zones, images, truth = fit(rows, layout, key, slot in GRABS)
    entry = {
        "zones": [{"from": a, "to": b, "x": round(x), "y": round(y), "radius": round(r)} for a, b, x, y, r in zones],
    }
    for number, (zone, spec) in enumerate(zip(entry["zones"], layout), 1):
        if slot in PULLED:
            zone["x"] = round(PULLED[slot](zone["x"]))
        if number in SEATED.get(slot, {}):
            zone["x"], zone["y"] = SEATED[slot][number]
        if BODY in spec:
            zone["body"] = True
        if slot in MULTIPLE:
            zone["group"] = next(z["coup"] for row in rows if row["image"] == zone["from"] for z in row["zones"] if z["id"] == spec[2])
    # Avance du corps depuis l'appui, une valeur par image (déplacement donné par la piste, taille du modèle comprise)
    advance = [round(row["avance"], 1) for row in rows]
    if slot in SETTLED:
        landed = SETTLED[slot]
        advance = [round(value * advance[-1] / advance[landed - 1], 1) if image < landed else advance[-1] for image, value in enumerate(advance, 1)]
    if slot in STOPPED:
        advance = np.maximum.accumulate(advance).tolist()
    if any(advance) and slot not in PLANTED:
        entry["advance"] = advance
    said = [f"{slot} ({key}) : recouvrement {overlap(entry['zones'], images, truth, heights):.0%}"]
    for image, want in zip(images, truth):
        have = np.zeros_like(want)
        for z in entry["zones"]:
            if z["from"] <= image <= z["to"]:
                have |= ours(z["x"], z["y"], z["radius"], heights)
        say = lambda s: "rien" if s is None else f"{s[0] * STUD:6.2f} à {s[1] * STUD:5.2f}"  # noqa: E731
        ends = lambda m: "/".join(f"{h * STUD:.1f}" for h in (heights[m.any(axis=1)].min(), heights[m.any(axis=1)].max())) if m.any() else "rien"  # noqa: E731
        said.append(f"  image {image:2d} : référence {say(span(want, edged))}, nous {say(span(have, edged))} ; cible au plus bas et au plus haut {ends(want)}, nous {ends(have)}")
    return entry, "\n".join(said)


# Cette fonction permet de caler tous les coups de MOVES, en parallèle, et d'écrire le fichier du jeu.
def main():
    sys.stdout.reconfigure(encoding="utf-8")
    with ProcessPoolExecutor(8) as pool:
        done = dict(zip(MOVES, pool.map(settle, MOVES)))
    for _, said in done.values():
        print(said)
    if "--verifier" not in sys.argv:
        lines = ",\n".join(f'"{slot}":{json.dumps(entry, separators=(",", ":"))}' for slot, (entry, _) in done.items())
        OUT.write_text("{\n" + lines + "\n}\n", encoding="utf-8", newline="\n")


if __name__ == "__main__":
    main()
