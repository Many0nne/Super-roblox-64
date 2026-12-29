# Vidéos du Chud en déplacement, à vitesse réelle : parcours complet et une vidéo par état, avec la trajectoire du jeu ;
# planche (trait et noir) de chaque piste de déplacement.
# blender -b --factory-startup -P tools/blender/reel_chud.py -- <dossier de sortie> [parcours|planches|<piste en minuscules> ...]
# `planches:FastFall,Land` : ces planches seulement.
#
# Chaque dessin est rendu une seule fois sur fond transparent, puis posé image par image sur un décor peint. La simulation
# suit `Shared.Movement` (départ de course, sauts dirigés, chute) avec les valeurs du premier personnage, sur un sol plat.
import hashlib
import math
import os
import subprocess
import sys
import tempfile

import bpy
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import chud_anims as anims
import chud_model as model
import stage

FONT = r"C\:/Windows/Fonts/arialbd.ttf"
args = sys.argv[sys.argv.index("--") + 1 :]
OUT = os.path.abspath(args[0])
STATES = ("Walk", "Skid", "JumpSquat", "Jump", "JumpBack", "AirJump", "AirJumpBack", "Fall", "FastFall", "Land", "RunStart", "SkidRecover", "LandRecover")
WANTED = args[1:] or ["parcours", "planches", *(name.lower() for name in STATES)]

WIDTH, HEIGHT = 1280, 720
# Dessins : pixels par stud à l'écran (cadre de 11,25 studs de haut, rendu deux fois plus fin), cadre d'un dessin (studs) et
# place de la racine dans ce cadre (depuis le bas à gauche)
SCALE, FINE, FRAME_W, FRAME_H, ROOT_X, ROOT_Y = 64, 2, 10, 9, 5.0, 1.0
SKY, SKY_LINE = np.array((206, 215, 226), np.float32), np.array((190, 200, 213), np.float32)
SOIL = np.array(((214, 197, 168), (166, 147, 126)), np.float32)
UNDER, TRAIL = np.array((120, 104, 90), np.float32), np.array((232, 120, 60), np.float32)


STATS = anims.game_stats()


# Cette méthode permet de rapprocher une vitesse de sa cible d'au plus `step` lorsqu'un tick passe.
def approach(value, target, step):
    return min(value + step, target) if value < target else max(value - step, target)


