# Planches et vidéos des coups du Chud, à vitesse réelle, avec la zone de frappe du kit et un mannequin à la bonne distance.
# blender -b --factory-startup -P tools/blender/reel_attacks.py -- <dossier de sortie> [impacts|<piste>|video:<coup>|attaques ...]
# `impacts` : tous les impacts, couleur et noir ; `<piste>` : planche d'une piste ; `video:<coup>` : sa vidéo ; `attaques` : toutes
# les vidéos déjà montées, à la suite. Les dessins déjà rendus sont relus (chud_sprites.py).
import os
import subprocess
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import chud_anims as anims
import chud_attacks as attacks
import chud_objects as things
import chud_states as states
from chud_scene import FONT, FRAME, HURT_H, HURT_HALF, SCALE, SKY, UNDER, ZONE, join, record

args = sys.argv[sys.argv.index("--") + 1 :]
# `--serre` : planches de travail cadrées de près
TIGHT = "--serre" in args
args = [arg for arg in args if arg != "--serre"]
OUT = os.path.abspath(args[0])
WANTED = args[1:] or ["impacts"]
os.makedirs(OUT, exist_ok=True)


# Cette méthode permet de savoir quels pixels d'un dessin sont dans une zone de frappe.
def inside(zone):
    y = (np.arange(FRAME.width * SCALE) + 0.5) / SCALE - FRAME.root_x
    z = ((np.arange(FRAME.height * SCALE) + 0.5) / SCALE - FRAME.root_y)[:, None]
    if zone["shape"] == "circle":
        return (y - zone["x"]) ** 2 + (z - zone["y"]) ** 2 <= zone["radius"] ** 2
    return (np.abs(y - zone["x"]) <= zone["halfWidth"]) & (np.abs(z - zone["y"]) <= zone["halfHeight"])


# Cette méthode permet de mesurer un dessin contre une zone : part couverte, et distance (studs) dont la zone dépasse le dessin.
def covered(sprite, zone):
    drawn, area = sprite[..., 3] > 0.5, inside(zone)
    share = float(drawn[area].mean())
    ys, zs = np.nonzero(drawn.any(axis=0))[0], np.nonzero(drawn.any(axis=1))[0]
    az, ay = np.nonzero(area)
    over = {"avant": ay.max() - ys.max(), "arrière": ys.min() - ay.min(), "haut": az.max() - zs.max(), "bas": zs.min() - az.min()}
    return share, {side: round(value / SCALE, 2) for side, value in over.items() if value > 0}


# Cette méthode permet de poser un dessin sur un fond uni avec le sol, en couleur ou en noir, zones de frappe en léger.
def cell(sprite, zones=(), black=False, ground=True):
    h, w, _ = sprite.shape
    picture = np.empty((h, w, 3), np.float32)
    picture[:] = SKY
    level = int(FRAME.root_y * SCALE)
    if ground:
        picture[level - 2 : level] = UNDER
    alpha = sprite[..., 3:]
    picture = picture * (1 - alpha) + (0 if black else sprite[..., :3])
    for zone in zones:
        area = inside(zone)
        edge = area & ~(np.roll(area, 2, 0) & np.roll(area, -2, 0) & np.roll(area, 2, 1) & np.roll(area, -2, 1))
        picture[area] = picture[area] * 0.82 + ZONE * 0.18
        picture[edge] = ZONE
    if TIGHT:
        return picture[int((FRAME.root_y - 1.2) * SCALE) : int((FRAME.root_y + 7.4) * SCALE), int((FRAME.root_x - 3.6) * SCALE) : int((FRAME.root_x + 4.6) * SCALE)]
    return picture


