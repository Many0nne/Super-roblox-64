-- Mesure les attaques en course des bots (issue #171) dans des combats rejoués sans Studio : écart avec l'adversaire visé au départ
-- et part de celles qui touchent (bouclier et contre compris). Mêmes graines d'une fois sur l'autre. Usage :
--   lune run tools/measure-dash.luau [secondes de jeu par combat] [combats]
local process = require("@lune/process")

local Loader = require("../tests/lib/Loader")

local loader = Loader.new()
local Arena = loader:require("tests/lib/Arena")(loader)
local LEVELS = loader:require("src/shared/Bots/BotConfig").LEVELS

local SECONDS = tonumber(process.args[1]) or 60
local ROUNDS = tonumber(process.args[2]) or 24
local SLOT = "DashAttack"
-- Au-delà de cet écart (studs), un coup ne pouvait pas partir avant l'issue #171 pour le Novice
local FAR = 10

-- Cette méthode permet de relever les attaques en course d'une série de combats entre deux bots.
local function play(first: string, second: string, level: string)
	local totals = {}
	for round = 1, ROUNDS do
		local arena = Arena.new(round)
		Arena.join(arena, first, "Fight", LEVELS[level])
		Arena.join(arena, second, "Fight", LEVELS[level])
		local open = {}
		for _ = 1, SECONDS * 60 do
			Arena.step(arena)
			for index, fighter in arena.fighters do
				local state = fighter.state
				local current = open[index]
				if current and (state.moveId ~= SLOT or state.moveSeq ~= current.seq or fighter.absent > 0) then
					table.insert(current.total, current)
					open[index], current = nil, nil
				end
				if state.moveId == SLOT and fighter.absent == 0 then
					if not current then
						local other = arena.fighters[3 - index]
						local total = totals[fighter.character.id] or {}
						totals[fighter.character.id] = total
						current = {
							total = total,
							seq = state.moveSeq,
							gap = math.abs(other.state.body.x - state.body.x),
							hit = false,
						}
						open[index] = current
					end
					current.hit = current.hit or next(state.struck) ~= nil
				end
			end
		end
	end
	return totals
end

-- Cette méthode permet d'écrire la part d'un nombre dans un autre, ou un tiret sans rien à compter.
local function share(part: number, whole: number): string
	return if whole == 0 then "—" else string.format("%.0f %%", 100 * part / whole)
end

print(string.format("%d combats de %d s par ligne\n", ROUNDS, SECONDS))
print("| Combat | Bot | Lancées | Écart médian | 90e centile | Touchent | Parties de plus de " .. FAR .. " studs : touchent |")
print("|---|---|---|---|---|---|---|")
for _, pair in { { "Novice", "Novice" }, { "Chud", "Chud" }, { "Novice", "Chud" } } do
	for _, level in { "Medium", "Hard" } do
		local totals = play(pair[1], pair[2], level)
		for _, id in { "Novice", "Chud" } do
			local list = totals[id]
			if list and #list > 0 then
				local gaps, hits, far, farHits = {}, 0, 0, 0
				for _, entry in list do
					table.insert(gaps, entry.gap)
					hits += if entry.hit then 1 else 0
					if entry.gap > FAR then
						far += 1
						farHits += if entry.hit then 1 else 0
					end
				end
				table.sort(gaps)
				print(
					string.format(
						"| %s / %s %s | %s | %d | %.1f | %.1f | %s | %d : %s |",
						pair[1],
						pair[2],
						level,
						id,
						#list,
						gaps[math.ceil(#gaps / 2)],
						gaps[math.ceil(#gaps * 0.9)],
						share(hits, #list),
						far,
						share(farHits, far)
					)
				)
			end
		end
	end
end
