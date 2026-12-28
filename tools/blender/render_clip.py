# Vidéo d'une piste vue de profil ou de trois-quarts, à vitesse réelle, et planche d'images successives.
# blender -b --factory-startup -P tools/blender/render_clip.py -- <dossier de sortie> <idle|run|smash> <profil|troisquarts>
import os
import shutil
import subprocess
import sys
import tempfile

import bpy

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import courier_anims as anims
import courier_model as model
import stage

FONT = r"C\:/Windows/Fonts/arialbd.ttf"
OUT, NAME, VIEW = sys.argv[sys.argv.index("--") + 1 :][:3]
OUT = os.path.abspath(OUT)
SECONDS = 5
STRIPE = 2.2
holder = tempfile.TemporaryDirectory()
tmp = holder.name


# Cette méthode permet de lancer ffmpeg lorsqu'une vidéo ou une planche est assemblée.
def ffmpeg(*args):
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", *args], check=True)


# Cette méthode permet de monter la suite d'images d'une vidéo : liste de (clé unique, pose, défilement du sol, numéro).
def sequence():
    if NAME == "run":
        return [(f"r{i}", pose, i * anims.RUN_SPEED / 60, i) for i, pose in enumerate(anims.clip("Run"))]
    idle = anims.clip("Idle")
    if NAME == "idle":
        return [(f"i{i}", pose, 0, i) for i, pose in enumerate(idle)]
    charge, smash = anims.clip("SmashForwardCharge"), anims.clip("SmashForward")
    enter = 8
    shots = [(f"i{i}", idle[i], 0, None) for i in range(18)]
    shots += [(f"e{i}", anims.blend(idle[18 + i], charge[(i - enter) % 16], i / enter), 0, None) for i in range(1, enter)]
    shots += [(f"c{i % 16}", charge[i % 16], 0, None) for i in range(48)]
    shots += [(f"s{i}", pose, 0, i) for i, pose in enumerate(smash)]
    shots += [(f"i{i}", idle[i], 0, None) for i in range(1, 32)]
    return shots


scene = stage.reset(1280, 720)
stage.light(scene)
mover = stage.floor(scene, STRIPE)
objects, _ = model.build(scene.collection, os.path.join(tmp, "atlas.png"))
rig = anims.RIG.armature(scene.collection, objects, "PizzaCourier")
stage.camera(scene, 90 if VIEW == "profil" else 48, (0, 0.55 if NAME == "smash" else 0.1, 2.85), 7.4)

shots = sequence()
files = {}
for key, pose, scroll, _ in shots:
    if key in files:
        continue
    files[key] = os.path.join(tmp, key + ".png")
    anims.RIG.apply(rig, pose)
    mover.location.y = -scroll % STRIPE
    stage.shoot(scene, files[key])


# Cette méthode permet d'écrire une vidéo lorsqu'on a l'ordre des images ; `hold` répète chacune (ralenti).
def video(path, order, hold=1):
    folder = tempfile.mkdtemp(dir=tmp)
    for i, key in enumerate(k for k in order for _ in range(hold)):
        try:
            os.link(files[key], os.path.join(folder, f"{i:05d}.png"))
        except OSError:
            shutil.copy(files[key], os.path.join(folder, f"{i:05d}.png"))
    ffmpeg("-framerate", "60", "-i", os.path.join(folder, "%05d.png"), "-c:v", "libx264", "-pix_fmt", "yuv420p", "-crf", "16", "-r", "60", "-movflags", "+faststart", path)


suffix = "" if VIEW == "profil" else "_troisquarts"
order = [key for key, *_ in shots]
video(os.path.join(OUT, f"{NAME}{suffix}.mp4"), order * max(1, round(SECONDS * 60 / len(order))))
if NAME == "smash":
    # Ralenti x 0,25 : fin de charge, frappe et retour, chaque tick tenu quatre images
    video(os.path.join(OUT, f"smash_ralenti{suffix}.mp4"), order[-(16 + anims.SMASH_FRAMES + 1 + 31) : -20], 4)
if VIEW == "profil":
    numbered = [(key, number) for key, _, _, number in shots if number is not None]
    if NAME == "idle":
        numbered = numbered[::7]
    if NAME == "smash":
        numbered = [n for n in numbered if n[1] in (0, 3, 6, 9, *range(10, 22), 24, 27, *range(30, 49, 3))]
    columns = 6
    folder = tempfile.mkdtemp(dir=tmp)
    for i, (key, _) in enumerate(numbered):
        shutil.copy(files[key], os.path.join(folder, f"{i:03d}.png"))
    labels = ",".join(f"drawtext=fontfile='{FONT}':text='{n}':x=10:y=8:fontsize=30:fontcolor=white:box=1:boxcolor=black@0.6:boxborderw=5:enable='eq(n,{i})'" for i, (_, n) in enumerate(numbered))
    rows = -(-len(numbered) // columns)
    ffmpeg("-i", os.path.join(folder, "%03d.png"), "-vf", f"crop=960:720,scale=480:360,{labels},tile={columns}x{rows}:padding=3:color=white", "-frames:v", "1", os.path.join(OUT, f"{NAME}_planche.png"))