# Cette méthode permet de rejouer des entrées (ticks, direction, course, saut, bas) lorsqu'on veut la suite des images :
# position, sens du regard, dessin et piste. `saut` : "haut" (tenu) ou "court", pressé au premier tick du segment. Mêmes
# étapes que `Movement.step` : actions, vitesses, déplacement, état nommé. `keep` : il garde son regard au lieu de se tourner vers
# la direction tenue. C'est l'hypothèse des sauts arrière, que le moteur ne permet pas encore (issue #67) : un saut est dit
# arrière quand il part à l'opposé du regard. `note` s'affiche en haut à droite.
def simulate(inputs, x=0.0, y=0.0):
    s = STATS
    vx = vy = 0.0
    grounded, falling_fast, air_jumping, high, backwards = y <= 0, False, False, True, False
    squat = landing = dash = 0
    air_jumps, facing, shown = s["airJumps"], 1, 1.0
    state, origin, ticks = "Idle" if grounded else "Fall", None, -1
    frames = []
    for length, move, run, jump, down, keep, note in inputs:
        for i in range(length):
            press = jump if i == 0 else None
            facing = move if move and not keep else facing
            # Actions
            if grounded:
                landing = max(landing - 1, 0)
                if squat:
                    squat -= 1
                    if not squat:
                        vy, vx, grounded, dash = s["jumpSpeed"] if high else s["shortHopSpeed"], s["jumpDriftSpeed"] * move, False, 0
                        backwards = move * facing < 0
                elif press:
                    landing, squat, high = 0, int(s["jumpSquatTicks"]), press == "haut"
            elif press and air_jumps:
                vy, vx, air_jumps, air_jumping, falling_fast = s["airJumpSpeed"], s["airJumpRelaunchSpeed"] * move, air_jumps - 1, True, False
                backwards = move * facing < 0
            # Vitesse horizontale : départ de course, course ou marche, freinage ; en l'air, contrôle limité
            if grounded:
                if not (run and move and not squat) or vx * move < 0:
                    dash = 0
                elif dash or abs(vx) <= s["walkSpeed"]:
                    dash += 1
                if dash:
                    if dash == 1:
                        vx = move * s["dashSpeed"]
                    elif dash >= s["dashTicks"]:
                        dash, vx = 0, move * s["runSpeed"]
                    elif dash > s["dashHoldTicks"]:
                        vx = approach(vx, 0, s["dashDeceleration"] / 60)
                else:
                    braking = s["jumpSquatDeceleration"] if squat else s["groundDeceleration"]
                    target = move * s["runSpeed" if run else "walkSpeed"]
                    rate = braking if not move or abs(vx) > abs(target) else s["groundAcceleration"]
                    vx = approach(vx, target, (s["turnDeceleration"] if vx * move < 0 else rate) / 60)
            else:
                target = move * s["airMaxSpeed"]
                rate = s["airAcceleration"] if move and vx * move <= abs(target) else s["airDeceleration"]
                vx = approach(vx, target, rate / 60)
                # Vitesse verticale : la chute rapide part dès qu'il descend, bas tenu
                vy = max(vy - s["gravity"] / 60, -s["maxFallSpeed"])
                falling_fast = falling_fast or (down and vy <= 0)
                vy = -s["fastFallSpeed"] if falling_fast else vy
                y += vy / 60
                if y <= 0 and vy <= 0:
                    y, vy, grounded, landing = 0.0, 0.0, True, int(s["landingTicks"])
                    air_jumps, air_jumping, falling_fast = s["airJumps"], False, False
            x += vx / 60
            # État nommé
            before = state
            if not grounded:
                state = "FastFall" if falling_fast else ("AirJump" if air_jumping else "Jump") if vy > 0 else "Fall"
            elif squat or landing:
                state = "JumpSquat" if squat else "Land"
            elif abs(vx) > s["walkSpeed"] + 1e-6 and vx * move <= 0:
                state = "Skid"
            else:
                state = "Idle" if not move else "Run" if run else "Walk"
            ticks += 1
            if state != before:
                origin, ticks = before, 0
            # Piste d'entrée selon l'état d'origine, puis piste de l'état ; cadence fixe, marche et course comprises
            lead = anims.LEADS.get(state, {}).get(origin)
            if lead and ticks < len(CLIPS[lead]):
                name, at = lead, ticks
            else:
                name, at = state, ticks - (len(CLIPS[lead]) if lead else 0)
            if backwards and name in ("Jump", "AirJump"):
                name += "Back"
            clip = CLIPS[name]
            at = at % len(clip) if anims.LOOPS[name] else min(at, len(clip) - 1)
            # Demi-tour affiché : la feuille pivote pendant TURN_TIME
            shown = approach(shown, float(facing), 2 / max(round(s["turnTime"] * 60), 1))
            frames.append({"x": x, "y": y, "vx": vx, "turn": math.sin(shown * math.pi / 2), "drawing": clip[at], "clip": name, "note": note})
    return frames


# Dessins : liste des poses différentes, et pour chaque piste le numéro du dessin à chaque image
POSES, CLIPS = [], {}
for track in ("Idle", "Walk", "Run", *STATES[1:]):
    CLIPS[track] = []
    for ticks_held, drawn in anims.TRACKS[track]:
        drawn = anims.drawing(drawn)
        if drawn not in POSES:
            POSES.append(drawn)
        CLIPS[track] += [POSES.index(drawn)] * ticks_held


