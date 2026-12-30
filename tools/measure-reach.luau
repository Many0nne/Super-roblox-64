-- Mesure où chaque coup touche une cible selon sa posture (issue #109) : écarts entre les pieds de l'attaquant à l'appui et ceux de
-- la cible, immobile, debout, couchée sur le ventre ou sur le dos, dans les deux sens. Négatif : dans le dos de l'attaquant.
-- Usage : lune run tools/measure-reach.luau [Novice|Chud] [boite=<demi-largeur>x<hauteur>]
-- `boite` impose la même boîte à toutes les postures, pour comparer (avant l'issue #109 : boite=0.9x5.2).
local process = require("@lune/process")

local Loader = require("../tests/lib/Loader")

local loader = Loader.new()
local Characters = loader:require("src/shared/Characters")
local Defense = loader:require("src/shared/Combat/Defense")
local Fighter = loader:require("src/shared/Combat/Fighter")
local Hitboxes = loader:require("src/shared/Combat/Hitboxes")
local Moves = loader:require("src/shared/Combat/Moves")
local Projectile = loader:require("src/shared/Combat/Projectile")

local character, forced = Characters.Novice, nil
for _, argument in process.args do
	local halfWidth, height = string.match(argument, "^boite=([%d%.]+)x([%d%.]+)$")
	if halfWidth then
		local side = tonumber(halfWidth) :: number
		forced = { Standing = { front = side, back = side, height = tonumber(height) :: number } }
	else
		character = Characters[argument]
		assert(character, "personnage inconnu : " .. argument)
	end
end
local boxes = forced or character.hurtboxes

-- Sol sans fin : seule la portée compte
local STAGE = {
	platforms = { { name = "Sol", rect = { left = -500, right = 500, bottom = -5, top = 0 }, passThrough = false } },
	blastZone = { left = -1000, right = 1000, bottom = -1000, top = 1000 },
	spawnPoints = { { x = 0, y = 0, facing = 1 } },
}
local NEUTRAL = { moveX = 0, run = false, jump = false, down = false, jumpPressed = false, downPressed = false }
local STEP = 0.05
local SPAN = 40
-- Coup aérien : meilleure hauteur de l'attaquant entre ces bornes
local AIR_TOP = 7

-- Cible debout, puis couchée de chaque façon, face à l'attaquant (regard vers -X quand il est à sa gauche) ou de dos
local TARGETS = {
	{ posture = "Standing", facing = -1 },
	{ posture = "Prone", facing = -1 },
	{ posture = "Prone", facing = 1 },
	{ posture = "Supine", facing = -1 },
	{ posture = "Supine", facing = 1 },
}

-- Cette méthode permet de lister les zones que place un coup pendant toute sa fenêtre active lorsqu'il part du sol à l'arrêt, ou
-- pour un coup aérien à chaque hauteur : son déplacement propre compris.
local function shapesOf(slot: string, move): { any }
	local shapes = {}
	local state = Fighter.newState(0, 0, 1, character, STAGE)
	state.moveId, state.moveSeq = slot, 1
	for _ = 1, Moves.duration(move) do
		if move.air then
			state.moveTick += 1
			for height = 0, AIR_TOP, STEP * 5 do
				state.body.y = height
				for _, entry in Fighter.activeShapes(state, character) do
					table.insert(shapes, entry.shape)
				end
			end
		else
			state = Fighter.step(state, NEUTRAL, character, STAGE)
			if state.moveId ~= slot then
				break
			end
			for _, entry in Fighter.activeShapes(state, character) do
				table.insert(shapes, entry.shape)
			end
		end
	end
	return shapes
end

-- Cette méthode permet d'écrire les écarts où une condition est vraie lorsqu'on balaie la place de la cible : un ou plusieurs
-- intervalles.
local function ranges(touches: (number) -> boolean): string
	local found, from, last = {}, nil, 0
	for index = math.floor(-SPAN / STEP), math.ceil(SPAN / STEP) + 1 do
		local x = index * STEP
		local hit = x <= SPAN and touches(x)
		if hit and not from then
			from = x
		elseif not hit and from then
			table.insert(found, string.gsub(string.format("%.1f à %.1f", from, last), "%.", ",") .. "")
			from = nil
		end
		last = x
	end
	return if #found == 0 then "**non**" else table.concat(found, " ; ")
end

-- Cette méthode permet d'écrire la ligne d'un coup lorsqu'on sait dire s'il touche un rectangle.
local function row(label: string, touches: (any) -> boolean)
	local cells = {}
	for _, target in TARGETS do
		local box = Hitboxes.hurtbox(boxes, target.posture, target.facing)
		table.insert(
			cells,
			ranges(function(x)
				return touches(Hitboxes.hurtRect(x, 0, box))
			end)
		)
	end
	print("| " .. label .. " | " .. table.concat(cells, " | ") .. " |")
end

print(string.format("%s : écarts (studs) où le coup touche une cible au sol", character.id))
print("")
print("| Coup | Debout | Ventre, de face | Ventre, de dos | Dos, de face | Dos, de dos |")
print("|---|---|---|---|---|---|")
for _, slot in Moves.filledSlots(character.moves) do
	local move = character.moves[slot]
	if Moves.strikes(move) or slot == Moves.Slots.Grab then
		local shapes = shapesOf(slot, move)
		row(move.label, function(rect)
			for _, shape in shapes do
				if Hitboxes.overlaps(shape, rect) then
					return true
				end
			end
			return false
		end)
	end
	local def = move.projectile
	if def then
		-- Objet : contact pendant son vol, ou explosion là où il finit
		local path = { Projectile.spawn(def, 0, 0, 1) }
		while not path[#path].ended do
			table.insert(path, Projectile.step(path[#path], STAGE))
		end
		if def.contact then
			row(def.label .. ", contact en vol", function(rect)
				for _, p in path do
					if Projectile.touches(p, rect) then
						return true
					end
				end
				return false
			end)
		end
		local last = path[#path]
		if not def.contact then
			local circle = { shape = "circle", x = 0, y = 0, radius = def.explosion.radius }
			row(def.label .. ", explosion", function(rect)
				return Hitboxes.overlaps(Hitboxes.place(circle, last.x, last.y, 1), rect)
			end)
		end
	end
	local riposte = move.counter and move.counter.riposte
	if riposte then
		row(riposte.label or (move.label .. ", riposte"), function(rect)
			for _, hitbox in riposte.hitboxes do
				if Hitboxes.overlaps(Hitboxes.place(Defense.grabHitbox(hitbox, 1), 0, 0, 1), rect) then
					return true
				end
			end
			return false
		end)
	end
end
