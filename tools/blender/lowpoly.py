# Outils communs aux modèles low-poly : palette et texture dessinées par code, pièces rigides faites de volumes fermés.
#
# Repère Blender : x vers la droite du personnage, y vers l'avant, z vers le haut, sol à z = 0. Roblox : (x, z, -y).
import math

import bmesh
import bpy
import numpy as np
from mathutils import Vector

ATLAS = 512
CELL = 32


class Atlas:
    """Texture unique du personnage : cases de couleur unie en bas, dessins (visage, emblèmes) en haut."""

    # Cette méthode permet de réserver une case unie par couleur lorsque la texture du personnage est créée.
    # `transparent` : opacité des cases qui laissent voir la couleur du joueur (0 = elle seule, 0,3 = voile par-dessus).
    def __init__(self, colors, transparent):
        self.pixels = np.ones((ATLAS, ATLAS, 4), dtype=np.float32)
        self.cells = {}
        self.regions = {}
        for index, (name, rgb) in enumerate(colors.items()):
            col, row = index % (ATLAS // CELL), index // (ATLAS // CELL)
            x, y = col * CELL, row * CELL
            self.pixels[y : y + CELL, x : x + CELL, :3] = np.array(rgb) / 255
            self.pixels[y : y + CELL, x : x + CELL, 3] = transparent.get(name, 1)
            self.cells[name] = ((x + CELL / 2) / ATLAS, (y + CELL / 2) / ATLAS)

    # Cette méthode permet de peindre un dessin dans une zone lorsque `shapes` donne ses aplats, du fond vers le dessus.
    # Chaque aplat est (couleur, test(u, v)) en coordonnées du dessin ; suréchantillonné 4 x 4 pour lisser les bords.
    def paint(self, name, x, y, width, height, bounds, background, shapes):
        u0, u1, v0, v1 = bounds
        scale = 4
        us = u0 + (np.arange(width * scale) + 0.5) / (width * scale) * (u1 - u0)
        vs = v0 + (np.arange(height * scale) + 0.5) / (height * scale) * (v1 - v0)
        u, v = np.meshgrid(us, vs)
        image = np.empty((height * scale, width * scale, 3), dtype=np.float32)
        image[:] = np.array(background) / 255
        for rgb, test in shapes:
            image[test(u, v)] = np.array(rgb) / 255
        image = image.reshape(height, scale, width, scale, 3).mean(axis=(1, 3))
        self.pixels[y : y + height, x : x + width, :3] = image
        self.regions[name] = (x, y, width, height, bounds)

    # Cette méthode permet de placer un sommet dans un dessin de la texture lorsqu'une face porte ce dessin.
    def uv(self, name, u, v):
        x, y, width, height, (u0, u1, v0, v1) = self.regions[name]
        # Demi-pixel de marge : le filtrage bilinéaire ne déborde pas sur le dessin voisin
        px = x + min(max((u - u0) / (u1 - u0) * width, 0.75), width - 0.75)
        py = y + min(max((v - v0) / (v1 - v0) * height, 0.75), height - 0.75)
        return (px / ATLAS, py / ATLAS)

    # Cette méthode permet d'écrire la texture en PNG et de la charger dans Blender lorsque le dessin est fini.
    def image(self, name, path):
        image = bpy.data.images.new(name, ATLAS, ATLAS, alpha=True)
        image.pixels.foreach_set(self.pixels.ravel())
        image.filepath_raw = path
        image.file_format = "PNG"
        image.save()
        image.pack()
        # Opacité lue telle quelle : sinon les cases du joueur, transparentes, perdent leur couleur
        image.alpha_mode = "CHANNEL_PACKED"
        return image


# Cette méthode permet de tester l'intérieur d'une ellipse, penchée de `tilt` degrés, lorsqu'on dessine un aplat.
def ellipse(cx, cy, rx, ry, tilt=0):
    c, s = math.cos(math.radians(tilt)), math.sin(math.radians(tilt))
    return lambda u, v: (((u - cx) * c + (v - cy) * s) / rx) ** 2 + ((-(u - cx) * s + (v - cy) * c) / ry) ** 2 <= 1


# Cette méthode permet de tester l'intérieur d'un polygone quelconque lorsqu'on dessine un aplat (règle pair-impair).
def polygon(points):
    # Cette méthode permet de tester une grille de points lorsque l'aplat est peint.
    def test(u, v):
        inside = np.zeros(u.shape, dtype=bool)
        for (ax, ay), (bx, by) in zip(points, points[1:] + points[:1]):
            if ay == by:
                continue
            crosses = (ay > v) != (by > v)
            inside ^= crosses & (u < (bx - ax) * (v - ay) / (by - ay) + ax)
        return inside

    return test


# Cette méthode permet de combiner deux aplats (intersection) lorsqu'un dessin en découpe un autre.
def both(a, b):
    return lambda u, v: a(u, v) & b(u, v)


# Cette méthode permet de tracer un anneau horizontal lorsque le volume s'étire en hauteur : demi-largeur `w`, profondeur
# avant et arrière distinctes, `power` < 1 pour un contour plus carré. Le premier sommet est à `phase` degrés de l'avant ;
# `angles` donne sinon les sommets un par un (facettes inégales : coutures, pans du visage).
def ring_z(cx, cy, z, w, front, back=None, n=6, phase=0, power=1.0, angles=None):
    back = front if back is None else back
    points = []
    for degrees in angles or [phase + 360 * i / n for i in range(n)]:
        a = math.radians(degrees)
        s, c = math.sin(a), math.cos(a)
        x = cx + w * math.copysign(abs(s) ** power, s)
        y = cy + (front if c > 0 else back) * math.copysign(abs(c) ** power, c)
        points.append(Vector((x, y, z)))
    return points


class Part:
    """Une pièce rigide : des volumes fermés emboîtés, un pivot, des faces à couleur unie ou dessinées."""

    # Cette méthode permet de commencer une pièce lorsque son nom et son pivot (position au repos) sont connus.
    def __init__(self, atlas, name, pivot):
        self.atlas, self.name, self.pivot = atlas, name, Vector(pivot)
        self.shells = []

    # Cette méthode permet d'ajouter un volume fermé lorsque ses sommets et faces (indices, couleur, uv) sont prêts.
    def shell(self, verts, faces):
        self.shells.append(([Vector(v) for v in verts], faces))
        return self

    # Cette méthode permet de relier des anneaux successifs en un volume fermé (manchon, tête, chaussure).
    # `color` est un nom, une liste par bande, ou une fonction (bande, côté) ; `drawing(bande, côté, point)` rend
    # (dessin, u, v) pour les faces qui portent un dessin, sinon None.
    def loft(self, rings, color, caps=None, drawing=None):
        n = len(rings[0])
        verts = [p for ring in rings for p in ring]
        faces = []

        # Cette méthode permet de lire la couleur d'un pan, quelle que soit la forme de `color`.
        def pick(band, side):
            if callable(color):
                return color(band, side)
            return color if isinstance(color, str) else color[band]

        for band in range(len(rings) - 1):
            for side in range(n):
                a, b = band * n + side, band * n + (side + 1) % n
                corners = [a, b, b + n, a + n]
                uvs = None
                if drawing:
                    found = [drawing(band, side, k) for k in ((band, side), (band, side + 1), (band + 1, side + 1), (band + 1, side))]
                    if all(found):
                        uvs = [self.atlas.uv(*f) for f in found]
                faces.append((corners, pick(band, side), uvs))
        first, last = caps or (pick(0, 0), pick(len(rings) - 2, 0))
        faces.append((list(range(n)), first, None))
        faces.append((list(range((len(rings) - 1) * n, len(rings) * n)), last, None))
        return self.shell(verts, faces)

    # Cette méthode permet d'ajouter une boîte, éventuellement orientée et effilée (`taper` = échelle du dessus).
    def box(self, center, size, color, taper=(1, 1), rotation=None):
        rings = []
        for sz, scale in ((-0.5, (1, 1)), (0.5, taper)):
            ring = []
            for sx, sy in ((-0.5, -0.5), (0.5, -0.5), (0.5, 0.5), (-0.5, 0.5)):
                p = Vector((sx * size[0] * scale[0], sy * size[1] * scale[1], sz * size[2]))
                ring.append(Vector(center) + (rotation @ p if rotation else p))
            rings.append(ring)
        return self.loft(rings, color)

    # Cette méthode permet de tirer une mèche, un doigt ou un pouce le long d'une suite de points : section de `n` côtés,
    # largeurs (dans le plan `across`, épaisseur) par point ; une largeur nulle au bout donne une pointe.
    def tube(self, points, sizes, color, across=(1, 0, 0), n=4, turn=0.5, caps=None):
        points = [Vector(p) for p in points]
        rings, tip = [], None
        for i, (p, (width, depth)) in enumerate(zip(points, sizes)):
            axis = (points[min(i + 1, len(points) - 1)] - points[max(i - 1, 0)]).normalized()
            side = (Vector(across) - axis * axis.dot(Vector(across))).normalized()
            up = axis.cross(side)
            if width == 0:
                tip = p
                break
            ring = []
            for k in range(n):
                a = 2 * math.pi * (k + turn) / n
                # Section carrée (n = 4, turn = 0,5) : les coins tombent sur les demi-largeurs demandées
                grow = 1 / math.cos(math.pi / n) if turn else 1
                ring.append(p + side * math.cos(a) * width * grow + up * math.sin(a) * depth * grow)
            rings.append(ring)
        if tip is None:
            return self.loft(rings, color, caps)
        pick = (lambda band, side: color) if isinstance(color, str) else color if callable(color) else (lambda band, side: color[band])
        verts = [p for ring in rings for p in ring] + [tip]
        faces = [([(b * n + k), b * n + (k + 1) % n, (b + 1) * n + (k + 1) % n, (b + 1) * n + k], pick(b, k), None) for b in range(len(rings) - 1) for k in range(n)]
        last = (len(rings) - 1) * n
        faces += [([last + k, last + (k + 1) % n, len(verts) - 1], pick(len(rings) - 1, k), None) for k in range(n)]
        faces.append((list(range(n)), pick(0, 0), None))
        return self.shell(verts, faces)

    # Cette méthode permet de poser un ruban (bretelle, anse) lorsqu'il suit une suite de points et de normales.
    def ribbon(self, points, normals, width, thickness, color, across=(1, 0, 0)):
        across = Vector(across)
        rings = []
        for p, normal in zip(points, normals):
            p, normal = Vector(p), Vector(normal).normalized()
            w, t = across * width / 2, normal * thickness
            rings.append([p - w - normal * 0.05, p + w - normal * 0.05, p + w + t, p - w + t])
        return self.loft(rings, color)

    # Cette méthode permet d'obtenir la pièce de l'autre côté du corps lorsque la droite est modelée.
    def mirrored(self, name):
        other = Part(self.atlas, name, (-self.pivot.x, self.pivot.y, self.pivot.z))
        for verts, faces in self.shells:
            flipped = [(c[::-1], color, uvs[::-1] if uvs else None) for c, color, uvs in faces]
            other.shells.append(([Vector((-v.x, v.y, v.z)) for v in verts], flipped))
        return other

    # Cette méthode permet de créer l'objet Blender lorsque la pièce est modelée : origine sur le pivot, faces planes
    # triangulées, normales vers l'extérieur (vérifiées volume par volume), deux matériaux au plus.
    def build(self, materials, collection):
        mesh = bpy.data.meshes.new(self.name)
        used = []
        bm = bmesh.new()
        layer = bm.loops.layers.uv.new("UVMap")
        for verts, faces in self.shells:
            made = [bm.verts.new(v - self.pivot) for v in verts]
            created = []
            for corners, color, uvs in faces:
                face = bm.faces.new([made[i] for i in corners])
                key = "PlayerColor" if color.startswith("player") else "Palette"
                if key not in used:
                    used.append(key)
                face.material_index = used.index(key)
                for i, loop in enumerate(face.loops):
                    loop[layer].uv = uvs[i] if uvs else self.atlas.cells[color]
                created.append(face)
            bmesh.ops.recalc_face_normals(bm, faces=created)
            middle = sum((v.co for v in made), Vector()) / len(made)
            volume = sum((f.calc_center_median() - middle).dot(f.normal) * f.calc_area() for f in created)
            if volume < 0:
                bmesh.ops.reverse_faces(bm, faces=created)
        bmesh.ops.triangulate(bm, faces=bm.faces[:], quad_method="SHORT_EDGE", ngon_method="BEAUTY")
        bmesh.ops.dissolve_degenerate(bm, dist=1e-5, edges=bm.edges[:])
        bm.to_mesh(mesh)
        bm.free()
        for key in used:
            mesh.materials.append(materials[key])
        obj = bpy.data.objects.new(self.name, mesh)
        obj.location = self.pivot
        collection.objects.link(obj)
        return obj


# Cette méthode permet de créer un matériau mat lorsqu'une pièce est d'une couleur unie, lit la texture (`image` seule), ou
# montre la couleur du joueur sous la texture (`rgb` et `image` : l'opacité de la texture pose les ombres et les clairs).
def flat_material(name, rgb=None, image=None):
    material = bpy.data.materials.new(name)
    material.use_nodes = True
    nodes, links = material.node_tree.nodes, material.node_tree.links
    shader = next(n for n in nodes if n.type == "BSDF_PRINCIPLED")
    shader.inputs["Roughness"].default_value = 1
    shader.inputs["Specular IOR Level"].default_value = 0
    if image:
        texture = nodes.new("ShaderNodeTexImage")
        texture.image = image
        source = texture.outputs["Color"]
        if rgb:
            mix = nodes.new("ShaderNodeMix")
            mix.data_type = "RGBA"
            mix.label = "Joueur"
            colors = [i for i in mix.inputs if i.type == "RGBA"]
            links.new(texture.outputs["Alpha"], mix.inputs[0])
            links.new(source, colors[1])
            source = next(o for o in mix.outputs if o.type == "RGBA")
        links.new(source, shader.inputs["Base Color"])
    if rgb:
        set_color(material, rgb)
    return material


# Cette méthode permet de changer la couleur d'un matériau lorsque le joueur change (RVB 0 à 255, sRGB).
def set_color(material, rgb):
    linear = [c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in (v / 255 for v in rgb)]
    nodes = material.node_tree.nodes
    next(n for n in nodes if n.type == "BSDF_PRINCIPLED").inputs["Base Color"].default_value = (*linear, 1)
    for mix in (n for n in nodes if n.type == "MIX"):
        next(i for i in mix.inputs if i.type == "RGBA").default_value = (*linear, 1)
    material.diffuse_color = (*linear, 1)
