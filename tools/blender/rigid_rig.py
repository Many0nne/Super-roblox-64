# Squelette rigide et résolution des poses : une table plate de nombres -> la rotation de chaque articulation.
#
# Toutes les orientations du corps sont données dans le repère du personnage (pas celui de la pièce parente) : on place
# le bras où on le veut à l'image, quelle que soit la torsion du buste. Angles en degrés, longueurs en studs.
#   bassin   px, pf, pz (latéral, avance, hauteur des hanches), plean, pyaw, proll
#   buste    clean (penché vers l'avant), cyaw (positif : tourne vers sa gauche, l'épaule droite avance), croll
#   tête     hnod (menton vers le bas), hyaw, hroll
#   bras     ra_sw (levé vers l'avant), ra_sp (écarté), ra_tw (vrille vers l'intérieur), ra_el (coude), ra_wr (poignet),
#            ra_st (étirement), idem la_* ; follow : part de la torsion du buste que suivent les bras
#   jambes   rf_f, rf_x (point posé à plat, à l'aplomb de la cheville), rf_h (hauteur du point le plus bas), rf_p (pointe
#            vers le haut positive), rf_yaw, rk (genou ouvert), idem lf_*, lk ; le pied déroule sur sa semelle sans glisser ;
#            upside_down : jambes au-dessus du bassin (plongeon)
import math

import bpy
from mathutils import Matrix, Quaternion, Vector

FORWARD = Vector((0, 1, 0))
# Pièces dont l'articulation se déplace aussi (bassin, accessoires, bras étiré à l'impact)
SLIDING = ("LowerTorso", "Cap", "Bag", "RightLowerArm", "RightHand", "LeftLowerArm", "LeftHand")


# Cette méthode permet d'obtenir une rotation autour d'un axe lorsqu'on compose une orientation (degrés).
def rot(axis, degrees):
    return Matrix.Rotation(math.radians(degrees), 3, axis)


