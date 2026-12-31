-- Zones de frappe posées sur un membre ou un accessoire (issue #164), en fonctions pures : leur place à chaque tick, tirée une fois du geste ou
-- du dessin du coup quand on écrit un personnage. Une zone ne dit que son membre (`limb`), l'endroit du membre (`at`) et sa taille ; le client, le
-- serveur, les bots et l'affichage lisent ensuite la même place (Hitboxes.center). Voir docs/combat.md, « Zones posées sur les membres ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BodyBoxes = require(ReplicatedStorage.Shared.Combat.BodyBoxes)
local CharacterTypes = require(ReplicatedStorage.Shared.Characters.Types)
local Hurtbox = require(ReplicatedStorage.Shared.Combat.Hurtbox)
local Moves = require(ReplicatedStorage.Shared.Combat.Moves)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

type Point = BodyBoxes.Point
type Points = { [string]: { Point } }

local LimbZones = {}

-- Membres qu'on ne nomme pas : « Arm », « Leg » : le plus tendu des deux à ce tick
local PAIRS = { Arm = { "RightArm", "LeftArm" }, Leg = { "RightLeg", "LeftLeg" } }

-- Cette méthode permet de donner les points d'un membre lorsqu'une zone s'y pose ; nil si ce corps ne le montre pas.
local function chainOf(points: Points, limb: string): { Point }?
	local pair = PAIRS[limb]
	if not pair then
		return points[limb]
	end
	local best, longest = nil :: { Point }?, -1
	for _, name in pair do
		local chain = points[name]
		if chain then
			local root, tip = chain[1], chain[#chain]
			local length = math.sqrt((tip[1] - root[1]) ^ 2 + (tip[2] - root[2]) ^ 2)
			-- À égalité, le premier : le choix ne tremble pas d'un tick à l'autre
			if length > longest + 1e-6 then
				best, longest = chain, length
			end
		end
	end
	return best
end

-- Cette méthode permet de donner un point d'un membre d'après sa place : 0 l'épaule ou la hanche, 1 le coude ou le genou, 2 la main ou le pied ;
-- pour un accessoire, 0 la prise, 1 son bout. La tête et le tronc n'ont que leur milieu.
function LimbZones.along(chain: { Point }, at: number): Point
	if #chain == 1 then
		return chain[1]
	end
	local index = math.clamp(math.floor(at), 0, #chain - 2)
	local from, to = chain[index + 1], chain[index + 2]
	local share = math.min(at, #chain - 1) - index
	return { from[1] + (to[1] - from[1]) * share, from[2] + (to[2] - from[2]) * share }
end

-- Cette méthode permet de placer une zone tick par tick lorsque le geste de son coup est connu, corps tourné vers +X. Un membre absent d'un dessin
-- laisse la zone sur le tronc.
local function follow(character: CharacterTypes.Character, move: Types.Move, hitbox: Types.Hitbox): { Point }
	local path = {}
	local from, to = Moves.window(move, hitbox)
	for tick = from, to do
		local body = Hurtbox.bodyAt(character, {
			move = move,
			tick = tick,
			charge = 0,
			charging = false,
			riposting = false,
			flags = { air = move.air },
		})
		local points = (body or character.stances.Standing.body).points
		local chain = chainOf(points, hitbox.limb :: string) or points.Trunk
		table.insert(path, LimbZones.along(chain, hitbox.at or 2))
	end
	return path
end

-- Cette méthode permet de poser les zones d'un kit sur les membres lorsqu'on écrit un personnage : chaque zone qui nomme un membre reçoit sa
-- place à chaque tick de sa fenêtre. Rend le même personnage.
function LimbZones.settle(character: CharacterTypes.Character): CharacterTypes.Character
	for _, move in character.moves do
		for _, hitbox in move.hitboxes do
			if hitbox.limb then
				local from, to = Moves.window(move, hitbox)
				hitbox.from, hitbox.to = from, to
				hitbox.path = follow(character, move, hitbox)
				hitbox.x, hitbox.y = hitbox.path[1][1], hitbox.path[1][2]
			end
		end
	end
	return character
end

return LimbZones
