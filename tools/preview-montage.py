# Monte les vidéos et les planches « avant / après » d'un jeu d'animations, à partir des exports de
# tools/preview-animations.luau et des images de tools/blender/preview_novice.py. Rien ne passe par Studio.
#   uv run --no-project --python 3.13 --with pillow python tools/preview-montage.py <images> <avant.json> <apres.json> \
#       <sortie> <planches|silhouettes|poses|videos|enchainement|demi_tour> [pistes...]
# Références facultatives d'une planche : <sortie>/../data/ref/<piste>.json ({"label", "ground": hauteur du
# sol dans la case, de 0 à 1, "cells": [png ou null]}).
import functools
import hashlib
import json
import math
import os
import subprocess
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

IMAGES, BEFORE, AFTER, OUT, MODE, *ONLY = sys.argv[1:]
IMAGES, OUT = Path(IMAGES), Path(OUT)
DATA = {"avant": json.loads(Path(BEFORE).read_text("utf8")), "apres": json.loads(Path(AFTER).read_text("utf8"))}
TITLES = {"avant": "AVANT", "apres": "APRÈS"}
# Mêmes valeurs que preview_novice.py : pixels, studs couverts, hauteur du centre
SIZE, SPAN, CENTER_Y = 440, 8.8, 2.8
BACK, INK, GROUND = (219, 224, 230), (25, 27, 32), (112, 102, 90)

# Piste sans équivalent avant : celle que le jeu jouait à la place
FALLBACK = {"JumpBack": "Jump", "AirJumpBack": "AirJump", "TurnRun": "RunStart"}
# Cycles de déplacement : vitesse au sol en jeu et vitesse de lecture, écrites par preview-animations.luau dans chaque export
CYCLES = {version: data["cycles"] for version, data in DATA.items()}
# Instants des planches (images à 60 par seconde) ; les cycles sont comparés à la même fraction du cycle
STEPS = {
    "Idle": [0, 7, 13, 19, 25, 31, 38, 44], "RunStart": [0, 1, 2, 4, 6, 8, 10, 13], "TurnRun": [0, 2, 4, 6, 7, 8, 10, 13], "Skid": [0, 1, 2, 3, 4, 6, 8, 11],
    "SkidRecover": [0, 2, 4, 7, 9, 11, 13, 16], "JumpSquat": [0, 1, 2, 3], "Jump": [0, 2, 4, 10, 18, 24, 29, 34],
    "JumpBack": [0, 3, 6, 9, 12, 15, 19, 24, 34], "AirJump": [0, 2, 5, 8, 12, 15, 19, 24, 31], "AirJumpBack": [0, 3, 6, 9, 12, 15, 19, 24, 31],
    "Fall": [0, 2, 4, 6, 8, 10, 12, 14], "FastFall": [0, 2, 5, 7, 9, 11, 14, 16], "Land": [0, 1, 2, 3], "LandRecover": [0, 1, 2, 3, 4, 5, 7, 9],
}
AIR = {"Jump", "JumpBack", "AirJump", "AirJumpBack", "Fall", "FastFall"}


# Cette méthode permet d'obtenir la police voulue lorsqu'on écrit un texte.
@functools.lru_cache(None)
def font(size):
    return ImageFont.truetype("C:/Windows/Fonts/arialbd.ttf", size)


# Cette méthode permet de retrouver l'image rendue d'une pose, réduite à `size` pixels, lorsqu'on la colle.
@functools.lru_cache(4096)
def load(key, size, black=False):
    image = Image.open(IMAGES / f"{key}.png").convert("RGBA")
    if size != SIZE:
        image = image.resize((size, size), Image.LANCZOS)
    if black:
        dark = Image.new("RGBA", image.size, (0, 0, 0, 0))
        dark.paste((12, 12, 14, 255), mask=image.getchannel("A"))
        return dark
    return image


