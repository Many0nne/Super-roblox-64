# Plateau de rendu des prototypes : lumière, sol, caméras proches de celle du jeu, Novice en blocs pour l'échelle.
import math

import bpy
from mathutils import Vector

from lowpoly import flat_material

# Caméra du jeu : champ vertical de 40 degrés, cadre de 30 studs au plus serré (src/shared/CameraConfig.luau)
GAME_FOV, GAME_FRAME = 40, 30
GAME_DISTANCE = GAME_FRAME / 2 / math.tan(math.radians(GAME_FOV / 2))


# Cette méthode permet de vider Blender et de régler le moteur lorsqu'un rendu commence.
def reset(width, height, fps=60):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    render = scene.render
    render.engine = "BLENDER_EEVEE"
    render.resolution_x, render.resolution_y, render.resolution_percentage = width, height, 100
    render.fps = fps
    render.image_settings.file_format = "PNG"
    scene.eevee.taa_render_samples = 8
    scene.view_settings.view_transform = "Standard"
    return scene


# Cette méthode permet d'éclairer la scène lorsqu'on veut lire les facettes : soleil haut côté caméra, ambiance claire.
def light(scene, background=(0.62, 0.68, 0.76)):
    world = bpy.data.worlds.new("Fond")
    world.use_nodes = True
    nodes, links = world.node_tree.nodes, world.node_tree.links
    shade = next(n for n in nodes if n.type == "BACKGROUND")
    shade.inputs["Color"].default_value = (0.80, 0.86, 1.0, 1)
    shade.inputs["Strength"].default_value = 0.72
    # Le fond visible est uni, indépendant de la lumière d'ambiance
    seen = nodes.new("ShaderNodeBackground")
    seen.inputs["Color"].default_value = (*background, 1)
    mix, path = nodes.new("ShaderNodeMixShader"), nodes.new("ShaderNodeLightPath")
    out = next(n for n in nodes if n.type == "OUTPUT_WORLD")
    links.new(path.outputs["Is Camera Ray"], mix.inputs[0])
    links.new(shade.outputs[0], mix.inputs[1])
    links.new(seen.outputs[0], mix.inputs[2])
    links.new(mix.outputs[0], out.inputs["Surface"])
    scene.world = world
    data = bpy.data.lights.new("Soleil", "SUN")
    data.energy, data.angle, data.color = 2.7, 0.05, (1, 0.96, 0.88)
    sun = bpy.data.objects.new("Soleil", data)
    # Vient du haut, de la droite du personnage (côté caméra) et de l'avant
    sun.rotation_euler = (Vector((-0.75, -0.55, -1.15))).to_track_quat("-Z", "Y").to_euler()
    scene.collection.objects.link(sun)
    return sun


# Cette méthode permet de viser un point lorsque la caméra tourne autour du personnage. `angle` : 0 = de face, 90 = côté
# droit (le personnage regarde vers la droite de l'image). `frame` : hauteur de cadre en studs.
def camera(scene, angle, target, frame, distance=GAME_DISTANCE, elevation=4, name="Camera"):
    data = bpy.data.cameras.new(name)
    data.sensor_fit = "VERTICAL"
    data.angle_y = 2 * math.atan(frame / 2 / distance)
    data.clip_end = 1000
    obj = bpy.data.objects.new(name, data)
    a, e = math.radians(angle), math.radians(elevation)
    direction = Vector((math.sin(a) * math.cos(e), math.cos(a) * math.cos(e), math.sin(e)))
    obj.location = Vector(target) + direction * distance
    obj.rotation_euler = (-direction).to_track_quat("-Z", "Y").to_euler()
    scene.collection.objects.link(obj)
    scene.camera = obj
    return obj


# Cette méthode permet d'ajouter une boîte de décor ou de mannequin lorsqu'on a son centre et sa taille.
def block(collection, name, center, size, material):
    x, y, z = (s / 2 for s in size)
    verts = [(sx * x, sy * y, sz * z) for sz in (-1, 1) for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
    faces = [(3, 2, 1, 0), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)]
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts, [], faces)
    mesh.materials.append(material)
    obj = bpy.data.objects.new(name, mesh)
    obj.location = center
    collection.objects.link(obj)
    return obj


# Cette méthode permet de poser un sol à bandes lorsqu'on juge les appuis : une bande tous les `period` studs.
# Les bandes sont enfants d'un objet vide, à faire défiler pour simuler la course sur place.
def floor(scene, period=2.2, half_width=5, length=16):
    collection = scene.collection
    light_ = flat_material("SolClair", (196, 178, 150))
    dark = flat_material("SolSombre", (150, 132, 112))
    mover = bpy.data.objects.new("Defilement", None)
    collection.objects.link(mover)
    count = int(length / period)
    for i in range(-count, count + 1):
        for k, material in enumerate((light_, dark)):
            tile = block(collection, "Dalle", (0, i * period + k * period / 2, -0.25), (half_width * 2, period / 2, 0.5), material)
            tile.parent = mover
    return mover


# Cette méthode permet de poser le Novice en blocs (mesures de docs/movement.md) lorsqu'on compare les échelles.
def novice(collection, y=0, x=0, colors=None):
    skin = flat_material("NovicePeau", (234, 184, 146))
    shirt = flat_material("NoviceHaut", (74, 144, 226))
    legs = flat_material("NoviceBas", (60, 62, 70))
    hair = flat_material("NoviceCheveux", (92, 58, 38))
    made = [
        block(collection, "N", (x, y, 4.6), (1.2, 1.2, 1.2), skin),
        block(collection, "N", (x, y - 0.1, 5.15), (1.35, 1.35, 0.35), hair),
        block(collection, "N", (x, y, 3.2), (2, 1, 1.6), shirt),
        block(collection, "N", (x, y, 2.2), (2, 1, 0.4), legs),
    ]
    for side in (-1, 1):
        made.append(block(collection, "N", (x + side * 1.5, y, 3.2), (0.98, 0.98, 1.6), shirt))
        made.append(block(collection, "N", (x + side * 1.5, y, 2.25), (0.98, 0.98, 0.3), skin))
        made.append(block(collection, "N", (x + side * 0.5, y, 1.0), (0.98, 0.98, 2.0), legs))
    return made


# Cette méthode permet de rendre l'image courante lorsque la scène est prête.
def shoot(scene, path):
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
