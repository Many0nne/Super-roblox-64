-- Mesure le déplacement au sol (issue #117) : mêmes suites de touches jouées par notre simulation (Shared.Movement, touches lues par
-- Shared.KeyDirection) et par les règles de la référence, réécrites ici en unités et en images. Usage : lune run tools/measure-ground.luau
-- Voir docs/movement.md, « Déplacement au sol ».
local Loader = require("../tests/lib/Loader")

local loader = Loader.new()
local KeyDirection = loader:require("src/shared/KeyDirection")
local Movement = loader:require("src/shared/Movement")
local STATS = loader:require("src/shared/Characters").Novice.movement
local States = Movement.States

local FLOOR = { rect = { left = -5000, right = 5000, bottom = -10, top = 0 }, passThrough = false }
local STAGE = { platforms = { FLOOR } }
-- Studs par unité de la référence
local UNIT = loader:require("src/shared/ReferenceScale").STUDS_PER_UNIT

type Hold = (number) -> number
type Record = { x: number, v: number, name: string, starts: boolean }

-- Cette méthode permet de jouer une suite de directions dans notre simulation lorsqu'on veut position, vitesse et état à chaque tick.
local function ours(hold: Hold, ticks: number): { Record }
	local state, keys = Movement.newState(0, 0, 1, STATS, STAGE), KeyDirection.new()
	local out, held = {}, 0
	-- Un tick au repos : une direction déjà tenue à l'apparition ne lance pas de départ
	state = Movement.step(state, { moveX = 0, run = true, jump = false, down = false }, STATS, STAGE)
	for tick = 0, ticks - 1 do
		local side = hold(tick)
		local direction, heldX = KeyDirection.read(keys, side < 0, side > 0, if side ~= held then side else 0)
		held = side
		local input = { moveX = direction, run = true, jump = false, down = false, heldX = heldX }
		state = Movement.step(state, input, STATS, STAGE)
		local starts = state.name == States.Dash and state.ticksInState == 0
		table.insert(out, { x = state.x, v = state.vx, name = state.name, starts = starts })
	end
	return out
end

-- Cette méthode permet de jouer les mêmes directions aux règles de la référence, au stick : `f` est l'image de l'animation en cours. Un
-- départ et un demi-tour commencent à l'image 1, les autres états à 0.
local function reference(hold: Hold, frames: number): { Record }
	local name, f, x, v, facing, fresh, chained, tapAge, last = "Wait", 0, 0, 0, 1, false, false, 99, 0
	local out = {}
	-- Cette méthode permet d'entrer dans un état à sa première image.
	local function set(state: string, frame: number)
		name, f = state, frame
	end
	-- Cette méthode permet de lancer un départ.
	local function dash(side: number, isFresh: boolean)
		set("Dash", 1)
		facing, v, fresh, tapAge = side, side * 54, isFresh, 99
	end
	-- Cette méthode permet de freiner sans repartir en arrière.
	local function slow(by: number)
		v = if v > 0 then math.max(v - by, 0) else math.min(v + by, 0)
	end
	-- Cette méthode permet de donner l'avance du demi-tour de course à une image de son animation.
	local function glide(frame: number): number
		local u = if frame <= 14 then frame / 14 else (22 - frame) / 8
		return 792 / 4 * 1.12 * u * u * (3 - 2 * u)
	end
	for tick = 0, frames - 1 do
		local side = hold(tick)
		tapAge = if side == 0 then 99 elseif side == last then tapAge + 1 else 1
		last = side
		local tap, started = tapAge < 3, false
		f += 1
		if name == "Dash" and f >= 23 then
			v *= 0.75
			set("Wait", 0)
		elseif name == "Turn" and f == 6 then
			facing = -facing
		elseif name == "Turn" and f >= 12 then
			set("Wait", 0)
		elseif name == "TurnRun" and f == 16 then
			facing = -facing
		elseif name == "TurnRun" and f >= 22 then
			set("Run", 0)
			v = facing * 44
		elseif name == "RunBrake" and f >= 23 then
			set("Wait", 0)
		end
		if name == "Dash" then
			if tap and side == -facing and not (fresh and f <= 5) then
				set("Turn", 1)
				chained = true
			elseif f == 14 and side == facing then
				set("Run", 0)
				v = facing * 44
			end
		elseif name == "Turn" then
			chained = chained or (tap and side == (if f >= 6 then facing else -facing))
			if f == 6 and chained and side == facing then
				dash(facing, false)
				started = true
			end
		elseif name == "Run" then
			if side == -facing then
				set("TurnRun", 0)
			elseif side == 0 then
				set("RunBrake", 0)
				fresh = true
			end
		elseif name == "TurnRun" then
			if f >= 16 and side == 0 then
				set("RunBrake", 0)
				fresh = false
			end
		elseif name == "RunBrake" then
			if fresh and f <= 4 and side == -facing then
				set("TurnRun", 0)
			end
		elseif tap and side == facing then
			dash(side, true)
			started = true
		elseif side == -facing then
			chained = tap
			set(if name == "Walk" and not tap then "Wait" else "Turn", 1)
		else
			set(if side == facing then "Walk" else "Wait", 0)
		end
		if name == "Dash" and f >= 7 then
			slow(2.8)
		elseif name == "Turn" or name == "Wait" then
			slow(6)
		elseif name == "Walk" then
			v = facing * math.max(v * facing - 1.5, 24)
		elseif name == "RunBrake" then
			slow(1.875)
		elseif name == "TurnRun" then
			v = (if f >= 16 then -facing else facing) * (if f < 1 then 0 else glide(f) - glide(f - 1))
		end
		x += v
		table.insert(out, { x = x * UNIT, v = v * UNIT * 60, name = name, starts = started })
	end
	return out
