# Rendus de contrôle du Chud : têtes A et B, modèle, planches (trait et noir) et vidéo de chaque piste, demi-tour en course.
# Cadrages fixes.
# blender -b --factory-startup -P tools/blender/sheet_chud.py -- <dossier de sortie> [tetes|modele|idle|run|smash|charge|demitour ...] [--tete B] [--brouillon] [--larme] [--charge B]
# `charge` : la charge du smash seule, puis le coup (charge_A ou charge_B selon le dosage, option provisoire).
# `--larme` : larme montrée partout (portrait, écran de défaite) ; sinon seul l'effondrement du smash la montre.
# `--brouillon` : planches en demi-résolution, sans vidéo, pour itérer vite.
import math
import os
import subprocess
import sys
import tempfile

import bpy

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import chud_anims as anims
import chud_model as model
import stage
from lowpoly import flat_material

FONT = r"C\:/Windows/Fonts/arialbd.ttf"
args = sys.argv[sys.argv.index("--") + 1 :]
VERSION = args.pop(args.index("--tete") + 1) if "--tete" in args else "A"
DOSE = args.pop(args.index("--charge") + 1) if "--charge" in args else "A"
anims.TRACKS["SmashForwardCharge"] = anims.charge_track(DOSE)
DRAFT = "--brouillon" in args
anims.RIG.tear = "--larme" in args
args = [a for a in args if not a.startswith("--")]
OUT = os.path.abspath(args[0])
WANTED = args[1:] or ["tetes", "modele", "idle", "run", "smash", "demitour"]
HOLDER = tempfile.TemporaryDirectory()
TMP = HOLDER.name
LIGHT, DARK = (0.86, 0.88, 0.90), (0.055, 0.06, 0.085)
STRIPE = 2.2
# Course : trois bandes par cycle, pour que le sol boucle avec la piste
RUN_STRIPE = len(anims.clip("Run")) * anims.RUN_SPEED / 60 / 3


# Cette méthode permet de lancer ffmpeg lorsqu'une vidéo ou une planche est assemblée.
def ffmpeg(*options):
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", *options], check=True)


# Cette méthode permet de préparer une scène neuve avec le Chud lorsqu'une planche commence.
def start(width, height, version=VERSION, background=(0.62, 0.68, 0.76), ground=True, stripe=STRIPE):
    scene = stage.reset(width, height)
    scene.eevee.taa_render_samples = 8 if DRAFT else 16
    stage.light(scene, background)
    mover = stage.floor(scene, stripe) if ground else None
    objects, _ = model.build(scene.collection, os.path.join(TMP, "atlas.png"), version)
    rig = anims.RIG.armature(scene.collection, objects, "Chud")
    return scene, rig, mover


# Cette méthode permet de changer la couleur du fond visible lorsqu'on compare clair et sombre.
def backdrop(scene, rgb):
    for node in scene.world.node_tree.nodes:
        if node.type == "BACKGROUND" and node.inputs["Strength"].default_value == 1:
            node.inputs["Color"].default_value = (*rgb, 1)


# Cette méthode permet de rendre une image lorsqu'elle entre dans une planche.
def shot(scene, name):
    path = os.path.join(TMP, name + ".png")
    stage.shoot(scene, path)
    return path


