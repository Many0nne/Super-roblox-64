-- Accroche au rebord en fonctions pures (issue #22) : rebords d'un stage (coins du dessus des blocs pleins),
-- détection de l'accroche, position du corps accroché et pendant chaque façon de quitter le rebord, intangibilité,
-- et ce que le serveur contrôle (accroche plausible, pieds posés). La simulation tick par tick est dans
-- Shared.Combat.Fighter ; aucun accès à workspace. Voir docs/combat.md, « Accroche au rebord ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CharacterTypes = require(ReplicatedStorage.Shared.Characters.Types)
local LedgeConfig = require(ReplicatedStorage.Shared.LedgeConfig)
local StageTypes = require(ReplicatedStorage.Shared.Stages.Types)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

type Stage = StageTypes.Stage
type Stats = CharacterTypes.MovementStats

-- Rebord : coin du dessus d'un bloc plein. `platform` : index du bloc dans stage.platforms ; `side` : -1 pour le bord
-- gauche (on y pend à gauche du bloc, tourné vers +X), 1 pour le bord droit ; `x`, `y` : le coin.
export type Ledge = {
	platform: number,
	side: number,
	x: number,
	y: number,
}

local Ledge = {}

local Kinds = LedgeConfig.Kinds
-- Tolérance (studs) des comparaisons de position, et décalage qui sonde l'extérieur d'un coin
local EPSILON = 1e-6
local PROBE = 0.05

-- Rebords déjà calculés, par table de stage
local cache: { [Stage]: { Ledge } } = setmetatable({}, { __mode = "k" }) :: any

-- Cette méthode permet de savoir si un point est à l'intérieur d'un bloc plein autre que `except` lorsque l'on
-- vérifie qu'un coin est dégagé (un bloc collé contre lui ou posé dessus n'en fait pas un rebord).
local function insideSolid(stage: Stage, except: number, x: number, y: number): boolean
	for index, platform in stage.platforms do
		local rect = platform.rect
		if
			index ~= except
			and not platform.passThrough
			and x > rect.left
			and x < rect.right
			and y > rect.bottom
			and y < rect.top
		then
			return true
		end
	end
	return false
end

-- Cette méthode permet de lister les rebords d'un stage lorsqu'un combattant en cherche un : les deux coins du
-- dessus de chaque bloc plein, sauf ceux qu'un autre bloc plein recouvre. Les plateformes traversables n'en ont pas.
function Ledge.list(stage: Stage): { Ledge }
	local cached = cache[stage]
	if cached then
		return cached
	end
	local ledges = {}
	for index, platform in stage.platforms do
		if not platform.passThrough then
			local rect = platform.rect
			for _, side in { -1, 1 } do
				local x = if side < 0 then rect.left else rect.right
				local y = rect.top
				local blockedBeside = insideSolid(stage, index, x + side * PROBE, y - PROBE)
				local blockedAbove = insideSolid(stage, index, x - side * PROBE, y + PROBE)
				if not blockedBeside and not blockedAbove then
					table.insert(ledges, table.freeze({ platform = index, side = side, x = x, y = y }))
				end
			end
		end
	end
	table.freeze(ledges)
	cache[stage] = ledges
	return ledges
end

-- Cette méthode permet de retrouver un rebord par son bloc et son côté lorsqu'un combattant accroché avance d'un
-- tick ou que le serveur reçoit une annonce ; nil s'il n'existe pas.
function Ledge.get(stage: Stage, platform: unknown, side: unknown): Ledge?
	for _, ledge in Ledge.list(stage) do
		if ledge.platform == platform and ledge.side == side then
			return ledge
		end
	end
	return nil
end

-- Cette méthode permet de nommer un rebord lorsque le serveur retient qui l'occupe (un seul combattant par rebord).
function Ledge.key(ledge: Ledge): string
	return ledge.platform .. ":" .. ledge.side
end