end

-- Cette méthode permet de résumer une alternance : ticks des départs, étendue parcourue, dérive entre le début et la fin.
local function summary(records: { Record }): string
	local starts, low, high = {}, 0, 0
	for index, record in records do
		if record.starts then
			table.insert(starts, index - 1)
		end
		low, high = math.min(low, record.x), math.max(high, record.x)
	end
	return string.format("%.1f studs, %d départs : %s", high - low, #starts, table.concat(starts, " "))
end

-- Cette méthode permet de donner le premier tick, après `from`, où une condition est vraie.
local function first(records: { Record }, from: number, condition: (Record) -> boolean): number
	for index = from + 1, #records do
		if condition(records[index]) then
			return index - 1 - from
		end
	end
	return -1
end

-- Cette méthode permet d'imprimer une mesure des deux côtés lorsqu'elle est faite.
local function both(title: string, hold: Hold, ticks: number, describe: ({ Record }) -> string)
	print(title)
	print("   référence : " .. describe(reference(hold, ticks)))
	print("   ici       : " .. describe(ours(hold, ticks)))
end

for _, case in { { 6, 0 }, { 6, 2 }, { 8, 0 }, { 8, 3 }, { 10, 0 }, { 10, 4 }, { 12, 0 }, { 12, 4 }, { 16, 0 }, { 16, 4 } } do
	local period, gap = case[1], case[2]
	both(`Sens inversé tous les {period} ticks, blanc de {gap}`, function(tick)
		return if tick % period >= period - gap then 0 elseif (tick // period) % 2 == 0 then 1 else -1
	end, period * 10, summary)
end
for _, held in { 1, 3, 5, 7, 10, 13, 14, 30 } do
	both(`Appui de {held} ticks`, function(tick)
		return if tick < held then 1 else 0
	end, 120, function(records)
		local stop = first(records, held, function(record)
			return record.v == 0
		end)
		return string.format("%.1f studs, arrêt au tick %d", records[#records].x, held + stop)
	end)
end
both("Demi-tour en pleine course", function(tick)
	return if tick < 40 then 1 else -1
end, 90, function(records)
	local back = first(records, 40, function(record)
		return record.v < 0
	end)
	local full = first(records, 40, function(record)
		return record.name == "Run" and record.v < 0
	end)
	local most = 0
	for _, record in records do
		most = math.max(most, record.x)
	end
	return string.format("revient à +%d, course à +%d, glisse %.1f studs", back, full, most - records[40].x)
end)
both("Course lâchée", function(tick)
	return if tick < 40 then 1 else 0
end, 110, function(records)
	local stop = first(records, 40, function(record)
		return record.v == 0
	end)
	return string.format("arrêt à +%d, %.1f studs", stop, records[#records].x - records[40].x)
end)
both("Demi-tour depuis l'arrêt, coup sec tenu", function()
	return -1
end, 30, function(records)
	return "départ au tick " .. first(records, 0, function(record)
		return record.starts
	end)
end)
