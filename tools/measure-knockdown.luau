-- Mesure ce qui met à terre (issue #103) : pour chaque coup d'un personnage, le pourcentage de la cible (avant le coup) à partir
-- duquel son éjection atteint le seuil d'envol, et celui à partir duquel il la sort des limites. Usage, depuis la racine :
--   lune run tools/measure-knockdown.luau [id]
-- Lancé dans une copie de l'ancienne arborescence, il donne les pourcentages de sortie d'avant (seuil de repli : 46,9).
local process = require("@lune/process")

local Loader = require("../tests/lib/Loader")

local loader = Loader.new()
local Characters = loader:require("src/shared/Characters")
local CombatConfig = loader:require("src/shared/CombatConfig")
local EjectionMeter = loader:require("src/shared/Combat/EjectionMeter")
local Fighter = loader:require("src/shared/Combat/Fighter")
local Knockback = loader:require("src/shared/Combat/Knockback")
local Moves = loader:require("src/shared/Combat/Moves")
local StageGeometry = loader:require("src/shared/StageGeometry")
local Stages = loader:require("src/shared/Stages")

local id = process.args[1] or "Novice"
local character = Characters[id] or error("personnage inconnu : " .. id)
local STAGE, TUNING = Stages.Test, CombatConfig.TUNING
local THRESHOLD = CombatConfig.KNOCKDOWN_SPEED or 46.9
local NEUTRAL = { moveX = 0, run = false, jump = false, down = false, attack = false }
-- Au-delà, un coup est tenu pour incapable
local MAX_PERCENT = 300

-- Cette méthode permet de savoir si une cible inerte, au repos au centre du sol, sort des limites lorsqu'elle prend ce coup.
local function kills(hit, percent: number): boolean
	local target = Fighter.step(Fighter.newState(0, 0, -1, character, STAGE), NEUTRAL, character, STAGE)
	local launch = Knockback.launch(hit, Knockback.percentAfter(percent, hit), character.movement.weight, 1, 1, TUNING)
	local meter = EjectionMeter.new()
	EjectionMeter.begin(meter, 0, 0, launch, "")
	target = Fighter.applyHit(target, launch)
	while true do
		target = Fighter.step(target, NEUTRAL, character, STAGE)
		local outside = StageGeometry.isOutsideBlastZone(STAGE, target.body.x, target.body.y)
		local record = EjectionMeter.push(meter, target, outside)
		if record then
			return record.ko
		end
	end
end

-- Cette méthode permet de donner le premier pourcentage qui remplit une condition, en texte.
local function first(test: (number) -> boolean): string
	for percent = 0, MAX_PERCENT do
		if test(percent) then
			return percent .. " %"
		end
	end
	return "jamais"
end

print(string.format("%s, seuil d'envol %.1f studs/s, cible inerte au centre du sol", id, THRESHOLD))
print("")
print("| Coup | Vitesse à 0 % (studs/s) | Met à terre à partir de | Sort des limites à partir de |")
print("|---|---|---|---|")
for _, slot in Moves.filledSlots(character.moves) do
	local move = character.moves[slot]
	local hits = {}
	if move.hit then
		table.insert(hits, { move.label, move.hit })
		if move.chargeable then
			local full = Moves.chargedHit(move.hit, CombatConfig.SMASH_CHARGE_MAX_TICKS)
			table.insert(hits, { move.label .. ", charge pleine", full })
		end
	elseif move.projectile then
		table.insert(hits, { move.label, move.projectile.explosion.hit })
	end
	for index, hitbox in move.hitboxes do
		if hitbox.hit then
			table.insert(hits, { string.format("%s, zone %d", move.label, index), hitbox.hit })
		end
	end
	for _, entry in hits :: { any } do
		local hit = entry[2]
		-- Cette méthode permet de donner la vitesse d'éjection de ce coup à un pourcentage (avant le coup).
		local function speed(percent: number): number
			return Knockback.speed(hit, Knockback.percentAfter(percent, hit), character.movement.weight, TUNING)
		end
		print(string.format(
			"| %s | %.1f | %s | %s |",
			entry[1],
			speed(0),
			first(function(percent)
				return speed(percent) >= THRESHOLD
			end),
			first(function(percent)
				return kills(hit, percent)
			end)
		))
	end
end
