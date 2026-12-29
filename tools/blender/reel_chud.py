# Vidéos du Chud en déplacement, à vitesse réelle : parcours complet et une vidéo par état, avec la trajectoire du jeu ;
# planche (trait et noir) de chaque piste de déplacement.
# blender -b --factory-startup -P tools/blender/reel_chud.py -- <dossier de sortie> [parcours|planches|walk|skid|jumpsquat|jump|airjump|fall|fastfall|land ...]
#
# Chaque dessin est rendu une seule fois sur fond transparent, puis posé image par image sur un décor peint. La simulation
# reprend les règles de docs/movement.md et les valeurs du premier personnage (src/shared/Characters/Novice), sans le
# détail des collisions : un sol plat, pas de plateforme.
import hashlib
import math
import os
import re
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
STATES = ("Walk", "Skid", "JumpSquat", "Jump", "AirJump", "Fall", "FastFall", "Land")
WANTED = args[1:] or ["parcours", "planches", *(name.lower() for name in STATES)]

WIDTH, HEIGHT = 1280, 720
# Dessins : pixels par stud à l'écran (cadre de 11,25 studs de haut, rendu deux fois plus fin), cadre d'un dessin (studs) et
# place de la racine dans ce cadre (depuis le bas à gauche)
SCALE, FINE, FRAME_W, FRAME_H, ROOT_X, ROOT_Y = 64, 2, 10, 9, 5.0, 1.0
SKY, SKY_LINE = np.array((206, 215, 226), np.float32), np.array((190, 200, 213), np.float32)
SOIL = np.array(((214, 197, 168), (166, 147, 126)), np.float32)
UNDER, TRAIL = np.array((120, 104, 90), np.float32), np.array((232, 120, 60), np.float32)


# Cette méthode permet de lire les valeurs de mouvement du jeu lorsqu'on simule une trajectoire : pas de copie à tenir à jour.
def game_stats():
    shared = os.path.join(HERE, "..", "..", "src", "shared")
    with open(os.path.join(shared, "Characters", "Novice", "init.luau"), encoding="utf-8") as file:
        block = file.read().split("movement = {")[1].split("\n\t},")[0]
    stats = {name: float(value) for name, value in re.findall(r"^\s*(\w+) = ([\d.]+),", block, re.M)}
    with open(os.path.join(shared, "MovementConfig.luau"), encoding="utf-8") as file:
        stats["turnTime"] = float(re.search(r"TURN_TIME = ([\d.]+)", file.read()).group(1))
    return stats


STATS = game_stats()


# Cette méthode permet de rapprocher une vitesse de sa cible d'au plus `step` lorsqu'un tick passe.
def approach(value, target, step):
    return min(value + step, target) if value < target else max(value - step, target)


# Cette méthode permet de rejouer des entrées (ticks, direction, course, saut, bas) lorsqu'on veut la suite des images :
# position, sens du regard, dessin et état. `saut` : "haut" ou "court", pressé au premier tick du segment.
def simulate(inputs, x=0.0, y=0.0):
    s = STATS
    vx = vy = 0.0
    facing, shown, state, ticks, phase = 1, 1.0, "Fall" if y > 0 else "Idle", 0, 0.0
    grounded, air_jumps, high = y <= 0, 1, True
    frames = []
    for length, move, run, jump, down in inputs:
        for i in range(length):
            before = state
            press = jump if i == 0 else None
            if move:
                facing = move
            if grounded:
                if press and state != "JumpSquat":
                    state, ticks, high = "JumpSquat", -1, press == "haut"
                elif state == "JumpSquat" and ticks >= s["jumpSquatTicks"] - 1:
                    vy, grounded, state = s["jumpSpeed"] if high else s["shortHopSpeed"], False, "Jump"
                if grounded and state != "JumpSquat":
                    target = move * (s["runSpeed"] if run else s["walkSpeed"])
                    against = move and vx * move < 0
                    rate = s["turnDeceleration"] if against else s["groundAcceleration"] if move and abs(target) > abs(vx) else s["groundDeceleration"]
                    vx = approach(vx, 0 if against else target, rate / 60)
                    if state != "Land" or ticks >= s["landingTicks"] - 1:
                        fast = abs(vx) > s["walkSpeed"] + 1e-6
                        state = "Skid" if (fast and not move) or against else "Idle" if not move else "Run" if run else "Walk"
            if not grounded:
                if press and air_jumps and before != "JumpSquat":
                    vy, air_jumps, state = s["airJumpSpeed"], 0, "AirJump"
                    vx = 0.0 if vx * move < 0 else vx
                if move:
                    vx = approach(vx, move * s["airMaxSpeed"], (s["airAcceleration"] if abs(vx) <= s["airMaxSpeed"] or vx * move < 0 else s["airDeceleration"]) / 60)
                else:
                    vx = approach(vx, 0, s["airDeceleration"] / 60)
                vy = max(vy - s["gravity"] / 60, -s["maxFallSpeed"])
                if vy <= 0:
                    state = "FastFall" if down or state == "FastFall" else "Fall"
                    vy = -s["fastFallSpeed"] if state == "FastFall" else vy
                y += vy / 60
                if y <= 0 and vy < 0:
                    y, vy, grounded, air_jumps, state = 0.0, 0.0, True, 1, "Land"
            x += vx / 60
            ticks = 0 if state != before else ticks + 1
            if state == "JumpSquat" and ticks < 0:
                ticks = 0
            # Marche et course : la lecture suit la vitesse au sol ; le reste suit le temps passé dans l'état
            if state in anims.GROUND_SPEEDS:
                phase = 0.0 if state != before else phase + max(abs(vx) / anims.GROUND_SPEEDS[state], 0.4)
            clip = CLIPS[state]
            at = int(phase + 1e-6) if state in anims.GROUND_SPEEDS else ticks
            at = at % len(clip) if anims.LOOPS[state] else min(at, len(clip) - 1)
            # Demi-tour affiché : la feuille pivote pendant TURN_TIME
            shown = approach(shown, float(facing), 2 / max(round(s["turnTime"] * 60), 1))
            frames.append({"x": x, "y": y, "turn": math.sin(shown * math.pi / 2), "drawing": clip[at], "state": state})
    return frames


