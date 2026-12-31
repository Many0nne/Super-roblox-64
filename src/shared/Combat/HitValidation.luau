-- Validation par le serveur de ce qu'annonce un client, en fonctions pures : le coup existe et peut s'enchaîner,
-- la charge d'un smash a pu durer ce qu'il annonce, le coup porté tombe dans la fenêtre active de sa zone, la cible
-- est à portée plausible, le bouclier levé a de quoi l'être, la saisie attrape à portée et dans sa fenêtre (marges
-- plus serrées qu'un coup), le petit coup du maintien et l'esquive aérienne respectent leur cadence, la cible d'un
-- coup n'est pas intangible (roulade, esquive aérienne). Le déplacement restant
-- simulé par les clients (issue #7), ces contrôles sont larges : ils écartent l'impossible, pas le douteux.
-- Voir docs/combat.md, « Réseau ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CombatConfig = require(ReplicatedStorage.Shared.CombatConfig)
local Hitboxes = require(ReplicatedStorage.Shared.Combat.Hitboxes)
local Defense = require(ReplicatedStorage.Shared.Combat.Defense)
local DefenseConfig = require(ReplicatedStorage.Shared.DefenseConfig)
local DownConfig = require(ReplicatedStorage.Shared.DownConfig)
local Knockback = require(ReplicatedStorage.Shared.Combat.Knockback)
local MovementConfig = require(ReplicatedStorage.Shared.MovementConfig)
local Moves = require(ReplicatedStorage.Shared.Combat.Moves)
local Shield = require(ReplicatedStorage.Shared.Combat.Shield)
local Staleness = require(ReplicatedStorage.Shared.Combat.Staleness)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

local HitValidation = {}

-- Motifs de refus (écrits dans la console du serveur en debug)
HitValidation.Reasons = table.freeze({
	UnknownMove = "coup inconnu",
	TooEarly = "coup précédent pas terminé",
	NoMove = "aucun coup en cours",
	UnknownHitbox = "zone inconnue",
	OutOfWindow = "hors de la fenêtre active",
	OutOfRange = "cible hors de portée",
	ShieldBroken = "bouclier cassé",
	ShieldEmpty = "réserve du bouclier vide",
	ShieldStunned = "étourdi",
	ShieldBusy = "coup en cours",
	NotChargeable = "coup non chargeable",
	ChargeInvalid = "charge invalide",
	ChargeAlready = "charge déjà annoncée",
	ChargePending = "charge pas encore annoncée",
	ChargeReduced = "charge ramenée à ce que le serveur a mesuré",
	NotGrab = "pas une saisie",
	NotGrabbable = "cible déjà tenue ou qui tient",
	Intangible = "cible intangible",
	NoHold = "aucune prise en cours",
	Holding = "prise en cours",
	Held = "tenu",
	PummelTooSoon = "petit coup trop tôt",
	RollWithoutShield = "roulade hors du bouclier",
	AirDodgeTooSoon = "esquive aérienne trop tôt",
	LedgeAttackOffLedge = "attaque de remontée hors du rebord",
	Shielding = "bouclier levé",
	OnLedge = "accroché au rebord",
	Rebounding = "en recul",
	Down = "mis à terre",
	GetUpAttackStanding = "attaque de relevé sans être allongé",
})

-- Fenêtre intangible d'un combattant vue par le serveur (heures en ticks, bornes comprises)
export type Window = {
	from: number,
	to: number,
}
local Reasons = HitValidation.Reasons

-- Cette méthode permet de retenir la récupération d'atterrissage qu'un client annonce avec "end" (issue #96) : au plus
-- celle du coup, entière si l'annonce n'est pas un nombre. Toujours 0 : ce qu'obtient un joueur parfait, pas plus.
function HitValidation.landingLag(move: Types.Move, announced: unknown): number
	local lag = move.landingLag or 0
	if typeof(announced) ~= "number" or announced ~= announced then
		return lag
	end
	return math.clamp(math.floor(announced), 0, lag)
end

-- Cette méthode permet de donner le plus court arrêt sur image possible d'un coup lorsqu'on juge ce qui le suit : au plus usé, sur
-- une cible à terre.
local function shortestHitlag(hit: Types.Hit, tuning: Types.Tuning): number
	local worn = Staleness.damage(hit.damage, math.min(table.unpack(CombatConfig.STALING.factors)))
	return Knockback.hitlag(worn * DownConfig.DAMAGE_SCALE, tuning)
end

-- Cette méthode permet de donner le tick auquel un combattant est de nouveau libre lorsqu'un coup aérien s'est posé au
-- tick `landedAt` : après sa récupération, et s'il a touché (`struck`), pas avant sa frappe et son arrêt sur image.
function HitValidation.landingEnd(
	move: Types.Move,
	landedAt: number,
	landingLag: number,
	struck: boolean,
	tuning: Types.Tuning
): number
	local earliest = 1
	if struck then
		local freeze = math.huge
		for _, hitbox in move.hitboxes do
			freeze = math.min(freeze, shortestHitlag(Moves.hitOf(move, hitbox), tuning))
		end
		earliest = move.startup + 2 + freeze
	end
	return math.max(landedAt, earliest) + landingLag
end

-- Cette méthode permet de donner le tick auquel un coup aérien s'est posé lorsque son client l'annonce (`tick` du coup) :
-- un message en retard ne repousse pas la suite. `hitlag` : arrêts sur image accordés ; jamais après `elapsedTicks`.
function HitValidation.landedAt(tick: unknown, hitlag: number, elapsedTicks: number): number
	if typeof(tick) ~= "number" or tick ~= tick then
		return elapsedTicks
	end
	return math.min(tick + hitlag, elapsedTicks)
end

-- Cette méthode permet de donner le tick auquel un coup laisse son auteur libre lorsqu'on juge ce qu'il fait ensuite :
-- sa fin annoncée (`announcedEnd`, coup aérien écourté), sinon sa durée minimale.
local function freeAfter(move: Types.Move, charge: number?, announcedEnd: number?): number
	return announcedEnd or Moves.minimumInterval(move, charge)
end

-- Cette méthode permet de décider si un coup annoncé peut commencer lorsque le serveur reçoit "start" : il doit
-- exister dans le kit, et le coup précédent (son emplacement, les ticks écoulés depuis son départ, sa charge
-- retenue, `previousEnd` : sa fin annoncée s'il a été écourté, `landingEnd`) doit avoir pu se terminer. Exception :
-- un Direct tout juste parti et qui n'a rien touché (`previousStruck` faux) peut être remplacé par un smash
-- (attaque pressée juste avant l'impulsion de direction). Retourne vrai, ou faux et le motif.
function HitValidation.checkStart(
	moves: Types.MoveSet,
	moveId: unknown,
	previousId: string?,
	elapsedTicks: number,
	previousCharge: number?,
	previousStruck: boolean?,
	previousEnd: number?
): (boolean, string?)
	if typeof(moveId) ~= "string" or not moves[moveId] then
		return false, Reasons.UnknownMove
	end
	local previous = if previousId then moves[previousId] else nil
	local tolerance = CombatConfig.START_TOLERANCE_TICKS
	if
		previous
		and Moves.canUpgrade(previousId :: string, moveId)
		and not previousStruck
		and elapsedTicks < math.max(previous.startup, CombatConfig.SMASH_LATE_TICKS) + tolerance
	then
		return true, nil
	end
	if previous and elapsedTicks < freeAfter(previous, previousCharge, previousEnd) - tolerance then
		return false, Reasons.TooEarly
	end
	return true, nil
end

-- Cette méthode permet de fixer la charge d'un smash lorsque le serveur reçoit "charge" : le coup doit être
-- chargeable et sa charge pas encore annoncée (`alreadyAnnounced`). Le serveur ne croit pas le client sur parole :
-- il retient la plus petite de la charge annoncée, de celle qu'il a mesurée lui-même (`measuredTicks`, ticks écoulés
-- de "start" à "charge") augmentée de CHARGE_TOLERANCE_TICKS, et du plafond. Une charge pleine annoncée aussitôt
-- est donc ramenée à presque rien, une charge plus longue que le plafond au plafond. Retourne vrai et la charge
-- retenue (avec le motif si elle a été réduite), ou faux, 0 et le motif.
function HitValidation.checkCharge(
	move: Types.Move?,
	announced: unknown,
	measuredTicks: number,
	alreadyAnnounced: boolean
): (boolean, number, string?)
	if not move then
		return false, 0, Reasons.NoMove
	elseif not move.chargeable then
		return false, 0, Reasons.NotChargeable
	elseif alreadyAnnounced then
		return false, 0, Reasons.ChargeAlready
	elseif typeof(announced) ~= "number" or announced ~= announced or announced < 0 then
		return false, 0, Reasons.ChargeInvalid
	end
	local maximum = CombatConfig.SMASH_CHARGE_MAX_TICKS
	local claimed = math.min(math.floor(announced), maximum)
	local plausible = math.max(math.floor(measuredTicks + CombatConfig.CHARGE_TOLERANCE_TICKS), 0)
	if claimed > plausible then
		return true, plausible, Reasons.ChargeReduced
	end
	return true, claimed, nil
end

-- Cette méthode permet de donner l'élan qu'un combattant avait déjà pris à l'appui sans que le serveur l'ait vu (studs, vers son
-- regard) lorsqu'il annonce sa place avec son coup (`claimed`, issue #135) ; `startX` : où le serveur le voyait. Pas plus que ce qu'il
-- a pu parcourir en MOTION_LAG_TICKS à la vitesse que le serveur lui a lui-même vue (`speed`, studs/s) : immobile, rien.
function HitValidation.runLead(claimed: unknown, startX: number?, facing: number, speed: number): number
	if typeof(claimed) ~= "number" or claimed ~= claimed or not startX then
		return 0
	end
	local most = math.max(speed, 0) * CombatConfig.MOTION_LAG_TICKS * MovementConfig.TICK_DURATION
	return math.clamp((claimed - startX) * facing, 0, most)
end

-- Cette méthode permet de donner la part du chemin d'un attaquant que le serveur n'a pas encore vue lorsqu'il le place : l'élan d'avant
-- l'appui (`lead`, runLead) et l'avance du coup. `startX`, où il le voyait au départ du coup, `x`, où il le voit au tick `tick`
-- (charge non comprise). Rien s'il a déjà tout vu, s'il ne l'a pas vu bouger, ou s'il devrait en avoir vu davantage malgré
-- MOTION_LAG_TICKS de retard : il n'avance pas vraiment.
function HitValidation.unseenAdvance(
	move: Types.Move,
	tick: number,
	facing: number,
	startX: number?,
	x: number,
	lead: number?
): number
	local run = lead or 0
	if not startX or (not move.motion and run <= 0) then
		return 0
	end
	local seen = (x - startX) * facing
	local due = Moves.advance(move, tick - CombatConfig.MOTION_LAG_TICKS)
	if seen < due - 1e-6 or (run <= 0 and seen < CombatConfig.MOTION_SEEN_MIN) then
		return 0
	end
	return math.max(run + Moves.advance(move, tick) - seen, 0)
end

-- Place où une cible a pu être touchée, et sa boîte à ce moment-là
export type Place = { x: number, hurtbox: Types.Hurtbox }

-- Ce que le serveur n'a pas vu à temps d'un coup porté : `lead`, élan de l'attaquant avant l'appui (runLead) ; `others`, autres places et
-- boîtes que l'attaquant a pu voir de la cible (le serveur la voit en retard, et son coup a pu finir entre-temps)
export type Late = { lead: number?, others: { Place }? }

-- Cette méthode permet de décider si un coup porté est plausible lorsque le serveur reçoit "hit". `elapsedTicks` :
-- ticks écoulés depuis le départ du coup, arrêts sur image accordés déduits ; `attackerX`, `attackerY`, `targetX`,
-- `targetY` : pieds vus par le serveur ; `facing` : regard annoncé par l'attaquant au départ du coup. La zone est
-- placée de ce côté, agrandie de la marge de portée, et aussi jusqu'où l'élan et l'avance pas encore vus ont mené l'attaquant
-- (`startX`, `late.lead` : unseenAdvance) ; `late` : voir Late. `charge` : charge retenue d'un smash, qui décale sa fenêtre ;
-- nil pour un smash dont la charge n'est pas encore annoncée, qui ne peut rien toucher. `margin` : marge de portée
-- (RANGE_TOLERANCE par défaut). Retourne vrai, ou faux et le motif.
function HitValidation.checkHit(
	move: Types.Move?,
	hitboxIndex: unknown,
	elapsedTicks: number,
	facing: number,
	attackerX: number,
	attackerY: number,
	targetX: number,
	targetY: number,
	hurtbox: Types.Hurtbox,
	charge: number?,
	startX: number?,
	late: Late?,
	margin: number?
): (boolean, string?)
	if not move then
		return false, Reasons.NoMove
	end
	local hitbox = if typeof(hitboxIndex) == "number" then move.hitboxes[hitboxIndex] else nil
	if not hitbox then
		return false, Reasons.UnknownHitbox
	end
	if move.chargeable and charge == nil then
		return false, Reasons.ChargePending
	end
	local from, to = Moves.window(move, hitbox, charge)
	local tolerance = CombatConfig.WINDOW_TOLERANCE_TICKS
	if elapsedTicks < from - tolerance or elapsedTicks > to + tolerance then
		return false, Reasons.OutOfWindow
	end
	local rects = Hitboxes.hurtRects(targetX, targetY, hurtbox)
	local others: { Place }? = late and late.others
	for _, place in others or {} :: { Place } do
		for _, rect in Hitboxes.hurtRects(place.x, targetY, place.hurtbox) do
			table.insert(rects, rect)
		end
	end
	-- Une zone suit son membre : l'horloge du serveur et celle du client diffèrent, toute place de la zone dans la tolérance compte
	local first = math.max(math.ceil(elapsedTicks - tolerance), from) - (charge or 0)
	local last = math.min(math.floor(elapsedTicks + tolerance), to) - (charge or 0)
	-- De là où il voit l'attaquant à là où la suite de son chemin l'a mené
	local unseen =
		HitValidation.unseenAdvance(move, elapsedTicks - (charge or 0), facing, startX, attackerX, late and late.lead)
	for _, share in { 0, 0.5, 1 } do
		local x = attackerX + facing * unseen * share
		for tick = first, if hitbox.path then math.max(last, first) else first do
			local shape = Hitboxes.place(hitbox, x, attackerY, facing, margin or CombatConfig.RANGE_TOLERANCE, tick)
			if Hitboxes.struck(shape, rects) then
				return true, nil
			end
		end
	end
	return false, Reasons.OutOfRange
end

-- Cette méthode permet de décider si un bouclier annoncé peut être levé lorsque le serveur reçoit "shield" levé.
-- `guard` : réserve vue par le serveur, déjà avancée à l'heure `now` (ticks) ; `previousId` et `elapsedTicks` :
-- dernier coup annoncé, ticks écoulés depuis son départ, sa charge retenue et sa fin annoncée (`landingEnd`). Refusé
-- pendant l'étourdissement d'une casse ou d'une éjection reçue, réserve vide, ou coup pas encore terminé (à
-- START_TOLERANCE_TICKS près). Retourne vrai, ou faux et le motif.
function HitValidation.checkShield(
	guard: Shield.Guard,
	now: number,
	moves: Types.MoveSet,
	previousId: string?,
	elapsedTicks: number,
	previousCharge: number?,
	previousEnd: number?
): (boolean, string?)
	local tolerance = CombatConfig.START_TOLERANCE_TICKS
	if now < guard.brokenUntil - tolerance then
		return false, Reasons.ShieldBroken
	end
	if now < guard.stunnedUntil - tolerance then
		return false, Reasons.ShieldStunned
	end
	if guard.reserve <= 0 and now >= guard.brokenUntil then
		return false, Reasons.ShieldEmpty
	end
	local previous = if previousId then moves[previousId] else nil
	if previous and elapsedTicks < freeAfter(previous, previousCharge, previousEnd) - tolerance then
		return false, Reasons.ShieldBusy
	end
	return true, nil
end

-- Cette méthode permet de décider si un contre annoncé peut s'ouvrir lorsque le serveur en reçoit le départ, une fois
-- l'enchaînement accepté (checkStart) : pas pendant l'éjection d'un coup reçu ni l'étourdissement d'une casse (à
-- START_TOLERANCE_TICKS près), pas derrière un bouclier levé, pas accroché à un rebord. Retourne vrai, ou faux et le motif.
function HitValidation.checkCounter(guard: Shield.Guard, now: number, onLedge: boolean): (boolean, string?)
	local tolerance = CombatConfig.START_TOLERANCE_TICKS
	if now < guard.brokenUntil - tolerance then
		return false, Reasons.ShieldBroken
	elseif now < guard.stunnedUntil - tolerance then
		return false, Reasons.ShieldStunned
	elseif guard.up then
		return false, Reasons.Shielding
	elseif onLedge then
		return false, Reasons.OnLedge
	end
	return true, nil
end

-- Cette méthode permet de donner l'heure (ticks) à laquelle un contre a pu commencer au plus tôt lorsque le serveur
-- l'accepte : la fin possible du coup précédent, parti à `previousAt`, ou la fin de l'éjection reçue. Annoncé en avance
-- (dans la tolérance), il compte depuis là : enchaîner les annonces ne donne pas plus de temps protégé qu'en jouant. Un
-- spécial neutre changé en contre (Moves.canUpgrade) ne fait pas attendre.
function HitValidation.counterEarliest(
	guard: Shield.Guard,
	moves: Types.MoveSet,
	slot: string,
	previousId: string?,
	previousAt: number,
	previousCharge: number?,
	previousEnd: number?
): number
	local free = math.max(guard.stunnedUntil, guard.brokenUntil)
	local previous = if previousId then moves[previousId] else nil
	if not previous or Moves.canUpgrade(previousId :: string, slot) then
		return free
	end
	return math.max(free, previousAt + freeAfter(previous, previousCharge, previousEnd))
end

-- Cette méthode permet de décider si une saisie annoncée est plausible lorsque le serveur reçoit "grab" : le coup
-- en cours est la saisie, l'heure du serveur tombe dans la fenêtre de sa zone et la cible est à portée, avec des
-- marges plus serrées que pour un coup (GRAB_WINDOW_TOLERANCE_TICKS, GRAB_RANGE_TOLERANCE) : une saisie abusive
-- coûte plus cher. La zone suit la portée en vigueur (`rangeScale`). `others` : comme pour `checkHit`, mais seul le corps se saisit.
-- Mêmes arguments sinon.
-- Retourne vrai, ou faux et le motif.
function HitValidation.checkGrab(
	move: Types.Move?,
	hitboxIndex: unknown,
	elapsedTicks: number,
	facing: number,
	attackerX: number,
	attackerY: number,
	targetX: number,
	targetY: number,
	hurtbox: Types.Hurtbox,
	rangeScale: number,
	others: { Place }?
): (boolean, string?)
	if not move then
		return false, Reasons.NoMove
	elseif move.id ~= Moves.Slots.Grab then
		return false, Reasons.NotGrab
	end
	local hitbox = if typeof(hitboxIndex) == "number" then move.hitboxes[hitboxIndex] else nil
	if not hitbox then
		return false, Reasons.UnknownHitbox
	end
	local from, to = Moves.window(move, hitbox)
	local tolerance = DefenseConfig.GRAB_WINDOW_TOLERANCE_TICKS
	if elapsedTicks < from - tolerance or elapsedTicks > to + tolerance then
		return false, Reasons.OutOfWindow
	end
	local rects = Hitboxes.grabRects(targetX, targetY, hurtbox)
	for _, place in others or {} :: { Place } do
		for _, rect in Hitboxes.grabRects(place.x, targetY, place.hurtbox) do
			table.insert(rects, rect)
		end
	end
	local placed = Defense.grabHitbox(hitbox, rangeScale)
	for tick = from, if hitbox.path then to else from do
		local shape = Hitboxes.place(placed, attackerX, attackerY, facing, DefenseConfig.GRAB_RANGE_TOLERANCE, tick)
		if Hitboxes.struck(shape, rects) then
			return true, nil
		end
	end
	return false, Reasons.OutOfRange
end

-- Cette méthode permet de décider si un petit coup du maintien annoncé est plausible lorsque le serveur reçoit
-- "pummel" : une prise est en cours (`hold`), et le précédent petit coup a pu se terminer (sa durée, à
-- PUMMEL_TOLERANCE_TICKS près). Retourne vrai, ou faux et le motif.
function HitValidation.checkPummel(hold: Defense.Hold?, now: number, pummel: Types.Pummel?): (boolean, string?)
	if not hold or not pummel or hold.throwAt then
		return false, Reasons.NoHold
	end
	local duration = pummel.startup + pummel.active + pummel.recovery
	if now - hold.lastPummel < duration - DefenseConfig.PUMMEL_TOLERANCE_TICKS then
		return false, Reasons.PummelTooSoon
	end
	return true, nil
end

-- Cette méthode permet de donner l'écart minimal (ticks) entre deux esquives aériennes lorsque le serveur en reçoit
-- une : la fin de l'intangibilité de la précédente, plus sa récupération d'atterrissage. Il n'y en a qu'une par
-- passage en l'air (rendue à l'atterrissage et par un coup reçu) : en jeu, la suivante demande d'avoir touché le sol
-- et ressauté. Le serveur ne sait pas qui est au sol (issue #7) ; cet écart l'empêche d'accorder à un client modifié
-- une intangibilité quasi continue, au prix de refuser une esquive relancée très vite après un atterrissage (le
-- serveur oublie la précédente quand le combattant est touché ou saisi).
function HitValidation.airDodgeInterval(stats: Types.DodgeStats): number
	local _, to = Defense.intangibleWindow(nil, stats)
	return to + stats.airLandingLag
end

-- Cette méthode permet de décider si une esquive aérienne annoncée peut partir lorsque le serveur reçoit
-- "airdodge" : pas pendant l'éjection d'un coup reçu (`stunnedUntil`), pas avant la fin possible du dernier coup
-- (`previousId`, `elapsedTicks`, `previousCharge`, `previousEnd`, à START_TOLERANCE_TICKS près), pas plus tôt que
-- l'écart minimal après la précédente (`lastAirDodge`, heure en ticks). Retourne vrai, ou faux et le motif.
function HitValidation.checkAirDodge(
	now: number,
	stunnedUntil: number,
	lastAirDodge: number,
	stats: Types.DodgeStats,
	moves: Types.MoveSet,
	previousId: string?,
	elapsedTicks: number,
	previousCharge: number?,
	previousEnd: number?
): (boolean, string?)
	local tolerance = CombatConfig.START_TOLERANCE_TICKS
	if now < stunnedUntil - tolerance then
		return false, Reasons.ShieldStunned
	end
	local previous = if previousId then moves[previousId] else nil
	if previous and elapsedTicks < freeAfter(previous, previousCharge, previousEnd) - tolerance then
		return false, Reasons.TooEarly
	end
	if now - lastAirDodge < HitValidation.airDodgeInterval(stats) - tolerance then
		return false, Reasons.AirDodgeTooSoon
	end
	return true, nil
end

-- Cette méthode permet de donner la fenêtre intangible d'une esquive vue par le serveur lorsqu'il l'accepte :
-- `start` heure de l'annonce (ticks), `move` la roulade du kit (nil : esquive aérienne). Les ticks de l'esquive
-- comptent à partir de 1 au départ.
function HitValidation.dodgeWindow(start: number, move: Types.Move?, stats: Types.DodgeStats): Window
	local from, to = Defense.intangibleWindow(move, stats)
	return { from = start + from - 1, to = start + to }
end

-- Cette méthode permet de savoir si une cible est intangible à l'heure `now` (ticks) lorsqu'un coup ou une saisie
-- la vise : dans la fenêtre de sa dernière esquive acceptée.
function HitValidation.isIntangible(window: Window?, now: number): boolean
	return window ~= nil and now >= window.from and now <= window.to
end

return HitValidation
