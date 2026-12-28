# Planche de contrôle : images successives d'une piste, numérotées, dans la vue choisie.
# blender -b --factory-startup -P tools/blender/sheet_poses.py -- <sortie.png> <piste> <images: 0,5,10 ou 0:22:2> [angle] [colonnes] [noir]
import os
import subprocess
import sys
import tempfile

import bpy

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import courier_anims as anims
import courier_model as model
import stage
from lowpoly import flat_material

FONT = r"C\:/Windows/Fonts/arialbd.ttf"

args = sys.argv[sys.argv.index("--") + 1 :]
out, clip, frames = args[0], args[1], args[2]
angle = float(args[3]) if len(args) > 3 else 90
columns = int(args[4]) if len(args) > 4 else 6
black = "noir" in args[5:]
wide = clip.startswith("Smash")
frames = list(range(*map(int, frames.split(":")))) if ":" in frames else [int(f) for f in frames.split(",")]
holder = tempfile.TemporaryDirectory()
tmp = holder.name

scene = stage.reset(480 if wide else 420, 360 if wide else 340)
stage.light(scene)
mover = stage.floor(scene)
objects, _ = model.build(scene.collection, os.path.join(tmp, "atlas.png"))
rig = anims.RIG.armature(scene.collection, objects, "PizzaCourier")
# Le smash avance loin : cadre plus large, le même d'une version à l'autre
stage.camera(scene, angle, (0, 0.75, 2.75), 7.0) if wide else stage.camera(scene, angle, (0, 0.45, 2.75), 6.6)
if black:
    mover.scale = (0, 0, 0)
    scene.view_layers[0].material_override = flat_material("Noir", (0, 0, 0))
anims.RIG.reach = 0
poses = anims.clip(clip)
for i, frame in enumerate(frames):
    anims.RIG.apply(rig, poses[frame % len(poses)])
    if clip == "Run":
        mover.location.y = -(frame * anims.RUN_SPEED / 60) % 2.2
    bpy.context.view_layer.update()
    stage.shoot(scene, os.path.join(tmp, f"{i:03d}.png"))
labels = ",".join(f"drawtext=fontfile='{FONT}':text='{f}':x=8:y=6:fontsize=26:fontcolor=white:box=1:boxcolor=black@0.6:boxborderw=4:enable='eq(n,{i})'" for i, f in enumerate(frames))
rows = -(-len(frames) // columns)
subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", os.path.join(tmp, "%03d.png"), "-vf", f"{labels},tile={columns}x{rows}:padding=2:color=white", "-frames:v", "1", out], check=True)
print("ALLONGE", round(anims.RIG.reach, 3))
