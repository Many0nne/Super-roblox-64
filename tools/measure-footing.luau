-- Glissement des pieds posés pendant les coups au sol, pour chaque personnage (issue #144) : `lune run tools/measure-footing.luau [détail]`.
-- Par coup : ticks où un pied posé bouge de plus de 0,15 stud, et de combien. Règle et exceptions : tests/specs/Footing.spec.luau.
local process = require("@lune/process")

local Loader = require("../tests/lib/Loader")

local loader = Loader.new()
local Characters = loader:require("src/shared/Characters")
local Footing = loader:require("tests/lib/Footing")
local Moves = loader:require("src/shared/Combat/Moves")

local detail = process.args[1]

for id, character in Characters do
	print("== " .. id)
	for _, slot in Moves.ORDER do
		local move = character.moves[slot]
		if not move or move.air or #move.hitboxes == 0 or not (move.animation or character.drawings) then
			continue
		end
		local slips = {}
		for index, row in Footing.trace(character, slot) do
			local tick = index - 1
			local marks = {}
			for _, side in { "Left", "Right" } do
				local foot = row.feet[side]
				if foot and foot.slip > Footing.SLIP then
					table.insert(marks, string.format("%s %.2f", if side == "Left" then "G" else "D", foot.slip))
				end
			end
			if #marks > 0 then
				table.insert(slips, tick .. " (" .. table.concat(marks, ", ") .. ")")
			end
			if detail == slot then
				local l, r = row.feet.Left, row.feet.Right
				print(string.format("  %3d avance %5.2f  G %5.2f bas %5.2f %s  D %5.2f bas %5.2f %s", tick, row.advance, (l.heel + l.toe) / 2, l.low, if l.down then "posé" else "    ", (r.heel + r.toe) / 2, r.low, if r.down then "posé" else "    "))
			end
		end
		print(string.format("%-14s %-20s %s", slot, move.label, if #slips > 0 then table.concat(slips, " ; ") else "aucun glissement"))
	end
end