-- Cette méthode permet de donner la position des pieds d'un combattant accroché lorsqu'il saisit le rebord : collé
-- au côté du bloc, la tête dépassant du dessus de HANG_HEAD_ABOVE.
function Ledge.hangPosition(ledge: Ledge, stats: Stats): (number, number)
	return ledge.x + ledge.side * stats.bodyHalfWidth, ledge.y - stats.bodyHeight + LedgeConfig.HANG_HEAD_ABOVE
end

-- Cette méthode permet de trouver le rebord qu'attrape un combattant en chute lorsque ses pieds sont en `x`, `y` :
-- le plus proche dont la position d'accroche est à portée (vers l'extérieur, au-dessus, en dessous), hors des rebords
-- tenus par un autre combattant (`blocked` : Ledge.key -> vrai ; un seul combattant par rebord, il passe à côté).
-- Les conditions d'état (chute, bas tenu, délai avant de se raccrocher) sont vérifiées par Fighter. Retourne le
-- rebord, ou nil.
function Ledge.detect(
	stage: Stage,
	x: number,
	y: number,
	stats: Stats,
	ledgeStats: Types.LedgeStats,
	blocked: { [string]: boolean }?
): Ledge?
	local best: Ledge? = nil
	local bestDistance = math.huge
	for _, ledge in Ledge.list(stage) do
		if blocked and blocked[Ledge.key(ledge)] then
			continue
		end
		local hangX, hangY = Ledge.hangPosition(ledge, stats)
		local out = (x - hangX) * ledge.side
		local dy = y - hangY
		if
			out >= -stats.bodyHalfWidth - EPSILON
			and out <= ledgeStats.reachOut + EPSILON
			and dy >= -ledgeStats.reachBelow - EPSILON
			and dy <= ledgeStats.reachAbove + EPSILON
		then
			local distance = math.abs(out) + math.abs(dy)
			if distance < bestDistance then
				best, bestDistance = ledge, distance
			end
		end
	end
	return best
end

-- Cette méthode permet de donner les ticks intangibles d'une accroche lorsqu'elle se fait : `grabs` compte les
-- accroches depuis le dernier passage au sol ou le dernier coup reçu, celle-ci comprise ; chacune retire
-- `hangIntangibleStep` ticks, sans descendre sous zéro.
function Ledge.hangIntangible(grabs: number, ledgeStats: Types.LedgeStats): number
	return math.max(ledgeStats.hangIntangible - (math.max(grabs, 1) - 1) * ledgeStats.hangIntangibleStep, 0)
end

-- Cette méthode permet de donner la durée (ticks) d'une façon de quitter le rebord lorsqu'elle commence : remontée,
-- roulade, remontée de l'attaque (le coup du kit suit), ou saut (le temps de se hisser) ; 0 pour un lâcher.
function Ledge.actionTicks(kind: string, ledgeStats: Types.LedgeStats): number
	if kind == Kinds.Climb then
		return ledgeStats.climbTicks
	elseif kind == Kinds.Roll then
		return ledgeStats.rollTicks
	elseif kind == Kinds.Attack then
		return ledgeStats.attackClimbTicks
	elseif kind == Kinds.Jump then
		return LedgeConfig.JUMP_TICKS
	end
	return 0
end

-- Cette méthode permet de donner les ticks intangibles d'une façon de quitter le rebord, comptés depuis son début,
-- lorsqu'elle commence (accroche comprise : `grabs`) ; 0 pour un lâcher.
function Ledge.intangibleTicks(kind: string, ledgeStats: Types.LedgeStats, grabs: number?): number
	if kind == Kinds.Hang then
		return Ledge.hangIntangible(grabs or 1, ledgeStats)
	elseif kind == Kinds.Climb then
		return ledgeStats.climbIntangible
	elseif kind == Kinds.Roll then
		return ledgeStats.rollIntangible
	elseif kind == Kinds.Attack then
		return ledgeStats.attackIntangible
	elseif kind == Kinds.Jump then
		return LedgeConfig.JUMP_INTANGIBLE
	end
	return 0
