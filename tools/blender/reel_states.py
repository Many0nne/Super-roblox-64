# Vidéos du lot 2 du Chud, à vitesse réelle, chaque piste dans sa situation : bombe qui vole et explose, prise avec une proie,
# bulle du bouclier, coup reçu puis vol, rebord d'un bloc. Trajectoires et durées lues dans les réglages du jeu.
# blender -b --factory-startup -P tools/blender/reel_states.py -- <dossier de sortie> [<situation> ...|lot2]
# `lot2` : toutes les situations déjà montées, à la suite.
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import chud_anims as anims
import chud_attacks as attacks
import chud_objects as things
import chud_scene as scene
import chud_states as states

args = sys.argv[sys.argv.index("--") + 1 :]
OUT = os.path.abspath(args[0])
os.makedirs(OUT, exist_ok=True)
STATS = anims.game_stats()
TICK = 1 / 60


# Cette méthode permet de lire `count` images d'une piste : en boucle si elle boucle, sinon tenue sur son dernier dessin.
def clip(name, count=None, start=0):
    poses = anims.clip(name)
    count = len(poses) - start if count is None else count
    return [poses[(start + i) % len(poses) if anims.LOOPS[name] else min(start + i, len(poses) - 1)] for i in range(count)]


# Cette méthode permet de décrire une suite d'images d'un seul acteur : `place(i)` rend (x, hauteur des pieds) à l'image i, `more`
# ce qui s'ajoute à l'image.
def solo(name, poses, place=lambda i: (0.0, 0.0), facing=1, more=lambda i: {}):
    frames = []
    for i, pose in enumerate(poses):
        x, y = place(i)
        frames.append({"actors": [(pose, x, y, facing)], "text": name, "low": max(scene.LOW, round((y - 7.0) * 4) / 4), **more(i)})
    return frames


REST = 22


# Bombe : lancée au tick du kit, elle file droit, touche le mannequin et explose ; le titre s'affiche au-dessus, toujours à
# l'endroit. `side` : côté où il regarde et lance
def truth_nuke(side):
    start, y, speed, x0, target = 15, 3.4, 22, -9.0, 3.6
    first = x0 + 1.8
    hit = math.ceil((target - scene.DUMMY_HALF - 1.0 - first) / speed * 60)
    blast_x = side * (first + speed * hit / 60)
    poses = clip("Idle", REST) + clip("SpecialNeutral") + clip("Idle", 74)

    # Cette méthode permet de placer la bombe, puis l'explosion et son titre, à l'image `i` du passage.
    def more(i):
        flight = i - REST - (start - 1)
        found = {"dummies": [(side * target, 0, 0 <= flight - hit < 6)]}
        if 0 <= flight < hit:
            found["objects"] = [("NukeBomb", round(side * (first + speed * flight / 60), 3), y, side)]
        elif flight >= hit:
            at, elapsed = 0, flight - hit
            for ticks, drawing in things.BLAST:
                if at <= elapsed < at + ticks:
                    found["objects"] = [(drawing, blast_x, y, 1)]
                    if things.TITLE_SHOWN[0] <= elapsed <= things.TITLE_SHOWN[1]:
                        found["objects"].append(("NukeTitle", blast_x, y + things.TITLE_AT, 1))
                at += ticks
        return found

    return solo("SpecialNeutral - Truth Nuke", poses, lambda i: (side * x0, 0.0), facing=side, more=more)


# Montée de Chuddha, puis redescente flottante : mêmes vitesses que le spécial haut du kit
def chuddha():
    y, vy, heights = 0.0, 0.0, [0.0] * REST
    tick = 0
    while y > 0 or tick < 6:
        tick += 1
        if tick <= 4:
            vy = 0.0
        elif tick <= 14:
            vy = 60.0
        else:
            vy = 30.0 if tick == 15 else vy
            vy = max(vy - STATS["gravity"] * 0.35 * TICK, -13.0)
        y = max(y + vy * TICK, 0.0)
        heights.append(y)
    length = len(anims.clip("SpecialUp"))
    falling = len(heights) - REST - length
    frames = solo("SpecialUp - Chuddha", clip("Idle", REST) + clip("SpecialUp"), lambda i: (0.0, heights[i]))
    frames += solo("Helpless", clip("Helpless", falling), lambda i: (0.0, heights[REST + length + i]))
    return frames + solo("AttackLand", clip("AttackLand", 10) + clip("LandRecover") + clip("Idle", REST))


