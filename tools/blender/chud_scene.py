# Scène des vidéos du Chud : décor peint, acteurs, mannequins, bloc de rebord, bulle, objets et zones de frappe, montés image par
# image. Une image est un dictionnaire ; toutes les places sont en studs, l'axe x va vers la droite de l'écran.
#   actors   : (pose, x, hauteur des pieds, regard 1 ou -1)      objects : (nom du dessin, x, y, regard)
#   dummies  : (x, hauteur des pieds, touché)                    zones   : (zone du kit, x et y du lanceur, regard)
#   block    : (bord gauche, dessus)                             bubble  : (x, y, rayon)
#   low      : bas du cadre                                      text    : étiquette
import os
import subprocess

import numpy as np

import chud_objects as things
from chud_sprites import Frame

FONT = r"C\:/Windows/Fonts/arialbd.ttf"
SCALE = 48
FRAME = Frame(SCALE, 16, 12, 6, 3)
SKY, UNDER = np.array((206, 215, 226), np.float32), np.array((120, 104, 90), np.float32)
ZONE = np.array((255, 120, 40), np.float32)
WIDTH, HEIGHT = 1280, 720
VIEW_W, VIEW_H = WIDTH / SCALE, HEIGHT / SCALE
SOIL = np.array(((214, 197, 168), (166, 147, 126)), np.float32)
SKY_LINE = np.array((192, 202, 214), np.float32)
# Mannequin : le corps dessiné (hauteur, demi-largeur), et sa boîte touchée debout (docs/combat.md, « Boîtes touchées »)
DUMMY_H, DUMMY_HALF = 5.2, 0.9
HURT_H, HURT_HALF = 4.8, 1.1
DUMMY, STRUCK = np.array((150, 156, 168), np.float32), np.array((255, 236, 200), np.float32)
BUBBLE = np.array((90, 170, 255), np.float32)
LOW = -1.4


# Cette méthode permet de peindre le décor : ciel gradué tous les 5 studs, sol à bandes de 2,5 studs sauf si `ground` est faux.
def scenery(low, ground=True):
    xs, ys = (np.arange(WIDTH) + 0.5) / SCALE - VIEW_W / 2, (np.arange(HEIGHT) + 0.5) / SCALE + low
    picture = np.empty((HEIGHT, WIDTH, 3), np.float32)
    picture[:] = SKY
    picture[:, np.abs((xs + 2.5) % 5 - 2.5) < 0.03] = SKY_LINE
    picture[np.abs((ys + 2.5) % 5 - 2.5) < 0.03] = SKY_LINE
    if ground:
        picture[ys < 0] = SOIL[(np.floor(xs / 2.5) % 2).astype(int)]
        picture[ys < -0.7] = UNDER
    return picture, xs, ys[:, None]


# Cette méthode permet de peindre un mannequin : une tête ronde sur un corps, plus clair quand le coup le touche.
def dummy(picture, xs, ys, x, y, struck):
    head = (xs - x) ** 2 + (ys - y - DUMMY_H + 0.85) ** 2 <= 0.85**2
    body = (np.abs(xs - x) <= DUMMY_HALF) & (ys >= y) & (ys <= y + DUMMY_H - 1.8)
    shape = head | body
    edge = shape & ~(np.roll(shape, 3, 0) & np.roll(shape, -3, 0) & np.roll(shape, 3, 1) & np.roll(shape, -3, 1))
    picture[shape] = STRUCK if struck else DUMMY
    picture[edge] = (70, 74, 84)


# Cette méthode permet de poser un dessin sur l'image, sa racine en (x, y) ; tourné vers la gauche, c'est son miroir.
def paste(picture, sprite, x, y, facing, low):
    root = FRAME.root_x
    if facing < 0:
        sprite, root = sprite[:, ::-1], FRAME.width - FRAME.root_x
    h, w, _ = sprite.shape
    x0, y0 = round((x - root + VIEW_W / 2) * SCALE), round((y - FRAME.root_y - low) * SCALE)
    a, b, c, d = max(x0, 0), min(x0 + w, WIDTH), max(y0, 0), min(y0 + h, HEIGHT)
    if a < b and c < d:
        part = sprite[c - y0 : d - y0, a - x0 : b - x0]
        picture[c:d, a:b] = picture[c:d, a:b] * (1 - part[..., 3:]) + part[..., :3]


# Cette méthode permet de voiler une surface d'une couleur.
def veil(picture, area, color, share):
    picture[area] = picture[area] * (1 - share) + color * share