end

-- Cette méthode permet de donner où finit une façon de quitter le rebord par le haut, pieds sur le dessus du bloc :
-- à STAND_INSET du bord (remontée, attaque), à `rollDistance` pour la roulade, sans sortir de l'autre côté du bloc.
function Ledge.standX(ledge: Ledge, kind: string, stage: Stage, stats: Stats, ledgeStats: Types.LedgeStats): number
	local inset = if kind == Kinds.Roll then ledgeStats.rollDistance else LedgeConfig.STAND_INSET
	local rect = stage.platforms[ledge.platform].rect
	local x = ledge.x - ledge.side * inset
	return math.clamp(x, rect.left + stats.bodyHalfWidth, rect.right - stats.bodyHalfWidth)
end

-- Cette méthode permet de donner la position des pieds au tick `tick` (1 = premier) d'une façon de quitter le rebord
-- lorsqu'elle se déroule : on monte le long du bord jusqu'au dessus du bloc, puis on avance sur le stage (remontée,
-- attaque, roulade) ; pour un saut on se hisse seulement jusqu'au dessus avant l'impulsion.
function Ledge.actionPosition(
	ledge: Ledge,
	kind: string,
	tick: number,
	stage: Stage,
	stats: Stats,
	ledgeStats: Types.LedgeStats
): (number, number)
	local hangX, hangY = Ledge.hangPosition(ledge, stats)
	local duration = math.max(Ledge.actionTicks(kind, ledgeStats), 1)
	local share = if kind == Kinds.Jump
		then 1
		elseif kind == Kinds.Roll then LedgeConfig.ROLL_RISE_SHARE
		else LedgeConfig.CLIMB_RISE_SHARE
	local rise = math.clamp(math.floor(duration * share + 0.5), 1, duration)
	local t = math.clamp(tick, 0, duration)
	if t <= rise then
		return hangX, hangY + (ledge.y - hangY) * t / rise
	end
	local standX = Ledge.standX(ledge, kind, stage, stats, ledgeStats)
	return hangX + (standX - hangX) * (t - rise) / (duration - rise), ledge.y
end

-- Cette méthode permet de savoir si des pieds vus par le serveur sont posés sur un bloc lorsqu'il suit le compte des
-- accroches d'un joueur (remis à zéro au sol) : à GROUND_TOLERANCE près du dessus, le corps au-dessus du bloc.
function Ledge.isGrounded(stage: Stage, x: number, y: number, stats: Stats): boolean
	for _, platform in stage.platforms do
		local rect = platform.rect
		if
			math.abs(y - rect.top) <= LedgeConfig.GROUND_TOLERANCE
			and x + stats.bodyHalfWidth >= rect.left
			and x - stats.bodyHalfWidth <= rect.right
		then
			return true
		end
	end
	return false
end

-- Cette méthode permet de décider si une accroche annoncée est plausible lorsque le serveur la reçoit : le rebord
-- existe, et les pieds vus par le serveur sont à GRAB_TOLERANCE de sa position d'accroche (la réplication a du
-- retard). Retourne le rebord, ou nil et le motif.
function Ledge.checkGrab(
	stage: Stage,
	platform: unknown,
	side: unknown,
	x: number,
	y: number,
	stats: Stats
): (Ledge?, string?)
	local ledge = Ledge.get(stage, platform, side)
	if not ledge then
		return nil, "rebord inconnu"
	end
	local hangX, hangY = Ledge.hangPosition(ledge, stats)
	if math.abs(x - hangX) > LedgeConfig.GRAB_TOLERANCE or math.abs(y - hangY) > LedgeConfig.GRAB_TOLERANCE then
		return nil, "trop loin du rebord"
	end
	return ledge, nil
end

return Ledge