# Contre : il attend bras croisés, encaisse sans bouger, puis renvoie
def counter():
    near = lambda i: {"dummies": [(3.4, 0, False)]}
    frames = solo("CounterStance", clip("Idle", REST) + clip("CounterStance", 24), more=near)
    frames += solo("CounterHit - il encaisse et renvoie", clip("CounterHit"), more=lambda i: {"dummies": [(3.4, 0, 4 <= i < 8)]})
    frames += solo("CounterStance - personne ne frappe", clip("Idle", REST) + clip("CounterStance"), more=near)
    return frames + solo("", clip("Idle", REST))


# Cette méthode permet de filmer une prise : saisie, maintien, petit coup, puis `end` (projection ou libération). La proie est un
# second Chud, à 2 studs devant, tourné vers le teneur.
def hold(end):
    caught, prey = 6, 2.0
    frames = []

    # Cette méthode permet d'ajouter un passage : le teneur, la proie et la place de chacun.
    def add(text, holder, victim, at=lambda i: (prey, 0.0), back=lambda i: 0.0, facing=-1):
        for i, (one, two) in enumerate(zip(holder, victim)):
            x, y = at(i)
            frames.append({"actors": [(two, round(x, 3), round(y, 3), facing), (one, round(back(i), 3), 0.0, 1)], "text": text})

    add("Grab", clip("Idle", REST) + clip("Grab", caught + 1), clip("Idle", REST + caught + 1))
    add("Hold et Held", clip("Hold", 50), clip("Held", 50))
    add("Pummel", clip("Pummel"), clip("Held", 15, 50))
    add("Hold et Held", clip("Hold", 24), clip("Held", 24, 65))
    if end == "GrabRelease":
        speed = anims.engine_setting("DefenseConfig", "releaseSpeed")
        slide = [0.0]
        for _ in range(60):
            speed = max(speed - STATS["groundDeceleration"] * TICK, 0)
            slide.append(slide[-1] + speed * TICK)
        add("GrabRelease", clip("GrabRelease"), clip("GrabRelease"), lambda i: (prey + slide[i], 0.0), lambda i: -slide[i])
        add("", clip("Idle", 34), clip("Idle", 34), lambda i: (prey + slide[14 + i], 0.0), lambda i: -slide[14 + i])
        return frames
    move = attacks.MOVES[end]
    thrown = move["startup"]
    # Vol de la proie : l'angle du kit, vitesse d'une projection à mi-pourcentage
    angle, speed = math.radians(42 if end == "ThrowForward" else 140), 46.0
    vx, vy, x, y, path = speed * math.cos(angle), speed * math.sin(angle), prey, 0.6, []
    for _ in range(80):
        x, y = x + vx * TICK, max(y + vy * TICK, 0.0)
        vy -= STATS["gravity"] * 0.8 * TICK
        path.append((x, y))
    total = len(anims.clip(end)) + 26
    holder = clip(end) + clip("Idle", 26)
    add(end, holder[:thrown], clip("Held", thrown, 89))
    add(end, holder[thrown:], clip("Tumble", total - thrown), lambda i: path[i])
    return frames


# Bouclier : levé, un coup bloqué, baissé ; puis cassé
def shield():
    center, full = 2.6, 3.3
    slide = lambda i: -min(i, 14) * 0.12 + min(i, 14) ** 2 * 0.0035
    frames = solo("", clip("Idle", REST))
    frames += solo("Shield", clip("Shield", 40), more=lambda i: {"bubble": (0.0, center, round(full - 0.004 * i, 2))})
    frames += solo("ShieldStun", clip("ShieldStun") + clip("Shield", 20, 3), lambda i: (round(slide(i), 3), 0.0), more=lambda i: {"bubble": (round(slide(i), 3), center, 2.7)})
    end = round(slide(29), 3)
    frames += solo("ShieldDrop", clip("ShieldDrop"), lambda i: (end, 0.0))
    frames += solo("", clip("Idle", REST), lambda i: (end, 0.0))
    frames += solo("Shield", clip("Shield", 26), lambda i: (end, 0.0), more=lambda i: {"bubble": (end, center, round(max(1.3, 2.7 - 0.06 * i), 2))})
    return frames + solo("ShieldBreak", clip("ShieldBreak", 108), lambda i: (end, 0.0)) + solo("", clip("Idle", REST), lambda i: (end, 0.0))