# Cette méthode permet d'assembler des images de même taille, étiquetées, en un seul appel (`fit` : recadrage préalable).
def grid(cells, columns, out, fit="", size=26):
    folder = tempfile.mkdtemp(dir=TMP)
    labels = []
    for i, (path, label) in enumerate(cells):
        os.link(path, os.path.join(folder, f"{i:04d}.png"))
        if label:
            labels.append(f"drawtext=fontfile='{FONT}':text='{label}':x=8:y=6:fontsize={size}:fontcolor=white:box=1:boxcolor=black@0.6:boxborderw=4:enable='eq(n,{i})'")
    rows = -(-len(cells) // columns)
    ffmpeg("-i", os.path.join(folder, "%04d.png"), "-vf", ",".join([*([fit] if fit else []), *labels, f"tile={columns}x{rows}:padding=3:color=gray"]), "-frames:v", "1", out)


# Cette méthode permet de passer toute la scène en noir lorsqu'on juge une silhouette.
def blacken(scene, on=True):
    scene.view_layers[0].material_override = (bpy.data.materials.get("Noir") or flat_material("Noir", (0, 0, 0))) if on else None


POSE = anims.STANCE

if "tetes" in WANTED:
    rows = {"gros": [], "corps": [], "jeu": []}
    for version in ("A", "B"):
        scene, rig, _ = start(640, 640, version, LIGHT, ground=False)
        anims.RIG.apply(rig, POSE)
        close = stage.camera(scene, 90, (0, 0.42, 3.85), 3.1, elevation=0)
        rows["gros"].append((shot(scene, version + "gros"), version))
        whole = stage.camera(scene, 90, (0, 0.30, 2.65), 5.9, elevation=0)
        rows["corps"].append((shot(scene, version + "corps"), version))
        blacken(scene)
        rows["corps"].append((shot(scene, version + "noir"), version))
        blacken(scene, False)
        # Taille du jeu : personnage de 120 px, puis agrandi quatre fois au plus proche voisin pour voir les pixels
        scene.render.resolution_x = scene.render.resolution_y = 160
        stage.camera(scene, 90, (0, 0.30, 2.65), 160 / 120 * 5.25, elevation=0)
        small = []
        for name, rgb, black in (("clair", LIGHT, False), ("sombre", DARK, False), ("noir", LIGHT, True)):
            backdrop(scene, rgb)
            blacken(scene, black)
            small.append((shot(scene, f"{version}120{name}"), ""))
        rows["jeu"] += small
    grid(rows["gros"], 2, os.path.join(OUT, "tetes_gros_plan.png"))
    grid(rows["corps"], 4, os.path.join(OUT, "tetes_corps_silhouette.png"))
    grid(rows["jeu"], 6, os.path.join(OUT, "tetes_120px.png"))
    ffmpeg("-i", os.path.join(OUT, "tetes_120px.png"), "-vf", "scale=iw*3:ih*3:flags=neighbor", "-frames:v", "1", os.path.join(OUT, "tetes_120px_x3.png"))

if "modele" in WANTED:
    scene, rig, _ = start(560, 640, VERSION, LIGHT)
    anims.RIG.apply(rig, POSE)
    stage.camera(scene, 90, (0, 0, 2.70), 6.2)
    paths = []
    for turn in (0, 30, 60, 90, 120, 180):
        rig.rotation_euler.z = turn * 3.14159265 / 180
        paths.append((shot(scene, f"tour{turn}"), f"{turn}"))
    backdrop(scene, DARK)
    for turn in (0, 180):
        rig.rotation_euler.z = turn * 3.14159265 / 180
        paths.append((shot(scene, f"nuit{turn}"), f"{turn}"))
    rig.rotation_euler.z = 0
    backdrop(scene, LIGHT)
    # Cou tendu et rentré, membres pliés : là où un trait pourrait s'ouvrir
    for i, change in enumerate(({"hnod": -25, "clean": -20, "ra_sw": 120, "ra_el": 0}, {"hnod": 30, "clean": 45, "ra_sw": -70, "ra_el": 120}, {"pz": 0.9, "ra_sw": 60, "ra_el": 60}, {"pz": 1.45, "ra_sw": 170, "ra_el": 0, "la_sw": 90, "la_el": 0})):
        anims.RIG.apply(rig, anims.but(POSE, **change))
        paths.append((shot(scene, f"pli{i}"), f"pli {i + 1}"))
    grid(paths, 6, os.path.join(OUT, "modele.png"))


# Cette méthode permet de monter une piste en vidéo et en planche : `shots` = (clé, pose, défilement du sol, étiquette ou None).
def film(name, shots, frame=7.4, ahead=0.1, high=2.85, columns=6, videos=(), black=False, stripe=STRIPE):
    scene, rig, mover = start(1280, 720, stripe=stripe)
    scene.render.resolution_percentage = 50 if DRAFT else 100
    if DRAFT:
        shots, videos = [s for s in shots if s[3] is not None], ()
    stage.camera(scene, 90, (0, ahead, high), frame)
    files, labelled, made = {}, [], {}
    for key, pose, scroll, label in shots:
        # Une pose reprise plus loin dans la piste n'est rendue qu'une fois
        same = repr((sorted(pose.items()), round(scroll % stripe, 4)))
        if key not in files and same in made:
            files[key] = made[same]
        elif key not in files:
            files[key] = made[same] = os.path.join(TMP, name + key + ".png")
            anims.RIG.apply(rig, pose)
            mover.location.y = -scroll % stripe
            stage.shoot(scene, files[key])
        if label is not None:
            labelled.append((key, pose, label))

    # Cette méthode permet d'écrire une vidéo à 60 images par seconde ; `hold` répète chaque image (ralenti).
    def video(path, keys, hold=1):
        folder = tempfile.mkdtemp(dir=TMP)
        for i, key in enumerate(k for k in keys for _ in range(hold)):
            os.link(files[key], os.path.join(folder, f"{i:05d}.png"))
        ffmpeg("-framerate", "60", "-i", os.path.join(folder, "%05d.png"), "-c:v", "libx264", "-pix_fmt", "yuv420p", "-crf", "16", "-r", "60", "-movflags", "+faststart", path)

    order = [key for key, *_ in shots]
    for suffix, pick, hold, repeat in videos:
        video(os.path.join(OUT, f"{name}{suffix}.mp4"), pick(order) * repeat, hold)

    # Cette méthode permet d'assembler la planche, en couleur ou en noir.
    def board(suffix, cells):
        grid(cells, columns, os.path.join(OUT, f"{name}_planche{suffix}.png"), "crop=iw*27/32:ih,scale=510:340", 24)

    board("", [(files[key], label) for key, _, label in labelled])
    if black:
        blacken(scene)
        mover.scale = (0, 0, 0)
        dark = []
        for i, (key, pose, label) in enumerate(labelled):
            anims.RIG.apply(rig, pose)
            path = os.path.join(TMP, f"{name}noir{i}.png")
            stage.shoot(scene, path)
            dark.append((path, label))
        board("_noir", dark)


# Cette méthode permet de lister une piste avec une étiquette à chaque nouvelle pose (images où elle est tenue).
def listed(name, prefix, scroll=0.0, label=True):
    result, at = [], 0
    for index, (ticks, pose) in enumerate(anims.TRACKS[name]):
        for k in range(ticks):
            key = f"{prefix}{at}" if scroll else f"{prefix}{index}"
            result.append((key, pose, at * scroll, f"{at}-{at + ticks - 1}" if label and k == 0 else None))
            at += 1
    return result


if "idle" in WANTED:
    film("idle", listed("Idle", "i"), columns=4, black=True, videos=[("", lambda o: o, 1, 6)])

if "run" in WANTED:
    film("run", listed("Run", "r", anims.RUN_SPEED / 60), columns=4, black=True, stripe=RUN_STRIPE, videos=[("", lambda o: o, 1, 20), ("_ralenti", lambda o: o, 4, 4)])

# Demi-tour : course vers la droite, puis vers la gauche dès l'image suivante (le modèle pivote d'un coup)
if "demitour" in WANTED:
    scene, rig, mover = start(1280, 720, stripe=RUN_STRIPE)
    stage.camera(scene, 90, (0, 0.1, 2.85), 7.4)
    cycle = anims.clip("Run")
    folder, made = tempfile.mkdtemp(dir=TMP), {}
    for side in (1, -1):
        rig.rotation_euler.z = 0 if side > 0 else math.pi
        for i, pose in enumerate(cycle):
            anims.RIG.apply(rig, pose)
            mover.location.y = -side * i * anims.RUN_SPEED / 60 % RUN_STRIPE
            made[side, i] = shot(scene, f"tour{side}{i}")
    order = [(side, t % len(cycle)) for _ in range(2) for side, first in ((1, 0), (-1, 4 * len(cycle))) for t in range(first, first + 4 * len(cycle))]
    for n, key in enumerate(order):
        os.link(made[key], os.path.join(folder, f"{n:05d}.png"))
    ffmpeg("-framerate", "60", "-i", os.path.join(folder, "%05d.png"), "-c:v", "libx264", "-pix_fmt", "yuv420p", "-crf", "16", "-r", "60", "-movflags", "+faststart", os.path.join(OUT, "gauche_droite.mp4"))

if "smash" in WANTED or "charge" in WANTED:
    idle = listed("Idle", "i", label=False)
    shots = idle[:24]
    # Charge complète : une étiquette par dessin, puis la frappe avec toute la pile
    begins = {frame: index for index, (frame, _) in enumerate(anims.keys("SmashForwardCharge")[0])}
    index = 0
    for t, pose in enumerate(anims.clip("SmashForwardCharge")):
        index = begins.get(t, index)
        level = sum(1 for tick, _ in anims.LEVELS if t >= tick)
        shots.append((f"c{index}", pose, 0, f"charge {t} palier {level}" if t in begins else None))
    full = [(key, pose, scroll, label) for key, pose, scroll, label in listed("SmashForward", "s")]
    shots += full + idle[:30]
    if "charge" in WANTED:
        # Même suite et même cadrage que le début de la vidéo du smash, pour comparer les dosages image par image
        film(f"charge_{DOSE}", [(key, pose, scroll, label if label and label.startswith("charge") else None) for key, pose, scroll, label in shots], frame=8.0, ahead=1.35, high=3.05, columns=5, videos=[("", lambda o: o, 1, 1)])
if "smash" in WANTED:
    # Sans charge : un seul étage
    shots += [("q" + key, anims.at_level(pose, 0), scroll, f"sans charge {label}" if label and int(label.split("-")[0]) in [at for at, _ in anims.keys("SmashForward")[0]] else None) for key, pose, scroll, label in full]
    shots += idle[:30]
    film("smash", shots, frame=8.0, ahead=1.35, high=3.05, black=True, videos=[
        ("", lambda o: o, 1, 2),
        ("_ralenti", lambda o: o[24 : 24 + anims.CHARGE_MAX + anims.SMASH_FRAMES], 4, 1),
    ])
print("RENDU", OUT, WANTED)
