-- Combattants sur leur socle de réapparition, côté serveur (issue #124) : à chacun sa colonne quand plusieurs reviennent en même
-- temps, l'annonce que lisent les autres clients, et la protection, dont le serveur seul tient l'heure (issue #93). Règles dans
-- Shared.Combat.Rebirth. Sert aux joueurs (Server.FighterSpawner) et au mannequin. Voir docs/stage-camera.md, « Réapparition ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Rebirth = require(ReplicatedStorage.Shared.Combat.Rebirth)
local RebirthConfig = require(ReplicatedStorage.Shared.RebirthConfig)
local Types = require(ReplicatedStorage.Shared.Stages.Types)

local CombatService = require(script.Parent.CombatService)

local RebirthService = {}

-- Ce qu'on retient de chaque combattant (par identifiant), gardé après son départ du socle pour la fin de sa protection
type Entry = { model: Model, guard: Rebirth.Guard, rank: number }
local entries: { [string]: Entry } = {}

-- Cette méthode permet de poser la protection en vigueur sur le modèle lorsqu'elle change de durée.
local function protect(entry: Entry, now: number)
	local remaining = entry.guard.protectedUntil - now
	if remaining > 0 then
		CombatService.shield(entry.model, remaining)
	end
end

-- Cette méthode permet de donner un socle à un combattant lorsqu'il revient après une vie perdue : protégé tout de suite, il attend
-- que son client le pilote. Retourne la colonne de son socle.
function RebirthService.begin(id: string, model: Model, stage: Types.Stage): number
	entries[id] = nil
	local taken = {}
	for _, entry in entries do
		if not entry.guard.left then
			taken[entry.rank] = true
		end
	end
	local rank, now = Rebirth.freeRank(taken), os.clock()
	local x = Rebirth.column(stage, rank)
	local entry = { model = model, guard = Rebirth.newGuard(x, now), rank = rank }
	entries[id] = entry
	model:SetAttribute(RebirthConfig.ATTRIBUTE, RebirthConfig.WAITING)
	protect(entry, now)
	return x
end

-- Cette méthode permet de faire partir le socle lorsque le client du combattant le pilote (ou que le serveur le simule).
function RebirthService.drive(id: string)
	local entry = entries[id]
	if entry and not entry.guard.left and not entry.guard.drivenAt then
		local now = os.clock()
		Rebirth.drive(entry.guard, now)
		entry.model:SetAttribute(RebirthConfig.ATTRIBUTE, RebirthConfig.MOVING)
		protect(entry, now)
	end
end

-- Cette méthode permet de retirer son socle à un combattant lorsqu'il le quitte : il ne lui reste que la protection qui suit.
function RebirthService.leave(id: string)
	local entry = entries[id]
	if entry and not entry.guard.left then
		local now = os.clock()
		Rebirth.leave(entry.guard, now)
		entry.model:SetAttribute(RebirthConfig.ATTRIBUTE, nil)
		protect(entry, now)
	end
end

-- Cette méthode permet de savoir si un combattant est encore sur son socle lorsqu'une image serveur passe : ses pieds vus en `x`,
-- `y`, et vrai s'il a lancé un coup depuis. Parti sans l'annoncer, il perd son socle ici.
function RebirthService.check(id: string, stage: Types.Stage, x: number, y: number, acted: boolean): boolean
	local entry = entries[id]
	if not entry or entry.guard.left then
		return false
	elseif Rebirth.hasLeft(entry.guard, stage, os.clock(), x, y, acted) then
		RebirthService.leave(id)
		return false
	end
	return true
end

-- Cette méthode permet de donner l'heure (os.clock) où un combattant a pris son socle en main lorsqu'on cherche s'il a agi depuis.
function RebirthService.drivenAt(id: string): number
	local entry = entries[id]
	return entry and entry.guard.drivenAt or math.huge
end

-- Cette méthode permet de donner ce qui reste de protection à un combattant (secondes) lorsqu'il change de personnage.
function RebirthService.remaining(id: string): number
	local entry = entries[id]
	return if entry then math.max(entry.guard.protectedUntil - os.clock(), 0) else 0
end

-- Cette méthode permet d'oublier un combattant lorsqu'il perd une vie, quitte le jeu ou commence une partie : sa colonne se libère.
function RebirthService.forget(id: string)
	entries[id] = nil
end

return RebirthService