# Cette méthode permet de rendre chaque dessin sur fond transparent, ou de relire ceux d'un passage précédent tant que ni le
# modèle ni les pistes n'ont changé. Rend des images (hauteur, largeur, RVB prémultiplié et opacité), origine en bas.
def sprites():
    digest = hashlib.sha256(repr((SCALE, FINE, FRAME_W, FRAME_H, ROOT_X, ROOT_Y)).encode())
    for name in ("chud_model.py", "chud_anims.py", "lineart.py", "rigid_rig.py", "lowpoly.py", "stage.py"):
        with open(os.path.join(HERE, name), "rb") as file:
            digest.update(file.read())
    folder = os.path.join(tempfile.gettempdir(), "chud_dessins", digest.hexdigest()[:16])
    os.makedirs(folder, exist_ok=True)
    paths = [os.path.join(folder, f"{i:03d}.png") for i in range(len(POSES))]
    if not all(os.path.exists(path) for path in paths):
        scene = stage.reset(FRAME_W * SCALE * FINE, FRAME_H * SCALE * FINE)
        scene.eevee.taa_render_samples = 16
        scene.render.film_transparent = True
        scene.render.image_settings.color_mode = "RGBA"
        stage.light(scene)
        objects, _ = model.build(scene.collection, os.path.join(folder, "atlas.png"))
        rig = anims.RIG.armature(scene.collection, objects, "Chud")
        stage.camera(scene, 90, (0, FRAME_W / 2 - ROOT_X, FRAME_H / 2 - ROOT_Y), FRAME_H, elevation=0)
        for path, pose in zip(paths, POSES):
            anims.RIG.apply(rig, pose)
            stage.shoot(scene, path)
    result = []
    for path in paths:
        image = bpy.data.images.load(path)
        image.alpha_mode = "CHANNEL_PACKED"
        pixels = np.empty(len(image.pixels), np.float32)
        image.pixels.foreach_get(pixels)
        pixels = pixels.reshape(image.size[1], image.size[0], 4)
        pixels[..., :3] *= 255 * pixels[..., 3:]
        result.append(pixels.reshape(FRAME_H * SCALE, FINE, FRAME_W * SCALE, FINE, 4).mean(axis=(1, 3)))
        bpy.data.images.remove(image)
    return result


SPRITES = sprites()


# Cette méthode permet de faire pivoter la feuille autour de la racine : `turn` de 1 (à droite) à -1 (en miroir, à gauche).
def pivot(pixels, turn):
    w = pixels.shape[1]
    if turn > 0.999:
        return pixels
    root = ROOT_X / FRAME_W * w
    thin = turn if abs(turn) > 0.04 else math.copysign(0.04, turn or 1)
    source = np.floor((np.arange(w) + 0.5 - root) / thin + root).astype(int)
    inside = (source >= 0) & (source < w)
    result = np.zeros_like(pixels)
    result[:, inside] = pixels[:, source[inside]]
    return result


# Cette méthode permet de peindre le décor vu par la caméra : ciel gradué tous les 5 studs, sol à bandes de 2,5 studs.
def backdrop(left, bottom):
    xs, ys = left + (np.arange(WIDTH) + 0.5) / SCALE, bottom + (np.arange(HEIGHT) + 0.5) / SCALE
    picture = np.empty((HEIGHT, WIDTH, 3), np.float32)
    picture[:] = SKY
    picture[:, np.abs((xs + 2.5) % 5 - 2.5) < 0.03] = SKY_LINE
    picture[np.abs((ys + 2.5) % 5 - 2.5) < 0.03] = SKY_LINE
    ground = ys < 0
    picture[ground] = SOIL[(np.floor(xs / 2.5) % 2).astype(int)]
    picture[ys < -0.7] = UNDER
    return picture


