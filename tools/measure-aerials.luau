-- Mesure les coups aériens (issue #128, lot 3) dans un vrai échange : ce qu'ils touchent au sol pendant un saut court ou haut selon le
-- moment de l'appui, le Talon plongeant de bout en bout (coups, dégâts, durée, place de la cible), et ce que chaque coup laisse quand il
-- touche, est bloqué ou rate. Usage, depuis la racine (moins de 30 s) :
--   lune run tools/measure-aerials.luau [Novice|Chud] [sauts|multiple|suites|punition]
local process = require("@lune/process")

local Loader = require("../tests/lib/Loader")

local loader = Loader.new()
local Characters = loader:require("src/shared/Characters")
local CombatConfig = loader:require("src/shared/CombatConfig")
local Duel = loader:require("tests/lib/Duel")(loader)
local Fighter = loader:require("src/shared/Combat/Fighter")
local Moves = loader:require("src/shared/Combat/Moves")
local Stages = loader:require("src/shared/Stages")

local STAGE = Stages.Main
local AERIALS = { "AirNeutral", "AirForward", "AirBack", "AirUp", "AirDown" }
local PARTS = { "sauts", "multiple", "suites", "punition" }
local States = Fighter.States

local character, parts = Characters.Novice, {}
for _, arg in process.args do
	if Characters[arg] then
		character = Characters[arg]
	elseif table.find(PARTS, arg) then
		table.insert(parts, arg)
	else
		error("argument inconnu : " .. arg)
	end
end
parts = if #parts > 0 then parts else PARTS

-- Cette méthode permet de composer les entrées d'un tick : tout est relâché sauf ce que `held` précise.
local function input(held: { [string]: any }?)
	local result = { moveX = 0, run = false, jump = false, down = false, up = false, attack = false }
	for key, value in held or {} do
		result[key] = value
	end
	return result
end

-- Cette méthode permet de poser un combattant au repos sur le sol, à `x`.
local function standing(x: number, facing: number)
	return Fighter.step(Fighter.newState(x, 0, facing, character, STAGE), input(), character, STAGE)
end

-- Cette méthode permet de savoir si un combattant peut agir au tick suivant.
local function isFree(state): boolean
	local busy = state.moveId ~= nil
		or state.hitlag > 0
		or state.hitstun > 0
		or state.landingLag > 0
		or state.shieldStun > 0
	return not busy and state.body.landing <= 1 and state.pending == nil
end

-- Direction tenue pour chaque coup, regard vers la droite
local HELD = {
	AirNeutral = {},
	AirForward = { moveX = 1 },
	AirBack = { moveX = -1 },
	AirUp = { up = true },
	AirDown = { down = true },
}

-- Cette méthode permet de jouer un saut (`hold` : ticks où la touche reste tenue) dont l'attaque part `at` ticks après le décollage, et
-- de dire si elle touche une cible debout au sol à `gap` studs. Retourne aussi le tick du coup au premier contact.
local function jumped(slot: string, hold: number, at: number, gap: number): (boolean, number?)
	local target = standing(gap, -1)
	local airborne = 0
	local attacker = standing(0, 1)
	local touched, first = false, nil
	local left = false
	for tick = 1, 90 do
		airborne += if attacker.body.grounded then 0 else 1
		local press = airborne == at
		local held = if press then table.clone(HELD[slot]) else {}
		held.moveX = if press then held.moveX else 0
		held.jump = tick <= hold
		held.attack = press
		attacker = Fighter.step(attacker, input(held), character, STAGE)
		-- La direction de la Fauchée et de la Ruade ne doit pas déporter l'essai
		attacker.body.x, attacker.body.vx = 0, 0
		local victim =
			{ id = "cible", x = target.body.x, y = target.body.y, hurtbox = Fighter.hurtbox(target, character) }
		if attacker.moveId == slot and #Fighter.detectHits(attacker, character, { victim }) > 0 then
			touched, first = true, attacker.moveTick
			break
		end
		left = left or airborne > 0
		if left and attacker.body.grounded then
			break
		end
	end
	return touched, first
end

local MEASURES = {}

-- Cette méthode permet de lister les appuis (ticks après le décollage) qui touchent une cible debout au sol lorsqu'on attaque depuis un saut
-- court ou haut, à la distance où le coup porte le mieux.
function MEASURES.sauts()
	local GAPS = { AirNeutral = 2.5, AirForward = 5, AirBack = -4.5, AirUp = 4, AirDown = 4 }
	print("| Coup | Cible à | Saut court : appuis qui touchent | Saut haut : appuis qui touchent |")
	print("|---|---|---|---|")
	for _, slot in AERIALS do
		local cells = {}
		for _, hold in { 1, 40 } do
			local spans, from, last = {}, nil, nil
			for at = 1, 60 do
				local touched = jumped(slot, hold, at, GAPS[slot])
				if touched then
					from, last = from or at, at
				elseif from then
					table.insert(spans, from .. " à " .. last)
					from = nil
				end
			end
			if from then
				table.insert(spans, from .. " à " .. last)
			end
			table.insert(cells, if #spans > 0 then table.concat(spans, " ; ") else "aucun")
		end
		print(string.format("| %s | %.1f | %s |", character.moves[slot].label, GAPS[slot], table.concat(cells, " | ")))
	end
end

-- Cette méthode permet de suivre le Talon plongeant de bout en bout lorsqu'il touche une cible en l'air ou au sol : coups, dégâts, durée vécue
-- et place de chacun.
function MEASURES.multiple()
	local move = character.moves.AirDown
	print(
		"| Cible | Pourcentage avant | Coups | Dégâts | Durée vécue (ticks) | Cible, déplacement (x ; y) | Attaquant (y) | Étourdie encore |"
	)
	print("|---|---|---|---|---|---|---|---|")
	for _, case in
		{
			{ "en l'air, 2,5 studs devant, 2 dessous", 2.5, -2 },
			{ "en l'air, à sa hauteur", 2.5, 0 },
			{ "debout au sol", 3, nil },
		}
	do
		for _, percent in { 0, 60, 120 } do
			local height = if case[3] then 60 else 4
			local attacker = Duel.aloft(character, STAGE, 0, height)
			attacker.moveId, attacker.moveSeq = "AirDown", 1
			local target = if case[3]
				then Duel.aloft(character, STAGE, case[2], height + case[3])
				else standing(case[2], -1)
			local startX, startY = target.body.x, target.body.y
			local ended, stunned, x, y, own = nil, 0, 0, 0, 0
			local blows, _, _, after = Duel.run(STAGE, attacker, character, target, character, 140, {
				percent = percent,
				watch = function(tick, a, b)
					if not ended and not a.moveId then
						ended, stunned = tick, b.hitstun
						x, y, own = b.body.x - startX, b.body.y - startY, a.body.y - height
					end
				end,
			})
			print(
				string.format(
					"| %s | %d %% | %d | %d | %d (%d sans toucher) | %+.1f ; %+.1f | %+.1f | %d ticks |",
					case[1],
					percent,
					#blows,
					after - percent,
					ended or 0,
					Moves.duration(move),
					x,
					y,
					own,
					stunned
				)
			)
		end
	end
end

-- Cette méthode permet de jouer un coup dont la première zone touche une cible debout, l'attaquant se posant `land` ticks de coup après
-- son contact ; rend l'avance de l'attaquant sur la cible (ticks), négative si elle est libre avant lui.
local function advantage(slot: string, percent: number, shielded: boolean, smooth: boolean): string
	local move = character.moves[slot]
	local gap = if slot == "AirBack" then -4.5 elseif slot == "AirNeutral" then 1.8 else 3.5
	-- Hauteur d'où il touche le sol juste après son premier contact
	local attacker = Duel.aloft(character, STAGE, 0, 0.9, -28)
	attacker.moveId, attacker.moveSeq, attacker.moveTick = slot, 1, move.startup + (if slot == "AirBack" then 2 else 0)
	local guard = input({ shield = shielded })
	local target = Fighter.step(standing(gap, if gap > 0 then -1 else 1), guard, character, STAGE)
	local attackerFree, targetFree = nil, nil
	local blows = Duel.run(STAGE, attacker, character, target, character, 220, {
		percent = percent,
		guard = function()
			return guard
		end,
		inputs = function(tick)
			-- Un appui frais tous les 4 ticks : l'un d'eux tombe toujours juste avant le sol
			return input({ shield = smooth and tick <= 20 and tick % 4 == 0 })
		end,
		watch = function(tick, a, b)
			if a.body.grounded and isFree(a) then
				attackerFree = attackerFree or tick
			else
				attackerFree = nil
			end
			local held = if shielded then b.name ~= States.ShieldStun and b.hitlag == 0 else isFree(b)
			if held then
				targetFree = targetFree or tick
			else
				targetFree = nil
			end
		end,
	})
	if #blows == 0 then
		return "rate"
	end
	return string.format("%+d", (targetFree or 220) - (attackerFree or 220))
end

-- Cette méthode permet de donner l'avance de l'attaquant lorsqu'il se pose juste après avoir touché une cible debout, ou son bouclier.
function MEASURES.suites()
	print(
		"| Coup | Posé, 0 % | 30 % | 60 % | Bouclier pressé, 0 % | 30 % | 60 % | Bloqué, posé | Bloqué, bouclier pressé |"
	)
	print("|---|---|---|---|---|---|---|---|---|")
	for _, slot in AERIALS do
		local cells = {}
		for _, smooth in { false, true } do
			for _, percent in { 0, 30, 60 } do
				table.insert(cells, advantage(slot, percent, false, smooth))
			end
		end
		table.insert(cells, advantage(slot, 0, true, false))
		table.insert(cells, advantage(slot, 0, true, true))
		print(string.format("| %s | %s |", character.moves[slot].label, table.concat(cells, " | ")))
	end
end

-- Cette méthode permet de donner ce que coûte un coup lorsqu'il rate, et ce qu'il use d'un bouclier lorsqu'il est bloqué.
function MEASURES.punition()
	print(
		"| Coup | Raté en l'air, après sa dernière image de frappe | Raté, posé pendant la frappe | Réserve retirée d'un bouclier plein (50) |"
	)
	print("|---|---|---|---|")
	for _, slot in AERIALS do
		local move = character.moves[slot]
		local groups, worn = {}, 0
		for _, hitbox in move.hitboxes do
			local group = Moves.groupOf(hitbox)
			if not groups[group] then
				groups[group] = true
				worn += Moves.hitOf(move, hitbox).damage * CombatConfig.TUNING.shield.damageScale
			end
		end
		print(string.format("| %s | %d | %d | %.1f |", move.label, move.recovery, move.landingLag, worn))
	end
	print(string.format("Posé, bouclier pressé dans les %d ticks avant : rien", CombatConfig.SMOOTH_LANDING_TICKS))
end

for _, part in parts do
	print(string.format("\n%s, %s", character.id, part))
	MEASURES[part]()
end
