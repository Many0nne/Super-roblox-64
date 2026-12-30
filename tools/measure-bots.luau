-- Mesure les bots qui se battent (issue #145) en rejouant des combats sans Studio (tests/lib/Arena.luau) : chaque niveau contre les
-- autres, coups portés, sorties du stage, chutes sans avoir été touché, variété des coups et temps de calcul. Usage :
--   lune run tools/measure-bots.luau [secondes de jeu par combat] [combats]
-- Les valeurs imprimées sont celles à reporter dans docs/bots.md et dans la PR.
local process = require("@lune/process")

local Loader = require("../tests/lib/Loader")

local loader = Loader.new()
local Arena = loader:require("tests/lib/Arena")(loader)
local LEVELS = loader:require("src/shared/Bots/BotConfig").LEVELS

local SECONDS = tonumber(process.args[1]) or 60
local ROUNDS = tonumber(process.args[2]) or 6

-- Cette méthode permet de jouer plusieurs combats et d'additionner les relevés de chaque place.
local function play(entries: { { string } })
	local totals = {}
	for round = 1, ROUNDS do
		local arena = Arena.new(round)
		for _, entry in entries do
			Arena.join(arena, entry[1], "Fight", LEVELS[entry[2]])
		end
		for _ = 1, SECONDS * 60 do
			Arena.step(arena)
		end
		for index, fighter in arena.fighters do
			local total = totals[index] or { falls = 0, suicides = 0, hits = 0, blocks = 0, damage = 0, moves = {} }
			for _, key in { "falls", "suicides", "hits", "blocks", "damage" } do
				total[key] += fighter.stats[key]
			end
			for slot, count in fighter.stats.moves do
				total.moves[slot] = (total.moves[slot] or 0) + count
			end
			totals[index] = total
		end
	end
	return totals
end

local MINUTES = SECONDS * ROUNDS / 60
print(string.format("%d combats de %d s ; valeurs par minute de jeu\n", ROUNDS, SECONDS))
print("| Combat | Bot | Coups lancés | Coups portés | Dégâts | Bloqués | Sorties | dont seul |")
print("|---|---|---|---|---|---|---|---|")
local moves = {}
for _, pair in
	{
		{ { "Novice", "Easy" }, { "Novice", "Easy" } },
		{ { "Novice", "Medium" }, { "Novice", "Medium" } },
		{ { "Novice", "Hard" }, { "Novice", "Hard" } },
		{ { "Novice", "Easy" }, { "Novice", "Medium" } },
		{ { "Novice", "Medium" }, { "Novice", "Hard" } },
		{ { "Novice", "Hard" }, { "Chud", "Hard" } },
		{ { "Novice", "Medium" }, { "Chud", "Medium" }, { "Novice", "Medium" } },
	}
do
	local names = {}
	for _, entry in pair do
		table.insert(names, entry[1] .. " " .. entry[2])
	end
	for index, total in play(pair) do
		local thrown = 0
		for slot, count in total.moves do
			thrown += count
			moves[slot] = (moves[slot] or 0) + count
		end
		print(
			string.format(
				"| %s | %s | %.1f | %.1f | %.0f | %.1f | %.2f | %.2f |",
				if index == 1 then table.concat(names, " / ") else "",
				names[index],
				thrown / MINUTES,
				total.hits / MINUTES,
				total.damage / MINUTES,
				total.blocks / MINUTES,
				total.falls / MINUTES,
				total.suicides / MINUTES
			)
		)
	end
end
local names = {}
for slot, count in moves do
	table.insert(names, { slot = slot, count = count })
end
table.sort(names, function(a, b)
	return a.count > b.count
end)
print("\nCoups lancés, tous combats :")
for _, entry in names do
	print(string.format("  %-16s %d", entry.slot, entry.count))
end

-- Temps de calcul : trois bots difficiles, décision et simulation, sans Roblox
local arena = Arena.new(1)
for _ = 1, 3 do
	Arena.join(arena, "Novice", "Fight", LEVELS.Hard)
end
local started = os.clock()
for _ = 1, 3600 do
	Arena.step(arena)
end
print(string.format("\nTrois bots : %.3f ms par tick (Lune)", (os.clock() - started) / 3600 * 1000))
