-- Combat de bots rejoué sans Studio (issue #145) : chacun avance par Shared.Combat.Fighter, les coups sont appliqués comme le fait
-- le serveur (dégâts, éjection, bouclier, contre, objets), sans l'usure ni les croisements. Sert aux tests et à tools/measure-bots.
-- Chargé par Loader:require, rend une fonction qui reçoit le contexte de chargement et retourne de quoi monter une arène.
return function(loader)
	local Brain = loader:require("src/shared/Bots/Brain")
	local BotConfig = loader:require("src/shared/Bots/BotConfig")
	local Characters = loader:require("src/shared/Characters")
	local CombatConfig = loader:require("src/shared/CombatConfig")
	local Downed = loader:require("src/shared/Combat/Downed")
	local Drills = loader:require("src/shared/Bots/Drills")
	local Explosion = loader:require("src/shared/Combat/Explosion")
	local Fighter = loader:require("src/shared/Combat/Fighter")
	local Hitboxes = loader:require("src/shared/Combat/Hitboxes")
	local Knockback = loader:require("src/shared/Combat/Knockback")
	local Projectile = loader:require("src/shared/Combat/Projectile")
	local Shield = loader:require("src/shared/Combat/Shield")
	local StageGeometry = loader:require("src/shared/StageGeometry")
	local stage = loader:require("src/shared/Stages").Main
	local TUNING = CombatConfig.TUNING

	-- Invulnérabilité et délai de réapparition, en ticks
	local SHIELDED = CombatConfig.RESPAWN_INVULNERABILITY * 60
	local ABSENT = loader:require("src/shared/GameConfig").RESPAWN_DELAY * 60
	local Rebirth = loader:require("src/shared/Combat/Rebirth")

	local Arena = { stage = stage, Fighter = Fighter }

	-- Cette méthode permet de monter une arène ; `seed` : graine du hasard de tous ses bots.
	function Arena.new(seed: number)
		return { tick = 0, seed = seed, fighters = {} }
	end

	-- Cette méthode permet de faire entrer un combattant. `behavior` nil : il ne touche à rien ; `level` : table de niveau de « se bat ».
	function Arena.join(arena, characterId: string, behavior: string?, level, x: number?, y: number?)
		local index = #arena.fighters + 1
		local spawn = stage.spawnPoints[index]
		local fighter = {
			id = "F" .. index,
			index = index,
			character = Characters[characterId],
			behavior = behavior,
			level = level,
			x = x or spawn.x,
			y = y or spawn.y,
			facing = spawn.facing,
			percent = 0,
			lives = 0,
			absent = 0,
			shielded = 0,
			objects = {},
			moveSeq = 0,
			stats = { falls = 0, suicides = 0, hits = 0, blocks = 0, damage = 0, moves = {}, jumps = 0 },
		}
		Arena.place(arena, fighter)
		table.insert(arena.fighters, fighter)
		return fighter
	end

	-- Cette méthode permet de poser un combattant à son départ, avec une mémoire neuve.
	function Arena.place(arena, fighter)
		fighter.lives += 1
		if fighter.lives == 1 then
			fighter.state = Fighter.newState(fighter.x, fighter.y, fighter.facing, fighter.character, stage, TUNING)
		else
			-- Après une vie perdue, il revient sur un socle
			local x = Rebirth.column(stage, fighter.index)
			fighter.state = Fighter.newRebirth(x, fighter.facing, fighter.character, stage, TUNING)
		end
		local seed = arena.seed * 7919 + fighter.index * 104729 + fighter.lives * 31
		fighter.brain, fighter.drill = Brain.newMemory(seed), Drills.newMemory(seed)
		fighter.percent, fighter.thrown = 0, false
		table.clear(fighter.objects)
	end

	-- Cette méthode permet de donner ce que les autres voient d'un combattant : les mêmes champs que Server.Bots.BotSight.
	local function sightOf(arena, fighter)
		local state = fighter.state
		return {
			id = fighter.id,
			x = state.body.x,
			y = state.body.y,
			facing = state.body.facing,
			character = fighter.character,
			moveSeq = fighter.moveSeq,
			move = fighter.move,
			shielding = Fighter.isShielding(state),
			invulnerable = fighter.shielded > arena.tick or Downed.isBreak(state.downKind),
			down = state.name == Fighter.States.Crash or state.name == Fighter.States.Downed,
			hanging = state.ledgePlatform ~= nil,
			dizzy = state.name == Fighter.States.ShieldBreak,
			percent = fighter.percent,
		}
	end

	-- Cette méthode permet de savoir si un combattant peut être touché à ce tick.
	local function isExposed(arena, fighter): boolean
		return fighter.absent == 0
			and fighter.shielded <= arena.tick
			and not Fighter.isIntangible(fighter.state, fighter.character, TUNING)
	end

	-- Cette méthode permet d'appliquer un coup : bloqué, contré ou reçu. Retourne l'arrêt sur image.
	-- `blocked` : la bulle l'arrête (sinon il touche ce qui en dépasse).
	local function land(arena, attacker, target, hit, facing: number, side: number, blocked: boolean): number
		local grounded = target.state.body.grounded
		if Fighter.isCountering(target.state, target.character) then
			local hitlag = Knockback.hitlag(hit.damage, TUNING)
			target.state = Fighter.applyCounter(
				target.state,
				target.character,
				target.state.moveId,
				if attacker.state.body.x >= target.state.body.x then 1 else -1,
				hit.damage,
				hitlag
			)
			target.stats.counters = (target.stats.counters or 0) + 1
			return hitlag
		elseif blocked then
			local block = Shield.block(hit, target.state.shield, side, TUNING, target.percent)
			target.state = Fighter.applyBlock(target.state, block, TUNING)
			target.stats.blocks += 1
			target.stats.breaks = (target.stats.breaks or 0) + if block.broken then 1 else 0
			return block.hitlag
		end
		target.percent = Knockback.percentAfter(target.percent, hit)
		target.thrown = true
		attacker.stats.hits += 1
		attacker.stats.damage += hit.damage
		local weight = target.character.movement.weight
		local launch = Knockback.launch(hit, target.percent, weight, facing, side, TUNING, grounded)
		target.state = Fighter.applyHit(target.state, launch, TUNING)
		return launch.hitlag
	end

	-- Cette méthode permet de porter les coups d'un combattant sur ceux qu'il touche à ce tick.
	local function strike(arena, fighter)
		local targets, byId = {}, {}
		for _, other in arena.fighters do
			if other ~= fighter and isExposed(arena, other) then
				local body = other.state.body
				local hurtbox = Fighter.hurtbox(other.state, other.character)
				local bubble = Fighter.bubble(other.state, TUNING)
				table.insert(targets, { id = other.id, x = body.x, y = body.y, hurtbox = hurtbox, bubble = bubble })
				byId[other.id] = other
			end
		end
		for _, entry in Fighter.detectHits(fighter.state, fighter.character, targets) do
			local target, body = byId[entry.id], fighter.state.body
			local side = Explosion.side(body.x, target.state.body.x, body.facing)
			local hitlag = land(arena, fighter, target, entry.hit, body.facing, side, entry.blocked)
			fighter.state = Fighter.registerHit(fighter.state, entry.id, hitlag, entry.group)
		end
	end

	-- Cette méthode permet de faire voler les objets d'un combattant, et de les faire exploser.
	local function fly(arena, fighter, previous)
		local slot, def = Fighter.projectileLaunch(previous, fighter.state, fighter.character, TUNING)
		if slot and def then
			local body = fighter.state.body
			table.insert(fighter.objects, { p = Projectile.spawn(def, body.x, body.y, body.facing), slot = slot })
		end
		for index = #fighter.objects, 1, -1 do
			local entry = fighter.objects[index]
			local p = Projectile.step(entry.p, stage)
			local contact = nil
			for _, other in arena.fighters do
				local body = other.state.body
				local rects = Hitboxes.hurtRects(body.x, body.y, Fighter.hurtbox(other.state, other.character))
				local meets = Projectile.meets(p, rects, Fighter.bubble(other.state, TUNING))
				if not contact and other ~= fighter and isExposed(arena, other) and meets then
					p, contact = Projectile.finish(p, Projectile.Ends.Hit), other
				end
			end
			entry.p = p
			if p.ended then
				table.remove(fighter.objects, index)
				fighter.state = Fighter.objectGone(fighter.state, entry.slot)
				local explosion = p.def.explosion
				for _, other in arena.fighters do
					local body = other.state.body
					local rects = Hitboxes.hurtRects(body.x, body.y, Fighter.hurtbox(other.state, other.character))
					local bubble = Fighter.bubble(other.state, TUNING)
					local radius = explosion.radius
					local concerned = other ~= fighter or explosion.hurtsOwner
					if Projectile.explodes(p) and concerned and isExposed(arena, other) then
						if Explosion.reaches(p.x, p.y, radius, rects, nil, bubble) then
							local side = Explosion.sideOf(p, body.x, other == contact)
							local blast =
								{ shape = "circle", x = p.x, y = p.y, radius = radius, halfWidth = 0, halfHeight = 0 }
							local blocked = Shield.judge({ blast }, rects, bubble) == Shield.Outcomes.Blocked
							land(arena, fighter, other, explosion.hit, p.facing, side, blocked)
						end
					end
				end
			end
		end
	end

	-- Cette méthode permet de donner les entrées d'un combattant à ce tick, décidées par son bot.
	local function inputOf(arena, fighter, sights)
		local input = { moveX = 0, run = false, jump = false, down = false, up = false, attack = false, shield = false }
		local others = {}
		for _, sight in sights do
			if sight.id ~= fighter.id then
				table.insert(others, sight)
			end
		end
		local world = { character = fighter.character, stage = stage, tick = arena.tick }
		if fighter.keys then
			fighter.keys(input, fighter, arena)
		elseif fighter.behavior == BotConfig.Behaviors.Fight then
			Brain.think(fighter.brain, fighter.state, input, others, world, fighter.level)
		elseif fighter.behavior then
			Drills.think(fighter.behavior, fighter.drill, fighter.state, input, others, world)
		end
		return input
	end

	-- Cette méthode permet de faire sortir un combattant des limites. Sans coup reçu depuis son dernier passage au sol ou au rebord,
	-- il s'est jeté seul.
	local function settle(arena, fighter)
		local body = fighter.state.body
		if fighter.state.rebirthTick then
			fighter.shielded = arena.tick + SHIELDED
		elseif StageGeometry.isOutsideBlastZone(stage, body.x, body.y) then
			fighter.stats.falls += 1
			if not fighter.thrown then
				fighter.stats.suicides += 1
			end
			fighter.absent = ABSENT
		elseif fighter.state.ledgePlatform or (body.grounded and fighter.state.hitstun + fighter.state.hitlag == 0) then
			fighter.thrown = false
		end
	end

	-- Cette méthode permet d'avancer l'arène d'un tick.
	function Arena.step(arena)
		arena.tick += 1
		local sights = {}
		for _, fighter in arena.fighters do
			if fighter.absent > 0 then
				fighter.absent -= 1
				if fighter.absent <= 0 then
					fighter.absent = 0
					Arena.place(arena, fighter)
				end
			end
			if fighter.absent == 0 then
				table.insert(sights, sightOf(arena, fighter))
			end
		end
		for _, fighter in arena.fighters do
			if fighter.absent == 0 then
				local previous = fighter.state
				fighter.input = inputOf(arena, fighter, sights)
				fighter.input.percent = fighter.percent
				fighter.state = Fighter.step(previous, fighter.input, fighter.character, stage, TUNING)
				local state = fighter.state
				if state.moveSeq ~= previous.moveSeq and state.moveId then
					fighter.moveSeq += 1
					fighter.move = state.moveId
					fighter.stats.moves[state.moveId] = (fighter.stats.moves[state.moveId] or 0) + 1
				end
				strike(arena, fighter)
				fly(arena, fighter, previous)
				settle(arena, fighter)
			end
		end
	end

	return Arena
end
