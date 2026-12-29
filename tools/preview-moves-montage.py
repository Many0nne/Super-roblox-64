# Monte les vidéos et les planches « avant / après » des coups, à partir de l'export de tools/preview-moves.luau et des images
# de tools/blender/preview_novice.py (NOVICE_VIEW=480,13,3.3). Rien ne passe par Studio.
#   uv run --no-project --python 3.13 --with pillow python tools/preview-moves-montage.py <images> <export.json> <sortie> \
#       <planches|videos|silhouettes|enchainement> [coups...]
# Référence facultative d'une planche : <sortie>/data/ref/<coup>.json ({"label", "ground", "cells": [[titre, png], ...]}).
import functools
import hashlib
import json
import math
import os
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

IMAGES, EXPORT, OUT, MODE, *ONLY = sys.argv[1:]
IMAGES, OUT = Path(IMAGES), Path(OUT)
DATA = json.loads(Path(EXPORT).read_text("utf8"))
SIZE, SPAN, CENTER_Y = (float(v) for v in os.environ.get("NOVICE_VIEW", "480,13,3.3").split(","))
SIZE = int(SIZE)
BACK, INK, GROUND, ZONE = (219, 224, 230), (25, 27, 32), (112, 102, 90), (226, 48, 36)
PHASES = {"Charge": "charge", "Startup": "armé", "Active": "FRAPPE", "Recovery": "retour", "": ""}
SIDES = (("before", "AVANT"), ("after", "APRÈS"))


# Cette méthode permet d'obtenir la police voulue lorsqu'on écrit un texte.
@functools.lru_cache(None)
def font(size):
    return ImageFont.truetype("C:/Windows/Fonts/arialbd.ttf", size)


# Cette méthode permet de retrouver l'image rendue d'une pose, réduite à `size` pixels, lorsqu'on la colle.
@functools.lru_cache(3000)
def load(key, size, black):
    image = Image.open(IMAGES / f"{key}.png").convert("RGBA")
    if size != SIZE:
        image = image.resize((size, size), Image.LANCZOS)
    if black:
        dark = Image.new("RGBA", image.size, (0, 0, 0, 0))
        dark.paste((12, 12, 14, 255), mask=image.getchannel("A"))
        return dark
    return image


# Cette méthode permet de nommer une pose comme preview_novice.py lorsqu'on cherche son image.
def sprite(parts, size, black=False):
    return load(hashlib.md5(json.dumps(parts, separators=(",", ":")).encode()).hexdigest(), size, black)


# Cette méthode permet de dessiner les zones qui touchent lorsqu'une image est dans la fenêtre active ; `x`, `ground` : pieds.
def zones(panel, x, ground, scale, shapes):
    if not shapes:
        return
    veil = Image.new("RGBA", panel.size, (0, 0, 0, 0))
    draw = ImageDraw.Draw(veil)
    for z in shapes:
        box = (x + (z["x"] - z["w"]) * scale, ground - (z["y"] + z["h"]) * scale, x + (z["x"] + z["w"]) * scale, ground - (z["y"] - z["h"]) * scale)
        (draw.ellipse if z["circle"] else draw.rectangle)(box, fill=(*ZONE, 60), outline=(*ZONE, 255), width=2)
    panel.paste(veil, (0, 0), veil)


# Cette méthode permet de dessiner une pose, son sol et ses zones lorsqu'on compose une planche ou une vidéo.
def cell(size, frame, side, air, black=False, show=True):
    panel = Image.new("RGB", (size, size), BACK)
    scale = size / SPAN
    ground = size / 2 + CENTER_Y * scale
    draw = ImageDraw.Draw(panel)
    if air:
        for x in range(0, size, 12):
            draw.line((x, ground, x + 5, ground), fill=(170, 175, 182))
    else:
        draw.rectangle((0, ground, size, ground + 2), fill=GROUND)
    image = sprite(frame[side], size, black)
    panel.paste(image, (0, 0), image)
    if show:
        zones(panel, size / 2, ground, scale, frame["zones"])
    return panel


