-- Ce qu'un combattant libre peut lancer au sol selon ce que fait son déplacement (issue #117), en fonctions pures : attaque, spécial,
-- saisie, bouclier. Règles de la référence, relevées état par état ; le saut est décidé par Shared.Movement. Une demande
-- refusée attend dans son tampon. Voir docs/movement.md, « Ce que chaque état laisse faire ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CharacterTypes = require(ReplicatedStorage.Shared.Characters.Types)
local Movement = require(ReplicatedStorage.Shared.Movement)
local MovementConfig = require(ReplicatedStorage.Shared.MovementConfig)

type Stats = CharacterTypes.MovementStats

local States = Movement.States

local GroundActions = {}

-- Attaque permise : le coup que choisissent les directions, la dash attack, ou le smash de côté
GroundActions.Attacks = table.freeze({ Any = "Any", Dash = "Dash", Smash = "Smash" })
local Attacks = GroundActions.Attacks

-- Cette méthode permet de savoir si l'atterrissage retient encore un combattant lorsqu'il demande une action au sol.
local function landed(body: Movement.State): boolean
	return not body.grounded or body.landing == 0
end

-- Cette méthode permet de décider ce que donne une attaque pressée au sol lorsqu'elle est à servir ; `sideTap` : une impulsion de
-- côté l'accompagne. Retourne la sorte (Attacks) et le côté d'un smash, ou nil si elle doit attendre.
function GroundActions.attack(
	body: Movement.State,
	input: Movement.Input,
	sideTap: boolean,
	stats: Stats
): (string?, number?)
	local ground, tick = body.ground, body.groundTick
	if not landed(body) then
		return nil, nil
	elseif not body.grounded or body.jumpSquat > 0 then
		return Attacks.Any, nil
	elseif ground == States.Run then
		return Attacks.Dash, nil
	elseif ground == States.Dash then
		if body.groundFlag and tick <= stats.dashFirmTicks then
			-- Tout début d'un départ : direction encore poussée, c'est le smash, sinon elle attend la dash attack
			if sideTap then
				return Attacks.Any, nil
			elseif input.run and input.moveX * body.facing >= MovementConfig.STICK.DASH then
				return Attacks.Smash, body.facing
			end
			return nil, nil
		end
		return if tick <= stats.dashActionTicks then Attacks.Dash else nil, nil
	elseif ground == States.Turn then
		-- Avant que le regard se retourne, seul le smash sort ; le reste attend
		local target = if tick >= stats.turnFlipTick then body.facing else -body.facing
		local pushed = input.run and input.moveX * target >= MovementConfig.STICK.DASH
		if body.groundFlag and pushed and tick <= stats.turnFlipTick then
			return Attacks.Smash, target
		end
		return if sideTap or tick >= stats.turnFlipTick then Attacks.Any else nil, nil
	elseif ground == States.TurnRun or ground == States.Skid then
		return nil, nil
	end
	return Attacks.Any, nil
end

-- Cette méthode permet de savoir si un spécial peut partir lorsqu'il est demandé (`down` : le spécial bas) : en course seuls le
-- neutre et le haut sortent, rien pendant un freinage ni avant que le regard se retourne.
function GroundActions.special(body: Movement.State, down: boolean, stats: Stats): boolean
	local ground, tick = body.ground, body.groundTick
	if not body.grounded or body.jumpSquat > 0 then
		return true
	elseif body.landing > 0 or ground == States.TurnRun or ground == States.Skid then
		return false
	elseif ground == States.Dash then
		return not down and tick <= stats.dashActionTicks
	elseif ground == States.Run then
		return not down
	end
	return ground ~= States.Turn or tick >= stats.turnFlipTick
end

-- Cette méthode permet de savoir si un combattant posé peut lever son bouclier ou saisir lorsqu'il le demande : partout, sauf
-- pendant l'atterrissage, le freinage de course et le demi-tour de course.
function GroundActions.guard(body: Movement.State): boolean
	return landed(body) and body.ground ~= States.TurnRun and body.ground ~= States.Skid
end

return GroundActions
