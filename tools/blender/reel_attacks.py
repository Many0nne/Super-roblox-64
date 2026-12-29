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
from chud_sprites import Frame

FONT = r"C\:/Windows/Fonts/arialbd.ttf"
args = sys.argv[sys.argv.index("--") + 1 :]
OUT = os.path.abspath(args[0])
WANTED = args[1:] or ["impacts"]
os.makedirs(OUT, exist_ok=True)

SCALE = 48
FRAME = Frame(SCALE, 13, 12, 6, 3)
SKY, UNDER = np.array((206, 215, 226), np.float32), np.array((120, 104, 90), np.float32)
ZONE = np.array((255, 120, 40), np.float32)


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
        cells.append((cell(sprite, zones, ground=not move["air"]), f"{name} {round(shares[0][0] * 100)} %"))
        dark.append((cell(sprite, black=True, ground=not move["air"]), ""))
    rows = []
    for start in range(0, len(cells), 5):
        for group in (cells, dark):
            part = group[start : start + 5]
            rows += part + [(np.full_like(cells[0][0], 128), "")] * (5 - len(part))
    board("impacts_planche", rows, 5)
# --- Vidéos -----------------------------------------------------------------------------------------------------------------

WIDTH, HEIGHT = 1280, 720
VIEW_W, VIEW_H = WIDTH / SCALE, HEIGHT / SCALE
SOIL = np.array(((214, 197, 168), (166, 147, 126)), np.float32)
SKY_LINE = np.array((192, 202, 214), np.float32)
STATS = anims.game_stats()
# Mannequin : la boîte du premier personnage (5,2 studs de haut, 0,9 de part et d’autre de son centre)
DUMMY_H, DUMMY_HALF = 5.2, 0.9
DUMMY, STRUCK = np.array((150, 156, 168), np.float32), np.array((255, 236, 200), np.float32)
# Hauteur des pieds du Chud et places du mannequin (avance depuis le Chud au premier tick actif, hauteur de ses pieds)
SCENES = {
    "GroundNeutral": (0, [(2.9, 0)]), "TiltForward": (0, [(3.9, 0)]), "TiltUp": (0, [(0.5, 5.9)]), "TiltDown": (0, [(3.7, 0)]), "DashAttack": (0, [(3.2, 0)]),
    "SmashUp": (0, [(0.3, 6.1)]), "SmashDown": (0, [(3.5, 0), (-3.5, 0)]), "SmashForward": (0, [(4.4, 0)]), "LedgeAttack": (0, [(3.4, 0)]),
    "AirNeutral": (2.0, [(2.8, 0), (-2.8, 0)]), "AirForward": (2.4, [(3.6, 0)]), "AirBack": (2.4, [(-3.6, 0)]), "AirUp": (1.6, [(0.3, 7.3)]), "AirDown": (6.2, [(0.3, 0)]),
}


# Cette méthode permet de peindre le décor : ciel gradué tous les 5 studs, sol à bandes de 2,5 studs. `low` : bas du cadre.
def scenery(low):
    xs, ys = (np.arange(WIDTH) + 0.5) / SCALE - VIEW_W / 2, (np.arange(HEIGHT) + 0.5) / SCALE + low
    picture = np.empty((HEIGHT, WIDTH, 3), np.float32)
    picture[:] = SKY
    picture[:, np.abs((xs + 2.5) % 5 - 2.5) < 0.03] = SKY_LINE
    picture[np.abs((ys + 2.5) % 5 - 2.5) < 0.03] = SKY_LINE
    picture[ys < 0] = SOIL[(np.floor(xs / 2.5) % 2).astype(int)]
    picture[ys < -0.7] = UNDER
    return picture, xs, ys[:, None]


# Cette méthode permet de peindre un mannequin : une tête ronde sur un corps arrondi, plus clair quand le coup le touche.
def dummy(picture, xs, ys, x, y, struck):
    head = (xs - x) ** 2 + (ys - y - DUMMY_H + 0.85) ** 2 <= 0.85**2
    body = (np.abs(xs - x) <= DUMMY_HALF) & (ys >= y) & (ys <= y + DUMMY_H - 1.8)
    shape = head | body
    edge = shape & ~(np.roll(shape, 3, 0) & np.roll(shape, -3, 0) & np.roll(shape, 3, 1) & np.roll(shape, -3, 1))
    picture[shape] = STRUCK if struck else DUMMY
    picture[edge] = (70, 74, 84)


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
    # Élan de la ruée : la course, puis la décélération au sol du jeu
    x, speed, places = 0.0, STATS["runSpeed"] if name == "DashAttack" else 0.0, []
    for i in range(len(frames)):
        places.append(x)
        x += speed / 60
        if i >= len(before):
            speed = max(speed - STATS["groundDeceleration"] / 60, 0)
    first = len(before) + ticks + attacks.MOVES[name]["startup"]
    return [(pose, place - places[first], tick) for (pose, tick), place in zip(frames, places)]


