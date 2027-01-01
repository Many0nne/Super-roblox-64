-- Échange entre deux combattants simulés tick par tick, sans réseau, pour les tests et les mesures qui dépendent des deux corps à la
-- fois (coup multiple, saut puis attaque) : chaque coup porté fige les deux et éjecte la cible, avec les règles du jeu. Chargé par
-- Loader:require, rend une fonction qui reçoit le contexte de chargement.
return function(loader)
	local CombatConfig = loader:require("src/shared/CombatConfig")
	local Fighter = loader:require("src/shared/Combat/Fighter")
	local Knockback = loader:require("src/shared/Combat/Knockback")
	local Shield = loader:require("src/shared/Combat/Shield")

	local TUNING = CombatConfig.TUNING
	local NEUTRAL = { moveX = 0, run = false, jump = false, down = false, attack = false }
	local Duel = {}

	-- Cette méthode permet de placer un combattant en l'air, à `x`, `y`, avec un élan vertical, lorsqu'un essai commence en plein saut.
	function Duel.aloft(character, stage, x: number, y: number, vy: number?)
		local state = Fighter.newState(x, y, 1, character, stage)
		state.body.grounded = false
		state.body.vy = vy or 0
		return state
	end

	-- Cette méthode permet de jouer `ticks` ticks d'un échange. `options` : `inputs(tick)` et `guard(tick)` donnent les entrées de
	-- l'attaquant et de la cible ; `percent` : celui de la cible au départ ; `watch(tick, attaquant, cible)` est appelé après chaque tick.
	-- Retourne les coups portés (tick, tick du coup, dégâts, zone, bloqué), les deux états et le pourcentage final.
	function Duel.run(stage, attacker, attackerKit, target, targetKit, ticks: number, options)
		local percent, blows = options.percent or 0, {}
		for tick = 1, ticks do
			local input = options.inputs and options.inputs(tick) or NEUTRAL
			attacker = Fighter.step(attacker, input, attackerKit, stage, TUNING)
			target = Fighter.step(target, options.guard and options.guard(tick) or NEUTRAL, targetKit, stage, TUNING)
			local body = target.body
			local victim = {
				id = "cible",
				x = body.x,
				y = body.y,
				hurtbox = Fighter.hurtbox(target, targetKit),
				bubble = Fighter.bubble(target, TUNING),
			}
			for _, strike in Fighter.detectHits(attacker, attackerKit, { victim }) do
				local hit = strike.hit
				local blocked = strike.blocked
				local side = if body.x >= attacker.body.x then 1 else -1
				if blocked then
					target = Fighter.applyBlock(target, Shield.block(hit, target.shield, side, TUNING, percent))
				else
					percent = Knockback.percentAfter(percent, hit)
					local weight = targetKit.movement.weight
					local facing = attacker.body.facing
					local launch = Knockback.launch(hit, percent, weight, facing, side, TUNING, body.grounded)
					target = Fighter.applyHit(target, launch, TUNING)
				end
				attacker = Fighter.registerHit(attacker, "cible", Knockback.hitlag(hit.damage, TUNING), strike.group)
				table.insert(blows, {
					tick = tick,
					moveTick = attacker.moveTick,
					damage = hit.damage,
					zone = strike.hitbox,
					blocked = blocked,
				})
			end
			if options.watch then
				options.watch(tick, attacker, target)
			end
		end
		return blows, attacker, target, percent
	end

	return Duel
end