class Rig:
    """Mesures d'un personnage et résolution de ses poses (cinématique directe du corps, inverse des jambes)."""

    sliding = SLIDING

    # Cette méthode permet de préparer les longueurs lorsque les pivots et la semelle du personnage sont connus.
    def __init__(self, joints, sole, root_z):
        self.joints, self.root_z = joints, root_z
        self.pivot = {part: Vector(data[2]) for part, data in joints.items()}
        self.pivot["HumanoidRootPart"] = Vector((0, 0, root_z))
        self.thigh = (self.pivot["RightUpperLeg"] - self.pivot["RightLowerLeg"]).length
        self.shin = (self.pivot["RightLowerLeg"] - self.pivot["RightFoot"]).length
        self.ankle = self.pivot["RightFoot"].z
        self.sole = [Vector((y, z - self.ankle)) for y, z in sole]
        self.reach = 0.0

    # Cette méthode permet de placer la cheville lorsque le pied, posé à plat au point 0, bascule de `pitch` degrés : la
    # semelle roule d'arête en arête (talon ou plante, puis pointe) sans glisser. Rend (avance, hauteur).
    def roll(self, pitch):
        flat = [i for i, p in enumerate(self.sole) if abs(p.y + self.ankle) < 1e-6]
        step = -1 if pitch > 0 else 1
        index = flat[0] if pitch > 0 else flat[-1]
        ankle, turned, target = Vector((0, self.ankle)), 0.0, math.radians(abs(pitch))
        spin = 1 if pitch > 0 else -1
        while True:
            pivot = self.sole[index]
            following = index + step
            limit = target
            if 0 <= following < len(self.sole):
                edge = self.sole[following] - pivot
                limit = min(target, math.atan2(edge.y, abs(edge.x)))
            angle = (limit - turned) * spin
            c, s = math.cos(turned * spin), math.sin(turned * spin)
            world = ankle + Vector((pivot.x * c - pivot.y * s, pivot.x * s + pivot.y * c))
            c, s = math.cos(angle), math.sin(angle)
            arm = ankle - world
            ankle = world + Vector((arm.x * c - arm.y * s, arm.x * s + arm.y * c))
            turned = limit
            if turned >= target - 1e-9:
                return ankle.x, ankle.y
            index = following

    # Cette méthode permet d'obtenir la matrice de chaque pièce (repère du personnage) lorsqu'une pose est donnée.
    def solve(self, pose):
        # Cette méthode permet de lire un canal de la pose, 0 lorsqu'il manque.
        def g(key, default=0.0):
            return pose.get(key, default)

        world = {}

        # Place une pièce : son pivot est entraîné par la pièce parente, son orientation est libre
        def attach(part, rotation, shift=None):
            parent = self.joints[part][1]
            base = world[parent]
            offset = self.pivot[part] - self.pivot[parent]
            if shift is not None:
                offset = offset + shift
            position = base @ offset
            world[part] = Matrix.Translation(position) @ rotation.to_4x4()

        world["HumanoidRootPart"] = Matrix.Translation(self.pivot["HumanoidRootPart"])
        pelvis = rot("X", -g("plean")) @ rot("Y", g("proll")) @ rot("Z", g("pyaw"))
        hip = self.pivot["LowerTorso"]
        world["LowerTorso"] = Matrix.Translation(Vector((g("px"), g("pf"), g("pz", hip.z)))) @ pelvis.to_4x4()
        chest = rot("X", -g("clean")) @ rot("Y", g("croll")) @ rot("Z", g("cyaw"))
        attach("UpperTorso", chest)
        attach("Head", rot("Z", g("hyaw")) @ rot("X", -g("hnod")) @ rot("Y", g("hroll")))
        for side, sign, tag in (("Right", 1, "ra"), ("Left", -1, "la")):
            upper = rot("Z", g("cyaw") * g("follow")) @ rot("X", g(tag + "_sw")) @ rot("Y", -sign * g(tag + "_sp")) @ rot("Z", sign * g(tag + "_tw"))
            lower = upper @ rot("X", g(tag + "_el"))
            attach(side + "UpperArm", upper)
            # Étirement (ra_st, studs) : avant-bras et main glissent le long du bras. Le coude en prend 58 %,
            # le poignet 42 % : rester sous 0,18 et 0,13 stud, sinon les pièces du Livreur ne se chevauchent plus assez
            slide = Vector((0, 0, -g(tag + "_st")))
            attach(side + "LowerArm", lower, slide * 0.58)
            attach(side + "Hand", lower @ rot("X", g(tag + "_wr")) @ rot("Z", sign * g(tag + "_ht")), slide * 0.42)
        for side, sign, tag, knee_tag in (("Right", 1, "rf", "rk"), ("Left", -1, "lf", "lk")):
            foot_yaw = g(tag + "_yaw")
            pitch = g(tag + "_p")
            if tag + "_y" in pose:
                ankle = Vector((g(tag + "_x"), pose[tag + "_y"], pose[tag + "_z"]))
            else:
                ahead, height = self.roll(pitch)
                ankle = Vector((g(tag + "_x"), g(tag + "_f"), 0)) + rot("Z", foot_yaw) @ Vector((0, ahead, 0))
                ankle.z = height + g(tag + "_h")
            hip_at = world["LowerTorso"] @ (self.pivot[side + "UpperLeg"] - hip)
            line = ankle - hip_at
            length = line.length
            longest = self.thigh + self.shin
            self.reach = max(self.reach, length / longest)
            if length > longest * 0.999:
                line *= longest * 0.999 / length
                length = longest * 0.999
                ankle = hip_at + line
            pole = rot("Z", (foot_yaw + g("pyaw")) / 2 - sign * g(knee_tag)) @ FORWARD
            # Corps la tête en bas : le genou plie de l'autre côté, sinon la jambe se retourne
            if pose.get("upside_down"):
                pole = -pole
            down = line / length
            ahead_axis = (pole - down * pole.dot(down)).normalized()
            cosine = (self.thigh**2 + length**2 - self.shin**2) / (2 * self.thigh * length)
            along = self.thigh * cosine
            out = math.sqrt(max(self.thigh**2 - along**2, 0))
            knee = hip_at + down * along + ahead_axis * out
            hinge = ahead_axis.cross(-down).normalized()

            # Pièce de jambe : z le long de l'os vers le haut, x sur la charnière du genou
            def limb(top, bottom):
                z = (top - bottom).normalized()
                y = z.cross(hinge)
                return Matrix((hinge, y, z)).transposed()

            attach(side + "UpperLeg", limb(hip_at, knee))
            attach(side + "LowerLeg", limb(knee, ankle))
            attach(side + "Foot", rot("Z", foot_yaw) @ rot("X", pitch))
        self.accessories(world, attach, g)
        return world

    # Cette méthode permet de placer les accessoires (ici casquette et sac) lorsque le corps est posé ; un personnage qui
    # en a d'autres la redéfinit. `attach(pièce, orientation, décalage)` et `g(canal)` viennent de `solve`.
    def accessories(self, world, attach, g):
        head, chest = world["Head"].to_3x3(), world["UpperTorso"].to_3x3()
        attach("Cap", head @ rot("X", g("cap_x")) @ rot("Y", g("cap_y")) @ rot("Z", g("cap_z")), Vector((0, 0, g("cap_up"))))
        attach("Bag", chest @ rot("X", g("bag_x")) @ rot("Y", g("bag_y")) @ rot("Z", g("bag_z")), Vector((0, 0, g("bag_up"))))

    # Cette méthode permet de passer des matrices aux valeurs animées de chaque os (décalage, quaternion) lorsqu'une pose
    # part vers Blender, un export ou le jeu : rotation relative à la pièce parente.
    def locals(self, world):
        result = {}
        for part, (_, parent, _) in self.joints.items():
            relative = world[parent].inverted() @ world[part]
            offset = relative.to_translation() - (self.pivot[part] - self.pivot[parent])
            result[part] = (offset, relative.to_quaternion())
        return result

    # Cette méthode permet de créer l'armature lorsque les pièces sont modelées : os alignés sur les axes, une pièce
    # entière par os (poids 1), aucune déformation.
    def armature(self, collection, objects, name):
        data = bpy.data.armatures.new(name)
        rig = bpy.data.objects.new(name, data)
        collection.objects.link(rig)
        bpy.context.view_layer.objects.active = rig
        bpy.ops.object.mode_set(mode="EDIT")
        bones = {}
        for part in ["HumanoidRootPart", *self.joints]:
            bone = data.edit_bones.new(part)
            bone.head = self.pivot[part]
            bone.tail = self.pivot[part] + Vector((0, 0.3, 0))
            bone.roll = 0
            bones[part] = bone
            if part in self.joints:
                bone.parent = bones[self.joints[part][1]]
        bpy.ops.object.mode_set(mode="OBJECT")
        for part, obj in objects.items():
            obj.parent = rig
            group = obj.vertex_groups.new(name=part)
            group.add(range(len(obj.data.vertices)), 1.0, "REPLACE")
            modifier = obj.modifiers.new("Armature", "ARMATURE")
            modifier.object = rig
        for bone in rig.pose.bones:
            bone.rotation_mode = "QUATERNION"
        return rig

    # Cette méthode permet de poser l'armature lorsqu'on rend une image ou qu'on enregistre une image clé.
    def apply(self, rig, pose, frame=None):
        for part, (offset, quaternion) in self.locals(self.solve(pose)).items():
            bone = rig.pose.bones[part]
            # Même hémisphère que l'image précédente : pas de tour complet entre deux images clés
            if frame is not None and bone.rotation_quaternion.dot(quaternion) < 0:
                quaternion = -quaternion
            bone.location, bone.rotation_quaternion = offset, quaternion
            if frame is not None:
                bone.keyframe_insert("rotation_quaternion", frame=frame)
                if part in self.sliding:
                    bone.keyframe_insert("location", frame=frame)


