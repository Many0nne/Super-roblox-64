# Pose nos zones de frappe sur les membres (issue #164) et ecrit src/shared/Characters/GroundMoves.json, lu par les deux kits.
# uv run --no-project --python 3.13 --with numpy python -I tools/reference/fit_hitboxes.py <references/hitboxes> [Personnage.Coup...] [--verifier]
# Depuis la racine du depot. Entree, hors du depot : <references/hitboxes>/membres/scripts (moteur de la reference, mesures, export de nos gestes par
# Lune). `--verifier` n'ecrit rien ; avec des noms de coups, seuls ceux-la sont refaits. L'avance du corps (`advance`) n'est pas retouchee.
#
# Taille et images d'une zone : celles de la reference. Sa place : sur le membre ou l'accessoire qui frappe dans NOTRE geste, qu'elle suit a chaque image
# (Shared.Combat.LimbZones). Le script ne choisit que l'endroit du membre, celui qui touche le mieux les memes cibles que la-bas, sur sa cible a
# dix boites et sur la notre (le Novice). Voir docs/combat.md, « Zones posees sur les membres ».
import json
import subprocess
import sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np

DEPOT = Path(__file__).resolve().parent.parent.parent
OUT = DEPOT / "src/shared/Characters/GroundMoves.json"
SCRIPTS = Path(sys.argv[1]).resolve() / "membres/scripts"
sys.path.insert(0, str(SCRIPTS))
import mesures as me  # noqa: E402
import moteur as mo  # noqa: E402

