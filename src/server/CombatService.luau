-- Combat côté serveur : reçoit les coups, les boucliers, les saisies et les esquives annoncés par les clients, les
-- valide (Shared.Combat.HitValidation), puis calcule les dégâts et l'éjection, ou le coup bloqué, qu'il fait
-- appliquer à la cible. Il arbitre aussi les prises (Shared.Combat.Defense) : saisie acceptée, durée du maintien,
-- matraquage, petits coups, projection, libération, y compris quand un tiers frappe l'un des deux. Il tient aussi
-- les rebords (issue #22) : un seul combattant par rebord (tant qu'il est tenu, un autre ne peut pas s'y accrocher),
-- intangibilité de l'accroche et des façons de le quitter. Spéciaux (issue #29) : il retient les objets lancés (le
-- trajet de chacun, rejoué pour juger une explosion annoncée par le lanceur) et applique leurs explosions de zone,
-- au lanceur compris quand elles le touchent. Contre (issue #75) : il tient la fenêtre de chacun, juge qu'un coup est
-- contré et arme la riposte ; le client n'annonce que le départ du contre. Attaques qui se croisent (issue #97) : il les
-- détecte et les juge seul (Shared.Combat.Clash), avant les coups portés, et envoie leur recul. Usure des coups (issue
-- #104) : il tient la file des derniers coups portés de chacun et réduit les dégâts d'un coup répété. Le serveur est la
-- référence des pourcentages, de la réserve des boucliers, des prises, des fenêtres intangibles et de l'éjection appliquée ;
-- le déplacement reste simulé par chaque client (issue #7). Voir docs/combat.md.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local CharacterTypes = require(ReplicatedStorage.Shared.Characters.Types)
local Clash = require(ReplicatedStorage.Shared.Combat.Clash)
local CombatConfig = require(ReplicatedStorage.Shared.CombatConfig)
local CombatTuning = require(ReplicatedStorage.Shared.CombatTuning)
local Counter = require(ReplicatedStorage.Shared.Combat.Counter)
local DebugConfig = require(ReplicatedStorage.Shared.DebugConfig)
local Defense = require(ReplicatedStorage.Shared.Combat.Defense)
local DefenseConfig = require(ReplicatedStorage.Shared.DefenseConfig)
local DownConfig = require(ReplicatedStorage.Shared.DownConfig)
local Downed = require(ReplicatedStorage.Shared.Combat.Downed)
local EffectEvents = require(ReplicatedStorage.Shared.EffectEvents)
local Ejection = require(ReplicatedStorage.Shared.Combat.Ejection)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local HitValidation = require(ReplicatedStorage.Shared.Combat.HitValidation)
local Explosion = require(ReplicatedStorage.Shared.Combat.Explosion)
local Hitboxes = require(ReplicatedStorage.Shared.Combat.Hitboxes)
local Hurtbox = require(ReplicatedStorage.Shared.Combat.Hurtbox)
local Knockback = require(ReplicatedStorage.Shared.Combat.Knockback)
local Ledge = require(ReplicatedStorage.Shared.Combat.Ledge)
local LedgeConfig = require(ReplicatedStorage.Shared.LedgeConfig)
local MovementConfig = require(ReplicatedStorage.Shared.MovementConfig)
local Moves = require(ReplicatedStorage.Shared.Combat.Moves)
local QuakeConfig = require(ReplicatedStorage.Shared.QuakeConfig)
local Projectile = require(ReplicatedStorage.Shared.Combat.Projectile)
local Shield = require(ReplicatedStorage.Shared.Combat.Shield)
local ShieldConfig = require(ReplicatedStorage.Shared.ShieldConfig)
local Special = require(ReplicatedStorage.Shared.Combat.Special)
local SpecialConfig = require(ReplicatedStorage.Shared.SpecialConfig)
local Staleness = require(ReplicatedStorage.Shared.Combat.Staleness)
local StageGeometry = require(ReplicatedStorage.Shared.StageGeometry)
local StageTypes = require(ReplicatedStorage.Shared.Stages.Types)
local StruckLook = require(ReplicatedStorage.Shared.Combat.StruckLook)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

local EffectsService = require(script.Parent.EffectsService)
local MatchService = require(script.Parent.MatchService)

local CombatService = {}

-- Combattant connu du combat. `model` : son modèle s'il est en jeu ; `position` : ses pieds vus par le serveur ;
-- `launch` : applique une éjection (envoi au client du joueur, ou simulation du serveur pour le mannequin), avec
-- une phrase qui dit quel coup pour la sonde ; `block` : applique un coup bloqué par son bouclier ; `grabbed` : le
-- fait tenir (pieds en x, y, regard, durée maximale en ticks) ; `release` : finit sa prise sans projection
-- (poussée en studs/s, ticks sans contrôle) ; `ledgeRefused` : lui fait lâcher le rebord (bloc, côté) auquel il
-- s'est accroché alors qu'un autre le tenait déjà ; `countered` : lance la riposte de son contre (emplacement, regard,
-- dégâts à rendre, arrêt sur image). `guard` (combattant simulé par le serveur) : son bouclier est-il
-- levé, et sa réserve ; `intangible` (idem) : est-il intangible ; `countering` (idem) : emplacement du contre dont la
-- fenêtre est ouverte, ou nil ; `swing` et `flying` (idem) : son attaque en cours et ses objets en vol. Sans eux, le serveur
-- suit bouclier, esquives, rebord, contre, attaque et objets d'après les annonces du client. `rebound` : son attaque est
-- annulée par celle d'un adversaire (nil : par un objet) ; `objectCancelled` : son objet l'est (emplacement, âge en ticks).
-- `hurtbox` (combattant simulé par le serveur) : sa boîte, coup en cours compris ; `ping` (joueur) : son aller-retour, en secondes.
export type Combatant = {
	id: string,
	name: string,
	character: CharacterTypes.Character,
	model: () -> Model?,
	position: () -> (number, number),
	launch: (Types.Launch, string) -> (),
	block: (Types.Block) -> (),
	grabbed: (number, number, number, number) -> (),
	release: (number, number) -> (),
	ledgeRefused: (number, number) -> (),
	countered: (string, number, number, number) -> (),
	rebound: (Combatant?, Types.Rebound) -> (),
	objectCancelled: (string, number) -> (),
	swing: (() -> Clash.Swing?)?,
	flying: (() -> { Flying })?,
	guard: (() -> (boolean, number))?,
	intangible: (() -> boolean)?,
	countering: (() -> string?)?,
	hurtbox: (() -> Types.Hurtbox)?,
	ping: (() -> number)?,
}

-- Objet en vol, emplacement du coup qui l'a lancé et son exécution (usure figée au lancement)
export type Flying = { p: Projectile.State, slot: string, use: Staleness.Use }

-- Coup en cours ou dernier coup d'un joueur : emplacement, regard annoncé, heure de départ, arrêts sur image
-- accordés (ticks), cibles déjà touchées (et par quels groupes de zones : coups multiples), et charge retenue d'un
-- smash (nil tant qu'elle n'est pas annoncée). `riposte` : dégâts à rendre, si le coup est la riposte d'un contre (c'est
-- le serveur qui la lance). `fromTick` : départ du coup en ticks, au plus tôt à la fin possible du précédent ; un contre
-- annoncé en avance, dans la tolérance, compte depuis là, et le suivant aussi. `freeAt` : coup aérien écourté, ticks
-- depuis son départ jusqu'à la fin de sa récupération (HitValidation.landingEnd) ; il ne touche plus.
-- `over` : interrompu, il ne croise plus aucune
-- attaque ; `heldTick` : ticks écoulés au dernier arrêt sur image, en dessous desquels il ne redescend pas ; `frozenTill` :
-- fin de cet arrêt (ticks) ; `lead` : retard de l'annonce de son départ (ticks), pour les croisements seulement. `use` : son
-- exécution, pour l'usure (issue #104). `startX` : où le serveur le voyait au départ, `claimedX` : où il dit qu'il était (issue
-- #135), `runLead` : l'élan qu'il lui accorde (leadAt) ; `prone` : attaque de relevé partie du ventre ; `overTick` : tick où il a été interrompu ;
-- `refused` : groupes d'un coup multiple dont un coup refusé a déjà compté sa pause ; `thrown` : sa
-- projection est partie, avec qui, et jusqu'à quelle heure un coup du corps qui tournait peut encore arriver.
type Attack = {
	moveId: string,
	use: Staleness.Use,
	facing: number,
	startedAt: number,
	startX: number?,
	runLead: number?,
	prone: boolean?,
	hitlag: number,
	struck: { [string]: { [number]: boolean } },
	charge: number?,
	riposte: number?,
	fromTick: number,
	over: boolean?,
	overTick: number?,
	heldTick: number?,
	frozenTill: number?,
	lead: number?,
	freeAt: number?,
	refused: { [number]: boolean }?,
	thrown: { targetId: string, till: number }?,
}

-- Objet lancé par un combattant, vu par le serveur (issue #29) : emplacement du coup qui l'a lancé, heure de son
-- départ (ticks), pieds du lanceur au départ du coup et son regard, définition au réglage en vigueur ; `consumed` :
-- il a déjà explosé, ou une attaque l'a annulé ; `flight` : son vol depuis là où le lanceur était quand il est parti ; `use` :
-- l'exécution du coup qui l'a lancé.
type ThrownObject = {
	slot: string,
	use: Staleness.Use,
	spawnAt: number,
	x: number,
	y: number,
	facing: number,
	def: Types.ProjectileDef,
	consumed: boolean,
	flight: Projectile.State?,
}

local combatants: { [string]: Combatant } = {}
local attacks: { [Player]: Attack } = {}
-- Bouclier de chaque combattant tenu par un client, vu par le serveur, et le modèle auquel il se rapporte (un
-- nouveau personnage repart d'une réserve pleine)
local guards: { [string]: { guard: Shield.Guard, model: Model? } } = {}
local playerIds: { [Player]: string } = {}
-- Prises en cours, par teneur, et teneur de chaque combattant tenu
local holds: { [string]: Defense.Hold } = {}
local heldBy: { [string]: string } = {}
-- Dernière fenêtre intangible acceptée (roulade, esquive aérienne) et heure de la dernière esquive aérienne (ticks)
-- de chaque combattant tenu par un client
local dodges: { [string]: HitValidation.Window } = {}
local lastAirDodge: { [string]: number } = {}
-- Fenêtre du contre en cours de chaque combattant tenu par un client
local counters: { [string]: Counter.Window } = {}
-- Places récentes de chaque combattant vues par le serveur (ticks, studs), et sa vitesse sur les SEEN_SPEED_TICKS précédents (studs/s) :
-- disent s'il courait avant son appui (issue #135)
type Trail = { at: number, x: number, speed: number }
local trails: { [string]: { Trail } } = {}
-- Dernier coup encaissé par chaque combattant, tant qu'un départ parti avant peut encore arriver (issue #135) : son auteur,
-- l'attaque telle qu'elle était, quand (ticks), sa pause, et de quoi le reprendre
type Taken = {
	attacker: Combatant,
	use: number,
	swing: Clash.Swing,
	at: number,
	hitlag: number,
	undo: () -> boolean,
}
local taken: { [string]: Taken } = {}
-- Fin du recul (ticks) de chaque combattant dont l'attaque vient d'être annulée (issue #97)
local rebounds: { [string]: number } = {}
-- Casses en cours (issue #146) : dernier temps annoncé, et s'il tombe sur le ventre
local breaks: { [string]: { kind: string?, prone: boolean } } = {}
-- Rebords (issue #22) : occupant de chaque rebord (Ledge.key), rebord tenu par chaque combattant, accroches depuis
-- son dernier passage au sol ou dernier coup reçu (vu par le serveur), fenêtre intangible de l'accroche ou de la
-- façon de le quitter, et heure (ticks) de la dernière attaque de remontée annoncée
local ledgeOccupants: { [string]: string } = {}
local ledgeHeld: { [string]: string } = {}
local ledgeGrabs: { [string]: number } = {}
local ledgeWindows: { [string]: HitValidation.Window } = {}
local ledgeAttackAt: { [string]: number } = {}
-- Mis à terre (issue #103) : ce que le serveur retient de chaque combattant depuis le coup qui l'a envoyé en l'air, le modèle auquel
-- il se rapporte, et la fenêtre intangible de son relevé ou de son rattrapage
local downs: { [string]: { record: Downed.Record, model: Model? } } = {}
local downWindows: { [string]: HitValidation.Window } = {}
-- Annonces au sol que le serveur ne peut pas encore accepter, dans l'ordre d'arrivée (il voit le corps en retard)
local downQueues: { [string]: { { kind: unknown, prone: boolean } } } = {}
-- Usure des coups (issue #104) : derniers coups portés de chaque combattant, et numéro de la dernière exécution
local histories: { [string]: Staleness.History } = {}
local useCount = 0
-- Combattants dont la vie en cours est entamée : un coup ou une prise, donné ou reçu (issue #83)
local engaged: { [string]: boolean } = {}
-- Spéciaux (issue #29) : objets lancés par chaque combattant
local thrown: { [string]: { ThrownObject } } = {}
local currentStage: StageTypes.Stage? = nil
-- Numéro des annonces (coup, étourdissement) écrites sur les modèles : il change à chaque annonce
local stamp = 0
local remote: RemoteEvent? = nil

-- Cette méthode permet d'écrire une ligne dans la console du serveur lorsque la sonde de combat est active (debug
-- Studio) : coups validés et refusés.
local function probe(message: string)
	if RunService:IsStudio() and Workspace:GetAttribute(DebugConfig.COMBAT_PROBE_ATTRIBUTE) == true then
		print("[combat] " .. message)
	end
end

-- Cette méthode permet d'annoncer sur le modèle d'un combattant un coup ou un étourdissement lorsqu'il commence :
-- les autres clients jouent la pose correspondante.
local function announce(model: Model?, attribute: string, value: string | number)
	if model then
		stamp += 1
		model:SetAttribute(attribute, stamp .. ":" .. tostring(value))
	end
end

-- Cette méthode permet d'annoncer l'arrêt sur image d'un combattant lorsqu'il porte ou reçoit un coup (`ticks`) : les autres
-- clients figent son dessin autant que lui. Pour une cible, à annoncer avant son étourdissement, qui le compte.
local function announceFreeze(model: Model?, ticks: number)
	announce(model, CombatConfig.FREEZE_ATTRIBUTE, math.floor(ticks))
end

-- Cette méthode permet de savoir si un combattant peut donner ou recevoir un coup : en jeu (tag Fighter), encore
-- dans la partie ; retourne son modèle, ou nil.
local function modelInPlay(combatant: Combatant): Model?
	local model = combatant.model()
	if model and CollectionService:HasTag(model, GameConfig.FIGHTER_TAG) and MatchService.isActive(combatant.id) then
		return model
	end
	return nil
end

-- Cette méthode permet de retrouver le combattant auquel appartient un modèle lorsqu'un client désigne sa cible.
local function combatantOf(model: unknown): Combatant?
	if typeof(model) ~= "Instance" then
		return nil
	end
	for _, combatant in combatants do
		if combatant.model() == model then
			return combatant
		end
	end
	return nil
end

-- Cette méthode permet de donner l'heure du serveur en ticks lorsqu'on fait avancer une réserve de bouclier.
local function nowTicks(): number
	return os.clock() * MovementConfig.TICK_RATE
end

-- Cette méthode permet de lire la garde d'un combattant tenu par un client, avancée à maintenant, lorsqu'une annonce, un coup ou une
-- image le concerne ; elle repart pleine pour un nouveau personnage.
local function guardOf(combatant: Combatant, tuning: Types.Tuning): Shield.Guard
	local model = combatant.model()
	local entry = guards[combatant.id]
	local now = nowTicks()
	if not entry or entry.model ~= model then
		entry = { guard = Shield.newGuard(tuning.shield, now), model = model }
		guards[combatant.id] = entry
	end
	entry.guard = Shield.advance(entry.guard, now, tuning.shield)
	return entry.guard
end

-- Cette méthode permet de donner le kit à consulter pour le dernier coup d'un joueur lorsque le serveur juge ce qui le
-- suit ou ce qu'il touche : pendant une riposte, l'emplacement du contre est celui de la riposte.
local function kitOf(combatant: Combatant, attack: Attack?): Types.MoveSet
	local moves = combatant.character.moves
	return if attack then Counter.kitDuring(moves, attack.moveId, attack.riposte ~= nil) else moves
end

-- Cette méthode permet d'ouvrir une nouvelle exécution d'un coup (`slot`) lorsque le serveur en accepte le départ. Le numéro
-- vient de lui : un client ne peut ni le choisir ni le garder d'un coup à l'autre.
function CombatService.newUse(id: string, slot: string): Staleness.Use
	local history = histories[id]
	if not history then
		history = { queue = {} }
		histories[id] = history
	end
	useCount += 1
	return { slot = slot, number = useCount, history = history }
end

-- Cette méthode permet de donner l'usure d'une exécution lorsqu'on calcule ses dégâts : celle qui a été figée, sinon celle
-- que la file donnerait maintenant.
function CombatService.factorOf(use: Staleness.Use): number
	return use.factor or Staleness.factor(use.history.queue, use.slot, use.number)
end

-- Cette méthode permet de figer l'usure d'une exécution lorsque sa zone de frappe apparaît ou que son objet part ; sans effet
-- ensuite. Tout ce qu'elle touche prend donc le même facteur.
function CombatService.freezeUse(use: Staleness.Use): number
	local factor = CombatService.factorOf(use)
	use.factor = factor
	return factor
end

-- Cette méthode permet de retenir un coup dans la file de son auteur lorsqu'il a infligé des dégâts à un adversaire.
local function recordUse(use: Staleness.Use)
	local history = use.history
	history.queue = Staleness.push(history.queue, use.slot, use.number)
end

-- Cette méthode permet de donner un personnage à un combattant lorsqu'il apparaît ou en change : un autre personnage a
-- d'autres coups, sa file repart vide.
function CombatService.setCharacter(combatant: Combatant, character: CharacterTypes.Character)
	if combatant.character ~= character then
		combatant.character = character
		histories[combatant.id] = nil
	end
end

-- Cette méthode permet de donner le contre qui encaisserait un coup maintenant (`now`, ticks) lorsqu'on vise un
-- combattant : d'après sa simulation s'il est simulé par le serveur, sinon d'après la fenêtre acceptée. Nil sinon.
local function openCounter(target: Combatant, now: number): string?
	if target.countering then
		return target.countering()
	end
	local window = counters[target.id]
	return if window and Counter.isOpen(window, now, target.model()) then window.slot else nil
end

-- Cette méthode permet de savoir si un combattant est intangible maintenant (`now`, ticks) lorsqu'un coup ou une
-- saisie le vise : d'après sa simulation s'il est simulé par le serveur, sinon d'après sa dernière esquive acceptée.
local function isIntangible(combatant: Combatant, now: number): boolean
	if combatant.intangible then
		return combatant.intangible()
	end
	local entry = guards[combatant.id]
	if entry and entry.model == combatant.model() and Shield.isShattering(entry.guard, now) then
		return true
	end
	return HitValidation.isIntangible(dodges[combatant.id], now)
		or HitValidation.isIntangible(ledgeWindows[combatant.id], now)
		or HitValidation.isIntangible(downWindows[combatant.id], now)
end

-- Cette méthode permet de lire ce que le serveur retient d'un combattant mis à terre lorsqu'il le juge ; rien s'il est debout, ou
-- réapparu depuis.
local function downOf(combatant: Combatant): Downed.Record?
	local entry = downs[combatant.id]
	return if entry and entry.model == combatant.model() then entry.record else nil
end

-- Cette méthode permet de lire le regard d'un modèle vu par le serveur lorsqu'il juge ce qui le touche : 1 vers +X, -1 sinon.
local function facingOf(model: Model): number
	return if model:GetPivot().LookVector.X < 0 then -1 else 1
end

-- Cette méthode permet de retenir et d'annoncer la situation au sol d'un combattant lorsqu'elle change (`record` nil : il n'est
-- plus mis à terre). Les autres clients jouent le geste.
local function setDown(combatant: Combatant, record: Downed.Record?)
	local model = combatant.model()
	downQueues[combatant.id] = nil
	if record then
		downs[combatant.id] = { record = record, model = model }
	else
		downs[combatant.id] = nil
	end
	if not model then
		return
	elseif record then
		stamp += 1
		model:SetAttribute(
			DownConfig.ATTRIBUTE,
			string.format("%d:%s:%d", stamp, record.kind, if record.prone then 1 else 0)
		)
	elseif model:GetAttribute(DownConfig.ATTRIBUTE) then
		model:SetAttribute(DownConfig.ATTRIBUTE, "")
	end
end

-- Cette méthode permet de mettre à terre (ou de remettre debout) un combattant lorsque le serveur lui applique une éjection : assez
-- forte, il culbutera jusqu'au sol. À annoncer avant l'étourdissement, dont elle dit la force.
local function knockDown(target: Combatant, launch: Types.Launch)
	downWindows[target.id] = nil
	setDown(target, if Ejection.knocksDown(launch.impulse) then Downed.newRecord(nowTicks(), launch) else nil)
end

-- Cette méthode permet d'annoncer l'étourdissement d'un combattant lorsque le serveur lui applique une éjection : sa durée, arrêt sur
-- image compris, et le regard qu'elle lui donne. À annoncer après l'arrêt sur image et la mise à terre.
local function announceStun(model: Model?, launch: Types.Launch)
	local facing = StruckLook.facing(launch.impulse.direction)
	announce(model, CombatConfig.STUN_ATTRIBUTE, StruckLook.announcement(launch.hitlag + launch.hitstun, facing))
end

-- Cette méthode permet de retrouver le joueur qui tient un combattant et son dernier coup lorsque le serveur le juge ; nil
-- pour un combattant simulé par le serveur.
local function attackOf(id: string): (Player?, Attack?)
	for player, playerId in playerIds do
		if playerId == id then
			return player, attacks[player]
		end
	end
	return nil, nil
end

-- Cette méthode permet de donner l'aller-retour d'un combattant (ticks) lorsqu'on compare deux annonces ; 0 s'il est simulé ici.
local function pingOf(combatant: Combatant): number
	return if combatant.ping then combatant.ping() * MovementConfig.TICK_RATE else 0
end

-- Cette méthode permet de savoir si le serveur voit un combattant posé sur un bloc lorsqu'il juge un croisement.
local function isGrounded(combatant: Combatant): boolean
	local stage = currentStage
	local x, y = combatant.position()
	return stage ~= nil and Ledge.isGrounded(stage, x, y, combatant.character.movement)
end

-- Cette méthode permet de savoir si un combattant recule encore lorsqu'il annonce un coup ou un bouclier : tombé du bord, il
-- a repris la main. Son client finit toujours après le serveur, la tolérance ne couvre que l'irrégularité du réseau.
local function isRebounding(combatant: Combatant, now: number): boolean
	local till = rebounds[combatant.id]
	return till ~= nil and now < till - CombatConfig.CLASH.windowTolerance and isGrounded(combatant)
end

-- Cette méthode permet de compter l'arrêt sur image d'une attaque lorsqu'elle touche ou est croisée (`elapsed` : ticks écoulés à
-- ce moment) : déjà figée, elle ne l'est que plus longtemps, comme chez son client.
local function freezeAttack(attack: Attack, elapsed: number, hitlag: number)
	local now = nowTicks()
	local from = math.max(attack.frozenTill or now, now)
	local till = math.max(from, now + hitlag)
	attack.heldTick = math.max(elapsed, attack.heldTick or elapsed)
	attack.hitlag += till - from
	attack.frozenTill = till
end

-- Cette méthode permet de donner les ticks écoulés depuis le départ d'une attaque lorsque le serveur la juge : arrêts sur image
-- déduits, sans revenir en arrière pendant l'un d'eux.
local function elapsedOf(attack: Attack): number
	local elapsed = (os.clock() - attack.startedAt) * MovementConfig.TICK_RATE - attack.hitlag
	return math.max(elapsed, attack.heldTick or elapsed)
end

-- Cette méthode permet d'arrêter une attaque lorsque son auteur en est interrompu : elle ne croise plus rien et ne l'expose plus.
local function interruptAttack(attack: Attack)
	if not attack.over then
		attack.over = true
		attack.overTick = elapsedOf(attack) + 1
	end
end

-- Cette méthode permet de donner le coup accepté d'un joueur, tel qu'il était il y a `ago` ticks, lorsqu'on place sa boîte ; nil s'il
-- n'en avait pas, ou plus.
local function momentOf(combatant: Combatant, attack: Attack?, ago: number): Hurtbox.Moment?
	if not attack then
		return nil
	elseif (holds[combatant.id] or heldBy[combatant.id]) and not Moves.THROWS[attack.moveId] then
		-- Pris, ou il tient sa cible debout ; une projection, elle, a son geste
		return nil
	end
	local tick = elapsedOf(attack) + 1 - ago
	if tick < 1 or (attack.over and tick >= (attack.overTick or 0)) then
		return nil
	end
	local move = kitOf(combatant, attack)[attack.moveId]
	local charging = move.chargeable == true and attack.charge == nil
	return {
		move = move,
		tick = tick,
		charge = if charging then math.floor(tick) else attack.charge or 0,
		charging = charging,
		riposting = attack.riposte ~= nil,
		look = attack.facing,
		-- Un coup aérien l'était, même vu maintenant posé
		flags = { air = move.air or not isGrounded(combatant), prone = attack.prone == true },
	}
end

-- Cette méthode permet de donner la boîte dans laquelle un combattant peut être touché lorsque le serveur le juge (`now`, ticks) : dans
-- la posture et pendant le coup qu'il a lui-même acceptés, pas ceux qu'annonce le client. `ago` : il y a tant de ticks.
local function hurtboxOf(combatant: Combatant, now: number, ago: number?): Types.Hurtbox
	if combatant.hurtbox and not ago then
		return combatant.hurtbox()
	end
	local model = combatant.model()
	local down = downOf(combatant)
	local entry = guards[combatant.id]
	if not ago and entry and entry.model == model and entry.guard.up then
		local facing = if model then facingOf(model) else 1
		return Hurtbox.of(combatant.character, Hitboxes.Postures.Guarding, facing, nil)
	end
	local _, attack = attackOf(combatant.id)
	local moment = momentOf(combatant, attack, ago or 0)
	-- Couché, du côté où le coup l'a tourné ; pendant son coup, du regard annoncé avec lui
	local facing = Downed.facingOf(down, now, if model then facingOf(model) else 1)
	if moment and attack then
		facing = attack.facing
	end
	return Hurtbox.of(combatant.character, Downed.postureOf(down, now), facing, moment)
end

-- Cette méthode permet de placer la bulle d'un combattant lorsque le serveur juge ce qui le vise : sa réserve à lui, jamais celle
-- qu'annoncerait le client. Nil sans bouclier levé.
local function bubbleOf(combatant: Combatant): Hitboxes.Shape?
	local model = combatant.model()
	local stats = CombatTuning.current().shield
	local up, reserve = false, 0
	if combatant.guard then
		up, reserve = combatant.guard()
	else
		local entry = guards[combatant.id]
		if entry and entry.model == model then
			up, reserve = entry.guard.up, entry.guard.reserve
		end
	end
	if not up or not model then
		return nil
	end
	local x, y = combatant.position()
	return Shield.bubble(x, y, facingOf(model), reserve, stats)
end

-- Cette méthode permet de donner l'élan que le serveur accorde à une attaque lorsqu'elle part (`now`, ticks) : la place qu'annonce son
-- auteur, bornée par la vitesse qu'il lui a vue **avant** ce moment, jamais plus que celle d'un départ. Ce qu'il voit ensuite est le
-- déplacement du coup lui-même : un client modifié immobile s'en servirait.
local function leadAt(combatant: Combatant, claimed: unknown, startX: number, facing: number, now: number): number
	local speed = 0
	for _, sample in trails[combatant.id] or {} :: { Trail } do
		if sample.at >= now - CombatConfig.MOTION_LAG_TICKS then
			speed = math.max(speed, sample.speed * facing)
		end
	end
	speed = math.min(speed, combatant.character.movement.dashSpeed)
	return HitValidation.runLead(claimed, startX, facing, speed)
end

-- Cette méthode permet de donner la place d'un joueur lorsqu'on cherche ce que son attaque croise ou touche : celle que voit le serveur,
-- plus la part de son chemin qu'il n'a pas encore vue.
local function placeOf(combatant: Combatant, attack: Attack?): number
	local x = combatant.position()
	if not attack or attack.over then
		return x
	end
	local move = kitOf(combatant, attack)[attack.moveId]
	local tick = elapsedOf(attack) - (attack.charge or 0) + 1
	if tick > Moves.duration(move) then
		-- Fini : il est reparti, seul ce que voit le serveur compte
		return x
	end
	return x + attack.facing * HitValidation.unseenAdvance(move, tick, attack.facing, attack.startX, x, attack.runLead)
end

-- Cette méthode permet de lister les autres places et boîtes que l'attaquant a pu voir d'une cible lorsque le serveur juge un coup
-- porté : un coup vu juste sur un corps qui plongeait n'est pas refusé parce qu'il s'est redressé depuis.
local function otherPlaces(target: Combatant, now: number): { HitValidation.Place }
	local places: { HitValidation.Place } = {}
	local _, attack = attackOf(target.id)
	local x, y = target.position()
	-- Sa bulle dépasse de son corps : un coup l'atteint de plus loin
	local bubble = bubbleOf(target)
	if bubble then
		table.insert(places, { x = x, hurtbox = Shield.boxOf(bubble, x, y) })
	end
	if not attack then
		return places
	end
	local ahead = placeOf(target, attack)
	if ahead ~= x then
		table.insert(places, { x = ahead, hurtbox = hurtboxOf(target, now) })
	end
	for _, ago in CombatConfig.SEEN_PAST_TICKS do
		if momentOf(target, attack, ago) then
			table.insert(places, { x = x, hurtbox = hurtboxOf(target, now, ago) })
		end
	end
	return places
end

-- Cette méthode permet de mesurer le retard de l'annonce d'une attaque lorsque son client annonce un coup porté avant l'heure du
-- serveur : la zone annoncée est donc active. Dans la tolérance d'un coup porté, au-delà il sera refusé.
local function trustHit(attack: Attack, move: Types.Move, hitboxIndex: unknown)
	local hitbox = if typeof(hitboxIndex) == "number" then move.hitboxes[hitboxIndex] else nil
	if not hitbox or (move.chargeable and attack.charge == nil) then
		return
	end
	local from = Moves.window(move, hitbox, attack.charge)
	local late = from - 1 - elapsedOf(attack)
	if late <= CombatConfig.WINDOW_TOLERANCE_TICKS then
		attack.lead = math.max(attack.lead or 0, late)
	end
end

-- Cette méthode permet d'oublier le recul d'un combattant lorsqu'un coup, une prise ou le bord du stage l'interrompt.
local function stopRebound(id: string, model: Model?)
	if rebounds[id] and model then
		model:SetAttribute(CombatConfig.REBOUND_ATTRIBUTE, "")
	end
	rebounds[id] = nil
end

-- Cette méthode permet d'oublier l'attaque et le recul d'un combattant lorsqu'un coup reçu, un blocage ou une saisie les
-- interrompt : son attaque ne croise plus rien.
local function stopAttack(id: string, model: Model?)
	local _, attack = attackOf(id)
	if attack then
		interruptAttack(attack)
	end
	stopRebound(id, model)
end

-- Cette méthode permet d'annoncer sur le modèle d'un combattant ce qu'il fait au rebord lorsqu'il s'y accroche ou le
-- quitte : la sorte (LedgeConfig.Kinds), ses ticks intangibles et le rebord (Ledge.key), ou rien (nil). Les autres
-- clients jouent la pose, ne visent pas un combattant intangible et ne s'accrochent pas à un rebord tenu.
local function announceLedge(model: Model?, kind: string?, ticks: number?, key: string?)
	if not model then
		return
	end
	if kind then
		stamp += 1
		model:SetAttribute(LedgeConfig.ATTRIBUTE, string.format("%d:%s:%d:%s", stamp, kind, ticks or 0, key or ""))
	else
		model:SetAttribute(LedgeConfig.ATTRIBUTE, "")
	end
end

-- Cette méthode permet d'annoncer sur le modèle d'un combattant sa chute impuissante lorsqu'elle commence ou finit :
-- vrai à l'entrée, effacé à la sortie. Les autres clients jouent la pose.
local function announceHelpless(model: Model?, helpless: boolean)
	if model then
		model:SetAttribute(CombatConfig.HELPLESS_ATTRIBUTE, if helpless then true else nil)
	end
end

-- Cette méthode permet de libérer le rebord tenu par un combattant lorsqu'il le quitte, en est éjecté, est touché ou
-- sort du jeu : le rebord redevient libre (s'il l'occupait encore) et son intangibilité d'accroche est oubliée.
local function releaseLedge(id: string)
	local key = ledgeHeld[id]
	if key and ledgeOccupants[key] == id then
		ledgeOccupants[key] = nil
	end
	ledgeHeld[id] = nil
	ledgeWindows[id] = nil
end

-- Cette méthode permet d'annoncer sur le modèle d'un combattant sa part dans une prise lorsqu'elle commence ou
-- finit : il tient, il est tenu, ou rien (nil). Les autres clients jouent la pose.
local function announceGrab(model: Model?, kind: string?)
	if not model then
		return
	end
	if kind then
		stamp += 1
		model:SetAttribute(DefenseConfig.GRAB_ATTRIBUTE, stamp .. ":" .. kind)
	else
		model:SetAttribute(DefenseConfig.GRAB_ATTRIBUTE, "")
	end
end

-- Cette méthode permet de finir une prise lorsqu'elle s'arrête (projection, maintien écoulé, tiers, sortie du
-- jeu) : elle est oubliée, les annonces effacées, et chacun des deux reçoit sa libération s'il en faut une
-- (`holderRelease`, `targetRelease` : poussée et ticks sans contrôle ; nil : rien à envoyer).
local function endHold(hold: Defense.Hold, holderRelease: { number }?, targetRelease: { number }?)
	holds[hold.holderId] = nil
	heldBy[hold.targetId] = nil
	-- L'intangibilité de sa projection finit avec la prise ; une esquive annoncée depuis reste
	if hold.throwWindow and dodges[hold.holderId] == hold.throwWindow then
		dodges[hold.holderId] = nil
	end
	local holder, target = combatants[hold.holderId], combatants[hold.targetId]
	if holder then
		announceGrab(holder.model(), nil)
		if holderRelease then
			holder.release(holderRelease[1], holderRelease[2])
		end
	end
	if target then
		announceGrab(target.model(), nil)
		if targetRelease then
			target.release(targetRelease[1], targetRelease[2])
		end
	end
end

-- Cette méthode permet de lâcher une prise sans projection lorsqu'elle se termine d'elle-même ou que l'un sort du
-- jeu : les deux s'écartent (le teneur recule, la cible part devant lui) et restent un instant sans contrôle.
local function releaseHold(hold: Defense.Hold, reason: string)
	local stats = CombatTuning.current().grab
	local push = stats.releaseSpeed * hold.facing
	probe(string.format("prise de %s sur %s finie : %s", hold.holderId, hold.targetId, reason))
	endHold(hold, { -push, stats.releaseLag }, { push, stats.releaseLag })
end

-- Cette méthode permet de mettre fin à la prise d'un combattant touché par un coup lorsque le serveur applique ce
-- coup : touché, le tenu est libéré par l'éjection et son teneur reprend la main aussitôt ; touché, le teneur
-- lâche sa cible, qui s'écarte comme à une libération.
local function breakHoldOnHit(id: string)
	local holderId = heldBy[id]
	local held = if holderId then holds[holderId] else nil
	if held then
		probe(string.format("prise de %s libérée : %s touché", held.holderId, id))
		endHold(held, { 0, 0 }, nil)
	end
	local holding = holds[id]
	if holding then
		local stats = CombatTuning.current().grab
		probe(string.format("prise de %s libérée : teneur touché", id))
		endHold(holding, nil, { stats.releaseSpeed * holding.facing, stats.releaseLag })
	end
end

-- Appelé avec l'identifiant de chaque combattant qui subit un coup ou une prise
local struckCallback: ((string) -> ())? = nil

-- Cette méthode permet à un module de savoir qui vient de subir un coup ou une prise lorsque le serveur l'applique.
function CombatService.onStruck(callback: (string) -> ())
	struckCallback = callback
end

-- Cette méthode permet de donner le joueur qui simule ce modèle lorsqu'un tremblement lui est déjà montré ; nil pour le mannequin.
local function playerOf(model: Model): Player?
	for player, id in playerIds do
		local combatant = combatants[id]
		if combatant and combatant.model() == model then
			return player
		end
	end
	return nil
end

-- Cette méthode permet d'annoncer sur le modèle d'un combattant l'état de son bouclier lorsqu'il change : levé (réserve, puis ticks de
-- figement), cassé (ticks jusqu'à la fin, puis jusqu'au moment où il est sonné), ou baissé (nil). Les autres clients dessinent la
-- bulle et jouent la pose.
function CombatService.announceShield(model: Model?, kind: string?, value: number?, more: number?)
	if not model then
		return
	end
	local broken = Shield.parseAnnouncement(model:GetAttribute(ShieldConfig.ATTRIBUTE)) == ShieldConfig.KIND_BREAK
	if kind == ShieldConfig.KIND_BREAK and not broken then
		EffectsService.quake(QuakeConfig.Forces.ShieldBreak, playerOf(model))
	end
	if kind then
		stamp += 1
		model:SetAttribute(
			ShieldConfig.ATTRIBUTE,
			string.format("%d:%s:%.2f:%d", stamp, kind, value or 0, math.max(math.ceil(more or 0), 0))
		)
	else
		model:SetAttribute(ShieldConfig.ATTRIBUTE, "")
	end
end

-- Cette méthode permet d'annoncer sur le modèle d'un combattant où il en est de sa casse lorsqu'il vole, s'écrase ou se relève
-- (DownConfig.Kinds, nil : relevé, il est sonné) : les autres clients jouent les mêmes gestes que pour une mise à terre.
function CombatService.announceBreak(model: Model?, kind: string?, prone: boolean)
	if not model then
		return
	elseif kind then
		stamp += 1
		model:SetAttribute(DownConfig.ATTRIBUTE, string.format("%d:%s:%d", stamp, kind, if prone then 1 else 0))
		if kind == DownConfig.Kinds.BreakCrash then
			EffectsService.quake(QuakeConfig.Forces.Crash, playerOf(model))
		end
	elseif Downed.isBreak((Downed.parse(model:GetAttribute(DownConfig.ATTRIBUTE)))) then
		-- Seulement la sienne : un coup reçu depuis a pu l'envoyer au sol
		model:SetAttribute(DownConfig.ATTRIBUTE, "")
	end
end

-- Cette méthode permet d'annoncer un bouclier levé lorsqu'il l'est, ou qu'il vient de bloquer : de quoi suivre son usure ailleurs.
local function announceGuard(model: Model?, guard: Shield.Guard, stats: Types.ShieldStats)
	local reserve = Shield.announcedReserve(guard.reserve, guard.held, stats)
	CombatService.announceShield(model, ShieldConfig.KIND_UP, reserve, guard.frozenUntil - guard.at)
end

-- Cette méthode permet de casser le bouclier d'un joueur lorsque le serveur le décide (`from`, ticks ; `hitlag` : pause du coup) : tout son
-- déroulé est fixé ici, d'après son pourcentage et le stage. `trusted` : il y croit, donc le tient pour intangible jusqu'à ce
-- qu'il soit relevé. Retourne les ticks où il sera sonné.
local function shatterGuard(
	combatant: Combatant,
	guard: Shield.Guard,
	from: number,
	hitlag: number,
	trusted: boolean
): number
	local stats = CombatTuning.current().shield
	local x, y = combatant.position()
	local stage = currentStage
	local flight = if stage then Shield.flightTicks(stats, combatant.character.movement, stage, x, y) else 0
	local dizzy = Shield.dizzyTicks(MatchService.percent(combatant.id), stats)
	Shield.shatter(guard, from, hitlag, flight, dizzy, trusted, stats)
	-- Un coup en cours, une prise ou une mise à terre ne tiennent plus
	setDown(combatant, nil)
	local model = combatant.model()
	local now = guard.at
	breaks[combatant.id] = { kind = nil, prone = Downed.isProne(flight) }
	CombatService.announceShield(model, ShieldConfig.KIND_BREAK, guard.brokenUntil - now, guard.dizzyFrom - now)
	probe(
		string.format(
			"bouclier de %s cassé : vol %d ticks, sonné %d ticks%s",
			combatant.name,
			flight,
			dizzy,
			if trusted then "" else ", non cru"
		)
	)
	return dizzy
end

-- Cette méthode permet d'effacer ce qui montre une casse lorsqu'elle finit, ou qu'un coup ou une saisie l'interrompt.
local function clearBreak(id: string, model: Model?)
	if breaks[id] then
		breaks[id] = nil
		CombatService.announceShield(model, nil)
		CombatService.announceBreak(model, nil, false)
	end
end

-- Cette méthode permet de savoir si un joueur est encore figé derrière son bouclier lorsqu'il annonce une action : un client modifié
-- n'écourte pas son figement. Tombé du bord, ou ayant sauté avant d'apprendre le coup, il est libre.
local function isFrozen(combatant: Combatant, guard: Shield.Guard, now: number): boolean
	if now >= guard.frozenUntil - CombatConfig.START_TOLERANCE_TICKS then
		return false
	elseif isGrounded(combatant) then
		return true
	end
	local stage = currentStage
	local x, y = combatant.position()
	local reach = DownConfig.SIDE_TOLERANCE
	-- Un bord tout près : le sol n'est pas à la même hauteur des deux côtés
	local atEdge = stage ~= nil
		and StageGeometry.heightAbove(stage, x - reach, y, 0) ~= StageGeometry.heightAbove(stage, x + reach, y, 0)
	return not guard.crossed and not atEdge
end

-- Cette méthode permet de suivre les boucliers des joueurs à chaque image serveur : une réserve vidée en le tenant casse, même si son
-- client ne le dit pas, et chaque temps d'une casse s'annonce à son heure.
local function updateGuards()
	local tuning = CombatTuning.current()
	for id, entry in guards do
		local combatant = combatants[id]
		if not combatant or not modelInPlay(combatant) then
			breaks[id] = nil
			continue
		end
		local guard = guardOf(combatant, tuning)
		local now = guard.at
		if guard.up and guard.emptyAt and now >= guard.emptyAt + ShieldConfig.EMPTY_GRACE_TICKS then
			local dizzy = shatterGuard(combatant, guard, guard.emptyAt, 0, true)
			combatant.block({ vx = 0, stun = dizzy, hitlag = 0, shield = guard.reserve, broken = true })
		end
		local broken = breaks[id]
		if broken then
			local kind = Shield.breakKind(guard, now)
			if now >= guard.brokenUntil then
				clearBreak(id, entry.model)
			elseif kind ~= broken.kind then
				broken.kind = kind
				CombatService.announceBreak(entry.model, kind, broken.prone)
			end
		end
	end
end

-- Cette méthode permet de traiter l'annonce d'un bouclier lorsqu'un client le lève, le baisse ou le casse : levé,
-- il doit avoir de quoi l'être (HitValidation.checkShield) ; un bouclier refusé reste baissé pour le serveur, et
-- les coups qui le visent touchent. Baissé, rien à contrôler : c'est au détriment du client. Cassé, il est sonné dans tous les cas,
-- mais intangible seulement si le serveur voyait sa réserve finir (BREAK_TOLERANCE points près). `claimed` : sa réserve (Shield.raise).
local function onShield(player: Player, defender: Combatant, kind: unknown, claimed: unknown)
	local model = modelInPlay(defender)
	if not model then
		return
	end
	local tuning = CombatTuning.current()
	local guard = guardOf(defender, tuning)
	local now = guard.at
	if kind == CombatConfig.SHIELD_UP then
		counters[defender.id] = nil
	end
	if kind == CombatConfig.SHIELD_UP and (holds[defender.id] or heldBy[defender.id]) then
		probe(string.format("bouclier refusé à %s : %s", defender.name, HitValidation.Reasons.Holding))
		return
	elseif kind == CombatConfig.SHIELD_UP and isRebounding(defender, now) then
		probe(string.format("bouclier refusé à %s : %s", defender.name, HitValidation.Reasons.Rebounding))
		return
	elseif kind == CombatConfig.SHIELD_UP and Downed.isBusy(downOf(defender), now) then
		probe(string.format("bouclier refusé à %s : %s", defender.name, HitValidation.Reasons.Down))
		return
	elseif kind == CombatConfig.SHIELD_UP then
		local attack = attacks[player]
		local elapsed = if attack then (os.clock() - attack.startedAt) * MovementConfig.TICK_RATE else 0
		local ok, reason = HitValidation.checkShield(
			guard,
			now,
			kitOf(defender, attack),
			if attack then attack.moveId else nil,
			elapsed,
			if attack then attack.charge else nil,
			if attack then attack.freeAt else nil
		)
		if not ok then
			probe(string.format("bouclier refusé à %s : %s", defender.name, reason or "?"))
			return
		end
		Shield.raise(guard, claimed)
		announceGuard(model, guard, tuning.shield)
	elseif kind == CombatConfig.SHIELD_DOWN then
		-- Déjà baissé pour le serveur (bouclier refusé, ou cassé par un coup) : rien à annoncer
		if guard.up then
			-- Lâché avant d'apprendre le coup qu'il vient de bloquer : le message a croisé le sien
			local crossing = pingOf(defender) + CombatConfig.START_TOLERANCE_TICKS
			guard.crossed = now - guard.struckAt <= crossing
			Shield.lower(guard)
			CombatService.announceShield(model, nil)
		end
	elseif kind == CombatConfig.SHIELD_BREAK and now >= guard.brokenUntil then
		local trusted = guard.up and guard.reserve <= ShieldConfig.BREAK_TOLERANCE
		shatterGuard(defender, guard, guard.emptyAt or now, 0, trusted)
	end
end

-- Cette méthode permet de faire le tri dans les objets lancés par un combattant lorsqu'il en lance un, en touche un
-- ou commence autre chose : ceux qui ont déjà touché ou dont la durée de vie est passée sont oubliés, et avec
-- `dropPending` ceux qui ne sont pas encore partis (le coup qui devait les lancer a été remplacé ou interrompu).
local function pruneThrown(id: string, now: number, dropPending: boolean)
	local list = thrown[id]
	if not list then
		return
	end
	local kept: { ThrownObject } = {}
	for _, object in list do
		local age = now - object.spawnAt
		local expired = age > object.def.lifetime + CombatConfig.WINDOW_TOLERANCE_TICKS
		if not object.consumed and not expired and not (dropPending and age < 0) then
			table.insert(kept, object)
		end
	end
	if #kept > 0 then
		thrown[id] = kept
	else
		thrown[id] = nil
	end
end

-- Cette méthode permet de savoir si l'objet « un seul à la fois » d'un coup est encore en jeu lorsqu'un client
-- relance ce coup (bombe déjà posée) : un objet non explosé, parti depuis moins que sa durée de vie (moins la
-- tolérance de fenêtre, pour une explosion et une nouvelle annonce qui se croisent).
local function singleActive(attacker: Combatant, slot: string, now: number): boolean
	local move = attacker.character.moves[slot]
	if not move or not move.projectile or not move.projectile.single then
		return false
	end
	local objects: { ThrownObject } = thrown[attacker.id] or {}
	for _, object in objects do
		local age = now - object.spawnAt
		if
			object.slot == slot
			and not object.consumed
			and age < object.def.lifetime - CombatConfig.WINDOW_TOLERANCE_TICKS
		then
			return true
		end
	end
	return false
end

-- Cette méthode permet de retenir l'objet qu'un spécial accepté lancera lorsque le serveur reçoit son départ (issue
-- #29) : heure de départ, pieds et regard du lanceur, définition au réglage en vigueur. Tout autre coup oublie un
-- objet qui n'est pas encore parti.
local function startSpecial(
	attacker: Combatant,
	slot: string,
	move: Types.Move,
	facing: number,
	tuning: Types.Tuning,
	use: Staleness.Use
)
	local start = nowTicks()
	pruneThrown(attacker.id, start, true)
	local base = move.projectile
	if not base then
		return
	end
	local def = Special.projectileDef(slot, base, tuning.special)
	local x, y = attacker.position()
	local list: { ThrownObject } = thrown[attacker.id] or {}
	table.insert(list, {
		slot = slot,
		use = use,
		spawnAt = start + def.spawnTick - 1,
		x = x,
		y = y,
		facing = facing,
		def = def,
		consumed = false,
	})
	thrown[attacker.id] = list
end

-- Cette méthode permet d'annoncer sur le modèle d'un combattant simulé par le serveur (mannequin) le coup qu'il
-- lance, comme le serveur le fait pour un joueur : les autres clients jouent la pose et les effets.
function CombatService.announceMove(model: Model?, slot: string)
	announce(model, CombatConfig.MOVE_ATTRIBUTE, slot)
end

-- Cette méthode permet d'annoncer que le coup d'un combattant simulé par le serveur (mannequin) est fini ou interrompu :
-- les clients cessent d'en jouer l'animation, comme à l'annonce de fin d'un joueur. `landingLag` : récupération due par
-- un atterrissage (ticks), annoncée avant pour qu'ils la montrent ; rien pour un atterrissage ordinaire.
function CombatService.announceMoveEnd(model: Model?, landingLag: number)
	if model then
		if landingLag > 0 then
			announce(model, CombatConfig.LANDING_ATTRIBUTE, landingLag)
		end
		model:SetAttribute(CombatConfig.MOVE_ATTRIBUTE, "")
	end
end

-- Cette méthode permet d'annoncer que le bord a écourté la récupération d'un combattant lorsqu'il s'y arrête ou en tombe :
-- les autres clients cessent d'en montrer la pose.
function CombatService.announceRecovered(model: Model?)
	announce(model, CombatConfig.LANDING_ATTRIBUTE, 0)
end

-- Cette méthode permet de traiter l'annonce d'un coup lorsqu'un client le lance : le coup doit exister dans son kit
-- et pouvoir s'enchaîner sur le précédent ; il est alors retenu avec son heure de départ et annoncé aux autres
-- clients (un smash, comme « en charge » jusqu'à l'annonce de sa charge). Un spécial retient en plus son objet ; il
-- est refusé tant que son objet « un seul à la fois » est en jeu. `x` : sa place à l'appui (HitValidation.runLead). Retourne vrai
-- si le coup part.
local function onStart(player: Player, attacker: Combatant, moveId: unknown, facing: unknown, x: unknown): boolean
	local model = modelInPlay(attacker)
	if not model then
		return false
	end
	local now = os.clock()
	local previous = attacks[player]
	local elapsed = if previous then (now - previous.startedAt) * MovementConfig.TICK_RATE else 0
	local kit = kitOf(attacker, previous)
	local ok, reason = HitValidation.checkStart(
		kit,
		moveId,
		if previous then previous.moveId else nil,
		elapsed,
		if previous then previous.charge else nil,
		if previous then next(previous.struck) ~= nil else nil,
		if previous then previous.freeAt else nil
	)
	-- Prises : le teneur ne peut que projeter, le tenu rien du tout, une projection demande une prise ; roulade :
	-- depuis le bouclier levé seulement. Une saisie réussie s'arrête dès qu'elle attrape : c'est la prise en cours,
	-- pas la durée de la saisie, qui autorise la projection
	local hold = holds[attacker.id]
	local isThrow = typeof(moveId) == "string" and Moves.THROWS[moveId] == true
	local entry = guards[attacker.id]
	local Reasons = HitValidation.Reasons
	if not ok and reason == Reasons.TooEarly and hold and isThrow and not hold.throwAt then
		ok, reason = true, nil
	end
	if ok and (facing ~= 1 and facing ~= -1) then
		ok, reason = false, "regard invalide"
	end
	-- Mis à terre : rien avant d'être relevé, sauf l'attaque de relevé, une fois, quand il vient de l'annoncer
	local down = downOf(attacker)
	if ok and moveId == Moves.Slots.GetUpAttack then
		ok, reason = down ~= nil and down.attack, Reasons.GetUpAttackStanding
		if down then
			down.attack = false
		end
	elseif ok and Downed.isBusy(down, nowTicks()) then
		ok, reason = false, Reasons.Down
	end
	if ok and entry then
		local guard = guardOf(attacker, CombatTuning.current())
		if nowTicks() < guard.brokenUntil - CombatConfig.START_TOLERANCE_TICKS then
			ok, reason = false, Reasons.ShieldBroken
		elseif isFrozen(attacker, guard, nowTicks()) then
			ok, reason = false, Reasons.ShieldFrozen
		end
	end
	if ok and isRebounding(attacker, nowTicks()) then
		ok, reason = false, Reasons.Rebounding
	elseif ok and heldBy[attacker.id] then
		ok, reason = false, Reasons.Held
	elseif ok and hold and (not isThrow or hold.throwAt) then
		ok, reason = false, Reasons.Holding
	elseif ok and isThrow and not hold then
		ok, reason = false, Reasons.NoHold
	elseif ok and moveId == Moves.Slots.DodgeRoll and not (entry and guardOf(attacker, CombatTuning.current()).up) then
		ok, reason = false, Reasons.RollWithoutShield
	elseif ok and singleActive(attacker, moveId :: string, nowTicks()) then
		ok, reason = false, "objet déjà en jeu"
	elseif ok and moveId == Moves.Slots.LedgeAttack then
		-- L'attaque de remontée suit une remontée annoncée depuis le rebord, au bout de sa durée
		local at = ledgeAttackAt[attacker.id]
		local limit = CombatTuning.current().ledge.attackClimbTicks + LedgeConfig.ATTACK_TOLERANCE_TICKS
		if not at or nowTicks() - at > limit then
			ok, reason = false, Reasons.LedgeAttackOffLedge
		end
		ledgeAttackAt[attacker.id] = nil
	elseif ok and attacker.character.moves[moveId :: string].counter then
		ok, reason = HitValidation.checkCounter(
			guardOf(attacker, CombatTuning.current()),
			nowTicks(),
			ledgeHeld[attacker.id] ~= nil
		)
	end
	if not ok then
		probe(string.format("coup refusé à %s : %s", attacker.name, reason or "?"))
		return false
	end
	local tuning = CombatTuning.current()
	-- Un coup lancé baisse le bouclier : un client ne peut pas attaquer derrière lui
	if entry and entry.guard.up then
		Shield.lower(guardOf(attacker, tuning))
		CombatService.announceShield(model, nil)
	end
	local move = attacker.character.moves[moveId :: string]
	local use = CombatService.newUse(attacker.id, moveId :: string)
	if hold and isThrow then
		-- La projection part quand sa préparation est écoulée, vue par le serveur (Heartbeat)
		hold.throwSlot = moveId :: string
		hold.throwAt = nowTicks() + move.startup
		hold.throwUse = use
		if move.intangible then
			local window = HitValidation.dodgeWindow(nowTicks(), move, tuning.dodge)
			dodges[attacker.id] = window
			hold.throwWindow = window
		end
	elseif moveId == Moves.Slots.DodgeRoll then
		dodges[attacker.id] = HitValidation.dodgeWindow(nowTicks(), move, tuning.dodge)
	end
	startSpecial(attacker, moveId :: string, move, facing :: number, tuning, use)
	-- Contre : sa fenêtre s'ouvre après sa préparation, jamais plus tôt qu'en jouant ; tout autre coup referme la sienne
	counters[attacker.id] = nil
	local fromTick = nowTicks()
	if move.counter then
		local earliest = HitValidation.counterEarliest(
			guardOf(attacker, tuning),
			kit,
			moveId :: string,
			if previous then previous.moveId else nil,
			if previous then previous.fromTick else -math.huge,
			if previous then previous.charge else nil,
			if previous then previous.freeAt else nil
		)
		fromTick = math.max(fromTick, earliest)
		counters[attacker.id] = Counter.window(fromTick, moveId :: string, move, model)
	end
	-- Attaque de relevé arrivée trop tôt : elle part au premier tick permis, comme son intangibilité
	local early = if down and moveId == Moves.Slots.GetUpAttack then math.max(down.at - nowTicks(), 0) else 0
	local startX = attacker.position()
	attacks[player] = {
		moveId = moveId :: string,
		use = use,
		facing = facing :: number,
		startedAt = now + early / MovementConfig.TICK_RATE,
		startX = startX,
		runLead = leadAt(attacker, x, startX, facing :: number, nowTicks()),
		prone = down ~= nil and down.prone,
		hitlag = 0,
		struck = {},
		charge = nil,
		fromTick = fromTick,
	}
	announce(
		model,
		CombatConfig.MOVE_ATTRIBUTE,
		if move.chargeable then moveId :: string .. ":" .. CombatConfig.MOVE_CHARGE_SUFFIX else moveId :: string
	)
	return true
end

-- Cette méthode permet de traiter la fin d'un coup lorsqu'un client l'annonce avant son terme : ni objet, ni contre. Un
-- coup aérien ne touche plus, et sa récupération (`landingLag`, depuis le tick `tick`) repousse ce qui le suit.
local function onEnd(player: Player, attacker: Combatant, landingLag: unknown, tick: unknown)
	local attack = attacks[player]
	local move = if attack then kitOf(attacker, attack)[attack.moveId] else nil
	local lag = 0
	if attack and move then
		local tuning = CombatTuning.current()
		lag = HitValidation.landingLag(move, landingLag)
		if move.air and not attack.freeAt then
			local elapsed = (os.clock() - attack.startedAt) * MovementConfig.TICK_RATE
			local landedAt = HitValidation.landedAt(tick, attack.hitlag, elapsed)
			attack.freeAt = HitValidation.landingEnd(move, landedAt, lag, next(attack.struck) ~= nil, tuning)
		end
	end
	if attack then
		-- Ni croisement (issue #97) : posé ou interrompu, il ne frappe plus
		interruptAttack(attack)
	end
	CombatService.announceMoveEnd(attacker.model(), lag)
	counters[attacker.id] = nil
	pruneThrown(attacker.id, nowTicks(), true)
end

-- Cette méthode permet de libérer un combattant avant la fin de sa récupération d'atterrissage lorsque son client annonce
-- que le bord l'a écourtée. Pas plus tôt que s'il avait annoncé un atterrissage sans récupération.
local function onRecovered(player: Player, attacker: Combatant)
	local attack = attacks[player]
	local elapsed = if attack then (os.clock() - attack.startedAt) * MovementConfig.TICK_RATE else 0
	if not attack or not attack.freeAt then
		return
	end
	local move = kitOf(attacker, attack)[attack.moveId]
	local struck = next(attack.struck) ~= nil
	local free = HitValidation.landingEnd(move, elapsed, 0, struck, CombatTuning.current())
	attack.freeAt = math.min(attack.freeAt, free)
	CombatService.announceRecovered(attacker.model())
end

-- Cette méthode permet de traiter la fin de la charge d'un smash lorsqu'un client l'annonce : le serveur retient la
-- charge que la durée qu'il a mesurée rend possible (HitValidation.checkCharge), qui fixera les dégâts et la
-- fenêtre des coups portés, puis annonce aux autres clients que le coup part.
local function onCharge(player: Player, attacker: Combatant, announced: unknown)
	local attack = attacks[player]
	local model = modelInPlay(attacker)
	if not attack or not model then
		return
	end
	local move = attacker.character.moves[attack.moveId]
	local measured = (os.clock() - attack.startedAt) * MovementConfig.TICK_RATE
	local ok, charge, reason = HitValidation.checkCharge(move, announced, measured, attack.charge ~= nil)
	if not ok then
		probe(string.format("charge refusée à %s : %s", attacker.name, reason or "?"))
		return
	end
	attack.charge = charge
	probe(
		string.format(
			"charge de %s pour %s : %d ticks (annoncé %s, mesuré %.1f)%s",
			attacker.name,
			move.label,
			charge,
			tostring(announced),
			measured,
			if reason then ", " .. reason else ""
		)
	)
	announce(model, CombatConfig.MOVE_ATTRIBUTE, attack.moveId)
end

-- Éclat d'un coup : client qui l'a déjà affiché (l'attaquant), zone du coup placée dans le plan, et `quiet` pour un
-- coup qui a son propre effet (explosion) : seul son blocage par un bouclier se montre alors
type StrikeEffect = { predictedBy: Player?, shape: Hitboxes.Shape?, quiet: boolean? }

-- Cette méthode permet d'annoncer l'éclat d'un coup aux clients lorsque le serveur vient de l'appliquer : au point
-- touché, dans le sens de l'éjection (`vx`, `vy`), d'autant plus fort qu'elle est rapide. `hurtbox` : la boîte de la cible quand
-- le coup l'a touchée (l'éjection la relève aussitôt).
local function announceStrike(
	target: Combatant,
	model: Model,
	hurtbox: Types.Hurtbox,
	side: number,
	vx: number,
	vy: number,
	blocked: boolean,
	effect: StrikeEffect?
)
	if effect and effect.quiet and not blocked then
		return
	end
	local x, y = target.position()
	local dx, dy = EffectEvents.contact(if effect then effect.shape else nil, x, y, hurtbox, side)
	local angle, strength = EffectEvents.strikeAim(vx, vy, side, blocked)
	EffectsService.strike(if effect then effect.predictedBy else nil, model, dx, dy, angle, strength, blocked)
end

-- Résultat d'un coup appliqué par le serveur
local Outcomes = table.freeze({
	Hit = "hit",
	Blocked = "blocked",
	Countered = "countered",
})

-- Cette méthode permet de faire encaisser un coup à un contre ouvert (`slot`) lorsque le serveur l'applique : ni dégâts,
-- ni éjection, ni bouclier usé. La cible se tourne vers l'attaquant, se fige comme lui, puis riposte ; elle est
-- intangible jusqu'à la fin de la fenêtre active de la riposte. Un joueur portera sa riposte par « hit », jugée comme un
-- autre coup. Retourne l'arrêt sur image.
local function applyCounter(target: Combatant, model: Model, slot: string, hit: Types.Hit, attackerX: number): number
	local def = target.character.moves[slot].counter :: Types.CounterDef
	local x = target.position()
	local facing = Counter.facing(x, attackerX, facingOf(model))
	local hitlag = Knockback.hitlag(hit.damage, CombatTuning.current())
	local damage = Counter.returned(hit.damage, def)
	counters[target.id] = nil
	for player, id in playerIds do
		if id == target.id then
			local now = nowTicks()
			dodges[id] = { from = now, to = now + Counter.riposteIntangible(def.riposte, hitlag) }
			attacks[player] = {
				moveId = slot,
				use = CombatService.newUse(id, Staleness.riposteSlot(slot)),
				facing = facing,
				startedAt = os.clock(),
				hitlag = hitlag,
				struck = {},
				charge = nil,
				riposte = damage,
				fromTick = now,
			}
		end
	end
	announce(model, CombatConfig.MOVE_ATTRIBUTE, Counter.announcement(slot, hitlag))
	target.countered(slot, facing, damage, hitlag)
	return hitlag
end

-- Cette méthode permet de décrire l'usure d'un coup lorsque la sonde écrit ce qu'il fait : facteur, dégâts pleins et usés.
local function wearText(damage: number, factor: number): string
	return string.format("usure × %.2f (%.1f -> %.1f points)", factor, damage, Staleness.damage(damage, factor))
end

-- Cette méthode permet d'appliquer à une cible un coup déjà jugé plausible (coup d'un joueur, explosion, coup du
-- mannequin) lorsque le serveur le résout : contre ouvert (rien n'est encaissé, il riposte), bouclier levé (coup bloqué, sauf
-- `pierces` : il touche ce qui dépasse de la bulle), sinon dégâts et éjection. `attacker` : celui qui a porté ou lancé le coup ; le contre ne prend pas sur soi-même (sa
-- propre bombe le blesse). `facing` : regard
-- de l'attaquant (ou du lanceur) ; `side` : côté où part la cible, qui se tourne à l'opposé ; `label` : ce qu'écrit la sonde ; `effect` : son éclat. `hit` : le coup frais (charge ou dégâts rendus
-- compris) ; c'est ici, et ici seulement, que l'usure de son exécution `use` s'y applique, et qu'elle entre dans la file si des
-- dégâts sont infligés à un autre. Retourne le résultat et l'arrêt sur image subi par l'attaquant ; si le coup a touché, aussi de
-- quoi le reprendre tant que sa cible en est figée (issue #135) : faux si autre chose l'a touchée depuis.
local function applyStrike(
	attacker: Combatant,
	target: Combatant,
	model: Model,
	hit: Types.Hit,
	use: Staleness.Use,
	facing: number,
	side: number,
	label: string,
	effect: StrikeEffect?,
	pierces: boolean?
): (string, number, (() -> boolean)?)
	local tuning = CombatTuning.current()
	stopAttack(target.id, model)
	-- Même bloqué ou contré, un coup entame la vie des deux
	engaged[attacker.id], engaged[target.id] = true, true
	local factor = CombatService.freezeUse(use)
	local wear = wearText(hit.damage, factor)
	hit = Staleness.hit(hit, factor)
	local grounded = isGrounded(target)
	local hurtbox = hurtboxOf(target, nowTicks())

	local counterSlot = if attacker ~= target then openCounter(target, nowTicks()) else nil
	if counterSlot then
		local percent = Knockback.percentAfter(MatchService.percent(target.id), hit)
		local averted = Knockback.launch(hit, percent, target.character.movement.weight, facing, side, tuning, grounded)
		local attackerX = attacker.position()
		probe(
			string.format(
				"%s contré par %s : %.1f points rendus, %s",
				label,
				target.name,
				Counter.returned(hit.damage, target.character.moves[counterSlot].counter :: Types.CounterDef),
				wear
			)
		)
		announceStrike(target, model, hurtbox, side, averted.vx, averted.vy, true, effect)
		return Outcomes.Countered, applyCounter(target, model, counterSlot, hit, attackerX)
	end

	-- Bouclier levé : le coup est bloqué, ni dégâts ni éjection
	local guard = if target.guard then nil else guardOf(target, tuning)
	local shielding, reserve
	if target.guard then
		shielding, reserve = target.guard()
	else
		shielding, reserve = (guard :: Shield.Guard).up, (guard :: Shield.Guard).reserve
	end
	if shielding and not pierces then
		local bubble = bubbleOf(target)
		local block = Shield.block(hit, reserve, side, tuning, MatchService.percent(target.id))
		-- Un combattant simulé par le serveur annonce lui-même ce que devient son bouclier
		if guard and block.broken then
			shatterGuard(target, guard, guard.at, block.hitlag, true)
		elseif guard then
			Shield.freeze(guard, block)
			announceGuard(model, guard, tuning.shield)
		end
		announceFreeze(model, block.hitlag)
		if bubble then
			-- L'éclat se pose sur la bulle
			hurtbox = Shield.boxOf(bubble, target.position())
		end
		probe(
			string.format(
				"%s bloqué par %s : réserve %.1f -> %.1f%s, %s",
				label,
				target.name,
				reserve,
				block.shield,
				if block.broken then ", bouclier cassé" else string.format(", figé %d ticks", block.stun),
				wear
			)
		)
		-- Force de l'éclat : l'éjection qu'aurait donnée le coup sans le bouclier
		local percent = Knockback.percentAfter(MatchService.percent(target.id), hit)
		local averted = Knockback.launch(hit, percent, target.character.movement.weight, facing, side, tuning, grounded)
		announceStrike(target, model, hurtbox, side, averted.vx, averted.vy, true, effect)
		target.block(block)
		return Outcomes.Blocked, block.hitlag
	end

	-- Écrasé ou allongé, il encaisse moitié moins (issue #103), après l'usure et son arrondi
	local scale = Downed.damageScale(downOf(target), nowTicks())
	if scale ~= 1 then
		hit = table.clone(hit)
		hit.damage *= scale
	end
	local before = MatchService.percent(target.id)
	local percent = Knockback.percentAfter(before, hit)
	local launch = Knockback.launch(hit, percent, target.character.movement.weight, facing, side, tuning, grounded)
	local queue = use.history.queue
	local guardBefore = if guard then table.clone(guard) else nil
	if guard then
		guard.stunnedUntil = guard.at + launch.hitlag + launch.hitstun
		guard.frozenUntil = -math.huge
		-- Percé : le bouclier tombe. Touché alors qu'il est sonné : il en sort
		if guard.up then
			Shield.lower(guard)
			CombatService.announceShield(model, nil)
		end
		Shield.mend(guard, tuning.shield)
		clearBreak(target.id, model)
	end
	MatchService.setPercent(target.id, percent)
	if attacker ~= target then
		recordUse(use)
	end
	announceFreeze(model, launch.hitlag)
	knockDown(target, launch)
	announceStun(model, launch)
	local described = string.format("%s sur %s à %d %%", label, target.name, before)
	probe(string.format("%s : %d %% -> %d %%, étourdi %d ticks, %s", described, before, percent, launch.hitstun, wear))
	breakHoldOnHit(target.id)
	-- Touché, il sort de la chute impuissante
	announceHelpless(model, false)
	-- Touché, il retrouve son esquive aérienne, lâche le rebord et le compte de ses accroches repart de zéro ; un
	-- objet qu'il n'a pas encore lancé est perdu
	lastAirDodge[target.id] = nil
	if ledgeHeld[target.id] then
		probe(string.format("%s lâche le rebord %s : touché", target.name, ledgeHeld[target.id]))
		announceLedge(model, nil)
	end
	releaseLedge(target.id)
	ledgeGrabs[target.id] = nil
	pruneThrown(target.id, nowTicks(), true)
	counters[target.id] = nil
	announceStrike(target, model, hurtbox, side, launch.vx, launch.vy, false, effect)
	if Ejection.bounces(launch.impulse, grounded) then
		EffectsService.quake(QuakeConfig.Forces.Bounce)
	end
	if struckCallback then
		struckCallback(target.id)
	end
	target.launch(launch, described)
	local queued = use.history.queue
	-- Cette méthode permet de reprendre ce coup lorsqu'il s'avère que l'attaque de la cible le croisait.
	local function undo(): boolean
		if target.model() ~= model or MatchService.percent(target.id) ~= percent then
			return false
		end
		MatchService.setPercent(target.id, before)
		if use.history.queue == queued then
			use.history.queue = queue
		end
		if guard and guardBefore then
			guard.stunnedUntil, guard.brokenUntil, guard.reserve =
				guardBefore.stunnedUntil, guardBefore.brokenUntil, guardBefore.reserve
		end
		downWindows[target.id] = nil
		setDown(target, nil)
		model:SetAttribute(CombatConfig.STUN_ATTRIBUTE, "")
		probe(string.format("%s : repris, l'attaque de %s le croisait", described, target.name))
		return true
	end
	return Outcomes.Hit, launch.hitlag, undo
end

-- Cette méthode permet de donner l'attaque en cours d'un combattant lorsqu'on cherche ce qu'elle croise : nil s'il n'en a pas,
-- si elle est interrompue, si c'est une riposte ou un smash dont la charge n'est pas annoncée. `ago` : ticks en arrière.
local function swingOf(combatant: Combatant, ago: number): Clash.Swing?
	if not modelInPlay(combatant) or holds[combatant.id] or heldBy[combatant.id] then
		return nil
	elseif combatant.swing then
		local swing = combatant.swing()
		if swing then
			swing.tick -= ago
		end
		return swing
	end
	local _, attack = attackOf(combatant.id)
	if not attack or attack.over or attack.riposte then
		return nil
	end
	local move = combatant.character.moves[attack.moveId]
	if not Moves.strikes(move) or (move.chargeable and attack.charge == nil) then
		return nil
	end
	local elapsed = elapsedOf(attack) + (attack.lead or 0) - ago
	local charge = attack.charge or 0
	local _, y = combatant.position()
	return {
		move = move,
		tick = elapsed - charge + 1,
		charge = charge,
		facing = attack.facing,
		-- Même règle que pour un coup porté : le corps d'un coureur est vu en retard
		x = placeOf(combatant, attack),
		y = y,
		struck = attack.struck,
		factor = CombatService.factorOf(attack.use),
	}
end

-- Cette méthode permet de figer l'usure des attaques des joueurs dont la première zone vient d'apparaître, et de leurs objets
-- qui viennent de partir, lorsqu'une image serveur passe. Un autre objet qui touche ensuite n'y change plus rien. Une attaque
-- interrompue compte aussi : son auteur ne le sait pas encore, et son coup peut encore être accepté.
local function updateUses()
	for player, attack in attacks do
		local id = playerIds[player]
		local combatant = if id then combatants[id] else nil
		if combatant and not attack.use.factor then
			local move = kitOf(combatant, attack)[attack.moveId]
			local charging = move.chargeable and attack.charge == nil
			if Moves.strikes(move) and not charging then
				if elapsedOf(attack) + 1 >= Moves.strikesFrom(move, attack.charge) then
					CombatService.freezeUse(attack.use)
				end
			end
		end
	end
	local now = nowTicks()
	for _, list in thrown do
		for _, object in list do
			if now >= object.spawnAt then
				CombatService.freezeUse(object.use)
			end
		end
	end
end

-- Cette méthode permet d'annuler l'attaque d'un combattant lorsqu'elle en croise une autre (`opponent`) ou un objet (nil), en
-- `fromX` : au sol il recule et le coup est oublié ; en l'air ou « sans recul », pause seule, et le coup continue. `undo` : il venait
-- d'encaisser celui de l'adversaire, qui est repris (issue #135) : le regard qu'il avait.
local function cancelAttack(
	combatant: Combatant,
	swing: Clash.Swing,
	opponent: Combatant?,
	damage: number,
	fromX: number,
	undo: number?
)
	local rebound = Clash.rebound(damage, Clash.away(swing.x, fromX, swing.facing))
	rebound.slot = swing.move.id
	rebound.undo = undo
	if swing.move.steady or not Clash.isGrounded(swing.move) or not isGrounded(combatant) then
		rebound.ticks, rebound.vx = 0, 0
	end
	local model = combatant.model()
	local player, attack = attackOf(combatant.id)
	if rebound.ticks > 0 then
		if player then
			attacks[player] = nil
		end
		rebounds[combatant.id] = nowTicks() + rebound.hitlag + rebound.ticks
		if model then
			model:SetAttribute(CombatConfig.MOVE_ATTRIBUTE, "")
		end
		announce(model, CombatConfig.REBOUND_ATTRIBUTE, string.format("%d:%d", rebound.hitlag, rebound.ticks))
	else
		if attack then
			freezeAttack(attack, elapsedOf(attack), rebound.hitlag)
		end
		if attack and opponent then
			attack.struck = Clash.mark(attack.struck, swing.move, opponent.id)
		end
		announceFreeze(model, rebound.hitlag)
	end
	probe(
		string.format(
			"%s de %s annulé (%.1f points) : figé %d ticks, recul %d ticks à %.1f studs/s",
			swing.move.label,
			combatant.name,
			damage,
			rebound.hitlag,
			rebound.ticks,
			rebound.vx
		)
	)
	combatant.rebound(opponent, rebound)
end

-- Cette méthode permet de lister les objets en vol d'un combattant lorsqu'on cherche ce qu'ils croisent. Celui d'un joueur
-- part d'où le serveur voit son lanceur à ce moment-là, pas à l'appui : il a pu sauter entre-temps.
local function flyingOf(owner: Combatant, now: number): { Flying }
	local flying: { Flying } = {}
	if owner.flying then
		for _, entry in owner.flying() do
			if not entry.p.def.ignoresClash then
				table.insert(flying, entry)
			end
		end
		return flying
	end
	local stage = currentStage
	local objects: { ThrownObject } = thrown[owner.id] or {}
	for _, object in objects do
		local age = math.floor(now - object.spawnAt)
		if not stage or object.consumed or object.def.ignoresClash or age < 0 then
			continue
		end
		local p = object.flight
		if not p then
			local x, y = owner.position()
			p = Projectile.spawn(object.def, x, y, object.facing)
		end
		while p.age < age and not p.ended do
			p = Projectile.step(p, stage)
		end
		object.flight = p
		if not p.ended then
			table.insert(flying, { p = p, slot = object.slot, use = object.use })
		end
	end
	return flying
end

-- Cette méthode permet de faire disparaître l'objet d'un combattant lorsqu'une attaque ou un autre objet l'annule : ni
-- explosion ni dégâts, chez personne.
local function cancelObject(owner: Combatant, entry: Flying)
	local objects: { ThrownObject } = thrown[owner.id] or {}
	for _, object in objects do
		if object.flight == entry.p then
			object.consumed = true
		end
	end
	announce(owner.model(), SpecialConfig.CANCEL_ATTRIBUTE, string.format("%s:%d", entry.slot, entry.p.age))
	probe(string.format("%s de %s annulé", entry.p.def.label, owner.name))
	owner.objectCancelled(entry.slot, entry.p.age)
end

-- Cette méthode permet de montrer le croisement de deux combattants lorsqu'il vient d'être jugé : un éclat entre les deux,
-- d'après les dégâts de ce qui est annulé. Leur vie en cours est entamée.
local function announceClash(first: Combatant, second: Combatant, meeting: Clash.Meeting, damage: number)
	engaged[first.id], engaged[second.id] = true, true
	EffectsService.clash(meeting.x, meeting.y, damage)
end

-- Cette méthode permet de chercher si les attaques de deux combattants au sol se croisent lorsque le serveur juge leur paire :
-- rend de quoi appliquer le verdict plus tard (vrai si celle du premier est annulée), ou nil. `ago` : ticks en arrière ; `proven` :
-- l'attaque du premier, placée par le coup qu'il annonce (Clash.touching).
local function findClash(first: Combatant, second: Combatant, ago: number, proven: Clash.Swing?): (() -> boolean)?
	local a, b = proven or swingOf(first, ago), swingOf(second, ago)
	if not a or not b or not isGrounded(first) or not isGrounded(second) then
		return nil
	end
	local meeting = Clash.between(a, first.id, b, second.id)
	if not meeting then
		return nil
	end
	-- Cette méthode permet d'appliquer le verdict lorsque toutes les paires ont été cherchées.
	return function()
		local lost = 0
		local cancelled = Clash.isCancelled(meeting.first, meeting.second)
		if cancelled then
			lost = meeting.first
			cancelAttack(first, a, second, meeting.first, b.x)
		end
		if Clash.isCancelled(meeting.second, meeting.first) then
			lost = math.max(lost, meeting.second)
			cancelAttack(second, b, first, meeting.second, a.x)
		end
		announceClash(first, second, meeting, lost)
		return cancelled
	end
end

-- Cette méthode permet de juger les objets en vol d'un combattant contre les attaques et les objets des autres lorsqu'une image
-- serveur passe ou qu'il annonce une explosion : croisé, un objet disparaît, une attaque trop faible est annulée.
local function clashObjects(owner: Combatant)
	local now = nowTicks()
	for _, entry in flyingOf(owner, now) do
		local p = entry.p
		local rect = Projectile.rect(p)
		local damage = Staleness.damage(p.def.explosion.hit.damage, CombatService.factorOf(entry.use))
		for _, other in combatants do
			if other == owner then
				continue
			end
			local swing = swingOf(other, 0)
			-- Contre un objet, les adversaires déjà touchés ne comptent pas
			local zones = if swing then Clash.zones(swing, "", CombatConfig.CLASH.rangeTolerance) else {}
			local meeting = Clash.meetObject(zones, rect, damage)
			if swing and meeting then
				local lost = damage
				cancelObject(owner, entry)
				if Clash.isCancelled(meeting.first, damage) then
					lost = math.max(lost, meeting.first)
					cancelAttack(other, swing, nil, meeting.first, p.x)
				end
				announceClash(owner, other, meeting, lost)
				break
			end
			local crossed = nil
			for _, against in flyingOf(other, now) do
				local box = Projectile.rect(against.p, CombatConfig.CLASH.rangeTolerance)
				if Projectile.overlaps(rect, box) then
					crossed = against
					break
				end
			end
			if crossed then
				local x, y = Hitboxes.between(rect, Projectile.rect(crossed.p))
				local full = crossed.p.def.explosion.hit.damage
				local against = Staleness.damage(full, CombatService.factorOf(crossed.use))
				cancelObject(owner, entry)
				cancelObject(other, crossed)
				local met = { x = x, y = y, first = damage, second = against }
				announceClash(owner, other, met, math.max(damage, against))
				break
			end
		end
	end
end

-- Cette méthode permet de juger les objets d'un combattant simulé par le serveur (mannequin) avant qu'il ne les fasse avancer d'un
-- tick : plusieurs ticks dans une image ne leur font pas traverser une attaque.
function CombatService.judgeObjects(owner: Combatant)
	if MatchService.isPlaying() then
		clashObjects(owner)
	end
end

-- Cette méthode permet de juger la paire d'un attaquant et de sa cible lorsqu'un coup porté arrive : le croisement passe
-- avant les corps, même si le message arrive entre deux images serveur. `proven` : voir findClash. Retourne vrai si le coup est annulé.
local function clashBeforeHit(attacker: Combatant, target: Combatant, proven: Clash.Swing?): boolean
	local apply = findClash(attacker, target, 0, proven)
	return apply ~= nil and apply()
end

-- Cette méthode permet de retenir le coup qu'un combattant vient d'encaisser lorsque le départ de sa propre attaque a pu partir avant
-- et arriver après (issue #135). `swing` : l'attaque qui l'a touché, telle qu'elle était juste avant.
local function rememberTaken(
	attacker: Combatant,
	target: Combatant,
	swing: Clash.Swing?,
	use: Staleness.Use,
	hitlag: number,
	undo: (() -> boolean)?
)
	taken[target.id] = nil
	if swing and undo then
		taken[target.id] =
			{ attacker = attacker, use = use.number, swing = swing, at = nowTicks(), hitlag = hitlag, undo = undo }
	end
end

-- Cette méthode permet de juger le croisement d'une attaque dont le départ arrive juste après un coup déjà reçu par son auteur (issue
-- #135) : le contrôle fait en tête de ce coup, refait comme si le départ avait été là. Croisées, le coup est repris et chacun recule.
-- S'il a appuyé après avoir été touché, ou si la pause du coup est finie, il reste acquis. Une attaque trop faible pour l'annuler est perdue.
local function judgeLateStart(combatant: Combatant)
	local strike = taken[combatant.id]
	taken[combatant.id] = nil
	local delay = if strike then nowTicks() - strike.at else 0
	if not strike or delay > strike.hitlag or not modelInPlay(strike.attacker) then
		return
	end
	local attacker, a = strike.attacker, strike.swing
	local b = swingOf(combatant, 0)
	local _, current = attackOf(attacker.id)
	if not b or not isGrounded(combatant) or not isGrounded(attacker) then
		return
	elseif not attacker.swing and (not current or current.use.number ~= strike.use or current.over) then
		return
	end
	b.tick = Clash.lateTick(delay, pingOf(combatant), pingOf(attacker))
	local pressed = b.tick >= 1 - CombatConfig.CLASH.lateTolerance
	local meeting = if pressed then Clash.between(a, attacker.id, b, combatant.id) else nil
	if not meeting then
		return
	elseif Clash.isCancelled(meeting.first, meeting.second) and strike.undo() then
		cancelAttack(attacker, a, combatant, meeting.first, b.x)
		local lost = meeting.first
		if Clash.isCancelled(meeting.second, meeting.first) then
			lost = math.max(lost, meeting.second)
			cancelAttack(combatant, b, attacker, meeting.second, a.x, b.facing)
		end
		announceClash(attacker, combatant, meeting, lost)
	elseif Clash.isCancelled(meeting.second, meeting.first) then
		stopAttack(combatant.id, combatant.model())
	end
end

-- Cette méthode permet de retenir où le serveur voit chaque combattant lorsqu'une image passe, et à quelle vitesse il l'a vu aller.
local function updateTrails()
	local now = nowTicks()
	local kept = CombatConfig.MOTION_LAG_TICKS + CombatConfig.SEEN_SPEED_TICKS
	for id in trails do
		if not combatants[id] then
			trails[id] = nil
		end
	end
	for id, combatant in combatants do
		if not modelInPlay(combatant) then
			trails[id] = nil
			continue
		end
		local x = combatant.position()
		local trail = trails[id] or {}
		trails[id] = trail
		while trail[1] and now - trail[1].at > kept do
			table.remove(trail, 1)
		end
		local before: Trail? = nil
		for index = #trail, 1, -1 do
			if now - trail[index].at >= CombatConfig.SEEN_SPEED_TICKS then
				before = trail[index]
				break
			end
		end
		local speed = if before then (x - before.x) / (now - before.at) * MovementConfig.TICK_RATE else 0
		table.insert(trail, { at = now, x = x, speed = speed })
	end
end

-- Cette méthode permet de juger tous les croisements lorsqu'une image serveur passe (`dt` secondes) : chaque tick écoulé depuis
-- la précédente est cherché, une image longue sauterait sinon une fenêtre courte ; puis les verdicts s'appliquent.
local function updateClashes(dt: number)
	local now = nowTicks()
	for id, till in rebounds do
		local combatant = combatants[id]
		if now >= till then
			rebounds[id] = nil
		elseif not combatant or not isGrounded(combatant) then
			-- Tombé du bord, il a repris la main : reposé plus bas, il reste libre
			stopRebound(id, combatant and combatant.model())
		end
	end
	if not MatchService.isPlaying() then
		return
	end
	local list: { Combatant } = {}
	for _, combatant in combatants do
		table.insert(list, combatant)
	end
	local verdicts = {}
	local steps = math.clamp(math.ceil(dt * MovementConfig.TICK_RATE - 0.5), 1, CombatConfig.CLASH.maxStepsPerFrame)
	for index, first in list do
		for other = index + 1, #list do
			for ago = steps - 1, 0, -1 do
				local apply = findClash(first, list[other], ago)
				if apply then
					table.insert(verdicts, apply)
					break
				end
			end
		end
	end
	for _, apply in verdicts do
		apply()
	end
	for _, owner in list do
		clashObjects(owner)
	end
end

-- Cette méthode permet de savoir si un coup annoncé vient du corps qu'une projection fait tourner lorsqu'il vise un tiers : pendant la prise, ou
-- au retard du réseau près après son départ. La cible tenue, elle, n'est jamais frappée ainsi.
local function isSwinging(attacker: Combatant, attack: Attack, target: Combatant): boolean
	local hold = holds[attacker.id]
	if hold then
		return hold.throwSlot == attack.moveId and hold.targetId ~= target.id
	end
	local departed = attack.thrown
	return departed ~= nil and nowTicks() <= departed.till and departed.targetId ~= target.id
end

-- Cette méthode permet de figer une attaque qui touche lorsque son auteur se fige aussi : la cible qu'il fait tourner part d'autant plus tard.
local function freezeStrike(attacker: Combatant, attack: Attack, elapsed: number, hitlag: number)
	local frozen = attack.hitlag
	freezeAttack(attack, elapsed, hitlag)
	local hold = holds[attacker.id]
	if hold and hold.throwAt and hold.throwSlot == attack.moveId then
		hold.throwAt += attack.hitlag - frozen
	end
end

-- Cette méthode permet de compter la pause d'un coup refusé lorsque l'attaque est un coup multiple ou une projection qui frappe un tiers : son client l'a vu toucher et s'est figé,
-- les coups suivants arrivent donc plus tard d'autant. Une fois par groupe, dans sa fenêtre, sur une cible qu'il a pu croire à portée : un client modifié
-- n'y gagne jamais plus de temps que si chaque coup avait touché.
local function countRefused(attacker: Combatant, target: Combatant, attack: Attack, hitboxIndex: unknown)
	local move = kitOf(attacker, attack)[attack.moveId]
	local hitbox = if typeof(hitboxIndex) == "number" then move.hitboxes[hitboxIndex] else nil
	if not hitbox or not (Moves.isMultiple(move) or isSwinging(attacker, attack, target)) then
		return
	end
	local group = Moves.groupOf(hitbox)
	local refused = attack.refused or {}
	if refused[group] then
		return
	end
	for _, groups in attack.struck do
		if groups[group] then
			return
		end
	end
	local elapsed = elapsedOf(attack)
	local attackerX, attackerY = attacker.position()
	local targetX, targetY = target.position()
	local believable = HitValidation.checkHit(
		move,
		hitboxIndex,
		elapsed,
		attack.facing,
		attackerX,
		attackerY,
		targetX,
		targetY,
		hurtboxOf(target, nowTicks()),
		attack.charge,
		attack.startX,
		{ lead = attack.runLead, others = otherPlaces(target, nowTicks()) },
		CombatConfig.REFUSED_RANGE_TOLERANCE
	)
	if not believable then
		return
	end
	refused[group] = true
	attack.refused = refused
	-- Le client se fige d'après un coup frais
	local hitlag = Knockback.hitlag(Moves.hitOf(move, hitbox).damage, CombatTuning.current())
	freezeStrike(attacker, attack, elapsed, hitlag)
	announceFreeze(attacker.model(), hitlag)
end

-- Cette méthode permet de savoir si un coup porté perce le bouclier levé de sa cible lorsque le serveur l'applique : la bulle est la
-- sienne, seule la place de l'attaquant vient de lui, ramenée près de ce que voit le serveur (Shield.seenOffset). `seen` : cette place
-- par rapport à la cible, et le tick du coup, tels qu'il les a vus.
local function strikePierces(
	attacker: Combatant,
	attack: Attack,
	target: Combatant,
	move: Types.Move,
	hitboxIndex: number,
	elapsed: number,
	seen: { unknown }
): boolean
	local bubble = bubbleOf(target)
	if not bubble then
		return false
	end
	local attackerX, attackerY = attacker.position()
	local targetX, targetY = target.position()
	local onGround = Clash.isGrounded(move) and isGrounded(attacker)
	local slackY = if onGround then ShieldConfig.SEEN_SLACK_GROUND else ShieldConfig.SEEN_SLACK_Y
	local dx = attackerX - targetX
	local ahead = placeOf(attacker, attack) - targetX
	local dy = attackerY - targetY
	local x = targetX + Shield.seenOffset(seen[1], dx, ahead, ShieldConfig.SEEN_SLACK_X)
	local y = targetY + Shield.seenOffset(seen[2], dy, dy, slackY)
	local charge = attack.charge or 0
	local from, to = Moves.window(move, move.hitboxes[hitboxIndex], charge)
	local claimed = seen[3]
	local tick = if type(claimed) == "number" and claimed == claimed then claimed + charge else elapsed + 1
	local shapes = {}
	for _, index in Moves.activeHitboxes(move, math.clamp(math.floor(tick), from, to), charge) do
		if Moves.groupOf(move.hitboxes[index]) == Moves.groupOf(move.hitboxes[hitboxIndex]) then
			table.insert(shapes, Hitboxes.place(move.hitboxes[index], x, y, attack.facing))
		end
	end
	return Shield.pierces(shapes, Hitboxes.hurtRects(targetX, targetY, hurtboxOf(target, nowTicks())), bubble)
end

-- Cette méthode permet de savoir si une explosion perce le bouclier levé d'un combattant lorsqu'elle le touche : le serveur en connaît le
-- centre exact.
local function blastPierces(x: number, y: number, radius: number, target: Combatant): boolean
	local bubble = bubbleOf(target)
	if not bubble then
		return false
	end
	local targetX, targetY = target.position()
	local blast = { shape = "circle", x = x, y = y, radius = radius, halfWidth = 0, halfHeight = 0 }
	return Shield.pierces({ blast }, Hitboxes.hurtRects(targetX, targetY, hurtboxOf(target, nowTicks())), bubble)
end

-- Cette méthode permet de traiter un coup porté lorsqu'un client le signale : fenêtre active, portée et état de
-- la cible sont contrôlés, puis le serveur ajoute les dégâts, calcule l'éjection et la fait appliquer à la cible
-- (ou le fait bloquer par son bouclier). Une cible n'est touchée qu'une fois par groupe de
-- zones du coup (coups multiples). `number` : numéro que son client donne au coup, seulement renvoyé avec sa pause (issue #105) ;
-- `claimed` : où il se voyait par rapport à sa cible, et à quel tick du coup (issue #146).
local function onHit(
	player: Player,
	attacker: Combatant,
	targetModel: unknown,
	hitboxIndex: unknown,
	number: unknown,
	claimed: { unknown }
)
	local current = attacks[player]
	-- Un coup aérien fini au sol ne touche plus, même annoncé dans la tolérance de sa fenêtre
	local attack = if current and not current.freeAt then current else nil
	local target = combatantOf(targetModel)
	local attackerModel = modelInPlay(attacker)
	if not attack or not target or not attackerModel or target == attacker or not MatchService.isPlaying() then
		probe(
			string.format(
				"coup porté de %s ignoré : pas de coup en cours, cible inconnue ou partie finie",
				attacker.name
			)
		)
		return
	end
	local model = modelInPlay(target)
	if not model or model:FindFirstChild(CombatConfig.SPAWN_SHIELD_NAME) then
		probe(
			string.format(
				"coup porté de %s sur %s ignoré : cible hors jeu ou invulnérable",
				attacker.name,
				target.name
			)
		)
		if model then
			countRefused(attacker, target, attack, hitboxIndex)
		end
		return
	end
	probe(string.format("coup porté reçu de %s sur %s (zone %s)", attacker.name, target.name, tostring(hitboxIndex)))
	local move = kitOf(attacker, attack)[attack.moveId]
	trustHit(attack, move, hitboxIndex)
	local elapsed = elapsedOf(attack)
	local attackerX, attackerY = attacker.position()
	local targetX, targetY = target.position()
	local hurtbox = hurtboxOf(target, nowTicks())
	local others = otherPlaces(target, nowTicks())
	local ok, reason = HitValidation.checkHit(
		move,
		hitboxIndex,
		elapsed,
		attack.facing,
		attackerX,
		attackerY,
		targetX,
		targetY,
		hurtbox,
		attack.charge,
		attack.startX,
		{ lead = attack.runLead, others = others }
	)
	-- Le croisement passe avant les corps. Plausible, le coup dit aussi où était son auteur : au contact de sa cible
	local swing = swingOf(attacker, 0)
	if swing and ok then
		-- Sa cible telle qu'il a pu la voir : un corps qui plongeait s'est peut-être déjà redressé ou retourné
		local _, against = attackOf(target.id)
		local seen = {}
		for _, place in others do
			for _, rect in Hitboxes.hurtRects(place.x, targetY, place.hurtbox) do
				table.insert(seen, rect)
			end
		end
		local rects = Hitboxes.hurtRects(placeOf(target, against), targetY, hurtbox)
		swing = Clash.touching(swing, hitboxIndex :: number, rects, seen)
		-- Telle qu'elle est avant ce coup : ses groupes déjà touchés sont copiés aussi (coup multiple)
		swing.struck = table.clone(swing.struck)
		swing.struck[target.id] = table.clone(swing.struck[target.id] or {})
	end
	if clashBeforeHit(attacker, target, swing) then
		probe(string.format("coup porté de %s sur %s refusé : attaque annulée", attacker.name, target.name))
		return
	end
	-- Le corps de la cible qu'il fait tourner frappe les autres, pas elle
	local swinging = isSwinging(attacker, attack, target)
	-- Une projection ne frappe que pendant la prise, au retard du réseau près ; tout autre coup, que hors d'une prise
	local holding = not swinging and (holds[attacker.id] ~= nil or Moves.THROWS[attack.moveId] == true)
	if holding or heldBy[attacker.id] or isIntangible(target, nowTicks()) then
		local Reasons = HitValidation.Reasons
		local cause = if holding
			then Reasons.Holding
			elseif heldBy[attacker.id] then Reasons.Held
			else Reasons.Intangible
		probe(string.format("%s de %s sur %s refusé : %s", move.label, attacker.name, target.name, cause))
		if cause == Reasons.Intangible then
			countRefused(attacker, target, attack, hitboxIndex)
		end
		return
	end
	if not ok then
		probe(string.format("%s de %s sur %s refusé : %s", move.label, attacker.name, target.name, reason or "?"))
		countRefused(attacker, target, attack, hitboxIndex)
		return
	end
	local hitbox = move.hitboxes[hitboxIndex :: number]
	local group = Moves.groupOf(hitbox)
	local struck = attack.struck[target.id] or {}
	if struck[group] then
		return
	end
	struck[group] = true
	attack.struck[target.id] = struck

	local hit = Moves.chargedHit(Moves.hitOf(move, hitbox), attack.charge)
	local label = string.format("%s de %s", move.label, attacker.name)
	if attack.riposte then
		hit = Counter.riposteHit(hit, attack.riposte)
		label ..= string.format(" (%.1f points rendus)", hit.damage)
	elseif attack.charge then
		label ..= string.format(" (charge %d ticks, dégâts %.1f)", attack.charge, hit.damage)
	end
	local shape = Hitboxes.place(hitbox, attackerX, attackerY, attack.facing)
	local effect = { predictedBy = player, shape = shape }
	local side = Explosion.side(attackerX, targetX, attack.facing)
	local pierces = strikePierces(attacker, attack, target, move, hitboxIndex :: number, elapsed, claimed)
	local _, hitlag, undo =
		applyStrike(attacker, target, model, hit, attack.use, attack.facing, side, label, effect, pierces)
	if swing then
		-- Ce coup prouve que sa zone était active, même arrivé un peu avant ou après elle sur l'horloge du serveur
		swing.tick = math.clamp(swing.tick, Moves.window(move, hitbox))
	end
	rememberTaken(attacker, target, swing, attack.use, hitlag, undo)
	freezeStrike(attacker, attack, elapsed, hitlag)
	announceFreeze(attackerModel, hitlag)
	-- Son client s'est figé d'après ce qu'il croit infliger : il reçoit la vraie durée, le serveur n'a pas à deviner la sienne
	if remote and typeof(number) == "number" then
		remote:FireClient(player, CombatConfig.ACTION_PAUSE, number, hitlag)
	end
end

-- Cette méthode permet de retrouver l'objet d'un lanceur qui explose lorsque son client l'annonce : le plus ancien
-- de ce coup, pas encore explosé, dont l'âge vu par le serveur est celui annoncé (WINDOW_TOLERANCE_TICKS près).
local function findThrown(attacker: Combatant, slot: string, age: number, now: number): ThrownObject?
	local objects: { ThrownObject } = thrown[attacker.id] or {}
	for _, object in objects do
		if not object.consumed and object.slot == slot then
			local elapsed = now - object.spawnAt
			if math.abs(elapsed - age) <= CombatConfig.WINDOW_TOLERANCE_TICKS then
				return object
			end
		end
	end
	return nil
end

-- Cette méthode permet de juger où explose un objet annoncé à l'âge `age` lorsque le serveur rejoue son trajet
-- (issue #29) : un objet de contact peut exploser plus tôt que la fin de son trajet (sur un combattant), jamais plus
-- tard ; un autre (bombe) seulement à sa fin, et pas hors des limites. Retourne le point de l'explosion, ou nil.
local function explosionPoint(object: ThrownObject, age: number, stage: StageTypes.Stage): Projectile.State?
	local def = object.def
	local tolerance = CombatConfig.WINDOW_TOLERANCE_TICKS
	local full = Projectile.replay(def, object.x, object.y, object.facing, stage, def.lifetime)
	if age > full.age + tolerance or not Projectile.explodes(full) and age >= full.age - tolerance then
		return nil
	elseif not def.contact and math.abs(age - full.age) > tolerance then
		return nil
	end
	if age >= full.age then
		return full
	end
	return Projectile.replay(def, object.x, object.y, object.facing, stage, age)
end

-- Cette méthode permet de traiter un objet qui explose lorsque son lanceur le signale (issue #29) : l'objet doit être
-- en jeu et son trajet, rejoué depuis son départ, doit pouvoir finir là (explosionPoint). L'explosion est annoncée aux
-- autres clients, puis chaque combattant signalé (EXPLOSION_MAX_TARGETS au plus) la prend s'il est en jeu, ni
-- invulnérable ni intangible, et dans la zone vue par le serveur (RANGE_TOLERANCE près) ; le lanceur, si l'explosion le
-- touche aussi, la prend dès que le serveur le voit dans la zone, signalé ou non. Le lanceur n'est pas figé. `contact` : celui que
-- l'objet a percuté, si le serveur le voit bien contre lui (CONTACT_TOLERANCE près) ; il part dans le sens du vol.
local function onExplode(attacker: Combatant, slot: unknown, age: unknown, listed: unknown, contact: unknown)
	local stage = currentStage
	if typeof(slot) ~= "string" or typeof(age) ~= "number" or age ~= age or not stage or not modelInPlay(attacker) then
		return
	end
	local now = nowTicks()
	if MatchService.isPlaying() then
		clashObjects(attacker)
	end
	pruneThrown(attacker.id, now, false)
	local object = findThrown(attacker, slot, age, now)
	local point = if object then explosionPoint(object, math.floor(age), stage) else nil
	if not object or not point then
		probe(string.format("explosion de %s (%s) refusée : aucun objet n'a pu exploser là", attacker.name, slot))
		return
	end
	object.consumed = true
	local def = object.def
	local explosion = def.explosion
	local attackerModel = attacker.model()
	if attackerModel then
		stamp += 1
		attackerModel:SetAttribute(
			SpecialConfig.EXPLOSION_ATTRIBUTE,
			string.format("%d:%s:%.2f:%.2f", stamp, slot, point.x, point.y)
		)
	end
	if not MatchService.isPlaying() then
		return
	end
	-- Combattants signalés (sans doublon), puis le lanceur si l'explosion le touche aussi
	local victims: { Combatant } = {}
	local seen: { [string]: boolean } = {}
	if typeof(listed) == "table" then
		for index, entry in listed :: { any } do
			if index > SpecialConfig.EXPLOSION_MAX_TARGETS then
				break
			end
			local target = combatantOf(entry)
			if target and not seen[target.id] and target ~= attacker then
				seen[target.id] = true
				table.insert(victims, target)
			end
		end
	end
	local label = string.format("%s de %s", def.label, attacker.name)
	local reach = Projectile.rect(point, SpecialConfig.CONTACT_TOLERANCE)
	for _, target in victims do
		local model = modelInPlay(target)
		local x, y = target.position()
		local rects = Hitboxes.hurtRects(x, y, hurtboxOf(target, now))
		for _, place in otherPlaces(target, now) do
			for _, rect in Hitboxes.hurtRects(place.x, y, place.hurtbox) do
				table.insert(rects, rect)
			end
		end
		if not model or model:FindFirstChild(CombatConfig.SPAWN_SHIELD_NAME) then
			continue
		elseif isIntangible(target, now) then
			probe(string.format("%s sur %s refusée : %s", label, target.name, HitValidation.Reasons.Intangible))
		elseif not Explosion.reaches(point.x, point.y, explosion.radius, rects, CombatConfig.RANGE_TOLERANCE) then
			probe(string.format("%s sur %s refusée : %s", label, target.name, HitValidation.Reasons.OutOfRange))
		else
			local struck = false
			for _, rect in if model == contact then rects else {} do
				struck = struck or Projectile.overlaps(reach, rect)
			end
			applyStrike(
				attacker,
				target,
				model,
				explosion.hit,
				object.use,
				object.facing,
				Explosion.sideOf(point, x, struck),
				label,
				{ quiet = true },
				blastPierces(point.x, point.y, explosion.radius, target)
			)
		end
	end
	if explosion.hurtsOwner and attackerModel and not attackerModel:FindFirstChild(CombatConfig.SPAWN_SHIELD_NAME) then
		local x, y = attacker.position()
		local rects = Hitboxes.hurtRects(x, y, hurtboxOf(attacker, now))
		local reached = Explosion.reaches(point.x, point.y, explosion.radius, rects, nil, bubbleOf(attacker))
		if not isIntangible(attacker, now) and reached then
			applyStrike(
				attacker,
				attacker,
				attackerModel,
				explosion.hit,
				object.use,
				object.facing,
				Explosion.side(point.x, x, object.facing),
				label,
				{ quiet = true },
				blastPierces(point.x, point.y, explosion.radius, attacker)
			)
		end
	end
end

-- Cette méthode permet de frapper un combattant avec le coup d'un combattant simulé par le serveur (mannequin) lorsque
-- sa simulation le voit toucher : la cible doit être en jeu, ni invulnérable ni intangible. `use` : son exécution (newUse),
-- pour l'usure ; `shape` : la zone qui touche, où se pose l'éclat ; `pierces` : il touche ce qui dépasse d'un bouclier levé. Retourne
-- l'arrêt sur image à subir si le coup a été appliqué (bloqué compris), nil sinon.
function CombatService.serverHit(
	attacker: Combatant,
	targetId: string,
	hit: Types.Hit,
	use: Staleness.Use,
	facing: number,
	label: string,
	shape: Hitboxes.Shape?,
	pierces: boolean?
): number?
	local target = combatants[targetId]
	if not target or target == attacker or not modelInPlay(attacker) or not MatchService.isPlaying() then
		return nil
	end
	local model = modelInPlay(target)
	if not model or model:FindFirstChild(CombatConfig.SPAWN_SHIELD_NAME) or isIntangible(target, nowTicks()) then
		return nil
	end
	if holds[attacker.id] or heldBy[attacker.id] then
		return nil
	end
	if clashBeforeHit(attacker, target) then
		return nil
	end
	local attackerX = attacker.position()
	local targetX = target.position()
	local side = Explosion.side(attackerX, targetX, facing)
	local swing = swingOf(attacker, 0)
	local effect = { shape = shape }
	local _, hitlag, undo = applyStrike(attacker, target, model, hit, use, facing, side, label, effect, pierces)
	rememberTaken(attacker, target, swing, use, hitlag, undo)
	announceFreeze(attacker.model(), hitlag)
	return hitlag
end

-- Cette méthode permet de faire exploser l'objet d'un combattant simulé par le serveur (mannequin) lorsque sa simulation
-- le voit finir : annoncé aux clients, il touche chaque combattant en jeu dans sa zone, ni invulnérable ni intangible. `use` :
-- l'exécution du coup qui l'a lancé ; `contactId` : celui que l'objet a percuté.
function CombatService.serverExplosion(
	attacker: Combatant,
	slot: string,
	object: Projectile.State,
	use: Staleness.Use,
	contactId: string?
)
	local attackerModel = modelInPlay(attacker)
	if not attackerModel then
		return
	end
	stamp += 1
	attackerModel:SetAttribute(
		SpecialConfig.EXPLOSION_ATTRIBUTE,
		string.format("%d:%s:%.2f:%.2f", stamp, slot, object.x, object.y)
	)
	if not MatchService.isPlaying() then
		return
	end
	local explosion = object.def.explosion
	local label = string.format("%s de %s", object.def.label, attacker.name)
	local now = nowTicks()
	for _, target in combatants do
		local model = modelInPlay(target)
		local x, y = target.position()
		local rects = Hitboxes.hurtRects(x, y, hurtboxOf(target, now))
		local protected = not model or model:FindFirstChild(CombatConfig.SPAWN_SHIELD_NAME) or isIntangible(target, now)
		if model and not protected and (target ~= attacker or explosion.hurtsOwner) then
			if Explosion.reaches(object.x, object.y, explosion.radius, rects, nil, bubbleOf(target)) then
				applyStrike(
					attacker,
					target,
					model,
					explosion.hit,
					use,
					object.facing,
					Explosion.sideOf(object, x, target.id == contactId),
					label,
					{ quiet = true },
					blastPierces(object.x, object.y, explosion.radius, target)
				)
			end
		end
	end
end

-- Cette méthode permet de lister les cibles d'un combattant simulé par le serveur (mannequin) lorsqu'il porte un coup :
-- les autres combattants en jeu, là où le serveur les voit, sauf les invulnérables et les intangibles.
function CombatService.targetsFor(id: string): {
	{
		id: any,
		x: number,
		y: number,
		hurtbox: Types.Hurtbox,
		grabbable: boolean?,
		bubble: Hitboxes.Shape?,
	}
}
	local targets = {}
	local now = nowTicks()
	for otherId, other in combatants do
		local model = if otherId ~= id then modelInPlay(other) else nil
		if model and not model:FindFirstChild(CombatConfig.SPAWN_SHIELD_NAME) and not isIntangible(other, now) then
			local x, y = other.position()
			table.insert(targets, {
				id = otherId,
				x = x,
				y = y,
				hurtbox = hurtboxOf(other, now),
				grabbable = false,
				bubble = bubbleOf(other),
			})
		end
	end
	return targets
end

-- Cette méthode permet de traiter une saisie annoncée lorsqu'un client dit avoir attrapé une cible : la saisie
-- doit être en cours, dans sa fenêtre, la cible à portée (marges serrées), en jeu, ni invulnérable, ni intangible,
-- ni déjà prise dans une prise. Acceptée, la prise commence : durée du maintien selon le pourcentage de la cible,
-- confirmée au teneur, et la cible est placée devant lui. Refusée, le teneur lâche (récupération de sa saisie).
local function onGrab(player: Player, attacker: Combatant, targetModel: unknown, hitboxIndex: unknown)
	local Reasons = HitValidation.Reasons
	-- Cette méthode permet de refuser la saisie lorsqu'un contrôle échoue : le teneur la lâche.
	local function refuse(reason: string)
		probe(string.format("saisie de %s refusée : %s", attacker.name, reason))
		if remote then
			remote:FireClient(player, CombatConfig.ACTION_GRAB_REFUSED)
		end
	end
	local attack = attacks[player]
	local target = combatantOf(targetModel)
	local attackerModel = modelInPlay(attacker)
	if not attack or not attackerModel then
		refuse(Reasons.NoMove)
		return
	elseif not target or target == attacker or not MatchService.isPlaying() then
		refuse(Reasons.OutOfRange)
		return
	end
	local model = modelInPlay(target)
	local now = nowTicks()
	if not model or model:FindFirstChild(CombatConfig.SPAWN_SHIELD_NAME) or attack.struck[target.id] ~= nil then
		refuse(Reasons.OutOfRange)
		return
	elseif holds[attacker.id] then
		refuse(Reasons.Holding)
		return
	elseif heldBy[attacker.id] then
		refuse(Reasons.Held)
		return
	elseif holds[target.id] or heldBy[target.id] or ledgeHeld[target.id] or Downed.isLying(downOf(target), now) then
		refuse(Reasons.NotGrabbable)
		return
	elseif isIntangible(target, now) then
		refuse(Reasons.Intangible)
		return
	end
	local tuning = CombatTuning.current()
	local move = attacker.character.moves[attack.moveId]
	local elapsed = (os.clock() - attack.startedAt) * MovementConfig.TICK_RATE - attack.hitlag
	local attackerX, attackerY = attacker.position()
	local targetX, targetY = target.position()
	local ok, reason = HitValidation.checkGrab(
		move,
		hitboxIndex,
		elapsed,
		attack.facing,
		attackerX,
		attackerY,
		targetX,
		targetY,
		hurtboxOf(target, now),
		tuning.grab.rangeScale,
		otherPlaces(target, now)
	)
	if not ok then
		refuse(reason or "?")
		return
	end

	local percent = MatchService.percent(target.id)
	local limit = Defense.holdLimit(percent, tuning.grab)
	local hold = Defense.newHold(attacker.id, target.id, attack.facing, now, limit)
	holds[attacker.id] = hold
	heldBy[target.id] = attacker.id
	engaged[attacker.id], engaged[target.id] = true, true
	attack.struck[target.id] = { [1] = true }
	-- Saisi, le bouclier tombe
	local entry = guards[target.id]
	if entry then
		local guard = guardOf(target, tuning)
		guard.frozenUntil = -math.huge
		if guard.up then
			Shield.lower(guard)
			CombatService.announceShield(model, nil)
		end
		-- Sonné, il l'est encore moins : la prise l'en sort
		Shield.mend(guard, tuning.shield)
		clearBreak(target.id, model)
	end
	local x, y = Defense.anchor(attackerX, attackerY, attack.facing, move.holdDistance or 0)
	announceGrab(attackerModel, DefenseConfig.KIND_HOLD)
	announceGrab(model, DefenseConfig.KIND_HELD)
	probe(
		string.format(
			"saisie de %s sur %s à %d %% : maintien %d ticks (%.2f s), écart %.2f studs",
			attacker.name,
			target.name,
			percent,
			limit,
			limit / MovementConfig.TICK_RATE,
			math.abs(targetX - attackerX)
		)
	)
	if remote then
		remote:FireClient(player, CombatConfig.ACTION_HOLD, limit)
	end
	lastAirDodge[target.id] = nil
	-- La saisie passe au travers du contre
	counters[target.id] = nil
	stopAttack(target.id, model)
	setDown(target, nil)
	if struckCallback then
		struckCallback(target.id)
	end
	target.grabbed(x, y, -attack.facing, limit)
end

-- Cette méthode permet de compter un appui de matraquage lorsque le client du combattant tenu l'annonce : il
-- écourte le maintien, au rythme maximal permis (Defense.mash).
local function onMash(defender: Combatant)
	local entry = guards[defender.id]
	if entry and breaks[defender.id] and not heldBy[defender.id] then
		-- Sonné après une casse : chaque appui l'écourte (issue #146)
		local stats = CombatTuning.current().shield
		Shield.mash(entry.guard, nowTicks(), CombatConfig.START_TOLERANCE_TICKS, stats)
		return
	end
	local holderId = heldBy[defender.id]
	local hold = if holderId then holds[holderId] else nil
	if hold and Defense.mash(hold, nowTicks(), CombatTuning.current().grab) then
		probe(
			string.format(
				"matraquage de %s : fin du maintien dans %.0f ticks",
				defender.name,
				Defense.releaseAt(hold) - nowTicks()
			)
		)
	end
end

-- Cette méthode permet de traiter un petit coup du maintien lorsque le teneur l'annonce : une prise est en cours et
-- le précédent a pu finir ; la cible prend ses dégâts, sans éjection.
local function onPummel(attacker: Combatant)
	local hold = holds[attacker.id]
	local grab = attacker.character.moves[Moves.Slots.Grab]
	local pummel = grab and grab.pummel
	local now = nowTicks()
	local ok, reason = HitValidation.checkPummel(hold, now, pummel)
	if not ok or not hold or not pummel then
		probe(string.format("petit coup de %s refusé : %s", attacker.name, reason or "?"))
		return
	end
	hold.lastPummel = now
	local target = combatants[hold.targetId]
	if target then
		local before = MatchService.percent(target.id)
		local percent = math.min(before + pummel.damage, CombatConfig.MAX_PERCENT)
		MatchService.setPercent(target.id, percent)
		local model = target.model()
		if model then
			announceStrike(target, model, hurtboxOf(target, now), hold.facing, 0, 0, false, nil)
		end
		probe(
			string.format("petit coup de %s sur %s : %.1f %% -> %.1f %%", attacker.name, target.name, before, percent)
		)
	end
	announce(attacker.model(), CombatConfig.MOVE_ATTRIBUTE, DefenseConfig.PUMMEL_MOVE)
end

-- Cette méthode permet de traiter une esquive aérienne lorsqu'un client l'annonce (`directed` : dans une direction,
-- ou sur place) : hors d'une éjection reçue, d'un coup en cours et d'une prise, pas plus souvent que permis ;
-- acceptée, le serveur retient sa fenêtre intangible et l'annonce aux autres clients (pose, intangibilité).
local function onAirDodge(player: Player, combatant: Combatant, directed: unknown)
	local model = modelInPlay(combatant)
	if not model then
		return
	end
	local tuning = CombatTuning.current()
	local guard = guardOf(combatant, tuning)
	local now = nowTicks()
	local attack = attacks[player]
	local elapsed = if attack then (os.clock() - attack.startedAt) * MovementConfig.TICK_RATE else 0
	local ok, reason = HitValidation.checkAirDodge(
		now,
		guard.stunnedUntil,
		lastAirDodge[combatant.id] or -math.huge,
		tuning.dodge,
		kitOf(combatant, attack),
		if attack then attack.moveId else nil,
		elapsed,
		if attack then attack.charge else nil,
		if attack then attack.freeAt else nil
	)
	if ok and now < guard.brokenUntil - CombatConfig.START_TOLERANCE_TICKS then
		ok, reason = false, HitValidation.Reasons.ShieldBroken
	elseif ok and isFrozen(combatant, guard, now) then
		ok, reason = false, HitValidation.Reasons.ShieldFrozen
	elseif ok and Downed.isBusy(downOf(combatant), now) then
		ok, reason = false, HitValidation.Reasons.Down
	elseif ok and (holds[combatant.id] or heldBy[combatant.id]) then
		ok, reason = false, HitValidation.Reasons.Holding
	end
	if not ok then
		probe(string.format("esquive aérienne refusée à %s : %s", combatant.name, reason or "?"))
		return
	end
	lastAirDodge[combatant.id] = now
	counters[combatant.id] = nil
	dodges[combatant.id] = HitValidation.dodgeWindow(now, nil, tuning.dodge)
	announce(
		model,
		CombatConfig.MOVE_ATTRIBUTE,
		if directed == true then DefenseConfig.AIR_DODGE_DIRECTED_MOVE else DefenseConfig.AIR_DODGE_MOVE
	)
end

-- Cette méthode permet de faire partir une projection lorsque sa préparation est écoulée sur l'horloge du
-- serveur : la cible tenue prend les dégâts et l'éjection de la projection (réglage en vigueur), la prise finit. Usée, elle
-- fait moins de dégâts mais éjecte comme une fraîche (règle de la référence).
local function resolveThrow(hold: Defense.Hold, holder: Combatant, target: Combatant)
	local tuning = CombatTuning.current()
	local move = holder.character.moves[hold.throwSlot :: string]
	local hit = Defense.throwHit(move.hit :: Types.Hit, tuning.grab)
	local holderX = holder.position()
	local targetX = target.position()
	local side = if targetX > holderX then 1 elseif targetX < holderX then -1 else hold.facing
	local use = hold.throwUse :: Staleness.Use
	local factor = CombatService.freezeUse(use)
	local before = MatchService.percent(target.id)
	local percent = Knockback.percentAfter(before, Staleness.hit(hit, factor))
	local full = Knockback.percentAfter(before, hit)
	local launch = Knockback.launch(hit, full, target.character.movement.weight, hold.facing, hold.facing, tuning)
	-- Dans la référence, une projection part sans pause (issue #105)
	launch.hitlag = 0
	recordUse(use)
	local _, attack = attackOf(holder.id)
	if attack and attack.moveId == hold.throwSlot then
		attack.thrown = { targetId = target.id, till = nowTicks() + CombatConfig.WINDOW_TOLERANCE_TICKS }
	end
	endHold(hold, nil, nil)
	local entry = guards[target.id]
	if entry then
		entry.guard.stunnedUntil = nowTicks() + launch.hitlag + launch.hitstun
	end
	MatchService.setPercent(target.id, percent)
	announceFreeze(holder.model(), launch.hitlag)
	announceFreeze(target.model(), launch.hitlag)
	knockDown(target, launch)
	announceStun(target.model(), launch)
	local label = string.format("%s de %s sur %s à %d %%", move.label, holder.name, target.name, before)
	local wear = wearText(hit.damage, factor)
	probe(string.format("%s : %d %% -> %d %%, étourdi %d ticks, %s", label, before, percent, launch.hitstun, wear))
	lastAirDodge[target.id] = nil
	ledgeGrabs[target.id] = nil
	local model = target.model()
	if model then
		announceStrike(target, model, hurtboxOf(target, nowTicks()), side, launch.vx, launch.vy, false, nil)
	end
	EffectsService.quake(QuakeConfig.Forces.Throw)
	target.launch(launch, label)
end

-- Cette méthode permet de traiter ce qu'un combattant fait au rebord lorsque son client l'annonce (ou que le
-- mannequin le simule) : accroche (`kind` Hang, avec le bloc et le côté du rebord), puis la façon de le quitter.
-- L'accroche doit être plausible (Ledge.checkGrab), hors d'une prise, et le rebord libre : un seul combattant par
-- rebord, un rebord tenu se refuse (le client, dont l'annonce a croisé celle de l'occupant, lâche). Acceptée, elle
-- donne l'intangibilité du nombre d'accroches vu par le serveur. Le quitter libère le rebord et donne l'intangibilité
-- de la façon choisie ; l'attaque de remontée est retenue pour autoriser son coup. Une accroche refusée ne donne
-- rien.
function CombatService.ledge(combatant: Combatant, kind: unknown, platform: unknown, side: unknown)
	local model = modelInPlay(combatant)
	local stage = currentStage
	if not model or not stage or typeof(kind) ~= "string" then
		return
	end
	local id = combatant.id
	local now = nowTicks()
	local stats = CombatTuning.current().ledge
	local Kinds = LedgeConfig.Kinds
	if kind == Kinds.Hang then
		if holds[id] or heldBy[id] then
			probe(string.format("accroche de %s refusée : %s", combatant.name, HitValidation.Reasons.Holding))
			return
		end
		local x, y = combatant.position()
		local ledge, reason = Ledge.checkGrab(stage, platform, side, x, y, combatant.character.movement)
		if not ledge then
			probe(string.format("accroche de %s refusée : %s", combatant.name, reason or "?"))
			return
		end
		local key = Ledge.key(ledge)
		local occupantId = ledgeOccupants[key]
		local occupant = if occupantId and occupantId ~= id then combatants[occupantId] else nil
		if occupant then
			probe(string.format("accroche de %s refusée : rebord %s tenu par %s", combatant.name, key, occupant.name))
			combatant.ledgeRefused(ledge.platform, ledge.side)
			return
		end
		announceHelpless(model, false)
		setDown(combatant, nil)
		releaseLedge(id)
		counters[id] = nil
		ledgeOccupants[key] = id
		ledgeHeld[id] = key
		local grabs = (ledgeGrabs[id] or 0) + 1
		ledgeGrabs[id] = grabs
		local ticks = Ledge.intangibleTicks(Kinds.Hang, stats, grabs)
		ledgeWindows[id] = { from = now, to = now + ticks }
		announceLedge(model, Kinds.Hang, ticks, key)
		probe(
			string.format(
				"%s accroché au rebord %s : accroche %d, intangible %d ticks",
				combatant.name,
				key,
				grabs,
				ticks
			)
		)
		return
	end
	-- Le quitter : seulement le rebord que le serveur lui connaît (accroche refusée, ou déjà éjecté : rien)
	if not ledgeHeld[id] then
		return
	end
	local key = ledgeHeld[id]
	releaseLedge(id)
	if kind == Kinds.Drop then
		announceLedge(model, nil)
		probe(string.format("%s lâche le rebord %s", combatant.name, key))
		return
	end
	local ticks = Ledge.intangibleTicks(kind, stats)
	if ticks > 0 then
		ledgeWindows[id] = { from = now, to = now + ticks }
	end
	if kind == Kinds.Attack then
		ledgeAttackAt[id] = now
	end
	announceLedge(model, kind, ticks, key)
	probe(string.format("%s quitte le rebord %s : %s, intangible %d ticks", combatant.name, key, kind, ticks))
end

-- Cette méthode permet de juger la plus ancienne annonce au sol d'un combattant : acceptée, elle est retenue, montrée aux autres et
-- donne son intangibilité. Retourne faux si elle attend encore.
local function judgeDown(combatant: Combatant, stage: StageTypes.Stage, kind: unknown, prone: boolean): boolean
	local now = nowTicks()
	local x, y = combatant.position()
	local verdict, following, reason = Downed.judge(downOf(combatant), kind, now, stage, x, y, prone)
	if verdict == Downed.Verdicts.Waiting then
		return false
	elseif verdict == Downed.Verdicts.Refused then
		probe(string.format("%s au sol, %s refusé : %s", combatant.name, tostring(kind), reason or "?"))
		return true
	end
	local _, intangible = Downed.timing(kind :: string)
	if intangible > 0 and following then
		downWindows[combatant.id] = { from = following.at, to = following.at + intangible }
	else
		downWindows[combatant.id] = nil
	end
	-- La suite de la file reste valable : seule une autre cause de changement la vide (setDown)
	local queue = downQueues[combatant.id]
	setDown(combatant, following)
	downQueues[combatant.id] = queue
	if kind == DownConfig.Kinds.Crash then
		EffectsService.quake(QuakeConfig.Forces.Crash, (attackOf(combatant.id)))
	end
	local late = if following then following.at - now else 0
	probe(
		string.format(
			"%s au sol : %s dans %.0f ticks, intangible %d ticks",
			combatant.name,
			kind :: string,
			late,
			intangible
		)
	)
	return true
end

-- Cette méthode permet de juger dans l'ordre les annonces au sol en attente d'un combattant, jusqu'à la première qui doit encore
-- attendre ; plus rien n'attend s'il n'est plus mis à terre.
local function drainDowns(combatant: Combatant, stage: StageTypes.Stage)
	local queue = downQueues[combatant.id]
	while queue and queue[1] and downOf(combatant) and judgeDown(combatant, stage, queue[1].kind, queue[1].prone) do
		table.remove(queue, 1)
	end
	if not queue or #queue == 0 or not downOf(combatant) then
		downQueues[combatant.id] = nil
	end
end

-- Cette méthode permet de traiter ce qu'un combattant mis à terre annonce (ou que le mannequin simule) : écrasement, rattrapage,
-- relevé, roulade, attaque, ou fin. Ce que le serveur ne voit pas encore (corps en retard) attend son tour, dans l'ordre.
function CombatService.down(combatant: Combatant, kind: unknown, prone: unknown)
	local stage = currentStage
	if not modelInPlay(combatant) or not stage then
		return
	elseif not downOf(combatant) then
		-- Déjà relevé pour le serveur (rebord, prise), ou jamais mis à terre
		if kind ~= DownConfig.Kinds.Free then
			probe(string.format("%s au sol, %s refusé : pas mis à terre", combatant.name, tostring(kind)))
		end
		return
	end
	local queue = downQueues[combatant.id] or {}
	-- Une fin encore en attente ne bloque pas la suite : l'annonce la plus récente dit mieux où il en est
	if queue[1] and queue[#queue].kind == DownConfig.Kinds.Free then
		table.remove(queue)
	end
	if #queue < DownConfig.QUEUE_MAX then
		table.insert(queue, { kind = kind, prone = prone == true })
	end
	downQueues[combatant.id] = queue
	drainDowns(combatant, stage)
end

-- Cette méthode permet de rejuger les annonces au sol en attente à chaque image serveur, et d'effacer du modèle celle d'un
-- combattant relevé depuis assez longtemps.
local function updateDowns()
	local stage = currentStage
	if not stage then
		return
	end
	for id in downQueues do
		local combatant = combatants[id]
		if combatant and modelInPlay(combatant) then
			drainDowns(combatant, stage)
		else
			downQueues[id] = nil
		end
	end
	for id, entry in downs do
		local combatant = combatants[id]
		if not combatant then
			downs[id] = nil
		elseif Downed.isOver(entry.record, nowTicks()) then
			setDown(combatant, nil)
		end
	end
end

-- Cette méthode permet d'oublier qu'un combattant simulé par le serveur (mannequin) est à terre lorsqu'on le replace debout.
function CombatService.standUp(combatant: Combatant)
	downWindows[combatant.id] = nil
	setDown(combatant, nil)
end

-- Cette méthode permet de suivre les rebords à chaque image serveur : un combattant vu posé sur un bloc repart de
-- zéro accroche, et le rebord d'un combattant sorti du jeu redevient libre.
local function updateLedges()
	local stage = currentStage
	if not stage then
		return
	end
	for id in ledgeGrabs do
		local combatant = combatants[id]
		if not combatant then
			ledgeGrabs[id] = nil
		elseif not ledgeHeld[id] then
			local x, y = combatant.position()
			if Ledge.isGrounded(stage, x, y, combatant.character.movement) then
				ledgeGrabs[id] = nil
			end
		end
	end
	for id in ledgeHeld do
		local combatant = combatants[id]
		if not combatant or not modelInPlay(combatant) then
			if combatant then
				announceLedge(combatant.model(), nil)
			end
			releaseLedge(id)
		end
	end
end

-- Cette méthode permet de surveiller les prises à chaque image serveur : projection dont la préparation est
-- écoulée, maintien arrivé à son terme, partie finie, ou l'un des deux sorti du jeu (l'autre est libéré).
local function updateHolds()
	local now = nowTicks()
	for _, hold in holds do
		local holder, target = combatants[hold.holderId], combatants[hold.targetId]
		local holderIn = holder ~= nil and modelInPlay(holder) ~= nil
		local targetIn = target ~= nil and modelInPlay(target) ~= nil
		if not holderIn or not targetIn or not MatchService.isPlaying() then
			releaseHold(hold, "sortie du jeu ou fin de partie")
		elseif hold.throwAt and now >= hold.throwAt then
			resolveThrow(hold, holder :: Combatant, target :: Combatant)
		elseif Defense.isOver(hold, now) then
			releaseHold(hold, string.format("maintien écoulé (%d ticks, %d retirés)", hold.limit, hold.mashed))
		end
	end
end

-- Cette méthode permet d'annoncer la chute impuissante d'un joueur lorsque son client l'entame (`flag` vrai) ou la
-- finit (faux : sol) ; elle est refusée accroché à un rebord ou pris dans une prise, où il ne peut pas la subir.
local function onHelpless(combatant: Combatant, flag: unknown)
	if typeof(flag) ~= "boolean" then
		return
	end
	local id = combatant.id
	if flag and (ledgeHeld[id] or holds[id] or heldBy[id]) then
		return
	end
	announceHelpless(combatant.model(), flag)
	probe(string.format("%s : chute impuissante %s", combatant.name, if flag then "commencée" else "finie"))
end

-- Cette méthode permet de déclarer un combattant lorsqu'il rejoint le jeu : il peut dès lors être touché, et s'il
-- est tenu par un joueur (`player`), porter des coups.
function CombatService.register(combatant: Combatant, player: Player?)
	combatants[combatant.id] = combatant
	histories[combatant.id] = nil
	if player then
		playerIds[player] = combatant.id
	end
end

-- Cette méthode permet de repartir d'une vie intacte lorsqu'un combattant en perd une ou qu'une partie recommence ; changer
-- de personnage n'y suffit pas. L'usure de ses coups survit à une vie perdue.
function CombatService.startLife(id: string)
	engaged[id] = nil
end

-- Cette méthode permet de savoir si la vie en cours d'un combattant est entamée lorsqu'il demande un autre personnage : un
-- coup ou une prise, donné ou reçu.
function CombatService.isEngaged(id: string): boolean
	return engaged[id] == true
end

-- Cette méthode permet de savoir si un joueur a lancé un coup depuis l'heure `since` (os.clock) lorsqu'on cherche s'il a quitté son
-- socle de réapparition.
function CombatService.actedSince(player: Player, since: number): boolean
	local attack = attacks[player]
	return attack ~= nil and attack.startedAt > since
end

-- Cette méthode permet de savoir si un objet lancé vole encore lorsqu'un joueur demande un autre personnage : le sien
-- disparaîtrait, celui d'un autre serait esquivé.
local function objectInFlight(now: number): boolean
	for _, list in thrown do
		for _, object in list do
			if not object.consumed and now - object.spawnAt <= object.def.lifetime then
				return true
			end
		end
	end
	return false
end

-- Cette méthode permet de donner ce qui empêche un joueur de bouger librement lorsqu'il demande un autre personnage (nil :
-- rien) : prise, rebord, étourdissement, bouclier, coup ou esquive en cours, objet en vol.
function CombatService.occupation(id: string, player: Player): string?
	local combatant = combatants[id]
	if not combatant then
		return nil
	end
	local now = nowTicks()
	if holds[id] or heldBy[id] then
		return "prise"
	elseif ledgeHeld[id] then
		return "rebord"
	elseif now < (rebounds[id] or now) then
		return "recul"
	elseif Downed.isBusy(downOf(combatant), now) then
		return "au sol"
	end
	local entry = guards[id]
	if entry and entry.model == combatant.model() then
		if now < math.max(entry.guard.stunnedUntil, entry.guard.brokenUntil) then
			return "étourdi"
		elseif entry.guard.up then
			return "bouclier"
		end
	end
	local attack = attacks[player]
	local move = if attack then kitOf(combatant, attack)[attack.moveId] else nil
	if attack and move then
		-- Smash en charge : sa durée n'est pas encore connue, la plus longue compte
		local charge = attack.charge or (if move.chargeable then CombatConfig.SMASH_CHARGE_MAX_TICKS else nil)
		local elapsed = (os.clock() - attack.startedAt) * MovementConfig.TICK_RATE
		-- Coup aérien posé : libre à la fin de sa récupération, avant ou après la durée du coup
		if elapsed < (attack.freeAt or Moves.duration(move, charge) + attack.hitlag) then
			return "coup en cours"
		end
	end
	if isIntangible(combatant, now) then
		return "esquive"
	end
	return if objectInFlight(now) then "objet en vol" else nil
end

-- Cette méthode permet d'oublier ce qu'un combattant faisait (prise, coup, bouclier, esquive, rebord, objets lancés)
-- lorsqu'il quitte le jeu ou change de personnage en pleine action.
function CombatService.reset(id: string, player: Player?)
	local holding = holds[id] or (if heldBy[id] then holds[heldBy[id]] else nil)
	if holding then
		releaseHold(holding, "combattant retiré")
	end
	announceHelpless(combatants[id] and combatants[id].model(), false)
	clearBreak(id, combatants[id] and combatants[id].model())
	guards[id] = nil
	dodges[id] = nil
	counters[id] = nil
	lastAirDodge[id] = nil
	releaseLedge(id)
	ledgeGrabs[id] = nil
	ledgeAttackAt[id] = nil
	thrown[id] = nil
	rebounds[id] = nil
	taken[id] = nil
	trails[id] = nil
	downWindows[id] = nil
	if combatants[id] then
		setDown(combatants[id], nil)
	end
	if player then
		attacks[player] = nil
	end
end

-- Cette méthode permet de retirer un combattant du combat lorsqu'il quitte le jeu.
function CombatService.unregister(id: string, player: Player?)
	CombatService.reset(id, player)
	combatants[id] = nil
	engaged[id] = nil
	histories[id] = nil
	if player then
		playerIds[player] = nil
	end
end

-- Cette méthode permet de rendre un combattant invulnérable le temps prévu lorsqu'il réapparaît : un ForceField
-- visible, que la validation des coups et les clients reconnaissent. `duration` (secondes) : ce qu'il en reste à un joueur qui
-- change de personnage, par défaut la durée entière.
function CombatService.shield(model: Model, duration: number?)
	local previous = model:FindFirstChild(CombatConfig.SPAWN_SHIELD_NAME)
	if previous then
		previous:Destroy()
	end
	announceHelpless(model, false)
	local shield = Instance.new("ForceField")
	shield.Name = CombatConfig.SPAWN_SHIELD_NAME
	shield.Parent = model
	task.delay(duration or CombatConfig.RESPAWN_INVULNERABILITY, function()
		shield:Destroy()
	end)
end

-- Cette méthode permet d'envoyer une éjection au client d'un joueur lorsqu'un coup l'a touché : c'est sa
-- simulation qui l'applique.
function CombatService.sendLaunch(player: Player, launch: Types.Launch)
	local event = ReplicatedStorage:FindFirstChild(CombatConfig.REMOTE) :: RemoteEvent
	local action, impulse = CombatConfig.ACTION_LAUNCH, launch.impulse
	event:FireClient(player, action, impulse.force, impulse.angle, impulse.direction, launch.hitlag)
end

-- Cette méthode permet d'envoyer un coup bloqué au client d'un joueur lorsque son bouclier l'a encaissé : c'est sa
-- simulation qui l'applique.
function CombatService.sendBlock(player: Player, block: Types.Block)
	local event = ReplicatedStorage:FindFirstChild(CombatConfig.REMOTE) :: RemoteEvent
	event:FireClient(player, CombatConfig.ACTION_BLOCK, block.vx, block.stun, block.hitlag, block.shield, block.broken)
end

-- Cette méthode permet d'annoncer au client d'un joueur que son contre a pris lorsque le serveur l'a jugé : c'est sa
-- simulation qui lance la riposte (emplacement, regard, dégâts à rendre, arrêt sur image).
function CombatService.sendCounter(player: Player, slot: string, facing: number, damage: number, hitlag: number)
	local event = ReplicatedStorage:FindFirstChild(CombatConfig.REMOTE) :: RemoteEvent
	event:FireClient(player, CombatConfig.ACTION_COUNTER, slot, facing, damage, hitlag)
end

-- Cette méthode permet d'annoncer au client d'un joueur que son attaque est annulée lorsque le serveur l'a jugé (modèle de
-- l'adversaire, nil pour un objet) : c'est sa simulation qui le fige, puis le fait reculer.
function CombatService.sendRebound(player: Player, opponent: Model?, rebound: Types.Rebound)
	local event = ReplicatedStorage:FindFirstChild(CombatConfig.REMOTE) :: RemoteEvent
	local action = CombatConfig.ACTION_REBOUND
	event:FireClient(player, action, opponent, rebound.hitlag, rebound.ticks, rebound.vx, rebound.slot, rebound.undo)
end

-- Cette méthode permet d'annoncer au client d'un joueur que son objet est annulé lorsqu'une attaque l'a croisé (emplacement
-- du coup, âge en ticks) : il le retire sans explosion.
function CombatService.sendObjectCancelled(player: Player, slot: string, age: number)
	local event = ReplicatedStorage:FindFirstChild(CombatConfig.REMOTE) :: RemoteEvent
	event:FireClient(player, CombatConfig.ACTION_OBJECT_CANCELLED, slot, age)
end

-- Attaque d'un joueur vue par un combattant de debug : ce qui l'identifie, où est son auteur, le coup, son tick (charge comprise) et sa
-- charge (nil : pas encore annoncée)
export type Seen = { key: number, x: number, move: Types.Move, tick: number, charge: number? }

-- Cette méthode permet de donner l'attaque du joueur le plus proche de `x` lorsque le mannequin de test cherche à lui répondre
-- (debug Studio) ; nil si personne n'a encore frappé.
function CombatService.attackNear(x: number): Seen?
	local best: Seen?, distance = nil, math.huge
	for player, id in playerIds do
		local combatant, attack = combatants[id], attacks[player]
		if combatant and attack and modelInPlay(combatant) then
			local at = combatant.position()
			local gap = math.abs(at - x)
			if gap < distance then
				distance = gap
				best = {
					key = attack.startedAt,
					x = at,
					move = kitOf(combatant, attack)[attack.moveId],
					tick = (os.clock() - attack.startedAt) * MovementConfig.TICK_RATE + 1,
					charge = attack.charge,
				}
			end
		end
	end
	return best
end

-- Cette méthode permet d'annoncer au client d'un joueur qu'il est saisi lorsque le serveur accepte la saisie :
-- c'est sa simulation qui le place devant son teneur et le tient.
function CombatService.sendHeld(player: Player, x: number, y: number, facing: number, limit: number)
	local event = ReplicatedStorage:FindFirstChild(CombatConfig.REMOTE) :: RemoteEvent
	event:FireClient(player, CombatConfig.ACTION_HELD, x, y, facing, limit)
end

-- Cette méthode permet d'annoncer au client d'un joueur la fin de sa prise sans projection lorsque le serveur la
-- décide (poussée, ticks sans contrôle).
function CombatService.sendRelease(player: Player, vx: number, lag: number)
	local event = ReplicatedStorage:FindFirstChild(CombatConfig.REMOTE) :: RemoteEvent
	event:FireClient(player, CombatConfig.ACTION_RELEASE, vx, lag)
end

-- Cette méthode permet de faire lâcher au combattant d'un joueur un rebord que le serveur lui refuse (déjà tenu) :
-- c'est sa simulation qui l'applique (bloc et côté du rebord, pour ne rien faire s'il l'a déjà quitté).
function CombatService.sendLedgeRefused(player: Player, platform: number, side: number)
	local event = ReplicatedStorage:FindFirstChild(CombatConfig.REMOTE) :: RemoteEvent
	event:FireClient(player, CombatConfig.ACTION_LEDGE_REFUSED, platform, side)
end

-- Cette méthode permet de donner les rebords tenus par un autre que `exceptId` (Ledge.key -> vrai) lorsque le
-- serveur simule un combattant (mannequin) : il ne peut pas s'y accrocher.
function CombatService.blockedLedges(exceptId: string): { [string]: boolean }
	local blocked = {}
	for key, occupantId in ledgeOccupants do
		if occupantId ~= exceptId then
			blocked[key] = true
		end
	end
	return blocked
end

-- Cette méthode permet d'ouvrir le combat lorsque le serveur démarre sur `stage` : elle crée le RemoteEvent et
-- traite les annonces des clients, dont chaque argument est contrôlé.
function CombatService.start(stage: StageTypes.Stage)
	currentStage = stage
	local event = Instance.new("RemoteEvent")
	event.Name = CombatConfig.REMOTE
	remote = event
	event.OnServerEvent:Connect(function(player, action, first, second, third, fourth, fifth, sixth)
		local id = playerIds[player]
		local attacker = if id then combatants[id] else nil
		if not attacker then
			return
		end
		if action == CombatConfig.ACTION_START then
			if onStart(player, attacker, first, second, third) then
				judgeLateStart(attacker)
			end
		elseif action == CombatConfig.ACTION_HIT then
			onHit(player, attacker, first, second, third, { fourth, fifth, sixth })
		elseif action == CombatConfig.ACTION_CHARGE then
			onCharge(player, attacker, first)
		elseif action == CombatConfig.ACTION_SHIELD then
			onShield(player, attacker, first, second)
		elseif action == CombatConfig.ACTION_GRAB then
			onGrab(player, attacker, first, second)
		elseif action == CombatConfig.ACTION_MASH then
			onMash(attacker)
		elseif action == CombatConfig.ACTION_PUMMEL then
			onPummel(attacker)
		elseif action == CombatConfig.ACTION_AIR_DODGE then
			onAirDodge(player, attacker, first)
		elseif action == CombatConfig.ACTION_LEDGE then
			CombatService.ledge(attacker, first, second, third)
		elseif action == CombatConfig.ACTION_DOWN then
			CombatService.down(attacker, first, second)
		elseif action == CombatConfig.ACTION_HELPLESS then
			onHelpless(attacker, first)
		elseif action == CombatConfig.ACTION_EXPLODE then
			onExplode(attacker, first, second, third, fourth)
		elseif action == CombatConfig.ACTION_END then
			onEnd(player, attacker, first, second)
		elseif action == CombatConfig.ACTION_RECOVERED then
			onRecovered(player, attacker)
		end
	end)
	event.Parent = ReplicatedStorage

	-- Nouvelle partie : tous les coups sont frais
	MatchService.onRestart(function()
		table.clear(histories)
	end)
	Players.PlayerRemoving:Connect(function(player)
		attacks[player] = nil
	end)
	RunService.Heartbeat:Connect(updateHolds)
	RunService.Heartbeat:Connect(updateLedges)
	RunService.Heartbeat:Connect(updateDowns)
	RunService.Heartbeat:Connect(updateGuards)
	RunService.Heartbeat:Connect(updateUses)
	RunService.Heartbeat:Connect(updateTrails)
	RunService.Heartbeat:Connect(updateClashes)
end

return CombatService