# Cette méthode permet d'interpoler une suite (instant, valeur) lorsqu'une courbe doit passer par ses clés sans les
# dépasser (cubique monotone) : les dépassements voulus sont des clés. `ends` : pentes imposées aux deux bouts.
def curve(keys, t, ends=(0.0, 0.0)):
    if t <= keys[0][0]:
        return keys[0][1]
    if t >= keys[-1][0]:
        return keys[-1][1]
    steps = [b[0] - a[0] for a, b in zip(keys, keys[1:])]
    rates = [(b[1] - a[1]) / h for a, b, h in zip(keys, keys[1:], steps)]
    slopes = [ends[0]]
    for (h0, d0), (h1, d1) in zip(zip(steps, rates), zip(steps[1:], rates[1:])):
        if d0 * d1 <= 0:
            slopes.append(0.0)
        else:
            w0, w1 = 2 * h1 + h0, h1 + 2 * h0
            slopes.append((w0 + w1) / (w0 / d0 + w1 / d1))
    slopes.append(ends[1])
    for i, h in enumerate(steps):
        if t <= keys[i + 1][0]:
            a = (t - keys[i][0]) / h
            v0, v1 = keys[i][1], keys[i + 1][1]
            return (
                v0 * (2 * a**3 - 3 * a**2 + 1) + slopes[i] * h * (a**3 - 2 * a**2 + a) + v1 * (3 * a**2 - 2 * a**3) + slopes[i + 1] * h * (a**3 - a**2)
            )


