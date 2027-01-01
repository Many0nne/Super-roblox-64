-- Formats partagés par la décision des bots (issue #145). Voir docs/bots.md.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CharacterTypes = require(ReplicatedStorage.Shared.Characters.Types)
local Fighter = require(ReplicatedStorage.Shared.Combat.Fighter)
local StageTypes = require(ReplicatedStorage.Shared.Stages.Types)

-- Ce qu'un bot voit d'un autre combattant : ce que n'importe quel joueur lit à l'écran. Place des pieds et regard, coup joué (numéro
-- d'annonce et emplacement), bouclier levé, intouchable (réapparition), couché au sol, pendu au rebord, sonné après une
-- casse de son bouclier, et pourcentage du HUD.
export type Sight = {
	id: string,
	x: number,
	y: number,
	facing: number,
	character: CharacterTypes.Character,
	moveSeq: number,
	move: string?,
	shielding: boolean,
	invulnerable: boolean,
	down: boolean,
	hanging: boolean,
	dizzy: boolean,
	percent: number,
}

-- Niveau d'un bot qui se bat (BotConfig.LEVELS)
export type Level = {
	reaction: number,
	pause: { number },
	aim: number,
	guard: number,
	comeback: number,
	tech: number,
	down: number,
	wander: number,
	eager: number,
	mash: number,
}

-- Où se trouve un bot au moment de décider : son personnage, le stage, et les ticks écoulés depuis sa création
export type World = {
	character: CharacterTypes.Character,
	stage: StageTypes.Stage,
	tick: number,
}

-- Entrées qu'il remplit : celles d'un joueur
export type Input = Fighter.Input

return {}