# Cette méthode permet de monter une vidéo : la caméra suit le personnage avec un léger retard sans jamais le laisser sortir
# du cadre, sa trace récente reste affichée, l'état joué s'écrit en haut.
def film(name, frames):
    view_w, view_h, low = WIDTH / SCALE, HEIGHT / SCALE, -1.3
    cx, cy = frames[0]["x"], max(low + view_h / 2, frames[0]["y"] + 2.6)

    # Cette méthode permet d'afficher un texte pendant les images où il vaut ; un texte vide ne s'affiche pas.
    def captions(key, place):
        starts = [i for i, f in enumerate(frames) if i == 0 or frames[i - 1][key] != f[key]]
        spans = [(a, b - 1, frames[a][key]) for a, b in zip(starts, [*starts[1:], len(frames)])]
        return spans, [f"drawtext=fontfile='{FONT}':text='{text}':{place}:fontsize=30:fontcolor=white:box=1:boxcolor=black@0.55:boxborderw=6:enable='between(n,{a},{b})'" for a, b, text in spans if text]

    spans, clips = captions("clip", "x=16:y=14")
    labels = ",".join(clips + captions("note", "x=w-tw-16:y=14")[1])
    command = ["ffmpeg", "-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{WIDTH}x{HEIGHT}", "-r", "60", "-i", "-", "-vf", labels, "-c:v", "libx264", "-threads", "3", "-pix_fmt", "yuv420p", "-crf", "17", "-movflags", "+faststart", os.path.join(OUT, name + ".mp4")]
    pipe = subprocess.Popen(command, stdin=subprocess.PIPE)
    trace = []
    for i, f in enumerate(frames):
        cx += (f["x"] - cx) * 0.14
        cy += (max(low + view_h / 2, f["y"] + 2.6) - cy) * 0.14
        cy = min(max(cy, f["y"] + 6.6 - view_h / 2), f["y"] - 0.9 + view_h / 2)
        left, bottom = round((cx - view_w / 2) * SCALE) / SCALE, round((cy - view_h / 2) * SCALE) / SCALE
        picture = backdrop(left, bottom)
        if i % 3 == 0:
            # Deux secondes de trace : assez pour un saut entier, sans mêler les précédents
            trace = [*trace[-39:], (f["x"], f["y"])]
        for tx, ty in trace:
            px, py = int((tx - left) * SCALE), int((ty - bottom) * SCALE)
            if 3 <= px < WIDTH - 3 and 3 <= py < HEIGHT - 3:
                picture[py - 3 : py + 3, px - 3 : px + 3] = TRAIL
        sprite = pivot(SPRITES[f["drawing"]], f["turn"])
        h, w, _ = sprite.shape
        x0, y0 = round((f["x"] - ROOT_X - left) * SCALE), round((f["y"] - ROOT_Y - bottom) * SCALE)
        a, b, c, d = max(x0, 0), min(x0 + w, WIDTH), max(y0, 0), min(y0 + h, HEIGHT)
        if a < b and c < d:
            part = sprite[c - y0 : d - y0, a - x0 : b - x0]
            picture[c:d, a:b] = picture[c:d, a:b] * (1 - part[..., 3:]) + part[..., :3]
        pipe.stdin.write(np.clip(picture[::-1], 0, 255).astype(np.uint8).tobytes())
    pipe.stdin.close()
    if pipe.wait():
        raise RuntimeError("ffmpeg a échoué pour " + name)
    print("VIDEO", name, len(frames), "images, hauteur", round(max(f["y"] for f in frames), 2), "vitesse", round(max(abs(f["vx"]) for f in frames), 2), [(text, b - a + 1) for a, b, text in spans])


# Cette méthode permet d'assembler la planche d'une piste : chaque dessin en couleur, et dessous sa silhouette noire.
def board(track):
    starts, length = anims.keys(track)
    ends = [start for start, _ in starts[1:]] + [length]
    cells = [SPRITES[POSES.index(anims.drawing(pose))] for _, pose in starts]
    h, w, _ = cells[0].shape
    picture = np.empty((h * 2 + 4, (w + 4) * len(cells), 3), np.float32)
    picture[:] = 128
    ground = int(ROOT_Y * SCALE)
    for i, cell in enumerate(cells):
        for row, color in ((h + 4, cell[..., :3]), (0, np.zeros_like(cell[..., :3]))):
            background = np.empty((h, w, 3), np.float32)
            background[:] = SKY
            background[ground - 2 : ground] = UNDER
            picture[row : row + h, i * (w + 4) : i * (w + 4) + w] = background * (1 - cell[..., 3:]) + color
    labels = ",".join(f"drawtext=fontfile='{FONT}':text='{start}-{end - 1}':x={i * (w + 4) + 8}:y=8:fontsize=24:fontcolor=white:box=1:boxcolor=black@0.6:boxborderw=4" for i, ((start, _), end) in enumerate(zip(starts, ends)))
    raw = np.clip(picture[::-1], 0, 255).astype(np.uint8)
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{raw.shape[1]}x{raw.shape[0]}", "-i", "-", "-vf", labels, "-frames:v", "1", os.path.join(OUT, track.lower() + "_planche.png")], input=raw.tobytes(), check=True)