# Cette méthode permet d'assembler des cases étiquetées en une planche.
def board(name, cells, columns, size=20):
    h, w, _ = cells[0][0].shape
    rows = -(-len(cells) // columns)
    picture = np.full((rows * (h + 4), columns * (w + 4), 3), 128, np.float32)
    labels = []
    for i, (cell_, label) in enumerate(cells):
        r, c = divmod(i, columns)
        top = (rows - 1 - r) * (h + 4)
        picture[top : top + h, c * (w + 4) : c * (w + 4) + w] = cell_
        if label:
            labels.append(f"drawtext=fontfile='{FONT}':text='{label}':expansion=none:x={c * (w + 4) + 6}:y={r * (h + 4) + 6}:fontsize={size}:fontcolor=white:box=1:boxcolor=black@0.6:boxborderw=4")
    raw = np.clip(picture[::-1], 0, 255).astype(np.uint8)
    command = ["ffmpeg", "-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{raw.shape[1]}x{raw.shape[0]}", "-i", "-"]
    subprocess.run([*command, *(["-vf", ",".join(labels)] if labels else []), "-frames:v", "1", os.path.join(OUT, name + ".png")], input=raw.tobytes(), check=True)


if "impacts" in WANTED:
    names = list(attacks.STRIKES)
    poses = [attacks.at_charge(attacks.TRACKS[name][1][1], 0) for name in names] + [anims.at_level(anims.SHOVE, 0)]
    cells, dark = [], []
    for name, sprite in zip([*names, "SmashForward"], FRAME.sprites(poses)):
        move = attacks.MOVES[name]
        first = move["startup"] + 1
        zones = [zone for zone in move["zones"] if zone["from"] <= first]
        shares = [covered(sprite, zone) for zone in zones]
        print("COUVERTURE", name, [(round(share, 2), over) for share, over in shares])
        cells.append((cell(sprite, zones, ground=not move["air"]), f"{name} {round(shares[0][0] * 100)} %" if shares else name))
        dark.append((cell(sprite, black=True, ground=not move["air"]), ""))
    rows = []
    for start in range(0, len(cells), 5):
        for group in (cells, dark):
            part = group[start : start + 5]
            rows += part + [(np.full_like(cells[0][0], 128), "")] * (5 - len(part))
    board("impacts_planche", rows, 5)
# --- Vidéos -----------------------------------------------------------------------------------------------------------------

STATS = anims.game_stats()
# Hauteur des pieds du Chud et places du mannequin (avance depuis le Chud au premier tick actif, hauteur de ses pieds)
SCENES = {
    "GroundNeutral": (0, [(2.9, 0)]), "TiltForward": (0, [(3.9, 0)]), "TiltUp": (0, [(0.5, 5.9)]), "TiltDown": (0, [(3.7, 0)]), "DashAttack": (0, [(3.2, 0)]),
    "SmashUp": (0, [(0.3, 6.1)]), "SmashDown": (0, [(3.5, 0), (-3.5, 0)]), "SmashForward": (0, [(4.4, 0)]), "LedgeAttack": (0, [(3.4, 0)]), "GetUpAttack": (0, [(4.4, 0), (-4.4, 0)]),
    "AirNeutral": (2.0, [(3.4, 0), (-2.6, 0)]), "AirForward": (2.4, [(5.6, 0)]), "AirBack": (2.4, [(-5.2, 0)]), "AirUp": (1.6, [(1.5, 7.6)]), "AirDown": (5.2, [(3.6, 0)]),
}


# Cette méthode permet de décrire un passage image par image : dessin, avance du corps, tick du coup (à partir de 1, charge
# comprise ; 0 hors du coup) et charge. Au sol il repart du repos, en l'air de la chute ; la ruée arrive en courant.
def passage(name, ticks):
    air = attacks.MOVES[name]["air"]
    # Cette méthode permet de lire `count` images d'une piste en boucle.
    def looped(track, count):
        clip = anims.clip(track)
        return [clip[i % len(clip)] for i in range(count)]

    if name == "SmashForward":
        level, charging = anims.at_level, anims.clip("SmashForwardCharge")
    else:
        level, charging = attacks.at_charge, anims.clip(attacks.CHARGES[name]) if name in attacks.CHARGES else []
    before, after = (looped("Fall", 18), looped("Fall", 18)) if air else (looped("Run", 18) if name == "DashAttack" else looped("Idle", 26), looped("Idle", 34))
    main = charging[:ticks] + [level(pose, ticks) for pose in anims.clip(name)]
    frames = [(pose, 0) for pose in before] + [(pose, i + 1) for i, pose in enumerate(main)] + [(pose, 0) for pose in after]
    # Élan de la ruée : la course jusqu'à la fin de la frappe, puis le freinage des actions du jeu
    x, speed, places = 0.0, STATS["runSpeed"] if name == "DashAttack" else 0.0, []
    for i in range(len(frames)):
        places.append(x)
        x += speed / 60
        if i >= len(before) + attacks.MOVES[name]["startup"] + attacks.MOVES[name]["active"]:
            speed = max(speed - STATS["actionDeceleration"] / 60, 0)
    first = len(before) + ticks + attacks.MOVES[name]["startup"]
    return [(pose, place - places[first], tick) for (pose, tick), place in zip(frames, places)]


# Cette méthode permet de monter la vidéo d'un coup, chaque passage deux fois ; un smash passe sans charge, puis à pleine charge.
def film(name):
    move, (height, dummies) = attacks.MOVES[name], SCENES[name]
    charges = (0, attacks.CHARGE_MAX) if name in SMASHES else (0,)
    frames = []
    for ticks in charges:
        text = name + (" - pleine charge" if ticks else " - sans charge" if len(charges) > 1 else "")
        for pose, x, tick in passage(name, ticks) * 2:
            zones = [zone for zone in move["zones"] if zone["from"] <= tick - ticks <= zone["to"]]
            struck = []
            for dx, dy in dummies:
                # Touché : une zone active recouvre la boîte touchée du mannequin
                hit = any(abs(dx - x - z["x"]) <= HURT_HALF + z.get("radius", z.get("halfWidth")) and height + z["y"] + z.get("radius", z.get("halfHeight")) >= dy and height + z["y"] - z.get("radius", z.get("halfHeight")) <= dy + HURT_H for z in zones)
                struck.append((dx, dy, hit))
            frames.append({"actors": [(pose, round(x, 4), height, 1)], "dummies": struck, "zones": [(zone, round(x, 4), height, 1) for zone in zones], "text": text})
    record(os.path.join(OUT, name.lower() + ".mp4"), frames)


SMASHES = ("SmashForward", *attacks.CHARGES)
ORDER = [*attacks.STRIKES, "SmashForward"]
for name in WANTED:
    if name.startswith("video:"):
        film(name[6:])
    elif name == "attaques":
        join(OUT, [one.lower() for one in ORDER], "attaques")
    elif name == "objets":
        shown = ["NukeBomb", "NukeTitle", *(drawing for _, drawing in things.BLAST)]
        zone = {"shape": "circle", "x": 0.0, "y": things.LIFT, "radius": things.BLAST_R}
        sprites = FRAME.sprites([{"object": one} for one in shown])
        for one, sprite in zip(shown[2:], sprites[2:]):
            print("COUVERTURE", one, round(covered(sprite, zone)[0], 2))
        colored = [(cell(sprite, [zone] if one.startswith("Blast") else (), ground=False), one) for one, sprite in zip(shown, sprites)]
        board("objets_planche", colored + [(cell(sprite, black=True, ground=False), "") for sprite in sprites], len(shown))
    elif name in attacks.TRACKS or name in states.TRACKS or name == "SmashForward":
        # Un dessin par changement de pose : couleur, zone de frappe pendant la fenêtre active, et silhouette dessous
        starts, length = anims.keys(name)
        move = attacks.MOVES.get(name)
        # Smash : sans charge, puis à pleine charge
        passes = (0, attacks.CHARGE_MAX) if name in SMASHES else (0,)
        level = anims.at_level if name == "SmashForward" else attacks.at_charge
        cells, dark = [], []
        for ticks in passes:
            poses = [level(pose, ticks) if move else pose for _, pose in starts]
            for (start, _), end, sprite in zip(starts, [at for at, _ in starts[1:]] + [length], FRAME.sprites(poses)):
                if states.is_mirrored(name, start):
                    # En miroir autour de ses pieds
                    shift = round((FRAME.width - 2 * FRAME.root_x) * SCALE)
                    sprite = np.roll(sprite[:, ::-1], -shift, axis=1)
                zones = [zone for zone in (move["zones"] if move else ()) if start < zone["to"] and end >= zone["from"]]
                if zones:
                    print("COUVERTURE", name, f"charge {ticks}", f"{start}-{end - 1}", [(round(share, 2), {k: float(v) for k, v in over.items()}) for share, over in (covered(sprite, zone) for zone in zones)])
                air = move and move["air"] or name in states.OFF_GROUND
                cells.append((cell(sprite, zones, ground=not air), f"{start}-{end - 1}" + (" pleine charge" if ticks else "")))
                dark.append((cell(sprite, black=True, ground=not air), ""))
        columns = min(len(cells), 6)
        rows = []
        for start in range(0, len(cells), columns):
            for group in (cells, dark):
                part = group[start : start + columns]
                rows += part + [(np.full_like(cells[0][0], 128), "")] * (columns - len(part))
        board(name.lower() + "_planche", rows, columns)
print("RENDU", OUT, WANTED)