# Dessins : liste des poses différentes, et pour chaque piste le numéro du dessin à chaque image
POSES, CLIPS = [], {}
for track in ("Idle", "Walk", "Run", *STATES[1:]):
    CLIPS[track] = []
    for ticks_held, drawn in anims.TRACKS[track]:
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
# du cadre, sa trace reste affichée, l'état joué s'écrit en haut.
def film(name, frames):
    view_w, view_h, low = WIDTH / SCALE, HEIGHT / SCALE, -1.3
    cx, cy = frames[0]["x"], max(low + view_h / 2, frames[0]["y"] + 2.6)
    changes = [(i, f["state"]) for i, f in enumerate(frames) if i == 0 or frames[i - 1]["state"] != f["state"]]
    spans = [(start, (changes[k + 1][0] if k + 1 < len(changes) else len(frames)) - 1, state) for k, (start, state) in enumerate(changes)]
    labels = ",".join(f"drawtext=fontfile='{FONT}':text='{state}':x=16:y=14:fontsize=30:fontcolor=white:box=1:boxcolor=black@0.55:boxborderw=6:enable='between(n,{a},{b})'" for a, b, state in spans)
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
            trace.append((f["x"], f["y"]))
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
    print("VIDEO", name, len(frames), "images, hauteur", round(max(f["y"] for f in frames), 2), [(state, b - a + 1) for a, b, state in spans])


# Cette méthode permet d'assembler la planche d'une piste : chaque dessin en couleur, et dessous sa silhouette noire.
def board(track):
    starts, length = anims.keys(track)
    ends = [start for start, _ in starts[1:]] + [length]
    cells = [SPRITES[POSES.index(pose)] for _, pose in starts]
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


# Entrées de chaque vidéo : (ticks, direction, course, saut, bas), et hauteur de départ (studs)
HOP = [(34, 0, False, "court", False), (40, 0, False, None, False)]
SCRIPTS = {
    "walk": ([(30, 0, False, None, False), (170, 1, False, None, False), (60, 0, False, None, False)], 0),
    "skid": ([(12, 0, False, None, False), (45, 1, True, None, False), (50, 0, False, None, False), (45, 1, True, None, False), (50, -1, True, None, False), (50, 0, False, None, False)], 0),
    "jumpsquat": ([(20, 0, False, None, False), *HOP, *HOP, *HOP], 0),
    "jump": ([(20, 0, False, None, False), (110, 0, False, "haut", False), (25, 1, True, None, False), (75, 1, True, "haut", False), (50, 0, False, None, False)], 0),
    "airjump": ([(20, 0, False, None, False), (18, 0, False, "court", False), (90, 0, False, "haut", False), (25, 1, True, None, False), (18, 1, True, "court", False), (85, 1, True, "haut", False), (40, 0, False, None, False)], 0),
    "fall": ([(75, 0, False, None, False), (50, 0, False, None, False), (18, 0, False, "haut", False), (110, 1, False, "haut", False), (40, 0, False, None, False)], 24),
    "fastfall": ([(20, 0, False, None, False), (34, 0, False, "haut", False), (50, 0, False, None, True), (18, 0, False, "haut", False), (30, 0, False, "haut", False), (70, 0, False, None, True)], 0),
    "land": ([(16, 0, False, None, False), *HOP, (60, 0, False, "haut", False), (50, 0, False, None, False), (25, 1, True, None, False), (75, 1, True, "haut", False)], 0),
    # Repos, marche, course, freinage, demi-tour, course, saut, saut en l'air, chute, réception, repos, saut, chute rapide, réception
    "parcours": ([
        (88, 0, False, None, False), (80, 1, False, None, False), (56, 1, True, None, False), (13, 0, False, None, False), (64, -1, True, None, False),
        (17, -1, True, "court", False), (62, -1, True, "haut", False), (92, 0, False, None, False), (36, 0, False, "haut", False), (100, 0, False, None, True),
    ], 0),
}

for wanted in WANTED:
    if wanted == "planches":
        for track in STATES:
            board(track)
    else:
        inputs, height = SCRIPTS[wanted]
        film(wanted, simulate(inputs, y=height))
print("RENDU", OUT, WANTED)
