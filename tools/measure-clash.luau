-- Mesure le recul d'une attaque annulée par une autre (issue #97) en rejouant la simulation de combat sur le stage du jeu :
-- pause, durée, vitesse de départ et distance de chaque coup au sol d'un personnage. Usage, depuis la racine du dépôt :
--   lune run tools/measure-clash.luau [id]
-- Les valeurs imprimées sont celles à reporter dans docs/combat.md et dans la PR.
local process = require("@lune/process")

local Loader = require("../tests/lib/Loader")

local loader = Loader.new()
local Characters = loader:require("src/shared/Characters")
local Clash = loader:require("src/shared/Combat/Clash")
local Fighter = loader:require("src/shared/Combat/Fighter")
local Moves = loader:require("src/shared/Combat/Moves")
local Stages = loader:require("src/shared/Stages")

local character = Characters[process.args[1] or "Novice"]
if not character then
	print("Personnage inconnu : " .. tostring(process.args[1]))
	process.exit(1)
end
local STAGE = Stages.Main
local NEUTRAL = { moveX = 0, run = false, jump = false, down = false, up = false, attack = false }

-- Cette méthode permet de compléter un texte à la largeur d'une colonne lorsque des accents faussent string.format.
local function pad(text: string, width: number): string
	return text .. string.rep(" ", width - (utf8.len(text) or #text))
end

-- Cette méthode permet de rejouer le recul d'un combattant frappé en plein coup au centre du sol, et d'en imprimer les mesures.
local function measure(slot: string, damage: number, label: string)
	local move = character.moves[slot]
	local state = Fighter.step(Fighter.newState(0, 0, 1, character, STAGE), NEUTRAL, character, STAGE)
	state.moveId, state.moveTick = slot, move.startup + 1
	local rebound = Clash.rebound(damage, -1)
	if move.steady then
		rebound.ticks, rebound.vx = 0, 0
	end
	state = Fighter.applyRebound(state, character, "B", rebound)
	local pause, ticks, speed = 0, 0, 0
	while state.hitlag > 0 do
		state = Fighter.step(state, NEUTRAL, character, STAGE)
		pause += 1
	end
	speed = math.abs(state.body.vx)
	while state.rebound > 0 do
		state = Fighter.step(state, NEUTRAL, character, STAGE)
		ticks += 1
	end
	print(
		string.format(
			"%s %5.1f %6d %6d %6d (%.2f s) %7.1f %7.2f",
			pad(label, 34),
			damage,
			pause,
			ticks,
			pause + ticks,
			(pause + ticks) / 60,
			speed,
			math.abs(state.body.x)
		)
	)
end

print(character.id .. " : recul après une attaque annulée")
print("coup                               dégâts  pause  recul  total           studs/s   studs")
for _, slot in Moves.ORDER do
	local move = character.moves[slot]
	if not move or not Clash.isGrounded(move) then
		continue
	end
	local seen = {}
	for _, hitbox in move.hitboxes do
		local damage = Moves.hitOf(move, hitbox).damage
		if not seen[damage] then
			seen[damage] = true
			measure(slot, damage, move.label)
		end
	end
end