U = me.U
TIP, ROOT = (1, 2), (0, 1)
A, L, P, T, H = "Arm", "Leg", "Prop", "Trunk", "Head"
FAR, NEAR = (P, (.5, 1)), (P, (0, .5))
# Par zone : poses permises (membre, bornes de la place : 0 racine, 1 coude ou genou, 2 main ou pied ; accessoire : 0 prise, 1 bout), rayon
# (studs), premiere et derniere image. « Arm », « Leg » : le membre le plus tendu a cette image
ZONES = {"Novice": {
    "GroundNeutral": [([(A, TIP)], .93, 2, 3), ([(A, ROOT)], .93, 2, 3)],
    "TiltForward": [([(L, TIP)], .88, 9, 15), ([(L, ROOT)], .80, 9, 15), ([(L, ROOT), (T, None)], .56, 9, 15)],
    "TiltUp": [([(A, TIP)], 1.69, 5, 16), ([(A, ROOT), (T, None)], 1.05, 5, 16)],
    "TiltDown": [([(L, TIP)], .80, 8, 15), ([(L, ROOT)], .80, 8, 15)],
    "DashAttack": [([(L, (0, .2))], 1.45, 8, 28)],
    "SmashForward": [([(A, TIP)], 1.40, 16, 20), ([(A, ROOT), (T, None)], 1.05, 16, 20)],
    "SmashUp": [([(A, TIP)], 2.21, 7, 15)],
    "SmashDown": [([(L, TIP)], 1.20, 8, 12), ([(L, ROOT)], .84, 8, 12), ([(L, TIP)], 1.20, 19, 22), ([(L, ROOT)], .84, 19, 22)],
    "AirNeutral": [([("RightLeg", (.6, 2))], 1.40, 3, 36), ([("LeftLeg", (.6, 2))], 1.40, 3, 36), ([(L, (0, 0)), (T, None)], 1.51, 3, 36)],
    "AirForward": [([(L, TIP)], 1.57, 11, 26), ([(L, ROOT)], 1.28, 11, 26)],
    "AirBack": [([(L, TIP)], 1.69, 10, 13), ([(L, ROOT)], 1.40, 10, 13), ([(L, TIP)], 1.57, 14, 19), ([(L, ROOT)], 1.28, 14, 19)],
    "AirUp": [([(L, TIP)], 1.45, 2, 11), ([(L, ROOT)], 1.28, 2, 11)],
    "AirDown": [([(L, TIP)], 2.04, 10, 32), ([(L, ROOT)], 2.04, 10, 32)],
    "Grab": [([(A, (.5, 2))], 1.69, 6, 6)],
    "LedgeAttack": [([(L, TIP)], 1.63, 5, 10), ([(L, ROOT), (T, None)], .87, 5, 10)],
    "GetUpAttack": [([(H, None)], 1.16, 20, 26)],
}, "Chud": {
    "GroundNeutral": [([FAR], .95, 6, 9), ([NEAR, (A, TIP)], .69, 6, 9)],
    "TiltForward": [([FAR], 1.12, 15, 20), ([NEAR, (A, TIP)], .77, 15, 20)],
    "TiltUp": [([(P, (.2, 1))], 2.22, 5, 19)],
    "TiltDown": [([FAR], 1.03, 12, 19), ([NEAR, (A, TIP)], .77, 12, 19)],
    "DashAttack": [([(H, None)], 1.85, 5, 19), ([(T, None)], 1.24, 5, 19)],
    "SmashForward": [([FAR], 1.06, 12, 15), ([NEAR, (A, TIP)], .93, 12, 15), ([(A, ROOT), (T, None)], .66, 12, 15)],
    "SmashUp": [([(P, (.2, 1))], 1.70, 16, 18)],
    "SmashDown": [([FAR], .95, 9, 13), ([NEAR, (A, TIP)], .65, 9, 13), ([FAR], .95, 21, 23), ([NEAR, (A, TIP)], .65, 21, 23)],
    "AirNeutral": [([FAR], 1.40, 3, 36), ([(L, (.6, 2))], 1.40, 3, 36), ([(T, None)], 1.51, 3, 36)],
    "AirForward": [([(H, None)], 1.57, 11, 26), ([(T, None)], 1.28, 11, 26)],
    "AirBack": [([FAR], 1.69, 10, 13), ([NEAR, (A, TIP), (T, None)], 1.40, 10, 13), ([FAR], 1.57, 14, 19), ([NEAR, (A, TIP), (T, None)], 1.28, 14, 19)],
    "AirUp": [([FAR], 1.45, 2, 11), ([NEAR, (A, TIP), (A, ROOT)], 1.28, 2, 11)],
    "AirDown": [([FAR], 2.04, 10, 32), ([NEAR, (A, TIP), (T, None)], 2.04, 10, 32)],
    "Grab": [([(P, (.2, 1))], 1.69, 6, 6)],
    "LedgeAttack": [([FAR], 1.63, 5, 10), ([NEAR, (A, TIP), (T, None)], .87, 5, 10)],
    "GetUpAttack": [([FAR], 1.16, 20, 26)],
}}
# Fenetres ou une zone est decoupee : partie forte puis faible, coups successifs (`group`)
FORCES = {"DashAttack": 12, "AirNeutral": 11, "AirForward": 15, "AirUp": 5}
COUPS = {"AirDown": [(f, f + 1) for f in range(10, 32, 3)], "SmashDown": [(8, 13), (19, 23)]}
IMAGES = {"GetUpAttack": [(20, 21), (25, 26)]}


# Cette fonction permet de donner les points du membre a une image ; « Arm » et « Leg » : le plus tendu des deux.
def chain_of(points, limb):
    if limb not in (A, L):
        return points.get(limb)
    both = [points[s + limb] for s in ("Right", "Left") if s + limb in points]
    return max(both, key=lambda c: round(np.hypot(c[-1][0] - c[0][0], c[-1][1] - c[0][1]), 6)) if both else None


# Cette fonction permet de donner un point du membre d'apres sa place.
def at(chain, t):
    p = np.array(chain, float)
    if len(p) == 1:
        return p[0]
    k = min(int(t), len(p) - 2)
    return p[k] + (p[k + 1] - p[k]) * (t - k)