# Cette méthode permet d'écrire un segment d'entrées sans répéter ce qui ne sert pas.
def hold(ticks, move=0, run=False, jump=None, down=False, keep=False, note=""):
    return (ticks, move, run, jump, down, keep, note)


# Cette méthode permet d'enchaîner un saut, sa réception et un repos : `move` donne la direction, `keep` garde le regard.
def leap(move, keep=False, double=False, short=False, note=""):
    options = {"keep": keep, "note": note}
    if double:
        air = [hold(28, move, jump="haut", **options), hold(92, move, jump="haut", **options)]
    else:
        air = [hold(50 if short else 76, move, jump="court" if short else "haut", **options)]
    return [*air, hold(48, note=note)]


# Entrées de chaque vidéo, et hauteur de départ (studs)
HOP = [hold(50, jump="court"), hold(45)]
DASH = [hold(40, 1, True), hold(65)]
SCRIPTS = {
    "walk": ([hold(30), hold(170, 1), hold(60)], 0),
    "skid": ([hold(12), hold(45, 1, True), hold(60), hold(45, 1, True), hold(50, -1, True), hold(60)], 0),
    "jumpsquat": ([hold(20), *HOP, *HOP, *HOP], 0),
    "jump": ([hold(20), *leap(0), *leap(1), *leap(1, short=True)], 0),
    "jumpback": ([hold(20), *leap(-1, True), *leap(-1, True), *leap(-1, True, short=True)], 0),
    "airjump": ([hold(20), *leap(0, double=True), *leap(1, double=True)], 0),
    "airjumpback": ([hold(20), *leap(-1, True, double=True), *leap(-1, True, double=True)], 0),
    # Chaque saut deux fois ; il regarde vers la droite
    "sauts": ([hold(30)] + [segment for note, options in (
        ("Saut avant →", {"move": 1}), ("Saut arrière ←", {"move": -1, "keep": True}), ("Saut sur place ↑", {"move": 0}),
        ("Double saut avant →", {"move": 1, "double": True}), ("Double saut arrière ←", {"move": -1, "keep": True, "double": True}),
        ("Saut court avant →", {"move": 1, "short": True}), ("Saut court arrière ←", {"move": -1, "keep": True, "short": True}),
    ) for _ in range(2) for segment in leap(note=note, **options)], 0),
    "fall": ([hold(110), hold(22, jump="haut"), hold(130, 1, jump="haut"), hold(50)], 24),
    "fastfall": ([hold(20), hold(38, jump="haut"), hold(70, down=True), hold(22, jump="haut"), hold(34, jump="haut"), hold(90, down=True)], 0),
    "land": ([hold(16), *HOP, hold(130, jump="haut"), hold(25, 1, True), hold(90, 1, True, "haut")], 0),
    "landrecover": ([hold(16), *HOP, *HOP, hold(140, jump="haut")], 0),
    "skidrecover": ([hold(16), *DASH, hold(40, -1, True), hold(65), *DASH], 0),
    "runstart": ([hold(40), *DASH, *DASH, hold(40, -1, True), hold(65)], 0),
    # Repos, marche, course, freinage, demi-tour, course, saut, saut en l'air, chute, réception, repos, saut, chute rapide,
    # réception, saut arrière, double saut arrière (il regarde vers la gauche)
    "parcours": ([
        hold(88), hold(80, 1), hold(60, 1, True), hold(32), hold(64, -1, True),
        hold(20, -1, True, "court"), hold(66, -1, True, "haut"), hold(125), hold(40, jump="haut"), hold(80, down=True),
        *leap(1, True), *leap(1, True, double=True),
    ], 0),
}

for wanted in WANTED:
    if wanted.startswith("planches"):
        for track in wanted.partition(":")[2].split(",") if ":" in wanted else STATES:
            board(track)
    else:
        inputs, height = SCRIPTS[wanted]
        film(wanted, simulate(inputs, y=height))
print("RENDU", OUT, WANTED)