# Roulade des deux côtés : le moteur le retourne d'abord, il roule donc toujours en arrière
def roll():
    travel = 9 / 18
    frames = solo("Roll", clip("Shield", 18), lambda i: (-4.5, 0.0), more=lambda i: {"bubble": (-4.5, 2.6, 3.3)})
    frames += solo("Roll", clip("Roll"), lambda i: (round(-4.5 + travel * min(i + 1, 18), 3), 0.0), facing=-1)
    frames += solo("Roll", clip("Shield", 24), lambda i: (4.5, 0.0), facing=-1, more=lambda i: {"bubble": (4.5, 2.6, 3.3)})
    frames += solo("Roll", clip("Roll"), lambda i: (round(4.5 - travel * min(i + 1, 18), 3), 0.0))
    return frames + solo("", clip("Idle", REST), lambda i: (-4.5, 0.0))


# Cette méthode permet de calculer une chute : hauteurs image par image, de `y` jusqu'au sol, à la vitesse `vy` au départ.
def fall(y, vy=0.0, scale=1.0, limit=None):
    heights = []
    while y > 0:
        vy = max(vy - STATS["gravity"] * scale * TICK, -(limit or STATS["maxFallSpeed"]))
        y = max(y + vy * TICK, 0.0)
        heights.append(y)
    return heights


# Esquive aérienne sur place, puis une autre interrompue par le sol
def dodge():
    high, low = fall(9.0, 40.0), fall(3.0, 14.0)
    long = len(anims.clip("AirDodge"))
    poses = clip("Fall", 6) + clip("AirDodge", long) + clip("Fall", 90)
    frames = solo("AirDodge", poses[: len(high)], lambda i: (0.0, round(high[i], 3)))
    frames += solo("Land", clip("Land") + clip("LandRecover") + clip("Idle", REST))
    frames += solo("AirDodge", (clip("Fall", 4) + clip("AirDodge"))[: len(low)], lambda i: (0.0, round(low[i], 3)))
    return frames + solo("DodgeLand", clip("DodgeLand") + clip("LandRecover")) + solo("", clip("Idle", REST))


# Coups reçus : un petit, puis un gros, étourdi au sol ; un gros qui l'éjecte, il tournoie et retombe
def hits():
    frames = solo("", clip("Idle", REST)) + solo("HitLight", clip("HitLight")) + solo("", clip("Idle", 30))
    frames += solo("HitHeavy", clip("HitHeavy")) + solo("Stunned", clip("Stunned", 60)) + solo("", clip("Idle", 30))
    frames += solo("HitHeavy", clip("HitHeavy", 8))
    heights = fall(0.01, 46.0, 0.8, 110)
    flight = clip("HitHeavy", 8, 8) + clip("Tumble", 90)
    frames += solo("Tumble", flight[: len(heights)], lambda i: (round(-0.16 * i, 3), round(heights[i], 3)))
    end = round(-0.16 * len(heights), 3)
    return frames + solo("Stunned", clip("Stunned", 30), lambda i: (end, 0.0)) + solo("", clip("LandRecover") + clip("Idle", REST), lambda i: (end, 0.0))


# Coup aérien interrompu par le sol
def attack_land():
    heights = fall(2.2, 10.0)
    frames = solo("Fall", clip("Fall", 8), lambda i: (0.0, round(heights[0] + 0.0, 3)))
    frames += solo("AirForward", clip("AirForward", len(heights)), lambda i: (0.0, round(heights[i], 3)))
    return frames + solo("AttackLand", clip("AttackLand", 9)) + solo("", clip("LandRecover") + clip("Idle", REST))


