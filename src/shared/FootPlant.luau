-- Pieds d'un modèle 3D au-dessus du sol, en fonctions pures : une piste ou une pose réglée sur un autre squelette (celles
-- du Novice, jambes plus longues) enfonce ses pieds ; le bassin est relevé d'autant. Voir docs/characters.md.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AnimationConfig = require(ReplicatedStorage.Shared.AnimationConfig)
local CharacterTypes = require(ReplicatedStorage.Shared.Characters.Types)

local FootPlant = {}

type Link = { joint: string, offset: CFrame }

local FEET = { "LeftFoot", "RightFoot" }

-- Articulations de la racine à chaque pied, par squelette
local chains: { [CharacterTypes.ModelRig]: { { Link } } } = setmetatable({}, { __mode = "k" }) :: any

-- Cette méthode permet de donner les articulations qui mènent à chaque pied lorsqu'un squelette est vu la première fois.
local function chainsOf(rig: CharacterTypes.ModelRig): { { Link } }
	local cached = chains[rig]
	if cached then
		return cached
	end
	local byName = {}
	for _, piece in rig.parts do
		byName[piece.name] = piece
	end
	local result = {}
	for _, foot in FEET do
		local chain: { Link } = {}
		local piece = byName[foot]
		while piece do
			local offset = CFrame.new(piece.offset[1], piece.offset[2], piece.offset[3])
			table.insert(chain, 1, { joint = piece.joint, offset = offset })
			piece = byName[piece.parent]
		end
		table.insert(result, chain)
	end
	chains[rig] = result
	return result
end

-- Cette méthode permet de donner la hauteur du pied le plus bas au-dessus du sol (négative : enfoncé) lorsque la
-- transformation de chaque articulation est connue ; `transformOf` rend celle d'une articulation, nil au repos.
function FootPlant.lowest(rig: CharacterTypes.ModelRig, transformOf: (string) -> CFrame?): number
	local lowest = math.huge
	for _, chain in chainsOf(rig) do
		local ankle = CFrame.new()
		for _, link in chain do
			ankle = ankle * link.offset * (transformOf(link.joint) or CFrame.new())
		end
		for _, point in rig.sole do
			lowest = math.min(lowest, (ankle * Vector3.new(0, point[2], -point[1])).Y)
		end
	end
	return lowest + rig.rootHeight
end

-- Cette méthode permet de donner de combien relever le corps lorsqu'un pied passe sous le sol : 0 en deçà de la
-- tolérance.
function FootPlant.lift(rig: CharacterTypes.ModelRig, transformOf: (string) -> CFrame?): number
	return math.max(-FootPlant.lowest(rig, transformOf) - AnimationConfig.FOOT_TOLERANCE, 0)
end

return FootPlant