# Cette méthode permet de lire une piste à clés éparses lorsqu'une clé ne précise que les canaux qui changent : chaque
# canal a ses propres instants, ce qui décale bras, buste et tête (chevauchement).
def track(keys, t):
    channels = {}
    for time, values in keys:
        for name, value in values.items():
            channels.setdefault(name, []).append((time, value))
    return {name: curve(points, t) for name, points in channels.items()}


# Cette méthode permet de borner une réaction en douceur lorsque le sac ou la casquette approche de sa butée.
def soft(value, low, high):
    limit = high if value > 0 else -low
    return limit * math.tanh(value / limit) if limit > 0 else 0.0


# Cette méthode permet de calculer le retard du sac et de la casquette lorsqu'une piste est définie : ressorts amortis
# excités par l'accélération de la pièce qui les porte. `at(t)` rend la pose à l'instant t (en images) ; une boucle est
# simulée plusieurs fois pour finir sur son régime établi. Rend la liste des poses complètes, une par image.
def simulate(rig, at, frames, loop, settings, warm=0):
    sub = 4
    dt = 1 / sub
    period = frames if loop else None
    start = -frames * 6 if loop else -warm
    states = {name: {"r": Vector(), "w": Vector(), "u": 0.0, "v": 0.0} for name in settings}

    # Cette méthode permet de lire la piste hors de ses bornes lorsque la simulation prend de l'avance.
    def pose_at(t):
        return at(t % period) if period else at(max(t, -warm))

    carriers = {name: rig.joints[name][1] for name in settings}
    history = {}

    # Cette méthode permet d'obtenir (et de garder) la place des pièces porteuses lorsqu'un pas est calculé.
    def carrier(step):
        if step not in history:
            world = rig.solve(pose_at(step * dt))
            history[step] = {name: world[parent] @ Matrix.Translation(rig.pivot[name] - rig.pivot[parent]) for name, parent in carriers.items()}
        return history[step]

    result = []
    for step in range(start * sub, frames * sub + 1):
        before, now, after = carrier(step - 1), carrier(step), carrier(step + 1)
        history.pop(step - 2, None)
        if step >= 0 and step % sub == 0 and len(result) < frames + (0 if loop else 1):
            pose = dict(pose_at(step * dt))
            for name, s in settings.items():
                state, tag = states[name], s["tag"]
                for axis, value, (low, high) in zip("xyz", state["r"], s["limits"]):
                    pose[f"{tag}_{axis}"] = soft(math.degrees(value), low, high)
                pose[f"{tag}_up"] = soft(state["u"], *s["lift"])
            result.append(pose)
        for name, s in settings.items():
            state = states[name]
            m0, m1, m2 = before[name], now[name], after[name]
            inverse = m1.to_3x3().transposed()
            push = inverse @ (m0.translation - 2 * m1.translation + m2.translation) / dt**2
            spin0 = (inverse @ (m1.to_3x3() - m0.to_3x3())) * (1 / dt)
            spin1 = (inverse @ (m2.to_3x3() - m1.to_3x3())) * (1 / dt)
            turn = Vector(((spin1 - spin0)[2][1], (spin1 - spin0)[0][2], (spin1 - spin0)[1][0])) / dt
            stiffness, damping = (2 * math.pi / s["period"]) ** 2, 2 * s["damping"] * 2 * math.pi / s["period"]
            force = Vector(s["arm"]).cross(-push) * s["swing"] - turn * s["inertia"]
            state["w"] += (force - state["r"] * stiffness - state["w"] * damping) * dt
            state["r"] += state["w"] * dt
            state["v"] += (-push.z * s["bounce"] - state["u"] * stiffness - state["v"] * damping) * dt
            state["u"] += state["v"] * dt
    return result
