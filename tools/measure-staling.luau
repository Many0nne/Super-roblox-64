-- Mesure l'usure des coups (issue #104) : dégâts de chaque coup selon sa fraîcheur, pourcentage de sortie des limites frais et au
-- plus usé, nombre de coups pour amener une cible à 100 % (ou la sortir) en répétant un coup ou en alternant. La colonne
-- « avant » est la même simulation sans usure. Usage, depuis la racine du dépôt (moins de 10 s) :
--   lune run tools/measure-staling.luau [id]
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
local Staleness = loader:require("src/shared/Combat/Staleness")
local Stages = loader:require("src/shared/Stages")

local id = process.args[1] or "Novice"
local character = Characters[id] or error("personnage inconnu : " .. id)
local KIT = character.moves
local STAGE, TUNING = Stages.Main, CombatConfig.TUNING
local NEUTRAL = { moveX = 0, run = false, jump = false, down = false, attack = false }
-- Fraîcheurs : frais, puis du rang le plus ancien au plus récent (le plus usé)
local WORN = CombatConfig.STALING.factors
local FACTORS = { 1 }
for rank = #WORN, 1, -1 do
	table.insert(FACTORS, WORN[rank])
end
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

-- Cette méthode permet de donner le premier pourcentage (avant le coup) qui sort la cible ; nil au-delà de 300 %.
local function killPercent(hit): number?
	for percent = 0, MAX_PERCENT do
		if kills(hit, percent) then
			return percent
		end
	end
	return nil
end

-- Cette méthode permet d'écrire un nombre sans décimale inutile.
local function number(value: number): string
	return (string.gsub(string.format("%.1f", value), "%.0$", ""))
end

print(id .. " : dégâts selon la fraîcheur")
print("")
local titles = {}
for _, factor in FACTORS do
	table.insert(titles, "× " .. (string.gsub(tostring(factor), "%.", ",")))
end
print("| Coup | " .. table.concat(titles, " | ") .. " |")
print("|---" .. string.rep("|---", #FACTORS) .. "|")
-- Cette méthode permet d'écrire la ligne d'un coup du tableau des dégâts.
local function damageRow(label: string, hit)
	local cells = {}
	for _, factor in FACTORS do
		table.insert(cells, number(Staleness.damage(hit.damage, factor)))
	end
	print(string.format("| %s | %s |", label, table.concat(cells, " | ")))
end
for _, slot in Moves.filledSlots(KIT) do
	local move = KIT[slot]
	if move.hit then
		damageRow(move.label, move.hit)
	elseif move.projectile then
		damageRow(move.label, move.projectile.explosion.hit)
	end
	if move.chargeable then
		damageRow(move.label .. ", charge pleine", Moves.chargedHit(move.hit, CombatConfig.SMASH_CHARGE_MAX_TICKS))
	end
	-- Une ligne par force : les zones plus faibles d'un coup infligent toutes la même chose
	local seen = {}
	for index, hitbox in move.hitboxes do
		if hitbox.hit and not seen[hitbox.hit] then
			seen[hitbox.hit] = true
			damageRow(string.format("%s, zone %d", move.label, index), hitbox.hit)
		end
	end
end

print("")
print("Sortie des limites (pourcentage avant le coup, cible inerte au centre du sol) :")
print("")
print("| Coup | Avant, ou frais | Au plus usé (" .. titles[#titles] .. ") | Écart |")
print("|---|---|---|---|")
for _, slot in { "TiltForward", "SmashForward", "SmashDown", "SmashUp", "AirBack" } do
	local hit = KIT[slot].hit
	local fresh, worn = killPercent(hit), killPercent(Staleness.hit(hit, WORN[1]))
	print(
		string.format(
			"| %s | %s | %s | %s |",
			KIT[slot].label,
			if fresh then fresh .. " %" else "jamais",
			if worn then worn .. " %" else "jamais",
			if fresh and worn then "+" .. worn - fresh else "?"
		)
	)
end

-- Cette méthode permet de porter une suite de coups en boucle jusqu'à ce que `done` (coup, pourcentage avant, après) soit
-- rempli, avec ou sans usure ; retourne le nombre de coups.
local function count(slots: { string }, worn: boolean, done: (any, number, number) -> boolean): string
	local queue, percent = {}, 0
	for index = 1, 200 do
		local slot = slots[(index - 1) % #slots + 1]
		local factor = if worn then Staleness.factor(queue, slot, index) else 1
		local hit = Staleness.hit(KIT[slot].hit, factor)
		local after = Knockback.percentAfter(percent, hit)
		if done(hit, percent, after) then
			return tostring(index)
		end
		percent = after
		queue = Staleness.push(queue, slot, index)
	end
	return "jamais"
end

local SUITES = {
	{ "GroundNeutral" },
	{ "TiltForward" },
	{ "TiltUp" },
	{ "SmashForward" },
	{ "AirForward" },
	{ "AirBack" },
	{ "TiltForward", "TiltUp" },
	{ "TiltForward", "AirForward" },
	{ "TiltForward", "TiltUp", "TiltDown", "AirForward", "AirBack" },
}

print("")
print("Nombre de coups, cible partie de 0 % :")
print("")
print("| Coups, en boucle | 100 % : avant | 100 % : après | Sortie : avant | Sortie : après |")
print("|---|---|---|---|---|")
for _, slots in SUITES do
	local labels = {}
	for _, slot in slots do
		table.insert(labels, KIT[slot].label)
	end
	local cells = {}
	for _, done in
		{
			function(_, _, after)
				return after >= 100
			end,
			function(hit, before)
				return kills(hit, before)
			end,
		} :: { any }
	do
		table.insert(cells, count(slots, false, done))
		table.insert(cells, count(slots, true, done))
	end
	print(string.format("| %s | %s |", table.concat(labels, ", "), table.concat(cells, " | ")))
end