# Cette méthode permet de nommer une pose comme preview_novice.py lorsqu'on cherche son image.
def sprite(parts, size=SIZE, black=False):
    return load(hashlib.md5(json.dumps(parts, separators=(",", ":")).encode()).hexdigest(), size, black)


# Cette méthode permet de donner la piste d'une version, ou celle qui la remplaçait, lorsqu'on compare.
def clip(version, name):
    clips = DATA[version]["clips"]
    return clips[name if name in clips else FALLBACK[name]]


# Cette méthode permet de lire la pose d'une piste à un instant (en images) lorsqu'on la monte : bouclée ou tenue.
def frame(version, name, index):
    info = clip(version, name)
    count = len(info["frames"])
    index = round(index)
    return info["frames"][index % count if info["loop"] else min(index, count - 1)]


# Cette méthode permet de dessiner une case (sol, axe, pose, texte) lorsqu'on compose une planche ou une vidéo.
def cell(target, x, y, size, parts, name, text=None, black=False, scroll=None):
    draw = ImageDraw.Draw(target)
    scale = size / SPAN
    ground = y + size / 2 + CENTER_Y * scale
    if name not in AIR:
        draw.rectangle((x, ground, x + size, ground + 2), fill=GROUND)
        if scroll is not None:
            for k in range(-1, 6):
                left = x + ((k * 2.2 - scroll) % 11) * scale - scale
                right = min(left + 1.1 * scale, x + size)
                if right > x and left < x + size:
                    draw.rectangle((max(left, x), ground + 3, right, ground + 11), fill=(160, 150, 136))
    image = sprite(parts, size, black)
    target.paste(image, (x, y), image)
    if text:
        draw.text((x + 6, y + 4), text, font=font(max(13, size // 12)), fill=INK)


# Cette méthode permet de monter la planche d'une piste lorsqu'on la juge : avant, après, référence, mêmes instants.
def sheet(name):
    size, left = 176, 118
    cycle = name in CYCLES["apres"]
    steps = [k / 8 for k in range(8)] if cycle else STEPS[name]
    reference = OUT.parent / "data" / "ref" / f"{name}.json"
    reference = json.loads(reference.read_text("utf8")) if reference.exists() else None
    page = Image.new("RGB", (left + size * len(steps), size * (3 if reference else 2)), BACK)
    draw = ImageDraw.Draw(page)
    for row, version in enumerate(("avant", "apres")):
        info = clip(version, name)
        draw.text((8, row * size + 60), TITLES[version], font=font(20), fill=INK)
        draw.text((8, row * size + 86), f"{round(info['length'] * 60)} images", font=font(14), fill=INK)
        if name not in DATA[version]["clips"]:
            draw.text((8, row * size + 104), f"(= {FALLBACK[name]})", font=font(14), fill=INK)
        for k, step in enumerate(steps):
            index = step * len(info["frames"]) if cycle else step
            text = f"{round(step * 100)} %" if cycle else str(step)
            cell(page, left + k * size, row * size, size, frame(version, name, index), name, text)
    if reference:
        draw.text((8, 2 * size + 60), "RÉF.", font=font(20), fill=INK)
        for k, line in enumerate(reference["label"].split("\n")):
            draw.text((8, 2 * size + 86 + 17 * k), line, font=font(14), fill=INK)
        for k, path in enumerate(reference["cells"][: len(steps)]):
            if path:
                image = Image.open(path).convert("RGBA").resize((size, size), Image.LANCZOS)
                draw.rectangle((left + k * size, 2 * size + round(size * reference["ground"]), left + (k + 1) * size, 2 * size + round(size * reference["ground"]) + 2), fill=GROUND)
                page.paste(image, (left + k * size, 2 * size), image)
    for k in range(len(steps)):
        draw.line((left + k * size, 0, left + k * size, page.height), fill=(150, 155, 162))
    for row in range(1, 3):
        draw.line((0, row * size, page.width, row * size), fill=(90, 95, 102), width=2)
    page.save(OUT / f"planche_{name}.png")


# Cette méthode permet d'aligner la pose clé de chaque piste en noir lorsqu'on vérifie qu'aucune ne se confond.
def silhouettes():
    keys = {"Idle": 0, "Walk": 2, "Run": 8, "RunStart": 4, "Skid": 4, "SkidRecover": 12, "JumpSquat": 3, "Jump": 12, "JumpBack": 9,
            "AirJump": 10, "AirJumpBack": 8, "Fall": 0, "FastFall": 0, "Land": 2, "LandRecover": 5, "TurnRun": 3}
    size = 190
    page = Image.new("RGB", (5 * size, math.ceil(len(keys) / 5) * (size + 24)), BACK)
    for k, (name, index) in enumerate(keys.items()):
        x, y = k % 5 * size, k // 5 * (size + 24)
        cell(page, x, y + 24, size, frame("apres", name, index), name, None, True)
        ImageDraw.Draw(page).text((x + 6, y + 4), f"{name} ({index})", font=font(15), fill=INK)
    page.save(OUT / "silhouettes.png")


# Cette méthode permet de comparer les poses provisoires de combat sur l'ancien et le nouveau fond lorsqu'on le change.
def poses():
    size, columns = 150, 9
    entries = list(zip(DATA["avant"]["poses"], DATA["apres"]["poses"]))
    rows = math.ceil(len(entries) / columns)
    page = Image.new("RGB", (columns * size, rows * (2 * size + 22)), BACK)
    draw = ImageDraw.Draw(page)
    for k, (old, new) in enumerate(entries):
        x, y = k % columns * size, k // columns * (2 * size + 22)
        cell(page, x, y + 20, size, old["parts"], old["background"])
        cell(page, x, y + 20 + size, size, new["parts"], new["background"])
        draw.text((x + 4, y + 2), f"{new['label']} / {new['background']}", font=font(12), fill=INK)
        draw.rectangle((x, y, x + size, y + 2 * size + 21), outline=(150, 155, 162))
    page.save(OUT / "poses_combat.png")


# Cette méthode permet d'écrire une vidéo lorsqu'on a ses images : elles passent à ffmpeg au fil de l'eau.
def encode(path, size, frames):
    command = ["ffmpeg", "-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{size[0]}x{size[1]}", "-r", "60", "-i", "-",
               "-c:v", "libx264", "-preset", "veryfast", "-pix_fmt", "yuv420p", "-crf", "17", "-movflags", "+faststart", str(path)]
    with subprocess.Popen(command, stdin=subprocess.PIPE) as process:
        for image in frames:
            process.stdin.write(image.tobytes())
    assert process.returncode == 0, path


# Cette méthode permet de monter la vidéo d'une piste lorsqu'on la juge : vitesse réelle répétée, puis au quart.
def video(name):
    speed = CYCLES["apres"].get(name, {"speed": 0})["speed"]
    longest = max(clip(v, name)["length"] for v in DATA) * 60
    loops = clip("apres", name)["loop"]
    timeline = []
    if loops:
        timeline += [(i, "vitesse réelle") for i in range(180)]
        timeline += [(i / 4, "vitesse × 0,25") for i in range(max(180, round(longest * 4)))]
    else:
        once = list(range(round(longest) + 1)) + [longest] * 24
        timeline += [(i, "vitesse réelle") for _ in range(4) for i in once]
        timeline += [(i / 4, "vitesse × 0,25") for i in range(round(longest * 4))] + [(longest, "vitesse × 0,25")] * 40

    # Cette méthode permet de produire les images une à une lorsque la vidéo s'encode.
    def frames():
        for index, text in timeline:
            page = Image.new("RGB", (900, 480), BACK)
            for k, version in enumerate(("avant", "apres")):
                rate = CYCLES[version][name]["rate"] if speed else 1
                scroll = speed * index / 60 if speed else None
                cell(page, k * 460, 40, SIZE, frame(version, name, index * rate), name, None, False, scroll)
                ImageDraw.Draw(page).text((k * 460 + 10, 8), f"{TITLES[version]}  {name}", font=font(24), fill=INK)
            draw = ImageDraw.Draw(page)
            draw.line((450, 0, 450, 480), fill=(120, 125, 132), width=2)
            draw.text((700, 12), text, font=font(18), fill=(170, 60, 30) if "0,25" in text else INK)
            yield page

    encode(OUT / f"{name}.mp4", (900, 480), frames())


# Cette méthode permet de monter l'enchaînement joué par la simulation lorsqu'on juge les raccords : même trajectoire des
# deux côtés, la caméra suit le personnage, le sol et le fond défilent avec elle.
def reel():
    width, height, scale = 800, 720, 27
    size = round(SPAN * scale)
    shots = list(zip(DATA["avant"]["reel"], DATA["apres"]["reel"]))

    # Cette méthode permet de produire les images une à une lorsque la vidéo s'encode.
    def frames():
        camera_x, camera_y = 0.0, 0.0
        for old, new in shots:
            camera_x += (new["x"] - camera_x) * 0.16
            camera_y += (max(0, new["y"] - 11) - camera_y) * 0.2
            page = Image.new("RGB", (width * 2, height), BACK)
            for k, shot in enumerate((old, new)):
                panel = Image.new("RGB", (width, height), BACK)
                draw = ImageDraw.Draw(panel)
                ground = height - 90 + camera_y * scale
                bottom = max(height, ground + 4)
                for post in range(math.floor((camera_x - 16) / 6), math.ceil((camera_x + 16) / 6) + 1):
                    x = width / 2 + (post * 6 - camera_x) * scale
                    draw.rectangle((x, 0, x + 2, ground), fill=(203, 209, 217))
                    draw.rectangle((x, ground, x + 3 * scale, bottom), fill=(176, 166, 152))
                    draw.rectangle((x + 3 * scale, ground, x + 6 * scale, bottom), fill=(150, 140, 127))
                draw.rectangle((0, ground, width, ground + 3), fill=GROUND)
                image = sprite(shot["parts"], size)
                x = width / 2 + (shot["x"] - camera_x) * scale - size / 2
                y = ground - shot["y"] * scale - CENTER_Y * scale - size / 2
                panel.paste(image, (round(x), round(y)), image)
                draw.text((14, 10), ("AVANT  " if k == 0 else "APRÈS  ") + shot["label"], font=font(26), fill=INK)
                draw.text((14, 44), f"état {shot['state']}, piste {shot['clip']}", font=font(18), fill=(80, 84, 92))
                page.paste(panel, (k * width, 0))
            ImageDraw.Draw(page).line((width, 0, width, height), fill=(120, 125, 132), width=2)
            yield page

    encode(OUT / "enchainement.mp4", (width * 2, height), frames())


# Cette méthode permet de retrouver le premier instant d'une étape de l'enchaînement lorsqu'on en monte un extrait.
def moment(label, rank=0):
    starts = [i for i, shot in enumerate(DATA["apres"]["reel"]) if shot["label"] == label and (i == 0 or DATA["apres"]["reel"][i - 1]["label"] != label)]
    return starts[rank]


# Cette méthode permet de juger le demi-tour tel qu'il s'affiche lorsqu'on veut le voir de près : sens affiché, glisse et
# piste d'entrée compris. Planche aux mêmes instants que la référence, puis vidéo avec le freinage.
def half_turn():
    turn, brake = moment("Demi-tour"), moment("Freinage")
    size, left, steps = 176, 118, [0, 2, 4, 6, 8, 10, 12, 15, 18]
    reference = OUT.parent / "data" / "ref" / "demi_tour.json"
    reference = json.loads(reference.read_text("utf8")) if reference.exists() else {"label": "", "ground": 0.8, "cells": []}
    page = Image.new("RGB", (left + size * len(steps), size * (3 if reference["cells"] else 2)), BACK)
    draw = ImageDraw.Draw(page)
    for row, version in enumerate(("avant", "apres")):
        draw.text((8, row * size + 60), TITLES[version], font=font(20), fill=INK)
        for k, step in enumerate(steps):
            shot = DATA[version]["reel"][turn + step]
            cell(page, left + k * size, row * size, size, shot["parts"], "", f"{step}  {shot['clip']}")
    draw.text((8, 2 * size + 60), "RÉF.", font=font(20), fill=INK)
    for k, line in enumerate(reference["label"].split("\n")):
        draw.text((8, 2 * size + 86 + 17 * k), line, font=font(14), fill=INK)
    for k, path in enumerate(reference["cells"]):
        if not path:
            continue
        ground = 2 * size + round(size * reference["ground"])
        draw.rectangle((left + k * size, ground, left + (k + 1) * size, ground + 2), fill=GROUND)
        image = Image.open(path).convert("RGBA").resize((size, size), Image.LANCZOS)
        page.paste(image, (left + k * size, 2 * size), image)
    for k in range(len(steps)):
        draw.line((left + k * size, 0, left + k * size, page.height), fill=(150, 155, 162))
    page.save(OUT / "planche_demi_tour.png")

    # Les deux demi-tours (vers la gauche, puis vers la droite) et le freinage
    spans = [(turn - 14, turn + 26), (turn + 28, turn + 66), (brake - 12, brake + 40)]
    order = [i for a, b in spans for i in range(a, b)] * 2
    timeline = [(i, 1) for i in order] + [(i, 4) for a, b in spans for i in range(a, b)]

    # Cette méthode permet de produire les images une à une lorsque la vidéo s'encode.
    def frames():
        width, height, scale = 640, 480, SIZE / SPAN
        camera = None
        for index, slow in timeline:
            new = DATA["apres"]["reel"][index]
            # Caméra lissée, recalée à chaque coupe
            camera = new["x"] if camera is None or abs(new["x"] - camera) > 6 else camera + (new["x"] - camera) * 0.3
            page = Image.new("RGB", (width * 2, height), BACK)
            for k, version in enumerate(("avant", "apres")):
                shot = DATA[version]["reel"][index]
                panel = Image.new("RGB", (width, height), BACK)
                draw = ImageDraw.Draw(panel)
                ground = height - 60
                for tile in range(math.floor((camera - 8) / 2.2), math.ceil((camera + 8) / 2.2) + 1):
                    x = width / 2 + (tile * 2.2 - camera) * scale
                    draw.rectangle((x, ground, x + 2.2 * scale, height), fill=(176, 166, 152) if tile % 2 else (150, 140, 127))
                draw.rectangle((0, ground, width, ground + 2), fill=GROUND)
                image = sprite(shot["parts"])
                panel.paste(image, (round(width / 2 + (shot["x"] - camera) * scale - SIZE / 2), round(ground - CENTER_Y * scale - SIZE / 2)), image)
                draw.text((12, 8), f"{TITLES[version]}  {shot['label']}", font=font(24), fill=INK)
                draw.text((12, 38), f"état {shot['state']}, piste {shot['clip']}", font=font(16), fill=(80, 84, 92))
                draw.text((width - 170, 12), "vitesse × 0,25" if slow > 1 else "vitesse réelle", font=font(18), fill=(170, 60, 30) if slow > 1 else INK)
                page.paste(panel, (k * width, 0))
            ImageDraw.Draw(page).line((width, 0, width, height), fill=(120, 125, 132), width=2)
            for _ in range(slow):
                yield page

    encode(OUT / "demi_tour.mp4", (1280, 480), frames())


os.makedirs(OUT, exist_ok=True)
names = ONLY or list(DATA["apres"]["clips"])
if MODE == "planches":
    for each in names:
        sheet(each)
elif MODE == "videos":
    for each in names:
        video(each)
else:
    {"silhouettes": silhouettes, "poses": poses, "enchainement": reel, "demi_tour": half_turn}[MODE]()
