-- Combattants sur leur socle de réapparition, côté serveur (issue #124) : à chacun sa colonne quand plusieurs reviennent en même
-- temps, l'annonce que lisent les autres clients, et la protection, dont le serveur seul tient l'heure (issue #93). Règles dans
-- Shared.Combat.Rebirth. Sert aux joueurs (Server.FighterSpawner) et au mannequin. Voir docs/stage-camera.md, « Réapparition ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local CombatConfig = require(ReplicatedStorage.Shared.CombatConfig)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Rebirth = require(ReplicatedStorage.Shared.Combat.Rebirth)
local RebirthConfig = require(ReplicatedStorage.Shared.RebirthConfig)
local Types = require(ReplicatedStorage.Shared.Stages.Types)

local CombatService = require(script.Parent.CombatService)

local RebirthService = {}

-- Ce qu'on retient de chaque combattant (par identifiant), gardé après son départ du socle pour la fin de sa protection. `told` : son
-- client est prévenu qu'il doit partir ; `gone` : parti pour de bon, pas seulement tenu pour parti par le temps
type Entry = { model: Model, guard: Rebirth.Guard, rank: number, told: boolean, gone: boolean }
local entries: { [string]: Entry } = {}
-- Vie perdue dont le retour est attendu, propre à chacune : oubliée ou remplacée, le retour prévu n'a plus lieu
local returning: { [string]: {} } = {}

-- Cette méthode permet de poser la protection en vigueur sur le modèle lorsqu'elle change de durée.
local function protect(entry: Entry, now: number)
	local remaining = entry.guard.protectedUntil - now
	if remaining > 0 then
		CombatService.shield(entry.model, remaining)
	end
end

-- Cette méthode permet de prévoir le retour d'un combattant lorsqu'il vient de perdre une vie : `callback` est appelé après
-- RESPAWN_DELAY, sauf si une nouvelle partie ou un départ l'a oublié entre-temps (forget).
function RebirthService.later(id: string, callback: () -> ())
	local life = {}
	returning[id] = life
	task.delay(GameConfig.RESPAWN_DELAY, function()
		if returning[id] == life then
			callback()
		end
	end)
end

-- Cette méthode permet de savoir si un combattant attend toujours son retour lorsque son personnage a fini de charger : une nouvelle
-- partie a pu commencer pendant ce temps.
function RebirthService.isReturning(id: string): boolean
	return returning[id] ~= nil
end

-- Cette méthode permet de donner un socle à un combattant lorsqu'il revient après une vie perdue : protégé tout de suite, il attend
-- que son client le pilote. Retourne la colonne de son socle.
function RebirthService.begin(id: string, model: Model, stage: Types.Stage): number
	entries[id], returning[id] = nil, nil
	local taken = {}
	for _, entry in entries do
		if not entry.guard.left then
			taken[entry.rank] = true
		end
	end
	local rank, now = Rebirth.freeRank(taken), os.clock()
	local x = Rebirth.column(stage, rank)
	local entry = { model = model, guard = Rebirth.newGuard(x, now), rank = rank, told = false, gone = false }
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
		entry.model:SetAttribute(RebirthConfig.ATTRIBUTE, Workspace:GetServerTimeNow())
		protect(entry, now)
	end
end

-- Cette méthode permet de retirer son socle à un combattant lorsque le temps est écoulé : il ne lui reste que la protection qui suit.
local function close(entry: Entry)
	if not entry.guard.left then
		local now = os.clock()
		Rebirth.leave(entry.guard, now)
		entry.model:SetAttribute(RebirthConfig.ATTRIBUTE, nil)
		protect(entry, now)
	end
end

-- Cette méthode permet de noter qu'un combattant a quitté son socle pour de bon lorsqu'il l'annonce ou qu'on l'y voit.
function RebirthService.leave(id: string)
	local entry = entries[id]
	if entry then
		entry.gone = true
		close(entry)
	end
end

-- Cette méthode permet de savoir si un combattant est encore sur son socle lorsqu'une image serveur passe : ses pieds vus en `x`,
-- `y`, et vrai s'il a lancé un coup depuis. Second retour : vrai une seule fois, quand son client doit être prévenu qu'il doit partir.
-- Le temps seul finit sa protection sans faire juger les limites : un appareil figé y est encore.
function RebirthService.check(id: string, stage: Types.Stage, x: number, y: number, acted: boolean): (boolean, boolean)
	local entry = entries[id]
	if not entry or entry.gone then
		return false, false
	elseif not entry.guard.drivenAt then
		return true, false
	elseif acted or not Rebirth.onPath(entry.guard, stage, x, y) then
		RebirthService.leave(id)
		return false, false
	end
	local now = os.clock()
	local tell = not entry.told and Rebirth.isOverdue(entry.guard, now)
	entry.told = entry.told or tell
	if Rebirth.isOver(entry.guard, now) then
		close(entry)
	end
	return true, tell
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

-- Cette méthode permet d'oublier un combattant lorsqu'il perd une vie, quitte le jeu ou commence une partie : colonne, protection en
-- cours et retour prévu.
function RebirthService.forget(id: string)
	local entry = entries[id]
	entries[id], returning[id] = nil, nil
	if entry then
		entry.model:SetAttribute(RebirthConfig.ATTRIBUTE, nil)
		local shield = entry.model:FindFirstChild(CombatConfig.SPAWN_SHIELD_NAME)
		if shield then
			shield:Destroy()
		end
	end
end

-- Un coup ou une prise appliqué chasse du socle celui que son client pilote sans protection (pris en main trop tard)
CombatService.onStruck(function(id)
	local entry = entries[id]
	if entry and entry.guard.drivenAt then
		RebirthService.leave(id)
	end
end)

return RebirthService
