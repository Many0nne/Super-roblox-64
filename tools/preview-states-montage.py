# Monte les planches et les vidéos des scènes exportées par tools/preview-states.luau, avant et après côte à côte, à partir des
# images de tools/blender/preview_novice.py (NOVICE_PARTS=scenes ou scenekeys, NOVICE_VIEW=480,15,3.3).
#   uv run --no-project --python 3.13 --with pillow python tools/preview-states-montage.py <images> <avant.json> <apres.json> \
#       <sortie> <planches|videos> [scènes...]
# Référence facultative d'une planche : <sortie>/data/refs/<scène>.json ([{"label", "cells": [[titre, png], ...]}, ...]).
import functools
import hashlib
import json
import os
import subprocess
import sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

IMAGES, BEFORE, AFTER, OUT, MODE, *ONLY = sys.argv[1:]
IMAGES, OUT = Path(IMAGES), Path(OUT)
SIZE, SPAN, CENTER_Y = (float(v) for v in os.environ.get("NOVICE_VIEW", "480,15,3.3").split(","))
SIZE = int(SIZE)
BACK, INK, BUBBLE = (219, 224, 230), (25, 27, 32), (90, 170, 255)
SIDES = ("AVANT", "APRÈS")


# Cette méthode permet de lire les scènes d'un export lorsqu'on les monte.
@functools.lru_cache(None)
def scenes(path):
    return {scene["name"]: scene for scene in json.loads(Path(path).read_text("utf8"))["scenes"]}


# Cette méthode permet d'obtenir la police voulue lorsqu'on écrit un texte.
@functools.lru_cache(None)
def font(size):
    return ImageFont.truetype("C:/Windows/Fonts/arialbd.ttf", size)


# Cette méthode permet de composer une image d'une scène (corps, bulles) lorsqu'on la colle.
def cell(frame):
    key = hashlib.md5(json.dumps(frame["parts"], separators=(",", ":")).encode()).hexdigest()
    panel = Image.new("RGB", (SIZE, SIZE), BACK)
    image = Image.open(IMAGES / f"{key}.png").convert("RGBA")
    panel.paste(image, (0, 0), image)
    scale = SIZE / SPAN
    for bubble in frame["bubbles"]:
        veil = Image.new("RGBA", panel.size, (0, 0, 0, 0))
        x, y, r = SIZE / 2 + bubble["x"] * scale, SIZE / 2 + (CENTER_Y - bubble["y"]) * scale, bubble["r"] * scale
        ImageDraw.Draw(veil).ellipse((x - r, y - r, x + r, y + r), fill=(*BUBBLE, 70), outline=(*BUBBLE, 255), width=2)
        panel.paste(veil, (0, 0), veil)
    return panel


# Cette méthode permet de monter la planche d'une scène lorsqu'on la juge : avant, après, puis les références.
def sheet(name):
    size, left = 230, 84
    pair = [scenes(BEFORE)[name], scenes(AFTER)[name]]
    keys = pair[1]["keys"]
    path = OUT / "data" / "refs" / f"{name}.json"
    references = json.loads(path.read_text("utf8")) if path.exists() else []
    page = Image.new("RGB", (left + size * len(keys), 26 + size * 2 + 150 * len(references)), BACK)
    draw = ImageDraw.Draw(page)
    draw.text((8, 3), pair[1]["title"], font=font(17), fill=INK)
    for row, scene in enumerate(pair):
        y = 26 + row * size
        for k, tick in enumerate(keys):
            frame = scene["frames"][tick - 1]
            crop = cell(frame)
            if SPAN <= 16:
                crop = crop.crop((int(SIZE * 0.13), int(SIZE * 0.2), int(SIZE * 0.87), int(SIZE * 0.94)))
            page.paste(crop.resize((size, size), Image.LANCZOS), (left + k * size, y))
            draw.text((left + k * size + 5, y + 3), f"{tick}  {frame['label']}", font=font(12), fill=INK)
        draw.text((6, y + 90), SIDES[row], font=font(17), fill=INK)
    for row, reference in enumerate(references):
        y = 26 + 2 * size + row * 150
        draw.text((6, y + 40), reference["label"], font=font(12), fill=INK)
        for k, (title, png) in enumerate(reference["cells"]):
            image = Image.open(png).convert("RGBA").resize((150, 150), Image.LANCZOS)
            draw.line((left + k * 154, y + 96, left + k * 154 + 150, y + 96), fill=(112, 102, 90))
            page.paste(image, (left + k * 154, y), image)
            draw.text((left + k * 154 + 4, y + 2), title, font=font(12), fill=INK)
    for k in range(len(keys)):
        draw.line((left + k * size, 26, left + k * size, 26 + 2 * size), fill=(150, 155, 162))
    draw.line((0, 26 + size, page.width, 26 + size), fill=(90, 95, 102), width=2)
    page.save(OUT / f"planche_{name}.png")


# Cette méthode permet de monter la vidéo d'une scène lorsqu'on la juge : vitesse réelle, puis au quart (à la moitié au-delà de
# 200 images, une seule fois à vitesse réelle au-delà de 400).
def video(name):
    pair = [scenes(BEFORE)[name], scenes(AFTER)[name]]
    count = len(pair[1]["frames"])
    width, height = 2 * SIZE + 20, SIZE + 40
    width += width % 2

    # Cette méthode permet de composer une image de la vidéo lorsqu'on l'encode.
    def shot(index, slow):
        page = Image.new("RGB", (width, height), BACK)
        draw = ImageDraw.Draw(page)
        for k, scene in enumerate(pair):
            frame = scene["frames"][index]
            page.paste(cell(frame), (k * (SIZE + 20), 40))
            draw.text((k * (SIZE + 20) + 10, 3), f"{SIDES[k]}  {scene['title']}", font=font(17), fill=INK)
            draw.text((k * (SIZE + 20) + 10, 23), f"{index + 1}  {frame['label']}", font=font(13), fill=(90, 94, 102))
        draw.line((SIZE + 10, 0, SIZE + 10, height), fill=(120, 125, 132), width=2)
        text = {1: "vitesse réelle", 2: "vitesse × 0,5", 4: "vitesse × 0,25"}[slow]
        draw.text((width - 120, 22), text, font=font(13), fill=(170, 60, 30) if slow > 1 else INK)
        return page.tobytes()

    command = ["ffmpeg", "-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{width}x{height}", "-r", "60", "-i", "-",
               "-c:v", "libx264", "-preset", "veryfast", "-threads", "2", "-pix_fmt", "yuv420p", "-crf", "18", "-movflags", "+faststart", str(OUT / f"{name}.mp4")]
    with subprocess.Popen(command, stdin=subprocess.PIPE) as process:
        fast = [shot(index, 1) for index in range(count)]
        for _ in range(1 if count > 200 else 2):
            for image in fast:
                process.stdin.write(image)
        slow = 1 if count > 400 else 2 if count > 200 else 4
        for index in range(count if slow > 1 else 0):
            image = shot(index, slow)
            for _ in range(slow):
                process.stdin.write(image)
    assert process.returncode == 0, name
    return name


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    names = [n for n in scenes(AFTER) if not ONLY or n in ONLY]
    with ProcessPoolExecutor(4) as pool:
        list(pool.map(sheet if MODE == "planches" else video, names))
