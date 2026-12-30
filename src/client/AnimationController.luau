-- Animations du personnage du joueur local : lit l'état du contrôleur de déplacement (attribut MoveState) et la
-- vitesse au sol, et fait jouer la piste voulue à l'Animator du personnage (Shared.TrackPlayer). Les
-- autres joueurs voient ces animations par la réplication de l'Animator. Voir docs/animations.md.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AnimationPlayback = require(Shared.AnimationPlayback)
local Animations = require(Shared.Animations)
local CharacterRegistry = require(Shared.CharacterRegistry)
local GameConfig = require(Shared.GameConfig)
local MovementConfig = require(Shared.MovementConfig)
local TrackPlayer = require(Shared.TrackPlayer)

local MovementController = require(script.Parent.MovementController)

local AnimationController = {}

local RENDER_STEP_NAME = "FighterAnimation"

-- Sens du déplacement en cours (Movement.State), lu à son premier tick simulé : vrai s'il a commencé dos au regard. Lu au
-- tick et non à l'image, il ne dépend pas de la cadence d'affichage ; un coup qui recouvre le déplacement ne le change pas
local movementBackward = false
-- Vrai si le déplacement en cours vient d'un départ relâché tôt (petit pas), lu au même tick
local movementBrief = false

-- Cette méthode permet de connaître l'âge (secondes) du déplacement affiché lorsqu'on entre dans un état : plus que zéro
-- quand un coup l'a recouvert et qu'on y revient. Zéro si l'état affiché n'est pas celui du déplacement.
local function movementAge(stateName: string): number
	local fighter = MovementController.getState()
	if not fighter or fighter.body.name ~= stateName then
		return 0
	end
	return fighter.body.ticksInState * MovementConfig.TICK_DURATION
end

-- Cette méthode permet d'animer le personnage du joueur lorsque le client démarre : à chaque image, juste après le
-- contrôleur de déplacement, elle joue la piste de l'état en cours.
function AnimationController.start()
	local player = Players.LocalPlayer
	local session: TrackPlayer.Session? = nil

	MovementController.onTick(function(previous, current)
		if current.name ~= previous.name or current.ticksInState == 0 then
			movementBackward = AnimationPlayback.isBackward(current.vx, current.facing)
			-- Le tick d'arrêt efface le freinage retenu : celui d'avant le dit encore
			movementBrief = previous.releaseBraking > 0 or current.releaseBraking > 0
		end
	end)

	RunService:BindToRenderStep(RENDER_STEP_NAME, Enum.RenderPriority.Input.Value + 2, function()
		-- Seul le personnage en jeu (tag Fighter) est animé ; sorti des limites, il garde sa dernière piste
		local model = player.Character
		if not model or not CollectionService:HasTag(model, GameConfig.FIGHTER_TAG) then
			session = nil
			return
		end
		local active = session
		if not active or active.model ~= model then
			active = TrackPlayer.begin(model, Animations[CharacterRegistry.of(model).animationSet])
			session = active
			if not active then
				return
			end
		end
		local stateName = model:GetAttribute(MovementConfig.STATE_ATTRIBUTE)
		if typeof(stateName) == "string" then
			local movement = { backward = movementBackward, brief = movementBrief, age = movementAge(stateName) }
			TrackPlayer.update(active, stateName, movement)
		end
	end)
end

return AnimationController
