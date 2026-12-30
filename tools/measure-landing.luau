-- Mesure ce que coûte un atterrissage pendant une attaque aérienne (issue #96) : pour chaque coup aérien et chaque tick où
-- il touche le sol, ticks sans contrôle avant qu'un nouvel appui lance un coup, sans puis avec le bouclier pressé juste
-- avant. Usage, depuis la racine du dépôt : lune run tools/measure-landing.luau [id]
local process = require("@lune/process")

local Loader = require("../tests/lib/Loader")

local loader = Loader.new()
local Characters = loader:require("src/shared/Characters")
local Fighter = loader:require("src/shared/Combat/Fighter")
local Moves = loader:require("src/shared/Combat/Moves")
local Stages = loader:require("src/shared/Stages")

local STAGE = Stages.Test
local id = process.args[1] or "Novice"
local character = Characters[id]
if not character then
	print("Personnage inconnu : " .. id)
	process.exit(1)
end

-- Cette méthode permet de composer les entrées d'un tick lorsqu'on déroule un atterrissage.
local function input(attack: boolean, shield: boolean)
	return { moveX = 0, run = false, jump = false, down = false, up = false, attack = attack, shield = shield }
end

-- Cette méthode permet de compter les ticks perdus lorsqu'un coup se pose à son tick `tick` : le joueur attaque dès que
-- possible (appui répété) ; 0 : le coup suivant part au tick qui suit l'atterrissage.
local function cost(slot: string, tick: number, shield: boolean): number
	local state = Fighter.newState(0, STAGE.platforms[1].rect.top + 0.1, 1, character, STAGE)
	state.body.grounded = false
	state.body.vy = -30
	state.moveId = slot
	state.moveTick = tick - 1
	state.shieldHeld = false
	state.attackHeld = false
	state = Fighter.step(state, input(false, shield), character, STAGE)
	local seq = state.moveSeq
	for ticks = 0, 120 do
		state = Fighter.step(state, input(ticks % 2 == 0, false), character, STAGE)
		if state.moveSeq ~= seq then
			return ticks
		end
	end
	error("contrôle jamais rendu")
end

-- Cette méthode permet de résumer les coûts d'un coup lorsqu'on les imprime : plages de ticks de même coût.
local function ranges(slot: string, shield: boolean): string
	local parts, first, current = {}, 1, nil
	local last = Moves.duration(character.moves[slot]) - 1
	for tick = 1, last + 1 do
		local value = if tick <= last then cost(slot, tick, shield) else nil
		if current ~= nil and value ~= current then
			table.insert(parts, string.format("%d à %d : %d", first, tick - 1, current))
			first = tick
		end
		current = value
	end
	return table.concat(parts, " · ")
end

print("Ticks d'atterrissage du coup : ticks perdus (" .. id .. ")")
print("")
print("| Coup | Sans le bouclier | Bouclier pressé juste avant |")
print("|---|---|---|")
for _, slot in { "AirNeutral", "AirForward", "AirBack", "AirUp", "AirDown" } do
	print(string.format("| %s | %s | %s |", character.moves[slot].label, ranges(slot, false), ranges(slot, true)))
end
