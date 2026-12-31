-- Pose d'un personnage dans les menus, en fonctions pures (issue #161) : une vraie pose de ses gestes, choisie par ses données
-- (Characters.Types.ShowcasePose), sinon debout ou au repos. Dessin : Client.Menus.Figures.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BodyPose = require(ReplicatedStorage.Shared.Combat.BodyPose)
local CharacterTypes = require(ReplicatedStorage.Shared.Characters.Types)
local DrawingTypes = require(ReplicatedStorage.Shared.Drawings.Types)
local FigureConfig = require(ReplicatedStorage.Shared.Menus.FigureConfig)

local Showcase = {}

-- Personnage sans pose choisie : de trois quarts
local DEFAULT_YAW = 12
local IDLE_TRACK = "Idle"

-- Cette méthode permet de compter ce qu'il faut pour dessiner un corps lorsqu'on l'envoie aux clients, ou qu'on attend qu'il soit arrivé.
function Showcase.pieceCount(model: Instance): number
	local count = 0
	for _, descendant in model:GetDescendants() do
		for _, class in FigureConfig.COUNTED do
			if descendant:IsA(class) then
				count += 1
				break
			end
		end
	end
	return count
end

-- Cette méthode permet de donner la pose choisie d'un personnage lorsqu'un écran (`menu`, sinon la sélection) le montre ; nil sans choix.
function Showcase.choice(character: CharacterTypes.Character, menu: boolean): CharacterTypes.ShowcasePose?
	local showcase = character.showcase
	if not showcase then
		return nil
	end
	return if menu then showcase.menu else showcase.selection
end

-- Cette méthode permet de donner les articulations d'un corps en blocs lorsqu'on le montre : la pose clé la plus proche du tick choisi, ou
-- debout.
function Showcase.joints(
	character: CharacterTypes.Character,
	choice: CharacterTypes.ShowcasePose?
): { [string]: CFrame }
	local move = if choice then character.moves[choice.track] else nil
	local animation = if move then move.animation else nil
	if not choice or not animation then
		return BodyPose.solve({}, BodyPose.Legs.Ground)
	end
	local nearest = animation.keys[1]
	for _, key in animation.keys do
		if math.abs(key.at - choice.at) < math.abs(nearest.at - choice.at) then
			nearest = key
		end
	end
	return BodyPose.solve(nearest.pose, animation.legs)
end

-- Cette méthode permet de donner l'angle (degrés) dont un corps en blocs est tourné lorsqu'on le montre.
function Showcase.yaw(choice: CharacterTypes.ShowcasePose?): number
	return choice and choice.yaw or DEFAULT_YAW
end

-- Cette méthode permet de donner le dessin d'un personnage dessiné lorsqu'on le montre : l'image choisie de sa piste, ou son repos.
function Showcase.drawing(set: DrawingTypes.Set, choice: CharacterTypes.ShowcasePose?): DrawingTypes.Pose
	local track = if choice then set.tracks[choice.track] else nil
	local frames = if track then track.frames else set.tracks[IDLE_TRACK].frames
	local frame = if track and choice then math.clamp(choice.at, 1, #frames) else 1
	return set.poses[frames[frame]]
end

return Showcase