# Cette méthode permet de monter la vidéo d'un coup, chaque passage deux fois ; un smash passe sans charge, puis à pleine charge.
def film(name):
    move, (height, dummies) = attacks.MOVES[name], SCENES[name]
    charges = (0, attacks.CHARGE_MAX) if name in SMASHES else (0,)
    poses, shots, labels = [], [], []
    for ticks in charges:
        frames = passage(name, ticks) * 2
        text = name + (" - pleine charge" if ticks else " - sans charge" if len(charges) > 1 else "")
        labels.append(f"drawtext=fontfile='{FONT}':text='{text}':x=16:y=14:fontsize=32:fontcolor=white:box=1:boxcolor=black@0.6:boxborderw=6:enable='between(n,{len(shots)},{len(shots) + len(frames) - 1})'")
        for pose, x, tick in frames:
            if pose not in poses:
                poses.append(pose)
            shots.append((poses.index(pose), x, tick - ticks))
    sprites = FRAME.sprites(poses)
    low = -1.4
    decor, xs, ys = scenery(low)
    command = ["ffmpeg", "-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{WIDTH}x{HEIGHT}", "-r", "60", "-i", "-", "-vf", ",".join(["vflip", *labels]), "-c:v", "libx264", "-threads", "4", "-preset", "veryfast", "-pix_fmt", "yuv420p", "-crf", "17", "-movflags", "+faststart", os.path.join(OUT, name.lower() + ".mp4")]
    pipe = subprocess.Popen(command, stdin=subprocess.PIPE)
    made = {}
    for shot in shots:
        index, x, tick = shot
        zones = [zone for zone in move["zones"] if zone["from"] <= tick <= zone["to"]]
        key = (index, round(x, 4), tuple(id(zone) for zone in zones))
        if key not in made:
            picture = decor.copy()
            for dx, dy in dummies:
                # Touché : une zone active recouvre le corps du mannequin
                hit = any(abs(dx - x - z["x"]) <= DUMMY_HALF + z.get("radius", z.get("halfWidth")) and height + z["y"] + z.get("radius", z.get("halfHeight")) >= dy and height + z["y"] - z.get("radius", z.get("halfHeight")) <= dy + DUMMY_H for z in zones)
                dummy(picture, xs, ys, dx, dy, hit)
            sprite = sprites[index]
            h, w, _ = sprite.shape
            x0, y0 = round((x - FRAME.root_x + VIEW_W / 2) * SCALE), round((height - FRAME.root_y - low) * SCALE)
            a, b, c, d = max(x0, 0), min(x0 + w, WIDTH), max(y0, 0), min(y0 + h, HEIGHT)
            part = sprite[c - y0 : d - y0, a - x0 : b - x0]
            picture[c:d, a:b] = picture[c:d, a:b] * (1 - part[..., 3:]) + part[..., :3]
            for zone in zones:
                u, v = xs - x - zone["x"], ys - height - zone["y"]
                area = u**2 + v**2 <= zone["radius"] ** 2 if "radius" in zone else (np.abs(u) <= zone["halfWidth"]) & (np.abs(v) <= zone["halfHeight"])
                picture[area] = picture[area] * 0.8 + ZONE * 0.2
            made[key] = np.clip(picture, 0, 255).astype(np.uint8).tobytes()
        pipe.stdin.write(made[key])
    pipe.stdin.close()
    if pipe.wait():
        raise RuntimeError("ffmpeg a échoué pour " + name)
    print("VIDEO", name, len(shots), "images")


SMASHES = ("SmashForward", *attacks.CHARGES)
ORDER = [*attacks.STRIKES, "SmashForward"]
for name in WANTED:
    if name.startswith("video:"):
        film(name[6:])
    elif name == "attaques":
        # Mêmes réglages d'encodage partout : les vidéos s'enchaînent sans être recomprimées
        listing = os.path.join(OUT, "attaques.txt")
        with open(listing, "w", encoding="utf-8") as file:
            file.writelines(f"file '{one.lower()}.mp4'\n" for one in ORDER)
        subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-f", "concat", "-safe", "0", "-i", listing, "-c", "copy", "-movflags", "+faststart", os.path.join(OUT, "attaques.mp4")], check=True)
        os.remove(listing)
    elif name in attacks.TRACKS:
        # Un dessin par changement de pose : couleur, zone de frappe pendant la fenêtre active, et silhouette dessous
        starts, length = anims.keys(name)
        move = attacks.MOVES.get(name)
        # Smash : sans charge, puis à pleine charge
        passes = (0, attacks.CHARGE_MAX) if name in attacks.CHARGES else (0,)
        cells, dark = [], []
        for ticks in passes:
            poses = [attacks.at_charge(pose, ticks) if move else pose for _, pose in starts]
            for (start, _), end, sprite in zip(starts, [at for at, _ in starts[1:]] + [length], FRAME.sprites(poses)):
                zones = [zone for zone in (move["zones"] if move else ()) if start < zone["to"] and end >= zone["from"]]
                if zones:
                    print("COUVERTURE", name, f"charge {ticks}", f"{start}-{end - 1}", [(round(share, 2), {k: float(v) for k, v in over.items()}) for share, over in (covered(sprite, zone) for zone in zones)])
                air = move and move["air"]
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