# Cette méthode permet de resserrer une case sur le corps lorsqu'elle va sur une planche : 9,6 studs, du sol au sommet des zones.
def close(frame, side, size, air, black=False, show=True):
    whole = cell(SIZE, frame, side, air, black, show)
    scale = SIZE / SPAN
    left, bottom = SIZE / 2 - 4.8 * scale, SIZE / 2 + (CENTER_Y + 1.2) * scale
    return whole.crop((round(left), round(bottom - 9.6 * scale), round(left + 9.6 * scale), round(bottom))).resize((size, size), Image.LANCZOS)


# Cette méthode permet de lister les versions d'un coup (sans charge, à pleine charge) lorsqu'on le monte.
def versions(slot):
    return [m for m in DATA["moves"] if m["slot"] == slot]


# Cette méthode permet de nommer l'instant d'une image lorsqu'on l'écrit sur une planche.
def moment(move, frame):
    tick = frame["tick"]
    if not frame["phase"]:
        return "fond"
    own = tick if frame["phase"] == "Charge" else tick - move["charge"]
    return f"{PHASES[frame['phase']]} {own}"


# Cette méthode permet de nommer la version d'un coup utilisable partout lorsqu'on l'écrit : sol ou air, sens.
def place(move):
    return ("en l'air" if move["air"] else "au sol") + (" à gauche" if move["facing"] < 0 else " à droite")