# Cette fonction permet de choisir la place des zones d'un coup : descente par zone depuis trois departs.
def job(arg):
    who, slot = arg
    d = me.load("gestes", who)
    # Cible de chez nous : le Novice, pour les deux personnages. Un kit ne se regle pas sur la posture de celui qui le porte
    rows, target = d["moves"][slot]["rows"], me.load("gestes", "Novice")["standing"]
    key, dy = me.MODELES[who][slot], me.heights(slot)
    ref = me.reference(key, slot)
    grab = slot == "Grab"
    ten = mo.target(mo.stand(), -1, grab)
    rects = [r for r in target if r["core"]] if grab else target
    act = [r["image"] for r in ref if r["O"] is not None]
    if len(act) > 10:
        act = act[:: 2 if len(act) < 20 else 3]
    dx, keep = me.DX[::2], slice(None, None, 2)
    O = {i: ref[i - 1]["O"][:, keep] for i in act}
    weight = np.ones((len(dy), 1)) if slot.startswith("Air") else np.where(dy == 0, 8, 1)[:, None]
    places = {}

    def maps(limb, t, radius, first, last):
        k = (limb, t, radius, first, last)
        if k not in places:
            out = {}
            for i in act:
                chain = chain_of(rows[i - 1]["points"], limb)
                if first <= i <= last and chain:
                    p = at(chain, t)
                    z = [dict(shape="cube", x=p[0], y=p[1], radius=radius)]
                    out[i] = (me.on_ours(z, rects, dx, dy), me.on_ten(z, ten, dx, dy))
            places[k] = out
        return places[k]

    choices = []
    for allowed, radius, first, last in ZONES[who][slot]:
        some = []
        for limb, span in allowed:
            step = .125 if limb == P else .1
            ts = [0] if span is None else np.arange(span[0], span[1] + 1e-6, step)
            some += [(limb, round(float(t), 3), radius, first, last) for t in ts]
        choices.append(some)
    level = (dy <= 0) & (dy >= -600) if slot.startswith("Air") else dy == 0

    def score(pick):
        sums = np.zeros((2, 2))
        far = [[], [], []]
        for i in act:
            got = [np.zeros_like(O[i]), np.zeros_like(O[i])]
            for z in pick:
                m = maps(*z).get(i)
                if m:
                    got[0] = got[0] | m[0]
                    got[1] = got[1] | m[1]
            shift = ref[i - 1]["avance"], rows[i - 1]["advance"] / U
            for k in (0, 1):
                # Une cible que l'original touche et pas nous coute deux fois plus que l'inverse
                both = (weight * (O[i] & got[k])).sum()
                sums[k] += both, both + ((weight * (O[i] & ~got[k])).sum() * 4 + (weight * (got[k] & ~O[i])).sum() * 2) / 3
                line = got[k][level].any(0)
                far[k].append(dx[line].max() + shift[1] if line.any() else -999)
            line = O[i][level].any(0)
            far[2].append(dx[line].max() + shift[0] if line.any() else -999)
        jac = sums[:, 0] / sums[:, 1]
        # L'allonge vecue en jeu : un stud d'ecart coute autant que 10 points de recouvrement
        return jac.mean() - .1 * abs(max(far[0]) - max(far[2])) * U

    # Le bout du membre qui frappe est dans une zone, a chaque image
    def covered(pick):
        limb = pick[0][0]
        for i in act:
            pts = rows[i - 1]["points"]
            tip = chain_of(pts, limb)
            mine = [z for z in pick if z[3] <= i <= z[4] and chain_of(pts, z[0])]
            if limb not in (P, H) and tip and not any(np.abs(at(chain_of(pts, z[0]), z[1]) - tip[-1]).max() <= z[2] for z in mine):
                return False
        return True

    best = None
    for start in range(3):
        pick = [c[[len(c) - 1, len(c) // 2, 0][start if n % 2 == 0 else 2 - start]] for n, c in enumerate(choices)]
        pick = [c[-1] if len(choices) < 5 and n % 2 == 0 and not covered(pick) else z for n, (c, z) in enumerate(zip(choices, pick))]
        value, moved = score(pick) - (0 if covered(pick) else 9), True
        while moved:
            moved = False
            for n, some in enumerate(choices):
                for z in some:
                    trial = pick[:n] + [z] + pick[n + 1:]
                    if z == pick[n] or not covered(trial):
                        continue
                    v = score(trial)
                    if v > value + 1e-6:
                        pick, value, moved = trial, v, True
        if best is None or value > best[0]:
            best = value, pick
    new = [dict(advance=r["advance"], zones=[]) for r in rows]
    for limb, t, radius, first, last in best[1]:
        for r in ref:
            i = r["image"]
            if r["O"] is not None and first <= i <= last:
                chain = chain_of(rows[i - 1]["points"], limb)
                if not chain:
                    continue
                p = at(chain, t)
                new[i - 1]["zones"].append(dict(shape="cube", x=p[0], y=p[1], radius=radius))
    return who, slot, best[1], me.measure(who, slot, new, target)


# Cette fonction permet d'ecrire les zones d'un coup : une par partie forte ou faible, par frappe d'un coup multiple.
def written(who, slot, pick):
    zones = []
    spans = COUPS.get(slot) or IMAGES.get(slot)
    for limb, t, radius, first, last in pick:
        cuts = [(first, last)]
        if slot in FORCES and who + slot != "ChudDashAttack":
            cuts = [(first, FORCES[slot] - 1), (FORCES[slot], last)]
        for n, (a, b) in enumerate(spans or cuts, 1):
            a, b = max(a, first), min(b, last)
            if a <= b:
                zone = {"from": a, "to": b, "limb": limb, "at": t, "radius": round(radius / U)}
                if slot in COUPS:
                    zone["group"] = n
                zones.append(zone)
    # Par frappe, puis le bout du membre avant sa racine
    return sorted(zones, key=lambda z: z["from"])


# Cette fonction permet de refaire les coups demandes, en parallele, et d'ecrire le fichier du jeu.
def main():
    sys.stdout.reconfigure(encoding="utf-8")
    asked = [a for a in sys.argv[2:] if not a.startswith("--")]
    jobs = [(who, slot) for who in ZONES for slot in ZONES[who] if not asked or f"{who}.{slot}" in asked]
    for export in [subprocess.Popen(["lune", "run", str(SCRIPTS / "exporter.luau"), who, str(me.DATA / f"gestes_{who}.json")], cwd=DEPOT) for who in ZONES]:
        if export.wait():
            sys.exit("export de nos gestes impossible")
    moves = json.loads(OUT.read_text("utf8"))
    with ProcessPoolExecutor(10) as pool:
        for who, slot, pick, m in pool.map(job, jobs):
            name = f"{who}.{slot}"
            old = moves.get(name) or moves.get(slot) or {}
            moves[name] = {"zones": written(who, slot, pick), **({"advance": old["advance"]} if "advance" in old and name != "Chud.LedgeAttack" else {})}
            print(f"{name:20s} " + "  ".join(f"{z[0]} {z[1]}" for z in pick) + f" | communes {m['coupF']:.0%} (notre cible {m['coupN']:.0%}), manquees {m['manqueF']:.0%} ({m['manqueN']:.0%})"
                  f" | devant {m['devantO']:.1f}, nous {m['devantN']:.1f} | derriere {m['derriereO']:.1f}, nous {m['derriereN']:.1f}")
    if "--verifier" not in sys.argv:
        kept = {k: v for k, v in moves.items() if "." in k or k == "ThrowBack"}
        lines = ",\n".join(f'"{k}":{json.dumps(v, separators=(",", ":"))}' for k, v in kept.items())
        OUT.write_text("{\n" + lines + "\n}\n", encoding="utf-8", newline="\n")


if __name__ == "__main__":
    main()
