-- Vérifie ce que font les bots d'entraînement (issue #145) en les faisant jouer sans Studio (tests/lib/Arena.luau) : comportements
-- simples, retour sur le stage, combat, niveaux. Un bot ne rend que des entrées ; la simulation est celle de tout le monde.
return function(T, Loader)
	local loader = Loader.new()
	local Arena = loader:require("tests/lib/Arena")(loader)
	local BotConfig = loader:require("src/shared/Bots/BotConfig")
	local Brain = loader:require("src/shared/Bots/Brain")
	local Dice = loader:require("src/shared/Bots/Dice")
	local Fighter = loader:require("src/shared/Combat/Fighter")
	local Moves = loader:require("src/shared/Combat/Moves")
	local Reach = loader:require("src/shared/Bots/Reach")
	local blow = loader:require("tests/lib/Blow")(loader)
	local LEVELS = BotConfig.LEVELS
	local States = Fighter.States
	local floor = Arena.stage.platforms[1].rect

	-- Cette méthode permet de faire tourner une arène un certain temps ; `each` lit ce qui se passe à chaque tick.
	local function run(arena, ticks: number, each: (() -> ())?)
		for _ = 1, ticks do
			Arena.step(arena)
			if each then
				each()
			end
		end
	end

	T.describe("Bots d'entraînement", function()
		T.it("immobile : il ne bouge pas et n'attaque pas", function()
			local arena = Arena.new(1)
			local bot = Arena.join(arena, "Novice", "Idle", nil, 0, 0)
			Arena.join(arena, "Novice", nil, nil, 3, 0)
			run(arena, 300)
			T.expectEqual(bot.state.body.x, 0)
			T.expectEqual(bot.state.moveSeq, 0)
		end)

		T.it("marche : il va d'un bout à l'autre sans tomber", function()
			local arena = Arena.new(1)
			local bot = Arena.join(arena, "Novice", "Walk", nil, 0, 0)
			local left, right = 0, 0
			run(arena, 1200, function()
				T.expect(bot.state.body.grounded, "toujours au sol")
				left, right = math.min(left, bot.state.body.x), math.max(right, bot.state.body.x)
			end)
			T.expect(left < floor.left + 5 and right > floor.right - 5, string.format("de %.1f à %.1f", left, right))
		end)

		T.it("saute : des sauts hauts, sur place", function()
			local arena = Arena.new(1)
			local bot = Arena.join(arena, "Novice", "Jump", nil, 0, 0)
			local top = 0
			run(arena, 300, function()
				top = math.max(top, bot.state.body.y)
			end)
			T.expect(top > 14, "sommet " .. top)
			T.expectEqual(bot.state.body.x, 0)
		end)

		T.it("attaque : chaque coup au sol à son tour, vers le joueur", function()
			local arena = Arena.new(1)
			local bot = Arena.join(arena, "Novice", "Attack", nil, 0, 0)
			Arena.join(arena, "Novice", nil, nil, -20, 0)
			run(arena, BotConfig.ATTACK_PERIOD * 7)
			local slots = { "TiltForward", "TiltUp", "TiltDown", "SmashForward", "SmashUp", "SmashDown" }
			for _, slot in slots do
				T.expect((bot.stats.moves[slot] or 0) >= 1, slot)
			end
			T.expectEqual(bot.state.body.facing, -1)
		end)

		T.it("se protège : bouclier levé de près, baissé de loin, jamais cassé tout seul", function()
			local arena = Arena.new(1)
			local bot = Arena.join(arena, "Novice", "Shield", nil, 0, 0)
			local other = Arena.join(arena, "Novice", nil, nil, 5, 0)
			local up = 0
			run(arena, 1800, function()
				up += if Fighter.isShielding(bot.state) then 1 else 0
				T.expect(bot.state.name ~= States.ShieldBreak, "bouclier cassé")
			end)
			T.expect(up > 650, "levé " .. up .. " ticks sur 1800")
			other.state.body.x = 25
			run(arena, 60)
			T.expect(not Fighter.isShielding(bot.state), "personne de proche")
		end)

		T.it("sonné, un bot qui se bat appuie pour en sortir, d'autant plus vite qu'il est fort", function()
			local lasted = {}
			for index, level in { LEVELS.Easy, LEVELS.Medium, LEVELS.Hard } do
				local arena = Arena.new(1)
				local bot = Arena.join(arena, "Novice", "Fight", level, 0, 0)
				Arena.join(arena, "Novice", nil, nil, 40, 0)
				local broken = { vx = 0, stun = 490, hitlag = 0, shield = 30, broken = true }
				bot.state = Fighter.applyBlock(bot.state, broken)
				lasted[index] = 0
				run(arena, 640, function()
					lasted[index] += if bot.state.name == States.ShieldBreak then 1 else 0
				end)
			end
			local text = table.concat(lasted, " ; ")
			T.expect(lasted[1] < 450 and lasted[2] < lasted[1] - 30 and lasted[3] < lasted[2] - 30, text)
			T.expect(lasted[3] > 250, "à un rythme humain : " .. text)
		end)

		T.it(
			"ne laisse pas un bot qui se bat casser son bouclier seul, ni bloquer quand un smash le casserait",
			function()
				local arena = Arena.new(4)
				local bot = Arena.join(arena, "Novice", "Fight", LEVELS.Hard, 0, 0)
				Arena.join(arena, "Novice", "Attack", nil, 5, 0)
				run(arena, 3600, function()
					local up = Fighter.isShielding(bot.state) and bot.state.name == States.Shield
					T.expect(not (up and bot.state.ticksInState > 60), "tenu trop longtemps")
				end)
				T.expect((bot.stats.breaks or 0) == 0, "cassé " .. tostring(bot.stats.breaks))
			end
		)

		T.it("revient sur le stage après une éjection, sauf immobile", function()
			for _, behavior in { "Walk", "Jump", "Attack", "Shield" } do
				local arena = Arena.new(1)
				local bot = Arena.join(arena, "Novice", behavior, nil, floor.right - 2, 0)
				bot.state = Fighter.applyHit(bot.state, blow(70, 45, 30))
				run(arena, 600)
				T.expectEqual(bot.stats.falls, 0, behavior)
				T.expect(bot.state.body.y > -1, behavior)
			end
		end)
	end)

	T.describe("Bots : retour sur un socle", function()
		local RebirthConfig = loader:require("src/shared/RebirthConfig")

		-- Cette méthode permet de faire perdre une vie à un bot, puis de compter les ticks qu'il passe sur son socle.
		local function timeOnPedestal(seed: number, behavior: string, x: number): number
			local arena = Arena.new(seed)
			local bot = Arena.join(arena, "Novice", behavior, LEVELS.Medium, 0, 0)
			Arena.join(arena, "Novice", nil, nil, x, 0)
			bot.state.body.y = Arena.stage.blastZone.bottom - 1
			bot.state.body.grounded = false
			local ticks, seen = 0, false
			run(arena, 60 + RebirthConfig.MAX_TICKS, function()
				if bot.state.rebirthTick then
					seen, ticks = true, ticks + 1
				end
			end)
			T.expect(seen, "revenu sur un socle")
			T.expectEqual(bot.stats.falls, 1, "jugé une seule fois")
			return ticks
		end

		T.it("à l'entraînement, il en descend dès qu'il est debout, immobile compris", function()
			for _, behavior in { "Idle", "Walk", "Jump", "Attack", "Shield" } do
				local ticks = timeOnPedestal(1, behavior, 10)
				T.expect(ticks <= RebirthConfig.READY_TICK + 2, behavior .. " : " .. ticks .. " ticks")
			end
		end)

		T.it("« se bat » : il choisit son moment, attend si on le guette dessous, sans aller au bout", function()
			local FIGHT = BotConfig.FIGHT
			local times = {}
			for seed = 1, 6 do
				local free = timeOnPedestal(seed, "Fight", 20) - RebirthConfig.READY_TICK
				T.expect(free >= 1 and free <= FIGHT.rebirthTicks[2] + 2, "libre : " .. free)
				times[free] = true
				local watched = timeOnPedestal(seed, "Fight", 3) - RebirthConfig.READY_TICK
				T.expect(watched >= FIGHT.rebirthMax and watched <= FIGHT.rebirthMax + 2, "guetté : " .. watched)
			end
			local first = next(times)
			T.expect(next(times, first) ~= nil, "pas toujours le même moment")
		end)
	end)

	T.describe("Bot qui se bat", function()
		T.it("revient de chaque côté, à toutes les hauteurs jouables, et sans esquive aérienne", function()
			for _, id in { "Novice", "Chud" } do
				for _, side in { -1, 1 } do
					for _, from in { { 12, 10 }, { 20, 15 }, { 10, -4 }, { 28, 25 } } do
						local arena = Arena.new(3)
						local edge = if side > 0 then floor.right else floor.left
						local bot = Arena.join(arena, id, "Fight", LEVELS.Hard, edge + side * from[1], from[2])
						local label = string.format("%s %d, %d studs, hauteur %d", id, side, from[1], from[2])
						run(arena, 420, function()
							T.expect(bot.state.name ~= States.AirDodge, label)
						end)
						T.expectEqual(bot.stats.falls, 0, label)
					end
				end
			end
		end)

		T.it("ne se jette jamais dans le vide : deux minutes à trois, à chaque niveau", function()
			for index, level in BotConfig.LEVEL_ORDER do
				local arena = Arena.new(index)
				for _, id in { "Novice", "Chud", "Novice" } do
					Arena.join(arena, id, "Fight", LEVELS[level])
				end
				run(arena, 7200)
				for _, bot in arena.fighters do
					-- Facile et moyen ratent parfois leur retour après une accroche ; jamais plus d'une fois
					T.expect(bot.stats.suicides <= (if level == "Hard" then 0 else 1), level .. " " .. bot.id)
				end
			end
		end)

		T.it("atteint un joueur immobile, où qu'il soit, et le touche", function()
			for index, spot in { { -20, 0 }, { 20, 0 }, { -16, 10.6 }, { 0, 17.95 } } do
				local arena = Arena.new(index)
				local bot = Arena.join(arena, "Novice", "Fight", LEVELS.Medium, 5, 0)
				Arena.join(arena, "Novice", nil, nil, spot[1], spot[2])
				run(arena, 1200)
				T.expect(bot.stats.hits >= 1, string.format("cible en %d, %d", spot[1], spot[2]))
			end
		end)

		T.it("varie ses attaques", function()
			local arena = Arena.new(5)
			local bots = {}
			for _ = 1, 2 do
				table.insert(bots, Arena.join(arena, "Novice", "Fight", LEVELS.Hard))
			end
			run(arena, 10800)
			for _, bot in bots do
				local kinds, total, most = 0, 0, 0
				for slot, count in bot.stats.moves do
					if Moves.strikes(bot.character.moves[slot]) then
						kinds += 1
						total += count
						most = math.max(most, count)
					end
				end
				T.expect(kinds >= 9, "coups différents : " .. kinds)
				T.expect(most / total < 0.35, "coup le plus joué : " .. most .. " sur " .. total)
			end
		end)

		T.it("se protège, et le difficile plus que le facile", function()
			local up = {}
			for _, level in { "Easy", "Hard" } do
				up[level] = 0
				for seed = 1, 3 do
					local arena = Arena.new(seed)
					local bot = Arena.join(arena, "Novice", "Fight", LEVELS[level])
					Arena.join(arena, "Novice", "Fight", LEVELS.Medium)
					run(arena, 3600, function()
						up[level] += if Fighter.isShielding(bot.state) then 1 else 0
					end)
				end
			end
			T.expect(up.Hard > 60, "difficile : " .. up.Hard .. " ticks")
			T.expect(up.Hard > 2 * up.Easy, string.format("facile %d, difficile %d", up.Easy, up.Hard))
		end)

		T.it("classe les niveaux : chacun domine le précédent", function()
			for _, pair in { { "Easy", "Medium" }, { "Medium", "Hard" } } do
				local dealt = { 0, 0 }
				for seed = 1, 8 do
					local arena = Arena.new(seed)
					for _, level in pair do
						Arena.join(arena, "Novice", "Fight", LEVELS[level])
					end
					run(arena, 3600)
					for index, bot in arena.fighters do
						dealt[index] += bot.stats.damage
					end
				end
				local text = string.format("%s %d, %s %d", pair[1], dealt[1], pair[2], dealt[2])
				T.expect(dealt[2] > 1.3 * dealt[1], text)
			end
		end)

		T.it("ne réagit pas avant son temps de réaction", function()
			-- La cible change de côté d'un coup : il doit continuer vers l'ancienne place pendant `reaction` ticks
			local level = table.clone(LEVELS.Easy)
			level.wander = 0
			local character = loader:require("src/shared/Characters").Novice
			local memory = Brain.newMemory(1)
			local state = Fighter.newState(0, 0, 1, character, Arena.stage)
			local world = { character = character, stage = Arena.stage, tick = 0 }
			local sight = {
				id = "cible",
				x = 20,
				y = 0,
				facing = -1,
				character = character,
				moveSeq = 0,
				move = nil,
				shielding = false,
				invulnerable = false,
				down = false,
				hanging = false,
				dizzy = false,
				percent = 0,
			}
			-- Cette méthode permet de lire la direction que tient le bot à un tick, sur place.
			local function direction(): number
				memory.plan, memory.planUntil = Brain.Plans.Approach, math.huge
				local input = { moveX = 0, run = false, jump = false, down = false }
				Brain.think(memory, state, input, { table.clone(sight) }, world, level)
				return math.sign(input.moveX)
			end
			for _ = 1, 60 do
				direction()
			end
			T.expectEqual(direction(), 1)
			sight.x = -20
			for tick = 1, level.reaction do
				T.expectEqual(direction(), 1, "tick " .. tick)
			end
			local turned = false
			for _ = 1, 6 do
				turned = turned or direction() == -1
			end
			T.expect(turned, "il finit par se retourner")
		end)

		T.it(
			"ne lance pas de loin sa Ruée sur une cible qu'il devrait deviner, sauf si elle s'éloigne (#176)",
			function()
				local Movement = loader:require("src/shared/Movement")
				local character = loader:require("src/shared/Characters").Novice
				local level = { reaction = 0, eager = 1, guard = 0, wander = 0, aim = 0, pause = { 0, 0 } }
				local world = { character = character, stage = Arena.stage, tick = 0 }
				local start = floor.left + 5
				local state = Fighter.newState(start, 0, 1, character, Arena.stage)
				state.body.ground = Movement.States.Run

				-- Cette méthode permet de savoir si un bot en course attaque, face à une cible à `gap` studs qui bouge de `step` par tick.
				local function attacks(gap: number, step: number): boolean
					local memory = Brain.newMemory(1)
					for tick = 0, 40 do
						local sight = {
							id = "cible",
							x = start + gap + step * (tick % 8),
							y = 0,
							facing = -1,
							character = character,
							moveSeq = 0,
							shielding = false,
							invulnerable = false,
							down = false,
							hanging = false,
							percent = 0,
						}
						local input = { moveX = 0, run = false, jump = false, down = false }
						Brain.think(memory, state, input, { sight }, world, level)
						-- La vitesse se lit sur quelques ticks : il n'en juge qu'une fois établie
						if tick % 8 >= BotConfig.FIGHT.speedTicks and input.attackPressed then
							return true
						end
					end
					return false
				end

				T.expect(attacks(7, 0), "contact proche")
				T.expect(not attacks(12, 0), "contact tardif, cible immobile")
				T.expect(attacks(11.5, 0.05), "contact tardif, cible qui s'éloigne")
			end
		)

		T.it("rejoue la même partie avec la même graine", function()
			local places = {}
			for try = 1, 2 do
				local arena = Arena.new(9)
				Arena.join(arena, "Novice", "Fight", LEVELS.Hard)
				Arena.join(arena, "Chud", "Fight", LEVELS.Hard)
				run(arena, 1200)
				places[try] = arena.fighters[1].state.body.x
			end
			T.expectEqual(places[1], places[2])
		end)
	end)

	T.describe("Bots : lecture des kits", function()
		T.it("lit la portée dans le kit, pas en dur", function()
			local move = loader:require("src/shared/Characters").Novice.moves.TiltForward
			local longer = table.clone(move)
			longer.hitboxes = table.clone(move.hitboxes)
			for index, hitbox in longer.hitboxes do
				longer.hitboxes[index] = table.clone(hitbox)
				longer.hitboxes[index].path = {}
				for at, point in hitbox.path do
					longer.hitboxes[index].path[at] = { point[1] + 3, point[2] }
				end
			end
			T.expectNear(Reach.of(longer).front, Reach.of(move).front + 3, 1e-6)
		end)

		T.it("voit toucher exactement ce que la règle des coups fait toucher, de près comme de loin", function()
			local Characters = loader:require("src/shared/Characters")
			local Hitboxes = loader:require("src/shared/Combat/Hitboxes")
			local found = { [true] = 0, [false] = 0 }
			for _, posture in { "Standing", "Airborne", "Prone" } do
				local hurtbox = Hitboxes.hurtbox(Characters.Chud.hurtboxes, posture, -1)
				for slot, move in Characters.Novice.moves do
					local strike = Reach.of(move)
					for x = -12, 12, 0.75 do
						local y = (x * 1.7) % 6 - 3
						local want = false
						for _, zone in strike.zones do
							local placed = table.clone(zone.shape)
							placed.x, placed.y = 2 - placed.x, 1 + placed.y
							want = want
								or Hitboxes.struck(placed, Hitboxes.hurtRects(x + zone.at / 50, y, hurtbox)) ~= nil
						end
						local target = Reach.target(hurtbox, function(ticks)
							return x + ticks / 50, y
						end)
						local seen = Reach.hits(strike, -1, function()
							return 2, 1
						end, target) ~= nil
						T.expectEqual(seen, want, string.format("%s, %s à %.2f", slot, posture, x))
						found[want] += 1
					end
				end
			end
			T.expect(found[true] > 100 and found[false] > 100, "des deux")
		end)

		T.it("compte l'avance du corps : porte aussi loin que le coup joué par la simulation (#171)", function()
			local Characters = loader:require("src/shared/Characters")
			local Hurtbox = loader:require("src/shared/Combat/Hurtbox")
			local start = floor.left + 5
			local input =
				{ moveX = 0, run = false, jump = false, down = false, jumpPressed = false, downPressed = false }
			local checked = 0
			for _, id in { "Novice", "Chud" } do
				local character = Characters[id]
				local hurtbox = Hurtbox.of(character, nil, -1)
				for slot, move in character.moves do
					local strike = Reach.of(move)
					if not Moves.strikes(move) or move.air or strike.advance == 0 then
						continue
					end
					-- Le plus loin qu'une cible immobile est touchée quand le coup est vraiment joué
					local state = Fighter.newState(start, 0, 1, character, Arena.stage)
					state.moveId, state.moveSeq = slot, 1
					local far = 0
					for _ = 1, Moves.duration(move) do
						state = Fighter.step(state, input, character, Arena.stage)
						for gap = far, 30, 0.1 do
							local target = { id = "T", x = start + gap, y = 0, hurtbox = hurtbox }
							if #Fighter.detectHits(state, character, { target }) > 0 then
								far = gap
							end
						end
					end
					-- Le plus loin que le bot le croit, à la tolérance près de sa relecture des zones
					local believed = 0
					for gap = 0, 30, 0.1 do
						local target = Reach.target(hurtbox, function()
							return start + gap, 0
						end)
						if Reach.hits(strike, 1, function()
							return start, 0
						end, target) then
							believed = gap
						end
					end
					T.expect(
						math.abs(far - believed) <= 0.4,
						string.format("%s, %s : touche à %.1f studs, le bot le croit à %.1f", id, slot, far, believed)
					)
					checked += 1
				end
			end
			T.expect(checked >= 3, "coups qui avancent : " .. checked)
		end)

		T.it("touche avec chacun de ses coups au sol, quel que soit son personnage (#144)", function()
			for _, id in { "Novice", "Chud" } do
				local launched, landed = {}, {}
				for seed = 1, 3 do
					local arena = Arena.new(seed)
					local bot = Arena.join(arena, id, "Fight", LEVELS.Hard)
					local target = Arena.join(arena, "Novice", nil, nil, 5, 0)
					local hits, seq = 0, 0
					run(arena, 7200, function()
						-- Toujours frais : il reste sur le stage, à portée
						target.percent = 0
						local slot = bot.move
						if bot.moveSeq ~= seq and slot then
							seq = bot.moveSeq
							launched[slot] = (launched[slot] or 0) + 1
						end
						if bot.stats.hits > hits and bot.state.moveId == slot and slot then
							landed[slot] = (landed[slot] or 0) + 1
						end
						hits = bot.stats.hits
					end)
				end
				for _, slot in
					{
						"GroundNeutral",
						"TiltForward",
						"TiltUp",
						"TiltDown",
						"DashAttack",
						"SmashForward",
						"SmashUp",
						"SmashDown",
					}
				do
					local tries, hits = launched[slot] or 0, landed[slot] or 0
					T.expect(hits >= 1, string.format("%s, %s : %d touchés sur %d", id, slot, hits, tries))
				end
			end
		end)

		T.it("tire au sort de façon égale et bornée", function()
			local dice, sum = Dice.new(42), 0
			for _ = 1, 4000 do
				local roll = Dice.roll(dice)
				T.expect(roll >= 0 and roll < 1)
				sum += roll
			end
			T.expectNear(sum / 4000, 0.5, 0.03)
			T.expectEqual(Dice.pick(dice, { seul = 1, jamais = 0 }), "seul")
			T.expectEqual(Dice.pick(dice, {}), nil)
		end)
	end)
end