# Cette méthode permet de monter une vidéo à 60 images par seconde à partir de ses images décrites ; une image identique à une
# précédente n'est peinte qu'une fois.
def record(path, frames):
    poses, index = [], {}

    # Cette méthode permet de numéroter une pose ou un objet la première fois qu'il apparaît.
    def number(pose):
        key = repr(sorted(pose.items()))
        if key not in index:
            index[key] = len(poses)
            poses.append(pose)
        return index[key]

    listed = []
    for frame in frames:
        actors = [(number(pose), x, y, facing) for pose, x, y, facing in frame.get("actors", ())]
        # Un objet est rendu à LIFT au-dessus de sa racine ; il passe derrière les personnages, comme dans le jeu (ses feuilles sont
        # plus minces que la tête)
        actors[:0] = [(number({"object": name}), x, y - things.LIFT, facing) for name, x, y, facing in frame.get("objects", ())]
        listed.append({**frame, "actors": tuple(actors), "objects": ()})
    sprites = FRAME.sprites(poses)
    # Titre du passage : du premier au dernier numéro d'image où il vaut
    labels, start = [], 0
    for i in range(1, len(frames) + 1):
        if i == len(frames) or frames[i].get("text") != frames[start].get("text"):
            if frames[start].get("text"):
                labels.append(f"drawtext=fontfile='{FONT}':text='{frames[start]['text']}':x=16:y=14:fontsize=32:fontcolor=white:box=1:boxcolor=black@0.6:boxborderw=6:enable='between(n,{start},{i - 1})'")
            start = i
    command = ["ffmpeg", "-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{WIDTH}x{HEIGHT}", "-r", "60", "-i", "-", "-vf", ",".join(["vflip", *labels]), "-c:v", "libx264", "-threads", "4", "-preset", "veryfast", "-pix_fmt", "yuv420p", "-crf", "17", "-movflags", "+faststart", path]
    pipe = subprocess.Popen(command, stdin=subprocess.PIPE)
    decors, made = {}, {}
    for frame in listed:
        key = repr(sorted((name, value) for name, value in frame.items() if name != "text"))
        if key not in made:
            low, ground = frame.get("low", LOW), frame.get("ground", True)
            if (low, ground) not in decors:
                decors[low, ground] = scenery(low, ground)
            decor, xs, ys = decors[low, ground]
            picture = decor.copy()
            if "block" in frame:
                left, top = frame["block"]
                area = (xs >= left) & (ys <= top)
                picture[area] = UNDER
                picture[area & (ys > top - 0.35)] = SOIL[0]
            for x, y, struck in frame.get("dummies", ()):
                dummy(picture, xs, ys, x, y, struck)
            for number_, x, y, facing in frame["actors"]:
                paste(picture, sprites[number_], x, y, facing, low)
            if "bubble" in frame:
                x, y, radius = frame["bubble"]
                far = (xs - x) ** 2 + (ys - y) ** 2
                veil(picture, far <= radius**2, BUBBLE, 0.32)
                veil(picture, (far <= radius**2) & (far >= (radius - 0.12) ** 2), BUBBLE, 0.6)
            for zone, x, y, facing in frame.get("zones", ()):
                u, v = xs - x - facing * zone["x"], ys - y - zone["y"]
                veil(picture, u**2 + v**2 <= zone["radius"] ** 2 if "radius" in zone else (np.abs(u) <= zone["halfWidth"]) & (np.abs(v) <= zone["halfHeight"]), ZONE, 0.2)
            made[key] = np.clip(picture, 0, 255).astype(np.uint8).tobytes()
            if len(made) > 160:
                made.pop(next(iter(made)))
        pipe.stdin.write(made[key])
    pipe.stdin.close()
    if pipe.wait():
        raise RuntimeError("ffmpeg a échoué pour " + path)
    print("VIDEO", os.path.basename(path), len(frames), "images")


# Cette méthode permet d'enchaîner des vidéos aux mêmes réglages sans les recomprimer.
def join(folder, names, out):
    listing = os.path.join(folder, out + ".txt")
    with open(listing, "w", encoding="utf-8") as file:
        file.writelines(f"file '{name}.mp4'\n" for name in names)
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-f", "concat", "-safe", "0", "-i", listing, "-c", "copy", "-movflags", "+faststart", os.path.join(folder, out + ".mp4")], check=True)
    os.remove(listing)