# Rebord : accroche, suspendu, puis une façon de le quitter. Mêmes trajets que `Ledge.actionPosition`
def ledge(leave):
    top, side = 4.6, 0.0
    hang = (side - states.EDGE_Y, top - states.EDGE)
    block = {"block": (side, top), "ground": False, "low": -3.4}
    more = lambda i: block
    name = {"climb": "LedgeClimb", "attack": "LedgeClimb", "roll": "LedgeRoll", "jump": "LedgeJump"}[leave]
    drop = [hang[1] + 2.4 - 0.4 * i for i in range(6)]
    frames = solo("Fall", clip("Fall", 6), lambda i: (hang[0], round(drop[i], 3)), more=more)
    frames += solo("LedgeCatch", clip("LedgeCatch"), lambda i: hang, more=more) + solo("LedgeHang", clip("LedgeHang", 52), lambda i: hang, more=more)
    length = 20 if leave == "attack" else len(anims.clip(name))
    share = {"climb": 0.6, "attack": 0.6, "roll": 0.3, "jump": 1.0}[leave]
    inset = 8.0 if leave == "roll" else 1.2
    rise = max(round(length * share), 1)

    # Cette méthode permet de placer les pieds au tick `t` de la sortie : le long du bord, puis sur le dessus.
    def place(t):
        if t <= rise:
            return round(hang[0], 3), round(hang[1] + (top - hang[1]) * t / rise, 3)
        return round(hang[0] + (side + inset - hang[0]) * (t - rise) / (length - rise), 3), top

    whole = anims.clip(name)
    # Avant l'attaque, la montée se joue en 20 images au lieu de 30
    poses = [whole[min(int(i * len(whole) / length), len(whole) - 1)] for i in range(length)]
    frames += solo(name, poses, lambda i: place(i + 1), more=more)
    stand = (side + inset, top)
    if leave == "attack":
        frames += solo("LedgeAttack", clip("LedgeAttack"), lambda i: stand, more=more)
    if leave == "jump":
        rising, y = [], top
        vy = STATS["jumpSpeed"]
        while vy > 0 or y > top:
            vy = max(vy - STATS["gravity"] * TICK, -STATS["maxFallSpeed"])
            y = max(y + vy * TICK, top if vy < 0 else y)
            rising.append(y)
        poses = clip("Jump", 34) + clip("Fall", 90)
        slide = lambda i: hang[0] + min(i * 0.06, 2.2)
        frames += solo("Jump", poses[: len(rising)], lambda i: (round(slide(i), 3), round(rising[i], 3)), more=lambda i: {**block, "low": max(-3.4, round((rising[i] - 7.0) * 4) / 4)})
        stand = (round(slide(len(rising)), 3), top)
        frames += solo("Land", clip("Land") + clip("LandRecover"), lambda i: stand, more=more)
    return frames + solo("", clip("Idle", REST), lambda i: stand, more=more)


SITUATIONS = {
    "nuke": lambda: truth_nuke(1) + truth_nuke(-1), "chuddha": chuddha, "counter": counter,
    "grabmiss": lambda: solo("Grab - dans le vide", clip("Idle", REST) + clip("Grab") + clip("Idle", REST)),
    "throwforward": lambda: hold("ThrowForward"), "throwback": lambda: hold("ThrowBack"), "grabrelease": lambda: hold("GrabRelease"),
    "shield": shield, "roll": roll, "airdodge": dodge, "hits": hits, "attackland": attack_land,
    "ledgeclimb": lambda: ledge("climb"), "ledgeattack2": lambda: ledge("attack"), "ledgeroll": lambda: ledge("roll"), "ledgejump": lambda: ledge("jump"),
}

for name in args[1:] or [*SITUATIONS, "lot2"]:
    if name == "lot2":
        scene.join(OUT, SITUATIONS, "lot2")
    else:
        # Chaque situation deux fois
        scene.record(os.path.join(OUT, name + ".mp4"), SITUATIONS[name]() * 2)
print("RENDU", OUT)
