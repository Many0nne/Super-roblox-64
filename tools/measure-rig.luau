-- Mesure ce que donnent les pistes et les poses du Novice sur le squelette d'un personnage en modèle 3D : hauteur du
-- point le plus bas des pieds par rapport au sol (négatif : enfoncé), comparée à celle du Novice.
--   lune run tools/measure-rig.luau [personnage]        (PizzaCourier par défaut)
-- Troisième colonne : ce qui reste en jeu une fois le corps relevé (Shared.FootPlant).
-- Les poses sont mesurées comme en jeu, à plein poids par-dessus la garde du Novice. Voir docs/characters.md.
local process = require("@lune/process")
local roblox = require("@lune/roblox")

local Builder = require("./animations/Builder")
local Loader = require("../tests/lib/Loader")
local NoviceClips = require("./animations/Novice")
local Rig = require("./animations/Rig")

local CFrame = roblox.CFrame

local id = process.args[1] or "PizzaCourier"
local loader = Loader.new()
local Characters = loader:require("src/shared/Characters")
local FootPlant = loader:require("src/shared/FootPlant")
if not Characters[id] or not Characters[id].model then
	print("Personnage inconnu ou sans modèle 3D : " .. id)
	process.exit(1)
end

-- Cette méthode permet de décrire les jambes du R15 en blocs au format d'un modèle 3D lorsqu'on compare : seules elles
-- touchent le sol.
local function noviceRig(): any
	local parts = { { name = "LowerTorso", joint = "Root", parent = "HumanoidRootPart", offset = { 0, Rig.HIP_Y, 0 } } }
	for side, sign in { Left = -1, Right = 1 } do
		for _, link in
			{
				{ "Hip", { sign * Rig.HIP_X, 0, 0 } },
				{ "Knee", { 0, -Rig.THIGH, 0 } },
				{ "Ankle", { 0, -Rig.SHIN, 0 } },
			}
		do
			local joint = side .. link[1]
			table.insert(
				parts,
				{ name = Rig.JOINTS[joint].part, joint = joint, parent = Rig.JOINTS[joint].parent, offset = link[2] }
			)
		end
	end
	local sole = { { -Rig.FOOT_HALF_LENGTH, -Rig.ANKLE_TO_SOLE }, { Rig.FOOT_HALF_LENGTH, -Rig.ANKLE_TO_SOLE } }
	return { rootHeight = -Rig.GROUND_Y, parts = parts, sole = sole }
end

-- Cette méthode permet de donner la hauteur du pied le plus bas, puis ce qu'il en reste une fois le corps relevé, lorsque
-- les articulations sont dans une pose donnée.
local function lowestFoot(rig: any, transforms: { [string]: any }): (number, number)
	-- Cette méthode permet de donner la transformation d'une articulation lorsque le calcul la demande.
	local function transformOf(joint: string): any
		return transforms[joint]
	end
	local low = FootPlant.lowest(rig, transformOf)
	return low, low + FootPlant.lift(rig, transformOf)
end

-- Cette méthode permet de poser les articulations d'une pose provisoire par-dessus une base lorsqu'on la mesure.
local function withPose(base: { [string]: any }, pose: { [string]: { number } }): { [string]: any }
	local result = table.clone(base)
	for joint, v in pose do
		result[joint] = CFrame.new(v[4] or 0, v[5] or 0, v[6] or 0)
			* CFrame.Angles(math.rad(v[1]), math.rad(v[2]), math.rad(v[3]))
	end
	return result
end

local courier, novice = Characters[id].model.rig, noviceRig()
local guard
print(string.format("%-34s %8s %8s %8s", "pied le plus bas (studs)", "modèle", "Novice", "en jeu"))
for _, clip in NoviceClips.clips do
	local low, reference, shown = math.huge, math.huge, math.huge
	for index = 0, 24 do
		local transforms = Builder.solve(clip.at(clip.length * index / 24), clip.legs)
		if clip.name == "Idle" and index == 0 then
			guard = transforms
		end
		local raw, left = lowestFoot(courier, transforms)
		low, shown = math.min(low, raw), math.min(shown, left)
		reference = math.min(reference, (lowestFoot(novice, transforms)))
	end
	print(string.format("piste %-28s %8.2f %8.2f %8.2f", clip.name, low, reference, shown))
end

local rows = {}
local character = Characters[id]
for slot, move in character.moves do
	if not move.air then
		rows["coup " .. slot] = move.pose
		rows["coup " .. slot .. " (charge)"] = move.chargePose
	end
end
for state, pose in character.poses do
	rows["état " .. state] = pose
end
local names = {}
for name in rows do
	table.insert(names, name)
end
table.sort(names)
for _, name in names do
	local transforms = withPose(guard, rows[name])
	local raw, left = lowestFoot(courier, transforms)
	print(string.format("%-34s %8.2f %8.2f %8.2f", name, raw, (lowestFoot(novice, transforms)), left))
end
