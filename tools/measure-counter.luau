-- Mesure le contre d'un personnage (issue #75) en rejouant la simulation de combat sur le stage du jeu : durées, ce que rend
-- la riposte pour plusieurs coups reçus (dégâts, éjection de l'attaquant à 0, 50 et 100 %), sa portée, et la chute avec et
-- sans contre. Usage, depuis la racine du dépôt :
--   lune run tools/measure-counter.luau [id]
-- Les valeurs imprimées sont celles à reporter dans docs/combat.md et dans la PR.
local process = require("@lune/process")

local Loader = require("../tests/lib/Loader")

local loader = Loader.new()
local Characters = loader:require("src/shared/Characters")
local Hitboxes = loader:require("src/shared/Combat/Hitboxes")
local CombatConfig = loader:require("src/shared/CombatConfig")
local Counter = loader:require("src/shared/Combat/Counter")
local EjectionMeter = loader:require("src/shared/Combat/EjectionMeter")
local Fighter = loader:require("src/shared/Combat/Fighter")
local Knockback = loader:require("src/shared/Combat/Knockback")
local MovementConfig = loader:require("src/shared/MovementConfig")
local Moves = loader:require("src/shared/Combat/Moves")
local StageGeometry = loader:require("src/shared/StageGeometry")
local Stages = loader:require("src/shared/Stages")

local id = process.args[1] or "Chud"
local character = Characters[id]
local slot = Moves.Slots.SpecialDown
local move = character and character.moves[slot]
if not move or not move.counter then
	print("Pas de contre : " .. id)
	process.exit(1)
end

local STAGE = Stages.Main
local TUNING = CombatConfig.TUNING
local DT = MovementConfig.TICK_DURATION
local ATTACKER = Characters.Novice
local PERCENTS = { 0, 50, 100 }
local counter = move.counter
local riposte = counter.riposte
local NEUTRAL = { moveX = 0, run = false, jump = false, down = false, up = false, attack = false, special = false }
local COUNTER = table.clone(NEUTRAL)
COUNTER.down = true
COUNTER.special = true

-- Cette méthode permet de suivre l'éjection d'un attaquant inerte au centre du sol lorsqu'il prend `hit` à `percent` %.
local function ejection(hit, percent: number)
	local target = Fighter.step(Fighter.newState(0, 0, -1, ATTACKER, STAGE), NEUTRAL, ATTACKER, STAGE)
	local after = Knockback.percentAfter(percent, hit)
	local launch = Knockback.launch(hit, after, ATTACKER.movement.weight, 1, 1, TUNING)
	local meter = EjectionMeter.new()
	EjectionMeter.begin(meter, 0, 0, launch, "")
	target = Fighter.applyHit(target, launch)
	while true do
		target = Fighter.step(target, NEUTRAL, ATTACKER, STAGE)
		local outside = StageGeometry.isOutsideBlastZone(STAGE, target.body.x, target.body.y)
		local record = EjectionMeter.push(meter, target, outside)
		if record then
			return record
		end
	end
end

-- Cette méthode permet de trouver le premier pourcentage qui sort un attaquant inerte des limites pour un coup rendu.
local function killPercent(hit): string
	local low, high = 0, 300
	if not ejection(hit, high).ko then
		return "au-delà de 300 %"
	end
	while high - low > 1 do
		local middle = (low + high) // 2
		if ejection(hit, middle).ko then
			high = middle
		else
			low = middle
		end
	end
	return high .. " %"
end

print(
	string.format(
		"%s (%s) : préparation %d, fenêtre %d, récupération %d ticks (%.2f s) ; %s %d / %d / %d (%.2f s)",
		move.label,
		id,
		move.startup,
		move.active,
		move.recovery,
		Moves.duration(move) * DT,
		riposte.label,
		riposte.startup,
		riposte.active,
		riposte.recovery,
		Moves.duration(riposte) * DT
	)
)
print("")
print("Renvoi, attaquant Novice inerte au centre du sol (éloignement, vitesse d'éjection) :")
print("")
print("| Coup reçu | Dégâts reçus | Dégâts rendus | 0 % | 50 % | 100 % | Sortie |")
print("|---|---|---|---|---|---|---|")
local full = CombatConfig.SMASH_CHARGE_MAX_TICKS
local kit = ATTACKER.moves
for _, received in
	{
		{ name = "Direct", hit = kit.GroundNeutral.hit },
		{ name = "Explosion de la fusée", hit = kit.SpecialNeutral.projectile.explosion.hit },
		{ name = "Coup d'élan", hit = kit.TiltForward.hit },
		{ name = "Frappe lourde", hit = kit.SmashForward.hit },
		{ name = "Coup de bélier, charge pleine", hit = Moves.chargedHit(kit.SmashUp.hit, full) },
	}
do
	local hit = Counter.riposteHit(riposte.hit, Counter.returned(received.hit.damage, counter))
	local cells = {}
	for _, percent in PERCENTS do
		local record = ejection(hit, percent)
		local distance = if record.ko then "sorti" else string.format("%.1f studs", record.distance)
		table.insert(cells, string.format("%s (%.0f studs/s)", distance, record.speed))
	end
	print(
		string.format(
			"| %s | %g | %g | %s | %s |",
			received.name,
			received.hit.damage,
			hit.damage,
			table.concat(cells, " | "),
			killPercent(hit)
		)
	)
end

-- Portée : pieds de l'attaquant au plus loin, au centième
local function reach(moves, slotName: string, state): number
	local best = 0
	for step = 0, 800 do
		local x = step / 100
		local target = { id = "t", x = x, y = 0, hurtbox = Hitboxes.hurtbox(ATTACKER.hurtboxes) }
		if #Fighter.detectHits(state, moves, { target }) > 0 then
			best = x
		end
	end
	assert(best > 0, slotName .. " ne touche rien")
	return best
end
local ready = Fighter.applyCounter(Fighter.newState(0, 0, 1, character, STAGE), character, slot, 1, 10, 0)
for _ = 1, riposte.startup + 1 do
	ready = Fighter.step(ready, NEUTRAL, character, STAGE)
end
print("")
print(string.format("Portée de la riposte : attaquant debout à %.2f studs au plus", reach(character, slot, ready)))

print("")
print("Chute pendant tout le contre, depuis 60 studs de haut (studs, vitesse à la fin de la fenêtre et du coup) :")
print("")
print("| Départ | Contre | Descente | Avancée | Vitesse en fin de fenêtre | Vitesse à la fin |")
print("|---|---|---|---|---|---|")
for _, start in
	{
		{ name = "au repos", vx = 0, vy = 0 },
		{ name = "chute au plus vite, dérive d'un saut", vx = character.movement.jumpDriftSpeed, vy = -character.movement.maxFallSpeed },
		{ name = "saut haut qui part, dérive d'un saut", vx = character.movement.jumpDriftSpeed, vy = character.movement.jumpSpeed },
	}
do
	for _, mode in { "sans", "avec", "avec, second du même passage" } do
		local state = Fighter.step(Fighter.newState(0, 60, 1, character, STAGE), NEUTRAL, character, STAGE)
		if mode == "avec, second du même passage" then
			state.counterAirSeq = -1
		end
		state.body.vx, state.body.vy = start.vx, start.vy
		local x, y = state.body.x, state.body.y
		local top, atWindow = y, 0
		for tick = 1, Moves.duration(move) do
			state = Fighter.step(state, if tick == 1 and mode ~= "sans" then COUNTER else NEUTRAL, character, STAGE)
			top = math.max(top, state.body.y)
			if tick == move.startup + move.active then
				atWindow = state.body.vy
			end
		end
		print(
			string.format(
				"| %s | %s | %.1f (sommet %+.1f) | %.1f | %.1f | %.1f |",
				start.name,
				mode,
				y - state.body.y,
				top - y,
				state.body.x - x,
				atWindow,
				state.body.vy
			)
		)
	end
end

print("")
print("Coups vers le haut : cible debout touchée devant au plus loin, premier tick actif (studs) :")
print("")
print("| Coup | Novice | " .. id .. " |")
print("|---|---|---|")
for _, upward in { "TiltUp", "SmashUp" } do
	local cells = {}
	for _, one in { ATTACKER, character } do
		local state = Fighter.newState(0, 0, 1, one, STAGE)
		state.moveId = upward
		state.moveTick = one.moves[upward].startup + 1
		table.insert(cells, string.format("%.2f", reach(one, upward, state)))
	end
	print(string.format("| %s | %s |", upward, table.concat(cells, " | ")))
end
