-- Fabrique les pistes d'un personnage en modèle 3D à partir des transformations d'articulations qu'écrit son script
-- Blender (assets/characters/<id>/clips.json : une image par tick, décalage et quaternion de chaque pièce par rapport à
-- sa pièce parente, repère de Roblox). Décalages compris : accessoires, bassin, bras étiré.
local fs = require("@lune/fs")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")

local Builder = require("./Builder")

local Baked = {}

export type Joint = { part: string, parent: string }

-- Cette méthode permet de donner les articulations d'un personnage dans l'ordre parent avant enfant lorsqu'on construit
-- l'arborescence des poses.
local function ordered(joints: { [string]: Joint }): { Joint }
	local result, known = {}, { HumanoidRootPart = true }
	local names = {}
	for name in joints do
		table.insert(names, name)
	end
	table.sort(names)
	while #names > 0 do
		local before = #names
		for index = #names, 1, -1 do
			local joint = joints[names[index]]
			if known[joint.parent] then
				known[joint.part] = true
				table.insert(result, joint)
				table.remove(names, index)
			end
		end
		assert(#names < before, "articulation sans parent connu : " .. table.concat(names, ", "))
	end
	return result
end

-- Cette méthode permet de fabriquer toutes les pistes d'un personnage lorsque son script Blender a tourné ; rend une liste
-- de KeyframeSequence, une image clé linéaire par tick.
function Baked.sequences(id: string): { any }
	local folder = "assets/characters/" .. id
	assert(fs.isFile(folder .. "/clips.json"), "clips.json absent : lancer d'abord le script Blender du personnage")
	local data = serde.decode("json", fs.readFile(folder .. "/clips.json"))
	local joints = ordered(serde.decode("json", fs.readFile(folder .. "/rig.json")).joints)
	local result = {}
	for name, clip in data.clips do
		local sequence = roblox.Instance.new("KeyframeSequence")
		sequence.Name = name
		sequence.Loop = clip.loop
		sequence.Priority = roblox.Enum.AnimationPriority.Movement
		local frames = clip.frames
		-- Une piste non bouclée finit sur une pose tenue, comme celles de Builder
		local count = if clip.loop then #frames else #frames + 1
		for index = 1, count do
			local frame = frames[math.min(index, #frames)]
			local time = (math.min(index, #frames) - 1) / data.fps + (if index > #frames then Builder.HOLD_TAIL else 0)
			local transforms = {}
			for part, v in frame do
				transforms[part] = roblox.CFrame.new(v[1], v[2], v[3], v[4], v[5], v[6], v[7])
			end
			Builder.keyframe(time, joints, transforms).Parent = sequence
		end
		table.insert(result, sequence)
	end
	return result
end

return Baked