# Cette méthode permet de monter la planche d'un coup lorsqu'on le juge : avant et après aux mêmes moments, puis la référence.
def sheet(slot):
    size, left = 210, 92
    moves = versions(slot)
    reference = OUT / "data" / "ref" / f"{slot}.json"
    reference = json.loads(reference.read_text("utf8")) if reference.exists() else None
    rows = [(move, [f for f in move["frames"] if f["key"]]) for move in moves]
    columns = max([len(frames) for _, frames in rows] + [len(reference["cells"]) if reference else 0])
    page = Image.new("RGB", (left + size * columns, 24 + size * (2 * len(rows) + (1 if reference else 0))), BACK)
    draw = ImageDraw.Draw(page)
    m = moves[0]
    draw.text((8, 3), f"{m['label']} ({slot}) : {m['startup']} / {m['active']} / {m['recovery']}", font=font(17), fill=INK)
    y = 24
    for move, frames in rows:
        for side, title in SIDES:
            draw.text((6, y + 80), title, font=font(18), fill=INK)
            if move["charge"]:
                draw.text((6, y + 102), "pleine charge", font=font(12), fill=INK)
            elif len(moves) > 2:
                draw.text((6, y + 102), place(move).replace(" à ", "\nà "), font=font(12), fill=INK)
            for k, frame in enumerate(frames):
                page.paste(close(frame, side, size, move["air"]), (left + k * size, y))
                draw.text((left + k * size + 5, y + 3), moment(move, frame), font=font(15), fill=ZONE if frame["phase"] == "Active" else INK)
            y += size
    if reference:
        draw.text((6, y + 74), "RÉF.", font=font(18), fill=INK)
        for k, line in enumerate(reference["label"].split("\n")):
            draw.text((6, y + 98 + 15 * k), line, font=font(12), fill=INK)
        for k, (title, path) in enumerate(reference["cells"]):
            image = Image.open(path).convert("RGBA").resize((size, size), Image.LANCZOS)
            floor = y + round(size * reference["ground"])
            draw.rectangle((left + k * size, floor, left + (k + 1) * size, floor + 1), fill=GROUND)
            page.paste(image, (left + k * size, y), image)
            draw.text((left + k * size + 5, y + 3), title, font=font(15), fill=ZONE if "frappe" in title else INK)
    for k in range(columns):
        draw.line((left + k * size, 24, left + k * size, page.height), fill=(150, 155, 162))
    for row in range(1, page.height // size):
        draw.line((0, 24 + row * size, page.width, 24 + row * size), fill=(90, 95, 102), width=2)
    page.save(OUT / f"planche_{slot}.png")


# Cette méthode permet d'aligner l'image de frappe des coups en noir lorsqu'on vérifie qu'aucun ne se confond.
def silhouettes():
    size, columns = 250, 7
    moves = [m for m in DATA["moves"] if m["charge"] == 0]
    page = Image.new("RGB", (columns * size, math.ceil(len(moves) / columns) * (size + 24)), BACK)
    draw = ImageDraw.Draw(page)
    for k, move in enumerate(moves):
        x, y = k % columns * size, k // columns * (size + 24)
        frame = next(f for f in move["frames"] if f["tick"] == move["startup"] + 1)
        page.paste(close(frame, "after", size, move["air"], True, False), (x, y + 24))
        draw.text((x + 6, y + 3), move["label"], font=font(17), fill=INK)
    page.save(OUT / "silhouettes.png")


# Cette méthode permet de monter la vidéo d'un coup utilisable partout lorsqu'on le juge : à droite en haut, à gauche en bas,
# avant et après côte à côte ; vitesse réelle répétée, puis au quart. Une vidéo au sol, une en l'air.
def quad(slot):
    width, height = 2 * SIZE + 20, 2 * (SIZE + 34)
    for air, name in ((False, "sol"), (True, "air")):
        pair = [m for m in versions(slot) if m["air"] == air]

        # Cette méthode permet de composer une image de la vidéo lorsqu'on l'encode.
        def shot(index, slow):
            page = Image.new("RGB", (width, height), BACK)
            draw = ImageDraw.Draw(page)
            for row, move in enumerate(pair):
                frame, y = move["frames"][index], row * (SIZE + 34)
                for k, (side, title) in enumerate(SIDES):
                    x = k * (SIZE + 20)
                    page.paste(cell(SIZE, frame, side, air), (x, y + 34))
                    draw.text((x + 10, y + 6), f"{title}  {move['label']} {place(move)}", font=font(20), fill=INK)
                    draw.text((x + 10, y + 38), moment(move, frame) if frame["phase"] else "", font=font(18), fill=ZONE if frame["phase"] == "Active" else INK)
            draw.line((width // 2, 0, width // 2, height), fill=(120, 125, 132), width=2)
            draw.text((width - 142, 8), "vitesse × 0,25" if slow else "vitesse réelle", font=font(18), fill=(170, 60, 30) if slow else INK)
            return page.tobytes()

        # Cette méthode permet de dérouler les images lorsqu'on encode : vitesse réelle, puis au quart.
        def frames():
            fast = [shot(k, False) for k in range(len(pair[0]["frames"]))]
            for _ in range(3):
                yield from fast
            for k in range(len(fast)):
                slow = shot(k, True)
                for _ in range(4):
                    yield slow

        encode(OUT / f"{slot}_{name}.mp4", (width, height), frames())


# Cette méthode permet d'écrire une vidéo lorsqu'on a ses images : elles passent à ffmpeg au fil de l'eau.
def encode(path, size, frames):
    command = ["ffmpeg", "-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{size[0]}x{size[1]}", "-r", "60", "-i", "-",
               "-c:v", "libx264", "-preset", "veryfast", "-threads", "2", "-pix_fmt", "yuv420p", "-crf", "17", "-movflags", "+faststart", str(path)]
    with subprocess.Popen(command, stdin=subprocess.PIPE) as process:
        for image in frames:
            process.stdin.write(image)
    assert process.returncode == 0, path


# Cette méthode permet de monter la vidéo d'un coup lorsqu'on le juge : vitesse réelle répétée, puis au quart. Un smash passe
# d'abord sans charge, puis à pleine charge.
def video(slot):
    if len(versions(slot)) > 2:
        return quad(slot)
    width, height = 2 * SIZE + 20, SIZE + 40
    cache = {}

    # Cette méthode permet de composer une image de la vidéo une seule fois lorsqu'elle revient plusieurs fois.
    def shot(move, index, slow):
        key = (move["charge"], index, slow)
        if key not in cache:
            frame = move["frames"][index]
            page = Image.new("RGB", (width, height), BACK)
            draw = ImageDraw.Draw(page)
            for k, (side, title) in enumerate(SIDES):
                page.paste(cell(SIZE, frame, side, move["air"]), (k * (SIZE + 20), 40))
                draw.text((k * (SIZE + 20) + 10, 8), f"{title}  {move['label']}" + (" (pleine charge)" if move["charge"] else ""), font=font(22), fill=INK)
                draw.text((k * (SIZE + 20) + 10, 44), moment(move, frame) if frame["phase"] else "", font=font(18), fill=ZONE if frame["phase"] == "Active" else INK)
            draw.line((width // 2, 0, width // 2, height), fill=(120, 125, 132), width=2)
            draw.text((width - 142, 12), "vitesse × 0,25" if slow else "vitesse réelle", font=font(18), fill=(170, 60, 30) if slow else INK)
            cache[key] = page.tobytes()
        return cache[key]

    # Cette méthode permet de dérouler les images de la vidéo d'un coup lorsqu'on l'encode : vitesse réelle, puis au quart.
    def frames():
        for move in versions(slot):
            for _ in range(3 if not move["charge"] else 2):
                for index in range(len(move["frames"])):
                    yield shot(move, index, False)
            # Au ralenti, la charge passe à vitesse réelle : c'est le coup qu'on regarde
            for index, frame in enumerate(move["frames"]):
                for _ in range(1 if frame["phase"] == "Charge" else 4):
                    yield shot(move, index, True)

    encode(OUT / f"{slot}.mp4", (width, height), frames())


# Cette méthode permet de monter l'enchaînement joué par la simulation lorsqu'on juge les raccords : la caméra suit le
# combattant, même trajectoire des deux côtés.
def reel():
    width, height, scale = 800, 620, 27
    size = round(SPAN * scale)

    # Cette méthode permet de dérouler les images de l'enchaînement lorsqu'on l'encode, caméra lissée.
    def frames():
        camera_x, camera_y = 0.0, 0.0
        for shot in DATA["reel"]:
            camera_x += (shot["x"] - camera_x) * 0.16
            camera_y += (max(0, shot["y"] - 9) - camera_y) * 0.2
            page = Image.new("RGB", (width * 2, height), BACK)
            for k, (side, title) in enumerate(SIDES):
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
                image = sprite(shot[side], size)
                x = width / 2 + (shot["x"] - camera_x) * scale
                feet = ground - shot["y"] * scale
                panel.paste(image, (round(x - size / 2), round(feet - CENTER_Y * scale - size / 2)), image)
                zones(panel, x, feet, scale, shot["zones"])
                draw.text((14, 10), f"{title}  {shot['label']}", font=font(26), fill=INK)
                draw.text((14, 44), f"état {shot['state']} {shot['move']} {shot['tick'] or ''}", font=font(18), fill=(80, 84, 92))
                page.paste(panel, (k * width, 0))
            ImageDraw.Draw(page).line((width, 0, width, height), fill=(120, 125, 132), width=2)
            yield page.tobytes()

    encode(OUT / "enchainement.mp4", (width * 2, height), frames())


OUT.mkdir(parents=True, exist_ok=True)
slots = ONLY or list(dict.fromkeys(m["slot"] for m in DATA["moves"]))
if MODE in ("planches", "videos"):
    with ThreadPoolExecutor(4) as pool:
        list(pool.map(sheet if MODE == "planches" else video, slots))
else:
    {"silhouettes": silhouettes, "enchainement": reel}[MODE]()
